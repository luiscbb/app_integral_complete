-- PREPARACION LOCAL: NO DESPLEGAR NI HABILITAR.
-- Requiere staff_global_stock_partial.sql y staff_sale_recording_partial.sql.
-- La ruta original y otras escrituras aun no estan coordinadas.
begin;

create or replace function public.staff_personal_checkout_reserved(
    p_request_id uuid, p_billar_id text, p_sale_type text, p_sale_date text,
    p_payment_method text, p_total double precision, p_paid double precision,
    p_customer_key text, p_items jsonb
)
returns bigint language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
    actor uuid := auth.uid();
    account_row public.personal_customer_accounts%rowtype;
    normalized_items jsonb;
begin
    if actor is null then
        raise exception 'Se requiere una sesión autenticada.' using errcode = '42501';
    end if;
    if p_request_id is null or p_billar_id is null or btrim(p_billar_id) = ''
       or p_sale_type is null or btrim(p_sale_type) = ''
       or p_sale_date is null or btrim(p_sale_date) = ''
       or p_payment_method is null or btrim(p_payment_method) = ''
       or (p_total >= 0 and p_total < 'Infinity'::double precision) is not true
       or (p_paid >= 0 and p_paid < 'Infinity'::double precision) is not true
       or jsonb_typeof(p_items) is distinct from 'array' then
        raise exception 'Datos de venta inválidos.' using errcode = '22023';
    end if;
    if jsonb_array_length(p_items) = 0 then
        raise exception 'La venta debe tener al menos un detalle.' using errcode = '22023';
    end if;
    if p_customer_key is null
       or p_customer_key !~ '^client:[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
       or p_payment_method not in ('Efectivo', 'Tarjeta', 'Transferencia')
       or p_paid + 0.000000001 < p_total then
        raise exception 'No tienes permiso para cobrar esta cuenta personal.' using errcode = '42501';
    end if;
    perform 1 from public.business_memberships membership
    where membership.user_id = actor and membership.billar_id = p_billar_id
      and membership.is_active and not membership.must_change_password
      and membership.role = 'manager' and membership.username is not null
      and 'personal_account' = any(membership.allowed_modules)
    for share;
    if not found or not public.has_staff_module_access(p_billar_id, 'personal_account_charge') then
        raise exception 'No tienes permiso para cobrar esta cuenta personal.' using errcode = '42501';
    end if;
    perform pg_advisory_xact_lock(hashtext(p_billar_id));

    if exists (
        select 1 from public.staff_sale_requests r
        where r.billar_id = p_billar_id and r.request_id = p_request_id and r.completed
    ) then
        return public.record_staff_sale(
            p_request_id, p_billar_id, 'personal_account', p_sale_type, p_sale_date,
            p_payment_method, p_total, p_paid, p_customer_key, p_items
        );
    end if;

    select * into account_row from public.personal_customer_accounts account
    where account.billar_id = p_billar_id and account.client_key = p_customer_key
      and jsonb_array_length(account.items) > 0
    for update;
    if not found then
        raise exception 'La cuenta personal ya no está abierta.' using errcode = 'PST02';
    end if;
    if account_row.actor_id is distinct from actor
       and not public.has_staff_module_access(p_billar_id, 'personal_account_view_all') then
        raise exception 'No puedes cobrar la cuenta de otro personal.' using errcode = '42501';
    end if;
    if p_sale_type <> ('Cuenta personal · ' || account_row.client_name) then
        raise exception 'El cliente de la cuenta cambió.' using errcode = 'PST02';
    end if;
    if not exists (
        select 1 from public.personal_clients client
        where client.billar_id = p_billar_id
          and account_row.client_key = 'client:' || client.client_id and client.is_active
    ) then
        raise exception 'El cliente ya no está disponible.' using errcode = '42501';
    end if;
    select coalesce(jsonb_agg(jsonb_build_object(
        'product_id', (item.value ->> 'product_id')::bigint,
        'product_name', item.value ->> 'product_name',
        'quantity', (item.value ->> 'quantity')::numeric,
        'price_at_sale', (item.value ->> 'price')::numeric
    ) order by item.ordinality), '[]'::jsonb) into normalized_items
    from jsonb_array_elements(account_row.items) with ordinality item(value, ordinality);
    if normalized_items is distinct from p_items then
        raise exception 'Los consumos cambiaron; vuelve a consultar la cuenta.' using errcode = 'PST02';
    end if;
    perform public.staff_stock_assert_reserved_checkout(p_billar_id, account_row.items);
    return public.record_staff_sale(
        p_request_id, p_billar_id, 'personal_account', p_sale_type, p_sale_date,
        p_payment_method, p_total, p_paid, p_customer_key, p_items
    );
end;
$$;
revoke all on function public.staff_personal_checkout_reserved(
    uuid,text,text,text,text,double precision,double precision,text,jsonb
) from public, anon, authenticated;
commit;
