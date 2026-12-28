-- CINQUEXIA ARTIGIANI - fase 1: profili utenti e ruoli.
-- Migration additiva: nessuna operazione distruttiva.

create extension if not exists pgcrypto;

create type public.user_role as enum ('customer', 'professional', 'super_admin');

create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  role public.user_role not null default 'customer',
  full_name text check (char_length(full_name) <= 120),
  avatar_url text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- Un solo super-amministratore (il proprietario) puo esistere.
create unique index profiles_single_super_admin
  on public.profiles ((role)) where role = 'super_admin';

-- Funzioni di supporto. SECURITY DEFINER per non innescare ricorsione RLS.
create function public.is_super_admin()
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles
    where id = (select auth.uid()) and role = 'super_admin'
  );
$$;

-- Vero solo per le sessioni di amministrazione del database (SQL editor / migration),
-- mai per le richieste provenienti dall'API (ruoli anon/authenticated/service_role).
create function public.is_db_admin_session()
returns boolean
language sql stable
set search_path = ''
as $$ select current_user in ('postgres', 'supabase_admin'); $$;

create function public.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create trigger profiles_touch_updated_at
  before update on public.profiles
  for each row execute function public.touch_updated_at();

-- Il ruolo non puo essere modificato da nessun utente via API.
-- super_admin si assegna solo manualmente dal database (vedi supabase/README.md).
create function public.guard_profile_changes()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    if new.role = 'super_admin' and not public.is_db_admin_session() then
      raise exception 'Il ruolo super_admin non e assegnabile';
    end if;
    return new;
  end if;

  if new.id <> old.id then
    raise exception 'id del profilo non modificabile';
  end if;
  if new.role is distinct from old.role and not public.is_db_admin_session() then
    raise exception 'Il ruolo non e modificabile tramite API';
  end if;
  return new;
end;
$$;

create trigger profiles_guard
  before insert or update on public.profiles
  for each row execute function public.guard_profile_changes();

-- Creazione automatica del profilo alla registrazione: sempre 'customer',
-- ignorando qualunque metadato fornito dal client.
create function public.handle_new_user()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, role, full_name)
  values (
    new.id,
    'customer',
    left(nullif(trim(new.raw_user_meta_data ->> 'full_name'), ''), 120)
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Profili per gli utenti gia esistenti (sempre customer).
insert into public.profiles (id)
select id from auth.users
on conflict (id) do nothing;

alter table public.profiles enable row level security;

create policy profiles_select_own on public.profiles
  for select to authenticated using (id = (select auth.uid()));
create policy profiles_select_admin on public.profiles
  for select to authenticated using (public.is_super_admin());
-- Nessuna policy INSERT/DELETE: i profili nascono dal trigger e seguono auth.users.
create policy profiles_update_own on public.profiles
  for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

revoke all on public.profiles from anon, authenticated;
grant select on public.profiles to authenticated;
grant update (full_name, avatar_url) on public.profiles to authenticated;

revoke all on function public.is_super_admin() from public;
grant execute on function public.is_super_admin() to anon, authenticated;
revoke all on function public.is_db_admin_session() from public;
-- Necessaria ai trigger di guardia, che girano con i privilegi del chiamante.
grant execute on function public.is_db_admin_session() to anon, authenticated;
revoke all on function public.handle_new_user() from public;
