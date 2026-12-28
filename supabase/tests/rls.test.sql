-- Test di sicurezza RLS. Esecuzione: vedi supabase/README.md. Fallisce al primo errore.
\set ON_ERROR_STOP on

create function pg_temp.as_user(uid uuid, r text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', coalesce(uid::text, ''), false);
  execute format('set role %I', r);
end $$;
-- NB: helper creato in pg_temp e richiamato prima del cambio ruolo.
create function pg_temp.expect_fail(sql text, label text) returns void language plpgsql as $$
begin
  begin
    execute sql;
  exception when others then
    raise notice 'OK   (negato) %: %', label, sqlerrm;
    return;
  end;
  raise exception 'FALLITO: % doveva essere negato', label;
end $$;
create function pg_temp.expect_count(sql text, expected bigint, label text) returns void language plpgsql as $$
declare n bigint;
begin
  execute 'select count(*) from (' || sql || ') q' into n;
  if n <> expected then raise exception 'FALLITO: % atteso %, ottenuto %', label, expected, n; end if;
  raise notice 'OK   % = %', label, n;
end $$;

reset role;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-00000000000a', 'owner@example.test'),
  ('00000000-0000-0000-0000-0000000000b1', 'pro1@example.test'),
  ('00000000-0000-0000-0000-0000000000b2', 'pro2@example.test'),
  ('00000000-0000-0000-0000-0000000000c1', 'cust@example.test');

-- Il trigger crea profili customer
select pg_temp.expect_count($$select 1 from public.profiles where role = 'customer'$$, 4, 'profili creati come customer');

-- Assegnazione super_admin: solo da sessione DB admin
update public.profiles set role = 'super_admin' where id = '00000000-0000-0000-0000-00000000000a';
select pg_temp.expect_fail($$update public.profiles set role = 'super_admin' where id = '00000000-0000-0000-0000-0000000000b1'$$, 'secondo super_admin (indice unico)');

-- Utente prova ad autopromuoversi
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1', 'authenticated');
select pg_temp.expect_fail($$update public.profiles set role = 'super_admin' where id = auth.uid()$$, 'autopromozione super_admin (grant colonne)');
select pg_temp.expect_fail($$insert into public.profiles (id, role) values (gen_random_uuid(), 'super_admin')$$, 'insert profilo super_admin');
update public.profiles set full_name = 'Cliente' where id = auth.uid();

-- Professionisti
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1', 'authenticated');
insert into public.professionals (owner_id, slug, business_name, city, status, approved_at, rating_avg)
values (auth.uid(), 'pro-uno', 'Pro Uno', 'Roma', 'approved', now(), 5);
select pg_temp.expect_count($$select 1 from public.my_professional() where status = 'pending' and rating_avg = 0 and approved_at is null and approved_by is null$$, 1, 'insert forzato a pending e campi riservati azzerati');
select pg_temp.expect_fail($$update public.professionals set status = 'approved' where slug = 'pro-uno'$$, 'auto-approvazione (grant colonna revocato)');
select pg_temp.expect_fail($$update public.professionals set approved_at = now() where slug = 'pro-uno'$$, 'modifica approved_at');
select pg_temp.expect_fail($$update public.professionals set approved_by = auth.uid() where slug = 'pro-uno'$$, 'modifica approved_by');
select pg_temp.expect_fail($$update public.professionals set rejection_reason = 'x' where slug = 'pro-uno'$$, 'modifica rejection_reason');
select pg_temp.expect_fail($$update public.professionals set rating_avg = 5 where slug = 'pro-uno'$$, 'modifica rating (no grant)');
select pg_temp.expect_fail($$update public.professionals set owner_id = gen_random_uuid() where slug = 'pro-uno'$$, 'modifica owner_id');
select pg_temp.expect_fail($$select public.resubmit_professional()$$, 'resubmit senza profilo rifiutato');
update public.professionals set description = 'Descrizione aggiornata', phone = '+39 333 1234567' where slug = 'pro-uno';
select pg_temp.expect_fail($$select public.admin_approve_professional(id) from public.professionals$$, 'RPC approvazione da non admin');
select pg_temp.expect_fail($$delete from public.professionals$$, 'delete professionista');
insert into public.professional_private (professional_id, vat_number) select id, 'IT12345678901' from public.professionals;
insert into public.service_areas (professional_id, city) select id, 'Roma' from public.professionals;
insert into public.professional_categories select p.id, c.id from public.professionals p, public.categories c where c.slug = 'idraulico';
select pg_temp.expect_count($$select 1 from public.profiles where role = 'professional' and id = auth.uid()$$, 1, 'owner promosso a professional');

reset role;
select set_config('t.pro1', (select id::text from public.professionals where slug = 'pro-uno'), false);
select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2', 'authenticated');
insert into public.professionals (owner_id, slug, business_name, city) values (auth.uid(), 'pro-due', 'Pro Due', 'Milano');
select pg_temp.expect_fail($$insert into public.professionals (owner_id, slug, business_name, city) values ('00000000-0000-0000-0000-0000000000b1', 'x-y', 'Falso', 'Roma')$$, 'insert a nome di altro utente');
select pg_temp.expect_fail($$insert into public.service_areas (professional_id, city) values (current_setting('t.pro1')::uuid, 'Roma')$$, 'area su professionista altrui');

reset role;
select set_config('t.pro2', (select id::text from public.professionals where slug = 'pro-due'), false);

-- Visibilita pubblica: nulla finche pending
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_count($$select 1 from public.professionals$$, 0, 'anon non vede pending');
select pg_temp.expect_count($$select 1 from public.service_areas$$, 0, 'anon non vede aree di pending');
select pg_temp.expect_fail($$select 1 from public.professional_private$$, 'anon professional_private');
select pg_temp.expect_fail($$select 1 from public.subscriptions$$, 'anon subscriptions');
select pg_temp.expect_fail($$select 1 from public.admin_audit_log$$, 'anon audit log');
select pg_temp.expect_count($$select 1 from public.categories$$, 12, 'anon legge categorie');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1', 'authenticated');
select pg_temp.expect_count($$select 1 from public.professionals$$, 0, 'customer non vede pending');
select pg_temp.expect_fail($$insert into public.favorites (user_id, professional_id) values (auth.uid(), current_setting('t.pro1')::uuid)$$, 'preferito su pending');
select pg_temp.expect_fail($$insert into public.categories (slug, name) values ('hack', 'Hack')$$, 'categoria da non admin');

-- Approvazione da super admin
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_count($$select 1 from public.professionals$$, 2, 'admin vede tutti');
select pg_temp.expect_count($$select 1 from public.subscriptions$$, 0, 'nessuna prova prima dell approvazione');
select pg_temp.expect_fail($$select public.admin_reject_professional(id, '  ') from public.professionals where slug = 'pro-due'$$, 'rifiuto senza motivo');
select public.admin_approve_professional(id) from public.professionals where slug = 'pro-uno';
select public.admin_reject_professional(id, 'Documenti mancanti') from public.professionals where slug = 'pro-due';
select pg_temp.expect_count($$select 1 from public.subscriptions where trial_ends_at - trial_started_at = interval '30 days' and price_cents = 5000 and currency = 'EUR' and status = 'trialing'$$, 1, 'prova 30 giorni + 50 EUR dopo approvazione');
select pg_temp.expect_count($$select 1 from public.subscriptions s join public.admin_list_professionals() p on p.id = s.professional_id where s.trial_started_at = p.approved_at and p.slug = 'pro-uno'$$, 1, 'prova parte da approved_at');
select pg_temp.expect_count($$select 1 from public.admin_audit_log where action in ('professional_status_approved','professional_status_rejected')$$, 2, 'audit approvazione/rifiuto');
select pg_temp.expect_fail($$update public.admin_audit_log set action = 'x'$$, 'update audit');
select pg_temp.expect_fail($$delete from public.admin_audit_log$$, 'delete audit');
select pg_temp.expect_fail($$insert into public.admin_audit_log (action, entity_type) values ('x','y')$$, 'insert audit diretto');
select pg_temp.expect_fail($$insert into public.subscriptions (professional_id, plan_code, price_cents, trial_started_at, trial_ends_at) select id, 'annual', 0, now(), now() + interval '1 day' from public.professionals$$, 'admin scrive subscriptions via API');

-- Dopo approvazione
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_count($$select 1 from public.professionals where slug = 'pro-uno'$$, 1, 'anon vede approvato');
select pg_temp.expect_count($$select 1 from public.professionals where slug = 'pro-due'$$, 0, 'anon non vede rejected');
select pg_temp.expect_count($$select 1 from public.service_areas$$, 1, 'anon vede aree di approvato');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2', 'authenticated');
select pg_temp.expect_count($$select 1 from public.my_professional() where rejection_reason is not null$$, 1, 'owner vede proprio rifiuto via my_professional');
select pg_temp.expect_fail($$update public.professionals set status = 'approved' where slug = 'pro-due'$$, 'rejected -> approved da owner');
select pg_temp.expect_fail($$update public.professionals set status = 'pending' where slug = 'pro-due'$$, 'update diretto status anche rejected -> pending');
select public.resubmit_professional();
select pg_temp.expect_count($$select 1 from public.professionals where status = 'pending' and slug = 'pro-due'$$, 1, 'owner ripresenta profilo rifiutato');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000b1', 'authenticated');
select pg_temp.expect_count($$select 1 from public.subscriptions$$, 1, 'owner vede propria subscription');
select pg_temp.expect_count($$select 1 from public.professional_private$$, 1, 'owner vede dati privati');
select pg_temp.expect_fail($$update public.subscriptions set trial_ends_at = now() + interval '10 years'$$, 'owner modifica subscription');
select pg_temp.expect_fail($$insert into public.reviews (professional_id, author_id, rating) select id, auth.uid(), 5 from public.professionals where slug = 'pro-uno'$$, 'auto-recensione');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2', 'authenticated');
select pg_temp.expect_count($$select 1 from public.subscriptions$$, 0, 'altro utente non vede subscription');
select pg_temp.expect_count($$select 1 from public.professional_private$$, 0, 'altro utente non vede dati privati');

-- Recensioni e preferiti
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1', 'authenticated');
insert into public.reviews (professional_id, author_id, rating, comment) select id, auth.uid(), 4, 'Ottimo' from public.professionals where slug = 'pro-uno';
select pg_temp.expect_fail($$insert into public.reviews (professional_id, author_id, rating) select id, auth.uid(), 5 from public.professionals where slug = 'pro-uno'$$, 'doppia recensione');
select pg_temp.expect_fail($$insert into public.reviews (professional_id, author_id, rating) select id, '00000000-0000-0000-0000-0000000000b2', 5 from public.professionals where slug = 'pro-uno'$$, 'recensione a nome altrui');
select pg_temp.expect_fail($$insert into public.reviews (professional_id, author_id, rating) select id, auth.uid(), 9 from public.professionals where slug = 'pro-uno'$$, 'rating fuori range');
select pg_temp.expect_count($$select 1 from public.professionals where slug = 'pro-uno' and rating_avg = 4 and review_count = 1$$, 1, 'aggregati rating aggiornati');
insert into public.favorites (user_id, professional_id) select auth.uid(), id from public.professionals where slug = 'pro-uno';
select pg_temp.expect_fail($$insert into public.favorites (user_id, professional_id) values (auth.uid(), current_setting('t.pro2')::uuid)$$, 'preferito su non approvato');

select pg_temp.as_user('00000000-0000-0000-0000-0000000000b2', 'authenticated');
select pg_temp.expect_count($$select 1 from public.favorites$$, 0, 'preferiti altrui invisibili');
select pg_temp.expect_count($$select 1 from public.reviews$$, 1, 'recensioni di approvati pubbliche');
delete from public.reviews;
select pg_temp.expect_count($$select 1 from public.reviews$$, 1, 'cancellazione recensione altrui ignorata da RLS');

-- Ruolo service_role (backend)
reset role;

-- Ri-approvazione non riavvia la prova
select set_config('t.trial0', (select trial_started_at::text from public.subscriptions limit 1), false);
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_fail($$select public.admin_suspend_professional(id, '') from public.professionals where slug = 'pro-uno'$$, 'sospensione senza motivo');
select public.admin_suspend_professional(id, 'Segnalazione') from public.professionals where slug = 'pro-uno';
select pg_temp.expect_count($$select 1 from public.admin_list_professionals('suspended') where slug = 'pro-uno'$$, 1, 'sospensione imposta lo stato suspended');
select pg_temp.expect_fail($$select public.admin_approve_professional(id) from public.professionals where slug = 'pro-uno'$$, 'admin_approve su profilo sospeso');
select public.admin_reinstate_professional(id) from public.professionals where slug = 'pro-uno';
select pg_temp.expect_count($$select 1 from public.subscriptions where trial_started_at::text = current_setting('t.trial0')$$, 1, 'prova non riavviata dopo revoca della sospensione');
select pg_temp.expect_count($$select 1 from public.admin_list_professionals('approved')$$, 1, 'admin_list_professionals');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1', 'authenticated');
select pg_temp.expect_fail($$select * from public.admin_list_professionals()$$, 'admin_list_professionals da non admin');
select pg_temp.expect_fail($$select public.admin_suspend_professional(id, 'x') from public.professionals$$, 'sospensione da non admin');
reset role;

-- RLS attiva ovunque
select pg_temp.expect_count($$select 1 from pg_tables where schemaname = 'public' and not rowsecurity$$, 0, 'tutte le tabelle public hanno RLS');
\echo TUTTI I TEST SUPERATI
