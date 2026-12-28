# CINQUEXIA ARTIGIANI

**Il talento giusto. Il lavoro fatto bene.**

CINQUEXIA ARTIGIANI è un MVP frontend mobile-first per un marketplace italiano che mette in contatto diretto clienti e artigiani. L'interfaccia è in italiano e comprende ricerca, schede professionista, registrazione, stato di verifica e aree dashboard dimostrative.

## Avvio in locale

Requisiti: Node.js 20+ e npm.

```bash
npm install
npm run dev
```

Per verificare la build di produzione:

```bash
npm run build
npm run preview
```

Copia `.env.example` in `.env` e inserisci i valori del progetto Supabase per configurare il client locale:

```env
VITE_SITE_URL=<URL pubblico dell'app, opzionale>
VITE_SUPABASE_URL=<Project URL>
VITE_SUPABASE_PUBLISHABLE_KEY=<Publishable key>
```

Puoi copiare entrambi i valori dalla schermata di connessione Supabase per React + Vite. `VITE_SITE_URL` (es. `https://mestria-gray.vercel.app`, da impostare anche su Vercel) fissa l'origine usata nei link delle email di conferma e recupero password; se è vuota si usa l'origine del browser. `.env` è ignorato da Git. Nel frontend usa esclusivamente la publishable key: non inserire chiavi segrete o `service_role`. L'app continua a usare i dati dimostrativi; questa configurazione non crea tabelle, non modifica dati e non esegue migrazioni.

## Flussi inclusi

- Homepage responsive con categorie, ricerca per professione/località e professionisti in evidenza.
- Risultati filtrabili per categoria, località e valutazione, con ordinamento.
- Profili professionali con descrizione, galleria, zone servite e collegamenti diretti a telefono e WhatsApp.
- Layout per accesso e registrazione clienti e professionisti.
- Modulo professionista multi-step con categorie, località, portfolio e schermata di attesa verifica.
- Layout dashboard dimostrativi per cliente, professionista e amministratore.
- Regole commerciali mostrate nell'interfaccia: clienti gratis; nessuna commissione; 30 giorni di prova dopo approvazione e pubblicazione; poi €50/anno.

## Architettura e limiti attuali

Il frontend usa React, TypeScript, Vite, Tailwind CSS e React Router. I contratti in `src/lib/contracts.ts` definiscono i confini per autenticazione, repository dei professionisti e storage portfolio, pronti per un adapter Supabase senza collegamenti o credenziali reali. Dati di esempio e schermate sono locali al client. Le illustrazioni di esempio sono file SVG inclusi nel progetto. I moduli di accesso/registrazione non creano account; l'invio del profilo non lo salva né attiva una vera revisione; dashboard e recensioni mostrano contenuti dimostrativi.

Per andare in produzione occorrerà realizzare e configurare un backend: Supabase Auth, database e Storage con policy RLS, verifica amministrativa lato server e notifiche. Il client Supabase è configurabile tramite `VITE_SUPABASE_URL` e `VITE_SUPABASE_PUBLISHABLE_KEY`; non inserire mai chiavi private o `service_role` nel frontend. I pagamenti non sono implementati (integrazione PayPal prevista in futuro): l'abbonamento e il periodo di prova sono solo comunicati nell'interfaccia. L'integrazione futura dovrà passare da endpoint server sicuri e webhook verificati; non esporre chiavi segrete o creare pagamenti dal browser.

Prima del lancio, sostituire i dati e le immagini dimostrative, definire privacy/termini e verificare contatti, prezzi e flussi operativi.
