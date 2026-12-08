/* Configuração do servidor (Supabase).
   1. Crie o projeto em https://supabase.com
   2. Em Project Settings → API Keys, copie a "sb_publishable_LnCyQiXzRkdKDJR4lQyhgw_JhFWJVAo" (sb_publishable_...)
      e, em Data API (ou no botão "Connect"), a "https://aiydrqfgbhlosuiyulqb.supabase.co"
   3. Cole abaixo e rode "npm run build" (ou só suba este arquivo para docs/config.js)
   A publishable key (ou a antiga "anon") é pública por natureza: a segurança fica nas regras do banco (RLS).
   NUNCA coloque aqui a "secret key" (sb_secret_...) nem a antiga "service_role". */
window.AZ_SUPABASE = {
  url: "https://SEU-PROJETO.supabase.co",
  anonKey: "COLE_AQUI_A_PUBLISHABLE_KEY",   // sb_publishable_... (ou a antiga chave anon)
};
