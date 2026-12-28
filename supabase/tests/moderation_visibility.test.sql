-- Test delle migration 07-11: URL, ri-moderazione, sospensione, visibilita per abbonamento,
-- privacy delle recensioni, autorizzazioni RPC, audit, service_role e DB admin.
-- Eseguire dopo rls.test.sql (usa il suo super-admin 00a) e dopo permissions.test.sql.
-- Solo utenti e dati fittizi (domini example.test / example.com); tutto avviene in una
-- transazione annullata a fine file.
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
create function pg_temp.expect_true(sql text, label text) returns void language plpgsql as $$
declare ok boolean;
begin
  execute sql into ok;
  if ok is not true then raise exception 'FALLITO: %', label; end if;
  raise notice 'OK   %', label;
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
create function pg_temp.expect_status(p_id uuid, expected text, label text) returns void language plpgsql as $$
declare st text;
begin
  reset role;
  select status::text into st from public.professionals where id = p_id;
  if st is distinct from expected then raise exception 'FALLITO: % atteso %, ottenuto %', label, expected, st; end if;
  raise notice 'OK   % (stato %)', label, st;
end $$;
create function pg_temp.ensure_approved(p_id uuid) returns void language plpgsql as $$
declare st text;
begin
  reset role;
  select status::text into st from public.professionals where id = p_id;
  if st <> 'approved' then
    perform pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
    perform public.admin_approve_professional(p_id);
    reset role;
  end if;
end $$;
-- Parte da un profilo approvato; dopo la modifica (eseguita con il ruolo indicato) deve tornare pending.
create function pg_temp.expect_remoderation(uid uuid, r text, p_id uuid, upd text, label text) returns void language plpgsql as $$
declare st text;
begin
  perform pg_temp.ensure_approved(p_id);
  perform pg_temp.as_user(uid, r);
  execute upd;
  reset role;
  select status::text into st from public.professionals where id = p_id;
  if st <> 'pending' then raise exception 'FALLITO: % non ha richiesto nuova moderazione (stato %)', label, st; end if;
  raise notice 'OK   % -> pending', label;
end $$;
-- Visibilita pubblica del profilo mv1 e delle sue righe collegate, per anon e authenticated estraneo.
create function pg_temp.total_rows(t text) returns bigint language plpgsql security definer as $$
declare n bigint;
begin
  execute format('select count(*) from public.%I where professional_id = %L', t, current_setting('t.mv1')) into n;
  return n;
end $$;
grant execute on function pg_temp.total_rows(text) to public;

create function pg_temp.expect_listed(p_expected boolean, label text) returns void language plpgsql as $$
declare r text; t text; n bigint; q text; who uuid;
begin
  foreach r in array array['anon', 'authenticated'] loop
    who := case when r = 'anon' then null else '00000000-0000-0000-0000-0000000000e5'::uuid end;
    perform pg_temp.as_user(who, r);
    foreach t in array array['professionals', 'service_areas', 'professional_categories', 'professional_images', 'reviews'] loop
      if t = 'professionals' then
        q := format('select count(*) from public.professionals where id = %L', current_setting('t.mv1'));
      else
        q := format('select count(*) from public.%I where professional_id = %L', t, current_setting('t.mv1'));
      end if;
      execute q into n;
      if p_expected and n = 0 and (t <> 'reviews' or pg_temp.total_rows(t) > 0) then raise exception 'FALLITO: % - % non visibile a %', label, t, r; end if;
      if not p_expected and n <> 0 then raise exception 'FALLITO: % - % visibile a % (%)', label, t, r, n; end if;
    end loop;
  end loop;
  reset role;
  raise notice 'OK   % (%)', label, case when p_expected then 'visibile' else 'nascosto' end;
end $$;
-- Imposta l'abbonamento del profilo mv1 con scostamenti rispetto a now() (NULL = campo vuoto).
create function pg_temp.set_sub(st text, a interval, b interval, c interval, d interval) returns void language plpgsql as $$
begin
  reset role;
  update public.subscriptions
  set status = st::public.subscription_status,
      trial_started_at = now() + a, trial_ends_at = now() + b,
      current_period_start = now() + c, current_period_end = now() + d
  where professional_id = current_setting('t.mv1')::uuid;
end $$;

-- 0) Fixture ---------------------------------------------------------------------------------
reset role;
select pg_temp.expect_count($$select 1 from public.profiles where id = '00000000-0000-0000-0000-00000000000a' and role = 'super_admin'$$, 1, 'super_admin di rls.test.sql presente');
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000000e1', 'mv-pro1@example.test'),
  ('00000000-0000-0000-0000-0000000000e2', 'mv-cust1@example.test'),
  ('00000000-0000-0000-0000-0000000000e3', 'mv-pro2@example.test'),
  ('00000000-0000-0000-0000-0000000000e4', 'mv-pro3@example.test'),
  ('00000000-0000-0000-0000-0000000000e5', 'mv-cust2@example.test'),
  ('00000000-0000-0000-0000-0000000000e6', 'mv-pro4@example.test');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1', 'authenticated');
insert into public.professionals (owner_id, slug, business_name, city)
  values ('00000000-0000-0000-0000-0000000000e1', 'mv-uno', 'MV Uno', 'Roma');
insert into public.service_areas (professional_id, city) select id, 'Roma' from public.professionals where slug = 'mv-uno';
insert into public.professional_categories select p.id, c.id from public.professionals p, public.categories c where p.slug = 'mv-uno' and c.slug = 'idraulico';
insert into public.professional_images (professional_id, storage_path, alt_text) select id, 'mv-uno/a.jpg', 'foto' from public.professionals where slug = 'mv-uno';
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3', 'authenticated');
insert into public.professionals (owner_id, slug, business_name, city)
  values ('00000000-0000-0000-0000-0000000000e3', 'mv-due', 'MV Due', 'Milano');
insert into public.service_areas (professional_id, city) select id, 'Milano' from public.professionals where slug = 'mv-due';
insert into public.professional_categories select p.id, c.id from public.professionals p, public.categories c where p.slug = 'mv-due' and c.slug = 'fabbro';
insert into public.professional_images (professional_id, storage_path, alt_text) select id, 'mv-due/a.jpg', 'foto' from public.professionals where slug = 'mv-due';
reset role;
-- Dal 12: l'approvazione richiede telefono e P.IVA (il telefono iniziale differisce da quello usato nei test di ri-moderazione).
update public.professionals set phone = '+39 010 0000000' where slug in ('mv-uno', 'mv-due');
insert into public.professional_private (professional_id, vat_number) select id, 'IT12345678901' from public.professionals where slug in ('mv-uno', 'mv-due');
select set_config('t.mv1', (select id::text from public.professionals where slug = 'mv-uno'), false);
select set_config('t.mv2', (select id::text from public.professionals where slug = 'mv-due'), false);

-- 1) P2: URL -----------------------------------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1', 'authenticated');
select pg_temp.expect_fail($$update public.professionals set website = 'javascript:alert(1)' where id = current_setting('t.mv1')::uuid$$, 'website javascript:');
select pg_temp.expect_fail($$update public.professionals set website = 'JAVASCRIPT:alert(1)' where id = current_setting('t.mv1')::uuid$$, 'website JAVASCRIPT: (maiuscolo)');
select pg_temp.expect_fail($$update public.professionals set website = 'data:text/html,x' where id = current_setting('t.mv1')::uuid$$, 'website data:');
select pg_temp.expect_fail($$update public.professionals set website = 'ftp://example.com' where id = current_setting('t.mv1')::uuid$$, 'website ftp:');
select pg_temp.expect_fail($$update public.professionals set website = '//example.com' where id = current_setting('t.mv1')::uuid$$, 'website senza schema');
select pg_temp.expect_fail($$update public.professionals set website = 'https://' where id = current_setting('t.mv1')::uuid$$, 'website senza host');
select pg_temp.expect_fail($$update public.professionals set website = 'https:///path' where id = current_setting('t.mv1')::uuid$$, 'website con host vuoto');
select pg_temp.expect_fail($$update public.professionals set website = 'http://localhost' where id = current_setting('t.mv1')::uuid$$, 'website localhost (host senza dominio)');
select pg_temp.expect_fail($$update public.professionals set website = 'http://10.0.0.10' where id = current_setting('t.mv1')::uuid$$, 'website indirizzo IP');
select pg_temp.expect_fail($$update public.professionals set website = 'https://example.com@evil.example.org' where id = current_setting('t.mv1')::uuid$$, 'website con userinfo');
select pg_temp.expect_fail($$update public.professionals set website = 'https://exa mple.com' where id = current_setting('t.mv1')::uuid$$, 'website con spazio');
select pg_temp.expect_fail($$update public.professionals set website = E'https://example.com/\nx' where id = current_setting('t.mv1')::uuid$$, 'website con a capo');
select pg_temp.expect_ok($$update public.professionals set website = 'https://www.example.it/percorso?q=1#a' where id = current_setting('t.mv1')::uuid$$, 'website https valido');
select pg_temp.expect_ok($$update public.professionals set website = 'HTTP://Example.com:8080' where id = current_setting('t.mv1')::uuid$$, 'website http con porta valido');
select pg_temp.expect_ok($$update public.professionals set website = null where id = current_setting('t.mv1')::uuid$$, 'website null');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e4', 'authenticated');
select pg_temp.expect_fail($$insert into public.professionals (owner_id, slug, business_name, city, website)
  values ('00000000-0000-0000-0000-0000000000e4', 'mv-tre', 'MV Tre', 'Torino', 'javascript:alert(1)')$$, 'insert con website non valido');
select pg_temp.expect_ok($$insert into public.professionals (owner_id, slug, business_name, city, website)
  values ('00000000-0000-0000-0000-0000000000e4', 'mv-tre', 'MV Tre', 'Torino', 'https://mv-tre.example.com')$$, 'insert con website valido');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2', 'authenticated');
select pg_temp.expect_fail($$update public.profiles set avatar_url = 'javascript:alert(1)' where id = auth.uid()$$, 'avatar_url javascript:');
select pg_temp.expect_fail($$update public.profiles set avatar_url = 'data:image/png;base64,AAAA' where id = auth.uid()$$, 'avatar_url data:');
select pg_temp.expect_fail($$update public.profiles set avatar_url = 'https://' where id = auth.uid()$$, 'avatar_url senza host');
select pg_temp.expect_fail($$update public.profiles set avatar_url = 'https://example.com/' || repeat('a', 2100) where id = auth.uid()$$, 'avatar_url oltre 2048 caratteri');
select pg_temp.expect_ok($$update public.profiles set avatar_url = 'https://cdn.example.com/a.png' where id = auth.uid()$$, 'avatar_url https valido');
reset role;
select pg_temp.expect_count($$select 1 from pg_constraint where conname in ('professionals_website_http_check','profiles_avatar_url_http_check') and convalidated$$, 2, 'vincoli URL presenti e validati');
select pg_temp.expect_fail($$update public.professionals set website = 'javascript:alert(1)' where id = current_setting('t.mv1')::uuid$$, 'il DB admin non aggira il CHECK sul website');
select pg_temp.expect_fail($$update public.profiles set avatar_url = 'javascript:alert(1)' where id = '00000000-0000-0000-0000-0000000000e2'$$, 'il DB admin non aggira il CHECK su avatar_url');

-- 2) Approvazione autentica e prova di 30 giorni -----------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select public.admin_approve_professional(id) from public.professionals where slug in ('mv-uno', 'mv-due');
reset role;
select pg_temp.expect_count($$select 1 from public.subscriptions s join public.professionals p on p.id = s.professional_id
  where p.slug in ('mv-uno','mv-due') and s.status = 'trialing' and s.auto_renew = false
    and s.trial_started_at = p.approved_at and s.trial_ends_at - s.trial_started_at = interval '30 days'$$, 2, 'prova di 30 giorni dall approvazione, senza rinnovo automatico');
select set_config('t.trial_mv1', (select trial_started_at::text || '|' || trial_ends_at::text from public.subscriptions where professional_id = current_setting('t.mv1')::uuid), false);
select set_config('t.trial_mv2', (select trial_started_at::text || '|' || trial_ends_at::text from public.subscriptions where professional_id = current_setting('t.mv2')::uuid), false);
select pg_temp.expect_listed(true, 'profilo approvato con prova valida');

-- 3) P1: privacy delle recensioni ----------------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2', 'authenticated');
insert into public.reviews (professional_id, author_id, rating, comment)
  values (current_setting('t.mv1')::uuid, auth.uid(), 5, 'Ottimo lavoro');
select pg_temp.expect_count($$select rating, comment from public.reviews where professional_id = current_setting('t.mv1')::uuid$$, 1, 'colonne pubbliche leggibili');
select pg_temp.expect_fail($$select author_id from public.reviews$$, 'authenticated: author_id');
select pg_temp.expect_fail($$select * from public.reviews$$, 'authenticated: select * su reviews');
select pg_temp.expect_fail($$select id from public.reviews where author_id = auth.uid()$$, 'authenticated: filtro su author_id');
select pg_temp.expect_count($$select 1 from public.my_reviews() where author_id = auth.uid() and rating = 5$$, 1, 'my_reviews restituisce la propria recensione');
select pg_temp.expect_fail($$select * from public.admin_list_reviews()$$, 'cliente: admin_list_reviews');
select pg_temp.expect_fail($$update public.reviews set author_id = auth.uid()$$, 'autore: UPDATE di author_id (nessun grant)');
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_fail($$select author_id from public.reviews$$, 'anon: author_id');
select pg_temp.expect_fail($$select * from public.reviews$$, 'anon: select * su reviews');
select pg_temp.expect_fail($$select id from public.reviews where author_id = '00000000-0000-0000-0000-0000000000e2'$$, 'anon: filtro su author_id');
select pg_temp.expect_count($$select id, professional_id, rating, comment, created_at, updated_at from public.reviews where professional_id = current_setting('t.mv1')::uuid$$, 1, 'anon legge solo le colonne pubbliche');
select pg_temp.expect_fail($$select * from public.my_reviews()$$, 'anon: my_reviews');
select pg_temp.expect_fail($$select * from public.admin_list_reviews()$$, 'anon: admin_list_reviews');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e5', 'authenticated');
select pg_temp.expect_fail($$select author_id from public.reviews$$, 'altro utente: author_id');
select pg_temp.expect_count($$select 1 from public.my_reviews()$$, 0, 'altro utente: my_reviews vuota');
select pg_temp.expect_rows($$update public.reviews set rating = 1 where id = (select id from public.reviews limit 1)$$, 0, 'altro utente non modifica la recensione altrui');
select pg_temp.expect_rows($$delete from public.reviews where id = (select id from public.reviews limit 1)$$, 0, 'altro utente non elimina la recensione altrui');
select pg_temp.expect_fail($$insert into public.reviews (professional_id, author_id, rating) values (current_setting('t.mv2')::uuid, auth.uid(), 4) returning *$$, 'INSERT ... RETURNING * (author_id non leggibile)');
select pg_temp.expect_ok($$insert into public.reviews (professional_id, author_id, rating) values (current_setting('t.mv2')::uuid, auth.uid(), 4) returning id, rating$$, 'INSERT con RETURNING di colonne pubbliche');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1', 'authenticated');
select pg_temp.expect_fail($$select author_id from public.reviews$$, 'proprietario del profilo: author_id');
select pg_temp.expect_fail($$insert into public.reviews (professional_id, author_id, rating) values (current_setting('t.mv1')::uuid, auth.uid(), 5)$$, 'auto-recensione');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e2', 'authenticated');
select pg_temp.expect_rows($$update public.reviews set rating = 4 where id = (select id from public.my_reviews())$$, 1, 'autore modifica la propria recensione (filtro per id)');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_count($$select 1 from public.admin_list_reviews(current_setting('t.mv1')::uuid) where author_id = '00000000-0000-0000-0000-0000000000e2'$$, 1, 'super_admin: admin_list_reviews con author_id');
select pg_temp.expect_fail($$select author_id from public.reviews$$, 'super_admin: author_id non leggibile via API diretta');
reset role;
select pg_temp.expect_true($$select not has_column_privilege('anon', 'public.reviews', 'author_id', 'select')
  and not has_column_privilege('authenticated', 'public.reviews', 'author_id', 'select')
  and has_column_privilege('anon', 'public.reviews', 'rating', 'select')
  and has_column_privilege('authenticated', 'public.reviews', 'comment', 'select')$$, 'privilegi di colonna su reviews');
select pg_temp.expect_true($$select has_column_privilege('service_role', 'public.reviews', 'author_id', 'select')$$, 'service_role (backend) legge author_id');
select pg_temp.expect_count($$select 1 from public.professionals where id = current_setting('t.mv1')::uuid and review_count = 1 and rating_avg = 4$$, 1, 'aggregati rating aggiornati');

-- 4) P3: ri-moderazione -------------------------------------------------------------------------
-- Campi principali del proprietario
select pg_temp.expect_remoderation('00000000-0000-0000-0000-0000000000e1', 'authenticated', current_setting('t.mv1')::uuid,
  $$update public.professionals set business_name = 'MV Uno Srl' where id = current_setting('t.mv1')::uuid$$, 'business_name');
select pg_temp.expect_remoderation('00000000-0000-0000-0000-0000000000e1', 'authenticated', current_setting('t.mv1')::uuid,
  $$update public.professionals set description = 'Nuova descrizione' where id = current_setting('t.mv1')::uuid$$, 'description');
select pg_temp.expect_remoderation('00000000-0000-0000-0000-0000000000e1', 'authenticated', current_setting('t.mv1')::uuid,
  $$update public.professionals set phone = '+39 06 1234567' where id = current_setting('t.mv1')::uuid$$, 'phone');
select pg_temp.expect_remoderation('00000000-0000-0000-0000-0000000000e1', 'authenticated', current_setting('t.mv1')::uuid,
  $$update public.professionals set whatsapp = '+39 333 1234567' where id = current_setting('t.mv1')::uuid$$, 'whatsapp');
select pg_temp.expect_remoderation('00000000-0000-0000-0000-0000000000e1', 'authenticated', current_setting('t.mv1')::uuid,
  $$update public.professionals set website = 'https://nuovo.example.com' where id = current_setting('t.mv1')::uuid$$, 'website');
select pg_temp.expect_remoderation('00000000-0000-0000-0000-0000000000e1', 'authenticated', current_setting('t.mv1')::uuid,
  $$update public.professionals set city = 'Napoli' where id = current_setting('t.mv1')::uuid$$, 'city');
select pg_temp.expect_remoderation('00000000-0000-0000-0000-0000000000e1', 'authenticated', current_setting('t.mv1')::uuid,
  $$update public.professionals set postal_code = '00100' where id = current_setting('t.mv1')::uuid$$, 'postal_code');
select pg_temp.expect_remoderation('00000000-0000-0000-0000-0000000000e1', 'authenticated', current_setting('t.mv1')::uuid,
  $$update public.professionals set years_experience = 7 where id = current_setting('t.mv1')::uuid$$, 'years_experience');
select pg_temp.expect_remoderation('00000000-0000-0000-0000-0000000000e1', 'authenticated', current_setting('t.mv1')::uuid,
  $$update public.professionals set services = array['Posa'] where id = current_setting('t.mv1')::uuid$$, 'services');
select pg_temp.expect_remoderation('00000000-0000-0000-0000-0000000000e1', 'authenticated', current_setting('t.mv1')::uuid,
  $$update public.professionals set slug = 'mv-uno-b' where id = current_setting('t.mv1')::uuid$$, 'slug');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1', 'authenticated');
update public.professionals set slug = 'mv-uno' where id = current_setting('t.mv1')::uuid;
-- Tabelle figlie
select pg_temp.expect_remoderation('00000000-0000-0000-0000-0000000000e1', 'authenticated', current_setting('t.mv1')::uuid,
  $$insert into public.service_areas (professional_id, city) values (current_setting('t.mv1')::uuid, 'Napoli')$$, 'service_areas INSERT');
select pg_temp.expect_remoderation('00000000-0000-0000-0000-0000000000e1', 'authenticated', current_setting('t.mv1')::uuid,
  $$update public.service_areas set city = 'Pescara' where professional_id = current_setting('t.mv1')::uuid and city = 'Napoli'$$, 'service_areas UPDATE');
select pg_temp.expect_remoderation('00000000-0000-0000-0000-0000000000e1', 'authenticated', current_setting('t.mv1')::uuid,
  $$delete from public.service_areas where professional_id = current_setting('t.mv1')::uuid and city = 'Pescara'$$, 'service_areas DELETE');
select pg_temp.expect_remoderation('00000000-0000-0000-0000-0000000000e1', 'authenticated', current_setting('t.mv1')::uuid,
  $$insert into public.professional_categories select current_setting('t.mv1')::uuid, id from public.categories where slug = 'elettricista'$$, 'professional_categories INSERT');
select pg_temp.expect_remoderation('00000000-0000-0000-0000-0000000000e1', 'authenticated', current_setting('t.mv1')::uuid,
  $$delete from public.professional_categories where professional_id = current_setting('t.mv1')::uuid and category_id = (select id from public.categories where slug = 'elettricista')$$, 'professional_categories DELETE');
select pg_temp.expect_remoderation('00000000-0000-0000-0000-0000000000e1', 'authenticated', current_setting('t.mv1')::uuid,
  $$insert into public.professional_images (professional_id, storage_path, alt_text) values (current_setting('t.mv1')::uuid, 'mv-uno/b.jpg', 'b')$$, 'professional_images INSERT');
select pg_temp.expect_remoderation('00000000-0000-0000-0000-0000000000e1', 'authenticated', current_setting('t.mv1')::uuid,
  $$update public.professional_images set alt_text = 'nuovo testo' where professional_id = current_setting('t.mv1')::uuid and storage_path = 'mv-uno/b.jpg'$$, 'professional_images UPDATE');
select pg_temp.expect_remoderation('00000000-0000-0000-0000-0000000000e1', 'authenticated', current_setting('t.mv1')::uuid,
  $$delete from public.professional_images where professional_id = current_setting('t.mv1')::uuid and storage_path = 'mv-uno/b.jpg'$$, 'professional_images DELETE');
-- service_role (backend): soggetto alla stessa regola
select pg_temp.expect_remoderation(null, 'service_role', current_setting('t.mv1')::uuid,
  $$update public.professionals set description = 'Modifica backend' where id = current_setting('t.mv1')::uuid$$, 'service_role: modifica sensibile');
-- Profilo pending dopo la ri-moderazione: invisibile al pubblico, ma non perde dati
select pg_temp.expect_listed(false, 'profilo ri-moderato (pending)');
select pg_temp.expect_count($$select 1 from public.professionals where id = current_setting('t.mv1')::uuid and review_count = 1 and rating_avg = 4$$, 1, 'ri-moderazione non azzera le valutazioni');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1', 'authenticated');
select pg_temp.expect_count($$select 1 from public.my_professional() where status = 'pending' and approved_at is null and approved_by is null$$, 1, 'proprietario vede il profilo pending');
select pg_temp.expect_fail($$update public.professionals set status = 'approved' where id = current_setting('t.mv1')::uuid$$, 'proprietario: auto-riapprovazione');
select pg_temp.expect_fail($$select public.resubmit_professional()$$, 'proprietario: resubmit su profilo pending');
select pg_temp.expect_fail($$select public.admin_approve_professional(current_setting('t.mv1')::uuid)$$, 'proprietario: admin_approve');
-- Prova invariata durante pending
select pg_temp.expect_count($$select 1 from public.subscriptions where professional_id = current_setting('t.mv1')::uuid
  and trial_started_at::text || '|' || trial_ends_at::text = current_setting('t.trial_mv1')$$, 1, 'prova invariata durante pending');
-- Riapprovazione: torna pubblico, prova non riavviata
reset role;
select pg_temp.ensure_approved(current_setting('t.mv1')::uuid);
select pg_temp.expect_listed(true, 'profilo riapprovato');
select pg_temp.expect_count($$select 1 from public.subscriptions where professional_id = current_setting('t.mv1')::uuid
  and trial_started_at::text || '|' || trial_ends_at::text = current_setting('t.trial_mv1')$$, 1, 'prova non riavviata dopo riapprovazione');
select pg_temp.expect_count($$select 1 from public.subscriptions where professional_id = current_setting('t.mv1')::uuid$$, 1, 'una sola subscription per professionista');
-- Esclusi dalla ri-moderazione: UPDATE senza variazioni, super-admin, DB admin
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1', 'authenticated');
update public.professionals set business_name = business_name where id = current_setting('t.mv1')::uuid;
select pg_temp.expect_status(current_setting('t.mv1')::uuid, 'approved', 'UPDATE senza variazioni non ri-modera');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
update public.professionals set business_name = 'MV Uno (admin)' where id = current_setting('t.mv1')::uuid;
select pg_temp.expect_status(current_setting('t.mv1')::uuid, 'approved', 'modifica del super_admin non ri-modera');
reset role;
update public.professionals set description = 'Modifica DB admin' where id = current_setting('t.mv1')::uuid;
insert into public.service_areas (professional_id, city) values (current_setting('t.mv1')::uuid, 'Bari');
select pg_temp.expect_status(current_setting('t.mv1')::uuid, 'approved', 'modifiche del DB admin (profilo e tabelle figlie) non ri-moderano');
-- Audit delle transizioni
select pg_temp.expect_true($$select exists (select 1 from public.admin_audit_log
  where entity_id = current_setting('t.mv1') and action = 'professional_status_approved' and details->>'from' = 'pending')$$, 'audit: approvazione');
select pg_temp.expect_true($$select exists (select 1 from public.admin_audit_log
  where entity_id = current_setting('t.mv1') and action = 'professional_status_pending' and details->>'from' = 'approved')$$, 'audit: ri-moderazione (approved -> pending)');

-- 5) P5: visibilita in base all'abbonamento ----------------------------------------------------------
select pg_temp.expect_listed(true, 'prova valida');
select pg_temp.set_sub('trialing', interval '-31 days', interval '-1 day', null, null);
select pg_temp.expect_listed(false, 'prova scaduta (senza job)');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1', 'authenticated');
select pg_temp.expect_count($$select 1 from public.my_professional() where id = current_setting('t.mv1')::uuid$$, 1, 'prova scaduta: il proprietario vede il proprio profilo');
select pg_temp.expect_count($$select 1 from public.service_areas where professional_id = current_setting('t.mv1')::uuid$$, 2, 'prova scaduta: il proprietario vede le proprie aree');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e5', 'authenticated');
select pg_temp.expect_fail($$insert into public.reviews (professional_id, author_id, rating) values (current_setting('t.mv1')::uuid, auth.uid(), 3)$$, 'prova scaduta: nuova recensione');
select pg_temp.expect_fail($$insert into public.favorites (user_id, professional_id) values (auth.uid(), current_setting('t.mv1')::uuid)$$, 'prova scaduta: nuovo preferito');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_count($$select 1 from public.professionals where id = current_setting('t.mv1')::uuid$$, 1, 'prova scaduta: il super_admin vede il profilo');
select pg_temp.set_sub('trialing', interval '-31 days', interval '1 day', null, null);
select pg_temp.expect_listed(true, 'prova riportata nel futuro: visibile subito');
select pg_temp.set_sub('trialing', interval '1 hour', interval '2 hours', null, null);
select pg_temp.expect_listed(false, 'prova non ancora iniziata');
select pg_temp.set_sub('past_due', interval '-60 days', interval '-30 days', interval '-1 month', interval '1 month');
select pg_temp.expect_listed(false, 'past_due anche con periodo futuro');
select pg_temp.set_sub('expired', interval '-60 days', interval '-30 days', interval '-2 months', interval '-1 month');
select pg_temp.expect_listed(false, 'expired');
select pg_temp.set_sub('active', interval '-60 days', interval '-30 days', interval '-1 month', interval '11 months');
select pg_temp.expect_listed(true, 'abbonamento attivo con periodo valido');
select pg_temp.set_sub('active', interval '-60 days', interval '-30 days', interval '-13 months', interval '-1 month');
select pg_temp.expect_listed(false, 'abbonamento attivo con periodo scaduto');
select pg_temp.set_sub('canceled', interval '-60 days', interval '-30 days', interval '-1 month', interval '1 month');
select pg_temp.expect_listed(true, 'annullato ma periodo pagato ancora in corso');
select pg_temp.set_sub('canceled', interval '-60 days', interval '-30 days', null, null);
select pg_temp.expect_listed(false, 'annullato senza periodo pagato');
select pg_temp.expect_fail($$update public.subscriptions set status = 'active', current_period_start = null, current_period_end = null
  where professional_id = current_setting('t.mv1')::uuid$$, 'CHECK: active richiede un periodo');
select pg_temp.set_sub('trialing', interval '-1 day', interval '29 days', null, null);
select pg_temp.expect_listed(true, 'ripristino prova valida');
-- Profili senza prova ottenuta da un'approvazione autentica
select pg_temp.as_user(null, 'anon');
reset role;
insert into public.professionals (owner_id, slug, business_name, city, status, approved_at, approved_by)
  values ('00000000-0000-0000-0000-0000000000e6', 'mv-ins', 'MV Ins', 'Bari', 'approved', now(), '00000000-0000-0000-0000-00000000000a');
select pg_temp.expect_count($$select 1 from public.subscriptions s join public.professionals p on p.id = s.professional_id where p.slug = 'mv-ins'$$, 0, 'INSERT diretta con status approved: nessuna prova');
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_count($$select 1 from public.professionals where slug = 'mv-ins'$$, 0, 'INSERT diretta approved: profilo non pubblico');
reset role;
update public.professionals set status = 'approved', approved_at = now(), approved_by = '00000000-0000-0000-0000-0000000000e2' where slug = 'mv-tre';
select pg_temp.expect_count($$select 1 from public.subscriptions s join public.professionals p on p.id = s.professional_id where p.slug = 'mv-tre'$$, 0, 'UPDATE diretta con approved_by non super_admin: nessuna prova');
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_count($$select 1 from public.professionals where slug = 'mv-tre'$$, 0, 'UPDATE diretta non autentica: profilo non pubblico');
reset role;
update public.professionals set status = 'pending', approved_at = null, approved_by = null where slug = 'mv-ins';
update public.professionals set status = 'approved', approved_at = now() where slug = 'mv-ins';
select pg_temp.expect_count($$select 1 from public.subscriptions s join public.professionals p on p.id = s.professional_id where p.slug = 'mv-ins'$$, 0, 'UPDATE diretta senza approved_by: nessuna prova');
update public.professionals set status = 'pending', approved_at = null, approved_by = null, phone = '+39 011 0000000' where slug = 'mv-tre';
insert into public.professional_private (professional_id, vat_number) select id, 'IT12345678901' from public.professionals where slug = 'mv-tre';
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select public.admin_approve_professional(id) from public.professionals where slug = 'mv-tre';
reset role;
select pg_temp.expect_count($$select 1 from public.subscriptions s join public.professionals p on p.id = s.professional_id
  where p.slug = 'mv-tre' and s.status = 'trialing' and s.trial_started_at = p.approved_at$$, 1, 'approvazione autentica del super_admin: prova avviata');
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_count($$select 1 from public.professionals where slug = 'mv-tre'$$, 1, 'dopo approvazione autentica il profilo e pubblico');
select pg_temp.expect_true($$select public.is_professional_listed(gen_random_uuid()) = false$$, 'is_professional_listed restituisce solo un booleano');
select pg_temp.expect_fail($$select 1 from public.subscriptions$$, 'anon: subscriptions');
-- Rinnovo automatico solo con consenso e metodo di pagamento
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e1', 'authenticated');
select pg_temp.expect_count($$select 1 from public.subscriptions where professional_id = current_setting('t.mv1')::uuid and auto_renew = false$$, 1, 'il proprietario vede auto_renew = false di default');
select pg_temp.expect_fail($$update public.subscriptions set auto_renew = true$$, 'proprietario: auto_renew (nessun grant)');
select pg_temp.expect_fail($$update public.subscriptions set trial_ends_at = now() + interval '10 years'$$, 'proprietario: estensione prova');
select pg_temp.as_user(null, 'service_role');
select pg_temp.expect_fail($$update public.subscriptions set auto_renew = true where professional_id = current_setting('t.mv1')::uuid$$, 'auto_renew senza consenso');
select pg_temp.expect_fail($$update public.subscriptions set auto_renew = true, auto_renew_consent_at = now() where professional_id = current_setting('t.mv1')::uuid$$, 'auto_renew senza metodo di pagamento autorizzato');
select pg_temp.expect_fail($$update public.subscriptions set auto_renew = true, auto_renew_consent_at = now(), payment_method_authorized_at = now()
  where professional_id = current_setting('t.mv1')::uuid$$, 'auto_renew senza provider/subscription del provider');
select pg_temp.expect_ok($$update public.subscriptions set auto_renew = true, auto_renew_consent_at = now(), payment_method_authorized_at = now(),
  provider = 'paypal', provider_subscription_id = 'I-TEST-FITTIZIO' where professional_id = current_setting('t.mv1')::uuid$$, 'auto_renew con consenso e metodo di pagamento');
select pg_temp.expect_ok($$update public.subscriptions set auto_renew = false where professional_id = current_setting('t.mv1')::uuid$$, 'auto_renew disattivabile');
reset role;

-- 6) P4: sospensione e ripristino ----------------------------------------------------------------------
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_fail($$select public.admin_suspend_professional(current_setting('t.mv2')::uuid, '   ')$$, 'sospensione senza motivo');
select pg_temp.expect_ok($$select public.admin_suspend_professional(current_setting('t.mv2')::uuid, 'Segnalazione verificata')$$, 'super_admin sospende');
select pg_temp.expect_status(current_setting('t.mv2')::uuid, 'suspended', 'stato suspended');
select pg_temp.expect_true($$select exists (select 1 from public.admin_audit_log
  where entity_id = current_setting('t.mv2') and action = 'professional_status_suspended'
    and details->>'from' = 'approved' and details->>'reason' = 'Segnalazione verificata')$$, 'audit: sospensione con motivo');
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_count($$select 1 from public.professionals where id = current_setting('t.mv2')::uuid$$, 0, 'profilo sospeso non pubblico');
select pg_temp.expect_count($$select 1 from public.service_areas where professional_id = current_setting('t.mv2')::uuid$$, 0, 'aree del profilo sospeso non pubbliche');
select pg_temp.expect_count($$select 1 from public.reviews where professional_id = current_setting('t.mv2')::uuid$$, 0, 'recensioni del profilo sospeso non pubbliche');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e5', 'authenticated');
select pg_temp.expect_fail($$insert into public.favorites (user_id, professional_id) values (auth.uid(), current_setting('t.mv2')::uuid)$$, 'preferito su profilo sospeso');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3', 'authenticated');
select pg_temp.expect_count($$select 1 from public.my_professional() where status = 'suspended' and rejection_reason = 'Segnalazione verificata'$$, 1, 'proprietario vede stato e motivo');
select pg_temp.expect_fail($$select public.resubmit_professional()$$, 'proprietario: resubmit su profilo sospeso');
select pg_temp.expect_fail($$update public.professionals set status = 'pending' where id = current_setting('t.mv2')::uuid$$, 'proprietario: status = pending');
select pg_temp.expect_fail($$update public.professionals set status = 'approved' where id = current_setting('t.mv2')::uuid$$, 'proprietario: status = approved');
select pg_temp.expect_fail($$update public.professionals set rejection_reason = null where id = current_setting('t.mv2')::uuid$$, 'proprietario: rejection_reason');
select pg_temp.expect_fail($$update public.professionals set approved_by = auth.uid() where id = current_setting('t.mv2')::uuid$$, 'proprietario: approved_by');
select pg_temp.expect_fail($$update public.professionals set description = 'Modifica da sospeso' where id = current_setting('t.mv2')::uuid$$, 'proprietario: description');
select pg_temp.expect_fail($$update public.professionals set business_name = 'Altro nome' where id = current_setting('t.mv2')::uuid$$, 'proprietario: business_name');
select pg_temp.expect_fail($$update public.professionals set slug = 'mv-due-x' where id = current_setting('t.mv2')::uuid$$, 'proprietario: slug');
select pg_temp.expect_fail($$update public.professionals set services = array['x'] where id = current_setting('t.mv2')::uuid$$, 'proprietario: services');
select pg_temp.expect_fail($$insert into public.service_areas (professional_id, city) values (current_setting('t.mv2')::uuid, 'Torino')$$, 'proprietario: INSERT area');
select pg_temp.expect_fail($$update public.service_areas set city = 'Torino' where professional_id = current_setting('t.mv2')::uuid$$, 'proprietario: UPDATE area');
select pg_temp.expect_fail($$delete from public.service_areas where professional_id = current_setting('t.mv2')::uuid$$, 'proprietario: DELETE area');
select pg_temp.expect_fail($$insert into public.professional_categories select current_setting('t.mv2')::uuid, id from public.categories where slug = 'elettricista'$$, 'proprietario: INSERT categoria');
select pg_temp.expect_fail($$delete from public.professional_categories where professional_id = current_setting('t.mv2')::uuid$$, 'proprietario: DELETE categoria');
select pg_temp.expect_fail($$insert into public.professional_images (professional_id, storage_path) values (current_setting('t.mv2')::uuid, 'mv-due/b.jpg')$$, 'proprietario: INSERT immagine');
select pg_temp.expect_fail($$update public.professional_images set alt_text = 'x' where professional_id = current_setting('t.mv2')::uuid$$, 'proprietario: UPDATE immagine');
select pg_temp.expect_fail($$delete from public.professional_images where professional_id = current_setting('t.mv2')::uuid$$, 'proprietario: DELETE immagine');
select pg_temp.expect_fail($$select public.admin_reinstate_professional(current_setting('t.mv2')::uuid)$$, 'proprietario: admin_reinstate');
select pg_temp.expect_fail($$select public.admin_approve_professional(current_setting('t.mv2')::uuid)$$, 'proprietario: admin_approve');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e5', 'authenticated');
select pg_temp.expect_fail($$select public.admin_reinstate_professional(current_setting('t.mv2')::uuid)$$, 'cliente: admin_reinstate');
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_fail($$select public.admin_reinstate_professional(current_setting('t.mv2')::uuid)$$, 'anon: admin_reinstate');
select pg_temp.as_user(null, 'service_role');
select pg_temp.expect_fail($$select public.admin_reinstate_professional(current_setting('t.mv2')::uuid)$$, 'service_role: admin_reinstate');
select pg_temp.expect_fail($$update public.professionals set description = 'Backend su sospeso' where id = current_setting('t.mv2')::uuid$$, 'service_role: modifica di un profilo sospeso');
select pg_temp.expect_fail($$update public.professionals set status = 'approved', approved_by = '00000000-0000-0000-0000-00000000000a' where id = current_setting('t.mv2')::uuid$$, 'service_role: riattivazione diretta');
select pg_temp.expect_fail($$insert into public.service_areas (professional_id, city) values (current_setting('t.mv2')::uuid, 'Torino')$$, 'service_role: INSERT area su profilo sospeso');
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_fail($$select public.admin_approve_professional(current_setting('t.mv2')::uuid)$$, 'super_admin: admin_approve non revoca la sospensione');
select pg_temp.expect_fail($$select public.admin_reject_professional(current_setting('t.mv2')::uuid, 'x')$$, 'super_admin: admin_reject su sospeso');
select pg_temp.expect_fail($$update public.professionals set status = 'approved' where id = current_setting('t.mv2')::uuid$$, 'super_admin: UPDATE diretta di status (grant revocato)');
select pg_temp.expect_count($$select 1 from public.admin_list_professionals('suspended') where id = current_setting('t.mv2')::uuid$$, 1, 'admin_list_professionals vede i sospesi');
-- DB admin: sessione di amministrazione, non soggetta alle regole del proprietario
reset role;
select pg_temp.expect_ok($$update public.professionals set description = 'Intervento DB admin' where id = current_setting('t.mv2')::uuid$$, 'DB admin: modifica interna di un sospeso');
select pg_temp.expect_status(current_setting('t.mv2')::uuid, 'suspended', 'DB admin: la modifica non cambia lo stato');
-- Revoca: solo super_admin tramite RPC
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select pg_temp.expect_ok($$select public.admin_reinstate_professional(current_setting('t.mv2')::uuid)$$, 'super_admin: admin_reinstate');
select pg_temp.expect_status(current_setting('t.mv2')::uuid, 'approved', 'profilo riattivato');
select pg_temp.expect_fail($$select public.admin_reinstate_professional(current_setting('t.mv2')::uuid)$$, 'reinstate su profilo non sospeso');
select pg_temp.expect_true($$select exists (select 1 from public.admin_audit_log
  where entity_id = current_setting('t.mv2') and action = 'professional_status_approved' and details->>'from' = 'suspended')$$, 'audit: revoca della sospensione');
reset role;
select pg_temp.expect_count($$select 1 from public.professionals where id = current_setting('t.mv2')::uuid and approved_by = '00000000-0000-0000-0000-00000000000a' and rejection_reason is null$$, 1, 'riattivazione firmata dal super_admin');
select pg_temp.expect_count($$select 1 from public.subscriptions where professional_id = current_setting('t.mv2')::uuid
  and trial_started_at::text || '|' || trial_ends_at::text = current_setting('t.trial_mv2')$$, 1, 'prova non riavviata ne prolungata da sospensione e ripristino');
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_count($$select 1 from public.professionals where id = current_setting('t.mv2')::uuid$$, 1, 'profilo riattivato di nuovo pubblico');
reset role;
-- La prova decorre anche durante la sospensione: scaduta, il profilo resta nascosto dopo il ripristino
update public.professionals set status = 'suspended', approved_at = null, approved_by = null where id = current_setting('t.mv2')::uuid;
update public.subscriptions set trial_started_at = now() - interval '31 days', trial_ends_at = now() - interval '1 day'
  where professional_id = current_setting('t.mv2')::uuid;
select pg_temp.as_user('00000000-0000-0000-0000-00000000000a', 'authenticated');
select public.admin_reinstate_professional(current_setting('t.mv2')::uuid);
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_count($$select 1 from public.professionals where id = current_setting('t.mv2')::uuid$$, 0, 'prova scaduta durante la sospensione: dopo il ripristino resta nascosto');
reset role;

-- 7) Autorizzazioni delle RPC e privilegi sulle funzioni -------------------------------------------------
do $$
declare bad text;
begin
  select string_agg(r.rolname || ':' || f.sig, ', ') into bad
  from (values ('anon'), ('service_role')) r(rolname),
       (values ('public.admin_reinstate_professional(uuid)'), ('public.admin_list_reviews(uuid)'), ('public.my_reviews()')) f(sig)
  where has_function_privilege(r.rolname, f.sig, 'execute');
  if bad is not null then raise exception 'FALLITO: EXECUTE non previsto: %', bad; end if;
  select string_agg(r.rolname || ':remoderate_on_child_change', ', ') into bad
  from (values ('anon'), ('authenticated'), ('service_role')) r(rolname)
  where has_function_privilege(r.rolname, 'public.remoderate_on_child_change()', 'execute');
  if bad is not null then raise exception 'FALLITO: trigger function richiamabile: %', bad; end if;
  if not (has_function_privilege('authenticated', 'public.admin_reinstate_professional(uuid)', 'execute')
      and has_function_privilege('authenticated', 'public.admin_list_reviews(uuid)', 'execute')
      and has_function_privilege('authenticated', 'public.my_reviews()', 'execute')
      and has_function_privilege('anon', 'public.is_professional_listed(uuid)', 'execute')) then
    raise exception 'FALLITO: privilegi EXECUTE mancanti';
  end if;
  raise notice 'OK   privilegi EXECUTE delle nuove funzioni';
end $$;
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e5', 'authenticated');
select pg_temp.expect_count($$select 1 from public.my_professional() where id is not null$$, 0, 'cliente: my_professional vuota (nessun dato altrui)');
select pg_temp.expect_fail($$select * from public.admin_list_professionals()$$, 'cliente: admin_list_professionals');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000e3', 'authenticated');
select pg_temp.expect_fail($$select * from public.admin_list_reviews()$$, 'professionista: admin_list_reviews');
select pg_temp.expect_count($$select 1 from public.my_reviews()$$, 0, 'professionista senza recensioni scritte: my_reviews vuota');
reset role;

do $$ begin raise notice 'TUTTI I TEST DI MODERAZIONE E VISIBILITA SUPERATI'; end $$;
rollback;
