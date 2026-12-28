import { useEffect, useState, type FormEvent } from "react";
import { Link, Navigate, useLocation, useNavigate } from "react-router-dom";
import { ArrowRight, ArrowUpRight, MailCheck } from "lucide-react";
import { Brand, FieldLabel } from "./components";
import { AuthLoading, useAuth } from "./lib/auth/AuthContext";
import { toAuthFlowError } from "./lib/auth/errors";

type Feedback = { kind: "error" | "success"; text: string; code?: string } | null;

function FeedbackMessage({ feedback }: { feedback: Feedback }) {
  if (!feedback) return null;
  return feedback.kind === "error"
    ? <p className="form-error" role="alert">{feedback.text}</p>
    : <p className="form-success" role="status">{feedback.text}</p>;
}

function AuthShell({ eyebrow, title, subtitle, children }: { eyebrow: string; title: string; subtitle?: string; children: React.ReactNode }) {
  return (
    <main className="auth-page">
      <div className="auth-card">
        <div className="auth-brand"><Brand /></div>
        <span className="eyebrow">{eyebrow}</span>
        <h1>{title}</h1>
        {subtitle && <p className="auth-subtitle">{subtitle}</p>}
        {children}
      </div>
    </main>
  );
}

function NotConfigured() {
  const { configured } = useAuth();
  if (configured) return null;
  return <p className="demo-form-notice" role="note">Servizio di autenticazione non configurato in questo ambiente: imposta le variabili VITE_SUPABASE_URL e VITE_SUPABASE_PUBLISHABLE_KEY.</p>;
}

export function AccessPage() {
  const auth = useAuth();
  const navigate = useNavigate();
  const location = useLocation();
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [busy, setBusy] = useState(false);
  const [feedback, setFeedback] = useState<Feedback>(null);
  const flash = (location.state as { notice?: string } | null)?.notice;

  if (auth.loading) return <AuthLoading />;
  if (auth.user && auth.emailVerified && auth.homePath) return <Navigate replace to={auth.homePath} />;

  async function submit(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setFeedback(null);
    try {
      await auth.service.signIn(email, password);
      setPassword("");
    } catch (error) {
      const flow = toAuthFlowError(error);
      setFeedback({ kind: "error", text: flow.message, code: flow.code });
    } finally {
      setBusy(false);
    }
  }

  return (
    <AuthShell eyebrow="ACCESSO" subtitle="Accedi al tuo account per continuare." title="Accedi al tuo spazio.">
      {flash && <p className="form-success" role="status">{flash}</p>}
      <NotConfigured />
      <form className="stacked-form" noValidate onSubmit={submit}>
        <FieldLabel label="Indirizzo email"><input autoComplete="email" inputMode="email" onChange={(e) => setEmail(e.target.value)} placeholder="La tua email" required type="email" value={email} /></FieldLabel>
        <FieldLabel label="Password"><input autoComplete="current-password" onChange={(e) => setPassword(e.target.value)} placeholder="La tua password" required type="password" value={password} /></FieldLabel>
        <div className="auth-form-note"><span /><Link to="/password-dimenticata">Password dimenticata?</Link></div>
        <FeedbackMessage feedback={feedback} />
        {feedback?.code === "email_not_confirmed" && (
          <button className="button button-outline auth-submit" onClick={() => navigate("/verifica-email", { state: { email } })} type="button">Invia di nuovo l'email di verifica</button>
        )}
        <button className="button button-primary auth-submit" disabled={busy || !auth.configured} type="submit">{busy ? "Accesso in corso…" : <>Accedi <ArrowRight size={17} /></>}</button>
      </form>
      <div className="auth-bottom">Non hai ancora un account? <Link to="/registrazione">Registrati come cliente <ArrowUpRight size={15} /></Link></div>
      <div className="auth-bottom">Sei un professionista? <Link to="/registrazione-professionista">Crea il tuo profilo <ArrowUpRight size={15} /></Link></div>
    </AuthShell>
  );
}

export function CustomerRegistrationPage() {
  const auth = useAuth();
  const navigate = useNavigate();
  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [busy, setBusy] = useState(false);
  const [feedback, setFeedback] = useState<Feedback>(null);

  if (auth.loading) return <AuthLoading />;
  if (auth.user && auth.emailVerified && auth.homePath) return <Navigate replace to={auth.homePath} />;

  async function submit(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setFeedback(null);
    try {
      const result = await auth.service.registerCustomer(name, email, password);
      setPassword("");
      navigate(result.needsEmailVerification ? "/verifica-email" : "/dashboard/cliente", { state: { email } });
    } catch (error) {
      setFeedback({ kind: "error", text: toAuthFlowError(error).message });
    } finally {
      setBusy(false);
    }
  }

  return (
    <AuthShell eyebrow="REGISTRAZIONE CLIENTE" subtitle="Crea il tuo account per cercare professionisti." title="Trova chi sa fare.">
      <NotConfigured />
      <form className="stacked-form" noValidate onSubmit={submit}>
        <FieldLabel label="Nome e cognome"><input autoComplete="name" onChange={(e) => setName(e.target.value)} placeholder="Nome e cognome" required value={name} /></FieldLabel>
        <FieldLabel label="Indirizzo email"><input autoComplete="email" inputMode="email" onChange={(e) => setEmail(e.target.value)} placeholder="La tua email" required type="email" value={email} /></FieldLabel>
        <FieldLabel hint="Almeno 8 caratteri, con lettere e numeri." label="Password"><input autoComplete="new-password" minLength={8} onChange={(e) => setPassword(e.target.value)} placeholder="Crea una password" required type="password" value={password} /></FieldLabel>
        <label className="consent-label"><input required type="checkbox" /> Accetto i <a href="#termini">termini di servizio</a> e l'<a href="#privacy">informativa sulla privacy</a>.</label>
        <FeedbackMessage feedback={feedback} />
        <button className="button button-primary auth-submit" disabled={busy || !auth.configured} type="submit">{busy ? "Registrazione in corso…" : <>Crea il mio account <ArrowRight size={17} /></>}</button>
      </form>
      <div className="auth-bottom">Hai già un account? <Link to="/accesso">Accedi <ArrowUpRight size={15} /></Link></div>
      <div className="auth-bottom">Sei un professionista? <Link to="/registrazione-professionista">Crea il tuo profilo <ArrowUpRight size={15} /></Link></div>
    </AuthShell>
  );
}

const RESEND_COOLDOWN_SECONDS = 60;

export function VerifyEmailPage() {
  const auth = useAuth();
  const location = useLocation();
  const [cooldown, setCooldown] = useState(0);
  const [feedback, setFeedback] = useState<Feedback>(null);
  const email = auth.user?.email ?? (location.state as { email?: string } | null)?.email ?? "";

  useEffect(() => {
    if (cooldown <= 0) return;
    const timer = window.setTimeout(() => setCooldown((value) => value - 1), 1000);
    return () => window.clearTimeout(timer);
  }, [cooldown]);

  if (auth.loading) return <AuthLoading />;
  if (auth.user && auth.emailVerified && auth.homePath) return <Navigate replace to={auth.homePath} />;

  async function resend() {
    setFeedback(null);
    try {
      await auth.service.resendVerification(email);
      setFeedback({ kind: "success", text: "Ti abbiamo inviato una nuova email di verifica." });
      setCooldown(RESEND_COOLDOWN_SECONDS);
    } catch (error) {
      setFeedback({ kind: "error", text: toAuthFlowError(error).message });
    }
  }

  return (
    <AuthShell eyebrow="VERIFICA EMAIL" subtitle="Per attivare l'account devi confermare il tuo indirizzo email." title="Controlla la tua posta.">
      <div className="verify-icon"><MailCheck size={30} /></div>
      <p className="auth-subtitle">{email ? <>Abbiamo inviato un link di conferma a <strong>{email}</strong>. </> : null}Apri il link per completare la registrazione, poi accedi. Se non lo trovi, controlla la cartella spam.</p>
      <FeedbackMessage feedback={feedback} />
      {email && <button className="button button-outline auth-submit" disabled={cooldown > 0 || !auth.configured} onClick={resend} type="button">{cooldown > 0 ? `Riprova tra ${cooldown}s` : "Invia di nuovo l'email"}</button>}
      <div className="auth-bottom"><Link to="/accesso">Vai all'accesso <ArrowUpRight size={15} /></Link></div>
    </AuthShell>
  );
}

export function ForgotPasswordPage() {
  const auth = useAuth();
  const [email, setEmail] = useState("");
  const [busy, setBusy] = useState(false);
  const [feedback, setFeedback] = useState<Feedback>(null);

  async function submit(event: FormEvent) {
    event.preventDefault();
    setBusy(true);
    setFeedback(null);
    try {
      await auth.service.requestPasswordReset(email);
      // Stessa risposta per indirizzi esistenti e non: nessuna enumerazione degli account.
      setFeedback({ kind: "success", text: "Se l'indirizzo è associato a un account, riceverai a breve un'email con il link per reimpostare la password." });
    } catch (error) {
      setFeedback({ kind: "error", text: toAuthFlowError(error).message });
    } finally {
      setBusy(false);
    }
  }

  return (
    <AuthShell eyebrow="RECUPERO PASSWORD" subtitle="Inserisci l'email del tuo account: ti invieremo un link per scegliere una nuova password." title="Password dimenticata?">
      <NotConfigured />
      <form className="stacked-form" noValidate onSubmit={submit}>
        <FieldLabel label="Indirizzo email"><input autoComplete="email" inputMode="email" onChange={(e) => setEmail(e.target.value)} placeholder="La tua email" required type="email" value={email} /></FieldLabel>
        <FeedbackMessage feedback={feedback} />
        <button className="button button-primary auth-submit" disabled={busy || !auth.configured} type="submit">{busy ? "Invio in corso…" : <>Invia il link <ArrowRight size={17} /></>}</button>
      </form>
      <div className="auth-bottom"><Link to="/accesso">Torna all'accesso <ArrowUpRight size={15} /></Link></div>
    </AuthShell>
  );
}

export function ResetPasswordPage() {
  const auth = useAuth();
  const navigate = useNavigate();
  const [password, setPassword] = useState("");
  const [confirm, setConfirm] = useState("");
  const [busy, setBusy] = useState(false);
  const [feedback, setFeedback] = useState<Feedback>(null);

  if (auth.loading) return <AuthLoading />;
  if (!auth.user) {
    return (
      <AuthShell eyebrow="REIMPOSTA PASSWORD" subtitle="Il link per reimpostare la password non è valido o è scaduto." title="Link non valido.">
        <Link className="button button-primary auth-submit" to="/password-dimenticata">Richiedi un nuovo link</Link>
      </AuthShell>
    );
  }

  async function submit(event: FormEvent) {
    event.preventDefault();
    setFeedback(null);
    if (password !== confirm) {
      setFeedback({ kind: "error", text: "Le due password non coincidono." });
      return;
    }
    setBusy(true);
    try {
      await auth.service.updatePassword(password);
      setPassword("");
      setConfirm("");
      navigate("/accesso", { state: { notice: "Password aggiornata. Ora puoi continuare." } });
    } catch (error) {
      setFeedback({ kind: "error", text: toAuthFlowError(error).message });
    } finally {
      setBusy(false);
    }
  }

  return (
    <AuthShell eyebrow="REIMPOSTA PASSWORD" subtitle="Scegli una nuova password per il tuo account." title="Nuova password.">
      <form className="stacked-form" noValidate onSubmit={submit}>
        <FieldLabel hint="Almeno 8 caratteri, con lettere e numeri." label="Nuova password"><input autoComplete="new-password" minLength={8} onChange={(e) => setPassword(e.target.value)} required type="password" value={password} /></FieldLabel>
        <FieldLabel label="Conferma password"><input autoComplete="new-password" minLength={8} onChange={(e) => setConfirm(e.target.value)} required type="password" value={confirm} /></FieldLabel>
        <FeedbackMessage feedback={feedback} />
        <button className="button button-primary auth-submit" disabled={busy} type="submit">{busy ? "Salvataggio…" : <>Salva la password <ArrowRight size={17} /></>}</button>
      </form>
    </AuthShell>
  );
}
