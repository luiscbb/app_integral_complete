begin;

alter table public.business_memberships
    drop constraint if exists business_memberships_allowed_modules_valid;
alter table public.business_memberships
    add constraint business_memberships_allowed_modules_valid
    check (
        allowed_modules <@ array[
            'quick_sale', 'billiard_tables', 'dine_in',
            'billiard_tables_open', 'billiard_tables_consume',
            'billiard_tables_charge', 'billiard_tables_view_all',
            'dine_in_open', 'dine_in_consume',
            'dine_in_charge', 'dine_in_view_all',
            'personal_account', 'personal_account_open',
            'personal_account_consume', 'personal_account_charge',
            'personal_account_view_all', 'personal_account_transfer',
            'inventory', 'inventory_adjust_stock', 'inventory_change_price',
            'inventory_toggle_products', 'purchases', 'purchases_record',
            'purchases_history', 'purchases_manage_providers',
            'purchases_archive_providers', 'purchases_payment_terms',
            'reports', 'reports_sales',
            'reports_purchases', 'reports_cash_flow', 'reports_kardex',
            'reports_profit', 'players', 'players_create', 'settings'
        ]::text[]
        and array_position(allowed_modules, null) is null
        and ('billiard_tables' = any(allowed_modules)) is not distinct from (
            allowed_modules && array[
                'billiard_tables_open', 'billiard_tables_consume',
                'billiard_tables_charge', 'billiard_tables_view_all'
            ]::text[]
        )
        and ('dine_in' = any(allowed_modules)) is not distinct from (
            allowed_modules && array[
                'dine_in_open', 'dine_in_consume',
                'dine_in_charge', 'dine_in_view_all'
            ]::text[]
        )
        and ('personal_account' = any(allowed_modules)) is not distinct from (
            allowed_modules && array[
                'personal_account_open', 'personal_account_consume',
                'personal_account_charge', 'personal_account_view_all',
                'personal_account_transfer'
            ]::text[]
        )
        and (not 'players_create' = any(allowed_modules)
            or 'players' = any(allowed_modules))
        and (not 'purchases_payment_terms' = any(allowed_modules)
            or 'purchases_record' = any(allowed_modules)
            or 'purchases' = any(allowed_modules))
        and (not allowed_modules && array[
            'inventory_adjust_stock', 'inventory_change_price',
            'inventory_toggle_products'
        ]::text[] or 'inventory' = any(allowed_modules))
    );

create or replace function public.update_staff_account(
    p_actor_id uuid,
    p_billar_id text,
    p_user_id uuid,
    p_full_name text,
    p_job_title text,
    p_modules text[],
    p_is_active boolean,
    p_expected_revision bigint
)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
    staff_row public.business_memberships%rowtype;
    normalized_modules text[];
    previous jsonb;
begin
    if p_actor_id is null or p_user_id is null or p_actor_id = p_user_id
       or p_billar_id is null or btrim(p_billar_id) = ''
       or p_full_name is null or length(btrim(p_full_name)) not between 1 and 120
       or p_job_title is null or length(btrim(p_job_title)) not between 1 and 80
       or p_modules is null or cardinality(p_modules) = 0
       or array_position(p_modules, null) is not null
       or not p_modules <@ array[
           'quick_sale', 'billiard_tables', 'billiard_tables_open',
           'billiard_tables_consume', 'billiard_tables_charge',
           'billiard_tables_view_all', 'dine_in', 'dine_in_open',
           'dine_in_consume', 'dine_in_charge', 'dine_in_view_all',
           'personal_account', 'personal_account_open',
           'personal_account_consume', 'personal_account_charge',
           'personal_account_view_all', 'personal_account_transfer',
           'inventory', 'inventory_adjust_stock', 'inventory_change_price',
           'inventory_toggle_products', 'purchases', 'purchases_record', 'purchases_history',
           'purchases_manage_providers', 'purchases_archive_providers',
           'purchases_payment_terms', 'reports', 'reports_purchases', 'reports_sales',
           'reports_cash_flow', 'reports_kardex', 'reports_profit',
           'players', 'players_create', 'settings'
       ]::text[]
       or ('billiard_tables' = any(p_modules)) is distinct from (
           p_modules && array[
               'billiard_tables_open', 'billiard_tables_consume',
               'billiard_tables_charge', 'billiard_tables_view_all'
           ]::text[]
       )
       or ('dine_in' = any(p_modules)) is distinct from (
           p_modules && array[
               'dine_in_open', 'dine_in_consume',
               'dine_in_charge', 'dine_in_view_all'
           ]::text[]
       )
       or ('personal_account' = any(p_modules)) is distinct from (
           p_modules && array[
               'personal_account_open', 'personal_account_consume',
               'personal_account_charge', 'personal_account_view_all',
               'personal_account_transfer'
           ]::text[]
       )
       or (p_modules && array[
           'inventory_adjust_stock', 'inventory_change_price',
           'inventory_toggle_products'
       ]::text[] and not 'inventory' = any(p_modules))
       or ('players_create' = any(p_modules) and not 'players' = any(p_modules))
       or p_is_active is null or p_expected_revision is null or p_expected_revision < 0 then
        raise exception 'Datos de personal inválidos.' using errcode = '22023';
    end if;

    perform 1 from public.business_memberships membership
    where membership.user_id = p_actor_id and membership.billar_id = p_billar_id
      and membership.is_active and not membership.must_change_password
      and membership.role = 'admin'
    for share;
    if not found then
        raise exception 'Solo un administrador activo puede gestionar personal.'
            using errcode = '42501';
    end if;

    select * into staff_row from public.business_memberships
    where user_id = p_user_id and billar_id = p_billar_id
      and role = 'manager' and username is not null
    for update;
    if not found then
        raise exception 'No se encontró la cuenta de personal.' using errcode = '42501';
    end if;
    select array_agg(distinct module order by module) into normalized_modules
    from unnest(p_modules) module;

    if staff_row.full_name is distinct from btrim(p_full_name)
       or staff_row.job_title is distinct from btrim(p_job_title)
       or (select array_agg(distinct module order by module)
           from unnest(staff_row.allowed_modules) module) is distinct from normalized_modules
       or staff_row.is_active is distinct from p_is_active then
        if staff_row.staff_revision <> p_expected_revision then
            raise exception 'La cuenta cambió. Actualiza la información antes de modificarla.'
                using errcode = '40001';
        end if;
        previous := jsonb_build_object(
            'full_name', staff_row.full_name, 'job_title', staff_row.job_title,
            'modules', to_jsonb(staff_row.allowed_modules), 'is_active', staff_row.is_active
        );
        update public.business_memberships
        set full_name = btrim(p_full_name),
            job_title = btrim(p_job_title),
            allowed_modules = normalized_modules,
            is_active = p_is_active,
            staff_revision = staff_revision + 1
        where user_id = p_user_id and billar_id = p_billar_id
        returning * into staff_row;

        insert into public.staff_account_audit (
            billar_id, actor_id, target_user_id, event_type, details
        ) values (
            p_billar_id, p_actor_id, p_user_id, 'update',
            jsonb_build_object(
                'before', previous,
                'after', jsonb_build_object(
                    'full_name', staff_row.full_name, 'job_title', staff_row.job_title,
                    'modules', to_jsonb(staff_row.allowed_modules), 'is_active', staff_row.is_active
                )
            )
        );
    end if;
    return jsonb_build_object(
        'user_id', staff_row.user_id, 'billar_id', staff_row.billar_id,
        'username', staff_row.username, 'full_name', staff_row.full_name,
        'job_title', staff_row.job_title, 'allowed_modules', to_jsonb(staff_row.allowed_modules),
        'is_active', staff_row.is_active, 'must_change_password', staff_row.must_change_password,
        'staff_revision', staff_row.staff_revision
    );
end;
$$;

revoke all on function public.update_staff_account(
    uuid, text, uuid, text, text, text[], boolean, bigint
) from public, anon, authenticated;
grant execute on function public.update_staff_account(
    uuid, text, uuid, text, text, text[], boolean, bigint
) to service_role;

commit;
