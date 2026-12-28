-- P3 + P4 (parte 2): ri-moderazione delle modifiche sensibili e sospensione non aggirabile.
-- Richiede la migration 20261227220800 (valore 'suspended' dell'enum).
-- Le policy RLS e i privilegi esistenti non cambiano: qui si estendono solo guard e RPC.

-- 1) Guard su professionals ---------------------------------------------------------------
-- Rispetto alla versione originale (migration 2) aggiunge, solo per chi non e super-admin/DB admin:
--  * profilo 'suspended': nessuna modifica dei campi pubblici;
--  * profilo 'approved': una modifica dei campi pubblici lo riporta a 'pending' (invisibile
--    finche il super-admin non lo riapprova).
create or replace function public.guard_professional_changes()
returns trigger
language plpgsql
set search_path = ''
as $$
declare
  public_fields_changed boolean;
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
    -- Il proprietario puo solo ripresentare un profilo rifiutato (mai uno sospeso).
    if new.status is distinct from old.status
       and not (old.status = 'rejected' and new.status = 'pending') then
      raise exception 'Cambio di stato non consentito';
    end if;
    if new.status = 'pending' and old.status = 'rejected' then
      new.submitted_at := now();
    end if;

    public_fields_changed :=
      new.business_name is distinct from old.business_name
      or new.slug is distinct from old.slug
      or new.description is distinct from old.description
      or new.phone is distinct from old.phone
      or new.whatsapp is distinct from old.whatsapp
      or new.website is distinct from old.website
      or new.city is distinct from old.city
      or new.postal_code is distinct from old.postal_code
      or new.years_experience is distinct from old.years_experience
      or new.services is distinct from old.services;

    if public_fields_changed then
      if old.status = 'suspended' then
        raise exception 'Profilo sospeso: modifiche non consentite';
      elsif old.status = 'approved' then
        new.status := 'pending';
        new.approved_at := null;
        new.approved_by := null;
        new.rejection_reason := null;
        new.submitted_at := now();
      end if;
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

-- 2) Tabelle figlie pubbliche: stesse regole ----------------------------------------------
-- Funzione definer: il chiamante API si riconosce da current_setting('role') (impostato da
-- PostgREST con SET ROLE, invariato dentro le funzioni definer); le sessioni DB admin
-- (role = 'none') e il super-admin non sono soggetti alla ri-moderazione.
create function public.remoderate_on_child_change()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
declare
  pid uuid := coalesce(new.professional_id, old.professional_id);
  current_status public.professional_status;
begin
  if current_setting('role', true) not in ('anon', 'authenticated', 'service_role')
     or public.is_super_admin() then
    return null;
  end if;
  select status into current_status from public.professionals where id = pid;
  if current_status = 'suspended' then
    raise exception 'Profilo sospeso: modifiche non consentite';
  elsif current_status = 'approved' then
    update public.professionals
    set status = 'pending', approved_at = null, approved_by = null,
        rejection_reason = null, submitted_at = now()
    where id = pid;
  end if;
  return null;
end;
$$;
revoke all on function public.remoderate_on_child_change()
  from public, anon, authenticated, service_role;

create trigger professional_categories_remoderate
  after insert or update or delete on public.professional_categories
  for each row execute function public.remoderate_on_child_change();
create trigger service_areas_remoderate
  after insert or update or delete on public.service_areas
  for each row execute function public.remoderate_on_child_change();
create trigger professional_images_remoderate
  after insert or update or delete on public.professional_images
  for each row execute function public.remoderate_on_child_change();

-- 3) RPC: approvazione, sospensione e revoca della sospensione -----------------------------
-- Un profilo sospeso non e approvabile ne ripresentabile: solo admin_reinstate_professional.
create or replace function public.admin_approve_professional(p_professional_id uuid)
returns public.professionals
language plpgsql security definer
set search_path = ''
as $$
declare
  result public.professionals;
begin
  if not public.is_super_admin() then
    raise exception 'Operazione riservata al super-amministratore' using errcode = '42501';
  end if;
  update public.professionals
  set status = 'approved', approved_at = now(), approved_by = (select auth.uid()), rejection_reason = null
  where id = p_professional_id and status in ('pending', 'rejected')
  returning * into result;
  if not found then
    raise exception 'Professionista inesistente, gia approvato o sospeso';
  end if;
  return result;
end;
$$;

create or replace function public.admin_suspend_professional(p_professional_id uuid, p_reason text)
returns public.professionals
language plpgsql security definer
set search_path = ''
as $$
declare
  result public.professionals;
begin
  if not public.is_super_admin() then
    raise exception 'Operazione riservata al super-amministratore' using errcode = '42501';
  end if;
  if p_reason is null or char_length(trim(p_reason)) = 0 then
    raise exception 'Motivazione obbligatoria';
  end if;
  update public.professionals
  set status = 'suspended', rejection_reason = left(trim(p_reason), 1000), approved_at = null, approved_by = null
  where id = p_professional_id and status = 'approved'
  returning * into result;
  if not found then
    raise exception 'Professionista inesistente o non approvato';
  end if;
  return result;
end;
$$;

create function public.admin_reinstate_professional(p_professional_id uuid)
returns public.professionals
language plpgsql security definer
set search_path = ''
as $$
declare
  result public.professionals;
begin
  if not public.is_super_admin() then
    raise exception 'Operazione riservata al super-amministratore' using errcode = '42501';
  end if;
  update public.professionals
  set status = 'approved', approved_at = now(), approved_by = (select auth.uid()), rejection_reason = null
  where id = p_professional_id and status = 'suspended'
  returning * into result;
  if not found then
    raise exception 'Professionista inesistente o non sospeso';
  end if;
  return result;
end;
$$;
revoke all on function public.admin_reinstate_professional(uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.admin_reinstate_professional(uuid) to authenticated;
