-- Incremental, idempotent fix: subtract other staff's open personal-account
-- quantities from the stock shown to this staff member, without exposing accounts.
begin;

do $fix$
declare
    target regprocedure := 'public.staff_personal_account_read(text)'::regprocedure;
    definition text;
    old_stock constant text := $pattern$'stock', case[\s\S]*?\r?\n        end,\r?\n        'image_path'$pattern$;
    new_stock constant text := $replacement$'stock', greatest(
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
        'image_path'$replacement$;
begin
    definition := pg_get_functiondef(target);
    if definition ~ old_stock then
        if (select count(*) from regexp_matches(definition, old_stock, 'g')) <> 1 then
            raise exception 'Expresion de stock inesperada en %; no se modifica.', target;
        end if;
        execute regexp_replace(definition, old_stock, new_stock, 'g');
    elsif strpos(definition, 'a.actor_id is not null') = 0
       or strpos(definition, 'personal_account_view_all') = 0 then
        raise exception 'Expresion de stock no reconocida en %; no se modifica.', target;
    end if;
end;
$fix$;

commit;
