-- Allineamento catalogo e profili professionali al frontend.
-- Migration additiva e idempotente: nessun dato esistente viene eliminato o sovrascritto,
-- ad eccezione del nome visualizzato della categoria 'climatizzazione'.
-- La regione non viene duplicata: la fonte unica e public.service_areas.

-- 1) Categorie mancanti (slug, id e sort_order delle categorie esistenti restano invariati)
insert into public.categories (slug, name, sort_order) values
  ('meccanico', 'Meccanico', 90),
  ('tecnico-informatico', 'Tecnico informatico', 100),
  ('serrature-e-porte', 'Serrature e porte', 110),
  ('traslochi', 'Traslochi', 120)
on conflict (slug) do nothing;

update public.categories set name = 'Climatizzatore'
where slug = 'climatizzazione' and name <> 'Climatizzatore';

-- 2) Nuove colonne di public.professionals
alter table public.professionals
  add column if not exists years_experience smallint
    check (years_experience between 0 and 80),
  add column if not exists services text[] not null default '{}'
    check (cardinality(services) <= 20
           and array_position(services, null) is null
           and char_length(array_to_string(services, ' ')) <= 1000);

-- 3) Privilegi espliciti: la migration 20261227220500 ha revocato il SELECT di tabella,
-- quindi le colonne nuove non sono leggibili ne modificabili finche non vengono concesse.
-- Le policy RLS esistenti restano l'unico filtro di riga (pubblico solo se approved,
-- scrittura solo del proprietario o del super-admin).
grant select (years_experience, services) on public.professionals to anon, authenticated;
grant update (years_experience, services) on public.professionals to authenticated;
