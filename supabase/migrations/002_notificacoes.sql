-- =====================================================================
--  AZOTH · notificações (chamas restauradas, ofensiva em risco, atualizações)
--  Rode DEPOIS do 001_azoth.sql, no SQL Editor do Supabase. Pode rodar de novo sem problema.
-- =====================================================================

-- ---------- preferências e dados usados pelos avisos -----------------
alter table public.profiles
  add column if not exists fuso               text not null default 'America/Sao_Paulo',
  add column if not exists notif_vidas        boolean not null default true,
  add column if not exists notif_ofensiva     boolean not null default true,
  add column if not exists notif_atualizacoes boolean not null default true,
  add column if not exists ultima_atividade   timestamptz,
  add column if not exists ofensiva_dias      integer not null default 0,
  add column if not exists chamas             integer not null default 20,
  add column if not exists chamas_em          timestamptz,
  add column if not exists aviso_ofensiva_em  timestamptz,   -- a atividade sobre a qual já avisamos
  add column if not exists aviso_vidas_dia    date;          -- dia (no fuso da pessoa) do último aviso de chamas

grant update (fuso, notif_vidas, notif_ofensiva, notif_atualizacoes) on public.profiles to authenticated;

-- o save passa a informar também a ofensiva e as chamas
create or replace function public.az_save_stats() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  vxp int := 0; vlic int := 0; vdes int := 0; vdias int := 0; vult timestamptz; vch int := 20;
begin
  begin vxp := greatest(0, least(10000000, coalesce((new.data ->> 'xp')::numeric, 0)::int)); exception when others then vxp := 0; end;
  if jsonb_typeof(new.data -> 'completed') = 'array' then vlic := jsonb_array_length(new.data -> 'completed'); end if;
  if jsonb_typeof(new.data -> 'perfectDone') = 'array' then vdes := jsonb_array_length(new.data -> 'perfectDone'); end if;
  begin vdias := greatest(0, least(100000, coalesce((new.data -> 'ofensiva' ->> 'dias')::int, 0))); exception when others then vdias := 0; end;
  begin
    if (new.data -> 'ofensiva' ->> 'ultima') is not null and (new.data -> 'ofensiva' ->> 'ultima')::bigint > 0 then
      vult := least(now(), to_timestamp((new.data -> 'ofensiva' ->> 'ultima')::bigint / 1000.0));
    end if;
  exception when others then vult := null; end;
  begin vch := greatest(0, least(99, coalesce((new.data ->> 'hearts')::int, 20))); exception when others then vch := 20; end;
  perform set_config('az.sistema', 'on', true);
  update public.profiles
     set xp = vxp, licoes = vlic, desafios = vdes,
         ofensiva_dias = vdias, ultima_atividade = coalesce(vult, ultima_atividade),
         chamas = vch, chamas_em = now()
   where id = new.user_id;
  perform set_config('az.sistema', 'off', true);
  new.updated_at := now();
  return new;
end $$;

-- campos que só o servidor muda
create or replace function public.az_proteger_perfil() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if current_setting('az.sistema', true) = 'on' or auth.uid() is null then
    new.updated_at := now(); return new;
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role = 'admin') then new.role := old.role; end if;
  if not public.az_is_mod() or new.id = auth.uid() then new.banido := old.banido; end if;
  new.xp := old.xp; new.licoes := old.licoes; new.desafios := old.desafios;
  new.ultima_atividade := old.ultima_atividade; new.ofensiva_dias := old.ofensiva_dias;
  new.chamas := old.chamas; new.chamas_em := old.chamas_em;
  new.aviso_ofensiva_em := old.aviso_ofensiva_em; new.aviso_vidas_dia := old.aviso_vidas_dia;
  if new.fuso is null or not exists (select 1 from pg_timezone_names where name = new.fuso) then new.fuso := old.fuso; end if;
  new.updated_at := now();
  return new;
end $$;

-- o perfil do próprio usuário agora inclui as preferências de aviso
drop function if exists public.az_meu_perfil();
create function public.az_meu_perfil()
returns table (id uuid, username text, nome_completo text, signo text, avatar_url text, xp int, ranking_publico boolean, role text,
               fuso text, notif_vidas boolean, notif_ofensiva boolean, notif_atualizacoes boolean)
language sql stable security definer set search_path = public as $$
  select id, username, nome_completo, signo, avatar_url, xp, ranking_publico, role, fuso, notif_vidas, notif_ofensiva, notif_atualizacoes
    from public.profiles where id = auth.uid();
$$;
grant execute on function public.az_meu_perfil() to authenticated;

-- ---------- aparelhos inscritos para receber notificações ----------
create table if not exists public.push_subscriptions (
  endpoint   text primary key,
  user_id    uuid not null references auth.users (id) on delete cascade,
  p256dh     text not null,
  auth       text not null,
  created_at timestamptz not null default now()
);
create index if not exists push_subscriptions_user_idx on public.push_subscriptions (user_id);
alter table public.push_subscriptions enable row level security;
revoke all on public.push_subscriptions from anon, authenticated;
drop policy if exists "inscricoes do dono" on public.push_subscriptions;
create policy "inscricoes do dono" on public.push_subscriptions for select to authenticated using (user_id = auth.uid());
grant select on public.push_subscriptions to authenticated;

-- o mesmo aparelho pode trocar de conta: a inscrição passa para quem está logado agora
create or replace function public.az_registrar_push(p_endpoint text, p_p256dh text, p_auth text, p_fuso text default null)
returns void language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Entre na sua conta para ativar as notificações.'; end if;
  if p_endpoint !~ '^https://' or char_length(p_endpoint) > 1000 then raise exception 'Inscrição inválida.'; end if;
  insert into public.push_subscriptions (endpoint, user_id, p256dh, auth) values (p_endpoint, auth.uid(), p_p256dh, p_auth)
  on conflict (endpoint) do update set user_id = excluded.user_id, p256dh = excluded.p256dh, auth = excluded.auth, created_at = now();
  if p_fuso is not null and exists (select 1 from pg_timezone_names where name = p_fuso) then
    perform set_config('az.sistema', 'on', true);
    update public.profiles set fuso = p_fuso where id = auth.uid();
    perform set_config('az.sistema', 'off', true);
  end if;
end $$;

create or replace function public.az_remover_push(p_endpoint text)
returns void language sql security definer set search_path = public as $$
  delete from public.push_subscriptions where endpoint = p_endpoint and user_id = auth.uid();
$$;
revoke all on function public.az_registrar_push(text, text, text, text) from public, anon;
revoke all on function public.az_remover_push(text) from public, anon;
grant execute on function public.az_registrar_push(text, text, text, text) to authenticated;
grant execute on function public.az_remover_push(text) to authenticated;

-- ---------- avisos de atualização (o administrador escreve; todos leem) ----------
create table if not exists public.avisos (
  id        bigint generated always as identity primary key,
  titulo    text not null check (char_length(titulo) between 1 and 80),
  corpo     text not null check (char_length(corpo) between 1 and 300),
  criado_em timestamptz not null default now(),
  enviado   boolean not null default false
);
alter table public.avisos enable row level security;
revoke all on public.avisos from anon, authenticated;
drop policy if exists "avisos publicos" on public.avisos;
create policy "avisos publicos" on public.avisos for select using (true);
grant select (id, titulo, corpo, criado_em) on public.avisos to anon, authenticated;

-- ---------- quem deve ser avisado agora ----------
-- Chamada pela Edge Function "notificar" (a cada 10 minutos). Marca tudo o que devolve como enviado,
-- então cada aviso sai uma vez só. Só o servidor (service_role) pode chamar.
create or replace function public.az_alvos_notificacao()
returns table (endpoint text, p256dh text, auth text, titulo text, corpo text, tag text)
language plpgsql security definer set search_path = public as $$
declare
  r record;
begin
  -- 1) OFENSIVA EM RISCO: entre 18h e 24h sem atividade, fora do horário de silêncio (22h às 8h no fuso da pessoa)
  for r in
    select p.id, p.ofensiva_dias, p.ultima_atividade from public.profiles p
     where p.notif_ofensiva and not p.banido and p.ofensiva_dias > 0
       and p.ultima_atividade between now() - interval '24 hours' and now() - interval '18 hours'
       and (p.aviso_ofensiva_em is null or p.aviso_ofensiva_em < p.ultima_atividade)
       and extract(hour from now() at time zone p.fuso) between 8 and 21
     for update skip locked
  loop
    update public.profiles set aviso_ofensiva_em = r.ultima_atividade where id = r.id;
    return query select s.endpoint, s.p256dh, s.auth,
      ('🔥 Sua ofensiva de ' || r.ofensiva_dias || case when r.ofensiva_dias = 1 then ' dia' else ' dias' end || ' está em risco!')::text,
      'Faça uma atividade no Azoth nas próximas horas para manter a chama acesa.'::text,
      'ofensiva'::text
      from public.push_subscriptions s where s.user_id = r.id;
  end loop;

  -- 2) CHAMAS RESTAURADAS: às 8h (no fuso da pessoa), se o último save foi de ontem com chamas gastas
  for r in
    select p.id from public.profiles p
     where p.notif_vidas and not p.banido and p.chamas < 20
       and p.chamas_em is not null and (p.chamas_em at time zone p.fuso)::date < (now() at time zone p.fuso)::date
       and extract(hour from now() at time zone p.fuso) between 8 and 11
       and (p.aviso_vidas_dia is null or p.aviso_vidas_dia < (now() at time zone p.fuso)::date)
     for update skip locked
  loop
    update public.profiles set aviso_vidas_dia = (now() at time zone fuso)::date where id = r.id;
    return query select s.endpoint, s.p256dh, s.auth,
      '✨ Suas 20 chamas foram restauradas!'::text,
      'Elas voltaram à meia-noite. Que tal continuar sua trilha no Azoth?'::text,
      'chamas'::text
      from public.push_subscriptions s where s.user_id = r.id;
  end loop;

  -- 3) ATUALIZAÇÕES: avisos novos escritos pelo administrador
  for r in select a.id, a.titulo, a.corpo from public.avisos a where not a.enviado order by a.id for update skip locked loop
    update public.avisos set enviado = true where id = r.id;
    return query select s.endpoint, s.p256dh, s.auth, r.titulo, r.corpo, ('aviso-' || r.id)::text
      from public.push_subscriptions s join public.profiles p on p.id = s.user_id
     where p.notif_atualizacoes and not p.banido;
  end loop;
end $$;

-- a Edge Function apaga inscrições que o navegador já cancelou
create or replace function public.az_push_expirado(p_endpoint text)
returns void language sql security definer set search_path = public as $$
  delete from public.push_subscriptions where endpoint = p_endpoint;
$$;

revoke all on function public.az_alvos_notificacao() from public, anon, authenticated;
revoke all on function public.az_push_expirado(text) from public, anon, authenticated;
grant execute on function public.az_alvos_notificacao() to service_role;
grant execute on function public.az_push_expirado(text) to service_role;

-- ---------- chave PÚBLICA das notificações (pode ficar no código; a privada fica só nos Secrets) ----------
create table if not exists public.az_config (chave text primary key, valor text not null);
alter table public.az_config enable row level security;
revoke all on public.az_config from anon, authenticated;
drop policy if exists "config publica" on public.az_config;
create policy "config publica" on public.az_config for select using (chave like 'publica_%');
grant select on public.az_config to anon, authenticated;
insert into public.az_config (chave, valor) values ('publica_vapid', 'BJj-31C2C5rpRJqGGxW8I1DqvfX60cWsBTCMLXEt-8kLfH0-yIaUM3gzsmispb8mM_QHsYcrcbGuSj0m8nYNgCQ')
  on conflict (chave) do update set valor = excluded.valor;
