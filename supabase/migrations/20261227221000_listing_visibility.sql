-- P5: visibilita pubblica condizionata a prova gratuita valida o abbonamento attivo.
-- La condizione e valutata a ogni query (now()), quindi non dipende da alcun job: se un job
-- futuro non gira, un profilo scaduto resta comunque nascosto (fail-closed).

-- 1) La prova parte solo da un'approvazione autentica --------------------------------------
-- Serve approved_by valorizzato con il super-admin: un UPDATE/INSERT diretto con status
-- 'approved' (senza approvazione autorizzata) non avvia alcuna prova e il profilo resta privato.
create or replace function public.on_professional_status_change()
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

  if new.status = 'approved'
     and new.approved_by is not null
     and exists (select 1 from public.profiles where id = new.approved_by and role = 'super_admin') then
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

-- 2) Rinnovo automatico: solo con consenso esplicito e metodo di pagamento autorizzato ------
-- Default false; la prova non si trasforma mai in addebito. Le scritture restano riservate
-- al backend (service_role): i client hanno solo SELECT sulla propria riga.
alter table public.subscriptions
  add column if not exists auto_renew boolean not null default false,
  add column if not exists auto_renew_consent_at timestamptz,
  add column if not exists payment_method_authorized_at timestamptz;

alter table public.subscriptions
  add constraint subscriptions_auto_renew_requires_consent
  check (not auto_renew or (
    auto_renew_consent_at is not null
    and payment_method_authorized_at is not null
    and provider is not null
    and provider_subscription_id is not null)),
  add constraint subscriptions_active_requires_period
  check (status <> 'active' or (
    current_period_start is not null
    and current_period_end is not null
    and current_period_end > current_period_start));

-- 3) Predicato di visibilita ----------------------------------------------------------------
create function public.is_professional_listed(p_id uuid)
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.professionals p
    join public.subscriptions s on s.professional_id = p.id
    where p.id = p_id
      and p.status = 'approved'
      and p.approved_by is not null
      and (
        (s.status = 'trialing' and s.trial_started_at <= now() and s.trial_ends_at > now())
        or (s.status in ('active', 'canceled') and s.current_period_end > now())
      )
  );
$$;
revoke all on function public.is_professional_listed(uuid) from public, anon, authenticated, service_role;
grant execute on function public.is_professional_listed(uuid) to anon, authenticated, service_role;

-- 4) Policy di lettura pubblica e di scrittura dipendenti dalla visibilita --------------------
drop policy professionals_select_public on public.professionals;
create policy professionals_select_public on public.professionals
  for select to anon, authenticated using (public.is_professional_listed(id));

drop policy professional_categories_select on public.professional_categories;
create policy professional_categories_select on public.professional_categories
  for select to anon, authenticated
  using (public.is_professional_listed(professional_id)
         or public.owns_professional(professional_id) or public.is_super_admin());

drop policy service_areas_select on public.service_areas;
create policy service_areas_select on public.service_areas
  for select to anon, authenticated
  using (public.is_professional_listed(professional_id)
         or public.owns_professional(professional_id) or public.is_super_admin());

drop policy professional_images_select on public.professional_images;
create policy professional_images_select on public.professional_images
  for select to anon, authenticated
  using (public.is_professional_listed(professional_id)
         or public.owns_professional(professional_id) or public.is_super_admin());

drop policy reviews_select_public on public.reviews;
create policy reviews_select_public on public.reviews
  for select to anon, authenticated using (public.is_professional_listed(professional_id));

drop policy reviews_insert_own on public.reviews;
create policy reviews_insert_own on public.reviews
  for insert to authenticated
  with check (author_id = (select auth.uid()) and public.is_professional_listed(professional_id));

drop policy favorites_insert_own on public.favorites;
create policy favorites_insert_own on public.favorites
  for insert to authenticated
  with check (user_id = (select auth.uid()) and public.is_professional_listed(professional_id));
