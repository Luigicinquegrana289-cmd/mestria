export const categories = [
  { name: "Idraulico", icon: "droplet", count: "1.240 professionisti" },
  { name: "Elettricista", icon: "zap", count: "980 professionisti" },
  { name: "Fabbro", icon: "anvil", count: "560 professionisti" },
  { name: "Falegname", icon: "hammer", count: "740 professionisti" },
  { name: "Imbianchino", icon: "paint", count: "1.120 professionisti" },
  { name: "Muratore", icon: "bricks", count: "890 professionisti" },
  { name: "Giardiniere", icon: "leaf", count: "630 professionisti" },
  { name: "Meccanico", icon: "car", count: "1.010 professionisti" },
  { name: "Climatizzatore", icon: "wind", count: "420 professionisti" },
  { name: "Tecnico informatico", icon: "computer", count: "510 professionisti" },
  { name: "Serrature e porte", icon: "key", count: "380 professionisti" },
  { name: "Traslochi", icon: "truck", count: "290 professionisti" },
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

export const professionals: Professional[] = [
  {
    slug: "idraulica-rossi",
    name: "Idraulica Rossi",
    trade: "Idraulico",
    city: "Milano",
    postalCode: "20121",
    region: "Lombardia",
    rating: 4.9,
    reviews: 86,
    years: 18,
    description:
      "Pronto intervento, installazione e manutenzione. Un lavoro preciso, spiegato con chiarezza e senza sorprese.",
    image: "/images/idraulica.svg",
    verified: true,
    services: ["Riparazione perdite", "Installazione caldaie", "Ristrutturazione bagno"],
    phone: "+39 02 1234 5678",
  },
  {
    slug: "elettrica-bianchi",
    name: "Elettrica Bianchi",
    trade: "Elettricista",
    city: "Milano",
    postalCode: "20122",
    region: "Lombardia",
    rating: 4.8,
    reviews: 64,
    years: 12,
    description:
      "Impianti elettrici civili, domotica e illuminazione. Competenza artigiana e soluzioni pensate per la tua casa.",
    image: "/images/elettrica.svg",
    verified: true,
    services: ["Impianti elettrici", "Domotica", "Illuminazione"],
    phone: "+39 02 2345 6789",
  },
  {
    slug: "falegnameria-del-borgo",
    name: "Falegnameria del Borgo",
    trade: "Falegname",
    city: "Milano",
    postalCode: "20123",
    region: "Lombardia",
    rating: 5.0,
    reviews: 42,
    years: 24,
    description:
      "Mobili su misura e restauro di qualità. Ogni progetto nasce dall'ascolto e prende forma nel nostro laboratorio.",
    image: "/images/falegnameria.svg",
    verified: true,
    services: ["Mobili su misura", "Restauro", "Porte e infissi"],
    phone: "+39 02 3456 7890",
  },
  {
    slug: "colore-vivo",
    name: "Colore Vivo",
    trade: "Imbianchino",
    city: "Milano",
    postalCode: "20124",
    region: "Lombardia",
    rating: 4.7,
    reviews: 38,
    years: 15,
    description:
      "Tinteggiature curate, decorazioni e piccoli interventi di ripristino. Lasciamo ogni ambiente pulito e in ordine.",
    image: "/images/imbianchino.svg",
    verified: true,
    services: ["Tinteggiatura", "Decorazioni", "Cartongesso"],
    phone: "+39 02 4567 8901",
  },
];
