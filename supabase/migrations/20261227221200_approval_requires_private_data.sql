-- 12) Approvazione: servono P.IVA e telefono -------------------------------------------------
-- Un profilo non puo passare ad 'approved' (admin_approve_professional, admin_reinstate_professional
-- o UPDATE diretto del super-admin) se manca la P.IVA in professional_private o il telefono in
-- professionals. Il controllo e un trigger: vale per ogni chiamata API, non solo per l'interfaccia.
-- Il chiamante API si riconosce da current_setting('role') (invariato dentro le funzioni definer,
-- a differenza di current_user); le sessioni DB admin (role = 'none') restano esenti, come per la
-- ri-moderazione. Migration additiva: non modifica le funzioni esistenti.
create function public.require_private_data_on_approval()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
declare
  vat text;
begin
  if current_setting('role', true) not in ('anon', 'authenticated', 'service_role') then
    return new;
  end if;
  if new.status = 'approved' and old.status is distinct from 'approved' then
    select p.vat_number into vat
    from public.professional_private p where p.professional_id = new.id;
    if vat is null or vat !~ '^(IT)?[0-9]{11}$' then
      raise exception 'Approvazione non consentita: partita IVA mancante o non valida'
        using errcode = '23514';
    end if;
    if new.phone is null or char_length(trim(new.phone)) = 0 then
      raise exception 'Approvazione non consentita: telefono mancante'
        using errcode = '23514';
    end if;
  end if;
  return new;
end;
$$;
revoke all on function public.require_private_data_on_approval()
  from public, anon, authenticated, service_role;

create trigger professionals_require_private_data
  before update of status on public.professionals
  for each row execute function public.require_private_data_on_approval();
