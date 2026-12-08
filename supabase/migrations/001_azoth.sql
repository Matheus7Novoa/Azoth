-- =====================================================================
--  AZOTH · banco de dados (Supabase / Postgres)
--  Rode este arquivo inteiro no SQL Editor do Supabase (uma vez).
--  Ele pode ser rodado de novo sem quebrar nada (é idempotente).
-- =====================================================================

-- ---------- 1. PERFIS ------------------------------------------------
create table if not exists public.profiles (
  id              uuid primary key references auth.users (id) on delete cascade,
  username        text unique check (username is null or char_length(username) between 3 and 24),
  nome_completo   text check (nome_completo is null or char_length(nome_completo) <= 120),
  signo           text,
  avatar_url      text,
  -- estatísticas que alimentam o ranking (calculadas a partir do save)
  xp              integer not null default 0,
  licoes          integer not null default 0,
  desafios        integer not null default 0,
  ranking_publico boolean not null default true,
  role            text not null default 'membro' check (role in ('membro', 'moderador', 'admin')),
  banido          boolean not null default false,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now()
);

-- ---------- 2. PROGRESSO (save do app) ------------------------------
create table if not exists public.saves (
  user_id    uuid primary key references auth.users (id) on delete cascade,
  data       jsonb not null,
  ts         bigint not null default 0,          -- carimbo de tempo do app (ms)
  updated_at timestamptz not null default now()
);

-- ---------- 3. FÓRUM ------------------------------------------------
create table if not exists public.forum_posts (
  id           bigint generated always as identity primary key,
  author_id    uuid not null references public.profiles (id) on delete cascade,
  titulo       text not null check (char_length(titulo) between 3 and 160),
  texto        text not null check (char_length(texto) between 1 and 10000),
  cat          text not null default 'estudos' check (cat in ('rituais', 'conquistas', 'duvidas', 'estudos')),
  com          text check (com in ('cabala', 'tarot', 'astrologia', 'alquimia', 'herbologia', 'rituais', 'outros')),
  tags         text[] not null default '{}',
  score        integer not null default 0,
  n_comentarios integer not null default 0,
  removido     boolean not null default false,     -- moderação: oculta sem apagar
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);
create index if not exists forum_posts_created_idx on public.forum_posts (created_at desc);
create index if not exists forum_posts_score_idx on public.forum_posts (score desc);

create table if not exists public.forum_comments (
  id         bigint generated always as identity primary key,
  post_id    bigint not null references public.forum_posts (id) on delete cascade,
  author_id  uuid not null references public.profiles (id) on delete cascade,
  texto      text not null check (char_length(texto) between 1 and 4000),
  removido   boolean not null default false,
  created_at timestamptz not null default now()
);
create index if not exists forum_comments_post_idx on public.forum_comments (post_id, created_at);

create table if not exists public.forum_votes (
  post_id bigint not null references public.forum_posts (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  valor   smallint not null check (valor in (-1, 1)),
  primary key (post_id, user_id)
);

create table if not exists public.forum_saved (
  post_id    bigint not null references public.forum_posts (id) on delete cascade,
  user_id    uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);

create table if not exists public.forum_reports (
  id          bigint generated always as identity primary key,
  post_id     bigint references public.forum_posts (id) on delete cascade,
  comment_id  bigint references public.forum_comments (id) on delete cascade,
  reporter_id uuid not null references auth.users (id) on delete cascade,
  motivo      text not null check (char_length(motivo) between 1 and 500),
  resolvido   boolean not null default false,
  created_at  timestamptz not null default now(),
  check (post_id is not null or comment_id is not null)
);

-- ---------- 4. CERTIFICADOS -----------------------------------------
create table if not exists public.certificates (
  id            uuid primary key default gen_random_uuid(),
  codigo        text not null unique,
  user_id       uuid not null references auth.users (id) on delete cascade,
  disciplina    text not null,                     -- id da matéria (tarot, cabala, ...)
  titulo        text not null,                     -- nome mostrado no certificado
  nome_completo text not null,
  emitido_em    timestamptz not null default now(),
  revogado      boolean not null default false,
  unique (user_id, disciplina)
);

-- =====================================================================
--  FUNÇÕES AUXILIARES
-- =====================================================================
create or replace function public.az_is_mod() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and role in ('moderador', 'admin'));
$$;

create or replace function public.az_ativo() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles where id = auth.uid() and not banido);
$$;

-- cria o perfil automaticamente quando alguém se cadastra
create or replace function public.az_novo_usuario() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  base text := lower(regexp_replace(coalesce(new.raw_user_meta_data ->> 'username', split_part(coalesce(new.email, ''), '@', 1), ''), '[^a-zA-Z0-9_]', '', 'g'));
  nome text;
begin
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

drop trigger if exists az_on_auth_user_created on auth.users;
create trigger az_on_auth_user_created after insert on auth.users
  for each row execute function public.az_novo_usuario();

-- impede que o próprio usuário mude campos protegidos (papel, banimento, XP)
create or replace function public.az_proteger_perfil() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  -- gatilhos internos e o próprio dono do projeto (SQL Editor / service role, sem usuário logado) mudam tudo
  if current_setting('az.sistema', true) = 'on' or auth.uid() is null then
    new.updated_at := now(); return new;
  end if;
  -- só administrador muda papéis; moderador e administrador podem banir; ninguém muda o próprio banimento
  if not exists (select 1 from public.profiles where id = auth.uid() and role = 'admin') then new.role := old.role; end if;
  if not public.az_is_mod() or new.id = auth.uid() then new.banido := old.banido; end if;
  new.xp := old.xp; new.licoes := old.licoes; new.desafios := old.desafios;
  new.updated_at := now();
  return new;
end $$;

drop trigger if exists az_proteger_perfil on public.profiles;
create trigger az_proteger_perfil before update on public.profiles
  for each row execute function public.az_proteger_perfil();

-- quando o save muda, atualiza as estatísticas do ranking
create or replace function public.az_save_stats() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  vxp int := 0; vlic int := 0; vdes int := 0;
begin
  begin vxp := greatest(0, least(10000000, coalesce((new.data ->> 'xp')::numeric, 0)::int)); exception when others then vxp := 0; end;
  if jsonb_typeof(new.data -> 'completed') = 'array' then vlic := jsonb_array_length(new.data -> 'completed'); end if;
  if jsonb_typeof(new.data -> 'perfectDone') = 'array' then vdes := jsonb_array_length(new.data -> 'perfectDone'); end if;
  perform set_config('az.sistema', 'on', true);
  update public.profiles set xp = vxp, licoes = vlic, desafios = vdes where id = new.user_id;
  perform set_config('az.sistema', 'off', true);
  new.updated_at := now();
  return new;
end $$;

drop trigger if exists az_save_stats on public.saves;
create trigger az_save_stats before insert or update on public.saves
  for each row execute function public.az_save_stats();

-- placar e contagem de comentários mantidos pelo banco
create or replace function public.az_voto_score() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform set_config('az.sistema', 'on', true);
  update public.forum_posts p set score = coalesce((select sum(valor) from public.forum_votes v where v.post_id = p.id), 0)
   where p.id = coalesce(new.post_id, old.post_id);
  perform set_config('az.sistema', 'off', true);
  return null;
end $$;
drop trigger if exists az_voto_score on public.forum_votes;
create trigger az_voto_score after insert or update or delete on public.forum_votes
  for each row execute function public.az_voto_score();

create or replace function public.az_conta_comentarios() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform set_config('az.sistema', 'on', true);
  update public.forum_posts p set n_comentarios = (select count(*) from public.forum_comments c where c.post_id = p.id and not c.removido)
   where p.id = coalesce(new.post_id, old.post_id);
  perform set_config('az.sistema', 'off', true);
  return null;
end $$;
drop trigger if exists az_conta_comentarios on public.forum_comments;
create trigger az_conta_comentarios after insert or update or delete on public.forum_comments
  for each row execute function public.az_conta_comentarios();

-- autor de postagens/comentários é sempre quem está logado
create or replace function public.az_autor() returns trigger
language plpgsql as $$
begin
  if current_setting('az.sistema', true) = 'on' then return new; end if;
  if tg_op = 'INSERT' then
    new.author_id := auth.uid(); new.removido := false;
    if tg_table_name = 'forum_posts' then new.score := 0; new.n_comentarios := 0; end if;
  end if;
  if tg_op = 'UPDATE' then
    new.author_id := old.author_id;
    if tg_table_name = 'forum_posts' then
      new.score := old.score; new.n_comentarios := old.n_comentarios; new.updated_at := now();
    end if;
    if not public.az_is_mod() then new.removido := old.removido; end if;
  end if;
  return new;
end $$;
drop trigger if exists az_autor on public.forum_posts;
create trigger az_autor before insert or update on public.forum_posts for each row execute function public.az_autor();
drop trigger if exists az_autor on public.forum_comments;
create trigger az_autor before insert or update on public.forum_comments for each row execute function public.az_autor();

-- =====================================================================
--  SEGURANÇA (Row Level Security)
-- =====================================================================
alter table public.profiles       enable row level security;
alter table public.saves          enable row level security;
alter table public.forum_posts    enable row level security;
alter table public.forum_comments enable row level security;
alter table public.forum_votes    enable row level security;
alter table public.forum_saved    enable row level security;
alter table public.forum_reports  enable row level security;
alter table public.certificates   enable row level security;

-- perfis: nome de usuário e avatar são públicos (aparecem no fórum); só o dono edita
drop policy if exists "perfis visiveis" on public.profiles;
create policy "perfis visiveis" on public.profiles for select using (true);
drop policy if exists "dono edita perfil" on public.profiles;
create policy "dono edita perfil" on public.profiles for update using (id = auth.uid() or public.az_is_mod()) with check (id = auth.uid() or public.az_is_mod());

-- o nome completo não fica exposto a todos: revoga a coluna e libera só pela função az_meu_perfil
-- (o Supabase dá todos os privilégios às tabelas novas; aqui ficam só os necessários)
revoke all on public.profiles, public.saves, public.forum_posts, public.forum_comments, public.forum_votes,
              public.forum_saved, public.forum_reports, public.certificates from anon, authenticated;
grant select (id, username, signo, avatar_url, xp, licoes, desafios, ranking_publico, role, created_at) on public.profiles to anon, authenticated;
grant update (username, nome_completo, signo, avatar_url, ranking_publico, role, banido) on public.profiles to authenticated;

-- saves: cada um só vê e grava o seu
drop policy if exists "save do dono" on public.saves;
create policy "save do dono" on public.saves for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- postagens: todos leem as não removidas; logado e não banido publica; autor edita/apaga; moderador tudo
drop policy if exists "ler posts" on public.forum_posts;
create policy "ler posts" on public.forum_posts for select using (not removido or author_id = auth.uid() or public.az_is_mod());
drop policy if exists "criar post" on public.forum_posts;
create policy "criar post" on public.forum_posts for insert to authenticated with check (public.az_ativo());
drop policy if exists "editar post" on public.forum_posts;
create policy "editar post" on public.forum_posts for update to authenticated using (author_id = auth.uid() or public.az_is_mod());
drop policy if exists "apagar post" on public.forum_posts;
create policy "apagar post" on public.forum_posts for delete to authenticated using (author_id = auth.uid() or public.az_is_mod());

drop policy if exists "ler comentarios" on public.forum_comments;
create policy "ler comentarios" on public.forum_comments for select using (not removido or author_id = auth.uid() or public.az_is_mod());
drop policy if exists "criar comentario" on public.forum_comments;
create policy "criar comentario" on public.forum_comments for insert to authenticated
  with check (public.az_ativo() and exists (select 1 from public.forum_posts p where p.id = post_id and not p.removido));
drop policy if exists "editar comentario" on public.forum_comments;
create policy "editar comentario" on public.forum_comments for update to authenticated using (author_id = auth.uid() or public.az_is_mod());
drop policy if exists "apagar comentario" on public.forum_comments;
create policy "apagar comentario" on public.forum_comments for delete to authenticated using (author_id = auth.uid() or public.az_is_mod());

drop policy if exists "votos do dono" on public.forum_votes;
create policy "votos do dono" on public.forum_votes for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid() and public.az_ativo());

drop policy if exists "salvos do dono" on public.forum_saved;
create policy "salvos do dono" on public.forum_saved for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists "denunciar" on public.forum_reports;
create policy "denunciar" on public.forum_reports for insert to authenticated with check (reporter_id = auth.uid());
drop policy if exists "moderar denuncias" on public.forum_reports;
create policy "moderar denuncias" on public.forum_reports for select to authenticated using (public.az_is_mod() or reporter_id = auth.uid());
drop policy if exists "resolver denuncias" on public.forum_reports;
create policy "resolver denuncias" on public.forum_reports for update to authenticated using (public.az_is_mod());

-- certificados: o dono vê os seus; a emissão e a verificação passam pelas funções abaixo
drop policy if exists "certificados do dono" on public.certificates;
create policy "certificados do dono" on public.certificates for select to authenticated using (user_id = auth.uid());

grant select, insert, update, delete on public.forum_posts, public.forum_comments to authenticated;
grant select on public.forum_posts, public.forum_comments to anon;
grant select, insert, update, delete on public.forum_votes, public.forum_saved, public.saves to authenticated;
grant select, insert, update on public.forum_reports to authenticated;
grant select on public.certificates to authenticated;

-- =====================================================================
--  FUNÇÕES PÚBLICAS (chamadas pelo app com supabase.rpc)
-- =====================================================================

-- perfil completo do próprio usuário (inclui o nome completo)
create or replace function public.az_meu_perfil()
returns table (id uuid, username text, nome_completo text, signo text, avatar_url text, xp int, ranking_publico boolean, role text)
language sql stable security definer set search_path = public as $$
  select id, username, nome_completo, signo, avatar_url, xp, ranking_publico, role from public.profiles where id = auth.uid();
$$;

-- ranking geral (só quem deixou o ranking público)
create or replace function public.az_ranking(limite int default 50)
returns table (posicao bigint, username text, avatar_url text, xp int, licoes int, desafios int, eu boolean)
language sql stable security definer set search_path = public as $$
  select row_number() over (order by p.xp desc, p.created_at) as posicao,
         p.username, p.avatar_url, p.xp, p.licoes, p.desafios, (p.id = auth.uid()) as eu
    from public.profiles p
   where p.ranking_publico and not p.banido and p.xp > 0
   order by p.xp desc, p.created_at
   limit greatest(1, least(limite, 200));
$$;

-- posição do usuário logado, mesmo fora do top
create or replace function public.az_minha_posicao()
returns table (posicao bigint, xp int, total bigint)
language sql stable security definer set search_path = public as $$
  with r as (
    select id, xp, row_number() over (order by xp desc, created_at) as pos
      from public.profiles where ranking_publico and not banido and xp > 0
  )
  select r.pos, r.xp, (select count(*) from r) from r where r.id = auth.uid();
$$;

-- emite (ou devolve) o certificado de uma disciplina; o código é gerado pelo servidor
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
  if nome !~ '^[[:alpha:]''.-]+( [[:alpha:]''.-]+)+$' or char_length(nome) > 120 then
    raise exception 'Informe nome e sobrenome, só com letras.';
  end if;
  if p_disciplina !~ '^[a-z_]{2,30}$' then raise exception 'Disciplina inválida.'; end if;
  -- o progresso precisa estar salvo na conta com a avaliação final concluída
  select data into s from public.saves where user_id = uid;
  if s is null or not (
       coalesce(s -> 'perfectDone', '[]'::jsonb) ? (case when p_disciplina = 'tarot' then 'perf-all' else p_disciplina || '-perf-all' end)
       or coalesce((s ->> 'previewMaxLevel')::boolean, false) and exists (select 1 from public.profiles where id = uid and role = 'admin')
     ) then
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

-- verificação pública: qualquer pessoa com o código confere se o certificado é verdadeiro
create or replace function public.az_verificar_certificado(p_codigo text)
returns table (valido boolean, nome_completo text, titulo text, emitido_em timestamptz)
language sql stable security definer set search_path = public as $$
  select not c.revogado, c.nome_completo, c.titulo, c.emitido_em
    from public.certificates c
   where c.codigo = upper(btrim(p_codigo));
$$;

-- feed do fórum com nome do autor, meu voto e se está salvo (uma chamada só)
create or replace function public.az_forum_feed(p_ordem text default 'recentes', p_limite int default 50, p_antes timestamptz default null)
returns table (id bigint, titulo text, texto text, cat text, com text, tags text[], score int, n_comentarios int,
               created_at timestamptz, autor text, autor_avatar text, meu boolean, meu_voto smallint, salvo boolean)
language sql stable security definer set search_path = public as $$
  select p.id, p.titulo, p.texto, p.cat, p.com, p.tags, p.score, p.n_comentarios, p.created_at,
         pr.username, pr.avatar_url, p.author_id = auth.uid(),
         (select v.valor from public.forum_votes v where v.post_id = p.id and v.user_id = auth.uid()),
         exists (select 1 from public.forum_saved s where s.post_id = p.id and s.user_id = auth.uid())
    from public.forum_posts p join public.profiles pr on pr.id = p.author_id
   where not p.removido and (p_antes is null or p.created_at < p_antes)
   order by case when p_ordem = 'votados' then p.score end desc nulls last, p.created_at desc
   limit greatest(1, least(p_limite, 100));
$$;

create or replace function public.az_forum_comentarios(p_post bigint)
returns table (id bigint, texto text, created_at timestamptz, autor text, autor_avatar text, meu boolean)
language sql stable security definer set search_path = public as $$
  select c.id, c.texto, c.created_at, pr.username, pr.avatar_url, c.author_id = auth.uid()
    from public.forum_comments c join public.profiles pr on pr.id = c.author_id
   where c.post_id = p_post and not c.removido
   order by c.created_at;
$$;

-- estatísticas para o cabeçalho do fórum
create or replace function public.az_forum_info()
returns table (membros bigint, posts bigint)
language sql stable security definer set search_path = public as $$
  select (select count(*) from public.profiles where not banido), (select count(*) from public.forum_posts where not removido);
$$;

revoke all on function public.az_emitir_certificado(text, text, text) from public, anon;
grant execute on function public.az_meu_perfil() to authenticated;
grant execute on function public.az_minha_posicao() to authenticated;
grant execute on function public.az_emitir_certificado(text, text, text) to authenticated;
grant execute on function public.az_ranking(int) to anon, authenticated;
grant execute on function public.az_verificar_certificado(text) to anon, authenticated;
grant execute on function public.az_forum_feed(text, int, timestamptz) to anon, authenticated;
grant execute on function public.az_forum_comentarios(bigint) to anon, authenticated;
grant execute on function public.az_forum_info() to anon, authenticated;
