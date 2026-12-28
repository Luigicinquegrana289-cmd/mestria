-- P1: author_id delle recensioni mai esposto pubblicamente.
-- anon e authenticated leggono solo le colonne pubbliche (stesso schema usato per professionals
-- nella migration 5). Il frontend deve selezionare colonne esplicite, mai select *.
-- Le proprie recensioni si leggono con my_reviews(); la moderazione con admin_list_reviews().
-- La visibilita pubblica delle righe resta governata dalla policy reviews_select_public.

revoke select on public.reviews from anon, authenticated;
grant select (id, professional_id, rating, comment, created_at, updated_at)
  on public.reviews to anon, authenticated;

create function public.my_reviews()
returns setof public.reviews
language sql stable security definer
set search_path = ''
as $$
  select r.* from public.reviews r
  where r.author_id = (select auth.uid())
  order by r.created_at desc;
$$;

create function public.admin_list_reviews(p_professional_id uuid default null)
returns setof public.reviews
language plpgsql stable security definer
set search_path = ''
as $$
begin
  if not public.is_super_admin() then
    raise exception 'Operazione riservata al super-amministratore' using errcode = '42501';
  end if;
  return query
    select r.* from public.reviews r
    where p_professional_id is null or r.professional_id = p_professional_id
    order by r.created_at desc;
end;
$$;

revoke all on function public.my_reviews(), public.admin_list_reviews(uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.my_reviews(), public.admin_list_reviews(uuid) to authenticated;
