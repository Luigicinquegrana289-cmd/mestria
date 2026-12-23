# Database Supabase - CINQUEXIA ARTIGIANI

Migration in `supabase/migrations/` (da applicare in ordine, con Supabase CLI `supabase db push` su un progetto di **staging** prima della produzione).

| File | Contenuto |
| --- | --- |
| `..0100_profiles_and_roles.sql` | `profiles`, ruoli, protezione del ruolo `super_admin`, trigger di registrazione |
| `..0200_professionals_catalog.sql` | `categories`, `professionals`, `professional_private`, `professional_categories`, `service_areas`, `professional_images` |
| `..0300_reviews_favorites.sql` | `reviews`, `favorites`, aggregati di valutazione |
| `..0400_subscriptions_audit.sql` | `subscription_plans`, `subscriptions`, `payment_events` (predisposizione PayPal), `admin_audit_log`, RPC di approvazione/rifiuto |
| `..0500_security_hardening.sql` | EXECUTE minimo sulle funzioni, audit protetto da TRUNCATE, colonne sensibili nascoste, RPC `my_professional`, `resubmit_professional`, `admin_list_professionals`, `admin_suspend_professional` |

## Assegnare il super-amministratore (manuale, una tantum)

Nessuna identita e scritta nel codice. Dopo la registrazione di Luigi tramite l'app, esegui **dal SQL Editor di Supabase** (sessione `postgres`, non dall'API):

```sql
update public.profiles set role = 'super_admin'
where id = (select id from auth.users where email = '<EMAIL_DI_LUIGI>');
```

Il ruolo e modificabile solo da sessioni `postgres`/`supabase_admin`; un indice unico consente un solo `super_admin`.

## Regole principali

- Professionisti: `pending` -> `approved`/`rejected` solo tramite `admin_approve_professional` / `admin_reject_professional` (o update diretto del super-admin). Il proprietario puo solo ripresentare un profilo `rejected`.
- Prova di 30 giorni creata da trigger **solo all'approvazione** (`trial_started_at = approved_at`), una sola volta per professionista. Piano `annual`: 5000 centesimi EUR/anno.
- Visibilita pubblica (anon) solo per professionisti `approved` e relative aree/immagini/recensioni. `professional_private` (P.IVA, email) mai pubblico.
- `subscriptions`, `payment_events`, `admin_audit_log`: nessuna scrittura da client; PayPal futuro scrivera con `service_role` da una Edge Function.

## Note per il frontend

- `anon`/`authenticated` leggono `professionals` solo con colonne esplicite (mai `select *`): `owner_id`, `approved_by`, `submitted_at`, `rejection_reason` non sono leggibili. Nelle `update` filtra per `id`, non per `owner_id`.
- Dati completi del proprio profilo: `rpc('my_professional')`; dashboard admin: `rpc('admin_list_professionals')`.
- Nessun `update` diretto su stato/approvazione: usa `admin_approve_professional`, `admin_reject_professional`, `admin_suspend_professional` (admin) e `resubmit_professional` (proprietario).

## Test

Richiedono Docker e girano solo su un Postgres 16 temporaneo locale, con stub di `auth`/ruoli e default privileges simulati di Supabase (nessun progetto Supabase reale viene contattato):

```bash
docker run -d --name pgtest -e POSTGRES_PASSWORD=test postgres:16
for f in supabase/tests/00_supabase_stub.sql supabase/tests/01_supabase_default_privileges.sql \
         supabase/migrations/*.sql supabase/tests/rls.test.sql supabase/tests/permissions.test.sql; do
  docker exec -i pgtest psql -U postgres -v ON_ERROR_STOP=1 -q -f - < $f || break; done
docker rm -f pgtest
```
