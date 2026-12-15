-- PREPARACION: requiere staff_module_guards_partial.sql y personal_account.
begin;

alter table public.personal_customer_accounts
    add column if not exists actor_id uuid;
create index if not exists personal_customer_accounts_actor
    on public.personal_customer_accounts (billar_id, actor_id, updated_at desc);

create or replace function public.staff_personal_account_read(
    requested_billar_id text
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
    actor uuid := auth.uid();
    products jsonb;
    clients jsonb;
    accounts jsonb;
    transfer_targets jsonb;
begin
    if requested_billar_id is null or btrim(requested_billar_id) = '' then
        raise exception 'La cuenta personal no es válida.' using errcode = '22023';
    end if;
    if not public.has_staff_module_access(
        requested_billar_id, 'personal_account'
    ) then
        raise exception 'Sin permiso para consultar cuentas personales.'
            using errcode = '42501';
    end if;
    select coalesce(jsonb_agg(jsonb_build_object(
        'id', p.id,
        'cloud_id', p.id::text,
        'barcode', p.barcode,
        'name', p.name,
        'description', coalesce(p.description, ''),
        'price', p.price,
        'stock', greatest(
            0::double precision,
            case
                when p.parent_id is not null then coalesce((
                    select parent.stock::double precision
                        / nullif(p.pieces_per_unit, 0)
                    from public.products parent
                    where parent.id = p.parent_id
                      and parent.billar_id = requested_billar_id
                      and parent.is_active
                      and parent.parent_id is null
                      and parent.is_promo = 0
                      and p.pieces_per_unit > 0
                ), 0::double precision)
                when p.is_promo = 1 then coalesce((
                    select case
                        when count(*) > 0
                         and bool_and(
                             child.id is not null and component.quantity > 0
                         )
                        then greatest(
                            0::double precision,
                            floor(min(
                                child.stock::double precision
                                / nullif(component.quantity, 0)
                            ))
                        )
                        else 0::double precision
                    end
                    from public.promo_items component
                    left join public.products child
                      on child.id = component.child_id
                     and child.billar_id = requested_billar_id
                     and child.is_active
                     and child.parent_id is null
                     and child.is_promo = 0
                    where component.parent_id = p.id
                ), 0::double precision)
                else p.stock::double precision
            end - case when exists (
                select 1 from public.business_memberships m
                where m.user_id = actor
                  and m.billar_id = requested_billar_id
                  and m.role = 'admin'
            ) or public.has_staff_module_access(
                requested_billar_id, 'personal_account_view_all'
            ) then 0::double precision else coalesce((
                select sum((item.value ->> 'quantity')::double precision)
                from public.personal_customer_accounts a
                cross join lateral jsonb_array_elements(a.items) as item(value)
                where a.billar_id = requested_billar_id
                  and a.actor_id is not null
                  and a.actor_id is distinct from actor
                  and item.value ->> 'product_id' = p.id::text
                  and jsonb_typeof(item.value -> 'quantity') = 'number'
            ), 0::double precision) end
        ),
        'image_path', p.image_path,
        'is_promo', p.is_promo,
        'parent_id', p.parent_id,
        'pieces_per_unit', coalesce(p.pieces_per_unit, 1),
        'category', coalesce(p.category, ''),
        'presentation', coalesce(p.presentation, ''),
        'is_active', true
    ) order by p.name, p.id), '[]'::jsonb) into products
    from public.products p
    where p.billar_id = requested_billar_id and p.is_active;

    select coalesce(jsonb_agg(to_jsonb(c) order by c.name, c.client_id), '[]'::jsonb)
        into clients
    from public.personal_clients c
    where c.billar_id = requested_billar_id
      and (
          exists (
              select 1 from public.business_memberships m
              where m.user_id = actor
                and m.billar_id = requested_billar_id
                and m.role = 'admin'
          )
          or public.has_staff_module_access(
              requested_billar_id, 'personal_account_view_all'
          )
          or not exists (
              select 1 from public.personal_customer_accounts a
              where a.billar_id = requested_billar_id
                and a.client_key = 'client:' || c.client_id
                and jsonb_array_length(a.items) > 0
                and a.actor_id is distinct from actor
          )
      );

    select coalesce(jsonb_agg(jsonb_build_object(
        'client_key', a.client_key,
        'client_name', a.client_name,
        'items', a.items,
        'actor_id', a.actor_id,
        'updated_at', a.updated_at
    ) order by a.updated_at desc), '[]'::jsonb) into accounts
    from public.personal_customer_accounts a
    where a.billar_id = requested_billar_id
      and jsonb_array_length(a.items) > 0
      and (
          exists (
              select 1 from public.business_memberships m
              where m.user_id = actor
                and m.billar_id = requested_billar_id
                and m.role = 'admin'
          )
          or public.has_staff_module_access(
              requested_billar_id, 'personal_account_view_all'
          )
          or a.actor_id is null
          or a.actor_id = actor
      );

    select coalesce(jsonb_agg(jsonb_build_object(
        'user_id', m.user_id,
        'username', m.username,
        'full_name', m.full_name,
        'job_title', m.job_title
    ) order by m.full_name, m.username), '[]'::jsonb) into transfer_targets
    from public.business_memberships m
    where public.has_staff_module_access(
          requested_billar_id, 'personal_account_transfer'
      )
      and m.billar_id = requested_billar_id
      and m.user_id is distinct from actor
      and m.role = 'manager'
      and m.is_active
      and not m.must_change_password
      and 'personal_account' = any(m.allowed_modules);

    return jsonb_build_object(
        'billar_id', requested_billar_id,
        'products', products,
        'clients', clients,
        'accounts', accounts,
        'transfer_targets', transfer_targets
    );
end;
$$;
revoke all on function public.staff_personal_account_read(text)
    from public, anon, authenticated;
grant execute on function public.staff_personal_account_read(text)
    to authenticated;

create or replace function public.staff_personal_save_client(
    requested_billar_id text,
    requested_client_id text,
    requested_name text,
    requested_phone text,
    requested_email text,
    requested_notes text
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
    effective_client_id text;
    saved public.personal_clients%rowtype;
begin
    if requested_billar_id is null or btrim(requested_billar_id) = ''
       or requested_name is null or length(btrim(requested_name)) not between 1 and 120
       or requested_phone is null or requested_phone !~ '^[0-9]{0,10}$'
       or requested_email is null or length(requested_email) > 254
       or requested_notes is null or length(requested_notes) > 1000 then
        raise exception 'Los datos del cliente no son válidos.'
            using errcode = '22023';
    end if;
    if not public.has_staff_module_access(
        requested_billar_id, 'personal_account_open'
    ) then
        raise exception 'Sin permiso para administrar cuentas personales.'
            using errcode = '42501';
    end if;
    effective_client_id := coalesce(
        nullif(btrim(requested_client_id), ''),
        gen_random_uuid()::text
    );
    if effective_client_id !~ '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$' then
        raise exception 'El identificador del cliente no es válido.'
            using errcode = '22023';
    end if;
    insert into public.personal_clients (
        billar_id, client_id, name, phone, email, notes, is_active, updated_at
    ) values (
        requested_billar_id, effective_client_id, upper(btrim(requested_name)),
        btrim(requested_phone), lower(btrim(requested_email)),
        btrim(requested_notes), true, clock_timestamp()
    )
    on conflict (billar_id, client_id) do update set
        name = excluded.name,
        phone = excluded.phone,
        email = excluded.email,
        notes = excluded.notes,
        is_active = true,
        updated_at = excluded.updated_at
    returning * into saved;
    return to_jsonb(saved);
end;
$$;
revoke all on function public.staff_personal_save_client(text,text,text,text,text,text)
    from public, anon, authenticated;
grant execute on function public.staff_personal_save_client(text,text,text,text,text,text)
    to authenticated;

create or replace function public.staff_personal_archive_client(
    requested_billar_id text, requested_client_id text
)
returns void language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
begin
    if requested_billar_id is null or btrim(requested_billar_id) = ''
       or requested_client_id is null or requested_client_id = '' then
        raise exception 'El cliente no es válido.' using errcode = '22023';
    end if;
    if not public.has_staff_module_access(
        requested_billar_id, 'personal_account_open'
    ) then
        raise exception 'Sin permiso para administrar cuentas personales.'
            using errcode = '42501';
    end if;
    if exists (
        select 1 from public.personal_customer_accounts a
        where a.billar_id = requested_billar_id
          and a.client_key = 'client:' || requested_client_id
          and jsonb_array_length(a.items) > 0
    ) then
        raise exception 'Cierra primero la cuenta abierta del cliente.'
            using errcode = '55000';
    end if;
    update public.personal_clients
    set is_active = false, updated_at = clock_timestamp()
    where billar_id = requested_billar_id and client_id = requested_client_id;
    if not found then
        raise exception 'No se encontró el cliente.' using errcode = '42501';
    end if;
end;
$$;
revoke all on function public.staff_personal_archive_client(text,text)
    from public, anon, authenticated;
grant execute on function public.staff_personal_archive_client(text,text)
    to authenticated;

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
begin
    if requested_billar_id is null or btrim(requested_billar_id) = ''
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
    select a.actor_id into existing_actor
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
           or (item ->> 'product_id') !~ '^[0-9]+$'
           or jsonb_typeof(item -> 'quantity') is distinct from 'number'
           or jsonb_typeof(item -> 'price') is distinct from 'number'
           or (item ->> 'quantity')::double precision <= 0
           or (item ->> 'price')::double precision < 0 then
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

create or replace function public.staff_personal_transfer_account(
    requested_billar_id text,
    requested_client_key text,
    requested_target_actor_id uuid
)
returns jsonb language plpgsql security definer
set search_path = pg_catalog, public, pg_temp
as $$
declare
    actor uuid := auth.uid();
    account_row public.personal_customer_accounts%rowtype;
begin
    if requested_billar_id is null or btrim(requested_billar_id) = ''
       or requested_client_key !~ '^client:[0-9a-f-]{36}$'
       or requested_target_actor_id is null then
        raise exception 'La transferencia de cuenta no es válida.'
            using errcode = '22023';
    end if;
    if not public.has_staff_module_access(
        requested_billar_id, 'personal_account_transfer'
    ) then
        raise exception 'Sin permiso para pasar cuentas personales.'
            using errcode = '42501';
    end if;
    if requested_target_actor_id = actor then
        raise exception 'Selecciona a otro personal.'
            using errcode = '22023';
    end if;
    if not exists (
        select 1 from public.business_memberships m
        where m.user_id = requested_target_actor_id
          and m.billar_id = requested_billar_id
          and m.role = 'manager'
          and m.is_active
          and not m.must_change_password
          and 'personal_account' = any(m.allowed_modules)
    ) then
        raise exception 'El personal destinatario ya no está disponible.'
            using errcode = '42501';
    end if;

    select * into account_row
    from public.personal_customer_accounts a
    where a.billar_id = requested_billar_id
      and a.client_key = requested_client_key
      and jsonb_array_length(a.items) > 0
    for update;
    if not found then
        raise exception 'La cuenta ya no está abierta.'
            using errcode = '42501';
    end if;
    if account_row.actor_id is not null
       and account_row.actor_id is distinct from actor
       and not public.has_staff_module_access(
           requested_billar_id, 'personal_account_view_all'
       ) then
        raise exception 'Esta cuenta pertenece a otro personal.'
            using errcode = 'PCA02';
    end if;

    update public.personal_customer_accounts
    set actor_id = requested_target_actor_id,
        updated_at = clock_timestamp()
    where billar_id = requested_billar_id
      and client_key = requested_client_key
    returning * into account_row;
    return jsonb_build_object(
        'client_key', account_row.client_key,
        'client_name', account_row.client_name,
        'actor_id', account_row.actor_id,
        'items', account_row.items,
        'updated_at', account_row.updated_at
    );
end;
$$;
revoke all on function public.staff_personal_transfer_account(text,text,uuid)
    from public, anon, authenticated;
grant execute on function public.staff_personal_transfer_account(text,text,uuid)
    to authenticated;

commit;
