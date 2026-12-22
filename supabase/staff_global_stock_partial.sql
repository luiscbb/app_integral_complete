-- PREPARACION PARCIAL: NO DESPLEGAR ESTE ARCHIVO COMPLETO.
-- staff_quick_sale_checkout_reserved se instalo individualmente en el proyecto
-- compartido de pruebas; la bandera de la app permanece apagada.
-- Requiere el catalogo products/promo_items, tablas de mesas/cuentas y
-- staff_table_service_partial.sql.
-- El vencimiento de 15 minutos aplica solo a carritos de Venta rápida.
begin;

create table if not exists public.staff_quick_sale_stock_reservations (
    reservation_id uuid primary key,
    billar_id text not null,
    actor_id uuid not null,
    items jsonb not null check (jsonb_typeof(items) = 'array'),
    updated_at timestamptz not null,
    expires_at timestamptz not null
);
create index if not exists staff_quick_sale_stock_reservations_expiry
    on public.staff_quick_sale_stock_reservations (billar_id, expires_at);
alter table public.staff_quick_sale_stock_reservations enable row level security;
revoke all on public.staff_quick_sale_stock_reservations
    from public, anon, authenticated;

create or replace function public.staff_stock_requirements(
    requested_billar_id text,
    requested_product_id bigint,
    requested_quantity double precision
)
returns table (product_id bigint, quantity double precision)
language plpgsql stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
    product public.products%rowtype;
    parent_product public.products%rowtype;
begin
    if requested_billar_id is null or btrim(requested_billar_id) = ''
       or requested_product_id is null or requested_product_id <= 0
       or (requested_quantity > 0
           and requested_quantity < 'Infinity'::double precision) is not true then
        raise exception 'La reserva de existencias no es válida.'
            using errcode = '22023';
    end if;

    select * into product
    from public.products p
    where p.id = requested_product_id
      and p.billar_id = requested_billar_id
      and p.is_active;
    if not found then
        raise exception 'El producto reservado ya no está disponible.'
            using errcode = 'PST01';
    end if;

    if product.is_promo = 1 then
        if not exists (
            select 1 from public.promo_items component
            where component.parent_id = product.id
        ) then
            raise exception 'La promoción no tiene componentes válidos.'
                using errcode = 'PST01';
        end if;
        if exists (
            select 1
            from public.promo_items component
            left join public.products child
              on child.id = component.child_id
             and child.billar_id = requested_billar_id
             and child.is_active
            where component.parent_id = product.id
              and (
                  component.quantity <= 0
                  or child.id is null
                  or child.parent_id is not null
                  or child.is_promo <> 0
              )
        ) then
            raise exception 'La promoción contiene productos inválidos.'
                using errcode = 'PST01';
        end if;
        return query
        select component.child_id,
               requested_quantity * sum(component.quantity)::double precision
        from public.promo_items component
        where component.parent_id = product.id
        group by component.child_id;
        return;
    end if;

    if product.parent_id is not null then
        if product.pieces_per_unit <= 0 then
            raise exception 'La presentación no tiene piezas válidas.'
                using errcode = 'PST01';
        end if;
        select * into parent_product
        from public.products parent
        where parent.id = product.parent_id
          and parent.billar_id = requested_billar_id
          and parent.is_active
          and parent.parent_id is null
          and parent.is_promo = 0;
        if not found then
            raise exception 'El producto base de la presentación no existe.'
                using errcode = 'PST01';
        end if;
        return query
        select parent_product.id,
               requested_quantity * product.pieces_per_unit::double precision;
        return;
    end if;

    return query select product.id, requested_quantity;
end;
$$;
revoke all on function public.staff_stock_requirements(text,bigint,double precision)
    from public, anon, authenticated;

create or replace function public.staff_stock_reservation_lines(
    requested_billar_id text,
    reservation_cutoff timestamptz
)
returns table (
    context_type text, context_id text, actor_id uuid,
    sale_product_id bigint, quantity double precision
)
language sql stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
    select 'personal_account'::text, account.client_key, account.actor_id,
           (item.value ->> 'product_id')::bigint,
           (item.value ->> 'quantity')::double precision
    from public.personal_customer_accounts account
    cross join lateral jsonb_array_elements(account.items) item(value)
    where account.billar_id = requested_billar_id
      and jsonb_typeof(account.items) = 'array'
      and jsonb_typeof(item.value -> 'quantity') = 'number'
      and (item.value ->> 'quantity')::double precision > 0

    union all

    select 'owner_table'::text, table_row.id::text, null::uuid,
           (item.value ->> 'productId')::bigint,
           (item.value ->> 'quantity')::double precision
    from public.billiard_tables table_row
    cross join lateral jsonb_array_elements(table_row.orders::jsonb) item(value)
    where table_row.billar_id = requested_billar_id
      and table_row.is_occupied = 1 and table_row.is_deleted = 0
      and not exists (
          select 1 from public.staff_table_service_requests service
          where service.billar_id = table_row.billar_id
            and service.table_id = table_row.id and service.state = 'active'
      )
      and jsonb_typeof(item.value -> 'quantity') = 'number'
      and (item.value ->> 'quantity')::double precision > 0

    union all

    select 'table_service'::text, service.service_id::text, service.actor_id,
           consumption.product_id, consumption.quantity
    from public.staff_table_service_consumptions consumption
    join public.staff_table_service_requests service
      on service.billar_id = consumption.billar_id
     and service.service_id = consumption.service_id
    where consumption.billar_id = requested_billar_id
      and service.state in ('active', 'conflict')
      and not consumption.late and consumption.quantity > 0

    union all

    select 'quick_sale'::text, reservation.reservation_id::text, reservation.actor_id,
           (item.value ->> 'product_id')::bigint,
           (item.value ->> 'quantity')::double precision
    from public.staff_quick_sale_stock_reservations reservation
    cross join lateral jsonb_array_elements(reservation.items) item(value)
    where reservation.billar_id = requested_billar_id
      and reservation.expires_at > reservation_cutoff
      and jsonb_typeof(item.value -> 'quantity') = 'number'
      and (item.value ->> 'quantity')::double precision > 0;
$$;
revoke all on function public.staff_stock_reservation_lines(text,timestamptz)
    from public, anon, authenticated;

create or replace function public.staff_stock_can_read(requested_billar_id text)
returns boolean language sql stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
    select requested_billar_id is not null and btrim(requested_billar_id) <> ''
       and (
           public.has_billar_role(requested_billar_id, array['admin']::text[])
           or public.has_staff_module_access(requested_billar_id, 'quick_sale')
           or public.has_staff_module_access(requested_billar_id, 'billiard_tables')
           or public.has_staff_module_access(requested_billar_id, 'dine_in')
           or public.has_staff_module_access(requested_billar_id, 'personal_account')
           or public.has_staff_module_access(requested_billar_id, 'inventory')
       );
$$;
revoke all on function public.staff_stock_can_read(text)
    from public, anon, authenticated;

create or replace function public.staff_stock_reserved_quantities(
    requested_billar_id text
)
returns table (product_id bigint, reserved_quantity double precision)
language plpgsql volatile security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
    if public.staff_stock_can_read(requested_billar_id) is not true then
        raise exception 'Sin permiso para consultar existencias reservadas.'
            using errcode = '42501';
    end if;

    return query
    select requirement.product_id, sum(requirement.quantity)
    from public.staff_stock_reservation_lines(
        requested_billar_id, clock_timestamp()
    ) line
    cross join lateral public.staff_stock_requirements(
        requested_billar_id, line.sale_product_id, line.quantity
    ) requirement
    group by requirement.product_id
    order by requirement.product_id;
end;
$$;
revoke all on function public.staff_stock_reserved_quantities(text)
    from public, anon, authenticated;
grant execute on function public.staff_stock_reserved_quantities(text)
    to authenticated;

create or replace function public.staff_stock_global_snapshot(
    requested_billar_id text
)
returns table (
    product_id bigint, physical_stock double precision,
    reserved_quantity double precision
)
language plpgsql volatile security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
    return query select * from public.staff_stock_context_snapshot(
        requested_billar_id, 'all', null
    );
end;
$$;
revoke all on function public.staff_stock_global_snapshot(text)
    from public, anon, authenticated;
grant execute on function public.staff_stock_global_snapshot(text)
    to authenticated;

create or replace function public.staff_stock_context_quantities(
    requested_billar_id text,
    requested_context text,
    requested_context_id text
)
returns table (product_id bigint, reserved_quantity double precision)
language plpgsql stable security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
    actor uuid := auth.uid();
    is_admin boolean;
    total_items jsonb;
    own_items jsonb := '[]'::jsonb;
    own_resources jsonb;
    item jsonb;
    existing_actor uuid;
    service_type text;
    service_state text;
    module_name text;
    reservation_cutoff timestamptz := clock_timestamp();
begin
    if actor is null or requested_billar_id is null
       or btrim(requested_billar_id) = ''
       or requested_context is null
       or requested_context not in ('all', 'quick_sale', 'personal_account', 'table_service', 'owner_table')
       or (requested_context = 'all' and requested_context_id is not null)
       or (requested_context <> 'all' and
           (requested_context_id is null or btrim(requested_context_id) = '')) then
        raise exception 'El contexto de existencias no es válido.'
            using errcode = '22023';
    end if;

    is_admin := public.has_billar_role(requested_billar_id, array['admin']::text[]);
    if public.staff_stock_can_read(requested_billar_id) is not true then
        raise exception 'Sin permiso para consultar existencias reservadas.'
            using errcode = '42501';
    end if;
    select coalesce(jsonb_agg(jsonb_build_object(
        'product_id', total.product_id, 'quantity', total.quantity
    )), '[]'::jsonb) into total_items
    from (
        select requirement.product_id, sum(requirement.quantity) as quantity
        from public.staff_stock_reservation_lines(
            requested_billar_id, reservation_cutoff
        ) line
        cross join lateral public.staff_stock_requirements(
            requested_billar_id, line.sale_product_id, line.quantity
        ) requirement
        group by requirement.product_id
    ) total;

    if requested_context = 'quick_sale' then
        if requested_context_id !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
           or not (is_admin or public.has_staff_module_access(requested_billar_id, 'quick_sale')) then
            raise exception 'El contexto de existencias no está disponible.'
                using errcode = '42501';
        end if;
        select reservation.actor_id,
               case when reservation.expires_at > reservation_cutoff
                    then reservation.items else '[]'::jsonb end
        into existing_actor, own_items
        from public.staff_quick_sale_stock_reservations reservation
        where reservation.reservation_id = requested_context_id::uuid
          and reservation.billar_id = requested_billar_id;
        if found and existing_actor is distinct from actor then
            raise exception 'El contexto de existencias no está disponible.'
                using errcode = '42501';
        end if;
        own_items := coalesce(own_items, '[]'::jsonb);
    elsif requested_context = 'personal_account' then
        if not (is_admin or public.has_staff_module_access(requested_billar_id, 'personal_account')) then
            raise exception 'El contexto de existencias no está disponible.'
                using errcode = '42501';
        end if;
        select account.actor_id, account.items into existing_actor, own_items
        from public.personal_customer_accounts account
        where account.billar_id = requested_billar_id
          and account.client_key = requested_context_id;
        if not found or (
            existing_actor is distinct from actor and not is_admin
            and not public.has_staff_module_access(requested_billar_id, 'personal_account_view_all')
        ) then
            raise exception 'El contexto de existencias no está disponible.'
                using errcode = '42501';
        end if;
    elsif requested_context = 'table_service' then
        if requested_context_id !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
            raise exception 'El contexto de existencias no está disponible.'
                using errcode = '42501';
        end if;
        select service.actor_id, service.table_type, service.state
        into existing_actor, service_type, service_state
        from public.staff_table_service_requests service
        where service.billar_id = requested_billar_id
          and service.service_id = requested_context_id::uuid;
        if not found or service_type is null
           or service_type not in ('Billar', 'Comanda')
           or service_state is null or service_state not in ('active', 'conflict') then
            raise exception 'El contexto de existencias no está disponible.'
                using errcode = '42501';
        end if;
        module_name := case service_type when 'Billar'
            then 'billiard_tables' else 'dine_in' end;
        if not is_admin and (
            not public.has_staff_module_access(requested_billar_id, module_name)
            or (existing_actor is distinct from actor
                and not public.has_staff_module_access(requested_billar_id, module_name || '_view_all'))
        ) then
            raise exception 'El contexto de existencias no está disponible.'
                using errcode = '42501';
        end if;
        select coalesce(jsonb_agg(jsonb_build_object(
            'product_id', consumption.product_id, 'quantity', consumption.quantity
        )), '[]'::jsonb) into own_items
        from public.staff_table_service_consumptions consumption
        where consumption.billar_id = requested_billar_id
          and consumption.service_id = requested_context_id::uuid
          and not consumption.late
          and consumption.quantity > 0;
    elsif requested_context = 'owner_table' then
        if not is_admin or requested_context_id !~ '^[0-9]{1,18}$' then
            raise exception 'El contexto de existencias no está disponible.'
                using errcode = '42501';
        end if;
        select coalesce((
            select jsonb_agg(jsonb_build_object(
                'product_id', item.value -> 'productId',
                'quantity', item.value -> 'quantity'
            ))
            from jsonb_array_elements(table_row.orders::jsonb) item(value)
        ), '[]'::jsonb) into own_items
        from public.billiard_tables table_row
        where table_row.billar_id = requested_billar_id
          and table_row.id = requested_context_id::bigint
          and table_row.is_occupied = 1 and table_row.is_deleted = 0
          and not exists (
              select 1 from public.staff_table_service_requests service
              where service.billar_id = table_row.billar_id
                and service.table_id = table_row.id and service.state = 'active'
          );
        if not found then
            raise exception 'El contexto de existencias no está disponible.'
                using errcode = '42501';
        end if;
    end if;

    if jsonb_typeof(own_items) is distinct from 'array' then
        raise exception 'La reserva del contexto no es válida.'
            using errcode = 'PST01';
    end if;
    for item in select value from jsonb_array_elements(own_items)
    loop
        if jsonb_typeof(item) is distinct from 'object'
           or coalesce(item ->> 'product_id', '') !~ '^[0-9]+$'
           or jsonb_typeof(item -> 'quantity') is distinct from 'number'
           or ((item ->> 'quantity')::double precision > 0
               and (item ->> 'quantity')::double precision < 'Infinity'::double precision)
               is not true then
            raise exception 'La reserva del contexto no es válida.'
                using errcode = 'PST01';
        end if;
    end loop;
    select coalesce(jsonb_agg(jsonb_build_object(
        'product_id', expanded.product_id, 'quantity', expanded.quantity
    )), '[]'::jsonb) into own_resources
    from (
        select requirement.product_id, sum(requirement.quantity) as quantity
        from jsonb_array_elements(own_items) line(value)
        cross join lateral public.staff_stock_requirements(
            requested_billar_id, (line.value ->> 'product_id')::bigint,
            (line.value ->> 'quantity')::double precision
        ) requirement
        group by requirement.product_id
    ) expanded;
    if exists (
        select 1
        from jsonb_array_elements(total_items || own_resources) resource(value)
        where ((resource.value ->> 'quantity')::double precision > 0
               and (resource.value ->> 'quantity')::double precision <
                   'Infinity'::double precision) is not true
    ) then
        raise exception 'Las reservas contienen existencias no válidas.'
            using errcode = 'PST01';
    end if;
    if exists (
        select 1
        from jsonb_array_elements(own_resources) own(value)
        left join jsonb_array_elements(total_items) total(value)
          on total.value ->> 'product_id' = own.value ->> 'product_id'
        where (own.value ->> 'quantity')::double precision >
              coalesce((total.value ->> 'quantity')::double precision, 0)
              + 0.000000001 * greatest(
                  1, (own.value ->> 'quantity')::double precision
              )
    ) then
        raise exception 'Las reservas cambiaron durante la consulta. Vuelve a intentar.'
            using errcode = 'PST01';
    end if;

    return query
    with totals as (
        select (item.value ->> 'product_id')::bigint as product_id,
               (item.value ->> 'quantity')::double precision as quantity
        from jsonb_array_elements(total_items) item(value)
    ), own as (
        select (item.value ->> 'product_id')::bigint as product_id,
               (item.value ->> 'quantity')::double precision as quantity
        from jsonb_array_elements(own_resources) item(value)
    )
    select totals.product_id, totals.quantity - coalesce(own.quantity, 0)
    from totals left join own using (product_id)
    where totals.quantity - coalesce(own.quantity, 0) > 0
    order by totals.product_id;
end;
$$;
revoke all on function public.staff_stock_context_quantities(text,text,text)
    from public, anon, authenticated;

create or replace function public.staff_stock_reserved_other_quantities(
    requested_billar_id text, requested_context text, requested_context_id text
)
returns table (product_id bigint, reserved_quantity double precision)
language plpgsql volatile security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
    if public.staff_stock_can_read(requested_billar_id) is not true then
        raise exception 'Sin permiso para consultar existencias reservadas.'
            using errcode = '42501';
    end if;
    perform pg_advisory_xact_lock(hashtext(requested_billar_id));
    return query select * from public.staff_stock_context_quantities(
        requested_billar_id, requested_context, requested_context_id
    );
end;
$$;
revoke all on function public.staff_stock_reserved_other_quantities(text,text,text)
    from public, anon, authenticated;
grant execute on function public.staff_stock_reserved_other_quantities(text,text,text)
    to authenticated;

create or replace function public.staff_stock_context_snapshot(
    requested_billar_id text, requested_context text, requested_context_id text
)
returns table (
    product_id bigint, physical_stock double precision,
    reserved_quantity double precision
)
language plpgsql volatile security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
    snapshot jsonb;
begin
    if public.staff_stock_can_read(requested_billar_id) is not true then
        raise exception 'Sin permiso para consultar existencias reservadas.'
            using errcode = '42501';
    end if;
    perform pg_advisory_xact_lock(hashtext(requested_billar_id));

    with reservations as materialized (
        select coalesce(jsonb_agg(jsonb_build_object(
            'product_id', r.product_id, 'quantity', r.reserved_quantity
        )), '[]'::jsonb) as items
        from public.staff_stock_context_quantities(
            requested_billar_id, requested_context, requested_context_id
        ) r
    )
    select jsonb_build_object(
        'items', coalesce(jsonb_agg(jsonb_build_object(
            'product_id', p.id,
            'physical_stock', p.stock::double precision,
            'reserved_quantity', coalesce(
                (r.value ->> 'quantity')::double precision, 0
            )
        ) order by p.id) filter (where p.id is not null), '[]'::jsonb)
    ) into snapshot
    from reservations
    left join public.products p on p.billar_id = requested_billar_id
        and p.is_active and p.parent_id is null and p.is_promo = 0
    left join lateral jsonb_array_elements(reservations.items) r(value)
        on (r.value ->> 'product_id')::bigint = p.id;

    if exists (
        select 1 from jsonb_array_elements(snapshot -> 'items') item(value)
        where ((item.value ->> 'physical_stock')::double precision >
                   '-Infinity'::double precision
               and (item.value ->> 'physical_stock')::double precision <
                   'Infinity'::double precision) is not true
           or ((item.value ->> 'reserved_quantity')::double precision >= 0
               and (item.value ->> 'reserved_quantity')::double precision <
                   'Infinity'::double precision) is not true
    ) then
        raise exception 'Las existencias de la instantánea no son válidas.'
            using errcode = 'PST01';
    end if;

    return query
    select (item.value ->> 'product_id')::bigint,
           (item.value ->> 'physical_stock')::double precision,
           (item.value ->> 'reserved_quantity')::double precision
    from jsonb_array_elements(snapshot -> 'items') item(value)
    order by (item.value ->> 'product_id')::bigint;
end;
$$;
revoke all on function public.staff_stock_context_snapshot(text,text,text)
    from public, anon, authenticated;
grant execute on function public.staff_stock_context_snapshot(text,text,text)
    to authenticated;

create or replace function public.staff_stock_assert_change(
    requested_billar_id text,
    previous_items jsonb,
    next_items jsonb
)
returns void language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
    item jsonb;
    needs record;
    product public.products%rowtype;
    reserved_quantity double precision;
    allow_negative boolean;
begin
    if requested_billar_id is null or btrim(requested_billar_id) = ''
       or jsonb_typeof(previous_items) is distinct from 'array'
       or jsonb_typeof(next_items) is distinct from 'array'
       or jsonb_array_length(previous_items) > 200
       or jsonb_array_length(next_items) > 200 then
        raise exception 'La modificación de reservas no es válida.'
            using errcode = '22023';
    end if;
    perform pg_advisory_xact_lock(hashtext(requested_billar_id));
    for item in
        select value from jsonb_array_elements(previous_items || next_items)
    loop
        if jsonb_typeof(item) is distinct from 'object'
           or coalesce(item ->> 'product_id', '') !~ '^[0-9]+$'
           or jsonb_typeof(item -> 'quantity') is distinct from 'number'
           or ((item ->> 'quantity')::double precision > 0
               and (item ->> 'quantity')::double precision < 'Infinity'::double precision)
               is not true then
            raise exception 'Un producto reservado no es válido.'
                using errcode = '22023';
        end if;
    end loop;

    select coalesce(settings.allow_negative_stock_sales, false)
      into allow_negative
    from public.billar_settings settings
    where settings.billar_id = requested_billar_id;
    allow_negative := coalesce(allow_negative, false);

    for needs in
        with lines as (
            select false as is_next, value from jsonb_array_elements(previous_items)
            union all
            select true as is_next, value from jsonb_array_elements(next_items)
        ), resources as (
            select lines.is_next, resource.product_id, resource.quantity
            from lines
            cross join lateral public.staff_stock_requirements(
                requested_billar_id,
                (lines.value ->> 'product_id')::bigint,
                (lines.value ->> 'quantity')::double precision
            ) resource
        )
        select resources.product_id,
               sum(case when resources.is_next then resources.quantity
                        else -resources.quantity end) as increase
        from resources
        group by resources.product_id
        order by resources.product_id
    loop
        if needs.increase <= 0 or allow_negative then continue; end if;
        select * into product
        from public.products p
        where p.id = needs.product_id and p.billar_id = requested_billar_id
        for update;
        if not found or (product.stock > '-Infinity'::double precision
                         and product.stock < 'Infinity'::double precision) is not true then
            raise exception 'Un producto base no tiene existencias válidas.'
                using errcode = 'PST01';
        end if;
        select coalesce(sum(stock.reserved_quantity), 0)
          into reserved_quantity
        from public.staff_stock_reserved_quantities(requested_billar_id) stock
        where stock.product_id = needs.product_id;
        if product.stock - reserved_quantity < needs.increase then
            raise exception 'Existencias insuficientes para %.', product.name
                using errcode = 'PST04';
        end if;
    end loop;
end;
$$;
revoke all on function public.staff_stock_assert_change(text,jsonb,jsonb)
    from public, anon, authenticated;

-- Only callers that have locked and verified the authoritative own reservation
-- may pass its items here.
create or replace function public.staff_stock_assert_reserved_checkout(
    requested_billar_id text, own_items jsonb
)
returns void language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
    item jsonb;
    allow_negative boolean;
    resource record;
begin
    if requested_billar_id is null or btrim(requested_billar_id) = ''
       or jsonb_typeof(own_items) is distinct from 'array' then
        raise exception 'La reserva del cobro no es válida.' using errcode = '22023';
    end if;
    perform pg_advisory_xact_lock(hashtext(requested_billar_id));
    for item in select value from jsonb_array_elements(own_items)
    loop
        if jsonb_typeof(item) is distinct from 'object'
           or coalesce(item ->> 'product_id', '') !~ '^[0-9]+$'
           or jsonb_typeof(item -> 'quantity') is distinct from 'number'
           or ((item ->> 'quantity')::double precision > 0
               and (item ->> 'quantity')::double precision < 'Infinity'::double precision)
               is not true then
            raise exception 'La reserva del cobro no es válida.' using errcode = 'PST01';
        end if;
    end loop;
    if (select count(*) from public.billar_settings s
        where s.billar_id = requested_billar_id) <> 1 then
        raise exception 'No hay una configuración única para este billar.' using errcode = '55000';
    end if;
    select s.allow_negative_stock_sales into strict allow_negative
    from public.billar_settings s where s.billar_id = requested_billar_id for share;
    if allow_negative is null then
        raise exception 'La configuración del billar no es válida.' using errcode = '55000';
    end if;

    perform p.id from public.products p
    where p.billar_id = requested_billar_id and p.id in (
        select (line.value ->> 'product_id')::bigint
        from jsonb_array_elements(own_items) line(value)
    )
    order by p.id for update;
    perform p.id from public.products p
    where p.billar_id = requested_billar_id and p.id in (
        select requirement.product_id
        from jsonb_array_elements(own_items) line(value)
        cross join lateral public.staff_stock_requirements(
            requested_billar_id, (line.value ->> 'product_id')::bigint,
            (line.value ->> 'quantity')::double precision
        ) requirement
    )
    order by p.id for update;

    for resource in
        with own as (
            select requirement.product_id, sum(requirement.quantity) as quantity
            from jsonb_array_elements(own_items) line(value)
            cross join lateral public.staff_stock_requirements(
                requested_billar_id, (line.value ->> 'product_id')::bigint,
                (line.value ->> 'quantity')::double precision
            ) requirement
            group by requirement.product_id
        ), totals as (
            select * from public.staff_stock_reserved_quantities(requested_billar_id)
        )
        select own.quantity as own_quantity, totals.reserved_quantity, p.stock
        from own
        left join totals on totals.product_id = own.product_id
        left join public.products p
          on p.id = own.product_id and p.billar_id = requested_billar_id
    loop
        if (resource.own_quantity > 0 and resource.own_quantity < 'Infinity'::double precision)
               is not true
           or (resource.reserved_quantity +
                   0.000000001 * greatest(1, resource.own_quantity) >= resource.own_quantity
               and resource.reserved_quantity < 'Infinity'::double precision) is not true
           or (resource.stock > '-Infinity'::double precision
               and resource.stock < 'Infinity'::double precision) is not true then
            raise exception 'Las reservas del cobro requieren revisión.' using errcode = 'PST01';
        end if;
        if not allow_negative and resource.stock < resource.reserved_quantity then
            raise exception 'No hay existencias suficientes para respetar las reservas.'
                using errcode = 'PST04';
        end if;
    end loop;
end;
$$;
revoke all on function public.staff_stock_assert_reserved_checkout(text,jsonb)
    from public, anon, authenticated;

create or replace function public.staff_quick_sale_stock_reserve(
    requested_reservation_id uuid,
    requested_billar_id text,
    requested_items jsonb
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
    actor uuid := auth.uid();
    reservation public.staff_quick_sale_stock_reservations%rowtype;
    next_expiry timestamptz;
begin
    if actor is null or requested_reservation_id is null
       or requested_billar_id is null or btrim(requested_billar_id) = ''
       or jsonb_typeof(requested_items) is distinct from 'array'
       or jsonb_array_length(requested_items) > 200 then
        raise exception 'La reserva de venta rápida no es válida.'
            using errcode = '22023';
    end if;
    if not (
        public.has_billar_role(requested_billar_id, array['admin']::text[])
        or public.has_staff_module_access(requested_billar_id, 'quick_sale')
    ) then
        raise exception 'Sin permiso para reservar venta rápida.'
            using errcode = '42501';
    end if;

    perform pg_advisory_xact_lock(hashtext(requested_billar_id));
    select * into reservation
    from public.staff_quick_sale_stock_reservations r
    where r.reservation_id = requested_reservation_id
    for update;
    if found and (
        reservation.actor_id is distinct from actor
        or reservation.billar_id is distinct from requested_billar_id
    ) then
        raise exception 'La reserva pertenece a otra sesión.'
            using errcode = '42501';
    end if;
    delete from public.staff_quick_sale_stock_reservations r
    where r.billar_id = requested_billar_id
      and r.expires_at <= clock_timestamp();

    if jsonb_array_length(requested_items) > 0 then
        perform public.staff_stock_assert_change(
            requested_billar_id,
            case when reservation.expires_at > clock_timestamp()
                then reservation.items else '[]'::jsonb end,
            requested_items
        );
    end if;

    delete from public.staff_quick_sale_stock_reservations
    where reservation_id = requested_reservation_id;

    if jsonb_array_length(requested_items) = 0 then
        return jsonb_build_object(
            'reservation_id', requested_reservation_id,
            'expires_at', null,
            'reserved_resources', '[]'::jsonb
        );
    end if;

    next_expiry := clock_timestamp() + interval '15 minutes';
    insert into public.staff_quick_sale_stock_reservations (
        reservation_id, billar_id, actor_id, items, updated_at, expires_at
    ) values (
        requested_reservation_id, requested_billar_id, actor,
        requested_items, clock_timestamp(), next_expiry
    );

    return jsonb_build_object(
        'reservation_id', requested_reservation_id,
        'expires_at', next_expiry,
        'reserved_resources', coalesce((
            select jsonb_agg(jsonb_build_object(
                'product_id', resource.product_id,
                'quantity', resource.quantity
            ) order by resource.product_id)
            from (
                select stock_need.product_id,
                       sum(stock_need.quantity) as quantity
                from jsonb_array_elements(requested_items) item(value)
                cross join lateral public.staff_stock_requirements(
                    requested_billar_id,
                    (item.value ->> 'product_id')::bigint,
                    (item.value ->> 'quantity')::double precision
                ) stock_need
                group by stock_need.product_id
            ) resource
        ), '[]'::jsonb)
    );
end;
$$;
revoke all on function public.staff_quick_sale_stock_reserve(uuid,text,jsonb)
    from public, anon, authenticated;
grant execute on function public.staff_quick_sale_stock_reserve(uuid,text,jsonb)
    to authenticated;

create or replace function public.staff_quick_sale_checkout_reserved(
    p_reservation_id uuid,
    p_request_id uuid,
    p_billar_id text,
    p_sale_type text,
    p_sale_date text,
    p_payment_method text,
    p_total double precision,
    p_paid double precision,
    p_items jsonb
)
returns bigint language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
    actor uuid := auth.uid();
    reservation public.staff_quick_sale_stock_reservations%rowtype;
    requested_items jsonb;
    reserved_items jsonb;
    sale_id bigint;
begin
    if actor is null or p_reservation_id is null or p_request_id is null
       or p_billar_id is null or btrim(p_billar_id) = ''
       or jsonb_typeof(p_items) is distinct from 'array'
       or jsonb_array_length(p_items) > 200 then
        raise exception 'El cobro de venta rápida no es válido.'
            using errcode = '22023';
    end if;
    perform pg_advisory_xact_lock(hashtext(p_billar_id));

    if exists (
        select 1 from public.staff_sale_requests request
        where request.billar_id = p_billar_id
          and request.request_id = p_request_id
          and request.completed
    ) then
        sale_id := public.record_staff_sale(
            p_request_id, p_billar_id, 'quick_sale', p_sale_type, p_sale_date,
            p_payment_method, p_total, p_paid, null, p_items
        );
        delete from public.staff_quick_sale_stock_reservations
        where reservation_id = p_reservation_id
          and billar_id = p_billar_id and actor_id = actor;
        return sale_id;
    end if;

    if not (
        public.has_billar_role(p_billar_id, array['admin']::text[])
        or public.has_staff_module_access(p_billar_id, 'quick_sale')
    ) then
        raise exception 'Sin permiso para cobrar venta rápida.'
            using errcode = '42501';
    end if;

    select * into reservation
    from public.staff_quick_sale_stock_reservations
    where reservation_id = p_reservation_id and billar_id = p_billar_id
    for update;
    if not found or reservation.actor_id is distinct from actor
       or reservation.expires_at <= clock_timestamp() then
        raise exception 'La reserva de venta rápida venció o requiere revisión.'
            using errcode = 'PST01';
    end if;

    select coalesce(jsonb_agg(jsonb_build_object(
        'product_id', line.product_id, 'quantity', line.quantity
    ) order by line.product_id), '[]'::jsonb)
    into requested_items
    from (
        select (item.value ->> 'product_id')::bigint as product_id,
               sum((item.value ->> 'quantity')::double precision) as quantity
        from jsonb_array_elements(p_items) item(value)
        group by (item.value ->> 'product_id')::bigint
    ) line;
    select coalesce(jsonb_agg(jsonb_build_object(
        'product_id', line.product_id, 'quantity', line.quantity
    ) order by line.product_id), '[]'::jsonb)
    into reserved_items
    from (
        select (item.value ->> 'product_id')::bigint as product_id,
               sum((item.value ->> 'quantity')::double precision) as quantity
        from jsonb_array_elements(reservation.items) item(value)
        group by (item.value ->> 'product_id')::bigint
    ) line;
    if reserved_items is distinct from requested_items then
        raise exception 'El carrito no coincide con la reserva global.'
            using errcode = 'PST02';
    end if;

    perform public.staff_stock_assert_reserved_checkout(
        p_billar_id, reservation.items
    );
    sale_id := public.record_staff_sale(
        p_request_id, p_billar_id, 'quick_sale', p_sale_type, p_sale_date,
        p_payment_method, p_total, p_paid, null, p_items
    );
    delete from public.staff_quick_sale_stock_reservations
    where reservation_id = p_reservation_id
      and billar_id = p_billar_id and actor_id = actor;
    if not found then
        raise exception 'La reserva de venta rápida cambió durante el cobro.'
            using errcode = 'PST02';
    end if;
    return sale_id;
end;
$$;
revoke all on function public.staff_quick_sale_checkout_reserved(
    uuid,uuid,text,text,text,text,double precision,double precision,jsonb
) from public, anon, authenticated;
grant execute on function public.staff_quick_sale_checkout_reserved(
    uuid,uuid,text,text,text,text,double precision,double precision,jsonb
) to authenticated;

commit;
