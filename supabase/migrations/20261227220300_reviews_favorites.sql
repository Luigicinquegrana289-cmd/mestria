-- Recensioni e preferiti.

create table public.reviews (
  id uuid primary key default gen_random_uuid(),
  professional_id uuid not null references public.professionals (id) on delete cascade,
  author_id uuid not null references public.profiles (id) on delete cascade,
  rating smallint not null check (rating between 1 and 5),
  comment text check (char_length(comment) <= 2000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (professional_id, author_id)
);
create index reviews_professional_idx on public.reviews (professional_id);
create index reviews_author_idx on public.reviews (author_id);

create table public.favorites (
  user_id uuid not null references public.profiles (id) on delete cascade,
  professional_id uuid not null references public.professionals (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, professional_id)
);
create index favorites_professional_idx on public.favorites (professional_id);

create trigger reviews_touch_updated_at
  before update on public.reviews
  for each row execute function public.touch_updated_at();

-- Il professionista non puo recensire se stesso.
create function public.guard_review_changes()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' and (new.professional_id <> old.professional_id or new.author_id <> old.author_id) then
    raise exception 'professional_id e author_id non modificabili';
  end if;
  if exists (select 1 from public.professionals where id = new.professional_id and owner_id = new.author_id) then
    raise exception 'Non e possibile recensire il proprio profilo';
  end if;
  return new;
end;
$$;
revoke all on function public.guard_review_changes() from public;

create trigger reviews_guard
  before insert or update on public.reviews
  for each row execute function public.guard_review_changes();

-- Aggregati calcolati dal server, non scrivibili dal client.
create function public.refresh_professional_rating()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
declare
  target uuid := coalesce(new.professional_id, old.professional_id);
begin
  update public.professionals p
  set rating_avg = coalesce((select round(avg(rating)::numeric, 2) from public.reviews where professional_id = target), 0),
      review_count = (select count(*) from public.reviews where professional_id = target)
  where p.id = target;
  return null;
end;
$$;
revoke all on function public.refresh_professional_rating() from public;

create trigger reviews_refresh_rating
  after insert or update or delete on public.reviews
  for each row execute function public.refresh_professional_rating();

alter table public.reviews enable row level security;
alter table public.favorites enable row level security;

create policy reviews_select_public on public.reviews
  for select to anon, authenticated using (public.is_professional_approved(professional_id));
create policy reviews_select_own on public.reviews
  for select to authenticated using (author_id = (select auth.uid()));
create policy reviews_select_admin on public.reviews
  for select to authenticated using (public.is_super_admin());
create policy reviews_insert_own on public.reviews
  for insert to authenticated
  with check (author_id = (select auth.uid()) and public.is_professional_approved(professional_id));
create policy reviews_update_own on public.reviews
  for update to authenticated
  using (author_id = (select auth.uid()))
  with check (author_id = (select auth.uid()));
create policy reviews_delete_own on public.reviews
  for delete to authenticated using (author_id = (select auth.uid()));
create policy reviews_delete_admin on public.reviews
  for delete to authenticated using (public.is_super_admin());

create policy favorites_select_own on public.favorites
  for select to authenticated using (user_id = (select auth.uid()));
create policy favorites_insert_own on public.favorites
  for insert to authenticated
  with check (user_id = (select auth.uid()) and public.is_professional_approved(professional_id));
create policy favorites_delete_own on public.favorites
  for delete to authenticated using (user_id = (select auth.uid()));

revoke all on public.reviews, public.favorites from anon, authenticated;
grant select on public.reviews to anon;
grant select, insert, delete on public.reviews to authenticated;
grant update (rating, comment) on public.reviews to authenticated;
grant select, insert, delete on public.favorites to authenticated;
