import type { PublicProfessionalDraft } from "../contracts";

const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;

export function normalizeEmail(value: string): string {
  return value.trim().toLowerCase();
}

export function validateEmail(value: string): string | null {
  const email = normalizeEmail(value);
  if (!email) return "Inserisci il tuo indirizzo email.";
  if (email.length > 254 || !EMAIL.test(email)) return "L'indirizzo email non è valido.";
  return null;
}

export function validatePassword(value: string): string | null {
  if (value.length < 8) return "La password deve contenere almeno 8 caratteri.";
  if (value.length > 72) return "La password può contenere al massimo 72 caratteri.";
  if (!/[A-Za-z]/.test(value) || !/\d/.test(value)) return "La password deve contenere almeno una lettera e un numero.";
  return null;
}

export function validateFullName(value: string): string | null {
  const name = value.trim();
  if (name.length < 2) return "Inserisci nome e cognome.";
  if (name.length > 120) return "Il nome può contenere al massimo 120 caratteri.";
  return null;
}

function text(value: unknown, max: number): string {
  return typeof value === "string" ? value.trim().slice(0, max) : "";
}

/**
 * I metadati utente sono modificabili dall'utente stesso e finiscono nel JWT: contengono solo dati non riservati.
 * Ogni campo viene ricontrollato e troncato; eventuali campi riservati (P.IVA, telefono, email) vengono ignorati.
 */
export function parseProfessionalDraft(value: unknown): PublicProfessionalDraft | null {
  if (!value || typeof value !== "object") return null;
  const raw = value as Record<string, unknown>;
  const businessName = text(raw.businessName, 120);
  const city = text(raw.city, 120);
  if (businessName.length < 2 || !city) return null;
  const list = (input: unknown, max: number) =>
    Array.isArray(input) ? input.map((item) => text(item, 120)).filter(Boolean).slice(0, max) : [];
  const website = text(raw.website, 255);
  return {
    businessName,
    categories: list(raw.categories, 12),
    city,
    postalCode: text(raw.postalCode, 10),
    serviceAreas: list(raw.serviceAreas, 20),
    description: text(raw.description, 4000),
    website: website || undefined,
  };
}

export function normalizeVatNumber(value: string): string {
  return value.replace(/\s+/g, "").slice(0, 20);
}

export function validateVatNumber(value: string): string | null {
  const vat = normalizeVatNumber(value).replace(/^IT/i, "");
  return /^\d{11}$/.test(vat) ? null : "La partita IVA deve contenere 11 cifre.";
}
