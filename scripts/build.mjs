// Gera docs/index.html (o app completo em um arquivo) a partir de src/mistica-app.jsx
// e copia as imagens de assets/ para docs/assets/.
import { readFileSync, writeFileSync, mkdirSync, readdirSync, copyFileSync, existsSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import ts from "typescript";

const raiz = join(dirname(fileURLToPath(import.meta.url)), "..");

export function build() {
  const t0 = Date.now();
  let src = readFileSync(join(raiz, "src/mistica-app.jsx"), "utf8");

  // 1) tira os imports (React e os ícones já vêm do shell como variáveis globais)
  const fimImports = src.indexOf('} from "lucide-react";');
  if (fimImports < 0) throw new Error('Não encontrei o bloco de import do "lucide-react" em src/mistica-app.jsx');
  src = src.slice(src.indexOf("\n", fimImports) + 1);
  src = src.replace("export default function App", "function App");

  // 2) JSX -> JavaScript
  const out = ts.transpileModule(src, {
    fileName: "app.jsx",
    reportDiagnostics: true,
    compilerOptions: { jsx: ts.JsxEmit.React, target: ts.ScriptTarget.ES2019, module: ts.ModuleKind.ES2020, allowJs: true },
  });
  const erros = (out.diagnostics || []).filter((d) => d.category === ts.DiagnosticCategory.Error);
  if (erros.length) {
    for (const d of erros.slice(0, 10)) {
      const pos = d.file && d.start != null ? d.file.getLineAndCharacterOfPosition(d.start) : null;
      console.error(`ERRO${pos ? ` (linha ${pos.line + 1})` : ""}: ${ts.flattenDiagnosticMessageText(d.messageText, "\n")}`);
    }
    throw new Error("Corrija os erros acima em src/mistica-app.jsx");
  }
  const js = out.outputText.replace('"use strict";\n', "").trimEnd()
    + '\nReactDOMClient.createRoot(document.getElementById("root")).render(React.createElement(App));\n';

  // 3) injeta no shell
  const shell = readFileSync(join(raiz, "template/shell.html"), "utf8");
  if (!shell.includes("/*__AZOTH_APP__*/")) throw new Error("template/shell.html perdeu o marcador /*__AZOTH_APP__*/");
  if (!shell.includes("/*__AZOTH_BACKEND__*/")) throw new Error("template/shell.html perdeu o marcador /*__AZOTH_BACKEND__*/");
  const backend = readFileSync(join(raiz, "template/backend.js"), "utf8");
  const html = shell.replace("/*__AZOTH_BACKEND__*/\n", () => backend).replace("/*__AZOTH_APP__*/\n", () => js);

  mkdirSync(join(raiz, "docs/assets"), { recursive: true });
  writeFileSync(join(raiz, "docs/index.html"), html);
  if (existsSync(join(raiz, "assets"))) for (const f of readdirSync(join(raiz, "assets"))) copyFileSync(join(raiz, "assets", f), join(raiz, "docs/assets", f));
  writeFileSync(join(raiz, "docs/.nojekyll"), "");
  if (existsSync(join(raiz, "config.js"))) copyFileSync(join(raiz, "config.js"), join(raiz, "docs/config.js"));
  // notificações e "adicionar à tela de início": service worker, manifesto e ícones
  for (const f of ["sw.js", "manifest.webmanifest", "icone-192.png", "icone-512.png"]) copyFileSync(join(raiz, "template", f), join(raiz, "docs", f));
  console.log(`✔ docs/index.html gerado (${(html.length / 1048576).toFixed(1)} MB) em ${Date.now() - t0} ms`);
}

if (process.argv[1] && fileURLToPath(import.meta.url) === process.argv[1]) {
  try { build(); } catch (e) { console.error(e.message); process.exit(1); }
}
