// Servidor local: gera o app, abre em http://localhost:5173 e refaz a cada vez que
// você salvar src/mistica-app.jsx. Atualize a página do navegador para ver a mudança.
import { createServer } from "node:http";
import { readFile, stat } from "node:fs/promises";
import { watch } from "node:fs";
import { join, dirname, extname, normalize } from "node:path";
import { fileURLToPath } from "node:url";
import { build } from "./build.mjs";

const raiz = join(dirname(fileURLToPath(import.meta.url)), "..");
const docs = join(raiz, "docs");
const PORTA = Number(process.env.PORT || 5173);
const TIPOS = { ".html": "text/html; charset=utf-8", ".webp": "image/webp", ".png": "image/png", ".jpg": "image/jpeg", ".json": "application/json", ".js": "text/javascript", ".css": "text/css", ".svg": "image/svg+xml" };

const tentar = () => { try { build(); } catch (e) { console.error("✘ " + e.message); } };
tentar();

let espera = null;
watch(join(raiz, "src"), () => { clearTimeout(espera); espera = setTimeout(tentar, 150); });
watch(join(raiz, "template"), () => { clearTimeout(espera); espera = setTimeout(tentar, 150); });
watch(join(raiz, "config.js"), () => { clearTimeout(espera); espera = setTimeout(tentar, 150); });

const servidor = createServer(async (req, res) => {
  try {
    let p = decodeURIComponent(new URL(req.url, "http://x").pathname);
    if (p.endsWith("/")) p += "index.html";
    const arq = normalize(join(docs, p));
    if (!arq.startsWith(docs)) { res.writeHead(403).end(); return; }
    await stat(arq);
    res.writeHead(200, { "Content-Type": TIPOS[extname(arq)] || "application/octet-stream", "Cache-Control": "no-store" });
    res.end(await readFile(arq));
  } catch { res.writeHead(404).end("não encontrado"); }
});
servidor.on("error", (e) => { if (e.code === "EADDRINUSE") { console.error(`A porta ${PORTA} já está em uso. Feche o outro servidor ou rode com outra porta, por exemplo: PORT=5174 npm run dev`); process.exit(1); } throw e; });
servidor.listen(PORTA, () => console.log(`\nAzoth rodando em http://localhost:${PORTA}\nNo celular (mesma rede Wi-Fi): http://<IP-do-computador>:${PORTA}\n`));
