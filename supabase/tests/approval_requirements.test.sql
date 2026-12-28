-- Test della migration 12: l'approvazione richiede P.IVA (professional_private) e telefono.
-- Eseguire dopo rls.test.sql (usa il suo super-admin 00a). Solo utenti e dati fittizi
-- (example.test); tutto avviene in una transazione annullata a fine file.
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
create function pg_temp.expect_status(slug_ text, expected text, label text) returns void language plpgsql as $$
declare st text;
begin
  reset role;
  select status::text into st from public.professionals where slug = slug_;
  if st is distinct from expected then raise exception 'FALLITO: % atteso %, ottenuto %', label, expected, st; end if;
  raise notice 'OK   % (stato %)', label, st;
end $$;
-- Messaggio di errore atteso: l'approvazione deve fallire per il motivo giusto, non per altro.
create function pg_temp.expect_fail_msg(sql text, fragment text, label text) returns void language plpgsql as $$
begin
  begin execute sql;
  exception when others then
    if sqlerrm not like '%' || fragment || '%' then raise exception 'FALLITO: % errore inatteso: %', label, sqlerrm; end if;
    raise notice 'OK   (negato) %: %', label, sqlerrm; return;
  end;
  raise exception 'FALLITO: % doveva essere negato', label;
end $$;

-- Fixture: tre professionisti pending senza dati riservati ---------------------------------------
reset role;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000f1', 'ar-pro1@example.test'),
  ('00000000-0000-0000-0000-0000000000f2', 'ar-pro2@example.test'),
  ('00000000-0000-0000-0000-0000000000f3', 'ar-pro3@example.test'),
  ('00000000-0000-0000-0000-0000000000f4', 'ar-cust@example.test');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1', 'authenticated');
insert into public.professionals (owner_id, slug, business_name, city) values ('00000000-0000-0000-0000-0000000000f1', 'ar-uno', 'AR Uno', 'Roma');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f2', 'authenticated');
insert into public.professionals (owner_id, slug, business_name, city) values ('00000000-0000-0000-0000-0000000000f2', 'ar-due', 'AR Due', 'Milano');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f3', 'authenticated');
insert into public.professionals (owner_id, slug, business_name, city) values ('00000000-0000-0000-0000-0000000000f3', 'ar-tre', 'AR Tre', 'Torino');
reset role;
select set_config('t.artre', (select id::text from public.professionals where slug = 'ar-tre'), false);

-- 1) Entrambi i dati mancanti ----------------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_fail_msg($$select public.admin_approve_professional(id) from public.professionals where slug = 'ar-uno'$$, 'partita IVA', 'RPC: senza P.IVA e senza telefono');
select pg_temp.expect_status('ar-uno', 'pending', 'ar-uno resta pending');

-- 2) P.IVA mancante (telefono presente) -------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1', 'authenticated');
select pg_temp.expect_ok($$update public.professionals set phone = '+39 333 1234567' where slug = 'ar-uno'$$, 'il proprietario completa il telefono dalla dashboard');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_fail_msg($$select public.admin_approve_professional(id) from public.professionals where slug = 'ar-uno'$$, 'partita IVA', 'RPC: P.IVA mancante');
select pg_temp.expect_status('ar-uno', 'pending', 'ar-uno resta pending senza P.IVA');

-- P.IVA presente ma vuota o malformata: non vale
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1', 'authenticated');
insert into public.professional_private (professional_id, vat_number) select id, '' from public.professionals where slug = 'ar-uno';
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_fail_msg($$select public.admin_approve_professional(id) from public.professionals where slug = 'ar-uno'$$, 'partita IVA', 'RPC: P.IVA vuota');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1', 'authenticated');
update public.professional_private set vat_number = '123' where professional_id = (select id from public.professionals where slug = 'ar-uno');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_fail_msg($$select public.admin_approve_professional(id) from public.professionals where slug = 'ar-uno'$$, 'partita IVA', 'RPC: P.IVA malformata');

-- 3) Telefono mancante (P.IVA presente) ---------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f2', 'authenticated');
insert into public.professional_private (professional_id, vat_number) select id, 'IT12345678901' from public.professionals where slug = 'ar-due';
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_fail_msg($$select public.admin_approve_professional(id) from public.professionals where slug = 'ar-due'$$, 'telefono', 'RPC: telefono mancante');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f2', 'authenticated');
select pg_temp.expect_ok($$update public.professionals set phone = '   ' where slug = 'ar-due'$$, 'telefono di soli spazi impostato (non valido)');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_fail_msg($$select public.admin_approve_professional(id) from public.professionals where slug = 'ar-due'$$, 'telefono', 'RPC: telefono di soli spazi');
select pg_temp.expect_status('ar-due', 'pending', 'ar-due resta pending senza telefono');

-- 4) Aggirare la RPC con un UPDATE diretto non funziona (nemmeno per il super_admin): il grant sulla colonna
-- status e revocato; il trigger della migration 12 e la seconda barriera (RPC di approvazione e reinstate).
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_fail_msg($$update public.professionals set status = 'approved' where slug = 'ar-due'$$, 'permission denied', 'UPDATE diretto del super_admin: nessun grant sulla colonna status');
select pg_temp.expect_fail_msg($$update public.professionals set status = 'approved', approved_at = now(), approved_by = auth.uid() where slug = 'ar-uno'$$, 'permission denied', 'UPDATE diretto con approved_by: negato dai grant');
select pg_temp.expect_status('ar-due', 'pending', 'nessuna approvazione aggirata (ar-due)');
select pg_temp.expect_status('ar-uno', 'pending', 'nessuna approvazione aggirata (ar-uno)');

-- 5) Il proprietario completa i dati e solo allora l'approvazione riesce ---------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f2', 'authenticated');
select pg_temp.expect_ok($$update public.professionals set phone = '+39 02 1234567' where slug = 'ar-due'$$, 'proprietario: telefono valido');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_ok($$select public.admin_approve_professional(id) from public.professionals where slug = 'ar-due'$$, 'RPC: P.IVA e telefono presenti -> approvato');
select pg_temp.expect_status('ar-due', 'approved', 'ar-due approvato');
select pg_temp.expect_count($$select 1 from public.subscriptions s join public.professionals p on p.id = s.professional_id where p.slug = 'ar-due' and s.status = 'trialing'$$, 1, 'prova gratuita avviata solo con approvazione valida');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f1', 'authenticated');
update public.professional_private set vat_number = 'IT12345678901' where professional_id = (select id from public.professionals where slug = 'ar-uno');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_ok($$select public.admin_approve_professional(id) from public.professionals where slug = 'ar-uno'$$, 'RPC: dopo il completamento dal proprietario -> approvato');
select pg_temp.expect_status('ar-uno', 'approved', 'ar-uno approvato');

-- 6) Ripristino da sospensione: stessi requisiti ---------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select public.admin_suspend_professional(id, 'verifica') from public.professionals where slug = 'ar-uno';
reset role;
delete from public.professional_private where professional_id = (select id from public.professionals where slug = 'ar-uno');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_fail_msg($$select public.admin_reinstate_professional(id) from public.professionals where slug = 'ar-uno'$$, 'partita IVA', 'reinstate senza P.IVA');
select pg_temp.expect_status('ar-uno', 'suspended', 'ar-uno resta sospeso');

-- 7) Chi non e super_admin non approva: la RPC resta riservata ------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f3', 'authenticated');
select pg_temp.expect_fail_msg($$select public.admin_approve_professional(id) from public.professionals where slug = 'ar-tre'$$, 'riservata', 'proprietario: RPC di approvazione sul proprio profilo');
select pg_temp.expect_fail($$update public.professionals set status = 'approved' where slug = 'ar-tre'$$, 'proprietario: UPDATE diretto');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f4', 'authenticated');
-- Chiamata diretta all'id: senza la riga visibile la RPC verrebbe saltata e il test sarebbe vuoto.
select pg_temp.expect_fail_msg($$select public.admin_approve_professional(current_setting('t.artre')::uuid)$$, 'riservata', 'cliente: RPC di approvazione');
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_fail($$select public.admin_approve_professional(current_setting('t.artre')::uuid)$$, 'anon: RPC di approvazione');
select pg_temp.expect_status('ar-tre', 'pending', 'ar-tre resta pending');

-- Anche con dati completi un non-admin non approva
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f3', 'authenticated');
update public.professionals set phone = '+39 011 1234567' where slug = 'ar-tre';
insert into public.professional_private (professional_id, vat_number) select id, 'IT12345678901' from public.professionals where slug = 'ar-tre';
select pg_temp.expect_fail_msg($$select public.admin_approve_professional(id) from public.professionals where slug = 'ar-tre'$$, 'riservata', 'proprietario con dati completi: RPC negata');
select pg_temp.expect_status('ar-tre', 'pending', 'ar-tre resta pending anche con dati completi');

-- 8) La P.IVA non e esposta pubblicamente ------------------------------------------------------------------
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_fail($$select vat_number from public.professional_private$$, 'anon: professional_private');
select pg_temp.expect_fail($$select vat_number from public.professionals$$, 'anon: nessuna colonna vat_number in professionals');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f4', 'authenticated');
select pg_temp.expect_count($$select 1 from public.professional_private$$, 0, 'cliente: professional_private invisibile');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f2', 'authenticated');
select pg_temp.expect_count($$select 1 from public.professional_private$$, 1, 'il proprietario vede solo la propria riga');
reset role;
select pg_temp.expect_count($$select 1 from information_schema.views where table_schema = 'public' and view_definition ilike '%vat_number%'$$, 0, 'nessuna vista pubblica con vat_number');
select pg_temp.expect_count($$select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.prosrc ilike '%vat_number%' and p.proname not in ('require_private_data_on_approval', 'guard_professional_private_changes', 'admin_correct_professional_vat')$$, 0, 'nessuna funzione espone vat_number');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_count($$select 1 from public.admin_list_professionals() where to_jsonb(admin_list_professionals) ? 'vat_number'$$, 0, 'admin_list_professionals non include la P.IVA');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000f2', 'authenticated');
select pg_temp.expect_count($$select 1 from public.my_professional() m where to_jsonb(m) ? 'vat_number'$$, 0, 'my_professional non include la P.IVA');

-- 9) DB admin (role none) esente, come per la ri-moderazione -------------------------------------------------------
reset role;
insert into public.professionals (owner_id, slug, business_name, city) values ('00000000-0000-0000-0000-0000000000f4', 'ar-dba', 'AR DBA', 'Bari');
select pg_temp.expect_ok($$update public.professionals set status = 'approved', approved_at = now(), approved_by = '00000000-0000-0000-0000-00000000000a' where slug = 'ar-dba'$$, 'DB admin: operazione di manutenzione senza dati riservati');

do $$ begin raise notice 'TUTTI I TEST DI APPROVAZIONE SUPERATI'; end $$;
rollback;
