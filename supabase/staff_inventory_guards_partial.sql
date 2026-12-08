-- Partial preparation only. Do not deploy or enable staff accounts until
-- the POS client uses staff_sale_products and all workflows are audited.
-- Requires add_player_registration.sql and add_staff_account_fields.sql.
-- Purchases permissions grant product lookup only. Direct product writes remain
-- administrator-only; staff writes use the operation-specific RPC below.
-- staff_sale_products.stock is saleable stock, not raw inventory. It does not
-- reserve stock; record_staff_sale must revalidate it at checkout.
-- The expanded RPC result is still an undeployed draft. Requires
-- product_stock_conflict_guard_partial.sql for stock_revision.
begin;

create or replace function public.can_access_inventory(
    requested_billar_id text,
    require_admin boolean
)
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
    select exists (
        select 1 from public.business_memberships membership
        where membership.user_id = auth.uid()
          and membership.billar_id = requested_billar_id
          and membership.is_active
          and not membership.must_change_password
          and (
              membership.role = 'admin'
              or (
                  not require_admin
                  and membership.role = 'manager'
                  and membership.username is not null
                  and membership.allowed_modules && array[
                      'inventory', 'purchases', 'purchases_record',
                      'purchases_manage_providers', 'reports'
                  ]::text[]
              )
          )
    );
$$;
revoke all on function public.can_access_inventory(text, boolean) from public, anon, authenticated;
grant execute on function public.can_access_inventory(text, boolean) to authenticated;

create or replace function public.guard_product_business_identity()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
    if new.id is distinct from old.id or new.billar_id is distinct from old.billar_id then
        raise exception 'La identidad del producto no puede modificarse.' using errcode = '42501';
    end if;
    return new;
end;
$$;
revoke all on function public.guard_product_business_identity() from public, anon, authenticated;
drop trigger if exists product_business_identity_guard on public.products;
create trigger product_business_identity_guard before update of id, billar_id on public.products
for each row execute function public.guard_product_business_identity();

alter table public.products enable row level security;
drop policy if exists business_admin_only on public.products;
drop policy if exists owner_business_scope on public.products;
drop policy if exists staff_products_permissive on public.products;
create policy staff_products_permissive on public.products
for all to authenticated using (true) with check (true);

drop policy if exists staff_products_select on public.products;
create policy staff_products_select on public.products
as restrictive for select to authenticated
using (public.can_access_inventory(billar_id, false));
drop policy if exists staff_products_insert on public.products;
create policy staff_products_insert on public.products
as restrictive for insert to authenticated
with check (public.can_access_inventory(billar_id, true));
drop policy if exists staff_products_update on public.products;
create policy staff_products_update on public.products
as restrictive for update to authenticated
using (public.can_access_inventory(billar_id, true))
with check (public.can_access_inventory(billar_id, true));
drop policy if exists staff_products_delete on public.products;
create policy staff_products_delete on public.products
as restrictive for delete to authenticated
using (public.can_access_inventory(billar_id, true));

-- Preparation only: direct table reads must be replaced and restricted before
-- this endpoint can enforce cost privacy.
create or replace function public.read_staff_product_catalog(
    p_billar_id text,
    p_purpose text,
    p_after_id bigint,
    p_include_inactive boolean
)
returns table (
    id bigint, billar_id text, name text, barcode text, category text,
    presentation text, price double precision, cost double precision,
    stock double precision, stock_revision bigint, is_active boolean,
    is_promo integer, parent_id bigint, pieces_per_unit integer
)
language plpgsql
stable
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
    permissions text[];
    can_view_cost boolean;
begin
    if p_billar_id is null or btrim(p_billar_id) = ''
       or p_purpose is null or p_purpose not in ('inventory', 'purchase')
       or p_after_id is null or p_after_id < 0
       or p_include_inactive is null
       or (p_purpose = 'purchase' and p_include_inactive) then
        raise exception 'La solicitud del catálogo no es válida.' using errcode = '22023';
    end if;
    select coalesce(membership.allowed_modules, '{}'::text[]) into permissions
    from public.business_memberships membership
    where membership.user_id = auth.uid() and membership.billar_id = p_billar_id
      and membership.role = 'manager' and membership.username is not null
      and membership.is_active and not membership.must_change_password;
    if not found or (
        p_purpose = 'inventory' and not ('inventory' = any(permissions))
    ) or (
        p_purpose = 'inventory' and p_include_inactive
        and not ('inventory_toggle_products' = any(permissions))
    ) or (
        p_purpose = 'purchase' and not (
            permissions && array['purchases', 'purchases_record', 'purchases_manage_providers']::text[]
        )
    ) then
        raise exception 'No tienes permiso para consultar este catálogo.' using errcode = '42501';
    end if;

    can_view_cost := case p_purpose
        when 'inventory' then 'inventory_view_cost' = any(permissions)
        else permissions && array['purchases', 'purchases_record']::text[]
    end;
    return query
    select p.id, p.billar_id, p.name, p.barcode, p.category, p.presentation,
           case when p_purpose = 'inventory' then p.price::double precision else null end,
           case when can_view_cost then p.cost::double precision else null end,
           case when p_purpose = 'inventory' then p.stock::double precision else null end,
           case when p_purpose = 'inventory' then p.stock_revision else null end,
           p.is_active, p.is_promo,
           p.parent_id, p.pieces_per_unit
    from public.products p
    where p.billar_id = p_billar_id and p.id > p_after_id
      and (p_include_inactive or p.is_active)
      and (p_purpose <> 'purchase' or p.is_promo = 0)
    order by p.id
    limit 500;
end;
$$;
revoke all on function public.read_staff_product_catalog(text, text, bigint, boolean)
    from public, anon, authenticated;

create table if not exists public.staff_inventory_operations (
    request_id uuid primary key,
    billar_id text not null,
    actor_id uuid not null,
    product_id bigint not null,
    operation text not null check (operation in (
        'adjust_stock', 'change_price', 'set_active'
    )),
    expected_value double precision not null,
    new_value double precision not null,
    expected_revision bigint,
    previous_value double precision,
    result_revision bigint,
    created_at timestamptz not null default clock_timestamp()
);
alter table public.staff_inventory_operations enable row level security;
revoke all on public.staff_inventory_operations from public, anon, authenticated;
grant select on public.staff_inventory_operations to authenticated;
drop policy if exists staff_inventory_operations_admin_select
    on public.staff_inventory_operations;
create policy staff_inventory_operations_admin_select
on public.staff_inventory_operations for select to authenticated
using (public.has_billar_role(billar_id, array['admin']::text[]));

create or replace function public.apply_staff_inventory_operation(
    p_request_id uuid,
    p_billar_id text,
    p_product_id bigint,
    p_operation text,
    p_expected_value double precision,
    p_new_value double precision,
    p_expected_revision bigint
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
    actor uuid := auth.uid();
    required_permission text;
    membership public.business_memberships%rowtype;
    product public.products%rowtype;
    prior public.staff_inventory_operations%rowtype;
    inserted integer;
    receipt jsonb;
begin
    required_permission := case p_operation
        when 'adjust_stock' then 'inventory_adjust_stock'
        when 'change_price' then 'inventory_change_price'
        when 'set_active' then 'inventory_toggle_products'
        else null
    end;
    if actor is null or p_request_id is null or p_product_id is null
       or p_product_id <= 0 or p_billar_id is null or btrim(p_billar_id) = ''
       or required_permission is null
       or p_expected_value is null or p_new_value is null
       or p_expected_value in ('Infinity'::double precision, '-Infinity'::double precision, 'NaN'::double precision)
       or p_new_value in ('Infinity'::double precision, '-Infinity'::double precision, 'NaN'::double precision)
       or p_expected_value < 0 or p_new_value < 0
       or (p_operation = 'adjust_stock' and (
           p_expected_revision is null or p_expected_revision < 0
       ))
       or (p_operation <> 'adjust_stock' and p_expected_revision is not null)
       or (p_operation = 'set_active' and (
           p_expected_value not in (0, 1) or p_new_value not in (0, 1)
       )) then
        raise exception 'La operación de inventario no es válida.' using errcode = '22023';
    end if;

    select * into membership
    from public.business_memberships
    where user_id = actor and billar_id = p_billar_id
      and role = 'manager' and is_active and not must_change_password
      and username is not null
      and 'inventory' = any(allowed_modules)
      and required_permission = any(allowed_modules)
    for share;
    if not found then
        raise exception 'No tienes permiso para esta operación de inventario.' using errcode = '42501';
    end if;

    insert into public.staff_inventory_operations (
        request_id, billar_id, actor_id, product_id, operation,
        expected_value, new_value, expected_revision
    ) values (
        p_request_id, p_billar_id, actor, p_product_id, p_operation,
        p_expected_value, p_new_value, p_expected_revision
    ) on conflict (request_id) do nothing;
    get diagnostics inserted = row_count;
    if inserted = 0 then
        select * into prior from public.staff_inventory_operations
        where request_id = p_request_id for update;
        if prior.actor_id is distinct from actor
           or prior.billar_id is distinct from p_billar_id
           or prior.product_id is distinct from p_product_id
           or prior.operation is distinct from p_operation
           or prior.expected_value is distinct from p_expected_value
           or prior.new_value is distinct from p_new_value
           or prior.expected_revision is distinct from p_expected_revision
           or prior.previous_value is null then
            raise exception 'La solicitud de inventario ya fue utilizada.' using errcode = '23505';
        end if;
        return jsonb_build_object(
            'request_id', prior.request_id,
            'product_id', prior.product_id,
            'operation', prior.operation,
            'previous_value', prior.previous_value,
            'new_value', prior.new_value,
            'revision', prior.result_revision
        );
    end if;

    select * into product
    from public.products
    where id = p_product_id and billar_id = p_billar_id
    for update;
    if not found or product.is_promo <> 0 or product.parent_id is not null then
        raise exception 'El producto no existe o requiere una gestión especializada.' using errcode = '22023';
    end if;

    if p_operation = 'adjust_stock' then
        if product.stock is distinct from p_expected_value
           or product.stock_revision is distinct from p_expected_revision
           or product.stock + (p_new_value - p_expected_value) = product.stock then
            raise exception 'La existencia cambió. Actualiza el inventario antes de reintentar.' using errcode = '40001';
        end if;
        update public.products
        set stock = p_new_value, stock_revision = stock_revision + 1
        where id = p_product_id and billar_id = p_billar_id;
        insert into public.inventory_movements (
            billar_id, product_id, movement_type, quantity, unit_cost,
            unit_price, reference_type, notes
        ) values (
            p_billar_id, p_product_id, 'adjustment',
            p_new_value - p_expected_value, product.cost, product.price,
            'staff_inventory', 'Ajuste manual de inventario'
        );
    elsif p_operation = 'change_price' then
        if product.price is distinct from p_expected_value then
            raise exception 'El precio cambió. Actualiza el producto antes de reintentar.' using errcode = '40001';
        end if;
        if p_new_value < product.cost then
            raise exception 'El precio no puede ser menor al costo.' using errcode = '22023';
        end if;
        update public.products
        set price = p_new_value
        where id = p_product_id and billar_id = p_billar_id;
    else
        if product.is_active is distinct from (p_expected_value = 1) then
            raise exception 'El estado del producto cambió. Actualiza el inventario.' using errcode = '40001';
        end if;
        update public.products
        set is_active = (p_new_value = 1)
        where billar_id = p_billar_id
          and (id = p_product_id or parent_id = p_product_id);
    end if;

    update public.staff_inventory_operations
    set previous_value = p_expected_value,
        result_revision = case when p_operation = 'adjust_stock'
            then product.stock_revision + 1 else product.stock_revision end
    where request_id = p_request_id
    returning jsonb_build_object(
        'request_id', request_id,
        'product_id', product_id,
        'operation', operation,
        'previous_value', previous_value,
        'new_value', new_value,
        'revision', result_revision
    ) into receipt;
    return receipt;
end;
$$;
revoke all on function public.apply_staff_inventory_operation(
    uuid, text, bigint, text, double precision, double precision, bigint
) from public, anon, authenticated;

drop function if exists public.staff_sale_products(text);
create function public.staff_sale_products(p_billar_id text)
returns table (
    id bigint,
    billar_id text,
    barcode text,
    name text,
    description text,
    price double precision,
    stock double precision,
    image_path text,
    is_promo integer,
    parent_id bigint,
    pieces_per_unit integer,
    category text,
    presentation text,
    inventory_stock double precision,
    stock_revision bigint,
    components jsonb
)
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
begin
    if p_billar_id is null or btrim(p_billar_id) = '' or not exists (
        select 1 from public.business_memberships membership
        where membership.user_id = auth.uid()
          and membership.billar_id = p_billar_id
          and membership.is_active
          and not membership.must_change_password
          and membership.role = 'manager'
          and membership.username is not null
          and membership.allowed_modules && array[
              'quick_sale', 'billiard_tables', 'dine_in', 'personal_account'
          ]::text[]
    ) then
        raise exception 'No tienes permiso para consultar productos de venta.' using errcode = '42501';
    end if;
    return query
    select product.id, product.billar_id, product.barcode, product.name,
           product.description, product.price::double precision,
           case
               when product.parent_id is not null then coalesce((
                   select parent.stock::double precision / nullif(product.pieces_per_unit, 0)
                   from public.products parent
                   where parent.id = product.parent_id
                     and parent.billar_id = p_billar_id and parent.is_active
                     and parent.parent_id is null and parent.is_promo = 0
                     and product.pieces_per_unit > 0
               ), 0::double precision)
               when product.is_promo = 1 then promo.available_stock
               else product.stock::double precision
           end,
           product.image_path, product.is_promo,
           product.parent_id, product.pieces_per_unit, product.category, product.presentation,
           product.stock::double precision, product.stock_revision,
           coalesce(promo.components, '[]'::jsonb)
    from public.products product
    left join lateral (
        select
            case when bool_and(child.id is not null and grouped.valid_quantity)
                then greatest(0::double precision,
                    floor(min(child.stock::double precision / nullif(grouped.quantity, 0))))
                else 0::double precision end as available_stock,
            case when bool_and(child.id is not null and grouped.valid_quantity)
                then jsonb_agg(jsonb_build_object(
                    'product_id', grouped.child_id, 'quantity', grouped.quantity
                ) order by grouped.child_id)
                else '[]'::jsonb end as components
        from (
            select component.child_id, sum(component.quantity) as quantity,
                bool_and(component.quantity > 0) as valid_quantity
            from public.promo_items component
            where component.parent_id = product.id
            group by component.child_id
        ) grouped
        left join public.products child
          on child.id = grouped.child_id
            and child.billar_id = p_billar_id and child.is_active
            and child.parent_id is null and child.is_promo = 0
    ) promo on product.is_promo = 1
    where product.billar_id = p_billar_id and product.is_active
    order by product.id;
end;
$$;
revoke all on function public.staff_sale_products(text) from public, anon, authenticated;
grant execute on function public.staff_sale_products(text) to authenticated;
commit;
