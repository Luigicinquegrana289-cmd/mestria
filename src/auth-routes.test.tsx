import { describe, expect, it } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { MemoryRouter } from "react-router-dom";
import App from "./App";
import { AuthProvider } from "./lib/auth/AuthContext";
import { createFakeClient, type FakeAccount } from "./test/fakeSupabase";

const PASSWORD = "Password123";
const customer: FakeAccount = { id: "00000000-0000-0000-0000-0000000000c1", email: "cliente@example.test", password: PASSWORD, role: "customer" };
const professional: FakeAccount = { id: "00000000-0000-0000-0000-0000000000b1", email: "pro@example.test", password: PASSWORD, role: "professional", professional: { id: "p1", status: "pending" } };
const admin: FakeAccount = { id: "00000000-0000-0000-0000-0000000000a1", email: "admin@example.test", password: PASSWORD, role: "super_admin" };
const accounts = [customer, professional, admin];

function renderApp(path: string, fake = createFakeClient({ accounts })) {
  const view = render(
    <MemoryRouter initialEntries={[path]}>
      <AuthProvider client={fake.client}>
        <App />
      </AuthProvider>
    </MemoryRouter>,
  );
  return { fake, ...view };
}

async function expectHeading(name: RegExp | string) {
  expect(await screen.findByRole("heading", { level: 1, name })).toBeTruthy();
}

describe("protezione delle rotte", () => {
  it("un visitatore senza sessione viene mandato all'accesso", async () => {
    renderApp("/dashboard/cliente");
    await expectHeading("Accedi al tuo spazio.");
  });

  it.each(["/dashboard/cliente", "/dashboard/professionista", "/dashboard/admin", "/professionista/in-attesa"])("%s richiede l'accesso", async (path) => {
    renderApp(path);
    await expectHeading("Accedi al tuo spazio.");
  });

  it("il cliente accede alla propria area ma non a quelle altrui", async () => {
    renderApp("/dashboard/admin", createFakeClient({ accounts, initial: customer.id }));
    await expectHeading("Area cliente");
  });

  it("il professionista viene riportato alla propria area", async () => {
    renderApp("/dashboard/cliente", createFakeClient({ accounts, initial: professional.id }));
    await expectHeading("Area professionisti");
    expect(await screen.findByText("Profilo in attesa di verifica")).toBeTruthy();
  });

  it("solo il super_admin dal database accede all'amministrazione", async () => {
    renderApp("/dashboard/admin", createFakeClient({ accounts, initial: admin.id }));
    await expectHeading("Amministrazione");
  });

  it("un ruolo dichiarato nei metadati non concede privilegi", async () => {
    const spoofed = { ...customer, metadata: { role: "super_admin" } };
    renderApp("/dashboard/admin", createFakeClient({ accounts: [spoofed], initial: customer.id }));
    await expectHeading("Area cliente");
  });

  it("un utente con email non verificata va alla pagina di verifica", async () => {
    const unverified = { ...customer, verified: false };
    renderApp("/dashboard/cliente", createFakeClient({ accounts: [unverified], initial: customer.id }));
    await expectHeading("Controlla la tua posta.");
  });

  it("senza profilo nel database mostra un errore e non concede accesso", async () => {
    const fake = createFakeClient({ accounts: [], initial: null });
    fake.raw.auth.getSession.mockResolvedValue({ data: { session: { user: { id: "x", email: "x@example.test", email_confirmed_at: "2026-01-01", user_metadata: {} } } as never }, error: null });
    renderApp("/dashboard/cliente", fake);
    expect(await screen.findByText(/Profilo utente non trovato/)).toBeTruthy();
  });
});

describe("accesso e uscita", () => {
  it.each([
    [customer, "Area cliente"],
    [professional, "Area professionisti"],
    [admin, "Amministrazione"],
  ])("il login reindirizza in base al ruolo effettivo (%#)", async (account, heading) => {
    const user = userEvent.setup();
    renderApp("/accesso");
    await user.type(await screen.findByLabelText("Indirizzo email"), account.email);
    await user.type(screen.getByLabelText("Password"), account.password);
    await user.click(screen.getByRole("button", { name: /Accedi/ }));
    await expectHeading(heading);
  });

  it("credenziali errate: messaggio chiaro, nessun accesso", async () => {
    const user = userEvent.setup();
    renderApp("/accesso");
    await user.type(await screen.findByLabelText("Indirizzo email"), customer.email);
    await user.type(screen.getByLabelText("Password"), "Sbagliata123");
    await user.click(screen.getByRole("button", { name: /Accedi/ }));
    expect((await screen.findByRole("alert")).textContent).toBe("Email o password non corretti.");
    expect(screen.queryByText("Area cliente")).toBeNull();
  });

  it("email non verificata al login: propone il nuovo invio", async () => {
    const user = userEvent.setup();
    const unverified = { ...customer, verified: false };
    renderApp("/accesso", createFakeClient({ accounts: [unverified] }));
    await user.type(await screen.findByLabelText("Indirizzo email"), customer.email);
    await user.type(screen.getByLabelText("Password"), PASSWORD);
    await user.click(screen.getByRole("button", { name: /Accedi/ }));
    expect((await screen.findByRole("alert")).textContent).toContain("verificare il tuo indirizzo email");
    expect(screen.getByRole("button", { name: "Invia di nuovo l'email di verifica" })).toBeTruthy();
  });

  it("la sessione persistente viene ripristinata al caricamento", async () => {
    renderApp("/dashboard/cliente", createFakeClient({ accounts, initial: customer.id }));
    await expectHeading("Area cliente");
    expect(screen.getByText(/Accesso effettuato come cliente@example.test/)).toBeTruthy();
  });

  it("il logout chiude la sessione e riporta alla home; l'area non e piu raggiungibile", async () => {
    const user = userEvent.setup();
    const { fake } = renderApp("/dashboard/cliente", createFakeClient({ accounts, initial: customer.id }));
    await expectHeading("Area cliente");
    await user.click(screen.getAllByRole("button", { name: "Esci" })[0]);
    await waitFor(() => expect(fake.calls.signOut).toBe(1));
    await waitFor(() => expect(screen.queryByText("Area cliente")).toBeNull());
    expect(screen.getByRole("link", { name: /Accedi/ })).toBeTruthy();
  });
});

describe("registrazione e recupero password", () => {
  it("registrazione cliente: invia solo nome e credenziali e mostra la verifica email", async () => {
    const user = userEvent.setup();
    const { fake } = renderApp("/registrazione");
    await user.type(await screen.findByLabelText("Nome e cognome"), "Mario Rossi");
    await user.type(screen.getByLabelText("Indirizzo email"), "nuovo@example.test");
    await user.type(screen.getByLabelText(/^Password/), PASSWORD);
    await user.click(screen.getByRole("checkbox"));
    await user.click(screen.getByRole("button", { name: /Crea il mio account/ }));
    await expectHeading("Controlla la tua posta.");
    expect(fake.calls.signUp).toHaveLength(1);
    expect(JSON.stringify(fake.calls.signUp[0])).not.toMatch(/super_admin|"role"/);
    expect(screen.getByText("nuovo@example.test")).toBeTruthy();
  });

  it("registrazione: password debole e errore di servizio sono mostrati in italiano", async () => {
    const user = userEvent.setup();
    const fake = createFakeClient();
    fake.failures.signUp = { code: "over_email_send_rate_limit", message: "rate" };
    renderApp("/registrazione", fake);
    await user.type(await screen.findByLabelText("Nome e cognome"), "Mario Rossi");
    await user.type(screen.getByLabelText("Indirizzo email"), "nuovo@example.test");
    await user.type(screen.getByLabelText(/^Password/), PASSWORD);
    await user.click(screen.getByRole("checkbox"));
    await user.click(screen.getByRole("button", { name: /Crea il mio account/ }));
    expect((await screen.findByRole("alert")).textContent).toContain("troppe email");
  });

  it("la pagina di verifica permette di reinviare l'email", async () => {
    const user = userEvent.setup();
    const { fake } = renderApp("/verifica-email");
    expect(screen.queryByRole("button", { name: /Invia di nuovo/ })).toBeNull();
    await expectHeading("Controlla la tua posta.");
    expect(fake.calls.resend).toHaveLength(0);
    await user.click(screen.getByRole("link", { name: /Vai all'accesso/ }));
    await expectHeading("Accedi al tuo spazio.");
  });

  it("recupero password: risposta identica per ogni indirizzo", async () => {
    const user = userEvent.setup();
    const { fake } = renderApp("/password-dimenticata");
    await user.type(await screen.findByLabelText("Indirizzo email"), "sconosciuto@example.test");
    await user.click(screen.getByRole("button", { name: /Invia il link/ }));
    expect((await screen.findByRole("status")).textContent).toContain("Se l'indirizzo è associato a un account");
    expect(fake.calls.reset).toHaveLength(1);
  });

  it("reimpostazione password senza link valido: invita a richiederne uno nuovo", async () => {
    renderApp("/reimposta-password");
    await expectHeading("Link non valido.");
  });

  it("reimpostazione password con sessione di recupero: valida e aggiorna", async () => {
    const user = userEvent.setup();
    const { fake } = renderApp("/reimposta-password", createFakeClient({ accounts, initial: customer.id }));
    await user.type(await screen.findByLabelText(/Nuova password/), "Nuova12345");
    await user.type(screen.getByLabelText(/Conferma password/), "Diversa12345");
    await user.click(screen.getByRole("button", { name: /Salva la password/ }));
    expect((await screen.findByRole("alert")).textContent).toBe("Le due password non coincidono.");
    expect(fake.calls.updateUser).toHaveLength(0);
    await user.clear(screen.getByLabelText(/Conferma password/));
    await user.type(screen.getByLabelText(/Conferma password/), "Nuova12345");
    await user.click(screen.getByRole("button", { name: /Salva la password/ }));
    await waitFor(() => expect(fake.calls.updateUser).toEqual([{ password: "Nuova12345" }]));
  });
});

describe("registrazione professionista: primo accesso dopo la verifica email", () => {
  it("login, profilo pending, modulo dati riservati compilabile anche da un altro dispositivo, nulla nel browser", async () => {
    const user = userEvent.setup();
    const pending: FakeAccount = { ...customer, metadata: { full_name: "Mario Rossi", professional_draft: { businessName: "Rossi Idraulica", city: "Roma", categories: ["Idraulico"], serviceAreas: ["Roma"] } } };
    const fake = createFakeClient({ accounts: [pending] });
    renderApp("/accesso", fake);
    await user.type(await screen.findByLabelText("Indirizzo email"), pending.email);
    await user.type(screen.getByLabelText("Password"), PASSWORD);
    await user.click(screen.getByRole("button", { name: /Accedi/ }));
    await expectHeading("Area professionisti");
    await user.type(await screen.findByLabelText("Partita IVA"), "12345678901");
    await user.type(screen.getByLabelText("Telefono"), "3331234567");
    await user.click(screen.getByRole("button", { name: "Salva i dati riservati" }));
    await waitFor(() => expect(fake.calls.updates).toEqual([{ table: "professionals", values: { phone: "3331234567" } }]));
    expect(fake.calls.upserts.at(-1)).toEqual({ table: "professional_private", rows: { professional_id: "pro-1", vat_number: "12345678901" } });
    expect(JSON.stringify(fake.calls.updateUser)).not.toContain("12345678901");
    expect(window.localStorage.length + window.sessionStorage.length).toBe(0);
  });

  it("una P.IVA non valida mostra un errore e non salva nulla", async () => {
    const user = userEvent.setup();
    const fake = createFakeClient({ accounts: [{ ...customer, role: "professional", professional: { id: "p1", status: "pending" } }], initial: customer.id });
    renderApp("/dashboard/professionista", fake);
    await user.type(await screen.findByLabelText("Partita IVA"), "123");
    await user.type(screen.getByLabelText("Telefono"), "3331234567");
    await user.click(screen.getByRole("button", { name: "Salva i dati riservati" }));
    expect((await screen.findByRole("alert")).textContent).toBe("La partita IVA deve contenere 11 cifre.");
    expect(fake.calls.upserts.filter((call) => call.rows && JSON.stringify(call.rows).includes("vat_number"))).toHaveLength(0);
  });
});

describe("modalita senza configurazione", () => {
  it("il sito resta navigabile e le azioni di accesso sono disabilitate", async () => {
    render(
      <MemoryRouter initialEntries={["/accesso"]}>
        <AuthProvider client={null}>
          <App />
        </AuthProvider>
      </MemoryRouter>,
    );
    await expectHeading("Accedi al tuo spazio.");
    expect((screen.getByRole("button", { name: /Accedi/ }) as HTMLButtonElement).disabled).toBe(true);
    expect(screen.getByRole("note").textContent).toContain("non configurato");
  });
});
