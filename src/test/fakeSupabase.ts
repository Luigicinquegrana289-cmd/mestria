import { vi } from "vitest";
import type { Session, SupabaseClient, User } from "@supabase/supabase-js";
import type { UserRole } from "../lib/contracts";

export type FakeAccount = {
  id: string;
  email: string;
  password: string;
  /** Ruolo memorizzato nel "database" (public.profiles). */
  role: UserRole;
  verified?: boolean;
  metadata?: Record<string, unknown>;
  professional?: { id: string; status: string; rejection_reason?: string | null } | null;
};

type Listener = (event: string, session: Session | null) => void;

export function makeSession(account: FakeAccount): Session {
  const user = {
    id: account.id,
    email: account.email,
    email_confirmed_at: account.verified === false ? null : "2026-01-01T00:00:00Z",
    user_metadata: account.metadata ?? {},
    app_metadata: {},
    aud: "authenticated",
    created_at: "2026-01-01T00:00:00Z",
  } as unknown as User;
  return { access_token: "fake", refresh_token: "fake", expires_in: 3600, token_type: "bearer", user } as Session;
}

/** Client Supabase finto: nessuna rete, nessuna chiave. Registra le chiamate per le asserzioni. */
export function createFakeClient(options: { accounts?: FakeAccount[]; initial?: string | null } = {}) {
  const accounts = options.accounts ?? [];
  const listeners = new Set<Listener>();
  const calls = {
    signUp: [] as unknown[],
    signIn: [] as unknown[],
    resend: [] as unknown[],
    reset: [] as unknown[],
    updateUser: [] as unknown[],
    inserts: [] as { table: string; rows: unknown }[],
    upserts: [] as { table: string; rows: unknown }[],
    updates: [] as { table: string; values: unknown }[],
    signOut: 0,
  };
  let current: FakeAccount | null = accounts.find((a) => a.id === options.initial) ?? null;
  const emit = (event: string) => listeners.forEach((listener) => listener(event, current ? makeSession(current) : null));
  const failures: Record<string, { code?: string; message: string; status?: number } | undefined> = {};

  function table(name: string) {
    let filterId: string | null = null;
    const builder = {
      select: () => builder,
      eq: (_column: string, value: string) => {
        filterId = value;
        return builder;
      },
      maybeSingle: async () => {
        if (name === "profiles") {
          const found = accounts.find((a) => a.id === filterId);
          return { data: found ? { role: found.role } : null, error: null };
        }
        return { data: null, error: null };
      },
      single: async () => ({ data: { id: "pro-1" }, error: null }),
      insert: (rows: unknown) => {
        calls.inserts.push({ table: name, rows });
        if (name === "professionals" && current) {
          // Simula il trigger promote_owner_to_professional.
          current.role = "professional";
          current.professional = { id: "pro-1", status: "pending" };
        }
        const result = Promise.resolve({ data: null, error: failures[`insert:${name}`] ?? null }) as Promise<{
          data: unknown;
          error: unknown;
        }> & { select: () => typeof builder };
        result.select = () => builder;
        return result;
      },
      update: (values: unknown) => {
        calls.updates.push({ table: name, values });
        return { eq: async () => ({ data: null, error: failures[`update:${name}`] ?? null }) };
      },
      upsert: async (rows: unknown) => {
        calls.upserts.push({ table: name, rows });
        return { data: null, error: failures[`upsert:${name}`] ?? null };
      },
      then: (resolve: (value: { data: unknown; error: null }) => unknown) => {
        const data =
          name === "categories" ? [{ id: "c1", name: "Idraulico" }, { id: "c2", name: "Elettricista" }] : [];
        return Promise.resolve({ data, error: null }).then(resolve);
      },
    };
    return builder;
  }

  const client = {
    auth: {
      getSession: vi.fn(async () => ({ data: { session: current ? makeSession(current) : null }, error: null })),
      onAuthStateChange: vi.fn((listener: Listener) => {
        listeners.add(listener);
        return { data: { subscription: { unsubscribe: () => listeners.delete(listener) } } };
      }),
      signInWithPassword: vi.fn(async (credentials: { email: string; password: string }) => {
        calls.signIn.push(credentials);
        const found = accounts.find((a) => a.email === credentials.email && a.password === credentials.password);
        if (!found) return { data: { session: null }, error: { code: "invalid_credentials", message: "Invalid login credentials", status: 400 } };
        if (found.verified === false) return { data: { session: null }, error: { code: "email_not_confirmed", message: "Email not confirmed", status: 400 } };
        current = found;
        emit("SIGNED_IN");
        return { data: { session: makeSession(found) }, error: null };
      }),
      signUp: vi.fn(async (payload: unknown) => {
        calls.signUp.push(payload);
        return { data: { session: null, user: {} }, error: failures.signUp ?? null };
      }),
      signOut: vi.fn(async () => {
        calls.signOut += 1;
        current = null;
        emit("SIGNED_OUT");
        return { error: null };
      }),
      resend: vi.fn(async (payload: unknown) => {
        calls.resend.push(payload);
        return { error: failures.resend ?? null };
      }),
      resetPasswordForEmail: vi.fn(async (email: string, opts: unknown) => {
        calls.reset.push({ email, opts });
        return { data: {}, error: failures.reset ?? null };
      }),
      updateUser: vi.fn(async (payload: unknown) => {
        calls.updateUser.push(payload);
        return { data: {}, error: failures.updateUser ?? null };
      }),
    },
    from: vi.fn((name: string) => table(name)),
    rpc: vi.fn(async (fn: string) => {
      if (fn !== "my_professional") return { data: null, error: null };
      return { data: current?.professional ?? { id: null, status: null }, error: null };
    }),
  };

  return { client: client as unknown as SupabaseClient, raw: client, calls, failures };
}
