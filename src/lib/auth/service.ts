import type { SupabaseClient, User } from "@supabase/supabase-js";
import type {
  AuthGateway,
  PrivateProfessionalDetails,
  PublicProfessionalDraft,
  ProfessionalStatus,
  ProfessionalSummary,
  SignUpResult,
  UserRole,
} from "../contracts";
import { AuthFlowError, toAuthFlowError } from "./errors";
import { normalizeEmail, normalizeVatNumber, validateEmail, validateFullName, validatePassword, validateVatNumber } from "./validation";

const ROLES: readonly UserRole[] = ["customer", "professional", "super_admin"];
const STATUSES: readonly ProfessionalStatus[] = ["pending", "approved", "rejected", "suspended"];

export function isUserRole(value: unknown): value is UserRole {
  return typeof value === "string" && (ROLES as readonly string[]).includes(value);
}

function isStatus(value: unknown): value is ProfessionalStatus {
  return typeof value === "string" && (STATUSES as readonly string[]).includes(value);
}

export function slugify(value: string): string {
  return value
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "")
    .slice(0, 40)
    .replace(/-+$/g, "");
}

export type AuthService = AuthGateway & {
  /** Ruolo letto dal database (public.profiles): null se il profilo non esiste. */
  fetchRole(userId: string): Promise<UserRole | null>;
  fetchProfessional(): Promise<ProfessionalSummary | null>;
  completeProfessionalOnboarding(user: Pick<User, "id" | "email">, draft: PublicProfessionalDraft): Promise<void>;
  /** true se P.IVA o telefono non sono ancora stati salvati nel database (sempre vero dopo il primo accesso: i dati si inseriscono nel modulo). */
  needsPrivateDetails(professionalId: string): Promise<boolean>;
  savePrivateDetails(professionalId: string, details: PrivateProfessionalDetails): Promise<void>;
};

/** Origine pubblica per i link delle email Auth: VITE_SITE_URL (solo http/https, senza percorso) oppure l'origine del browser. */
export function resolveRedirectBase(configured: string | undefined, browserOrigin: string): string {
  const value = configured?.trim();
  if (value) {
    try {
      const url = new URL(value);
      if (url.protocol === "https:" || url.protocol === "http:") return url.origin;
    } catch {
      // valore non valido: si usa l'origine del browser
    }
  }
  return browserOrigin;
}

function redirectBase(): string {
  const origin = typeof window === "undefined" ? "" : window.location.origin;
  return resolveRedirectBase(import.meta.env.VITE_SITE_URL, origin);
}

function fail(error: unknown): never {
  throw toAuthFlowError(error);
}

/**
 * Servizio di autenticazione sopra Supabase Auth. Usa solo la publishable key del client:
 * ruoli e permessi sono sempre decisi dal database (trigger, RLS, RPC).
 */
export function createAuthService(client: SupabaseClient | null): AuthService {
  function requireClient(): SupabaseClient {
    if (!client) throw new AuthFlowError("not_configured", toAuthFlowError({ code: "not_configured" }).message);
    return client;
  }

  async function signUp(
    email: string,
    password: string,
    data: Record<string, unknown>,
  ): Promise<SignUpResult> {
    const emailError = validateEmail(email);
    if (emailError) throw new AuthFlowError("validation_failed", emailError);
    const passwordError = validatePassword(password);
    if (passwordError) throw new AuthFlowError("weak_password", passwordError);
    const supabase = requireClient();
    // Il ruolo non viene mai inviato: handle_new_user() crea sempre un profilo 'customer'.
    const { data: result, error } = await supabase.auth.signUp({
      email: normalizeEmail(email),
      password,
      options: { data, emailRedirectTo: `${redirectBase()}/accesso` },
    });
    if (error) fail(error);
    return { needsEmailVerification: !result.session };
  }

  const service: AuthService = {
    async signIn(email, password) {
      const emailError = validateEmail(email);
      if (emailError) throw new AuthFlowError("validation_failed", emailError);
      if (!password) throw new AuthFlowError("validation_failed", "Inserisci la tua password.");
      const { error } = await requireClient().auth.signInWithPassword({ email: normalizeEmail(email), password });
      if (error) fail(error);
    },

    async registerCustomer(name, email, password) {
      const nameError = validateFullName(name);
      if (nameError) throw new AuthFlowError("validation_failed", nameError);
      return signUp(email, password, { full_name: name.trim() });
    },

    async registerProfessional(draft, password) {
      const nameError = validateFullName(draft.fullName);
      if (nameError) throw new AuthFlowError("validation_failed", nameError);
      // Nei metadati (visibili nel JWT) va solo la parte non riservata; l'email resta nel campo email di Auth.
      // P.IVA e telefono non vengono raccolti qui: si inseriscono dopo l'accesso verificato (savePrivateDetails).
      const { fullName, email, ...publicDraft } = draft;
      return signUp(email, password, { full_name: fullName.trim(), professional_draft: publicDraft });
    },

    async signOut() {
      const { error } = await requireClient().auth.signOut();
      if (error) fail(error);
    },

    async resendVerification(email) {
      const emailError = validateEmail(email);
      if (emailError) throw new AuthFlowError("validation_failed", emailError);
      const { error } = await requireClient().auth.resend({
        type: "signup",
        email: normalizeEmail(email),
        options: { emailRedirectTo: `${redirectBase()}/accesso` },
      });
      if (error) fail(error);
    },

    async requestPasswordReset(email) {
      const emailError = validateEmail(email);
      if (emailError) throw new AuthFlowError("validation_failed", emailError);
      const { error } = await requireClient().auth.resetPasswordForEmail(normalizeEmail(email), {
        redirectTo: `${redirectBase()}/reimposta-password`,
      });
      if (error) fail(error);
    },

    async updatePassword(newPassword) {
      const passwordError = validatePassword(newPassword);
      if (passwordError) throw new AuthFlowError("weak_password", passwordError);
      const { error } = await requireClient().auth.updateUser({ password: newPassword });
      if (error) fail(error);
    },

    async fetchRole(userId) {
      const { data, error } = await requireClient().from("profiles").select("role").eq("id", userId).maybeSingle();
      if (error) fail(error);
      return isUserRole(data?.role) ? data.role : null;
    },

    async fetchProfessional() {
      const { data, error } = await requireClient().rpc("my_professional");
      if (error) fail(error);
      const row = Array.isArray(data) ? data[0] : data;
      if (!row || typeof row.id !== "string" || !isStatus(row.status)) return null;
      return {
        id: row.id,
        status: row.status,
        rejectionReason: typeof row.rejection_reason === "string" ? row.rejection_reason : null,
      };
    },

    async completeProfessionalOnboarding(user, draft) {
      const supabase = requireClient();
      const existing = await service.fetchProfessional();
      let professionalId = existing?.id ?? null;

      if (!professionalId) {
        const slug = `${slugify(draft.businessName) || "professionista"}-${user.id.replace(/-/g, "").slice(0, 6)}`;
        const { data, error } = await supabase
          .from("professionals")
          .insert({
            owner_id: user.id,
            slug,
            business_name: draft.businessName,
            description: draft.description || null,
            city: draft.city,
            postal_code: draft.postalCode || null,
            website: draft.website || null,
          })
          .select("id")
          .single();
        if (error) fail(error);
        professionalId = data.id as string;
      }

      // L'upsert indica solo contact_email: le colonne omesse (vat_number) non vengono sovrascritte.
      const { error: privateError } = await supabase.from("professional_private").upsert(
        { professional_id: professionalId, contact_email: user.email ?? null },
        { onConflict: "professional_id" },
      );
      if (privateError) fail(privateError);

      if (draft.categories.length > 0) {
        const { data: catalog, error } = await supabase.from("categories").select("id, name");
        if (error) fail(error);
        const wanted = new Set(draft.categories.map((name) => name.toLowerCase()));
        const ids = ((catalog ?? []) as { id: string; name: string }[])
          .filter((category) => wanted.has(category.name.toLowerCase()))
          .map((category) => category.id);
        const { data: current, error: currentError } = await supabase
          .from("professional_categories")
          .select("category_id")
          .eq("professional_id", professionalId);
        if (currentError) fail(currentError);
        const have = new Set(((current ?? []) as { category_id: string }[]).map((row) => row.category_id));
        const missing = ids.filter((id) => !have.has(id));
        if (missing.length > 0) {
          const { error: insertError } = await supabase
            .from("professional_categories")
            .insert(missing.map((category_id) => ({ professional_id: professionalId, category_id })));
          if (insertError) fail(insertError);
        }
      }

      if (draft.serviceAreas.length > 0) {
        const { data: current, error: currentError } = await supabase
          .from("service_areas")
          .select("city")
          .eq("professional_id", professionalId);
        if (currentError) fail(currentError);
        const have = new Set(((current ?? []) as { city: string | null }[]).map((row) => (row.city ?? "").toLowerCase()));
        const missing = [...new Set(draft.serviceAreas)].filter((city) => !have.has(city.toLowerCase()));
        if (missing.length > 0) {
          const { error: insertError } = await supabase
            .from("service_areas")
            .insert(missing.map((city) => ({ professional_id: professionalId, city })));
          if (insertError) fail(insertError);
        }
      }

      // Bozza consumata: rimuovila dai metadati cosi l'onboarding non si ripete.
      const { error: clearError } = await supabase.auth.updateUser({ data: { professional_draft: null } });
      if (clearError) fail(clearError);
    },

    async needsPrivateDetails(professionalId) {
      const supabase = requireClient();
      const [{ data: priv, error: privError }, { data: pro, error: proError }] = await Promise.all([
        supabase.from("professional_private").select("vat_number").eq("professional_id", professionalId).maybeSingle(),
        supabase.from("professionals").select("phone").eq("id", professionalId).maybeSingle(),
      ]);
      if (privError) fail(privError);
      if (proError) fail(proError);
      return !priv?.vat_number || !pro?.phone;
    },

    async savePrivateDetails(professionalId, details) {
      const vatError = validateVatNumber(details.vatNumber);
      if (vatError) throw new AuthFlowError("validation_failed", vatError);
      if (details.phone.trim().length > 30) throw new AuthFlowError("validation_failed", "Il telefono può contenere al massimo 30 caratteri.");
      const supabase = requireClient();
      const { error: privError } = await supabase
        .from("professional_private")
        .upsert({ professional_id: professionalId, vat_number: normalizeVatNumber(details.vatNumber) }, { onConflict: "professional_id" });
      if (privError) fail(privError);
      if (details.phone.trim()) {
        const { error } = await supabase.from("professionals").update({ phone: details.phone.trim() }).eq("id", professionalId);
        if (error) fail(error);
      }
    },
  };

  return service;
}
