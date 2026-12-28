-- Test della migration 13: P.IVA protetta dopo l'approvazione. Eseguire dopo rls.test.sql (super-admin 00a).
-- Solo utenti e dati fittizi (example.test); tutto in una transazione annullata a fine file.
\set ON_ERROR_STOP on

begin;

create function pg_temp.as_user(uid uuid, r text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(uid::text, ''), false);
  execute format('set role %I', r);
end $$;
create function pg_temp.expect_fail(sql text, label text) returns void language plpgsql as $$
begin
  begin execute sql;
  exception when others then raise notice 'OK   (negato) %: %', label, sqlerrm; return;
  end;
  raise exception 'FALLITO: % doveva essere negato', label;
end $$;
create function pg_temp.expect_fail_msg(sql text, fragment text, label text) returns void language plpgsql as $$
begin
  begin execute sql;
  exception when others then
    if sqlerrm not like '%' || fragment || '%' then raise exception 'FALLITO: % errore inatteso: %', label, sqlerrm; end if;
    raise notice 'OK   (negato) %: %', label, sqlerrm; return;
  end;
  raise exception 'FALLITO: % doveva essere negato', label;
end $$;
create function pg_temp.expect_ok(sql text, label text) returns void language plpgsql as $$
begin
  execute sql;
  raise notice 'OK   (consentito) %', label;
end $$;
create function pg_temp.expect_count(sql text, expected bigint, label text) returns void language plpgsql as $$
declare n bigint;
begin
  execute 'select count(*) from (' || sql || ') q' into n;
  if n <> expected then raise exception 'FALLITO: % atteso %, ottenuto %', label, expected, n; end if;
  raise notice 'OK   % = %', label, n;
end $$;
create function pg_temp.expect_rows(sql text, expected bigint, label text) returns void language plpgsql as $$
declare n bigint;
begin
  execute sql;
  get diagnostics n = row_count;
  if n <> expected then raise exception 'FALLITO: % atteso %, ottenuto %', label, expected, n; end if;
  raise notice 'OK   % = %', label, n;
end $$;
-- Stato e P.IVA letti come DB admin (il ruolo corrente viene azzerato: richiamare as_user dopo).
create function pg_temp.expect_state(slug_ text, st text, vat text, label text) returns void language plpgsql as $$
declare cs text; cv text;
begin
  reset role;
  select p.status::text, pp.vat_number into cs, cv
  from public.professionals p left join public.professional_private pp on pp.professional_id = p.id where p.slug = slug_;
  if cs is distinct from st or cv is distinct from vat then
    raise exception 'FALLITO: % atteso (%, %), ottenuto (%, %)', label, st, vat, cs, cv;
  end if;
  raise notice 'OK   % (stato %)', label, cs;
end $$;

-- Fixture: due profili approvati dal super-admin con dati completi, piu un profilo pending ------------------
reset role;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000a1', 'vp-pro1@example.test'),
  ('00000000-0000-0000-0000-0000000000a2', 'vp-pro2@example.test'),
  ('00000000-0000-0000-0000-0000000000a3', 'vp-pro3@example.test'),
  ('00000000-0000-0000-0000-0000000000a4', 'vp-cust@example.test');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', 'authenticated');
insert into public.professionals (owner_id, slug, business_name, city, phone) values ('00000000-0000-0000-0000-0000000000a1', 'vp-uno', 'VP Uno', 'Roma', '+39 333 1111111');
insert into public.professional_private (professional_id, vat_number) select id, 'IT11111111111' from public.professionals where slug = 'vp-uno';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2', 'authenticated');
insert into public.professionals (owner_id, slug, business_name, city, phone) values ('00000000-0000-0000-0000-0000000000a2', 'vp-due', 'VP Due', 'Milano', '+39 333 2222222');
insert into public.professional_private (professional_id, vat_number) select id, 'IT22222222222' from public.professionals where slug = 'vp-due';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3', 'authenticated');
insert into public.professionals (owner_id, slug, business_name, city, phone) values ('00000000-0000-0000-0000-0000000000a3', 'vp-tre', 'VP Tre', 'Torino', '+39 333 3333333');
insert into public.professional_private (professional_id, vat_number) select id, 'IT33333333333' from public.professionals where slug = 'vp-tre';
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select public.admin_approve_professional(id) from public.professionals where slug in ('vp-uno', 'vp-due');
reset role;
select set_config('t.vp1', (select id::text from public.professionals where slug = 'vp-uno'), false);
select set_config('t.vp2', (select id::text from public.professionals where slug = 'vp-due'), false);
select pg_temp.expect_state('vp-uno', 'approved', 'IT11111111111', 'fixture: vp-uno approvato');

-- 1) Il proprietario non puo cancellare o svuotare la P.IVA di un profilo approvato -----------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', 'authenticated');
select pg_temp.expect_fail_msg($$delete from public.professional_private where professional_id = current_setting('t.vp1')::uuid$$, 'non e cancellabile', 'DELETE della P.IVA');
select pg_temp.expect_fail_msg($$update public.professional_private set vat_number = null where professional_id = current_setting('t.vp1')::uuid$$, 'svuotata', 'P.IVA = NULL');
select pg_temp.expect_fail_msg($$update public.professional_private set vat_number = '' where professional_id = current_setting('t.vp1')::uuid$$, 'svuotata', 'P.IVA vuota');
select pg_temp.expect_fail_msg($$update public.professional_private set vat_number = '123' where professional_id = current_setting('t.vp1')::uuid$$, 'svuotata', 'P.IVA malformata');
select pg_temp.expect_fail($$delete from public.professional_private$$, 'DELETE di massa');
select pg_temp.expect_state('vp-uno', 'approved', 'IT11111111111', 'nulla e cambiato dopo i tentativi');

-- Un upsert che non tocca la P.IVA (come fa l'onboarding) non ri-modera
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', 'authenticated');
select pg_temp.expect_ok($$insert into public.professional_private (professional_id, contact_email) values (current_setting('t.vp1')::uuid, 'vp-pro1@example.test') on conflict (professional_id) do update set contact_email = excluded.contact_email$$, 'upsert di contact_email senza toccare la P.IVA');
select pg_temp.expect_state('vp-uno', 'approved', 'IT11111111111', 'contact_email: nessuna ri-moderazione');

-- 2) Modifica valida della P.IVA: il profilo torna pending, invisibile, senza auto-approvazione -----------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', 'authenticated');
select pg_temp.expect_ok($$update public.professional_private set vat_number = '44444444444' where professional_id = current_setting('t.vp1')::uuid$$, 'modifica valida della P.IVA');
select pg_temp.expect_state('vp-uno', 'pending', '44444444444', 'profilo tornato pending con la nuova P.IVA');
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_count($$select 1 from public.professionals where slug = 'vp-uno'$$, 0, 'profilo non piu pubblico');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', 'authenticated');
reset role;
select pg_temp.expect_count($$select 1 from public.professionals where slug = 'vp-uno' and approved_at is null and approved_by is null$$, 1, 'approved_at e approved_by azzerati');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', 'authenticated');
select pg_temp.expect_fail($$update public.professionals set status = 'approved' where slug = 'vp-uno'$$, 'auto-approvazione diretta');
select pg_temp.expect_fail_msg($$select public.admin_approve_professional(current_setting('t.vp1')::uuid)$$, 'riservata', 'auto-approvazione tramite RPC');
select pg_temp.expect_state('vp-uno', 'pending', '44444444444', 'ancora pending dopo i tentativi di auto-approvazione');

-- Audit: stato e modifica registrati, senza P.IVA in chiaro (ne vecchia ne nuova)
reset role;
select pg_temp.expect_count($$select 1 from public.admin_audit_log where entity_id = current_setting('t.vp1') and action = 'professional_vat_changed' and details = '{"previous_present": true, "status_after": "pending", "status_before": "approved"}'::jsonb$$, 1, 'audit professional_vat_changed');
select pg_temp.expect_count($$select 1 from public.admin_audit_log where entity_id = current_setting('t.vp1') and action = 'professional_status_pending'$$, 1, 'audit del cambio di stato approved -> pending');
select pg_temp.expect_count($$select 1 from public.admin_audit_log where details::text ~ '[0-9]{11}' or details::text ilike '%vat%partita%'$$, 0, 'nessuna P.IVA in chiaro in tutto l audit');

-- 3) Nuova approvazione dopo la modifica: solo il super-admin, la prova non si riavvia ---------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_ok($$select public.admin_approve_professional(current_setting('t.vp1')::uuid)$$, 'il super_admin ri-approva');
select pg_temp.expect_state('vp-uno', 'approved', '44444444444', 'ri-approvato con la nuova P.IVA');
select pg_temp.expect_count($$select 1 from public.subscriptions where professional_id = current_setting('t.vp1')::uuid$$, 1, 'una sola prova: non riavviata');

-- 4) Un altro utente non puo toccare la P.IVA altrui ---------------------------------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2', 'authenticated');
select pg_temp.expect_rows($$update public.professional_private set vat_number = '55555555555' where professional_id = current_setting('t.vp1')::uuid$$, 0, 'altro professionista: UPDATE (RLS)');
select pg_temp.expect_rows($$delete from public.professional_private where professional_id = current_setting('t.vp1')::uuid$$, 0, 'altro professionista: DELETE (RLS)');
select pg_temp.expect_fail($$insert into public.professional_private (professional_id, vat_number) values (current_setting('t.vp1')::uuid, '55555555555') on conflict (professional_id) do update set vat_number = excluded.vat_number$$, 'altro professionista: upsert');
select pg_temp.expect_count($$select 1 from public.professional_private where professional_id = current_setting('t.vp1')::uuid$$, 0, 'altro professionista non legge la P.IVA');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a4', 'authenticated');
select pg_temp.expect_rows($$update public.professional_private set vat_number = '55555555555'$$, 0, 'cliente: UPDATE (RLS)');
select pg_temp.expect_rows($$delete from public.professional_private$$, 0, 'cliente: DELETE (RLS)');
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_fail($$update public.professional_private set vat_number = '55555555555'$$, 'anon: UPDATE');
select pg_temp.expect_state('vp-uno', 'approved', '44444444444', 'P.IVA di vp-uno intatta');

-- Il proprietario non puo spostare la riga su un altro profilo
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2', 'authenticated');
select pg_temp.expect_fail($$update public.professional_private set professional_id = current_setting('t.vp1')::uuid where professional_id = current_setting('t.vp2')::uuid$$, 'cambio di professional_id');

-- 5) Profilo pending o rifiutato: modifica libera (validata all'approvazione); sospeso: bloccato -----------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a3', 'authenticated');
select pg_temp.expect_ok($$update public.professional_private set vat_number = '66666666666' where professional_id = (select id from public.professionals where slug = 'vp-tre')$$, 'pending: modifica libera');
select pg_temp.expect_ok($$delete from public.professional_private where professional_id = (select id from public.professionals where slug = 'vp-tre')$$, 'pending: cancellazione consentita');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select public.admin_suspend_professional(current_setting('t.vp2')::uuid, 'verifica');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a2', 'authenticated');
select pg_temp.expect_fail_msg($$update public.professional_private set vat_number = '77777777777' where professional_id = current_setting('t.vp2')::uuid$$, 'sospeso', 'sospeso: modifica negata');
select pg_temp.expect_fail_msg($$delete from public.professional_private where professional_id = current_setting('t.vp2')::uuid$$, 'sospeso', 'sospeso: cancellazione negata');
select pg_temp.expect_state('vp-due', 'suspended', 'IT22222222222', 'sospeso: P.IVA e stato invariati');

-- 6) Integrita delle autorizzazioni del super_admin ----------------------------------------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_count($$select 1 from public.professional_private$$, 3, 'il super_admin legge le P.IVA (sola lettura)');
select pg_temp.expect_rows($$update public.professional_private set vat_number = '88888888888' where professional_id = current_setting('t.vp1')::uuid$$, 0, 'super_admin: UPDATE diretto senza policy di scrittura');
select pg_temp.expect_rows($$delete from public.professional_private where professional_id = current_setting('t.vp1')::uuid$$, 0, 'super_admin: DELETE diretto senza policy di scrittura');
select pg_temp.expect_fail_msg($$select public.admin_correct_professional_vat(current_setting('t.vp1')::uuid, '99999999999', '  ')$$, 'Motivazione', 'RPC senza motivazione');
select pg_temp.expect_fail_msg($$select public.admin_correct_professional_vat(current_setting('t.vp1')::uuid, '123', 'refuso')$$, 'non valida', 'RPC con P.IVA non valida');
select pg_temp.expect_fail_msg($$select public.admin_correct_professional_vat(gen_random_uuid(), '99999999999', 'refuso')$$, 'inesistente', 'RPC su profilo inesistente');
select pg_temp.expect_ok($$select public.admin_correct_professional_vat(current_setting('t.vp1')::uuid, '99999999999', 'refuso comunicato dal professionista')$$, 'RPC: correzione autorizzata');
select pg_temp.expect_state('vp-uno', 'approved', '99999999999', 'la correzione dell admin non cambia lo stato');
select pg_temp.expect_count($$select 1 from public.admin_audit_log where entity_id = current_setting('t.vp1') and action = 'admin_professional_vat_corrected' and details = '{"reason": "refuso comunicato dal professionista"}'::jsonb$$, 1, 'audit della correzione senza P.IVA');
select pg_temp.expect_count($$select 1 from public.admin_audit_log where details::text ~ '[0-9]{11}'$$, 0, 'audit: nessuna P.IVA in chiaro (dopo la correzione)');

-- Chi non e super_admin non puo usare la procedura (nemmeno sul proprio profilo)
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a1', 'authenticated');
select pg_temp.expect_fail_msg($$select public.admin_correct_professional_vat(current_setting('t.vp1')::uuid, '12312312312', 'x')$$, 'riservata', 'proprietario: RPC admin');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000a4', 'authenticated');
select pg_temp.expect_fail_msg($$select public.admin_correct_professional_vat(current_setting('t.vp1')::uuid, '12312312312', 'x')$$, 'riservata', 'cliente: RPC admin');
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_fail($$select public.admin_correct_professional_vat(current_setting('t.vp1')::uuid, '12312312312', 'x')$$, 'anon: RPC admin');
select pg_temp.expect_state('vp-uno', 'approved', '99999999999', 'P.IVA invariata dopo i tentativi non autorizzati');

-- 7) DB admin esente (manutenzione) --------------------------------------------------------------------------------------------------------------
reset role;
select pg_temp.expect_ok($$delete from public.professional_private where professional_id = current_setting('t.vp1')::uuid$$, 'DB admin: cancellazione di manutenzione');

do $$ begin raise notice 'TUTTI I TEST SULLA P.IVA DOPO L APPROVAZIONE SUPERATI'; end $$;
rollback;
