// Coloca os dicionários de i18n/*.json dentro de src/mistica-app.jsx (comprimidos), entre os marcadores AZ_I18N.
// Uso: node scripts/i18n-embed.mjs   (depois: npm run build)
import { readFileSync, writeFileSync, readdirSync } from "node:fs";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { deflateRawSync } from "node:zlib";
const raiz = join(dirname(fileURLToPath(import.meta.url)), "..");
const pacote = {};
for (const f of readdirSync(join(raiz, "i18n")).filter((n) => /^en-.+\.json$/.test(n)).sort()) {
  const nome = f.replace(/^en-|\.json$/g, "");
  const dic = JSON.parse(readFileSync(join(raiz, "i18n", f), "utf8"));
  pacote[nome] = deflateRawSync(Buffer.from(JSON.stringify(dic)), { level: 9 }).toString("base64");
  console.log(`  ${nome}: ${Object.keys(dic).length} textos`);
}
const arq = join(raiz, "src/mistica-app.jsx");
let src = readFileSync(arq, "utf8");
const ini = "/*<AZ_I18N>*/", fim = "/*</AZ_I18N>*/";
const a = src.indexOf(ini), b = src.indexOf(fim);
if (a < 0 || b < 0) throw new Error("Marcadores AZ_I18N não encontrados em src/mistica-app.jsx");
src = src.slice(0, a + ini.length) + "const AZ_I18N = " + JSON.stringify(pacote) + ";" + src.slice(b);
writeFileSync(arq, src);
console.log("✔ dicionários embutidos");
