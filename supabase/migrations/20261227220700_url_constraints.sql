-- P2: solo URL http/https con host valido per professionals.website e profiles.avatar_url.
-- Rifiuta javascript:, data:, ftp:, URL relativi, userinfo (utente@host), IP e localhost.
-- Se esistessero righe non valide la migration fallisce senza modificare o eliminare dati.

alter table public.professionals
  add constraint professionals_website_http_check
  check (website is null or website ~*
    '^https?://([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+([a-z]{2,63}|xn--[a-z0-9-]{1,59})(:[0-9]{1,5})?([/?#][^[:space:][:cntrl:]]*)?$')
  not valid;
alter table public.professionals validate constraint professionals_website_http_check;

alter table public.profiles
  add constraint profiles_avatar_url_http_check
  check (avatar_url is null or (char_length(avatar_url) <= 2048 and avatar_url ~*
    '^https?://([a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?\.)+([a-z]{2,63}|xn--[a-z0-9-]{1,59})(:[0-9]{1,5})?([/?#][^[:space:][:cntrl:]]*)?$'))
  not valid;
alter table public.profiles validate constraint profiles_avatar_url_http_check;
