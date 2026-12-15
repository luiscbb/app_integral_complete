-- Normalize ordinary-product presentation counts for the Android staff catalog.
-- Does not modify product rows, stock, sales, or inventory revisions.
begin;

do $preflight$
begin
    if to_regclass('public.products') is null
       or to_regclass('public.promo_items') is null
       or to_regprocedure('public.has_staff_module_access(text,text)') is null then
        raise exception 'Faltan dependencias del catálogo de personal.';
    end if;
    if not exists (
        select 1 from pg_attribute
        where attrelid = 'public.products'::regclass
          and attname = 'image_path' and attnum > 0 and not attisdropped
    ) or not exists (
        select 1 from pg_attribute
        where attrelid = 'public.products'::regclass
          and attname = 'stock_revision' and attnum > 0 and not attisdropped
    ) then
        raise exception 'Faltan columnas requeridas del catálogo; no se modifica.';
    end if;
end;
$preflight$;

alter table public.products
    add column if not exists stock_revision bigint not null default 0;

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
set search_path = pg_catalog, public, pg_temp
as $$
begin
    if p_billar_id is null or btrim(p_billar_id) = ''
       or not (
           public.has_staff_module_access(p_billar_id, 'quick_sale')
           or (
               public.has_staff_module_access(p_billar_id, 'billiard_tables')
               and public.has_staff_module_access(p_billar_id, 'billiard_tables_consume')
           )
           or (
               public.has_staff_module_access(p_billar_id, 'dine_in')
               and public.has_staff_module_access(p_billar_id, 'dine_in_consume')
           )
           or (
               public.has_staff_module_access(p_billar_id, 'personal_account')
               and public.has_staff_module_access(p_billar_id, 'personal_account_consume')
           )
       ) then
        raise exception 'No tienes permiso para consultar productos de venta.'
            using errcode = '42501';
    end if;

    return query
    select product.id, product.billar_id, product.barcode, product.name,
           product.description, product.price::double precision,
           case
               when product.parent_id is not null then coalesce((
                   select parent.stock::double precision
                       / nullif(product.                       pieces_per_unit, 0)
                   from public.products parent
                   where parent.id = product.parent_id
                     and parent.billar_id = p_billar_id
                     and parent.is_active
                     and parent.parent_id is null
                     and parent.is_promo = 0
                     and product.pieces_per_unit > 0
               ), 0::double precision)
               when product.is_promo = 1 then promo.available_stock
               else product.stock::double precision
           end,
           product.image_path, product.is_promo,
           product.parent_id,
           case
               when product.parent_id is null then 1
               else product.pieces_per_unit
           end,
           product.category, product.presentation,
           product.stock::double precision, product.stock_revision,
           coalesce(promo.components, '[]'::jsonb)
    from public.products product
    left join lateral (
        select
            case
                when bool_and(child.id is not null and grouped.valid_quantity)
                then greatest(
                    0::double precision,
                    floor(min(
                        child.stock::double precision
                        / nullif(grouped.quantity, 0)
                    ))
                )
                else 0::double precision
            end as available_stock,
            case
                when bool_and(child.id is not null and grouped.valid_quantity)
                then jsonb_agg(jsonb_build_object(
                    'product_id', grouped.child_id,
                    'quantity', grouped.quantity
                ) order by grouped.child_id)
                else '[]'::jsonb
            end as components
        from (
            select component.child_id,
                   sum(component.quantity) as quantity,
                   bool_and(component.quantity > 0) as valid_quantity
            from public.promo_items component
            where component.parent_id = product.id
            group by component.child_id
        ) grouped
        left join public.products child
          on child.id = grouped.child_id
         and child.billar_id = p_billar_id
         and child.is_active
         and child.parent_id is null
         and child.is_promo = 0
    ) promo on product.is_promo = 1
    where product.billar_id = p_billar_id and product.is_active
      and (product.parent_id is null or product.pieces_per_unit > 0)
    order by product.id;
end;
$$;

revoke all on function public.staff_sale_products(text)
    from public, anon, authenticated;
grant execute on function public.staff_sale_products(text) to authenticated;

notify pgrst, 'reload schema';
commit;
