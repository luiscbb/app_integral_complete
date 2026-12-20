-- PREPARACION LOCAL: NO DESPLEGAR NI HABILITAR.
-- Requiere staff_global_stock_partial.sql y staff_table_checkout_partial.sql.
-- La ruta anterior, las escrituras legacy y los demas cobros aun no estan
-- coordinados; esta funcion no se concede a authenticated.
begin;

create or replace function public.staff_table_checkout_reserved(
    requested_request_id uuid, requested_billar_id text, requested_table_type text,
    requested_service_id uuid, expected_revision bigint,
    expected_time_cost double precision, expected_total double precision,
    payment_method text, paid double precision
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
    permission text;
    own_items jsonb;
begin
    if auth.uid() is null or requested_request_id is null or requested_service_id is null
       or requested_billar_id is null or btrim(requested_billar_id) = ''
       or requested_table_type is null or requested_table_type not in ('Billar', 'Comanda')
       or expected_revision is null or expected_revision < 0
       or (expected_time_cost >= 0 and expected_time_cost < 'Infinity'::double precision) is not true
       or (expected_total >= 0 and expected_total < 'Infinity'::double precision) is not true
       or payment_method is null or payment_method not in ('Efectivo', 'Tarjeta', 'Transferencia')
       or (paid >= 0 and paid < 'Infinity'::double precision) is not true then
        raise exception 'Datos de cobro inválidos.' using errcode = '22023';
    end if;
    permission := case requested_table_type
        when 'Billar' then 'billiard_tables_charge' else 'dine_in_charge' end;
    perform public.staff_table_require_permission(requested_billar_id, permission);
    perform pg_advisory_xact_lock(hashtext(requested_billar_id));

    if exists (
        select 1 from public.staff_table_checkout_requests r
        where r.request_id = requested_request_id and r.receipt is not null
    ) then
        return public.staff_table_checkout(
            requested_request_id, requested_billar_id, requested_table_type,
            requested_service_id, expected_revision, expected_time_cost,
            expected_total, payment_method, paid
        );
    end if;

    perform 1 from public.staff_table_service_requests s
    where s.service_id = requested_service_id and s.billar_id = requested_billar_id
      and s.table_type = requested_table_type and s.state = 'active'
    for update;
    if not found then
        raise exception 'El servicio activo no está disponible.' using errcode = '42501';
    end if;
    if exists (
        select 1 from public.staff_table_service_consumptions c
        where c.billar_id = requested_billar_id and c.service_id = requested_service_id
          and c.late
    ) then
        raise exception 'El servicio tiene consumos tardíos que requieren revisión.'
            using errcode = 'PST01';
    end if;
    select coalesce(jsonb_agg(jsonb_build_object(
        'product_id', c.product_id, 'quantity', c.quantity
    )), '[]'::jsonb) into own_items
    from public.staff_table_service_consumptions c
    where c.billar_id = requested_billar_id
      and c.service_id = requested_service_id and not c.late;
    perform public.staff_stock_assert_reserved_checkout(requested_billar_id, own_items);

    return public.staff_table_checkout(
        requested_request_id, requested_billar_id, requested_table_type,
        requested_service_id, expected_revision, expected_time_cost,
        expected_total, payment_method, paid
    );
end;
$$;
revoke all on function public.staff_table_checkout_reserved(
    uuid,text,text,uuid,bigint,double precision,double precision,text,double precision
) from public, anon, authenticated;
commit;
