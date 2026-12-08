/* Testes das correspondências cabalísticas (AZOTH). Executar: node testes_correspondencias.cjs
   Lê os três JSON desta pasta e confere as regras da especificação "AZOTH — Tarot × Cabala em três baralhos". */
const fs = require("fs"), path = require("path");
const ler = (n) => JSON.parse(fs.readFileSync(path.join(__dirname, `correspondencias_${n}.json`), "utf8")).cartas;
const CAMINHOS = { 11: "א", 12: "ב", 13: "ג", 14: "ד", 15: "ה", 16: "ו", 17: "ז", 18: "ח", 19: "ט", 20: "י", 21: "כ", 22: "ל", 23: "מ", 24: "נ", 25: "ס", 26: "ע", 27: "פ", 28: "צ", 29: "ק", 30: "ר", 31: "ש", 32: "ת" };
const SEFIROT = ["keter", "chokma", "bina", "chesed", "gevura", "tiferet", "netzach", "hod", "yesod", "malkhut"];
let ok = 0, falhas = [];
const t = (nome, cond) => { if (cond) ok++; else falhas.push(nome); };
const relatorio = {};
for (const d of ["thoth", "visconti_sforza", "grand_etteilla"]) {
  const c = ler(d), ids = new Set(c.map((x) => x.card_id));
  t(`${d}: 78 registros`, c.length === 78); t(`${d}: sem duplicatas`, ids.size === 78);
  for (const x of c) for (const k of x.correspondences) {
    if (k.tree_path_id != null) t(`${d} ${x.card_id}: caminho existe e letra confere`, CAMINHOS[k.tree_path_id] === k.hebrew_letter);
    if (k.sephirah_id != null) t(`${d} ${x.card_id}: sefirá existe`, SEFIROT.includes(k.sephirah_id));
    if (k.review_status === "verified") t(`${d} ${x.card_id}: verificada tem fonte`, k.source_references.length > 0);
  }
  const cs = c.flatMap((x) => x.correspondences);
  relatorio[d] = { verificadas: cs.filter((k) => k.review_status === "verified" && k.relationship_type !== "none").length, pendentes: cs.filter((k) => k.review_status === "pending" && k.relationship_type !== "none").length, sem_correspondencia: cs.filter((k) => k.relationship_type === "none").length };
}
// Thoth
const th = ler("thoth"), M = th.filter((x) => /^M\d+$/.test(x.card_id)), num = th.filter((x) => /^m\d-\d$/.test(x.card_id)), corte = th.filter((x) => /^m\d-1\d$/.test(x.card_id));
t("thoth: 22 trunfos", M.length === 22); t("thoth: 40 numeradas", num.length === 40); t("thoth: 16 figuras", corte.length === 16);
const por = (id) => th.find((x) => x.card_id === id).correspondences[0];
t("thoth: Imperador = Tzaddi (צ), caminho 28", por("M4").hebrew_letter === "צ" && por("M4").tree_path_id === 28);
t("thoth: Estrela = He (ה), caminho 15", por("M17").hebrew_letter === "ה" && por("M17").tree_path_id === 15);
t("thoth: títulos próprios", ["Adjustment", "Lust", "Art", "The Aeon", "The Universe"].every((n) => M.some((x) => x.original_name === n)));
t("thoth: sistema crowley_thoth, sem golden_dawn", th.every((x) => x.correspondences.every((k) => k.system_id === "crowley_thoth")));
t("thoth: 22 letras distintas nos trunfos", new Set(M.map((x) => x.correspondences[0].hebrew_letter)).size === 22);
for (const x of num) t(`thoth ${x.card_id}: valor → sefirá`, x.correspondences[0].sephirah_id === SEFIROT[Number(x.card_id.split("-")[1])] && x.correspondences[0].hebrew_letter === null);
for (const x of corte) t(`thoth ${x.card_id}: corte sem letra-caminho`, x.correspondences[0].hebrew_letter === null && x.correspondences[0].tree_path_id === null);
// Visconti
const vs = ler("visconti_sforza");
t("visconti: nenhuma correspondência apresentada como do próprio baralho", vs.every((x) => x.correspondences.every((k) => k.historicity !== "deck_system" && k.system_id === "modern_comparative")));
t("visconti: trunfos sem letra nem caminho", vs.filter((x) => x.card_id[0] === "M").every((x) => x.correspondences[0].hebrew_letter === null && x.correspondences[0].tree_path_id === null));
t("visconti: 4 posições reconstruídas", ["M15", "M16", "m2-2", "m3-11"].every((id) => vs.find((x) => x.card_id === id).historical_status === "reconstructed") && vs.filter((x) => x.historical_status === "reconstructed").length === 4);
// Etteilla
const et = ler("grand_etteilla");
t("etteilla: numeração original 1–78 preservada, em ordem", et.every((x, i) => x.original_number === i + 1 && x.card_id === `E${i + 1}`));
t("etteilla: nenhuma letra, caminho ou sefirá", et.every((x) => x.correspondences.every((k) => k.hebrew_letter === null && k.tree_path_id === null && k.sephirah_id === null && k.relationship_type === "none")));
t("etteilla: estado explícito de não estabelecida", et.every((x) => /não estabelecida/.test(x.correspondences[0].review_notes)));
console.log(`${ok} verificações passaram, ${falhas.length} falharam.`); if (falhas.length) console.log("Falhas:\n- " + falhas.join("\n- "));
console.log("Relatório por baralho:", JSON.stringify(relatorio, null, 1));
process.exit(falhas.length ? 1 : 0);
