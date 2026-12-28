import { describe, expect, it } from "vitest";
import { AuthFlowError, toAuthFlowError } from "./errors";
import { createAuthService, isUserRole, resolveRedirectBase, slugify } from "./service";
import { parseProfessionalDraft, validateEmail, validatePassword } from "./validation";
import { isForbiddenClientKey } from "../supabase";
import { createFakeClient, type FakeAccount } from "../../test/fakeSupabase";

const customer: FakeAccount = { id: "11111111-1111-1111-1111-111111111111", email: "cliente@example.test", password: "Password123", role: "customer" };

describe("messaggi di errore in italiano", () => {
  it.each([
    [{ code: "invalid_credentials", message: "Invalid login credentials" }, "Email o password non corretti."],
    [{ message: "Invalid login credentials" }, "Email o password non corretti."],
    [{ code: "email_not_confirmed" }, "Devi prima verificare"],
    [{ code: "weak_password" }, "troppo debole"],
    [{ code: "over_request_rate_limit" }, "Troppi tentativi"],
    [{ status: 429, message: "x" }, "Troppi tentativi"],
    [{ name: "AuthRetryableFetchError", message: "Failed to fetch" }, "Impossibile contattare"],
    [{ code: "otp_expired" }, "scaduto"],
    [{ code: "42501", message: "new row violates row-level security policy" }, "non consentita"],
  ])("%j", (input, fragment) => {
    expect(toAuthFlowError(input).message).toContain(fragment);
  });

  it("non espone dettagli tecnici degli errori sconosciuti", () => {
    const error = toAuthFlowError({ message: "SELECT secret FROM internal_table" });
    expect(error.message).not.toContain("SELECT");
    expect(error).toBeInstanceOf(AuthFlowError);
  });
});

describe("validazione", () => {
  it("email e password", () => {
    expect(validateEmail("")).not.toBeNull();
    expect(validateEmail("non-una-email")).not.toBeNull();
    expect(validateEmail("a@b.it")).toBeNull();
    expect(validatePassword("corta1")).not.toBeNull();
    expect(validatePassword("soloLettere")).not.toBeNull();
    expect(validatePassword("12345678")).not.toBeNull();
    expect(validatePassword("Password123")).toBeNull();
  });

  it("la bozza professionista dai metadati viene ripulita e troncata", () => {
    expect(parseProfessionalDraft(null)).toBeNull();
    expect(parseProfessionalDraft({ businessName: "x", city: "Roma" })).toBeNull();
    const draft = parseProfessionalDraft({ businessName: "Mario Rossi Idraulica", city: "Roma", categories: ["Idraulico", 7, ""], description: "d".repeat(9000) });
    expect(draft?.categories).toEqual(["Idraulico"]);
    expect(draft?.description).toHaveLength(4000);
    const legacy = parseProfessionalDraft({ businessName: "Mario Rossi", city: "Roma", vatNumber: "12345678901", email: "a@b.it", phone: "333", fullName: "Mario" });
    expect(legacy).not.toHaveProperty("vatNumber");
    expect(legacy).not.toHaveProperty("email");
    expect(legacy).not.toHaveProperty("phone");
  });

  it("slugify rispetta il formato del database", () => {
    expect(slugify("Società  Èlettrica & C.")).toMatch(/^[a-z0-9]+(-[a-z0-9]+)*$/);
    expect(slugify("!!!")).toBe("");
  });

  it("solo i tre ruoli del database sono validi", () => {
    expect(isUserRole("super_admin")).toBe(true);
    expect(isUserRole("admin")).toBe(false);
    expect(isUserRole(undefined)).toBe(false);
  });
});

describe("chiave client", () => {
  it("rifiuta le chiavi segrete e service_role", () => {
    const payload = btoa(JSON.stringify({ role: "service_role" })).replace(/=+$/, "");
    expect(isForbiddenClientKey("sb_secret_abc")).toBe(true);
    expect(isForbiddenClientKey(`h.${payload}.s`)).toBe(true);
    expect(isForbiddenClientKey("sb_publishable_abc")).toBe(false);
  });
});

describe("servizio di autenticazione", () => {
  it("registrazione cliente: nessun ruolo inviato e redirect verso l'accesso", async () => {
    const fake = createFakeClient();
    const result = await createAuthService(fake.client).registerCustomer("Mario Rossi", "Mario@Example.test", "Password123");
    expect(result).toEqual({ needsEmailVerification: true });
    const payload = fake.calls.signUp[0] as { email: string; options: { data: Record<string, unknown>; emailRedirectTo: string } };
    expect(payload.email).toBe("mario@example.test");
    expect(JSON.stringify(payload)).not.toMatch(/super_admin|"role"/);
    expect(payload.options.data).toEqual({ full_name: "Mario Rossi" });
    expect(payload.options.emailRedirectTo).toMatch(/\/accesso$/);
  });

  it("registrazione professionista: nei metadati nessun dato riservato, ne ruolo ne password", async () => {
    const fake = createFakeClient();
    await createAuthService(fake.client).registerProfessional(
      { businessName: "Rossi Idraulica", fullName: "Mario Rossi", email: "pro@example.test", categories: ["Idraulico"], city: "Roma", postalCode: "00100", serviceAreas: ["Roma"], description: "Descrizione" },
      "Password123",
    );
    const payload = fake.calls.signUp[0] as { email: string; options: { data: Record<string, unknown> } };
    const metadata = JSON.stringify(payload.options.data);
    expect(payload.email).toBe("pro@example.test");
    expect(payload.options.data.professional_draft).toMatchObject({ businessName: "Rossi Idraulica", city: "Roma" });
    expect(Object.keys(payload.options.data).sort()).toEqual(["full_name", "professional_draft"]);
    for (const secret of ["pro@example.test", "Password123", "vatNumber", "phone", "super_admin", "\"role\""]) {
      expect(metadata).not.toContain(secret);
    }
  });

  it("rifiuta password debole e nome mancante prima di contattare il servizio", async () => {
    const fake = createFakeClient();
    const service = createAuthService(fake.client);
    await expect(service.registerCustomer("Mario", "a@b.it", "debole")).rejects.toMatchObject({ code: "weak_password" });
    await expect(service.registerCustomer("", "a@b.it", "Password123")).rejects.toMatchObject({ code: "validation_failed" });
    expect(fake.calls.signUp).toHaveLength(0);
  });

  it("login con credenziali errate: messaggio italiano", async () => {
    const fake = createFakeClient({ accounts: [customer] });
    await expect(createAuthService(fake.client).signIn(customer.email, "sbagliata1")).rejects.toThrow("Email o password non corretti.");
  });

  it("il ruolo e letto dal database, non dai metadati dell'utente", async () => {
    const fake = createFakeClient({ accounts: [{ ...customer, metadata: { role: "super_admin" } }] });
    expect(await createAuthService(fake.client).fetchRole(customer.id)).toBe("customer");
  });

  it("senza client configurato ogni operazione fallisce con messaggio chiaro", async () => {
    await expect(createAuthService(null).signIn("a@b.it", "Password123")).rejects.toMatchObject({ code: "not_configured" });
  });

  it("onboarding professionista: P.IVA e telefono non vengono scritti, email da Auth, bozza svuotata", async () => {
    const fake = createFakeClient({ accounts: [customer] });
    const draft = parseProfessionalDraft({ businessName: "Rossi Idraulica", categories: ["idraulico", "Sconosciuta"], city: "Roma", serviceAreas: ["Roma", "Latina"] })!;
    await createAuthService(fake.client).completeProfessionalOnboarding({ id: customer.id, email: customer.email }, draft);
    const professional = fake.calls.inserts.find((call) => call.table === "professionals")!.rows as Record<string, unknown>;
    expect(professional.owner_id).toBe(customer.id);
    expect(professional).not.toHaveProperty("phone");
    expect(professional).not.toHaveProperty("status");
    expect(professional).not.toHaveProperty("approved_by");
    expect(professional.slug).toMatch(/^rossi-idraulica-[a-z0-9]{6}$/);
    // Nessun vat_number nell'upsert: un valore già salvato non viene sovrascritto da un onboarding ripetuto.
    expect(fake.calls.upserts.find((call) => call.table === "professional_private")!.rows).toEqual({ professional_id: "pro-1", contact_email: customer.email });
    expect(fake.calls.inserts.find((call) => call.table === "professional_categories")!.rows).toEqual([{ professional_id: "pro-1", category_id: "c1" }]);
    expect(fake.calls.inserts.find((call) => call.table === "service_areas")!.rows).toHaveLength(2);
    expect(fake.calls.updateUser).toEqual([{ data: { professional_draft: null } }]);
  });

  it("modulo dati riservati: P.IVA validata e scritta solo nelle tabelle, mai in Auth o nel browser", async () => {
    const fake = createFakeClient({ accounts: [customer] });
    const service = createAuthService(fake.client);
    await service.savePrivateDetails("pro-1", { vatNumber: "IT 12345678901", phone: "3331234567" });
    expect(fake.calls.upserts.at(-1)).toEqual({ table: "professional_private", rows: { professional_id: "pro-1", vat_number: "IT12345678901" } });
    expect(fake.calls.updates).toEqual([{ table: "professionals", values: { phone: "3331234567" } }]);
    expect(fake.calls.updateUser).toHaveLength(0);
    expect(fake.calls.signUp).toHaveLength(0);
    await expect(service.savePrivateDetails("pro-1", { vatNumber: "abc", phone: "" })).rejects.toMatchObject({ code: "validation_failed" });
  });

  it("nessun dato privato viene persistito nel browser durante registrazione, onboarding e salvataggio", async () => {
    const fake = createFakeClient({ accounts: [customer] });
    const service = createAuthService(fake.client);
    await service.registerProfessional(
      { businessName: "Rossi Idraulica", fullName: "Mario Rossi", email: "pro@example.test", categories: [], city: "Roma", postalCode: "", serviceAreas: [], description: "" },
      "Password123",
    );
    await service.completeProfessionalOnboarding({ id: customer.id, email: customer.email }, parseProfessionalDraft({ businessName: "Rossi", city: "Roma" })!);
    await service.savePrivateDetails("pro-1", { vatNumber: "12345678901", phone: "3331234567" });
    for (const storage of [window.localStorage, window.sessionStorage]) {
      const dump = JSON.stringify(Object.fromEntries(Object.keys(storage).map((key) => [key, storage.getItem(key)])));
      expect(dump).not.toContain("12345678901");
      expect(dump).not.toContain("3331234567");
    }
    expect(document.cookie).not.toContain("12345678901");
    expect(window.localStorage.length + window.sessionStorage.length).toBe(0);
  });
});

describe("resolveRedirectBase", () => {
  it("usa VITE_SITE_URL normalizzato e ignora valori non validi", () => {
    expect(resolveRedirectBase("https://mestria-gray.vercel.app/", "http://localhost:3000")).toBe("https://mestria-gray.vercel.app");
    expect(resolveRedirectBase("javascript:alert(1)", "https://x.app")).toBe("https://x.app");
    expect(resolveRedirectBase("", "https://x.app")).toBe("https://x.app");
    expect(resolveRedirectBase(undefined, "https://x.app")).toBe("https://x.app");
  });
});
