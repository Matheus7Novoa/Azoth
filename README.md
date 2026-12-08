# Azoth

App de estudo de Tarot, Cabala, Astrologia e demais artes ocultas, no estilo Duolingo.
Todo o app é um único componente React (`src/mistica-app.jsx`). O script de build
transforma esse arquivo em uma página única (`docs/index.html`) que roda em qualquer
navegador, sem servidor.

## Estrutura

| Pasta / arquivo | O que é |
|---|---|
| `src/mistica-app.jsx` | **O código do app.** É aqui que você edita. |
| `template/shell.html` | A "casca" da página: React, ícones, fontes e estilos base. O build injeta o app no marcador `/*__AZOTH_APP__*/`. |
| `template/backend.js` | Ligação com o servidor (Supabase): contas, progresso, fórum, ranking e certificados. Injetado no marcador `/*__AZOTH_BACKEND__*/`. |
| `config.js` | **Endereço e chave pública do seu projeto Supabase.** Sem preencher, o app funciona só no aparelho. |
| `supabase/migrations/` | O banco de dados (tabelas, regras de segurança e funções). Veja **BACKEND.md**. |
| `assets/` | Imagens em alta resolução (artes dos grimórios, biblioteca etc.). |
| `docs/` | Resultado do build: `index.html` + `assets/`. É o que vai para o GitHub Pages. |
| `dados/correspondencias/` | Correspondências Tarot × Cabala (Thoth, Visconti-Sforza, Grand Etteilla), relatório e testes. |
| `scripts/build.mjs` | Gera `docs/index.html` a partir de `src/`. |
| `scripts/dev.mjs` | Servidor local que refaz o build sempre que você salva. |
| `.github/workflows/pages.yml` | Publica automaticamente no GitHub Pages a cada push. |

## Servidor (contas, fórum, ranking, certificados)

O passo a passo para ligar o backend está em **[BACKEND.md](BACKEND.md)**.

## Rodar no seu computador

1. Instale o [Node.js](https://nodejs.org) (versão 20 ou mais nova).
2. Na pasta do projeto:
   ```bash
   npm install
   npm run dev
   ```
3. Abra **http://localhost:5173**.
4. Edite `src/mistica-app.jsx`, salve e atualize a página do navegador.

Para testar no celular, deixe o computador e o celular na mesma rede Wi-Fi e abra
`http://<IP-do-computador>:5173` no celular.

Só gerar o arquivo final, sem servidor: `npm run build`.

## Publicar no GitHub

1. Crie um repositório novo no GitHub (por exemplo `azoth-app`).
2. Envie os arquivos. Pelo terminal:
   ```bash
   git init
   git add .
   git commit -m "Primeira versão do Azoth"
   git branch -M main
   git remote add origin https://github.com/SEU-USUARIO/azoth-app.git
   git push -u origin main
   ```
   (Ou arraste a pasta inteira em **Add file → Upload files** no site do GitHub.)
3. No repositório, vá em **Settings → Pages** e, em **Source**, escolha **GitHub Actions**.
4. A cada `git push`, a aba **Actions** gera e publica o app. O endereço fica em
   `https://SEU-USUARIO.github.io/azoth-app/`.

Alternativa sem Actions: em **Settings → Pages**, escolha **Deploy from a branch**,
branch `main`, pasta `/docs`. Nesse caso, rode `npm run build` antes de cada commit.

## Dicas para desenvolver

- **Ir direto a uma tela:** no console do navegador, `window.__irPara("grimorio")`,
  `__irPara("cabala")`, `__irPara("astro_transitos")` etc. Os nomes das telas estão
  nas condições `screen === "..."` do componente `App`.
- **Dados do usuário** (progresso, anotações, mapa astral) ficam no `localStorage`
  do navegador, pelo objeto `azMem`. Para começar do zero, limpe os dados do site.
- **Imagens:** as artes pequenas ficam embutidas no código (`data:image/webp;base64,...`).
  As versões nítidas ficam em `assets/` e são referenciadas pelo campo `hi`.
  Se uma imagem de `assets/` faltar, o app mostra a versão embutida.
- **Paleta oficial** (`AZ_PAL`): use sempre essas cores nas telas novas.
- **Testes das correspondências:** `npm run test:correspondencias`.

## Pendências conhecidas

- Fórum: reformular para o formato desejado.
- Cartas dos baralhos novos (Sola-Busca, Visconti-Sforza, Grand Etteilla e Arcanos
  Menores do Thoth): faltam as imagens.
- Grimório de Rituais: falta a arte do livro aberto.
- 22 imagens em alta resolução não vieram nesta exportação (listadas em
  `assets/FALTANDO.txt`): os mosaicos de zoom das cartas de Marselha, Rider-Waite e
  Thoth, e as versões nítidas de alguns cabeçalhos. O app usa as versões embutidas no
  lugar; para o zoom nítido, gere os arquivos com esses nomes e coloque em `assets/`.
- O botão "Baixar" do grimório e certificados funciona aqui no GitHub Pages (no
  visualizador do Claude ele era bloqueado).
