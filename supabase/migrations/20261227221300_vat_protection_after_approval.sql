-- 13) P.IVA di un profilo approvato: non cancellabile, modificabile solo con nuova moderazione ----------
-- Trigger su professional_private (vale per ogni chiamata API, anche dirette). Per i profili:
--  * sospesi: nessuna modifica (come per le altre tabelle del profilo);
--  * approvati: DELETE vietata; svuotare o rendere non valida la P.IVA vietato; una modifica valida
--    riporta il profilo a 'pending' (approved_at/approved_by azzerati) e richiede una nuova approvazione
--    del super-admin (migration 12 compresa), mai un'auto-approvazione;
--  * pending/rejected: libere (la validita e imposta all'approvazione dalla migration 12).
-- Il chiamante API si riconosce da current_setting('role') (invariato nelle funzioni definer); le sessioni DB
-- admin (role = none) e il super-admin non sono soggetti al trigger. Il super-admin non ha policy di scrittura
-- su professional_private: opera solo tramite admin_correct_professional_vat (motivazione + audit).
-- L'audit non contiene mai la P.IVA, nemmeno in forma di hash.
create function public.guard_professional_private_changes()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
declare
  pid uuid := coalesce(new.professional_id, old.professional_id);
  st public.professional_status;
  old_vat text;
  new_vat text;
begin
  if current_setting('role', true) not in ('anon', 'authenticated', 'service_role')
     or public.is_super_admin() then
    return coalesce(new, old);
  end if;

  if tg_op = 'UPDATE' and new.professional_id <> old.professional_id then
    raise exception 'professional_id non modificabile';
  end if;

  select status into st from public.professionals where id = pid;
  if st = 'suspended' then
    raise exception 'Profilo sospeso: modifiche non consentite';
  end if;
  if st is distinct from 'approved' then
    return coalesce(new, old);
  end if;

  if tg_op = 'DELETE' then
    raise exception 'La partita IVA di un profilo approvato non e cancellabile'
      using errcode = '23514';
  end if;

  old_vat := case when tg_op = 'UPDATE' then old.vat_number end;
  new_vat := new.vat_number;
  if new_vat is not distinct from old_vat then
    return new;
  end if;
  if tg_op = 'INSERT' and new_vat is null then
    return new;
  end if;
  if new_vat is null or new_vat !~ '^(IT)?[0-9]{11}$' then
    raise exception 'La partita IVA di un profilo approvato non puo essere svuotata o non valida'
      using errcode = '23514';
  end if;

  update public.professionals
  set status = 'pending', approved_at = null, approved_by = null,
      rejection_reason = null, submitted_at = now()
  where id = pid;
  perform public.write_audit(
    'professional_vat_changed', 'professional', pid::text,
    jsonb_build_object('previous_present', old_vat is not null, 'status_before', 'approved', 'status_after', 'pending')
  );
  return new;
end;
$$;
revoke all on function public.guard_professional_private_changes()
  from public, anon, authenticated, service_role;

create trigger professional_private_guard
  before insert or update or delete on public.professional_private
  for each row execute function public.guard_professional_private_changes();

-- Procedura amministrativa: correzione della P.IVA da parte del super-admin, con motivazione e audit.
-- Non cambia lo stato (e gia un'azione autorizzata dell'amministratore) e non registra la P.IVA.
create function public.admin_correct_professional_vat(p_professional_id uuid, p_vat text, p_reason text)
returns void
language plpgsql security definer
set search_path = ''
as $$
begin
  if not public.is_super_admin() then
    raise exception 'Operazione riservata al super-amministratore' using errcode = '42501';
  end if;
  if p_reason is null or char_length(trim(p_reason)) = 0 then
    raise exception 'Motivazione obbligatoria';
  end if;
  if p_vat is null or p_vat !~ '^(IT)?[0-9]{11}$' then
    raise exception 'Partita IVA non valida' using errcode = '23514';
  end if;
  if not exists (select 1 from public.professionals where id = p_professional_id) then
    raise exception 'Professionista inesistente';
  end if;
  insert into public.professional_private (professional_id, vat_number)
  values (p_professional_id, p_vat)
  on conflict (professional_id) do update set vat_number = excluded.vat_number, updated_at = now();
  perform public.write_audit(
    'admin_professional_vat_corrected', 'professional', p_professional_id::text,
    jsonb_build_object('reason', left(trim(p_reason), 500))
  );
end;
$$;
revoke all on function public.admin_correct_professional_vat(uuid, text, text)
  from public, anon, authenticated, service_role;
grant execute on function public.admin_correct_professional_vat(uuid, text, text) to authenticated;
