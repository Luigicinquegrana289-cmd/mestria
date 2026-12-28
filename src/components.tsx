import { useEffect, useState } from "react";
import {
  Anvil,
  ArrowDown,
  ArrowLeft,
  ArrowRight,
  ArrowUpRight,
  BadgeCheck,
  BrickWall,
  BriefcaseBusiness,
  CarFront,
  Check,
  ChevronDown,
  CircleHelp,
  ClipboardList,
  Computer,
  Droplet,
  FileImage,
  Hammer,
  Heart,
  KeyRound,
  Leaf,
  MapPin,
  Menu,
  Paintbrush,
  Search,
  ShieldCheck,
  SlidersHorizontal,
  Star,
  Truck,
  UserRound,
  UsersRound,
  Wind,
  X,
  Zap,
  type LucideIcon,
} from "lucide-react";
import { Link, useNavigate } from "react-router-dom";
import { useAuth } from "./lib/auth/AuthContext";

const iconMap: Record<string, LucideIcon> = {
  droplet: Droplet,
  zap: Zap,
  anvil: Anvil,
  hammer: Hammer,
  paint: Paintbrush,
  bricks: BrickWall,
  leaf: Leaf,
  car: CarFront,
  wind: Wind,
  computer: Computer,
  key: KeyRound,
  truck: Truck,
};

export function Brand({ light = false }: { light?: boolean }) {
  return (
    <Link aria-label="CINQUEXIA ARTIGIANI, torna alla home" className={`brand ${light ? "brand-light" : ""}`} to="/">
      <span aria-hidden="true" className="brand-mark">C</span>
      <span className="brand-lockup"><span className="brand-word">CINQUEXIA</span><span className="brand-subtitle">ARTIGIANI</span></span>
    </Link>
  );
}

export function Header() {
  const [menuOpen, setMenuOpen] = useState(false);
  const { user, emailVerified, homePath, signOut } = useAuth();
  const navigate = useNavigate();
  const signedIn = Boolean(user && emailVerified && homePath);
  async function logout() {
    setMenuOpen(false);
    await signOut();
    navigate("/", { replace: true });
  }
  return (
    <header className="site-header">
      <div className="container header-inner">
        <Brand />
        <button
          aria-expanded={menuOpen}
          aria-label={menuOpen ? "Chiudi il menu" : "Apri il menu"}
          className="mobile-menu-button"
          onClick={() => setMenuOpen((open) => !open)}
          type="button"
        >
          {menuOpen ? <X size={21} /> : <Menu size={21} />}
        </button>
        <nav aria-label="Navigazione principale" className={`header-nav ${menuOpen ? "nav-open" : ""}`}>
          <Link onClick={() => setMenuOpen(false)} to="/risultati">Trova un professionista</Link>
          <a href="/#come-funziona" onClick={() => setMenuOpen(false)}>Come funziona</a>
          <Link className="nav-join" onClick={() => setMenuOpen(false)} to="/registrazione-professionista">Sei un professionista?</Link>
          {signedIn ? (
            <>
              <Link onClick={() => setMenuOpen(false)} to={homePath as string}>La mia area</Link>
              <button className="nav-login nav-logout" onClick={() => void logout()} type="button">Esci</button>
            </>
          ) : (
            <Link className="nav-login" onClick={() => setMenuOpen(false)} to="/accesso">Accedi <ArrowUpRight size={15} /></Link>
          )}
        </nav>
      </div>
    </header>
  );
}

export function Footer() {
  return (
    <footer className="site-footer">
      <div className="container footer-main">
        <div className="footer-brand">
          <Brand light />
          <p>Le mani giuste, proprio<br />dietro l'angolo.</p>
        </div>
        <div className="footer-links">
          <div><span className="footer-label">SCOPRI</span><Link to="/risultati">Trova un professionista</Link><a href="/#categorie">Categorie</a><a href="/#come-funziona">Come funziona</a></div>
          <div><span className="footer-label">PER I PROFESSIONISTI</span><Link to="/registrazione-professionista">Unisciti a CINQUEXIA</Link><Link to="/professionista/in-attesa">Area professionisti</Link></div>
          <div><span className="footer-label">IL PROGETTO</span><a href="mailto:ciao@mestria.it">Contattaci</a><a href="#privacy">Privacy e condizioni</a></div>
        </div>
      </div>
      <div className="container footer-bottom"><span>© 2026 CINQUEXIA ARTIGIANI. Fatto con cura, in Italia.</span><span>Un marketplace indipendente, senza commissioni.</span></div>
    </footer>
  );
}

export function SearchBar({ compact = false, initialQuery = "", initialPlace = "" }: { compact?: boolean; initialQuery?: string; initialPlace?: string }) {
  const navigate = useNavigate();
  const [query, setQuery] = useState(initialQuery);
  const [place, setPlace] = useState(initialPlace);
  useEffect(() => {
    setQuery(initialQuery);
    setPlace(initialPlace);
  }, [initialPlace, initialQuery]);
  function submit(event: React.FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const params = new URLSearchParams();
    if (query.trim()) params.set("q", query.trim());
    if (place.trim()) params.set("luogo", place.trim());
    navigate(`/risultati${params.size ? `?${params.toString()}` : ""}`);
  }
  return (
    <form className={`search-bar ${compact ? "search-compact" : ""}`} onSubmit={submit}>
      <label className="search-field">
        <Search aria-hidden="true" size={19} />
        <span className="sr-only">Professione o servizio</span>
        <input onChange={(event) => setQuery(event.target.value)} placeholder="Di chi hai bisogno?" value={query} />
      </label>
      <span aria-hidden="true" className="search-divider" />
      <label className="search-field search-location">
        <MapPin aria-hidden="true" size={19} />
        <span className="sr-only">Città o CAP</span>
        <input onChange={(event) => setPlace(event.target.value)} placeholder="Città o CAP" value={place} />
      </label>
      <button className="button button-primary search-submit" type="submit"><span>Cerca</span><ArrowRight size={17} /></button>
    </form>
  );
}

export function CategoryIcon({ name, size = 23 }: { name: string; size?: number }) {
  const Icon = iconMap[name] ?? BriefcaseBusiness;
  return <Icon aria-hidden="true" size={size} strokeWidth={1.7} />;
}

export function CategoryCard({ name, icon }: { name: string; icon: string }) {
  return (
    <Link aria-label={`Cerca ${name.toLowerCase()}`} className="category-card" to={`/risultati?q=${encodeURIComponent(name)}`}>
      <span className="category-icon"><CategoryIcon name={icon} /></span>
      <span className="category-name">{name}</span>
      <ArrowUpRight aria-hidden="true" className="category-arrow" size={16} />
    </Link>
  );
}

export function SectionHeading({ eyebrow, title, description, link }: { eyebrow?: string; title: string; description?: string; link?: string }) {
  return (
    <div className="section-heading">
      <div>
        {eyebrow && <span className="eyebrow">{eyebrow}</span>}
        <h2>{title}</h2>
        {description && <p>{description}</p>}
      </div>
      {link && <Link className="text-link section-heading-link" to="/risultati">{link} <ArrowRight size={16} /></Link>}
    </div>
  );
}

export function ProfessionalCard({ professional, featured = false }: { professional: import("./data").Professional; featured?: boolean }) {
  return (
    <article className={`pro-card ${featured ? "pro-card-featured" : ""}`}>
      <Link aria-label={`Vedi il profilo di ${professional.name}`} className="pro-card-photo" to={`/professionista/${professional.slug}`}>
        <img alt={professional.name} loading="lazy" src={professional.image} />
        {professional.verified && <span className="verified-chip"><BadgeCheck size={14} /> Verificato</span>}
        <button aria-label={`Salva ${professional.name} tra i preferiti`} className="favorite-button" onClick={(event) => { event.preventDefault(); event.stopPropagation(); }} type="button"><Heart size={17} /></button>
      </Link>
      <div className="pro-card-content">
        <div className="pro-card-topline"><span>{professional.trade}</span><span className="rating"><Star aria-hidden="true" fill="currentColor" size={14} /> {professional.rating.toFixed(1)} <span className="rating-count">({professional.reviews})</span></span></div>
        <Link className="pro-card-name" to={`/professionista/${professional.slug}`}>{professional.name}</Link>
        <span className="pro-card-place"><MapPin size={14} /> {professional.city}, {professional.region}</span>
        <p>{professional.description}</p>
        <Link className="pro-card-link" to={`/professionista/${professional.slug}`}>Scopri il profilo <ArrowRight size={15} /></Link>
      </div>
    </article>
  );
}

export function Rating({ value, size = 16 }: { value: number; size?: number }) {
  return <span className="rating rating-large"><Star aria-hidden="true" fill="currentColor" size={size} /> {value.toFixed(1)}</span>;
}

export function FieldLabel({ label, children, hint }: { label: string; children: React.ReactNode; hint?: string }) {
  return <label className="form-field"><span className="field-label">{label}</span>{children}{hint && <span className="field-hint">{hint}</span>}</label>;
}

export function DashboardSidebar({ active, role }: { active: string; role: "cliente" | "professionista" | "admin" }) {
  const links = role === "cliente"
    ? [{ label: "Panoramica", icon: ClipboardList, href: "/dashboard/cliente" }, { label: "Professionisti salvati", icon: Heart, href: "/dashboard/cliente" }, { label: "Messaggi", icon: UsersRound, href: "/dashboard/cliente" }, { label: "Il mio account", icon: UserRound, href: "/dashboard/cliente" }]
    : role === "admin"
      ? [{ label: "Panoramica", icon: ClipboardList, href: "/dashboard/admin" }, { label: "Da approvare", icon: ShieldCheck, href: "/dashboard/admin" }, { label: "Professionisti", icon: BriefcaseBusiness, href: "/dashboard/admin" }, { label: "Clienti", icon: UsersRound, href: "/dashboard/admin" }]
      : [{ label: "Panoramica", icon: ClipboardList, href: "/dashboard/professionista" }, { label: "Il mio profilo", icon: UserRound, href: "/dashboard/professionista" }, { label: "Richieste", icon: BriefcaseBusiness, href: "/dashboard/professionista" }, { label: "Abbonamento", icon: Star, href: "/dashboard/professionista" }];
  return (
    <aside className="dashboard-sidebar">
      <span className="dashboard-menu-label">MENU</span>
      {links.map(({ label, icon: Icon, href }) => <Link className={`sidebar-link ${active === label ? "sidebar-link-active" : ""}`} key={label} to={href}><Icon size={18} /> {label}</Link>)}
      <div className="sidebar-help"><CircleHelp size={18} /><span>Hai bisogno di aiuto?</span><a href="mailto:ciao@mestria.it">Contatta l'assistenza</a></div>
      <Link className="sidebar-return" to="/"><ArrowLeft size={16} /> Torna al sito</Link>
    </aside>
  );
}

export function FilePicker({ onFiles, files }: { onFiles: (files: FileList | null) => void; files: File[] }) {
  return (
    <label className="file-picker">
      <FileImage size={24} strokeWidth={1.5} />
      <span><strong>Aggiungi foto dei tuoi lavori</strong><small>JPG, PNG o WEBP · max 10 MB per foto</small></span>
      <span className="file-picker-action">Scegli file</span>
      <input accept="image/png,image/jpeg,image/webp" multiple onChange={(event) => onFiles(event.target.files)} type="file" />
      {files.length > 0 && <span className="file-count"><Check size={14} /> {files.length} {files.length === 1 ? "foto selezionata" : "foto selezionate"}</span>}
    </label>
  );
}

export function FilterToggle({ children, onClick }: { children: React.ReactNode; onClick: () => void }) {
  return <button className="filter-toggle" onClick={onClick} type="button">{children}<ChevronDown size={15} /></button>;
}

export function MobileFilters({ open, onToggle, children }: { open: boolean; onToggle: () => void; children: React.ReactNode }) {
  return (
    <div className="mobile-filters">
      <button className="button button-outline" onClick={onToggle} type="button"><SlidersHorizontal size={16} /> Filtri <ArrowDown className={open ? "rotate-up" : ""} size={14} /></button>
      {open && <div className="mobile-filter-content">{children}</div>}
    </div>
  );
}
