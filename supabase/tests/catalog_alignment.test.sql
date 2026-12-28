-- Test della migration catalog_alignment: categorie, years_experience, services, sicurezza.
-- Eseguire dopo rls.test.sql e permissions.test.sql (usa il super_admin creato da rls.test.sql),
-- e dopo aver riapplicato la migration catalog_alignment (verifica di idempotenza).
-- Tutto avviene in una transazione annullata a fine file.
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
-- Righe modificate da un'istruzione DML (0 = bloccata da RLS).
create function pg_temp.expect_rows(sql text, expected bigint, label text) returns void language plpgsql as $$
declare n bigint;
begin
  execute sql;
  get diagnostics n = row_count;
  if n <> expected then raise exception 'FALLITO: % atteso %, ottenuto %', label, expected, n; end if;
  raise notice 'OK   % = %', label, n;
end $$;

reset role;

-- 1) Categorie ---------------------------------------------------------------------------
select pg_temp.expect_count($$select 1 from public.categories where slug in (
  'idraulico','elettricista','fabbro','falegname','imbianchino','muratore','giardiniere',
  'meccanico','climatizzazione','tecnico-informatico','serrature-e-porte','traslochi')$$, 12, '12 categorie attese presenti');
select pg_temp.expect_count($$select 1 from public.categories$$, 12, 'nessuna categoria in piu (idempotenza)');
select pg_temp.expect_count($$select 1 from public.categories
  where slug = 'climatizzazione' and name = 'Climatizzatore' and sort_order = 80$$, 1, 'climatizzazione rinominata, slug e ordine invariati');
select pg_temp.expect_count($$select 1 from public.categories where slug = 'idraulico' and name = 'Idraulico' and sort_order = 10$$, 1, 'categorie esistenti invariate');

-- Fixture -------------------------------------------------------------------------------
select pg_temp.expect_count($$select 1 from public.profiles where id = '00000000-0000-0000-0000-00000000000a' and role = 'super_admin'$$, 1, 'super_admin di rls.test.sql presente');
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000d1', 'ca-pro1@example.test'),
  ('00000000-0000-0000-0000-0000000000d2', 'ca-pro2@example.test'),
  ('00000000-0000-0000-0000-0000000000d3', 'ca-cust@example.test');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1', 'authenticated');
insert into public.professionals (owner_id, slug, business_name, city)
  values ('00000000-0000-0000-0000-0000000000d1', 'ca-uno', 'CA Uno', 'Roma');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d2', 'authenticated');
insert into public.professionals (owner_id, slug, business_name, city)
  values ('00000000-0000-0000-0000-0000000000d2', 'ca-due', 'CA Due', 'Milano');
reset role;
-- Dal 12: l'approvazione richiede telefono e P.IVA.
update public.professionals set phone = '+39 333 1234567' where slug in ('ca-uno', 'ca-due');
insert into public.professional_private (professional_id, vat_number) select id, 'IT12345678901' from public.professionals where slug in ('ca-uno', 'ca-due');
update public.professionals set status = 'approved', approved_at = now(), approved_by = '00000000-0000-0000-0000-00000000000a' where slug = 'ca-uno';

-- 2) Default delle nuove colonne ----------------------------------------------------------
select pg_temp.expect_count($$select 1 from public.professionals
  where slug = 'ca-uno' and services = '{}' and years_experience is null$$, 1, 'default services vuoto e years_experience nullo');

-- 3) years_experience (proprietario) ------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1', 'authenticated');
select pg_temp.expect_rows($$update public.professionals set years_experience = 0 where slug = 'ca-uno'$$, 1, 'years_experience = 0');
select pg_temp.expect_rows($$update public.professionals set years_experience = null where slug = 'ca-uno'$$, 1, 'years_experience = null');
select pg_temp.expect_rows($$update public.professionals set years_experience = 80 where slug = 'ca-uno'$$, 1, 'years_experience = 80');
select pg_temp.expect_fail($$update public.professionals set years_experience = -1 where slug = 'ca-uno'$$, 'years_experience -1');
select pg_temp.expect_fail($$update public.professionals set years_experience = 81 where slug = 'ca-uno'$$, 'years_experience 81');

-- 4) services (proprietario) --------------------------------------------------------------
select pg_temp.expect_rows($$update public.professionals set services = array(select 'srv' || g from generate_series(1, 20) g) where slug = 'ca-uno'$$, 1, '20 servizi');
select pg_temp.expect_fail($$update public.professionals set services = array(select 'srv' || g from generate_series(1, 21) g) where slug = 'ca-uno'$$, '21 servizi');
select pg_temp.expect_fail($$update public.professionals set services = array['a', null] where slug = 'ca-uno'$$, 'voce NULL nei servizi');
select pg_temp.expect_rows($$update public.professionals set services = array[repeat('x', 1000)] where slug = 'ca-uno'$$, 1, '1000 caratteri complessivi');
select pg_temp.expect_fail($$update public.professionals set services = array[repeat('x', 1001)] where slug = 'ca-uno'$$, '1001 caratteri complessivi');
select pg_temp.expect_rows($$update public.professionals set services = array['Riparazioni', 'Installazioni'] where slug = 'ca-uno'$$, 1, 'servizi validi');

-- Le modifiche sensibili sopra hanno riportato ca-uno a pending (ri-moderazione): lo riapprova il super-admin.
select pg_temp.expect_count($$select 1 from public.professionals where slug = 'ca-uno' and status = 'pending'$$, 1, 'ca-uno tornato a pending dopo le modifiche');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select public.admin_approve_professional((select id from public.professionals where slug = 'ca-uno'));
reset role;

-- 4b) INSERT con valori non validi (i CHECK valgono anche in inserimento) -------------------
reset role;
insert into auth.users (id, email) values ('00000000-0000-0000-0000-0000000000d4', 'ca-pro3@example.test');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d4', 'authenticated');
select pg_temp.expect_fail($$insert into public.professionals (owner_id, slug, business_name, city, years_experience)
  values ('00000000-0000-0000-0000-0000000000d4', 'ca-tre', 'CA Tre', 'Torino', 81)$$, 'insert years_experience 81');
select pg_temp.expect_fail($$insert into public.professionals (owner_id, slug, business_name, city, years_experience)
  values ('00000000-0000-0000-0000-0000000000d4', 'ca-tre', 'CA Tre', 'Torino', -1)$$, 'insert years_experience -1');
select pg_temp.expect_fail($$insert into public.professionals (owner_id, slug, business_name, city, services)
  values ('00000000-0000-0000-0000-0000000000d4', 'ca-tre', 'CA Tre', 'Torino', array(select 'srv' || g from generate_series(1, 21) g))$$, 'insert 21 servizi');
select pg_temp.expect_fail($$insert into public.professionals (owner_id, slug, business_name, city, services)
  values ('00000000-0000-0000-0000-0000000000d4', 'ca-tre', 'CA Tre', 'Torino', array['a', null])$$, 'insert servizi con NULL');
select pg_temp.expect_fail($$insert into public.professionals (owner_id, slug, business_name, city, services)
  values ('00000000-0000-0000-0000-0000000000d4', 'ca-tre', 'CA Tre', 'Torino', array[repeat('x', 1001)])$$, 'insert servizi oltre 1000 caratteri');
select pg_temp.expect_ok($$insert into public.professionals (owner_id, slug, business_name, city, years_experience, services)
  values ('00000000-0000-0000-0000-0000000000d4', 'ca-tre', 'CA Tre', 'Torino', 5, array['Posa', 'Riparazioni'])$$, 'insert valido con years_experience e services');
reset role;
select pg_temp.expect_count($$select 1 from public.professionals
  where slug = 'ca-tre' and status = 'pending' and years_experience = 5 and services = array['Posa','Riparazioni']$$, 1, 'insert valido salvato come pending');

-- 5) Nessuna modifica dei campi altrui ---------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d2', 'authenticated');
select pg_temp.expect_rows($$update public.professionals set services = array['hack'], years_experience = 1 where slug = 'ca-uno'$$, 0, 'altro professionista non modifica');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d3', 'authenticated');
select pg_temp.expect_rows($$update public.professionals set services = array['hack'] where slug = 'ca-uno'$$, 0, 'cliente non modifica');
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_fail($$update public.professionals set services = array['hack'] where slug = 'ca-uno'$$, 'anon update services');
select pg_temp.expect_fail($$update public.professionals set years_experience = 5 where slug = 'ca-uno'$$, 'anon update years_experience');
reset role;
select pg_temp.expect_count($$select 1 from public.professionals where slug = 'ca-uno' and services = array['Riparazioni','Installazioni'] and years_experience = 80$$, 1, 'dati di ca-uno intatti');

-- 6) Lettura: solo professionisti approvati per i non proprietari ----------------------------
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_count($$select years_experience, services from public.professionals where slug = 'ca-uno'$$, 1, 'anon legge i campi di un approvato');
select pg_temp.expect_count($$select years_experience, services from public.professionals where slug = 'ca-due'$$, 0, 'anon non vede i campi di un pending');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d3', 'authenticated');
select pg_temp.expect_count($$select years_experience, services from public.professionals where slug = 'ca-uno'$$, 1, 'authenticated legge i campi di un approvato');
select pg_temp.expect_count($$select years_experience, services from public.professionals where slug = 'ca-due'$$, 0, 'cliente non vede i campi di un pending');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d2', 'authenticated');
select pg_temp.expect_count($$select years_experience, services from public.professionals where slug = 'ca-due'$$, 1, 'il proprietario vede il proprio pending');

-- 7) Protezioni invariate -----------------------------------------------------------------
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_fail($$select * from public.professionals$$, 'anon select *');
select pg_temp.expect_fail($$select owner_id from public.professionals$$, 'anon owner_id');
select pg_temp.expect_fail($$select approved_by from public.professionals$$, 'anon approved_by');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d1', 'authenticated');
select pg_temp.expect_fail($$select * from public.professionals$$, 'authenticated select *');
select pg_temp.expect_fail($$select owner_id, submitted_at, rejection_reason from public.professionals$$, 'authenticated colonne riservate');
select pg_temp.expect_fail($$update public.professionals set status = 'approved' where slug = 'ca-uno'$$, 'authenticated update status');
select pg_temp.expect_fail($$update public.professionals set approved_by = auth.uid() where slug = 'ca-uno'$$, 'authenticated update approved_by');

-- 8) RPC esistenti ------------------------------------------------------------------------
select pg_temp.expect_count($$select 1 from public.my_professional() where years_experience = 80 and services = array['Riparazioni','Installazioni']$$, 1, 'my_professional espone le nuove colonne al proprietario');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_count($$select 1 from public.admin_list_professionals() where slug = 'ca-uno' and years_experience = 80$$, 1, 'admin_list_professionals espone le nuove colonne');
select pg_temp.expect_ok($$select public.admin_reject_professional((select id from public.professionals where slug = 'ca-due'), 'test')$$, 'admin_reject_professional');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d2', 'authenticated');
select pg_temp.expect_ok($$select public.resubmit_professional()$$, 'resubmit_professional');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_ok($$select public.admin_approve_professional((select id from public.professionals where slug = 'ca-due'))$$, 'admin_approve_professional');
select pg_temp.expect_ok($$select public.admin_suspend_professional((select id from public.professionals where slug = 'ca-due'), 'test')$$, 'admin_suspend_professional');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d3', 'authenticated');
select pg_temp.expect_fail($$select public.admin_list_professionals()$$, 'cliente admin_list_professionals');

-- 8b) service_role (backend): eredita i grant di tabella, i CHECK valgono comunque ----------
select pg_temp.as_user(null, 'service_role');
select pg_temp.expect_fail($$update public.professionals set services = array['Backend'] where slug = 'ca-due'$$, 'service_role non modifica un profilo sospeso');
select pg_temp.expect_count($$select years_experience, services from public.professionals where slug = 'ca-tre'$$, 1, 'service_role legge le colonne nuove anche di un pending');
select pg_temp.expect_rows($$update public.professionals set services = array['Backend'], years_experience = 10 where slug = 'ca-tre'$$, 1, 'service_role aggiorna le colonne nuove');
select pg_temp.expect_fail($$update public.professionals set years_experience = 81 where slug = 'ca-tre'$$, 'service_role years_experience 81 (CHECK)');
select pg_temp.expect_fail($$update public.professionals set services = array(select 'srv' || g from generate_series(1, 21) g) where slug = 'ca-tre'$$, 'service_role 21 servizi (CHECK)');
reset role;

-- 9) Categorie non scrivibili da non admin --------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000d3', 'authenticated');
select pg_temp.expect_fail($$insert into public.categories (slug, name) values ('hack', 'Hack')$$, 'authenticated insert categoria');
select pg_temp.expect_rows($$update public.categories set name = 'Hack' where slug = 'meccanico'$$, 0, 'authenticated update categoria bloccato da RLS');
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_fail($$insert into public.categories (slug, name) values ('hack', 'Hack')$$, 'anon insert categoria');

reset role;
do $$ begin raise notice 'TUTTI I TEST DI ALLINEAMENTO SUPERATI'; end $$;
rollback;
