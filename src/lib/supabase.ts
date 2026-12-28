import { createClient, type SupabaseClient } from "@supabase/supabase-js";

const supabaseUrl = import.meta.env.VITE_SUPABASE_URL?.trim();
const supabasePublishableKey = import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY?.trim();

/** Rifiuta chiavi segrete / service_role: nel browser e ammessa solo la publishable (anon) key. */
export function isForbiddenClientKey(key: string): boolean {
  if (key.startsWith("sb_secret_")) return true;
  const parts = key.split(".");
  if (parts.length !== 3) return false;
  try {
    const payload = JSON.parse(atob(parts[1].replace(/-/g, "+").replace(/_/g, "/")));
    return payload?.role === "service_role";
  } catch {
    return false;
  }
}

const keyIsSafe = Boolean(supabasePublishableKey) && !isForbiddenClientKey(supabasePublishableKey as string);

if (supabasePublishableKey && !keyIsSafe) {
  console.error("VITE_SUPABASE_PUBLISHABLE_KEY contiene una chiave segreta: client Supabase disabilitato.");
}

export const isSupabaseConfigured = Boolean(supabaseUrl) && keyIsSafe;

/** null se le variabili d'ambiente non sono configurate: il sito resta navigabile in modalita demo. */
export const supabase: SupabaseClient | null = isSupabaseConfigured
  ? createClient(supabaseUrl as string, supabasePublishableKey as string, {
      auth: { persistSession: true, autoRefreshToken: true, detectSessionInUrl: true, flowType: "pkce" },
    })
  : null;
