alter table public.zhti_players
  add column if not exists contacts jsonb not null default '{}'::jsonb;

alter table public.zhti_players
  add constraint zhti_players_contacts_object
  check (jsonb_typeof(contacts) = 'object');

create or replace function public.zhti_update_profile(
  p_token text,
  p_callsign text,
  p_contacts jsonb
) returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_account_id uuid;
  v_player public.zhti_players%rowtype;
  v_callsign text := btrim(coalesce(p_callsign, ''));
  v_contacts jsonb := coalesce(p_contacts, '{}'::jsonb);
begin
  if coalesce(length(p_token), 0) < 32 then
    raise exception 'Сессия не найдена. Войди в аккаунт заново.';
  end if;
  if length(v_callsign) > 32 then
    raise exception 'Позывной должен быть не длиннее 32 символов.';
  end if;
  if jsonb_typeof(v_contacts) <> 'object' then
    raise exception 'Контакты должны быть объектом.';
  end if;
  if length(coalesce(v_contacts->>'phone','')) > 40
     or length(coalesce(v_contacts->>'telegram','')) > 100
     or length(coalesce(v_contacts->>'vk','')) > 100
     or length(coalesce(v_contacts->>'max','')) > 100
     or length(coalesce(v_contacts->>'other','')) > 200 then
    raise exception 'Один из способов связи слишком длинный.';
  end if;

  select s.account_id into v_account_id
  from private.zhti_account_sessions s
  where s.token_hash = encode(extensions.digest(p_token, 'sha256'), 'hex')
    and (s.expires_at is null or s.expires_at > now())
  order by s.created_at desc
  limit 1;

  if v_account_id is null then
    raise exception 'Сессия истекла. Войди в аккаунт заново.';
  end if;

  update public.zhti_players
  set callsign = v_callsign, contacts = v_contacts
  where account_id = v_account_id
  returning * into v_player;

  if v_player.id is null then
    raise exception 'Игрок для этого аккаунта не найден.';
  end if;

  return jsonb_build_object(
    'id', v_player.id, 'name', v_player.name,
    'callsign', v_player.callsign, 'contacts', v_player.contacts
  );
end
$function$;

revoke all on function public.zhti_update_profile(text,text,jsonb) from public;
grant execute on function public.zhti_update_profile(text,text,jsonb) to anon, authenticated;