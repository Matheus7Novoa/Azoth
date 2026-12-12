-- =====================================================================
--  AZOTH · acesso de ADMINISTRADOR
--  Rode DEPOIS do 003_planos.sql. Pode rodar de novo sem problema.
--
--  Quem é administrador só pode ser decidido AQUI, no SQL Editor do Supabase
--  (pelo app ninguém se promove nem promove outra pessoa, nem mesmo outro admin):
--
--    update public.profiles set role = 'admin'  where id = (select id from auth.users where email = 'seu@email.com');
--    update public.profiles set role = 'membro' where id = (select id from auth.users where email = 'ex-admin@email.com');
--
--  O administrador:
--    · tem acesso a tudo no app (todas as matérias, lições, cartas, grimórios, tiragens, certificados),
--      como se tivesse o plano Magister, mesmo com áreas desligadas ou em manutenção;
--    · liga e desliga as funcionalidades do app para todos (tabela az_funcoes);
--    · vê usuários, progresso, fórum, denúncias, certificados e avisos pelo painel "Administração";
--    · muda plano, papel (membro/moderador) e suspensão das contas comuns;
--    · tudo o que ele faz fica registrado em az_admin_log.
-- =====================================================================

-- ---------- quem é admin ----------
create or replace function public.az_is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role = 'admin' and not banido);
$$;
grant execute on function public.az_is_admin() to anon, authenticated;

-- admin conta como Magister em todo o servidor (certificados, limites de chamas…)
create or replace function public.az_plano_de(p_id uuid) returns text
language sql stable security definer set search_path = public as $$
  select case when p.role = 'admin' then 'magister'
              when p.plano_ate is not null and p.plano_ate < now() then 'viajante'
              else p.plano end
    from public.profiles p where p.id = p_id;
$$;

-- ---------- proteção do perfil (versão final, junta as regras do 001, 002 e 003) ----------
create or replace function public.az_proteger_perfil() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  eu_admin boolean := exists (select 1 from public.profiles where id = auth.uid() and role = 'admin' and not banido);
begin
  -- gatilhos internos e o dono do projeto (SQL Editor / service role, sem usuário logado) mudam tudo
  if current_setting('az.sistema', true) = 'on' or auth.uid() is null then
    new.updated_at := now(); return new;
  end if;
  if not eu_admin then
    new.role := old.role; new.plano := old.plano; new.plano_ate := old.plano_ate;
  end if;
  -- ninguém vira admin nem deixa de ser admin pelo app: só pelo SQL Editor
  if (new.role = 'admin') <> (old.role = 'admin') then new.role := old.role; end if;
  -- a conta de um admin só é alterada por ele mesmo (dados pessoais) ou pelo SQL Editor
  if old.role = 'admin' and new.id <> auth.uid() then
    new.role := old.role; new.plano := old.plano; new.plano_ate := old.plano_ate; new.banido := old.banido;
    new.username := old.username; new.nome_completo := old.nome_completo; new.avatar_url := old.avatar_url; new.signo := old.signo;
  end if;
  -- moderador e admin suspendem; ninguém muda a própria suspensão
  if not public.az_is_mod() or new.id = auth.uid() then new.banido := old.banido; end if;
  new.xp := old.xp; new.licoes := old.licoes; new.desafios := old.desafios;
  new.ultima_atividade := old.ultima_atividade; new.ofensiva_dias := old.ofensiva_dias;
  new.chamas := old.chamas; new.chamas_em := old.chamas_em;
  new.aviso_ofensiva_em := old.aviso_ofensiva_em; new.aviso_vidas_dia := old.aviso_vidas_dia;
  if new.fuso is null or not exists (select 1 from pg_timezone_names where name = new.fuso) then new.fuso := old.fuso; end if;
  new.updated_at := now();
  return new;
end $$;

-- ---------- funcionalidades que o admin liga e desliga ----------
create table if not exists public.az_funcoes (
  chave          text primary key check (chave ~ '^[a-z_]+(:[a-z_]+)?$' and char_length(chave) <= 40),
  ligado         boolean not null,
  atualizado_em  timestamptz not null default now(),
  atualizado_por uuid references public.profiles (id) on delete set null
);
alter table public.az_funcoes enable row level security;
revoke all on public.az_funcoes from anon, authenticated;
drop policy if exists "funcoes publicas" on public.az_funcoes;
create policy "funcoes publicas" on public.az_funcoes for select using (true);
grant select (chave, ligado, atualizado_em) on public.az_funcoes to anon, authenticated;

insert into public.az_funcoes (chave, ligado) values
  ('materia:tarot', true), ('materia:cabala', true), ('materia:astrologia', true),
  ('materia:historia_magia', false), ('materia:filosofia', false), ('materia:simbolismo', false), ('materia:mitologia', false),
  ('materia:psicologia_junguiana', false), ('materia:hermetismo', false), ('materia:thelema', false), ('materia:golden_dawn', false),
  ('materia:wicca', false), ('materia:xamanismo', false), ('materia:runas', false), ('materia:numerologia', false),
  ('materia:alquimia', false), ('materia:herbologia', false), ('materia:magia_planetaria', false), ('materia:angelologia', false),
  ('materia:demonologia', false), ('materia:magia', false), ('materia:rituais', false),
  ('forum', true), ('ranking', true), ('certificados', true), ('tiragens', true), ('grimorios', true),
  ('desafios', true), ('cartas', true), ('planos', true), ('cadastro', true), ('manutencao', false),
  -- baralhos de Tarot: Thoth, Visconti-Sforza e Grand Etteilla ficam fechados até o conteúdo ficar pronto
  ('baralho:rws', true), ('baralho:marselha', true), ('baralho:sola', true),
  ('baralho:thoth', false), ('baralho:visconti', false), ('baralho:etteilla', false)
on conflict (chave) do nothing;

create or replace function public.az_funcao(p_chave text) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select ligado from public.az_funcoes where chave = p_chave), p_chave <> 'manutencao');
$$;
grant execute on function public.az_funcao(text) to anon, authenticated;

-- ---------- registro de tudo o que o admin faz ----------
create table if not exists public.az_admin_log (
  id        bigint generated always as identity primary key,
  admin_id  uuid references public.profiles (id) on delete set null,
  acao      text not null,
  alvo      text,
  detalhe   jsonb,
  criado_em timestamptz not null default now()
);
alter table public.az_admin_log enable row level security;
revoke all on public.az_admin_log from anon, authenticated;

create or replace function public.az_admin_exigir() returns uuid
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.az_is_admin() then raise exception 'Acesso restrito ao administrador.'; end if;
  return auth.uid();
end $$;

create or replace function public.az_admin_registrar(p_acao text, p_alvo text, p_detalhe jsonb) returns void
language sql security definer set search_path = public as $$
  insert into public.az_admin_log (admin_id, acao, alvo, detalhe) values (auth.uid(), p_acao, p_alvo, p_detalhe);
$$;
revoke all on function public.az_admin_exigir() from public, anon, authenticated;
revoke all on function public.az_admin_registrar(text, text, jsonb) from public, anon, authenticated;

-- ---------- o servidor respeita as funcionalidades desligadas ----------
-- novos cadastros pausados
create or replace function public.az_novo_usuario() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  base text := lower(regexp_replace(coalesce(new.raw_user_meta_data ->> 'username', split_part(coalesce(new.email, ''), '@', 1), ''), '[^a-zA-Z0-9_]', '', 'g'));
  nome text;
begin
  if not public.az_funcao('cadastro') then raise exception 'AZ_CADASTRO_PAUSADO'; end if;
  if char_length(base) < 3 then base := 'iniciado'; end if;
  base := left(base, 18);
  nome := base;
  while exists (select 1 from public.profiles where username = nome) loop
    nome := base || (floor(random() * 9000) + 1000)::int;
  end loop;
  insert into public.profiles (id, username, nome_completo)
  values (new.id, nome, nullif(new.raw_user_meta_data ->> 'full_name', ''))
  on conflict (id) do nothing;
  return new;
end $$;

-- fórum desligado ou em manutenção: só o admin publica
drop policy if exists "criar post" on public.forum_posts;
create policy "criar post" on public.forum_posts for insert to authenticated
  with check (public.az_ativo() and (public.az_is_admin() or (public.az_funcao('forum') and not public.az_funcao('manutencao'))));
drop policy if exists "criar comentario" on public.forum_comments;
create policy "criar comentario" on public.forum_comments for insert to authenticated
  with check (public.az_ativo() and (public.az_is_admin() or (public.az_funcao('forum') and not public.az_funcao('manutencao')))
              and exists (select 1 from public.forum_posts p where p.id = post_id and not p.removido));

-- certificados desligados: ninguém emite (o admin sim); o admin não precisa de plano nem de avaliação
create or replace function public.az_emitir_certificado(p_disciplina text, p_titulo text, p_nome text)
returns table (codigo text, emitido_em timestamptz, nome_completo text, titulo text)
language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  adm boolean := public.az_is_admin();
  nome text := regexp_replace(btrim(coalesce(p_nome, '')), '\s+', ' ', 'g');
  cod text;
  s jsonb;
  existente public.certificates;
begin
  if uid is null then raise exception 'Entre na sua conta para emitir o certificado.'; end if;
  if not adm and not public.az_funcao('certificados') then raise exception 'A emissão de certificados está desativada no momento.'; end if;
  if not adm and public.az_plano_de(uid) not in ('adepto', 'magister') then raise exception 'Os certificados fazem parte do plano Adepto em diante.'; end if;
  if nome !~ '^[[:alpha:]''.-]+( [[:alpha:]''.-]+)+$' or char_length(nome) > 120 then
    raise exception 'Informe nome e sobrenome, só com letras.';
  end if;
  if p_disciplina !~ '^[a-z_]{2,30}$' then raise exception 'Disciplina inválida.'; end if;
  select data into s from public.saves where user_id = uid;
  if not adm and (s is null or not (coalesce(s -> 'perfectDone', '[]'::jsonb) ? (case when p_disciplina = 'tarot' then 'perf-all' else p_disciplina || '-perf-all' end))) then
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

-- ranking desligado: a lista fica vazia para quem não é admin
create or replace function public.az_ranking(limite int default 50)
returns table (posicao bigint, username text, avatar_url text, xp int, licoes int, desafios int, eu boolean)
language sql stable security definer set search_path = public as $$
  select row_number() over (order by p.xp desc, p.created_at) as posicao,
         p.username, p.avatar_url, p.xp, p.licoes, p.desafios, (p.id = auth.uid()) as eu
    from public.profiles p
   where p.ranking_publico and not p.banido and p.xp > 0
     and (public.az_funcao('ranking') or public.az_is_admin())
   order by p.xp desc, p.created_at
   limit greatest(1, least(limite, 200));
$$;

-- =====================================================================
--  PAINEL DO ADMINISTRADOR (todas conferem az_is_admin no servidor)
-- =====================================================================

-- visão geral
create or replace function public.az_admin_resumo() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.az_admin_exigir();
  return jsonb_build_object(
    'usuarios',        (select count(*) from public.profiles),
    'ativos_hoje',     (select count(*) from public.profiles where ultima_atividade > now() - interval '24 hours'),
    'ativos_semana',   (select count(*) from public.profiles where ultima_atividade > now() - interval '7 days'),
    'novos_semana',    (select count(*) from public.profiles where created_at > now() - interval '7 days'),
    'suspensos',       (select count(*) from public.profiles where banido),
    'admins',          (select count(*) from public.profiles where role = 'admin'),
    'moderadores',     (select count(*) from public.profiles where role = 'moderador'),
    'por_plano',       (select coalesce(jsonb_object_agg(pl, n), '{}'::jsonb) from (select public.az_plano_de(id) pl, count(*) n from public.profiles group by 1) x),
    'posts',           (select count(*) from public.forum_posts where not removido),
    'comentarios',     (select count(*) from public.forum_comments where not removido),
    'denuncias_abertas', (select count(*) from public.forum_reports where not resolvido),
    'certificados',    (select count(*) from public.certificates where not revogado),
    'push',            (select count(distinct user_id) from public.push_subscriptions),
    'xp_total',        (select coalesce(sum(xp), 0) from public.profiles),
    'licoes_total',    (select coalesce(sum(licoes), 0) from public.profiles)
  );
end $$;

-- lista de contas (com e-mail e último acesso)
create or replace function public.az_admin_usuarios(p_busca text default '', p_limite int default 50, p_offset int default 0)
returns table (id uuid, username text, email text, nome_completo text, role text, plano text, plano_efetivo text, plano_ate timestamptz,
               banido boolean, xp int, licoes int, desafios int, ofensiva_dias int, ultima_atividade timestamptz,
               ultimo_login timestamptz, created_at timestamptz, total bigint)
language plpgsql stable security definer set search_path = public as $$
declare q text := '%' || lower(btrim(coalesce(p_busca, ''))) || '%';
begin
  perform public.az_admin_exigir();
  return query
    select p.id, p.username, u.email::text, p.nome_completo, p.role, p.plano, public.az_plano_de(p.id), p.plano_ate,
           p.banido, p.xp, p.licoes, p.desafios, p.ofensiva_dias, p.ultima_atividade, u.last_sign_in_at, p.created_at,
           count(*) over ()
      from public.profiles p join auth.users u on u.id = p.id
     where lower(coalesce(p.username, '')) like q or lower(coalesce(u.email, '')) like q or lower(coalesce(p.nome_completo, '')) like q
     order by p.created_at desc
     limit greatest(1, least(p_limite, 200)) offset greatest(0, p_offset);
end $$;

-- tudo sobre uma conta: perfil, progresso salvo, certificados, fórum
create or replace function public.az_admin_usuario(p_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare r jsonb;
begin
  perform public.az_admin_exigir();
  select jsonb_build_object(
    'perfil', to_jsonb(p) - 'aviso_ofensiva_em' - 'aviso_vidas_dia' || jsonb_build_object('plano_efetivo', public.az_plano_de(p.id)),
    'email', u.email, 'ultimo_login', u.last_sign_in_at, 'confirmado', u.email_confirmed_at is not null,
    'provedor', u.raw_app_meta_data ->> 'provider',
    'save', (select s.data from public.saves s where s.user_id = p.id),
    'save_em', (select s.updated_at from public.saves s where s.user_id = p.id),
    'certificados', (select coalesce(jsonb_agg(jsonb_build_object('codigo', c.codigo, 'titulo', c.titulo, 'emitido_em', c.emitido_em, 'revogado', c.revogado) order by c.emitido_em), '[]'::jsonb) from public.certificates c where c.user_id = p.id),
    'posts', (select count(*) from public.forum_posts f where f.author_id = p.id),
    'comentarios', (select count(*) from public.forum_comments f where f.author_id = p.id),
    'denuncias_recebidas', (select count(*) from public.forum_reports fr left join public.forum_posts fp on fp.id = fr.post_id left join public.forum_comments fc on fc.id = fr.comment_id where fp.author_id = p.id or fc.author_id = p.id),
    'aparelhos_push', (select count(*) from public.push_subscriptions ps where ps.user_id = p.id)
  ) into r
  from public.profiles p join auth.users u on u.id = p.id where p.id = p_id;
  if r is null then raise exception 'Conta não encontrada.'; end if;
  perform public.az_admin_registrar('ver_conta', p_id::text, null);
  return r;
end $$;

-- muda plano, validade, papel (membro/moderador) e suspensão de uma conta comum
create or replace function public.az_admin_definir(p_id uuid, p_campos jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare alvo public.profiles;
begin
  perform public.az_admin_exigir();
  select * into alvo from public.profiles where id = p_id;
  if not found then raise exception 'Conta não encontrada.'; end if;
  if alvo.role = 'admin' then raise exception 'Contas de administrador só são alteradas pelo SQL Editor do Supabase.'; end if;
  if p_campos ? 'role' and p_campos ->> 'role' not in ('membro', 'moderador') then raise exception 'Papel inválido (use membro ou moderador).'; end if;
  if p_campos ? 'plano' and p_campos ->> 'plano' not in ('viajante', 'iniciado', 'adepto', 'magister') then raise exception 'Plano inválido.'; end if;
  update public.profiles set
    plano     = case when p_campos ? 'plano' then p_campos ->> 'plano' else plano end,
    plano_ate = case when p_campos ? 'plano_ate' then nullif(p_campos ->> 'plano_ate', '')::timestamptz else plano_ate end,
    role      = case when p_campos ? 'role' then p_campos ->> 'role' else role end,
    banido    = case when p_campos ? 'banido' then (p_campos ->> 'banido')::boolean else banido end
  where id = p_id;
  perform public.az_admin_registrar('alterar_conta', coalesce(alvo.username, p_id::text), p_campos);
end $$;

-- liga/desliga uma funcionalidade
create or replace function public.az_admin_funcao(p_chave text, p_ligado boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.az_admin_exigir();
  insert into public.az_funcoes (chave, ligado, atualizado_em, atualizado_por) values (p_chave, p_ligado, now(), auth.uid())
  on conflict (chave) do update set ligado = excluded.ligado, atualizado_em = now(), atualizado_por = auth.uid();
  perform public.az_admin_registrar(case when p_ligado then 'ligar' else 'desligar' end, p_chave, null);
end $$;

-- fórum: postagens (inclusive as ocultas) e denúncias
create or replace function public.az_admin_posts(p_limite int default 60)
returns table (id bigint, titulo text, texto text, autor text, created_at timestamptz, score int, n_comentarios int, removido boolean, denuncias bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.az_admin_exigir();
  return query
    select f.id, f.titulo, left(f.texto, 400), pr.username, f.created_at, f.score, f.n_comentarios, f.removido,
           (select count(*) from public.forum_reports r where r.post_id = f.id and not r.resolvido)
      from public.forum_posts f join public.profiles pr on pr.id = f.author_id
     order by f.created_at desc limit greatest(1, least(p_limite, 200));
end $$;

create or replace function public.az_admin_denuncias(p_abertas boolean default true)
returns table (id bigint, motivo text, created_at timestamptz, resolvido boolean, denunciante text,
               post_id bigint, comment_id bigint, titulo text, trecho text, autor text, removido boolean)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.az_admin_exigir();
  return query
    select r.id, r.motivo, r.created_at, r.resolvido, rp.username, r.post_id, r.comment_id,
           coalesce(fp.titulo, fpc.titulo), left(coalesce(fc.texto, fp.texto), 400),
           coalesce(ap.username, ac.username), coalesce(fc.removido, fp.removido)
      from public.forum_reports r
      left join public.profiles rp on rp.id = r.reporter_id
      left join public.forum_posts fp on fp.id = r.post_id
      left join public.forum_comments fc on fc.id = r.comment_id
      left join public.forum_posts fpc on fpc.id = fc.post_id
      left join public.profiles ap on ap.id = fp.author_id
      left join public.profiles ac on ac.id = fc.author_id
     where not p_abertas or not r.resolvido
     order by r.created_at desc limit 200;
end $$;

-- p_tipo: 'post' | 'comentario' | 'denuncia';  p_acao: 'ocultar' | 'restaurar' | 'manter' (só denúncia)
create or replace function public.az_admin_moderar(p_tipo text, p_id bigint, p_acao text) returns void
language plpgsql security definer set search_path = public as $$
declare d public.forum_reports;
begin
  perform public.az_admin_exigir();
  perform set_config('az.sistema', 'on', true);
  if p_tipo = 'post' then
    update public.forum_posts set removido = (p_acao = 'ocultar') where id = p_id;
  elsif p_tipo = 'comentario' then
    update public.forum_comments set removido = (p_acao = 'ocultar') where id = p_id;
  elsif p_tipo = 'denuncia' then
    select * into d from public.forum_reports where id = p_id;
    if not found then raise exception 'Denúncia não encontrada.'; end if;
    if p_acao = 'ocultar' then
      if d.comment_id is not null then update public.forum_comments set removido = true where id = d.comment_id;
      else update public.forum_posts set removido = true where id = d.post_id; end if;
    end if;
    update public.forum_reports set resolvido = true
     where (d.comment_id is not null and comment_id = d.comment_id) or (d.comment_id is null and post_id = d.post_id and comment_id is null) or id = d.id;
  else
    raise exception 'Tipo inválido.';
  end if;
  perform set_config('az.sistema', 'off', true);
  perform public.az_admin_registrar('moderar_' || p_tipo, p_id::text, jsonb_build_object('acao', p_acao));
end $$;

-- certificados de todos
create or replace function public.az_admin_certificados(p_busca text default '')
returns table (codigo text, titulo text, disciplina text, nome_completo text, username text, emitido_em timestamptz, revogado boolean)
language plpgsql stable security definer set search_path = public as $$
declare q text := '%' || lower(btrim(coalesce(p_busca, ''))) || '%';
begin
  perform public.az_admin_exigir();
  return query
    select c.codigo, c.titulo, c.disciplina, c.nome_completo, p.username, c.emitido_em, c.revogado
      from public.certificates c left join public.profiles p on p.id = c.user_id
     where lower(c.codigo) like q or lower(c.nome_completo) like q or lower(coalesce(p.username, '')) like q
     order by c.emitido_em desc limit 200;
end $$;

create or replace function public.az_admin_revogar(p_codigo text, p_revogado boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.az_admin_exigir();
  update public.certificates set revogado = p_revogado where codigo = p_codigo;
  if not found then raise exception 'Certificado não encontrado.'; end if;
  perform public.az_admin_registrar(case when p_revogado then 'revogar_certificado' else 'restaurar_certificado' end, p_codigo, null);
end $$;

-- avisos de atualização (aparecem no sino e viram notificação para quem ativou)
create or replace function public.az_admin_aviso(p_titulo text, p_corpo text) returns bigint
language plpgsql security definer set search_path = public as $$
declare novo bigint;
begin
  perform public.az_admin_exigir();
  insert into public.avisos (titulo, corpo) values (btrim(p_titulo), btrim(p_corpo)) returning id into novo;
  perform public.az_admin_registrar('publicar_aviso', novo::text, jsonb_build_object('titulo', p_titulo));
  return novo;
end $$;

create or replace function public.az_admin_aviso_apagar(p_id bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform public.az_admin_exigir();
  delete from public.avisos where id = p_id;
  perform public.az_admin_registrar('apagar_aviso', p_id::text, null);
end $$;

-- registro das ações
create or replace function public.az_admin_registro(p_limite int default 100)
returns table (id bigint, admin text, acao text, alvo text, detalhe jsonb, criado_em timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.az_admin_exigir();
  return query
    select l.id, p.username, l.acao, l.alvo, l.detalhe, l.criado_em
      from public.az_admin_log l left join public.profiles p on p.id = l.admin_id
     where l.acao <> 'ver_conta' or l.criado_em > now() - interval '30 days'
     order by l.criado_em desc limit greatest(1, least(p_limite, 500));
end $$;

do $$
declare f text;
begin
  foreach f in array array[
    'az_admin_resumo()', 'az_admin_usuarios(text, int, int)', 'az_admin_usuario(uuid)', 'az_admin_definir(uuid, jsonb)',
    'az_admin_funcao(text, boolean)', 'az_admin_posts(int)', 'az_admin_denuncias(boolean)', 'az_admin_moderar(text, bigint, text)',
    'az_admin_certificados(text)', 'az_admin_revogar(text, boolean)', 'az_admin_aviso(text, text)', 'az_admin_aviso_apagar(bigint)',
    'az_admin_registro(int)']
  loop
    execute format('revoke all on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;
