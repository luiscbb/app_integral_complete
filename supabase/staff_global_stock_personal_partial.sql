-- PREPARACION LOCAL: NO DESPLEGAR.
-- Requiere staff_personal_account_partial.sql y staff_global_stock_partial.sql.
-- Las demas rutas de escritura y cobro aun deben compartir el mismo bloqueo.
begin;

create or replace function public.staff_personal_save_account(
    requested_billar_id text,
    requested_client_key text,
    requested_client_name text,
    requested_items jsonb
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
    item jsonb;
    item_product public.products%rowtype;
    saved public.personal_customer_accounts%rowtype;
    actor uuid := auth.uid();
    existing_actor uuid;
    previous_items jsonb;
begin
    if requested_billar_id is null or btrim(requested_billar_id) = ''
       or requested_client_key is null
       or requested_client_key !~ '^client:[0-9a-f-]{36}$'
       or requested_client_name is null
       or length(btrim(requested_client_name)) not between 1 and 120
       or jsonb_typeof(requested_items) is distinct from 'array'
       or jsonb_array_length(requested_items) > 200 then
        raise exception 'La cuenta personal no es válida.' using errcode = '22023';
    end if;
    if not public.has_staff_module_access(
        requested_billar_id, 'personal_account_consume'
    ) then
        raise exception 'Sin permiso para anotar cuentas personales.'
            using errcode = '42501';
    end if;
    if not exists (
        select 1 from public.personal_clients c
        where c.billar_id = requested_billar_id
          and c.client_id = split_part(requested_client_key, ':', 2)
          and c.is_active
    ) then
        raise exception 'El cliente ya no está disponible.'
            using errcode = '42501';
    end if;

    perform pg_advisory_xact_lock(hashtext(requested_billar_id));
    select a.actor_id, a.items into existing_actor, previous_items
    from public.personal_customer_accounts a
    where a.billar_id = requested_billar_id
      and a.client_key = requested_client_key
    for update;
    if existing_actor is not null
       and existing_actor is distinct from actor
       and not public.has_staff_module_access(
           requested_billar_id, 'personal_account_view_all'
       ) then
        raise exception 'Esta cuenta pertenece a otro personal.'
            using errcode = 'PCA02';
    end if;

    for item in select value from jsonb_array_elements(requested_items)
    loop
        if jsonb_typeof(item) is distinct from 'object'
           or coalesce(item ->> 'product_id', '') !~ '^[0-9]+$'
           or jsonb_typeof(item -> 'quantity') is distinct from 'number'
           or jsonb_typeof(item -> 'price') is distinct from 'number'
           or ((item ->> 'quantity')::double precision > 0
               and (item ->> 'quantity')::double precision < 'Infinity'::double precision)
               is not true
           or ((item ->> 'price')::double precision >= 0
               and (item ->> 'price')::double precision < 'Infinity'::double precision)
               is not true then
            raise exception 'Un consumo no es válido.' using errcode = '22023';
        end if;
        select * into item_product
        from public.products p
        where p.id = (item ->> 'product_id')::bigint
          and p.billar_id = requested_billar_id
          and p.is_active;
        if not found
           or item_product.price is distinct from
              (item ->> 'price')::double precision then
            raise exception 'El producto o precio cambió. Vuelve a consultar.'
                using errcode = 'PCA01';
        end if;
    end loop;

    if jsonb_array_length(requested_items) = 0 then
        delete from public.personal_customer_accounts
        where billar_id = requested_billar_id
          and client_key = requested_client_key;
        return jsonb_build_object(
            'client_key', requested_client_key,
            'client_name', requested_client_name,
            'items', '[]'::jsonb,
            'updated_at', clock_timestamp()
        );
    end if;

    perform public.staff_stock_assert_change(
        requested_billar_id, coalesce(previous_items, '[]'::jsonb), requested_items
    );
    insert into public.personal_customer_accounts (
        billar_id, client_key, client_name, items, updated_at, actor_id
    ) values (
        requested_billar_id, requested_client_key,
        btrim(requested_client_name), requested_items, clock_timestamp(), actor
    )
    on conflict (billar_id, client_key) do update set
        client_name = excluded.client_name,
        items = excluded.items,
        updated_at = excluded.updated_at,
        actor_id = coalesce(existing_actor, actor)
    returning * into saved;
    return to_jsonb(saved);
end;
$$;
revoke all on function public.staff_personal_save_account(text,text,text,jsonb)
    from public, anon, authenticated;
grant execute on function public.staff_personal_save_account(text,text,text,jsonb)
    to authenticated;

commit;
