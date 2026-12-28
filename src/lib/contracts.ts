import type { Professional } from "../data";

export type ProfessionalStatus = "pending" | "approved" | "rejected" | "suspended";

export type ProfessionalDraft = {
  businessName: string;
  fullName: string;
  vatNumber: string;
  email: string;
  phone: string;
  categories: string[];
  city: string;
  postalCode: string;
  serviceAreas: string[];
  description: string;
  website?: string;
};

export type SearchCriteria = {
  category?: string;
  location?: string;
  minimumRating?: number;
};

export interface AuthGateway {
  signIn(email: string, password: string): Promise<void>;
  registerCustomer(name: string, email: string, password: string): Promise<void>;
  signOut(): Promise<void>;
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
