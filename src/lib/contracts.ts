import type { Professional } from "../data";

export type ProfessionalStatus = "pending" | "approved" | "rejected" | "suspended";

/** Ruoli di public.user_role: la fonte di verita e sempre il database, mai il client. */
export type UserRole = "customer" | "professional" | "super_admin";

export type ProfessionalSummary = {
  id: string;
  status: ProfessionalStatus;
  rejectionReason: string | null;
};

export type SignUpResult = { needsEmailVerification: boolean };

export type ProfessionalDraft = {
  businessName: string;
  fullName: string;
  email: string;
  categories: string[];
  city: string;
  postalCode: string;
  serviceAreas: string[];
  description: string;
  website?: string;
};

/** Parte non riservata della bozza: l'unica che può transitare nei metadati di Supabase Auth. */
export type PublicProfessionalDraft = Omit<ProfessionalDraft, "fullName" | "email">;

/** Dati riservati: inseriti dopo l'accesso verificato e scritti solo nel database (RLS), mai nel browser o in Auth. */
export type PrivateProfessionalDetails = { vatNumber: string; phone: string };

export type SearchCriteria = {
  category?: string;
  location?: string;
  minimumRating?: number;
};

export interface AuthGateway {
  signIn(email: string, password: string): Promise<void>;
  registerCustomer(name: string, email: string, password: string): Promise<SignUpResult>;
  registerProfessional(draft: ProfessionalDraft, password: string): Promise<SignUpResult>;
  signOut(): Promise<void>;
  resendVerification(email: string): Promise<void>;
  requestPasswordReset(email: string): Promise<void>;
  updatePassword(newPassword: string): Promise<void>;
}

export interface ProfessionalRepository {
  search(criteria: SearchCriteria): Promise<Professional[]>;
  getBySlug(slug: string): Promise<Professional | null>;
  submitForReview(draft: ProfessionalDraft): Promise<{ id: string; status: ProfessionalStatus }>;
}

export interface PortfolioStorage {
  upload(profileId: string, images: File[]): Promise<string[]>;
}

export type CinquexiaServices = {
  auth: AuthGateway;
  professionals: ProfessionalRepository;
  portfolio: PortfolioStorage;
};
