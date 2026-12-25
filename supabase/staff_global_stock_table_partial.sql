-- PREPARACION LOCAL: NO DESPLEGAR.
-- Requiere staff_table_service_partial.sql y staff_global_stock_partial.sql.
-- El cobro y las escrituras heredadas aun deben compartir el mismo bloqueo.
begin;

create table if not exists public.staff_table_consumption_cancellations (
    request_id uuid primary key,
    service_id uuid not null,
    billar_id text not null,
    actor_id uuid not null,
    product_id bigint not null,
    product_name text not null,
    quantity double precision not null,
    price double precision not null,
    recorded_at timestamptz not null,
    cancelled_at timestamptz not null default clock_timestamp()
);
alter table public.staff_table_consumption_cancellations enable row level security;
revoke all on public.staff_table_consumption_cancellations from public, anon, authenticated;

create or replace function public.staff_table_add_consumption(
    requested_request_id uuid, requested_billar_id text, requested_service_id uuid,
    requested_table_type text,
    requested_product_id bigint, requested_product_name text,
    requested_quantity double precision, requested_price double precision,
    requested_recorded_at timestamptz
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
    actor uuid := auth.uid();
    service public.staff_table_service_requests%rowtype;
    item public.staff_table_service_consumptions%rowtype;
    permission text;
begin
    if requested_request_id is null or requested_service_id is null
       or requested_billar_id is null or btrim(requested_billar_id) = ''
       or requested_table_type is null or requested_table_type not in ('Billar', 'Comanda')
       or requested_product_id is null or requested_product_id <= 0
       or requested_product_name is null or length(btrim(requested_product_name)) not between 1 and 255
       or (requested_quantity > 0 and requested_quantity < 'Infinity'::double precision) is not true
       or (requested_price >= 0 and requested_price < 'Infinity'::double precision) is not true
       or requested_recorded_at is null or not isfinite(requested_recorded_at) then
        raise exception 'Datos de consumo inválidos.' using errcode = '22023';
    end if;
    permission := case requested_table_type
        when 'Billar' then 'billiard_tables_consume' else 'dine_in_consume' end;
    perform public.staff_table_require_permission(requested_billar_id, permission);
    perform pg_advisory_xact_lock(hashtext(requested_billar_id));
    perform pg_advisory_xact_lock(hashtext(requested_billar_id));
    perform pg_advisory_xact_lock(hashtext('staff_consumption_request'), hashtext(requested_request_id::text));
    select * into service from public.staff_table_service_requests
    where service_id = requested_service_id and billar_id = requested_billar_id
      and table_type = requested_table_type for update;
    if not found or service.actor_id is distinct from actor
       or service.state not in ('active', 'conflict', 'closed') then
        raise exception 'El servicio no está disponible.' using errcode = '42501';
    end if;

    select * into item from public.staff_table_service_consumptions
    where request_id = requested_request_id for update;
    if not found then
        if exists (
            select 1 from public.staff_table_consumption_cancellations
            where request_id = requested_request_id
        ) then
            raise exception 'El consumo fue retirado tras revisión.'
                using errcode = 'PST05';
        end if;
        if service.state in ('active', 'conflict') then
            perform public.staff_stock_assert_change(
                requested_billar_id,
                '[]'::jsonb,
                jsonb_build_array(jsonb_build_object(
                    'product_id', requested_product_id,
                    'quantity', requested_quantity
                ))
            );
        end if;
        insert into public.staff_table_service_consumptions (
            request_id, service_id, billar_id, actor_id, product_id, product_name,
            quantity, price, recorded_at, late
        ) values (
            requested_request_id, requested_service_id, requested_billar_id, actor,
            requested_product_id, btrim(requested_product_name), requested_quantity,
            requested_price, requested_recorded_at, service.state = 'closed'
        ) on conflict (request_id) do nothing;
        select * into strict item from public.staff_table_service_consumptions
        where request_id = requested_request_id for update;
    end if;
    if item.service_id is distinct from requested_service_id
       or item.billar_id is distinct from requested_billar_id
       or item.actor_id is distinct from actor
       or item.product_id is distinct from requested_product_id
       or item.product_name is distinct from btrim(requested_product_name)
       or item.quantity is distinct from requested_quantity
       or item.price is distinct from requested_price
       or item.recorded_at is distinct from requested_recorded_at then
        raise exception 'El identificador de consumo ya fue utilizado.' using errcode = '23505';
    end if;
    return jsonb_build_object(
        'request_id', item.request_id, 'service_id', item.service_id,
        'billar_id', item.billar_id, 'actor_id', item.actor_id,
        'product_id', item.product_id, 'product_name', item.product_name,
        'quantity', item.quantity, 'price', item.price, 'recorded_at', item.recorded_at,
        'service_state', service.state, 'late', item.late
    );
end;
$$;
revoke all on function public.staff_table_add_consumption(uuid,text,uuid,text,bigint,text,double precision,double precision,timestamptz)
    from public, anon, authenticated;
grant execute on function public.staff_table_add_consumption(uuid,text,uuid,text,bigint,text,double precision,double precision,timestamptz)
    to authenticated;

create or replace function public.staff_table_cancel_unconfirmed_consumption(
    requested_request_id uuid, requested_billar_id text,
    requested_service_id uuid, requested_table_type text,
    requested_product_id bigint, requested_product_name text,
    requested_quantity double precision, requested_price double precision,
    requested_recorded_at timestamptz
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
    actor uuid := auth.uid();
    service public.staff_table_service_requests%rowtype;
    item public.staff_table_service_consumptions%rowtype;
    cancellation public.staff_table_consumption_cancellations%rowtype;
    permission text;
begin
    if requested_request_id is null or requested_service_id is null
       or requested_billar_id is null or btrim(requested_billar_id) = ''
       or requested_table_type is null
       or requested_table_type not in ('Billar', 'Comanda')
       or requested_product_id is null or requested_product_id <= 0
       or requested_product_name is null or length(btrim(requested_product_name)) not between 1 and 255
       or (requested_quantity > 0 and requested_quantity < 'Infinity'::double precision) is not true
       or (requested_price >= 0 and requested_price < 'Infinity'::double precision) is not true
       or requested_recorded_at is null or not isfinite(requested_recorded_at) then
        raise exception 'Datos de revisión inválidos.' using errcode = '22023';
    end if;
    permission := case requested_table_type
        when 'Billar' then 'billiard_tables_consume' else 'dine_in_consume' end;
    perform public.staff_table_require_permission(requested_billar_id, permission);
    perform pg_advisory_xact_lock(hashtext(requested_billar_id));
    perform pg_advisory_xact_lock(hashtext('staff_consumption_request'), hashtext(requested_request_id::text));
    select * into service from public.staff_table_service_requests
    where service_id = requested_service_id and billar_id = requested_billar_id
      and table_type = requested_table_type for update;
    if not found or service.actor_id is distinct from actor then
        raise exception 'El servicio no está disponible.' using errcode = '42501';
    end if;
    select * into item from public.staff_table_service_consumptions
    where request_id = requested_request_id for update;
    if found then
        if item.service_id is distinct from requested_service_id
           or item.billar_id is distinct from requested_billar_id
           or item.actor_id is distinct from actor
           or item.product_id is distinct from requested_product_id
           or item.product_name is distinct from btrim(requested_product_name)
           or item.quantity is distinct from requested_quantity
           or item.price is distinct from requested_price
           or item.recorded_at is distinct from requested_recorded_at then
            raise exception 'El identificador de consumo ya fue utilizado.'
                using errcode = '23505';
        end if;
        return jsonb_build_object(
            'request_id', requested_request_id, 'service_id', requested_service_id,
            'billar_id', requested_billar_id, 'actor_id', actor, 'status', 'confirmed'
        );
    end if;
    insert into public.staff_table_consumption_cancellations (
        request_id, service_id, billar_id, actor_id,
        product_id, product_name, quantity, price, recorded_at
    ) values (
        requested_request_id, requested_service_id, requested_billar_id, actor,
        requested_product_id, btrim(requested_product_name), requested_quantity,
        requested_price, requested_recorded_at
    ) on conflict (request_id) do nothing;
    select * into strict cancellation from public.staff_table_consumption_cancellations
    where request_id = requested_request_id for update;
    if cancellation.service_id is distinct from requested_service_id
       or cancellation.billar_id is distinct from requested_billar_id
       or cancellation.actor_id is distinct from actor
       or cancellation.product_id is distinct from requested_product_id
       or cancellation.product_name is distinct from btrim(requested_product_name)
       or cancellation.quantity is distinct from requested_quantity
       or cancellation.price is distinct from requested_price
       or cancellation.recorded_at is distinct from requested_recorded_at then
        raise exception 'El identificador de consumo ya fue utilizado.'
            using errcode = '23505';
    end if;
    return jsonb_build_object(
        'request_id', requested_request_id, 'service_id', requested_service_id,
        'billar_id', requested_billar_id, 'actor_id', actor, 'status', 'cancelled'
    );
end;
$$;
revoke all on function public.staff_table_cancel_unconfirmed_consumption(uuid,text,uuid,text,bigint,text,double precision,double precision,timestamptz)
    from public, anon, authenticated;
grant execute on function public.staff_table_cancel_unconfirmed_consumption(uuid,text,uuid,text,bigint,text,double precision,double precision,timestamptz)
    to authenticated;

commit;
