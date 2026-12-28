export class AuthFlowError extends Error {
  readonly code: string;

  constructor(code: string, message: string) {
    super(message);
    this.name = "AuthFlowError";
    this.code = code;
  }
}

type ErrorLike = { code?: unknown; message?: unknown; status?: unknown; name?: unknown };

const GENERIC = "Si è verificato un errore imprevisto. Riprova tra qualche istante.";

const byCode: Record<string, string> = {
  invalid_credentials: "Email o password non corretti.",
  email_not_confirmed: "Devi prima verificare il tuo indirizzo email. Controlla la posta o richiedi un nuovo link.",
  user_already_exists: "Esiste già un account con questo indirizzo email. Prova ad accedere o a recuperare la password.",
  email_exists: "Esiste già un account con questo indirizzo email. Prova ad accedere o a recuperare la password.",
  weak_password: "La password è troppo debole: usa almeno 8 caratteri, con lettere e numeri.",
  same_password: "La nuova password deve essere diversa da quella attuale.",
  signup_disabled: "Le registrazioni non sono al momento attive.",
  email_address_invalid: "L'indirizzo email non è valido.",
  validation_failed: "I dati inseriti non sono validi.",
  over_request_rate_limit: "Troppi tentativi ravvicinati. Attendi qualche minuto e riprova.",
  over_email_send_rate_limit: "Sono state richieste troppe email. Attendi qualche minuto e riprova.",
  otp_expired: "Il link è scaduto o non è più valido. Richiedine uno nuovo.",
  flow_state_not_found: "Il link non è più valido. Richiedine uno nuovo.",
  flow_state_expired: "Il link è scaduto. Richiedine uno nuovo.",
  session_expired: "La sessione è scaduta. Accedi di nuovo.",
  session_not_found: "La sessione non è più valida. Accedi di nuovo.",
  user_banned: "Questo account è stato sospeso. Contatta l'assistenza.",
  reauthentication_needed: "Per cambiare la password devi accedere di nuovo.",
  not_configured: "Il servizio di autenticazione non è configurato in questo ambiente.",
  network: "Impossibile contattare il servizio. Controlla la connessione e riprova.",
};

/** Converte qualunque errore (Supabase, rete, validazione) in un messaggio italiano senza dettagli interni. */
export function toAuthFlowError(error: unknown): AuthFlowError {
  if (error instanceof AuthFlowError) return error;
  const e = (error ?? {}) as ErrorLike;
  const code = typeof e.code === "string" ? e.code : "";
  const message = typeof e.message === "string" ? e.message : "";
  const name = typeof e.name === "string" ? e.name : "";
  const status = typeof e.status === "number" ? e.status : 0;

  if (code && byCode[code]) return new AuthFlowError(code, byCode[code]);
  if (name === "AuthRetryableFetchError" || /failed to fetch|networkerror|load failed/i.test(message)) {
    return new AuthFlowError("network", byCode.network);
  }
  if (status === 429) return new AuthFlowError("over_request_rate_limit", byCode.over_request_rate_limit);
  if (/invalid login credentials/i.test(message)) return new AuthFlowError("invalid_credentials", byCode.invalid_credentials);
  if (/email not confirmed/i.test(message)) return new AuthFlowError("email_not_confirmed", byCode.email_not_confirmed);
  if (/already registered/i.test(message)) return new AuthFlowError("user_already_exists", byCode.user_already_exists);
  if (/(expired|invalid).*(token|link|otp)|(token|link|otp).*(expired|invalid)/i.test(message)) {
    return new AuthFlowError("otp_expired", byCode.otp_expired);
  }
  // Violazioni RLS / permessi: nessun dettaglio tecnico all'utente.
  if (code === "42501" || /row-level security|permission denied/i.test(message)) {
    return new AuthFlowError("forbidden", "Operazione non consentita per questo account.");
  }
  return new AuthFlowError("unknown", GENERIC);
}
