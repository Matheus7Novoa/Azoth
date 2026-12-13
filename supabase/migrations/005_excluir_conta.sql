-- =====================================================================
--  AZOTH · EXCLUSÃO DE CONTA
--  Rode DEPOIS do 004_admin.sql. Pode rodar de novo sem problema.
--
--  O que acontece quando alguém exclui a conta pelo app (Preferências → Excluir minha conta):
--    · apagados de vez: login, perfil, progresso salvo, certificados, notificações, postagens salvas;
--    · ficam anônimos (sem nenhum vínculo com a pessoa): postagens e comentários do fórum
--      (aparecem como "Conta excluída"), denúncias feitas e o efeito dos votos na pontuação;
--    · o e-mail fica livre: a pessoa pode criar uma conta nova do zero com ele.
--  Bloqueios: contas de administrador (só pelo SQL Editor) e quem tem assinatura ativa pela
--  App Store ou Google Play (precisa cancelar na loja antes).
-- =====================================================================

-- ---------- assinatura feita pela loja (preenchido pela integração de pagamentos) ----------
alter table public.profiles add column if not exists assinatura_loja text;
alter table public.profiles add column if not exists assinatura_ativa boolean not null default false;
do $$ begin
  alter table public.profiles add constraint profiles_assinatura_loja_check check (assinatura_loja in ('appstore', 'googleplay'));
exception when duplicate_object then null; end $$;

-- o app não muda esses campos: só o servidor (pagamentos) e o SQL Editor
create or replace function public.az_proteger_perfil() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  eu_admin boolean := exists (select 1 from public.profiles where id = auth.uid() and role = 'admin' and not banido);
begin
  if current_setting('az.sistema', true) = 'on' or auth.uid() is null then
    new.updated_at := now(); return new;
  end if;
  if not eu_admin then
    new.role := old.role; new.plano := old.plano; new.plano_ate := old.plano_ate;
  end if;
  if (new.role = 'admin') <> (old.role = 'admin') then new.role := old.role; end if;
  if old.role = 'admin' and new.id <> auth.uid() then
    new.role := old.role; new.plano := old.plano; new.plano_ate := old.plano_ate; new.banido := old.banido;
    new.username := old.username; new.nome_completo := old.nome_completo; new.avatar_url := old.avatar_url; new.signo := old.signo;
  end if;
  if not public.az_is_mod() or new.id = auth.uid() then new.banido := old.banido; end if;
  new.xp := old.xp; new.licoes := old.licoes; new.desafios := old.desafios;
  new.ultima_atividade := old.ultima_atividade; new.ofensiva_dias := old.ofensiva_dias;
  new.chamas := old.chamas; new.chamas_em := old.chamas_em;
  new.aviso_ofensiva_em := old.aviso_ofensiva_em; new.aviso_vidas_dia := old.aviso_vidas_dia;
  new.assinatura_loja := old.assinatura_loja; new.assinatura_ativa := old.assinatura_ativa;
  if new.fuso is null or not exists (select 1 from pg_timezone_names where name = new.fuso) then new.fuso := old.fuso; end if;
  new.updated_at := now();
  return new;
end $$;

-- ---------- o fórum aceita autor anônimo (conta excluída) ----------
alter table public.forum_posts alter column author_id drop not null;
alter table public.forum_posts drop constraint if exists forum_posts_author_id_fkey;
alter table public.forum_posts add constraint forum_posts_author_id_fkey foreign key (author_id) references public.profiles (id) on delete set null;

alter table public.forum_comments alter column author_id drop not null;
alter table public.forum_comments drop constraint if exists forum_comments_author_id_fkey;
alter table public.forum_comments add constraint forum_comments_author_id_fkey foreign key (author_id) references public.profiles (id) on delete set null;

alter table public.forum_reports alter column reporter_id drop not null;
alter table public.forum_reports drop constraint if exists forum_reports_reporter_id_fkey;
alter table public.forum_reports add constraint forum_reports_reporter_id_fkey foreign key (reporter_id) references auth.users (id) on delete set null;

-- autor só pode virar "ninguém" (anônimo), nunca outra pessoa
create or replace function public.az_autor() returns trigger
language plpgsql as $$
begin
  if current_setting('az.sistema', true) = 'on' then return new; end if;
  if tg_op = 'INSERT' then
    new.author_id := auth.uid(); new.removido := false;
    if tg_table_name = 'forum_posts' then new.score := 0; new.n_comentarios := 0; end if;
  end if;
  if tg_op = 'UPDATE' then
    if new.author_id is not null then new.author_id := old.author_id; end if;
    if tg_table_name = 'forum_posts' then
      new.score := old.score; new.n_comentarios := old.n_comentarios; new.updated_at := now();
    end if;
    if not public.az_is_mod() then new.removido := old.removido; end if;
  end if;
  return new;
end $$;

-- votos de quem excluiu a conta saem, mas a pontuação das postagens continua como estava
alter table public.forum_posts add column if not exists score_anonimo int not null default 0;
create or replace function public.az_voto_score() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if current_setting('az.excluindo', true) = 'on' then return null; end if;
  perform set_config('az.sistema', 'on', true);
  update public.forum_posts p set score = coalesce((select sum(valor) from public.forum_votes v where v.post_id = p.id), 0)
                                        + coalesce(p.score_anonimo, 0)
   where p.id = coalesce(new.post_id, old.post_id);
  perform set_config('az.sistema', 'off', true);
  return null;
end $$;

-- feed e comentários mostram "Conta excluída" quando o autor não existe mais
create or replace function public.az_forum_feed(p_ordem text default 'recentes', p_limite int default 50, p_antes timestamptz default null)
returns table (id bigint, titulo text, texto text, cat text, com text, tags text[], score int, n_comentarios int,
               created_at timestamptz, autor text, autor_avatar text, meu boolean, meu_voto smallint, salvo boolean)
language sql stable security definer set search_path = public as $$
  select p.id, p.titulo, p.texto, p.cat, p.com, p.tags, p.score, p.n_comentarios, p.created_at,
         coalesce(pr.username, 'Conta excluída'), pr.avatar_url, coalesce(p.author_id = auth.uid(), false),
         (select v.valor from public.forum_votes v where v.post_id = p.id and v.user_id = auth.uid()),
         exists (select 1 from public.forum_saved s where s.post_id = p.id and s.user_id = auth.uid())
    from public.forum_posts p left join public.profiles pr on pr.id = p.author_id
   where not p.removido and (p_antes is null or p.created_at < p_antes)
   order by case when p_ordem = 'votados' then p.score end desc nulls last, p.created_at desc
   limit greatest(1, least(p_limite, 100));
$$;

create or replace function public.az_forum_comentarios(p_post bigint)
returns table (id bigint, texto text, created_at timestamptz, autor text, autor_avatar text, meu boolean)
language sql stable security definer set search_path = public as $$
  select c.id, c.texto, c.created_at, coalesce(pr.username, 'Conta excluída'), pr.avatar_url, coalesce(c.author_id = auth.uid(), false)
    from public.forum_comments c left join public.profiles pr on pr.id = c.author_id
   where c.post_id = p_post and not c.removido
   order by c.created_at;
$$;

create or replace function public.az_admin_posts(p_limite int default 60)
returns table (id bigint, titulo text, texto text, autor text, created_at timestamptz, score int, n_comentarios int, removido boolean, denuncias bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.az_admin_exigir();
  return query
    select f.id, f.titulo, left(f.texto, 400), coalesce(pr.username, 'Conta excluída'), f.created_at, f.score, f.n_comentarios, f.removido,
           (select count(*) from public.forum_reports r where r.post_id = f.id and not r.resolvido)
      from public.forum_posts f left join public.profiles pr on pr.id = f.author_id
     order by f.created_at desc limit greatest(1, least(p_limite, 200));
end $$;

-- contagem anônima de exclusões (sem nenhum dado da pessoa), para o painel do admin
create table if not exists public.az_exclusoes (
  id          bigint generated always as identity primary key,
  excluido_em timestamptz not null default now()
);
alter table public.az_exclusoes enable row level security;
revoke all on public.az_exclusoes from anon, authenticated;

-- ---------- o app pergunta antes se a exclusão é possível ----------
create or replace function public.az_status_exclusao() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'admin', p.role = 'admin',
    'assinatura', case when p.assinatura_ativa then p.assinatura_loja end)
  from public.profiles p where p.id = auth.uid();
$$;
revoke all on function public.az_status_exclusao() from public, anon;
grant execute on function public.az_status_exclusao() to authenticated;

-- ---------- a exclusão ----------
create or replace function public.az_excluir_conta(p_confirmacao text) returns void
language plpgsql security definer set search_path = public as $$
declare
  uid uuid := auth.uid();
  eu public.profiles;
begin
  if uid is null then raise exception 'Entre na sua conta para excluí-la.'; end if;
  if lower(btrim(coalesce(p_confirmacao, ''))) <> 'excluir' then raise exception 'Digite a palavra excluir para confirmar.'; end if;
  select * into eu from public.profiles where id = uid;
  if not found then raise exception 'Conta não encontrada.'; end if;
  if eu.role = 'admin' then raise exception 'Contas de administrador só podem ser excluídas pelo dono do projeto, no Supabase.'; end if;
  if eu.assinatura_ativa and eu.assinatura_loja is not null then raise exception 'AZ_ASSINATURA_ATIVA:%', eu.assinatura_loja; end if;

  perform set_config('az.sistema', 'on', true);
  perform set_config('az.excluindo', 'on', true);

  -- o efeito dos votos fica nas postagens, sem saber de quem era
  update public.forum_posts p set score_anonimo = score_anonimo + v.valor
    from public.forum_votes v where v.post_id = p.id and v.user_id = uid;
  delete from public.forum_votes where user_id = uid;

  -- postagens, comentários e denúncias ficam, mas sem autor
  update public.forum_posts set author_id = null where author_id = uid;
  update public.forum_comments set author_id = null where author_id = uid;
  update public.forum_reports set reporter_id = null where reporter_id = uid;

  -- registro do admin não guarda mais o nome de usuário
  update public.az_admin_log set alvo = 'conta excluída' where alvo in (uid::text, eu.username);

  -- dados pessoais apagados
  delete from public.forum_saved where user_id = uid;
  delete from public.push_subscriptions where user_id = uid;
  delete from public.certificates where user_id = uid;
  delete from public.saves where user_id = uid;

  insert into public.az_exclusoes default values;

  -- por último, a conta de login (o perfil vai junto)
  delete from auth.users where id = uid;

  perform set_config('az.excluindo', 'off', true);
  perform set_config('az.sistema', 'off', true);
end $$;
revoke all on function public.az_excluir_conta(text) from public, anon;
grant execute on function public.az_excluir_conta(text) to authenticated;
