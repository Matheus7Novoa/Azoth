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

Depois de criar sua conta pelo app, rode no **SQL Editor** (troque o e-mail):

```sql
update public.profiles set role = 'admin'
 where id = (select id from auth.users where email = 'seu-email@exemplo.com');
```

Papéis: `membro` (padrão), `moderador` (pode ocultar postagens e suspender contas) e
`admin` (também promove moderadores).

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
