-- PREPARACION LOCAL: NO DESPLEGAR.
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

create or replace function public.staff_stock_reserved_quantities(
    requested_billar_id text
)
returns table (product_id bigint, reserved_quantity double precision)
language plpgsql volatile security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
    if requested_billar_id is null or btrim(requested_billar_id) = ''
       or not (
           public.has_billar_role(requested_billar_id, array['admin']::text[])
           or public.has_staff_module_access(requested_billar_id, 'quick_sale')
           or public.has_staff_module_access(requested_billar_id, 'billiard_tables')
           or public.has_staff_module_access(requested_billar_id, 'dine_in')
           or public.has_staff_module_access(requested_billar_id, 'personal_account')
           or public.has_staff_module_access(requested_billar_id, 'inventory')
       ) then
        raise exception 'Sin permiso para consultar existencias reservadas.'
            using errcode = '42501';
    end if;

    return query
    with sale_lines as (
        select (item.value ->> 'product_id')::bigint as sale_product_id,
               (item.value ->> 'quantity')::double precision as quantity
        from public.personal_customer_accounts account
        cross join lateral jsonb_array_elements(account.items) item(value)
        where account.billar_id = requested_billar_id
          and jsonb_typeof(account.items) = 'array'
          and jsonb_typeof(item.value -> 'quantity') = 'number'
          and (item.value ->> 'quantity')::double precision > 0

        union all

        select (item.value ->> 'productId')::bigint,
               (item.value ->> 'quantity')::double precision
        from public.billiard_tables table_row
        cross join lateral jsonb_array_elements(table_row.orders::jsonb) item(value)
        where table_row.billar_id = requested_billar_id
          and table_row.is_occupied = 1
          and table_row.is_deleted = 0
          and not exists (
              select 1 from public.staff_table_service_requests service
              where service.billar_id = table_row.billar_id
                and service.table_id = table_row.id
                and service.state = 'active'
          )
          and jsonb_typeof(item.value -> 'quantity') = 'number'
          and (item.value ->> 'quantity')::double precision > 0

        union all

        select consumption.product_id, consumption.quantity
        from public.staff_table_service_consumptions consumption
        join public.staff_table_service_requests service
          on service.billar_id = consumption.billar_id
         and service.service_id = consumption.service_id
        where consumption.billar_id = requested_billar_id
          and service.state in ('active', 'conflict')
          and not consumption.late
          and consumption.quantity > 0

        union all

        select (item.value ->> 'product_id')::bigint,
               (item.value ->> 'quantity')::double precision
        from public.staff_quick_sale_stock_reservations reservation
        cross join lateral jsonb_array_elements(reservation.items) item(value)
        where reservation.billar_id = requested_billar_id
          and reservation.expires_at > clock_timestamp()
          and jsonb_typeof(item.value -> 'quantity') = 'number'
          and (item.value ->> 'quantity')::double precision > 0
    )
    select requirement.product_id, sum(requirement.quantity)
    from sale_lines line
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

commit;
