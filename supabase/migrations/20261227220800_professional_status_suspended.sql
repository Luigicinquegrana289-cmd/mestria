-- P4 (parte 1): nuovo stato 'suspended'. Isolato in un file dedicato perche un nuovo valore
-- di enum non puo essere usato nella stessa transazione in cui viene creato.
alter type public.professional_status add value if not exists 'suspended';
