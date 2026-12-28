import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { Link, Navigate, useLocation } from "react-router-dom";
import type { Session, SupabaseClient, User } from "@supabase/supabase-js";
import type { ProfessionalSummary, UserRole } from "../contracts";
import { toAuthFlowError } from "./errors";
import { createAuthService, type AuthService } from "./service";
import { parseProfessionalDraft } from "./validation";

export type DashboardArea = "cliente" | "professionista" | "admin";

export type AuthContextValue = {
  configured: boolean;
  /** true finche sessione e ruolo non sono stati determinati. */
  loading: boolean;
  user: User | null;
  emailVerified: boolean;
  /** Ruolo letto dal database; null se non autenticato o non ancora noto. */
  role: UserRole | null;
  professional: ProfessionalSummary | null;
  /** Area riservata dell'utente in base al ruolo effettivo. */
  homePath: string | null;
  recovery: boolean;
  profileError: string | null;
  onboardingError: string | null;
  service: AuthService;
  signOut(): Promise<void>;
  retry(): void;
};

const AuthContext = createContext<AuthContextValue | null>(null);

type ProfileState = {
  userId: string;
  role: UserRole | null;
  professional: ProfessionalSummary | null;
  pendingProfessionalDraft: boolean;
};

export function homePathFor(role: UserRole | null, pendingProfessionalDraft = false): string | null {
  if (role === "super_admin") return "/dashboard/admin";
  if (role === "professional") return "/dashboard/professionista";
  if (role === "customer") return pendingProfessionalDraft ? "/dashboard/professionista" : "/dashboard/cliente";
  return null;
}

export function AuthProvider({ client, children }: { client: SupabaseClient | null; children: ReactNode }) {
  const service = useMemo(() => createAuthService(client), [client]);
  const [session, setSession] = useState<Session | null>(null);
  const [sessionLoading, setSessionLoading] = useState(Boolean(client));
  const [recovery, setRecovery] = useState(false);
  const [profile, setProfile] = useState<ProfileState | null>(null);
  const [profileError, setProfileError] = useState<string | null>(null);
  const [onboardingError, setOnboardingError] = useState<string | null>(null);
  const [reloadKey, setReloadKey] = useState(0);
  const sessionRef = useRef<Session | null>(null);
  const onboardingRuns = useRef(new Map<string, Promise<void>>());

  useEffect(() => {
    if (!client) return;
    let active = true;
    client.auth
      .getSession()
      .then(({ data }) => {
        if (!active) return;
        sessionRef.current = data.session;
        setSession(data.session);
        setSessionLoading(false);
      })
      .catch(() => active && setSessionLoading(false));
    // Il callback non deve attendere altre chiamate Supabase (rischio di deadlock): solo aggiornamenti di stato.
    const {
      data: { subscription },
    } = client.auth.onAuthStateChange((event, next) => {
      if (!active) return;
      sessionRef.current = next;
      setSession(next);
      setSessionLoading(false);
      if (event === "PASSWORD_RECOVERY") setRecovery(true);
      if (event === "SIGNED_OUT") {
        setRecovery(false);
        setProfile(null);
        setProfileError(null);
        setOnboardingError(null);
      }
    });
    return () => {
      active = false;
      subscription.unsubscribe();
    };
  }, [client]);

  const user = session?.user ?? null;
  const userId = user?.id ?? null;
  const emailVerified = Boolean(user?.email_confirmed_at);
  const hasDraft = parseProfessionalDraft(user?.user_metadata?.professional_draft) !== null;

  useEffect(() => {
    if (!client || !userId || !emailVerified) {
      setProfile(null);
      return;
    }
    let active = true;
    setProfileError(null);
    (async () => {
      try {
        let role = await service.fetchRole(userId);
        const draft = parseProfessionalDraft(sessionRef.current?.user?.user_metadata?.professional_draft);
        let pending = false;
        if (draft && (role === "customer" || role === "professional")) {
          let run = onboardingRuns.current.get(userId);
          if (!run) {
            run = service.completeProfessionalOnboarding({ id: userId, email: sessionRef.current?.user?.email }, draft);
            onboardingRuns.current.set(userId, run);
          }
          try {
            await run;
            if (active) setOnboardingError(null);
          } catch (error) {
            pending = true;
            if (active) setOnboardingError(toAuthFlowError(error).message);
          } finally {
            onboardingRuns.current.delete(userId);
          }
          role = await service.fetchRole(userId);
        }
        const professional = role === "professional" ? await service.fetchProfessional() : null;
        if (!active) return;
        if (!role) {
          setProfileError("Profilo utente non trovato. Esci e riprova tra qualche istante.");
          setProfile(null);
          return;
        }
        setProfile({ userId, role, professional, pendingProfessionalDraft: pending });
      } catch (error) {
        if (!active) return;
        setProfile(null);
        setProfileError(toAuthFlowError(error).message);
      }
    })();
    return () => {
      active = false;
    };
  }, [client, service, userId, emailVerified, hasDraft, reloadKey]);

  const signOut = useCallback(async () => {
    await service.signOut();
    setProfile(null);
  }, [service]);

  const retry = useCallback(() => setReloadKey((key) => key + 1), []);

  const current = profile && profile.userId === userId ? profile : null;
  const loading =
    sessionLoading || (Boolean(userId) && emailVerified && current === null && profileError === null);
  const role = current?.role ?? null;

  const value: AuthContextValue = {
    configured: Boolean(client),
    loading,
    user,
    emailVerified,
    role,
    professional: current?.professional ?? null,
    homePath: homePathFor(role, current?.pendingProfessionalDraft ?? false),
    recovery,
    profileError,
    onboardingError,
    service,
    signOut,
    retry,
  };
  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>;
}

export function useAuth(): AuthContextValue {
  const value = useContext(AuthContext);
  if (!value) throw new Error("useAuth deve essere usato dentro AuthProvider.");
  return value;
}

export function AuthLoading() {
  return (
    <main className="auth-page">
      <div className="auth-card auth-status" role="status" aria-live="polite">
        <span className="eyebrow">UN ATTIMO</span>
        <h1>Verifica dell'accesso…</h1>
      </div>
    </main>
  );
}

/** Protegge una rotta: serve sessione valida, email verificata e il ruolo effettivo letto dal database. */
export function RequireRole({ area, children }: { area: DashboardArea; children: ReactNode }) {
  const auth = useAuth();
  const location = useLocation();
  if (auth.loading) return <AuthLoading />;
  if (!auth.user) return <Navigate replace state={{ from: location.pathname }} to="/accesso" />;
  if (!auth.emailVerified) return <Navigate replace to="/verifica-email" />;
  if (auth.profileError) {
    return (
      <main className="auth-page">
        <div className="auth-card auth-status">
          <span className="eyebrow">ACCESSO</span>
          <h1>Non riusciamo a caricare il tuo profilo</h1>
          <p className="form-error" role="alert">{auth.profileError}</p>
          <button className="button button-primary auth-submit" onClick={auth.retry} type="button">Riprova</button>
          <Link className="pending-back" to="/accesso" onClick={() => void auth.signOut()}>Esci</Link>
        </div>
      </main>
    );
  }
  if (!auth.homePath) return <AuthLoading />;
  if (auth.homePath !== `/dashboard/${area}`) return <Navigate replace to={auth.homePath} />;
  return <>{children}</>;
}
