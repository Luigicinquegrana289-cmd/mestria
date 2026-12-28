-- Categorie, professionisti, aree di servizio e immagini.

create type public.professional_status as enum ('pending', 'approved', 'rejected');

create table public.categories (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  name text not null check (char_length(name) between 1 and 80),
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);

create table public.professionals (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null unique references public.profiles (id) on delete cascade,
  slug text not null unique check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),
  business_name text not null check (char_length(business_name) between 2 and 120),
  description text check (char_length(description) <= 4000),
  phone text check (char_length(phone) <= 30),
  whatsapp text check (char_length(whatsapp) <= 30),
  website text check (char_length(website) <= 255),
  city text not null check (char_length(city) <= 120),
  postal_code text check (char_length(postal_code) <= 10),
  status public.professional_status not null default 'pending',
  rejection_reason text,
  submitted_at timestamptz not null default now(),
  approved_at timestamptz,
  approved_by uuid references public.profiles (id),
  rating_avg numeric(3,2) not null default 0,
  review_count integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint approved_has_timestamp check (status <> 'approved' or approved_at is not null)
);
create index professionals_status_idx on public.professionals (status);
create index professionals_city_idx on public.professionals (lower(city));

-- Dati sensibili separati: mai esposti pubblicamente.
create table public.professional_private (
  professional_id uuid primary key references public.professionals (id) on delete cascade,
  vat_number text check (char_length(vat_number) <= 20),
  contact_email text check (char_length(contact_email) <= 255),
  updated_at timestamptz not null default now()
);

create table public.professional_categories (
  professional_id uuid not null references public.professionals (id) on delete cascade,
  category_id uuid not null references public.categories (id) on delete restrict,
  primary key (professional_id, category_id)
);
create index professional_categories_category_idx on public.professional_categories (category_id);

create table public.service_areas (
  id uuid primary key default gen_random_uuid(),
  professional_id uuid not null references public.professionals (id) on delete cascade,
  region text check (char_length(region) <= 80),
  province text check (char_length(province) <= 80),
  city text check (char_length(city) <= 120),
  postal_code text check (char_length(postal_code) <= 10),
  created_at timestamptz not null default now(),
  check (coalesce(region, province, city, postal_code) is not null)
);
create index service_areas_professional_idx on public.service_areas (professional_id);
create index service_areas_city_idx on public.service_areas (lower(city));

create table public.professional_images (
  id uuid primary key default gen_random_uuid(),
  professional_id uuid not null references public.professionals (id) on delete cascade,
  storage_path text not null check (char_length(storage_path) <= 500),
  alt_text text check (char_length(alt_text) <= 200),
  sort_order integer not null default 0,
  is_cover boolean not null default false,
  created_at timestamptz not null default now()
);
create index professional_images_professional_idx on public.professional_images (professional_id);
create unique index professional_images_one_cover
  on public.professional_images (professional_id) where is_cover;

create trigger professionals_touch_updated_at
  before update on public.professionals
  for each row execute function public.touch_updated_at();

-- Helper: proprietario del professionista.
create function public.owns_professional(p_id uuid)
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.professionals
    where id = p_id and owner_id = (select auth.uid())
  );
$$;

create function public.is_professional_approved(p_id uuid)
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.professionals where id = p_id and status = 'approved'
  );
$$;

revoke all on function public.owns_professional(uuid) from public;
revoke all on function public.is_professional_approved(uuid) from public;
grant execute on function public.owns_professional(uuid), public.is_professional_approved(uuid)
  to anon, authenticated;

-- Regole sul ciclo di vita: solo il super-amministratore (o il DB admin) cambia stato.
create function public.guard_professional_changes()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if not public.is_db_admin_session() then
      new.status := 'pending';
      new.approved_at := null;
      new.approved_by := null;
      new.rejection_reason := null;
      new.rating_avg := 0;
      new.review_count := 0;
      new.submitted_at := now();
    end if;
    return new;
  end if;

  if new.owner_id <> old.owner_id or new.id <> old.id then
    raise exception 'owner_id e id non modificabili';
  end if;

  if public.is_db_admin_session() then
    null;
  elsif public.is_super_admin() then
    if new.rating_avg <> old.rating_avg or new.review_count <> old.review_count then
      raise exception 'Valutazioni non modificabili manualmente';
    end if;
  else
    if new.rating_avg <> old.rating_avg or new.review_count <> old.review_count
       or new.approved_at is distinct from old.approved_at
       or new.approved_by is distinct from old.approved_by
       or new.rejection_reason is distinct from old.rejection_reason then
      raise exception 'Campi riservati all''amministratore';
    end if;
    -- Il proprietario puo solo ripresentare un profilo rifiutato.
    if new.status is distinct from old.status
       and not (old.status = 'rejected' and new.status = 'pending') then
      raise exception 'Cambio di stato non consentito';
    end if;
    if new.status = 'pending' and old.status = 'rejected' then
      new.submitted_at := now();
    end if;
  end if;

  if new.status = 'approved' and old.status <> 'approved' then
    new.approved_at := coalesce(new.approved_at, now());
    new.approved_by := coalesce(new.approved_by, (select auth.uid()));
    new.rejection_reason := null;
  end if;
  return new;
end;
$$;

create trigger professionals_guard
  before insert or update on public.professionals
  for each row execute function public.guard_professional_changes();

-- Chi registra un profilo professionale passa da customer a professional
-- (mai a super_admin).
create function public.promote_owner_to_professional()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
begin
  update public.profiles set role = 'professional'
  where id = new.owner_id and role = 'customer';
  return new;
end;
$$;
revoke all on function public.promote_owner_to_professional() from public;

create trigger professionals_promote_owner
  after insert on public.professionals
  for each row execute function public.promote_owner_to_professional();

-- RLS
alter table public.categories enable row level security;
alter table public.professionals enable row level security;
alter table public.professional_private enable row level security;
alter table public.professional_categories enable row level security;
alter table public.service_areas enable row level security;
alter table public.professional_images enable row level security;

-- categories: lettura pubblica, scrittura solo super-admin
create policy categories_select_all on public.categories
  for select to anon, authenticated using (true);
create policy categories_admin_insert on public.categories
  for insert to authenticated with check (public.is_super_admin());
create policy categories_admin_update on public.categories
  for update to authenticated using (public.is_super_admin()) with check (public.is_super_admin());
create policy categories_admin_delete on public.categories
  for delete to authenticated using (public.is_super_admin());

-- professionals: pubblici solo se approved
create policy professionals_select_public on public.professionals
  for select to anon, authenticated using (status = 'approved');
create policy professionals_select_owner on public.professionals
  for select to authenticated using (owner_id = (select auth.uid()));
create policy professionals_select_admin on public.professionals
  for select to authenticated using (public.is_super_admin());
create policy professionals_insert_owner on public.professionals
  for insert to authenticated
  with check (owner_id = (select auth.uid()) and status = 'pending');
create policy professionals_update_owner on public.professionals
  for update to authenticated
  using (owner_id = (select auth.uid()))
  with check (owner_id = (select auth.uid()));
create policy professionals_update_admin on public.professionals
  for update to authenticated
  using (public.is_super_admin()) with check (public.is_super_admin());
-- Nessuna DELETE via API.

-- professional_private: solo proprietario e super-admin
create policy professional_private_owner_all on public.professional_private
  for all to authenticated
  using (public.owns_professional(professional_id))
  with check (public.owns_professional(professional_id));
create policy professional_private_admin_select on public.professional_private
  for select to authenticated using (public.is_super_admin());

-- tabelle figlie: lettura se genitore approved, scrittura solo proprietario
create policy professional_categories_select on public.professional_categories
  for select to anon, authenticated
  using (public.is_professional_approved(professional_id)
         or public.owns_professional(professional_id) or public.is_super_admin());
create policy professional_categories_owner_insert on public.professional_categories
  for insert to authenticated with check (public.owns_professional(professional_id));
create policy professional_categories_owner_delete on public.professional_categories
  for delete to authenticated using (public.owns_professional(professional_id));

create policy service_areas_select on public.service_areas
  for select to anon, authenticated
  using (public.is_professional_approved(professional_id)
         or public.owns_professional(professional_id) or public.is_super_admin());
create policy service_areas_owner_insert on public.service_areas
  for insert to authenticated with check (public.owns_professional(professional_id));
create policy service_areas_owner_update on public.service_areas
  for update to authenticated
  using (public.owns_professional(professional_id))
  with check (public.owns_professional(professional_id));
create policy service_areas_owner_delete on public.service_areas
  for delete to authenticated using (public.owns_professional(professional_id));

create policy professional_images_select on public.professional_images
  for select to anon, authenticated
  using (public.is_professional_approved(professional_id)
         or public.owns_professional(professional_id) or public.is_super_admin());
create policy professional_images_owner_insert on public.professional_images
  for insert to authenticated with check (public.owns_professional(professional_id));
create policy professional_images_owner_update on public.professional_images
  for update to authenticated
  using (public.owns_professional(professional_id))
  with check (public.owns_professional(professional_id));
create policy professional_images_owner_delete on public.professional_images
  for delete to authenticated using (public.owns_professional(professional_id));

-- Privilegi minimi (difesa in profondita oltre a RLS)
revoke all on public.categories, public.professionals, public.professional_private,
  public.professional_categories, public.service_areas, public.professional_images
  from anon, authenticated;
grant select on public.categories, public.professionals, public.professional_categories,
  public.service_areas, public.professional_images to anon;
grant select, insert, update, delete on public.categories to authenticated;
grant select, insert on public.professionals to authenticated;
grant update (business_name, description, phone, whatsapp, website, city, postal_code,
  slug, status) on public.professionals to authenticated;
grant select, insert, update, delete on public.professional_private to authenticated;
grant select, insert, delete on public.professional_categories to authenticated;
grant select, insert, update, delete on public.service_areas, public.professional_images
  to authenticated;
-- Questi campi sono protetti dal trigger guard_professional_changes: solo il super-admin li modifica.
grant update (rejection_reason, approved_at, approved_by) on public.professionals to authenticated;

-- Categorie iniziali (dati di catalogo, non sensibili)
insert into public.categories (slug, name, sort_order) values
  ('idraulico', 'Idraulico', 10),
  ('elettricista', 'Elettricista', 20),
  ('muratore', 'Muratore', 30),
  ('imbianchino', 'Imbianchino', 40),
  ('falegname', 'Falegname', 50),
  ('fabbro', 'Fabbro', 60),
  ('giardiniere', 'Giardiniere', 70),
  ('climatizzazione', 'Tecnico climatizzazione', 80)
on conflict (slug) do nothing;
