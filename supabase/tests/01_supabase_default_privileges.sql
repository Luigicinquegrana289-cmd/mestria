-- Solo test locali: replica i default privileges di Supabase (grant espliciti a anon,
-- authenticated e service_role su tabelle, funzioni e sequenze create dal ruolo postgres).
-- Eseguire DOPO 00_supabase_stub.sql e PRIMA delle migration. NON usare su Supabase reale.
alter default privileges for role postgres in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges for role postgres in schema public grant all on functions to anon, authenticated, service_role;
alter default privileges for role postgres in schema public grant all on sequences to anon, authenticated, service_role;
