# Database Supabase - CINQUEXIA ARTIGIANI

Migration in `supabase/migrations/` (da applicare in ordine).

> **Fase attuale: solo preparazione e test in locale.** Non applicare le migration al progetto Supabase remoto: niente `supabase link`, `db push`, `migration up` o `migration repair`, ne esecuzione manuale dal SQL Editor, finche non verra autorizzato esplicitamente. In seguito la prima applicazione andra fatta su un progetto di **staging**, prima della produzione.

## Configurazione locale della CLI

`supabase/config.jsonc` (formato predefinito della Supabase CLI 3.x, devDependency del progetto) e una configurazione **esclusivamente locale**:

- `project_id` (`cinquexia-artigiani`) e solo un nome per distinguere lo stack locale; non e un riferimento al progetto remoto.
- Non contiene `project_ref`, credenziali o chiavi: i segreti sono solo riferimenti `env(...)`.
- Il progetto remoto non e collegato (nessun `supabase link`).
- `db.major_version` e provvisoriamente `17`: va allineata alla versione del database remoto prima dell'uso.
- Validazione locale (non contatta il remoto): `npx supabase config validate`.

## Migration

| File | Contenuto |
| --- | --- |
| `20261227220100_profiles_and_roles.sql` | `profiles`, ruoli, protezione del ruolo `super_admin`, trigger di registrazione |
| `20261227220200_professionals_catalog.sql` | `categories`, `professionals`, `professional_private`, `professional_categories`, `service_areas`, `professional_images` |
| `20261227220300_reviews_favorites.sql` | `reviews`, `favorites`, aggregati di valutazione |
| `20261227220400_subscriptions_audit.sql` | `subscription_plans`, `subscriptions`, `payment_events` (predisposizione PayPal), `admin_audit_log`, RPC di approvazione/rifiuto |
| `20261227220500_security_hardening.sql` | EXECUTE minimo sulle funzioni, audit protetto da TRUNCATE, colonne sensibili nascoste, RPC `my_professional`, `resubmit_professional`, `admin_list_professionals`, `admin_suspend_professional` |
| `20261227220600_catalog_alignment.sql` | 4 categorie aggiuntive (12 totali), nome "Climatizzatore" (slug `climatizzazione` invariato), colonne `professionals.years_experience` (0-80, facoltativa) e `professionals.services` (`text[]`, max 20 voci e 1000 caratteri complessivi) con SELECT/UPDATE espliciti per colonna. Idempotente |
| `20261227220700_url_constraints.sql` | CHECK su `professionals.website` e `profiles.avatar_url`: solo `http`/`https` con host valido (no `javascript:`, `data:`, IP, `localhost`, userinfo). Vincoli validati: la migration fallisce se esistono dati non validi, senza modificarli |
| `20261227220800_professional_status_suspended.sql` | Nuovo valore `suspended` di `professional_status` (file separato: un nuovo valore di enum non e utilizzabile nella stessa transazione) |
| `20261227220900_suspension_and_remoderation.sql` | Ri-moderazione delle modifiche sensibili (guard + trigger sulle tabelle figlie), sospensione non aggirabile, RPC `admin_reinstate_professional`; `admin_approve_professional` non revoca piu una sospensione |
| `20261227221000_listing_visibility.sql` | `is_professional_listed()`: visibilita pubblica solo con prova valida o abbonamento attivo, valutata a ogni query; prova avviata solo da approvazione autentica; consenso esplicito per il rinnovo automatico |
| `20261227221100_reviews_privacy.sql` | `author_id` delle recensioni non leggibile da `anon`/`authenticated`; RPC `my_reviews()` e `admin_list_reviews()` |
| `20261227221200_approval_requires_private_data.sql` | Trigger `professionals_require_private_data`: nessun passaggio a `approved` (`admin_approve_professional`, `admin_reinstate_professional`) senza P.IVA valida (`professional_private.vat_number`, 11 cifre con `IT` opzionale) e telefono (`professionals.phone`) non vuoto; errore `23514`. Esenti solo le sessioni DB admin (`role = none`) |
| `20261227221300_vat_protection_after_approval.sql` | Trigger `professional_private_guard`: la P.IVA di un profilo approvato non è cancellabile né svuotabile; una modifica valida riporta il profilo a `pending` (nuova moderazione) con audit `professional_vat_changed` senza P.IVA; profilo sospeso: nessuna modifica. RPC `admin_correct_professional_vat(id, vat, motivo)` riservata al super_admin (audit senza P.IVA; il motivo non deve contenere la P.IVA). Esenti le sessioni DB admin |

La regione non e duplicata in `professionals`: la fonte unica per citta, CAP, provincia e regione e `service_areas`.

## Assegnare il super-amministratore (manuale, una tantum)

Nessuna identita e scritta nel codice. Dopo la registrazione di Luigi tramite l'app, esegui **dal SQL Editor di Supabase** (sessione `postgres`, non dall'API):

```sql
update public.profiles set role = 'super_admin'
where id = (select id from auth.users where email = '<EMAIL_DI_LUIGI>');
```

Il ruolo e modificabile solo da sessioni `postgres`/`supabase_admin`; un indice unico consente un solo `super_admin`.

## Regole principali

- **Stati del professionista:** `pending`, `approved`, `rejected`, `suspended`. Solo il super-admin cambia stato, tramite `admin_approve_professional` (da `pending`/`rejected`), `admin_reject_professional` (da `pending`), `admin_suspend_professional` (da `approved`, con motivo) e `admin_reinstate_professional` (da `suspended`). Il proprietario puo solo ripresentare un profilo `rejected` con `resubmit_professional`.
- **Sospensione (`suspended`):** il proprietario non puo ripresentare il profilo ne modificare i campi pubblici o le righe collegate (aree, categorie, immagini); l'unica uscita e `admin_reinstate_professional`, riservata al super-admin e registrata in `admin_audit_log`. Anche `service_role` e soggetto al blocco; solo le sessioni DB admin (`postgres`/`supabase_admin`) possono intervenire direttamente.
- **Ri-moderazione:** se il proprietario (o `service_role`) modifica un profilo `approved` in `business_name`, `slug`, `description`, `phone`, `whatsapp`, `website`, `city`, `postal_code`, `years_experience`, `services`, oppure inserisce/modifica/elimina righe di `service_areas`, `professional_categories`, `professional_images`, il profilo torna `pending` (invisibile) finche il super-admin non lo riapprova. Le modifiche del super-admin e delle sessioni DB admin non ri-moderano. Valutazioni e recensioni restano.
- **Prova gratuita:** 30 giorni dalla **prima** approvazione autentica (`approved_by` = super-admin), creata dal trigger di stato. Continua a decorrere anche in `pending` e `suspended` e non viene mai riavviata da una nuova approvazione. Un `INSERT`/`UPDATE` diretto con `status = 'approved'` senza approvazione autentica non avvia alcuna prova. Piano `annual`: 5000 centesimi EUR/anno.
- **Visibilita pubblica:** un profilo (e le sue aree, categorie, immagini e recensioni) e pubblico solo se `approved` **e** (prova valida, oppure abbonamento `active`/`canceled` con `current_period_end` futuro). La condizione e valutata a ogni query con `now()`: non serve alcun job e, se uno manca, un profilo scaduto resta nascosto. Senza abbonamento valido il profilo non e pubblico; il proprietario e il super-admin lo vedono sempre. Nuove recensioni e preferiti sono possibili solo su profili visibili.
- **Rinnovo automatico:** `subscriptions.auto_renew` e `false` di default; puo diventare `true` solo con `auto_renew_consent_at`, `payment_method_authorized_at`, `provider` e `provider_subscription_id` valorizzati (CHECK). Una prova gratuita non si trasforma mai in addebito senza consenso esplicito. Gli stati `active` richiedono un periodo di validita.
- `professional_private` (P.IVA, email) mai pubblico. `subscriptions`, `payment_events`, `admin_audit_log`: nessuna scrittura da client; PayPal futuro scrivera con `service_role` da una Edge Function.
- **Recensioni anonime:** `author_id` non e leggibile da `anon`/`authenticated` (grant per colonna). Le proprie recensioni: `rpc('my_reviews')`; moderazione: `rpc('admin_list_reviews')`. `service_role` (backend) puo leggerlo.

## Note per il frontend

- `anon`/`authenticated` leggono `professionals` solo con colonne esplicite (mai `select *`): `owner_id`, `approved_by`, `submitted_at`, `rejection_reason` non sono leggibili. Nelle `update` filtra per `id`, non per `owner_id`.
- **Recensioni:** mai `select *`, mai `RETURNING *` (nemmeno `insert(...).select()` senza colonne) e mai filtri su `author_id`: la colonna non e leggibile e la query fallisce. Seleziona `id, professional_id, rating, comment, created_at, updated_at`; per modificare o eliminare una propria recensione filtra per `id` (la RLS verifica la proprieta); evita `upsert` su `reviews`. Le proprie recensioni: `rpc('my_reviews')`.
- Dati completi del proprio profilo (incluso `status`, anche `suspended`, e il motivo): `rpc('my_professional')`; dashboard admin: `rpc('admin_list_professionals')`, `rpc('admin_list_reviews')`.
- Nessun `update` diretto su stato/approvazione: usa `admin_approve_professional`, `admin_reject_professional`, `admin_suspend_professional`, `admin_reinstate_professional` (admin) e `resubmit_professional` (proprietario).
- Dopo una modifica sensibile di un profilo approvato lo stato diventa `pending` e il profilo sparisce dalle liste pubbliche: la UI deve avvisare il proprietario. Un profilo senza prova valida o abbonamento attivo non compare nelle query pubbliche (risultato vuoto, non un errore).
- Il tipo `ProfessionalStatus` (`src/lib/contracts.ts`) include `suspended`.
- `website` e `avatar_url` devono essere URL `http`/`https` con dominio (no IP, no `localhost`, host IDN in punycode).

## Test

Richiedono Docker e girano solo su un Postgres 16 temporaneo locale, con stub di `auth`/ruoli e default privileges simulati di Supabase (nessun progetto Supabase reale viene contattato). Il container ha un nome univoco e viene rimosso a fine esecuzione, anche in caso di errore; non tocca container preesistenti:

```bash
PG="pgtest-$$-$RANDOM"
trap 'docker rm -f "$PG" >/dev/null 2>&1' EXIT
docker run -d --name "$PG" -e POSTGRES_PASSWORD=test postgres:16
until docker exec "$PG" pg_isready -U postgres -h 127.0.0.1 >/dev/null 2>&1; do sleep 1; done; sleep 3
for f in supabase/tests/00_supabase_stub.sql supabase/tests/01_supabase_default_privileges.sql \
         supabase/migrations/*.sql supabase/tests/rls.test.sql supabase/tests/permissions.test.sql \
         supabase/migrations/20261227220600_catalog_alignment.sql supabase/tests/catalog_alignment.test.sql \
         supabase/tests/moderation_visibility.test.sql supabase/tests/approval_requirements.test.sql supabase/tests/vat_protection.test.sql; do
  docker exec -i "$PG" psql -U postgres -v ON_ERROR_STOP=1 -q -f - < "$f" || break; done
```

- `rls.test.sql` lascia i suoi dati nel database temporaneo; `permissions.test.sql`, `catalog_alignment.test.sql`, `moderation_visibility.test.sql`, `approval_requirements.test.sql` e `vat_protection.test.sql` ne dipendono (super-admin) e vanno eseguiti dopo.
- La migration `catalog_alignment` e riapplicata prima del suo test per verificarne l'idempotenza. Le migration 07-13 non sono idempotenti: non vanno riapplicate.
- `catalog_alignment.test.sql`, `moderation_visibility.test.sql`, `approval_requirements.test.sql` e `vat_protection.test.sql` girano in una transazione annullata (`rollback`) e usano solo utenti e URL fittizi (`example.test`, `example.com`).

## Autenticazione frontend (Supabase Auth)

Il frontend usa solo la chiave pubblicabile (`VITE_SUPABASE_URL`, `VITE_SUPABASE_PUBLISHABLE_KEY` in `.env.local`, mai committato). `src/lib/supabase.ts` rifiuta chiavi `sb_secret_*` e JWT `service_role`; senza variabili il sito resta in modalità demo e le azioni di accesso sono disabilitate.

- **Ruolo**: non viene mai inviato in registrazione. `handle_new_user` crea sempre un profilo `customer`; il frontend legge il ruolo da `profiles` (RLS) e reindirizza: `customer` → `/dashboard/cliente`, `professional` → `/dashboard/professionista`, `super_admin` → `/dashboard/admin`. `RequireRole` blocca le rotte riservate (nessuna sessione → `/accesso`, email non verificata → `/verifica-email`, ruolo diverso → la propria area).
- **Professionisti e dati personali**: in `user_metadata` (visibile nel JWT e modificabile dall'utente) finiscono solo `full_name` e una bozza non riservata (ragione sociale, categorie, città, CAP, zone, descrizione, sito). P.IVA e telefono non vengono raccolti alla registrazione e non sono mai salvati in `user_metadata`, `localStorage` o `sessionStorage`. Dopo la verifica email e il primo login l'onboarding crea il profilo `pending` (il trigger promuove a `professional`), categorie e zone, imposta `professional_private.contact_email` con l'email di Auth (nessuna duplicazione nei metadati) e svuota la bozza; è riprendibile e idempotente e non sovrascrive la P.IVA già salvata. La dashboard professionista mostra poi il modulo «dati riservati»: P.IVA (validata, 11 cifre) in `professional_private` e telefono in `professionals.phone`, scritti con la sessione autenticata e le policy RLS esistenti, da qualunque dispositivo. Le foto non vengono ancora caricate (manca il bucket Storage). Account creati con versioni precedenti del codice potrebbero avere P.IVA nei metadati: ripulirli prima del lancio.
- **Super admin**: assegnabile solo manualmente dal database, una tantum; nessun account admin viene creato dal codice.
- **Test**: `npm test` (Vitest, client Supabase finto, nessuna rete).

### Configurazione manuale richiesta sul progetto Supabase (dashboard)

1. Auth → Providers → Email: abilitare "Confirm email".
2. Auth → URL Configuration: Site URL del sito; aggiungere alle Redirect URLs `<origine>/accesso` e `<origine>/reimposta-password` (anche per localhost e per l'URL usato nei test su iPhone).
3. Auth → Password: lunghezza minima 8, richiedere lettere e cifre (come `supabase/config.jsonc`).
4. Produzione: SMTP personalizzato e verifica dei rate limit delle email.
5. Template email: usare i link predefiniti (flusso PKCE).
