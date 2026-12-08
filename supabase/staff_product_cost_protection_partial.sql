-- Draft only. Do not deploy independently: existing staff clients still read
-- products directly and must first migrate to the protected catalog.
begin;

drop policy if exists staff_products_select on public.products;
create policy staff_products_select on public.products
as restrictive for select to authenticated
using (public.can_access_inventory(billar_id, true));

revoke all on function public.read_staff_product_catalog(text, text, bigint, boolean)
    from public, anon, authenticated;
grant execute on function public.read_staff_product_catalog(text, text, bigint, boolean)
    to authenticated;

commit;
