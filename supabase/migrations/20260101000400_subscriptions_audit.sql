-- Abbonamenti, prova gratuita, predisposizione PayPal e registro amministrativo.
-- Nessun pagamento e implementato: le tabelle PayPal sono scrivibili solo lato server.

create type public.subscription_status as enum ('trialing', 'active', 'past_due', 'expired', 'canceled');
create type public.payment_provider as enum ('paypal');

create table public.subscription_plans (
  code text primary key,
  name text not null,
  price_cents integer not null check (price_cents >= 0),
  currency char(3) not null default 'EUR',
  interval_months integer not null check (interval_months > 0),
  trial_days integer not null check (trial_days >= 0),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

insert into public.subscription_plans (code, name, price_cents, currency, interval_months, trial_days)
values ('annual', 'Abbonamento annuale professionisti', 5000, 'EUR', 12, 30)
on conflict (code) do nothing;

create table public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  professional_id uuid not null unique references public.professionals (id) on delete cascade,
  plan_code text not null references public.subscription_plans (code),
  status public.subscription_status not null default 'trialing',
  price_cents integer not null check (price_cents >= 0),
  currency char(3) not null default 'EUR',
  trial_started_at timestamptz not null,
  trial_ends_at timestamptz not null,
  current_period_start timestamptz,
  current_period_end timestamptz,
  canceled_at timestamptz,
  -- Predisposizione PayPal (nessuna chiamata a PayPal in questa fase)
  provider public.payment_provider,
  provider_subscription_id text unique,
  provider_payer_id text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (trial_ends_at > trial_started_at)
);

create trigger subscriptions_touch_updated_at
  before update on public.subscriptions
  for each row execute function public.touch_updated_at();

-- Eventi webhook/pagamenti: scritti esclusivamente dal backend con service_role.
create table public.payment_events (
  id uuid primary key default gen_random_uuid(),
  subscription_id uuid references public.subscriptions (id) on delete set null,
  provider public.payment_provider not null,
  provider_event_id text not null,
  event_type text not null,
  amount_cents integer,
  currency char(3),
  payload jsonb not null default '{}'::jsonb,
  received_at timestamptz not null default now(),
  processed_at timestamptz,
  unique (provider, provider_event_id)
);
create index payment_events_subscription_idx on public.payment_events (subscription_id);

create table public.admin_audit_log (
  id bigint generated always as identity primary key,
  actor_id uuid,
  action text not null,
  entity_type text not null,
  entity_id text,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index admin_audit_log_created_idx on public.admin_audit_log (created_at desc);

-- Registro append-only: vietati UPDATE e DELETE anche al DB owner di sessioni normali.
create function public.audit_log_immutable()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  raise exception 'admin_audit_log e immutabile';
end;
$$;
create trigger admin_audit_log_no_change
  before update or delete on public.admin_audit_log
  for each row execute function public.audit_log_immutable();

create function public.write_audit(p_action text, p_type text, p_id text, p_details jsonb)
returns void
language sql security definer
set search_path = ''
as $$
  insert into public.admin_audit_log (actor_id, action, entity_type, entity_id, details)
  values ((select auth.uid()), p_action, p_type, p_id, coalesce(p_details, '{}'::jsonb));
$$;
revoke all on function public.write_audit(text, text, text, jsonb) from public;

-- Cambio stato professionista: audit + avvio prova SOLO all'approvazione.
create function public.on_professional_status_change()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
declare
  plan public.subscription_plans;
begin
  if new.status is not distinct from old.status then
    return null;
  end if;

  perform public.write_audit(
    'professional_status_' || new.status::text, 'professional', new.id::text,
    jsonb_build_object('from', old.status, 'to', new.status, 'reason', new.rejection_reason)
  );

  if new.status = 'approved' then
    select * into plan from public.subscription_plans where code = 'annual';
    -- Una sola prova per professionista: una ri-approvazione non la riavvia.
    insert into public.subscriptions
      (professional_id, plan_code, status, price_cents, currency, trial_started_at, trial_ends_at)
    values
      (new.id, plan.code, 'trialing', plan.price_cents, plan.currency,
       new.approved_at, new.approved_at + make_interval(days => plan.trial_days))
    on conflict (professional_id) do nothing;
  end if;
  return null;
end;
$$;
revoke all on function public.on_professional_status_change() from public;

create trigger professionals_status_change
  after update of status on public.professionals
  for each row execute function public.on_professional_status_change();

-- Audit delle modifiche di ruolo e categorie.
create function public.audit_role_change()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
begin
  if new.role is distinct from old.role then
    perform public.write_audit('profile_role_changed', 'profile', new.id::text,
      jsonb_build_object('from', old.role, 'to', new.role));
  end if;
  return null;
end;
$$;
revoke all on function public.audit_role_change() from public;
create trigger profiles_audit_role
  after update of role on public.profiles
  for each row execute function public.audit_role_change();

create function public.audit_category_change()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
begin
  perform public.write_audit('category_' || lower(tg_op), 'category',
    coalesce(new.id, old.id)::text, to_jsonb(coalesce(new, old)));
  return null;
end;
$$;
revoke all on function public.audit_category_change() from public;
create trigger categories_audit
  after insert or update or delete on public.categories
  for each row execute function public.audit_category_change();

-- RPC amministrative (solo super-admin)
create function public.admin_approve_professional(p_professional_id uuid)
returns public.professionals
language plpgsql security definer
set search_path = ''
as $$
declare
  result public.professionals;
begin
  if not public.is_super_admin() then
    raise exception 'Operazione riservata al super-amministratore' using errcode = '42501';
  end if;
  update public.professionals
  set status = 'approved', approved_at = now(), approved_by = (select auth.uid()), rejection_reason = null
  where id = p_professional_id and status <> 'approved'
  returning * into result;
  if not found then
    raise exception 'Professionista inesistente o gia approvato';
  end if;
  return result;
end;
$$;

create function public.admin_reject_professional(p_professional_id uuid, p_reason text)
returns public.professionals
language plpgsql security definer
set search_path = ''
as $$
declare
  result public.professionals;
begin
  if not public.is_super_admin() then
    raise exception 'Operazione riservata al super-amministratore' using errcode = '42501';
  end if;
  if p_reason is null or char_length(trim(p_reason)) = 0 then
    raise exception 'Motivazione obbligatoria';
  end if;
  update public.professionals
  set status = 'rejected', rejection_reason = left(trim(p_reason), 1000), approved_at = null, approved_by = null
  where id = p_professional_id and status = 'pending'
  returning * into result;
  if not found then
    raise exception 'Professionista inesistente o non in attesa';
  end if;
  return result;
end;
$$;

revoke all on function public.admin_approve_professional(uuid) from public;
revoke all on function public.admin_reject_professional(uuid, text) from public;
grant execute on function public.admin_approve_professional(uuid) to authenticated;
grant execute on function public.admin_reject_professional(uuid, text) to authenticated;

-- RLS
alter table public.subscription_plans enable row level security;
alter table public.subscriptions enable row level security;
alter table public.payment_events enable row level security;
alter table public.admin_audit_log enable row level security;

create policy subscription_plans_select on public.subscription_plans
  for select to anon, authenticated using (is_active);
create policy subscriptions_select_owner on public.subscriptions
  for select to authenticated using (public.owns_professional(professional_id));
create policy subscriptions_select_admin on public.subscriptions
  for select to authenticated using (public.is_super_admin());
create policy payment_events_select_admin on public.payment_events
  for select to authenticated using (public.is_super_admin());
create policy admin_audit_log_select_admin on public.admin_audit_log
  for select to authenticated using (public.is_super_admin());
-- Nessuna policy di scrittura per i client: scrivono solo trigger/RPC security definer e service_role.

revoke all on public.subscription_plans, public.subscriptions, public.payment_events,
  public.admin_audit_log from anon, authenticated;
grant select on public.subscription_plans to anon, authenticated;
grant select on public.subscriptions, public.payment_events, public.admin_audit_log to authenticated;
