-- Preparation only: these fields do not grant access to POS modules.
-- Server-side authorization must be implemented and verified before enabling
-- the creation or login of staff accounts using these fields.
begin;

set local lock_timeout = '3s';
set local statement_timeout = '30s';

alter table public.business_memberships
    add column if not exists username text,
    add column if not exists full_name text not null default '',
    add column if not exists job_title text not null default '',
    add column if not exists allowed_modules text[] not null default '{}',
    add column if not exists staff_revision bigint not null default 0;

create unique index if not exists business_memberships_username_unique
    on public.business_memberships (username)
    where username is not null;

do $$
begin
    if not exists (
        select 1 from pg_constraint
        where conrelid = 'public.business_memberships'::regclass
          and conname = 'business_memberships_username_format'
    ) then
        alter table public.business_memberships
            add constraint business_memberships_username_format
            check (username is null or username ~ '^[a-z0-9][a-z0-9._-]{2,31}$');
    end if;

    if not exists (
        select 1 from pg_constraint
        where conrelid = 'public.business_memberships'::regclass
          and conname = 'business_memberships_allowed_modules_valid'
    ) then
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
                    'inventory', 'inventory_adjust_stock',
                    'inventory_change_price', 'inventory_toggle_products',
                    'purchases', 'purchases_record',
                    'purchases_history', 'purchases_manage_providers',
                    'purchases_archive_providers', 'purchases_payment_terms',
                    'reports', 'reports_sales', 'reports_purchases',
                    'reports_cash_flow', 'reports_kardex', 'reports_profit',
                    'players', 'players_create', 'settings'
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
                and (not 'purchases_payment_terms' = any(allowed_modules)
                    or 'purchases_record' = any(allowed_modules)
                    or 'purchases' = any(allowed_modules))
                and (not allowed_modules && array[
                    'inventory_adjust_stock', 'inventory_change_price',
                    'inventory_toggle_products'
                ]::text[] or 'inventory' = any(allowed_modules))
                and (not 'players_create' = any(allowed_modules)
                    or 'players' = any(allowed_modules))
            );
    end if;
end;
$$;

commit;
