import { useState } from "react";
import { Link, Route, Routes, useLocation } from "react-router-dom";
import {
  ArrowRight,
  ArrowUpRight,
  BadgeCheck,
  Check,
  ChevronDown,
  Clock3,
  FileCheck2,
  HeartHandshake,
  MapPin,
  MessageCircle,
  Phone,
  Search,
  ShieldCheck,
  Sparkles,
  Star,
  UserRound,
  WalletCards,
} from "lucide-react";
import {
  Brand,
  CategoryCard,
  DashboardSidebar,
  FieldLabel,
  FilePicker,
  Footer,
  Header,
  MobileFilters,
  ProfessionalCard,
  Rating,
  SearchBar,
  SectionHeading,
} from "./components";
import { categories, professionals } from "./data";

function HomePage() {
  return (
    <>
      <section className="hero">
        <div className="container hero-grid">
          <div className="hero-copy">
            <span className="hero-kicker"><span className="gold-dot" /> IL TALENTO GIUSTO. IL LAVORO FATTO BENE.</span>
            <h1>Le mani giuste,<br />proprio <em>dietro l'angolo.</em></h1>
            <p className="hero-description">Trova artigiani e professionisti di fiducia vicino a te. Un lavoro fatto bene inizia dalla persona giusta.</p>
            <SearchBar />
            <div className="hero-trust"><span><ShieldCheck size={16} /> Profili verificati</span><i /><span>Gratis per chi cerca</span></div>
          </div>
          <div className="hero-visual">
            <div className="hero-image-frame">
              <img alt="Artigiano al lavoro nel suo laboratorio" src="/images/bottega.svg" />
              <div className="hero-image-shade" />
              <div className="hero-image-caption"><span className="caption-line" /><span>IL VALORE DEL SAPER FARE</span></div>
            </div>
            <div className="hero-note"><span className="hero-note-icon"><HeartHandshake size={20} /></span><span><strong>Persone vere.<br />Lavori fatti bene.</strong><small>Ogni giorno, in tutta Italia.</small></span></div>
            <div className="hero-stamp"><span>FATTO</span><strong>bene</strong><span>IN ITALIA</span></div>
          </div>
        </div>
      </section>

      <section className="trust-strip">
        <div className="container trust-inner"><span>UN MODO PIÙ SEMPLICE DI TROVARE CHI SA FARE</span><div><span><BadgeCheck size={17} /> Professionisti verificati</span><span><WalletCards size={17} /> Nessuna commissione</span><span><UserRound size={17} /> Contatto diretto</span></div></div>
      </section>

      <section className="section categories-section" id="categorie">
        <div className="container">
          <SectionHeading eyebrow="TROVA LA PERSONA GIUSTA" title="Di cosa hai bisogno?" description="Dalla piccola riparazione al progetto dei tuoi sogni. C'è chi sa come farlo." link="Tutte le categorie" />
          <div className="category-grid">{categories.map((category) => <CategoryCard key={category.name} {...category} />)}</div>
        </div>
      </section>

      <section className="section featured-section">
        <div className="container">
          <SectionHeading eyebrow="SCELTI CON CURA" title="Professionisti vicino a te" description="Artigiani apprezzati dalla community, pronti a darti una mano." link="Scopri tutti" />
          <div className="featured-grid">{professionals.slice(0, 3).map((professional) => <ProfessionalCard key={professional.slug} professional={professional} featured />)}</div>
        </div>
      </section>

      <section className="section how-section" id="come-funziona">
        <div className="container how-layout">
          <div className="how-copy"><span className="eyebrow">CHIARO, COME DOVREBBE ESSERE</span><h2>Un buon lavoro<br />inizia da un <em>incontro.</em></h2><p>Niente giri strani. Solo persone competenti, informazioni chiare e il contatto diretto con chi farà il lavoro.</p><Link className="button button-light" to="/risultati">Trova il tuo professionista <ArrowRight size={17} /></Link></div>
          <div className="steps-list">
            <Step number="01" title="Raccontaci di cosa hai bisogno" body="Cerca una professione e indica la tua città. Ci pensiamo noi a mostrarti chi c'è vicino." icon={SearchIcon} />
            <Step number="02" title="Conosci chi se ne intende" body="Guarda i profili, i lavori e le recensioni. Scegli con calma, senza impegno." icon={CheckIcon} />
            <Step number="03" title="Parlatevi direttamente" body="Una chiamata o un messaggio WhatsApp. Vi mettete d'accordo voi, senza intermediari." icon={PhoneIcon} last />
          </div>
        </div>
      </section>

      <section className="join-banner">
        <div className="container join-banner-inner"><div><span className="eyebrow">PER CHI SA FARE</span><h2>Il tuo lavoro merita<br />di essere trovato.</h2><p>Unisciti a una community che dà valore al tuo mestiere.</p></div><Link className="button button-primary" to="/registrazione-professionista">Crea il tuo profilo <ArrowRight size={17} /></Link><span className="join-decoration">M</span></div>
      </section>
    </>
  );
}

function SearchIcon() { return <Search size={20} />; }
function CheckIcon() { return <Check size={20} />; }
function PhoneIcon() { return <Phone size={20} />; }

function Step({ number, title, body, icon: Icon, last }: { number: string; title: string; body: string; icon: () => JSX.Element; last?: boolean }) {
  return <div className={`step ${last ? "step-last" : ""}`}><span className="step-number">{number}</span><span className="step-icon"><Icon /></span><div><h3>{title}</h3><p>{body}</p></div></div>;
}

function SearchPage() {
  const location = useLocation();
  const params = new URLSearchParams(location.search);
  const query = params.get("q") ?? "";
  const place = params.get("luogo") ?? "";
  const [category, setCategory] = useState(query);
  const [ratingOnly, setRatingOnly] = useState(false);
  const [locality, setLocality] = useState(place);
  const [mobileOpen, setMobileOpen] = useState(false);
  const [sort, setSort] = useState("Consigliati");
  const results = professionals.filter((professional) => {
    const matchesCategory = !category || professional.trade.toLocaleLowerCase("it").includes(category.toLocaleLowerCase("it")) || professional.name.toLocaleLowerCase("it").includes(category.toLocaleLowerCase("it")) || category.toLocaleLowerCase("it") === "tutti";
    const matchesLocation = !locality || professional.city.toLocaleLowerCase("it").includes(locality.toLocaleLowerCase("it")) || professional.region.toLocaleLowerCase("it").includes(locality.toLocaleLowerCase("it")) || professional.postalCode === locality;
    return matchesCategory && matchesLocation && (!ratingOnly || professional.rating >= 4.8);
  });
  const orderedResults = [...results].sort((a, b) => sort === "Valutazione" ? b.rating - a.rating : sort === "Recensioni" ? b.reviews - a.reviews : 0);
  const resultNoun = orderedResults.length === 1 ? "professionista" : "professionisti";
  const filterControls = (
    <>
      <label className="filter-label">Categoria<select onChange={(event) => setCategory(event.target.value)} value={category}><option value="">Tutte le categorie</option>{categories.map((item) => <option key={item.name} value={item.name}>{item.name}</option>)}</select></label>
      <label className="filter-label">Dove<select onChange={(event) => setLocality(event.target.value)} value={locality}><option value="">Tutta Italia</option><option value="Milano">Milano</option><option value="Roma">Roma</option><option value="Torino">Torino</option><option value="Bologna">Bologna</option></select></label>
      <label className="filter-checkbox"><input checked={ratingOnly} onChange={(event) => setRatingOnly(event.target.checked)} type="checkbox" /><span className="custom-check"><Check size={12} /></span><span>4,8 e oltre</span><Star fill="currentColor" size={14} /></label>
    </>
  );
  return (
    <main className="results-page"><div className="container">
      <div className="breadcrumb"><Link to="/">Home</Link><span>/</span><span>Professionisti</span></div>
      <div className="results-search"><SearchBar compact initialPlace={place} initialQuery={query} /></div>
      <div className="results-heading"><div><span className="eyebrow">TROVA IL PROFESSIONISTA GIUSTO</span><h1>{category ? `${category} vicino a te` : "Professionisti vicino a te"}</h1><p>{orderedResults.length} {resultNoun} {locality ? `a ${locality}` : "in tutta Italia"}. Scegli con cura, senza fretta.</p></div><label className="sort-control">Ordina per <select onChange={(event) => setSort(event.target.value)} value={sort}><option>Consigliati</option><option>Valutazione</option><option>Recensioni</option></select><ChevronDown size={14} /></label></div>
      <MobileFilters onToggle={() => setMobileOpen((open) => !open)} open={mobileOpen}><div className="filter-list">{filterControls}</div></MobileFilters>
      <div className="results-layout"><aside className="filters-panel"><span className="filter-title">Filtra i risultati</span><div className="filter-list">{filterControls}</div><div className="filter-note"><ShieldCheck size={17} /><span><strong>Scelte più sicure</strong>Ogni profilo viene controllato dal nostro team.</span></div></aside>
        <div className="results-grid">{orderedResults.length ? orderedResults.map((professional) => <ProfessionalCard key={professional.slug} professional={professional} />) : <div className="empty-results"><Search size={30} /><h3>Nessun professionista trovato</h3><p>Prova a cambiare categoria o località: potresti trovare la persona giusta poco più in là.</p><button className="button button-outline" onClick={() => { setCategory(""); setLocality(""); setRatingOnly(false); }} type="button">Rimuovi i filtri</button></div>}</div>
      </div>
    </div></main>
  );
}

function ProfilePage() {
  const location = useLocation();
  const pathParts = location.pathname.split("/").filter(Boolean);
  const slug = pathParts[pathParts.length - 1];
  const professional = professionals.find((item) => item.slug === slug) ?? professionals[0];
  return (
    <main className="profile-page"><div className="container">
      <div className="breadcrumb"><Link to="/">Home</Link><span>/</span><Link to="/risultati">{professional.trade}</Link><span>/</span><span>{professional.name}</span></div>
      <div className="profile-layout"><div className="profile-main">
        <div className="profile-gallery"><img alt={`${professional.name}, ${professional.trade.toLowerCase()} al lavoro`} src={professional.image} /><div className="gallery-secondary"><img alt="Dettaglio di un lavoro artigianale" src="/images/falegnameria.svg" /><img alt="Attrezzi e materiali di lavoro" src="/images/bottega.svg" /><button className="gallery-more"><span>+ 8 foto</span><small>Guarda la galleria</small></button></div></div>
        <div className="profile-intro"><div className="profile-copy"><span className="eyebrow">{professional.trade.toUpperCase()} · {professional.city.toUpperCase()}</span><h1>{professional.name}</h1><div className="profile-meta"><span><MapPin size={15} /> {professional.city}, {professional.region}</span><span><span className="meta-divider" /><Rating value={professional.rating} /> <span className="review-link">({professional.reviews} recensioni)</span></span><span><span className="meta-divider" />{professional.years} anni di esperienza</span></div></div><span className="verified-seal"><BadgeCheck size={17} /> Profilo verificato</span></div>
        <div className="profile-section"><h2>Un po' di me</h2><p>{professional.description} Ogni cliente ha esigenze diverse: ascolto quello che ti serve e troviamo insieme la soluzione migliore. Preventivi chiari e nessun impegno.</p></div>
        <div className="profile-section"><h2>Di cosa mi occupo</h2><div className="service-chips">{professional.services.map((service) => <span key={service}><Check size={14} /> {service}</span>)}</div></div>
        <div className="profile-section"><h2>Dove arrivo</h2><div className="service-area"><MapPin size={18} /><div><strong>{professional.city} e dintorni</strong><p>Disponibile in tutta la provincia e nei comuni limitrofi.</p></div></div></div>
        <div className="profile-section profile-reviews"><div><h2>La parola a chi mi ha scelto</h2><span className="review-summary"><Rating value={professional.rating} /> <span>su {professional.reviews} recensioni verificate</span></span></div><blockquote>“Puntuale, preciso e molto disponibile. Ha spiegato tutto con chiarezza. Il lavoro è stato fatto davvero bene.”<cite>— Martina R. · cliente MESTRIA</cite></blockquote></div>
      </div>
      <aside className="contact-card"><span className="contact-label">CONTATTA DIRETTAMENTE</span><h2>Hai un lavoro da fare?</h2><p>Parla direttamente con {professional.name}. Nessuna commissione, nessun intermediario.</p>      <a className="button button-primary contact-button" href={`tel:${professional.phone.replace(/\s/g, "")}`}><Phone size={17} /> Chiama {professional.phone}</a><a className="button button-whatsapp contact-button" href={`https://wa.me/${professional.phone.replace(/\D/g, "")}`} rel="noreferrer" target="_blank"><MessageCircle size={17} /> Scrivi su WhatsApp</a><div className="contact-divider"><span>in tutta tranquillità</span></div><div className="contact-safe"><ShieldCheck size={17} /><span><strong>Sei tu a decidere.</strong> Contatti il professionista senza costi, impegni o intermediari.</span></div><button className="save-profile"><span><HeartIcon /></span> Salva tra i preferiti</button></aside>
      </div>
    </div></main>
  );
}

function HeartIcon() { return <svg aria-hidden="true" fill="none" height="17" viewBox="0 0 24 24" width="17"><path d="M20.8 4.6a5.5 5.5 0 0 0-7.8 0L12 5.7l-1.1-1.1a5.5 5.5 0 0 0-7.8 7.8l1.1 1.1L12 21l7.8-7.5 1.1-1.1a5.5 5.5 0 0 0-.1-7.8Z" stroke="currentColor" strokeLinecap="round" strokeLinejoin="round" strokeWidth="1.7" /></svg>; }

function AccessPage() {
  const [role, setRole] = useState<"cliente" | "professionista">("cliente");
  const [notice, setNotice] = useState("");
  return (
    <main className="auth-page"><div className="auth-card"><div className="auth-brand"><Brand /></div><span className="eyebrow">BENTORNATO SU MESTRIA</span><h1>Accedi al tuo spazio.</h1><p className="auth-subtitle">Ci fa piacere rivederti. Accedi al tuo account per continuare.</p><div className="role-switch"><button className={role === "cliente" ? "role-active" : ""} onClick={() => setRole("cliente")} type="button"><UserRound size={16} /> Sono un cliente</button><button className={role === "professionista" ? "role-active" : ""} onClick={() => setRole("professionista")} type="button"><BriefcaseIcon /> Sono un professionista</button></div><form className="stacked-form" onSubmit={(event) => { event.preventDefault(); setNotice("L'accesso non è attivo in questa demo: non è configurato alcun servizio di autenticazione."); }}><FieldLabel label="Indirizzo email"><input autoComplete="email" placeholder="nome@esempio.it" required type="email" /></FieldLabel><FieldLabel label="Password"><input autoComplete="current-password" placeholder="La tua password" required type="password" /></FieldLabel><div className="auth-form-note"><label><input type="checkbox" /> Ricordami</label><a href="#recupero">Password dimenticata?</a></div><button className="button button-primary auth-submit" type="submit">Accedi <ArrowRight size={17} /></button></form>{notice && <p className="demo-form-notice" role="status">{notice}</p>}<div className="auth-bottom">Non hai ancora un account? <Link to={role === "professionista" ? "/registrazione-professionista" : "/registrazione"}>Registrati gratuitamente <ArrowUpRight size={15} /></Link></div><span className="demo-caption">Accesso dimostrativo · autenticazione non configurata</span></div></main>
  );
}

function CustomerRegistrationPage() {
  const [notice, setNotice] = useState("");
  return <main className="auth-page"><div className="auth-card"><div className="auth-brand"><Brand /></div><span className="eyebrow">BENVENUTO IN MESTRIA</span><h1>Trova chi sa fare.</h1><p className="auth-subtitle">Crea il tuo account gratuito e trova con calma il professionista giusto.</p><form className="stacked-form" onSubmit={(event) => { event.preventDefault(); setNotice("La registrazione non è attiva in questa demo: i dati non sono stati salvati."); }}><FieldLabel label="Nome e cognome"><input autoComplete="name" placeholder="Come ti chiami?" required /></FieldLabel><FieldLabel label="Indirizzo email"><input autoComplete="email" placeholder="nome@esempio.it" required type="email" /></FieldLabel><FieldLabel label="Password"><input autoComplete="new-password" minLength={8} placeholder="Almeno 8 caratteri" required type="password" /></FieldLabel><label className="consent-label"><input required type="checkbox" /> Accetto i <a href="#termini">termini di servizio</a> e l'<a href="#privacy">informativa sulla privacy</a>.</label><button className="button button-primary auth-submit" type="submit">Crea il mio account <ArrowRight size={17} /></button></form>{notice && <p className="demo-form-notice" role="status">{notice}</p>}<div className="auth-bottom">Sei un professionista? <Link to="/registrazione-professionista">Crea il tuo profilo <ArrowUpRight size={15} /></Link></div><span className="demo-caption">Registrazione dimostrativa · backend non configurato</span></div></main>;
}

function ProfessionalRegistrationPage() {
  const [step, setStep] = useState(1);
  const [selected, setSelected] = useState<string[]>([]);
  const [files, setFiles] = useState<File[]>([]);
  const [fileError, setFileError] = useState("");
  const [categoryError, setCategoryError] = useState(false);
  const [submitted, setSubmitted] = useState(false);
  function toggleCategory(name: string) {
    setSelected((current) => current.includes(name) ? current.filter((item) => item !== name) : [...current, name]);
    setCategoryError(false);
  }
  function continueStep(event: React.MouseEvent<HTMLButtonElement>) {
    const currentStep = event.currentTarget.form?.querySelector<HTMLElement>(`[data-step="${step}"]`);
    const controls = Array.from(currentStep?.querySelectorAll<HTMLInputElement | HTMLTextAreaElement | HTMLSelectElement>("input, textarea, select") ?? []);
    const invalidControl = controls.find((control) => !control.checkValidity());
    if (invalidControl) {
      invalidControl.reportValidity();
      return;
    }
    if (step === 1 && selected.length === 0) {
      setCategoryError(true);
      document.querySelector(".category-selector")?.scrollIntoView({ behavior: "smooth", block: "center" });
      return;
    }
    setStep((current) => current + 1);
  }
  function submit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (selected.length === 0) {
      setStep(1);
      setCategoryError(true);
      return;
    }
    setSubmitted(true);
  }
  function selectFiles(list: FileList | null) {
    const chosen = Array.from(list ?? []);
    if (chosen.length > 10) {
      setFileError("Puoi selezionare al massimo 10 foto.");
      return;
    }
    if (chosen.some((file) => file.size > 10 * 1024 * 1024)) {
      setFileError("Ogni foto deve pesare al massimo 10 MB.");
      return;
    }
    setFileError("");
    setFiles(chosen);
  }
  if (submitted) return <PendingPage />;
  return (
    <main className="pro-register-page"><div className="container pro-register-layout"><aside className="register-aside"><span className="eyebrow">IL TUO MESTIERE, IN BUONE MANI</span><h1>Fai conoscere<br />il tuo <em>saper fare.</em></h1><p>Le persone giuste cercano già quello che sai fare. MESTRIA ti aiuta a farti trovare, senza intermediari e senza commissioni.</p><div className="register-benefits"><span><Check size={16} /> 30 giorni di prova gratuita</span><span><Check size={16} /> Nessuna commissione sui lavori</span><span><Check size={16} /> Pagamento diretto dai tuoi clienti</span><span><Check size={16} /> Il tuo profilo, le tue regole</span></div><div className="register-aside-note"><ShieldCheck size={17} /><span>Il tuo profilo sarà pubblicato solo dopo la verifica del nostro team.</span></div></aside>
      <div className="register-card"><div className="register-card-head"><span className="eyebrow">UNISCITI A MESTRIA</span><h2>Crea il tuo profilo professionale</h2><p>Inizia gratis. Completi il profilo in pochi minuti.</p><p className="demo-form-notice" role="note">Demo frontend: le informazioni inserite restano nel browser e non vengono inviate o salvate.</p></div><div className="form-progress"><span className={`progress-step ${step >= 1 ? "progress-active" : ""}`}><b>1</b> La tua attività</span><i /><span className={`progress-step ${step >= 2 ? "progress-active" : ""}`}><b>2</b> Il tuo profilo</span><i /><span className={`progress-step ${step >= 3 ? "progress-active" : ""}`}><b>3</b> I tuoi lavori</span></div>
        <form className="stacked-form" onSubmit={submit}>
          <fieldset className={`register-fields register-step-fields ${step === 1 ? "" : "register-step-hidden"}`} data-step="1" disabled={step !== 1}><FieldLabel label="Nome dell'attività"><input autoComplete="organization" placeholder="Es. Rossi Impianti" required /></FieldLabel><div className="form-row"><FieldLabel label="Nome e cognome"><input autoComplete="name" placeholder="Il tuo nome" required /></FieldLabel><FieldLabel label="Partita IVA"><input placeholder="IT 00000000000" required /></FieldLabel></div><div className="form-row"><FieldLabel label="Email di lavoro"><input autoComplete="email" placeholder="nome@esempio.it" required type="email" /></FieldLabel><FieldLabel label="Telefono"><input autoComplete="tel" placeholder="+39 333 123 4567" required type="tel" /></FieldLabel></div><FieldLabel label="Scegli le tue categorie" hint="Puoi selezionarne più di una."><div className="category-selector">{categories.map((item) => <button aria-pressed={selected.includes(item.name)} className={`category-option ${selected.includes(item.name) ? "category-option-selected" : ""}`} key={item.name} onClick={() => toggleCategory(item.name)} type="button">{selected.includes(item.name) ? <Check size={14} /> : <span className="category-option-empty" />}{item.name}</button>)}</div>{categoryError && <span className="field-error" role="alert">Seleziona almeno una categoria.</span>}</FieldLabel></fieldset>
          <fieldset className={`register-fields register-step-fields ${step === 2 ? "" : "register-step-hidden"}`} data-step="2" disabled={step !== 2}><div className="form-row"><FieldLabel label="Città"><input autoComplete="address-level2" placeholder="Es. Milano" required /></FieldLabel><FieldLabel label="CAP"><input autoComplete="postal-code" inputMode="numeric" placeholder="20100" required /></FieldLabel></div><FieldLabel label="Zone e comuni serviti" hint="Separa le località con una virgola."><input placeholder="Es. Milano, Monza, Sesto San Giovanni" required /></FieldLabel><FieldLabel label="Parlaci della tua attività" hint="Racconta ai clienti cosa fai e cosa ti distingue."><textarea maxLength={700} placeholder="Da quanti anni fai questo lavoro? Quali sono i servizi che offri? Cosa possono aspettarsi i tuoi clienti?" required rows={5} /></FieldLabel><FieldLabel label="Sito web (facoltativo)"><input placeholder="https://www..." type="url" /></FieldLabel></fieldset>
          <fieldset className={`register-fields register-step-fields ${step === 3 ? "" : "register-step-hidden"}`} data-step="3" disabled={step !== 3}><FieldLabel label="Le foto dei tuoi lavori" hint="Profili con portfolio ricevono più richieste dai clienti."><FilePicker files={files} onFiles={selectFiles} /></FieldLabel>{fileError && <span className="field-error" role="alert">{fileError}</span>}<div className="upload-hint"><Sparkles size={17} /><span><strong>Un consiglio:</strong> scegli foto luminose e reali dei tuoi lavori. Mostra alle persone la qualità che sai offrire.</span></div><FieldLabel label="Come preferisci essere contattato?"><div className="contact-preference"><label><input defaultChecked name="contact" type="checkbox" /> Telefono</label><label><input defaultChecked name="contact" type="checkbox" /> WhatsApp</label></div></FieldLabel><label className="consent-label"><input required type="checkbox" /> Confermo che i dati forniti sono corretti e accetto i <a href="#termini">termini per professionisti</a>.</label><div className="approval-notice"><Clock3 size={18} /><span><strong>La pubblicazione richiede l'approvazione MESTRIA.</strong> Dopo l'approvazione iniziano i 30 giorni di prova gratuita.</span></div></fieldset>
          <div className="register-actions">{step > 1 && <button className="button button-outline" onClick={() => setStep((current) => current - 1)} type="button">Indietro</button>}{step < 3 ? <button className="button button-primary" onClick={continueStep} type="button">Continua <ArrowRight size={16} /></button> : <button className="button button-primary" type="submit">Visualizza stato di verifica <ArrowRight size={16} /></button>}</div>
        </form><span className="register-footnote">L'abbonamento sarà di €49,90/anno dopo i 30 giorni di prova dalla pubblicazione. Pagamenti non attivi in questa demo.</span>
      </div>
    </div></main>
  );
}

function PendingPage() {
  return <main className="pending-page"><div className="pending-card"><span className="pending-icon"><FileCheck2 size={30} /></span><span className="eyebrow">DEMO · PROFILO NON INVIATO</span><h1>Anteprima dello stato<br /><em>in attesa di verifica.</em></h1><p>Questo è un esempio dello stato che vedrai dopo l'invio del profilo. In questa demo, i dati non vengono salvati né inviati al team MESTRIA.</p><div className="pending-timeline"><div className="timeline-item timeline-done"><span><Check size={15} /></span><div><strong>Profilo completato</strong><small>Informazioni inserite in questa sessione del browser</small></div></div><div className="timeline-item timeline-active"><span><Clock3 size={15} /></span><div><strong>In attesa di approvazione</strong><small>La revisione reale richiede un backend configurato</small></div></div><div className="timeline-item"><span><BadgeCheck size={15} /></span><div><strong>Pubblicazione dopo approvazione</strong><small>Da quel momento iniziano i 30 giorni di prova gratuita</small></div></div></div><div className="pending-plan"><span><WalletCards size={18} /></span><span><strong>Regole dell'abbonamento</strong><small>€0 durante la prova di 30 giorni dalla pubblicazione, poi €49,90/anno se decidi di continuare. I pagamenti non sono attivi.</small></span></div><Link className="button button-primary pending-button" to="/dashboard/professionista">Vai alla tua area dimostrativa <ArrowRight size={17} /></Link><Link className="pending-back" to="/">Torna alla home</Link></div></main>;
}

function DashboardPage() {
  const location = useLocation();
  const pathParts = location.pathname.split("/");
  const role = pathParts[pathParts.length - 1] as "cliente" | "professionista" | "admin";
  const isAdmin = role === "admin";
  const isCustomer = role === "cliente";
  const title = isAdmin ? "Buongiorno, team MESTRIA" : isCustomer ? "Ciao Giulia, bentornata." : "Buongiorno, Idraulica Rossi";
  return <main className="dashboard-page"><div className="container dashboard-layout"><DashboardSidebar active="Panoramica" role={role} /><section className="dashboard-content"><div className="dashboard-top"><div><span className="eyebrow">{isAdmin ? "AREA AMMINISTRAZIONE" : isCustomer ? "LA TUA AREA PERSONALE" : "AREA PROFESSIONISTI"}</span><h1>{title}</h1><p>{isAdmin ? "Tieni sotto controllo la community MESTRIA." : isCustomer ? "Tutto quello che ti serve, in un unico posto." : "Ecco come sta andando la tua presenza su MESTRIA."}</p></div><span className="dashboard-avatar">{isAdmin ? "M" : isCustomer ? "G" : "R"}</span></div>
      {isAdmin ? <AdminDashboard /> : isCustomer ? <CustomerDashboard /> : <ProfessionalDashboard />}
    </section></div></main>;
}

function AdminDashboard() {
  const stats = [{ label: "Professionisti attivi", value: "248", change: "+12 questo mese", icon: BriefcaseIcon }, { label: "Da verificare", value: "3", change: "In attesa di revisione", icon: Clock3 }, { label: "Clienti iscritti", value: "1.842", change: "+86 questo mese", icon: UserRound }];
  return <><div className="dashboard-stats">{stats.map(({ label, value, change, icon: Icon }) => <div className="stat-card" key={label}><span className="stat-icon"><Icon size={18} /></span><span className="stat-label">{label}</span><strong>{value}</strong><small>{change}</small></div>)}</div><div className="dashboard-panel"><div className="panel-heading"><div><h2>Profili da verificare</h2><p>Ogni professionista viene approvato prima della pubblicazione.</p></div><span className="pending-count">3 in attesa</span></div>{[["Manutenzioni Verdi", "Giardinieri · Torino · Inviato oggi"], ["Elettrica Serra", "Elettricisti · Bologna · Inviato ieri"], ["Officina Moretti", "Meccanici · Firenze · Inviato ieri"]].map(([business, detail]) => <div className="admin-queue-row" key={business}><span className="queue-avatar">{business.slice(0, 1)}</span><span className="queue-info"><strong>{business}</strong><small>{detail}</small></span><Link className="button button-outline queue-review" to="/registrazione-professionista">Esamina <ArrowUpRight size={14} /></Link></div>)}</div><div className="demo-dashboard-note"><ShieldCheck size={17} /><span>I dati mostrati sono esempi dimostrativi. La moderazione richiede un backend e un flusso di approvazione configurati.</span></div></>;
}

function ProfessionalDashboard() {
  return <><div className="dashboard-status"><span><Clock3 size={19} /></span><div><strong>Profilo in attesa di verifica</strong><p>Il team MESTRIA controllerà il tuo profilo prima di pubblicarlo. La prova gratuita di 30 giorni inizierà dopo l'approvazione.</p></div><span className="status-pill">In revisione</span></div><div className="dashboard-stats"><div className="stat-card"><span className="stat-icon"><EyeIcon /></span><span className="stat-label">Visite al profilo</span><strong>—</strong><small>Disponibile dopo la pubblicazione</small></div><div className="stat-card"><span className="stat-icon"><BriefcaseIcon /></span><span className="stat-label">Richieste ricevute</span><strong>—</strong><small>Contatti diretti, senza commissioni</small></div><div className="stat-card"><span className="stat-icon"><WalletCards size={18} /></span><span className="stat-label">Il tuo piano</span><strong>30 gg</strong><small>Prova gratuita dopo l'approvazione</small></div></div><div className="dashboard-panel"><div className="panel-heading"><div><h2>Il tuo profilo</h2><p>Un profilo completo aiuta le persone a scegliere con fiducia.</p></div><span className="completion-label"><span>75%</span> completo</span></div><div className="completion-track"><span /></div><div className="completion-steps"><span className="done"><Check size={14} /> Dati attività</span><span className="done"><Check size={14} /> Servizi e zone</span><span><Clock3 size={14} /> Verifica profilo</span><span><FileCheck2 size={14} /> Pubblicazione</span></div></div><div className="demo-dashboard-note"><WalletCards size={17} /><span>Abbonamento: €49,90/anno, dopo 30 giorni gratuiti dalla pubblicazione. Pagamenti non attivi in questa demo.</span></div></>;
}

function CustomerDashboard() {
  return <><div className="dashboard-stats"><div className="stat-card"><span className="stat-icon"><HeartIcon /></span><span className="stat-label">Professionisti salvati</span><strong>2</strong><small>I tuoi preferiti</small></div><div className="stat-card"><span className="stat-icon"><MessageCircle size={18} /></span><span className="stat-label">Contatti recenti</span><strong>1</strong><small>Contatto diretto</small></div><div className="stat-card"><span className="stat-icon"><ShieldCheck size={18} /></span><span className="stat-label">Il tuo account</span><strong>Gratis</strong><small>Nessun costo per chi cerca</small></div></div><div className="dashboard-panel"><div className="panel-heading"><div><h2>Professionisti salvati</h2><p>Ritrova facilmente le persone che ti hanno colpito.</p></div><Link className="text-link" to="/risultati">Scoprine altri <ArrowRight size={15} /></Link></div>{professionals.slice(0, 2).map((professional) => <div className="saved-professional" key={professional.slug}><img alt="" src={professional.image} /><span><strong>{professional.name}</strong><small>{professional.trade} · {professional.city}</small></span><Rating value={professional.rating} /><Link aria-label={`Apri ${professional.name}`} className="icon-link" to={`/professionista/${professional.slug}`}><ArrowUpRight size={17} /></Link></div>)}</div><div className="dashboard-cta"><div><h3>Ti serve una mano?</h3><p>Trova il professionista giusto per il tuo prossimo progetto.</p></div><Link className="button button-primary" to="/risultati">Cerca un professionista <ArrowRight size={16} /></Link></div></>;
}

function EyeIcon() { return <svg aria-hidden="true" fill="none" height="18" viewBox="0 0 24 24" width="18"><path d="M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7S2 12 2 12Z" stroke="currentColor" strokeWidth="1.7" /><circle cx="12" cy="12" r="3" stroke="currentColor" strokeWidth="1.7" /></svg>; }
function BriefcaseIcon() { return <svg aria-hidden="true" fill="none" height="18" viewBox="0 0 24 24" width="18"><rect height="13" rx="2" stroke="currentColor" strokeWidth="1.7" width="18" x="3" y="7" /><path d="M8 7V5a1 1 0 0 1 1-1h6a1 1 0 0 1 1 1v2M3 12h18m-12 0v2h6v-2" stroke="currentColor" strokeWidth="1.7" /></svg>; }

function NotFound() { return <main className="not-found"><span className="eyebrow">404 · PAGINA NON TROVATA</span><h1>Qui non c'è ancora<br />nessun mestiere.</h1><p>Ma possiamo aiutarti a trovare quello che cerchi.</p><Link className="button button-primary" to="/">Torna alla home <ArrowRight size={16} /></Link></main>; }

export default function App() {
  const location = useLocation();
  const isDashboard = location.pathname.startsWith("/dashboard/");
  return <><Header /><Routes><Route element={<HomePage />} path="/" /><Route element={<SearchPage />} path="/risultati" /><Route element={<ProfilePage />} path="/professionista/:slug" /><Route element={<AccessPage />} path="/accesso" /><Route element={<CustomerRegistrationPage />} path="/registrazione" /><Route element={<ProfessionalRegistrationPage />} path="/registrazione-professionista" /><Route element={<PendingPage />} path="/professionista/in-attesa" /><Route element={<DashboardPage />} path="/dashboard/:role" /><Route element={<NotFound />} path="*" /></Routes>{!isDashboard && <Footer />}</>;
}
