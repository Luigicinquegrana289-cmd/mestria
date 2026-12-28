-- Test dei privilegi (grant) per anon, authenticated e service_role con default privileges
-- stile Supabase. Eseguire dopo migration e rls.test.sql (usa i dati creati da quest'ultimo).
\set ON_ERROR_STOP on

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

reset role;
-- Falsificazione audit via RPC e scrittura diretta
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_fail($$select public.write_audit('professional_status_approved','professional','fake','{}'::jsonb)$$, 'anon write_audit');
select pg_temp.expect_fail($$insert into public.admin_audit_log (action, entity_type) values ('x','y')$$, 'anon insert audit');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1', 'authenticated');
select pg_temp.expect_fail($$select public.write_audit('professional_status_approved','professional','fake','{}'::jsonb)$$, 'authenticated write_audit');
select pg_temp.expect_fail($$insert into public.admin_audit_log (action, entity_type) values ('x','y')$$, 'authenticated insert audit');
select pg_temp.expect_fail($$truncate public.admin_audit_log$$, 'authenticated truncate audit');
select pg_temp.as_user(null, 'service_role');
select pg_temp.expect_fail($$select public.write_audit('x','y','z','{}'::jsonb)$$, 'service_role write_audit');
select pg_temp.expect_fail($$truncate public.admin_audit_log$$, 'service_role truncate audit');
select pg_temp.expect_fail($$delete from public.admin_audit_log$$, 'service_role delete audit');
select pg_temp.expect_fail($$update public.admin_audit_log set action = 'x'$$, 'service_role update audit');
select pg_temp.expect_ok($$select count(*) from public.admin_audit_log$$, 'service_role legge audit');
reset role;
-- Anche il DB owner non puo truncare (trigger)
select pg_temp.expect_fail($$truncate public.admin_audit_log$$, 'postgres truncate audit (trigger)');

-- Funzioni di trigger e di audit non richiamabili dai ruoli API
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_fail($$select public.admin_approve_professional(gen_random_uuid())$$, 'anon admin_approve');
select pg_temp.expect_fail($$select public.resubmit_professional()$$, 'anon resubmit');
select pg_temp.expect_fail($$select public.my_professional()$$, 'anon my_professional');
select pg_temp.as_user(null, 'service_role');
select pg_temp.expect_fail($$select public.admin_approve_professional(gen_random_uuid())$$, 'service_role admin_approve');
reset role;

-- Nessuna funzione SECURITY DEFINER esposta oltre il necessario
do $$
declare bad text;
begin
  select string_agg(p.proname || ':' || r.rolname, ', ') into bad
  from pg_proc p
  join pg_namespace n on n.oid = p.pronamespace and n.nspname = 'public'
  cross join (values ('anon'), ('authenticated'), ('service_role')) r(rolname)
  where (p.prosecdef or p.prorettype = 'pg_catalog.trigger'::regtype)
    and has_function_privilege(r.rolname, p.oid, 'execute')
    and not (
      p.proname in ('is_super_admin','owns_professional','is_professional_approved','is_professional_listed')
      or (r.rolname = 'authenticated' and p.proname in ('admin_approve_professional',
          'admin_reject_professional','admin_suspend_professional','admin_reinstate_professional','admin_correct_professional_vat',
          'admin_list_professionals','my_professional','resubmit_professional',
          'my_reviews','admin_list_reviews'))
    );
  if bad is not null then raise exception 'FALLITO: EXECUTE non previsto: %', bad; end if;
  raise notice 'OK   EXECUTE su funzioni definer/trigger limitato al necessario';
end $$;

-- Colonne sensibili di professionals
select pg_temp.as_user(null, 'anon');
select pg_temp.expect_ok($$select id, slug, business_name, city, status, rating_avg from public.professionals$$, 'anon legge colonne pubbliche');
select pg_temp.expect_fail($$select approved_by from public.professionals$$, 'anon approved_by');
select pg_temp.expect_fail($$select owner_id from public.professionals$$, 'anon owner_id');
select pg_temp.expect_fail($$select submitted_at from public.professionals$$, 'anon submitted_at');
select pg_temp.expect_fail($$select rejection_reason from public.professionals$$, 'anon rejection_reason');
select pg_temp.expect_fail($$select * from public.professionals$$, 'anon select *');
select pg_temp.as_user('00000000-0000-0000-0000-0000000000c1', 'authenticated');
select pg_temp.expect_fail($$select approved_by from public.professionals$$, 'authenticated approved_by');
select pg_temp.expect_fail($$select owner_id from public.professionals$$, 'authenticated owner_id');
select pg_temp.expect_ok($$select id, slug, description, phone from public.professionals$$, 'authenticated legge colonne pubbliche');
reset role;

-- Privilegi di tabella: nessuna scrittura per anon, nessun UPDATE sui campi amministrativi
do $$
declare bad text;
begin
  select string_agg(c.relname || ':' || r.rolname || ':' || pr.priv, ', ') into bad
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace and n.nspname = 'public' and c.relkind = 'r'
  cross join (values ('anon')) r(rolname)
  cross join (values ('INSERT'),('UPDATE'),('DELETE'),('TRUNCATE')) pr(priv)
  where has_table_privilege(r.rolname, c.oid, pr.priv);
  if bad is not null then raise exception 'FALLITO: anon ha privilegi di scrittura: %', bad; end if;
  select string_agg(a, ', ') into bad
  from unnest(array['status','approved_at','approved_by','rejection_reason','rating_avg','review_count','owner_id']) a
  where has_column_privilege('authenticated', 'public.professionals', a, 'update')
     or has_column_privilege('anon', 'public.professionals', a, 'update');
  if bad is not null then raise exception 'FALLITO: UPDATE su colonne riservate: %', bad; end if;
  select string_agg(c.relname, ', ') into bad
  from pg_class c join pg_namespace n on n.oid = c.relnamespace and n.nspname = 'public' and c.relkind = 'r'
  where has_table_privilege('authenticated', c.oid, 'TRUNCATE');
  if bad is not null then raise exception 'FALLITO: authenticated ha TRUNCATE: %', bad; end if;
  raise notice 'OK   privilegi di tabella/colonna coerenti';
end $$;
\echo TUTTI I TEST DI PERMESSI SUPERATI
