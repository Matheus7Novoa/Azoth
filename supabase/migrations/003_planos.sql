-- =====================================================================
--  AZOTH · planos de assinatura (Viajante, Iniciado, Adepto, Magister)
--  Rode DEPOIS do 002_notificacoes.sql. Pode rodar de novo sem problema.
--  Enquanto o pagamento não existe, o plano de cada conta é definido pelo administrador:
--    update public.profiles set plano = 'adepto' where username = 'fulano';
--    (com validade: , plano_ate = now() + interval '30 days')
-- =====================================================================

alter table public.profiles
  add column if not exists plano     text not null default 'viajante',
  add column if not exists plano_ate timestamptz;          -- vazio = sem data para acabar
alter table public.profiles drop constraint if exists profiles_plano_check;
alter table public.profiles add constraint profiles_plano_check check (plano in ('viajante', 'iniciado', 'adepto', 'magister'));

-- plano em vigor (se a validade passou, volta a ser Viajante)
create or replace function public.az_plano_de(p_id uuid) returns text
language sql stable security definer set search_path = public as $$
  select case when p.plano_ate is not null and p.plano_ate < now() then 'viajante' else p.plano end
    from public.profiles p where p.id = p_id;
$$;

-- só o administrador (ou o próprio servidor) muda o plano
create or replace function public.az_proteger_perfil() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if current_setting('az.sistema', true) = 'on' or auth.uid() is null then
    new.updated_at := now(); return new;
  end if;
  if not exists (select 1 from public.profiles where id = auth.uid() and role = 'admin') then
    new.role := old.role; new.plano := old.plano; new.plano_ate := old.plano_ate;
  end if;
  if not public.az_is_mod() or new.id = auth.uid() then new.banido := old.banido; end if;
  new.xp := old.xp; new.licoes := old.licoes; new.desafios := old.desafios;
  new.ultima_atividade := old.ultima_atividade; new.ofensiva_dias := old.ofensiva_dias;
  new.chamas := old.chamas; new.chamas_em := old.chamas_em;
  new.aviso_ofensiva_em := old.aviso_ofensiva_em; new.aviso_vidas_dia := old.aviso_vidas_dia;
  if new.fuso is null or not exists (select 1 from pg_timezone_names where name = new.fuso) then new.fuso := old.fuso; end if;
  new.updated_at := now();
  return new;
end $$;

-- o app lê o plano junto com o perfil
drop function if exists public.az_meu_perfil();
create function public.az_meu_perfil()
returns table (id uuid, username text, nome_completo text, signo text, avatar_url text, xp int, ranking_publico boolean, role text,
               fuso text, notif_vidas boolean, notif_ofensiva boolean, notif_atualizacoes boolean, plano text, plano_ate timestamptz)
language sql stable security definer set search_path = public as $$
  select p.id, p.username, p.nome_completo, p.signo, p.avatar_url, p.xp, p.ranking_publico, p.role, p.fuso,
         p.notif_vidas, p.notif_ofensiva, p.notif_atualizacoes, public.az_plano_de(p.id), p.plano_ate
    from public.profiles p where p.id = auth.uid();
$$;
grant execute on function public.az_meu_perfil() to authenticated;

-- certificado só a partir do plano Adepto (o servidor confere, não dá para burlar pelo app)
create or replace function public.az_emitir_certificado(p_disciplina text, p_titulo text, p_nome text)
returns table (codigo text, emitido_em timestamptz, nome_completo text, titulo text)
language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  nome text := regexp_replace(btrim(coalesce(p_nome, '')), '\s+', ' ', 'g');
  cod text;
  s jsonb;
  existente public.certificates;
begin
  if uid is null then raise exception 'Entre na sua conta para emitir o certificado.'; end if;
  if public.az_plano_de(uid) not in ('adepto', 'magister') then raise exception 'Os certificados fazem parte do plano Adepto em diante.'; end if;
  if nome !~ '^[[:alpha:]''.-]+( [[:alpha:]''.-]+)+$' or char_length(nome) > 120 then
    raise exception 'Informe nome e sobrenome, só com letras.';
  end if;
  if p_disciplina !~ '^[a-z_]{2,30}$' then raise exception 'Disciplina inválida.'; end if;
  select data into s from public.saves where user_id = uid;
  if s is null or not (coalesce(s -> 'perfectDone', '[]'::jsonb) ? (case when p_disciplina = 'tarot' then 'perf-all' else p_disciplina || '-perf-all' end)) then
    raise exception 'A avaliação final de % ainda não consta no seu progresso salvo.', p_disciplina;
  end if;

  select * into existente from public.certificates c where c.user_id = uid and c.disciplina = p_disciplina;
  if found then
    update public.certificates c set nome_completo = nome where c.id = existente.id and c.nome_completo <> nome;
    return query select existente.codigo, existente.emitido_em, nome, existente.titulo;
    return;
  end if;
  loop
    cod := 'AZ-' || upper(left(p_disciplina, 3)) || '-' || upper(substr(md5(gen_random_uuid()::text), 1, 4) || '-' || substr(md5(gen_random_uuid()::text), 1, 4));
    exit when not exists (select 1 from public.certificates where certificates.codigo = cod);
  end loop;
  insert into public.certificates (codigo, user_id, disciplina, titulo, nome_completo)
  values (cod, uid, p_disciplina, left(coalesce(nullif(btrim(p_titulo), ''), p_disciplina), 80), nome);
  update public.profiles set nome_completo = nome where id = uid;
  return query select c.codigo, c.emitido_em, c.nome_completo, c.titulo from public.certificates c where c.codigo = cod;
end $$;
revoke all on function public.az_emitir_certificado(text, text, text) from public, anon;
grant execute on function public.az_emitir_certificado(text, text, text) to authenticated;

-- aviso de chamas: cada plano tem o seu máximo (Adepto e Magister não têm limite, então não recebem)
create or replace function public.az_alvos_notificacao()
returns table (endpoint text, p256dh text, auth text, titulo text, corpo text, tag text)
language plpgsql security definer set search_path = public as $$
declare
  r record;
begin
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

  for r in
    select p.id, case public.az_plano_de(p.id) when 'iniciado' then 50 else 20 end as maximo from public.profiles p
     where p.notif_vidas and not p.banido
       and public.az_plano_de(p.id) in ('viajante', 'iniciado')
       and p.chamas < case public.az_plano_de(p.id) when 'iniciado' then 50 else 20 end
       and p.chamas_em is not null and (p.chamas_em at time zone p.fuso)::date < (now() at time zone p.fuso)::date
       and extract(hour from now() at time zone p.fuso) between 8 and 11
       and (p.aviso_vidas_dia is null or p.aviso_vidas_dia < (now() at time zone p.fuso)::date)
     for update skip locked
  loop
    update public.profiles set aviso_vidas_dia = (now() at time zone fuso)::date where id = r.id;
    return query select s.endpoint, s.p256dh, s.auth,
      ('✨ Suas ' || r.maximo || ' chamas foram restauradas!')::text,
      'Elas voltaram à meia-noite. Que tal continuar sua trilha no Azoth?'::text,
      'chamas'::text
      from public.push_subscriptions s where s.user_id = r.id;
  end loop;

  for r in select a.id, a.titulo, a.corpo from public.avisos a where not a.enviado order by a.id for update skip locked loop
    update public.avisos set enviado = true where id = r.id;
    return query select s.endpoint, s.p256dh, s.auth, r.titulo, r.corpo, ('aviso-' || r.id)::text
      from public.push_subscriptions s join public.profiles p on p.id = s.user_id
     where p.notif_atualizacoes and not p.banido;
  end loop;
end $$;
revoke all on function public.az_alvos_notificacao() from public, anon, authenticated;
grant execute on function public.az_alvos_notificacao() to service_role;
