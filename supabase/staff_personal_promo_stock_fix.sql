-- Corrección incremental: devuelve existencias vendibles para promociones y presentaciones.
begin;

do $fix$
declare
    target regprocedure := 'public.staff_personal_account_read(text)'::regprocedure;
    definition text;
    old_expression constant text := $old$'stock', p.stock,$old$;
    new_expression constant text := $new$'stock', case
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
        end,$new$;
begin
    if to_regclass('public.promo_items') is null then
        raise exception 'Falta public.promo_items; no se aplica el cambio.';
    end if;
    definition := pg_get_functiondef(target);
    if strpos(definition, old_expression) > 0 then
        if (length(definition) - length(replace(definition, old_expression, '')))
            / length(old_expression) <> 1 then
            raise exception 'Expresión de stock inesperada en %; no se modifica.', target;
        end if;
        execute replace(definition, old_expression, new_expression);
    elsif strpos(definition, new_expression) = 0 then
        raise exception 'Expresión de stock no reconocida en %; no se modifica.', target;
    end if;
end;
$fix$;

commit;
