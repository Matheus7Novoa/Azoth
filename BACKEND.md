# Backend do Azoth (Supabase)

O app funciona sozinho, sem servidor: o progresso fica no aparelho e o fórum mostra
postagens de exemplo. Quando você liga o Supabase, o app ganha:

| Recurso | O que muda |
|---|---|
| **Contas** | Cadastro e login com e-mail e senha, link mágico por e-mail ou Google. Recuperação de senha. |
| **Progresso na nuvem** | O save vai para a conta. Entrou em outro aparelho, o progresso vem junto (o app junta o que houver nos dois). |
| **Fórum de verdade** | Postagens, comentários, votos e salvos compartilhados entre todos. Denúncias para a moderação. |
| **Ranking** | “Ranking da Academia” no Scoreboard, por XP. Cada pessoa escolhe aparecer ou não (Perfil → Privacidade). |
| **Certificados verificáveis** | O certificado recebe um código do servidor (ex.: `AZ-TAR-1A2B-3C4D`) e um link público de verificação. |

Tudo isso fica **desligado** enquanto `config.js` tiver os valores de exemplo.

---

## 1. Criar o projeto (5 minutos)

1. Entre em **https://supabase.com** e crie uma conta (o plano gratuito basta para começar).
2. **New project** → dê um nome (`azoth`), crie uma senha forte para o banco e escolha a
   região **South America (São Paulo)**.
3. Espere o projeto ficar pronto (1–2 minutos).

## 2. Criar o banco

1. No menu do projeto, abra **SQL Editor** → **New query**.
2. Copie **todo** o conteúdo de `supabase/migrations/001_azoth.sql`, cole e clique em **Run**.
3. Deve aparecer “Success”. O arquivo pode ser rodado de novo sem estragar nada.

Isso cria as tabelas, as regras de segurança (RLS) e as funções que o app usa.

## 3. Ligar o app ao projeto

1. **Project Settings → API Keys**: copie a **Publishable key** (`sb_publishable_...`).
   Em projetos antigos ela se chama **anon public**: serve igual.
2. Pegue a **Project URL** (`https://xxxx.supabase.co`) em **Project Settings → Data API**
   ou no botão **Connect** no topo do painel.
3. Abra `config.js` (na raiz do projeto) e cole os dois valores:
   ```js
   window.AZ_SUPABASE = {
     url: "https://xxxx.supabase.co",
     anonKey: "sb_publishable_xxxxxxxx",
   };
   ```
4. `npm run build` (ou `npm run dev` para testar) e envie para o GitHub.

> A publishable key é **pública por natureza** e pode ficar no GitHub: quem protege os dados
> são as regras do banco. **Nunca** coloque no app a *secret key* (`sb_secret_...`) nem a
> antiga *service_role*.

## 4. Endereços de retorno (login por link e Google)

Em **Authentication → URL Configuration**:

- **Site URL**: o endereço do app no GitHub Pages, por exemplo
  `https://SEU-USUARIO.github.io/azoth-app/`
- **Redirect URLs**: adicione esse mesmo endereço e também `http://localhost:5173/`
  (para testar no computador).

Sem isso, os links de confirmação de e-mail e de recuperação de senha voltam para o lugar errado.

## 5. E-mails

- Em **Authentication → Sign In / Providers → Email** o login por e-mail já vem ligado.
  A opção **Confirm email** (recomendada) faz a pessoa confirmar o e-mail antes de entrar.
- O envio de e-mails embutido do Supabase tem um **limite baixo por hora** e serve para testes.
  Antes de abrir o app ao público, configure um SMTP próprio em
  **Authentication → Emails → SMTP Settings** (Resend, Brevo, Amazon SES etc.).
- Os textos dos e-mails (confirmação, link mágico, recuperação) podem ser traduzidos em
  **Authentication → Emails → Templates**.

## 6. Login com Google (opcional)

1. No **Google Cloud Console**, crie um projeto → **APIs e serviços → Credenciais →
   Criar credenciais → ID do cliente OAuth** → tipo **Aplicativo da Web**.
2. Em **URIs de redirecionamento autorizados**, cole o endereço que o Supabase mostra em
   **Authentication → Sign In / Providers → Google** (algo como
   `https://xxxx.supabase.co/auth/v1/callback`).
3. Copie o **Client ID** e o **Client Secret** do Google para essa mesma tela do Supabase e ative.

Sem esse passo, o botão “Continuar com Google” mostra um erro; o resto funciona normalmente.

## 7. Você como administrador

Rode antes o `supabase/migrations/004_admin.sql` no **SQL Editor** (uma vez, depois do 003).
Depois, com a sua conta já criada pelo app, rode (troque o e-mail):

```sql
update public.profiles set role = 'admin'
 where id = (select id from auth.users where email = 'seu-email@exemplo.com');
```

**Só o SQL Editor cria ou remove administradores.** Pelo app ninguém se promove a admin,
nem mesmo outro admin consegue promover alguém, e ninguém suspende ou altera a conta de um admin.

Para tirar o acesso de administrador de alguém:

```sql
update public.profiles set role = 'membro'
 where id = (select id from auth.users where email = 'ex-admin@exemplo.com');
```

Para ver quem é administrador hoje:

```sql
select p.username, u.email from public.profiles p join auth.users u on u.id = p.id where p.role = 'admin';
```

O que o administrador tem no app (menu **Administração**, só aparece para admin):

- **Acesso total**: todas as matérias, lições, cartas, grimórios, tiragens e certificados, como Magister,
  mesmo com áreas desligadas ou em manutenção. O botão "Acesso total" na Visão geral desliga isso
  para testar o app como um aluno (com o plano que você escolher).
- **Visão geral**: contas, ativos, novos, denúncias, certificados, contas por plano.
- **Usuários**: busca por nome, e-mail ou usuário; abre a conta e mostra dados, progresso por matéria,
  certificados e fórum; muda o plano (com validade), torna moderador e suspende/reativa.
- **Funcionalidades**: liga e desliga para todos: novos cadastros, modo manutenção, fórum, ranking,
  certificados, tiragens, grimórios, desafios, estudo de cartas, planos e cada uma das 22 matérias.
- **Fórum**: denúncias (ocultar conteúdo ou arquivar) e todas as postagens (ocultar/restaurar).
- **Certificados**: busca e revoga/valida de novo.
- **Avisos**: publica avisos para o sino e para as notificações.
- **Registro**: tudo o que cada administrador fez, com data e hora (tabela `az_admin_log`).

Papéis: `membro` (padrão), `moderador` (oculta postagens e suspende contas no fórum) e `admin`.

## 8. Moderação do fórum

Pelo **SQL Editor**:

```sql
-- denúncias em aberto
select r.id, r.motivo, p.titulo, p.texto, r.created_at
  from forum_reports r left join forum_posts p on p.id = r.post_id
 where not r.resolvido order by r.created_at desc;

-- ocultar uma postagem (some para todos, menos para o autor e a moderação)
update forum_posts set removido = true where id = 123;

-- marcar a denúncia como resolvida
update forum_reports set resolvido = true where id = 45;

-- suspender uma conta (não publica, não comenta, não vota, sai do ranking)
update profiles set banido = true where username = 'fulano';

-- promover moderador
update profiles set role = 'moderador' where username = 'beltrano';

-- revogar um certificado
update certificates set revogado = true where codigo = 'AZ-TAR-1A2B-3C4D';
```

Também dá para fazer tudo isso clicando, em **Table Editor**.

---

## Como funciona por dentro

**Tabelas** (`supabase/migrations/001_azoth.sql`):

| Tabela | Guarda | Quem lê / escreve |
|---|---|---|
| `profiles` | nome de usuário, nome completo, signo, XP, papel | nome de usuário e XP são públicos; nome completo só o dono (função `az_meu_perfil`) |
| `saves` | o progresso completo do app (JSON) | só o dono |
| `forum_posts`, `forum_comments` | postagens e comentários | todos leem; conta ativa publica; autor ou moderação apagam |
| `forum_votes`, `forum_saved` | votos e salvos | só o dono |
| `forum_reports` | denúncias | quem denunciou e a moderação |
| `certificates` | certificados emitidos | o dono; verificação pública só pelo código |

**Proteções que o banco garante sozinho** (testadas):

- Ninguém lê ou grava o save de outra pessoa.
- O autor de uma postagem é sempre quem está logado (não dá para postar “em nome de” outro).
- O placar de votos e o número de comentários são calculados pelo banco, não pelo app.
- Ninguém muda o próprio papel, o próprio XP ou desfaz a própria suspensão.
- O XP do ranking é recalculado a partir do save a cada gravação.
- Certificado só é emitido se o save da conta tiver a avaliação final da disciplina;
  o código é gerado pelo servidor e a verificação pública mostra só nome, disciplina e data.

**Limite conhecido:** o XP vem do progresso que o próprio app envia. Uma pessoa com
conhecimento técnico conseguiria inflar o próprio XP mandando um save falso. Para um
ranking “à prova de trapaça”, o próximo passo é validar as respostas das lições numa
Edge Function. Para a fase atual, a moderação pode zerar ou suspender quem trapacear.

**No app**, o arquivo `template/backend.js` cria `window.azBackend` (contas, save, fórum,
ranking, certificados). O código React usa `azB()` para saber se o servidor está ligado;
sem ele, tudo volta ao modo local de antes.

## Testar no computador

```bash
npm run dev
```

Abra http://localhost:5173 (que precisa estar nas **Redirect URLs**, passo 4), vá em
**Perfil → Entrar ou criar conta** e teste: cadastro, fórum, Scoreboard e Certificados.

## Observação sobre a versão publicada no Claude

A cópia do app publicada como artefato no Claude não acessa servidores externos.
Ela continua com o progresso salvo na conta do Claude. O backend do Supabase vale para
a versão do GitHub Pages (ou qualquer outro site onde você hospedar o app).

---

# Notificações (chamas, ofensiva e atualizações)

O app avisa, **mesmo fechado**:

| Aviso | Quando |
|---|---|
| ✨ **Chamas restauradas** | De manhã (8h–11h no fuso da pessoa), se ela terminou o dia anterior com chamas gastas. |
| 🔥 **Ofensiva em risco** | Quando passam 18h sem atividade (antes de completar 24h), fora do horário de silêncio (22h às 8h). |
| 📢 **Atualizações** | Quando você publica um aviso (veja abaixo). O aviso também aparece no sino da tela inicial. |

Cada pessoa liga ou desliga cada tipo em **Perfil → Notificações**, e ativa o aparelho no botão
**"Ativar notificações neste aparelho"**. No **iPhone/iPad**, só funciona com o app adicionado à
Tela de Início (Compartilhar → Adicionar à Tela de Início) e aberto pelo ícone.

## Configuração (uma vez)

**1. Banco** — no SQL Editor, rode `supabase/migrations/002_notificacoes.sql`.

**2. Extensões** — em **Database → Extensions**, ative **pg_cron** e **pg_net**.

**3. Função que envia** — em **Edge Functions → Deploy a new function → Via Editor**:
- nome: `notificar`
- cole todo o conteúdo de `supabase/functions/notificar/index.ts` e clique em **Deploy**
- abra a função e **desligue "Verify JWT"** (Enforce JWT Verification). A função se protege
  sozinha com o segredo `AZOTH_CRON_SECRET`.

**4. Segredos** — em **Edge Functions → Secrets**, crie:

| Nome | Valor |
|---|---|
| `VAPID_PUBLIC_KEY` | a chave pública (a mesma que está no final do `002_notificacoes.sql`) |
| `VAPID_PRIVATE_KEY` | a chave privada (**nunca** coloque no GitHub) |
| `AZOTH_CRON_SECRET` | uma senha longa qualquer, só para o agendamento |
| `VAPID_CONTATO` | `mailto:seu-email@exemplo.com` (opcional) |

> Para gerar um par de chaves novo: `npx web-push generate-vapid-keys`. Se trocar as chaves,
> atualize também o valor `publica_vapid` na tabela `az_config`; os aparelhos precisam ativar de novo.

**5. Agendamento** — no SQL Editor (troque `SEU-PROJETO` e `SEU-SEGREDO`):

```sql
select cron.schedule('azoth-notificar', '*/10 * * * *', $$
  select net.http_post(
    url := 'https://SEU-PROJETO.supabase.co/functions/v1/notificar',
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-azoth-cron', 'SEU-SEGREDO'),
    body := '{}'::jsonb
  );
$$);
```

Para conferir se está rodando: `select * from cron.job_run_details order by start_time desc limit 5;`
e, na função `notificar`, a aba **Logs** (mostra quantas notificações foram enviadas).

## Publicar um aviso de atualização

```sql
insert into public.avisos (titulo, corpo)
values ('Novidade no Azoth', 'Chegaram novas lições de Astrologia!');
```

Em até 10 minutos, quem deixou "Atualizações do Azoth" ligado recebe a notificação.

# Ofensiva

- Conta **1 dia** para cada dia do calendário com pelo menos uma atividade que dê XP.
- A cada **7 dias seguidos** a pessoa ganha **1 escudo** (no máximo 2). O escudo salva
  automaticamente um dia perdido; sem escudo, a ofensiva volta a zero.
- Recompensas (XP bônus + insígnia, uma vez cada): 15 dias (+150 XP, Chama Constante),
  30 (+300, Lua Completa), 60 (+600, Dois Ciclos), 100 (+1000, Centúria Arcana),
  180 (+1800, Meio Sol) e 365 (+3650, Roda do Ano). Os valores ficam em `AZ_OF_MARCOS`,
  no `src/mistica-app.jsx`.
- O painel da ofensiva fica no topo do **Scoreboard**.

# Planos de assinatura

Rode `supabase/migrations/003_planos.sql` no SQL Editor. Toda conta começa no plano **Viajante**.

| | Viajante | Iniciado | Adepto | Magister |
|---|---|---|---|---|
| Lições (Tarot, Cabala, Astrologia) | 1ª unidade | 3 primeiras unidades | tudo | tudo |
| Chamas por dia | 20 | 50 | sem limite | sem limite |
| Desafios por matéria | 3 primeiros | 10 primeiros | todos | todos |
| Avaliação final e certificados | — | — | ✓ | ✓ |
| Grimórios | — | ✓ | ✓ | ✓ |
| Tiragens | — | ✓ | ✓ | ✓ |
| Cartas | 22 Arcanos Maiores (Rider-Waite) | Rider-Waite completo | todos os baralhos | todos os baralhos |

Os limites ficam em `AZ_LIMITES`, no `src/mistica-app.jsx`. O servidor também confere o plano na
emissão de certificados.

Enquanto o pagamento não estiver ligado, o plano é definido no SQL Editor:

```sql
-- plano sem data para acabar
update public.profiles set plano = 'magister'
 where id = (select id from auth.users where email = 'seu-email@exemplo.com');

-- plano por 30 dias (depois volta sozinho para Viajante)
update public.profiles set plano = 'adepto', plano_ate = now() + interval '30 days'
 where username = 'fulano';

-- ver o plano de todos
select username, plano, plano_ate from public.profiles order by created_at;
```

## Exclusão de conta (Google Play e App Store exigem)

Rode `supabase/migrations/005_excluir_conta.sql` no **SQL Editor**, uma vez, **depois do 004**. Ele pode ser rodado de novo sem problema.

O que acontece quando alguém exclui a conta em **Perfil → Preferências → Excluir minha conta**:

1. O app avisa: “Se você assina um plano da loja, cancele a assinatura na loja antes de excluir.” Quem tem assinatura ativa da App Store ou do Google Play é bloqueado até cancelar. Contas **admin** não podem ser excluídas pelo app.
2. A pessoa confirma a identidade: digital ou rosto do aparelho. Se o aparelho não tiver biometria, confirma com a senha. Quem só entra com o Google entra de novo pelo Google.
3. A pessoa digita a palavra **excluir** e responde **Sim** à pergunta final.
4. O servidor apaga o login, o perfil, o progresso, os certificados, os salvos e as notificações. Postagens, comentários, denúncias e votos ficam **anônimos** (“Conta excluída”). O mesmo e-mail pode criar uma conta nova depois.

Para marcar uma assinatura comprada na loja (isso será feito automaticamente quando a cobrança das lojas for ligada):

```sql
update public.profiles set assinatura_loja = 'appstore', assinatura_ativa = true where username = 'fulano';
-- quando a pessoa cancelar:
update public.profiles set assinatura_ativa = false where username = 'fulano';
```

Contagem de contas excluídas (sem nenhum dado pessoal): `select count(*) from public.az_exclusoes;`

As lojas também pedem um **link na web** para pedir a exclusão sem instalar o app. O próprio site (GitHub Pages) serve: a pessoa entra e usa Preferências → Excluir minha conta.
