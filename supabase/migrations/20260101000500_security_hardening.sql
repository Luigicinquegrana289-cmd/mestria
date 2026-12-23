-- Hardening di sicurezza (revisione PR #6): privilegi funzioni, audit, colonne sensibili.
-- Su Supabase i nuovi oggetti ricevono grant espliciti a anon/authenticated/service_role
-- tramite default privileges: REVOKE ... FROM PUBLIC non basta, i revoke sono espliciti.

-- 1) EXECUTE minimo su tutte le funzioni -------------------------------------------------

-- Funzioni trigger: mai richiamabili direttamente da nessun ruolo API.
do $$
declare f record;
begin
  for f in
    select p.oid::regprocedure as sig
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.prorettype = 'pg_catalog.trigger'::regtype
  loop
    execute format('revoke all on function %s from public, anon, authenticated, service_role', f.sig);
  end loop;
end $$;

-- Scrittura audit: solo trigger/RPC definer (owner), nessun ruolo API.
revoke all on function public.write_audit(text, text, text, jsonb)
  from public, anon, authenticated, service_role;

-- Predicati usati da policy e trigger (invoker): servono a tutti i ruoli API, sono read-only.
revoke all on function public.is_super_admin(), public.is_db_admin_session(),
  public.owns_professional(uuid), public.is_professional_approved(uuid)
  from public, anon, authenticated, service_role;
grant execute on function public.is_super_admin(), public.is_db_admin_session(),
  public.owns_professional(uuid), public.is_professional_approved(uuid)
  to anon, authenticated, service_role;

-- 2) Audit log: protezione da TRUNCATE e privilegi minimi -------------------------------
create trigger admin_audit_log_no_truncate
  before truncate on public.admin_audit_log
  for each statement execute function public.audit_log_immutable();

revoke all on public.admin_audit_log from anon, authenticated, service_role;
grant select on public.admin_audit_log to authenticated;
grant select, insert on public.admin_audit_log to service_role;
revoke all on sequence public.admin_audit_log_id_seq from anon, authenticated, service_role;
grant usage on sequence public.admin_audit_log_id_seq to service_role;

-- 3) Colonne sensibili di professionals ----------------------------------------------
-- owner_id, approved_by, submitted_at, rejection_reason non sono leggibili direttamente da
-- anon/authenticated (neppure sulle righe approvate). Il frontend deve selezionare colonne
-- esplicite (mai select *); per i dati completi usa my_professional() / admin_list_professionals().
revoke select on public.professionals from anon, authenticated;
grant select (id, slug, business_name, description, phone, whatsapp, website, city,
  postal_code, status, rating_avg, review_count, created_at, updated_at)
  on public.professionals to anon, authenticated;

-- 4) Campi amministrativi: nessun UPDATE diretto ------------------------------------
revoke update (status, approved_at, approved_by, rejection_reason)
  on public.professionals from anon, authenticated;

-- 5) RPC autorizzate ---------------------------------------------------------------
create function public.my_professional()
returns public.professionals
language sql stable security definer
set search_path = ''
as $$
  select p.* from public.professionals p where p.owner_id = (select auth.uid());
$$;

create function public.admin_list_professionals(p_status public.professional_status default null)
returns setof public.professionals
language plpgsql stable security definer
set search_path = ''
as $$
begin
  if not public.is_super_admin() then
    raise exception 'Operazione riservata al super-amministratore' using errcode = '42501';
  end if;
  return query
    select * from public.professionals p
    where p_status is null or p.status = p_status
    order by p.submitted_at;
end;
$$;

-- Il proprietario ripresenta un profilo rifiutato (unica transizione che gli e consentita).
create function public.resubmit_professional()
returns public.professionals
language plpgsql security definer
set search_path = ''
as $$
declare
  result public.professionals;
begin
  update public.professionals
  set status = 'pending', submitted_at = now()
  where owner_id = (select auth.uid()) and status = 'rejected'
  returning * into result;
  if not found then
    raise exception 'Nessun profilo rifiutato da ripresentare';
  end if;
  return result;
end;
$$;

-- Sospensione di un profilo approvato (richiede motivazione, tracciata in audit).
create function public.admin_suspend_professional(p_professional_id uuid, p_reason text)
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
  set status = 'rejected', rejection_reason = left(trim(p_reason), 1000), approved_at = null, approved_by = null
  where id = p_professional_id and status = 'approved'
  returning * into result;
  if not found then
    raise exception 'Professionista inesistente o non approvato';
  end if;
  return result;
end;
$$;

-- Solo utenti autenticati; ogni RPC verifica internamente ruolo/proprieta.
revoke all on function public.admin_approve_professional(uuid),
  public.admin_reject_professional(uuid, text),
  public.my_professional(), public.admin_list_professionals(public.professional_status),
  public.resubmit_professional(), public.admin_suspend_professional(uuid, text)
  from public, anon, authenticated, service_role;
grant execute on function public.admin_approve_professional(uuid),
  public.admin_reject_professional(uuid, text),
  public.my_professional(), public.admin_list_professionals(public.professional_status),
  public.resubmit_professional(), public.admin_suspend_professional(uuid, text)
  to authenticated;
