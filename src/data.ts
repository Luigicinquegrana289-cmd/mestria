export const categories = [
  { name: "Idraulico", icon: "droplet" },
  { name: "Elettricista", icon: "zap" },
  { name: "Fabbro", icon: "anvil" },
  { name: "Falegname", icon: "hammer" },
  { name: "Imbianchino", icon: "paint" },
  { name: "Muratore", icon: "bricks" },
  { name: "Giardiniere", icon: "leaf" },
  { name: "Meccanico", icon: "car" },
  { name: "Climatizzatore", icon: "wind" },
  { name: "Tecnico informatico", icon: "computer" },
  { name: "Serrature e porte", icon: "key" },
  { name: "Traslochi", icon: "truck" },
] as const;

export type Professional = {
  slug: string;
  name: string;
  trade: string;
  city: string;
  postalCode: string;
  region: string;
  rating: number;
  reviews: number;
  years: number;
  description: string;
  image: string;
  verified: boolean;
  services: string[];
  phone: string;
};

export const professionals: Professional[] = [];
