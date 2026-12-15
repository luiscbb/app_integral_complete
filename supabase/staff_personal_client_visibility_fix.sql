-- Corrección incremental: no muestra clientes ocupados por otro personal como disponibles.
begin;

do $fix$
declare
    target regprocedure := 'public.staff_personal_account_read(text)'::regprocedure;
    definition text;
    old_filter constant text := $old$where c.billar_id = requested_billar_id;$old$;
    new_filter constant text := $new$where c.billar_id = requested_billar_id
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
      );$new$;
begin
    definition := pg_get_functiondef(target);
    if strpos(definition, old_filter) > 0 then
        if (length(definition) - length(replace(definition, old_filter, '')))
            / length(old_filter) <> 1 then
            raise exception 'Filtro de clientes inesperado en %; no se modifica.', target;
        end if;
        execute replace(definition, old_filter, new_filter);
    elsif strpos(definition, new_filter) = 0 then
        raise exception 'Filtro de clientes no reconocido en %; no se modifica.', target;
    end if;
end;
$fix$;

commit;
