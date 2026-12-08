-- Corrección incremental: conserva las funciones y concesiones existentes.
begin;

do $fix$
declare
    target regprocedure;
    definition text;
    old_filter constant text := 'p.is_active in (1, 2)';
    new_filter constant text := 'p.is_active';
begin
    if not exists (
        select 1 from pg_attribute
        where attrelid = 'public.products'::regclass
          and attname = 'is_active' and atttypid = 'boolean'::regtype
          and not attisdropped
    ) then
        raise exception 'products.is_active no es boolean; no se aplica la corrección.';
    end if;

    foreach target in array array[
        'public.staff_personal_account_read(text)'::regprocedure,
        'public.staff_personal_save_account(text,text,text,jsonb)'::regprocedure
    ] loop
        definition := pg_get_functiondef(target);
        if strpos(definition, old_filter) > 0 then
            if (length(definition) - length(replace(definition, old_filter, '')))
                / length(old_filter) <> 1 then
                raise exception 'Filtro inesperado en %; no se modifica.', target;
            end if;
            execute replace(definition, old_filter, new_filter);
        elsif strpos(definition, new_filter) = 0 then
            raise exception 'Filtro no reconocido en %; no se modifica.', target;
        end if;
    end loop;
end;
$fix$;

commit;
