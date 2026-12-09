// AZOTH · Edge Function "notificar"
// Roda a cada 10 minutos (agendada pelo pg_cron, veja BACKEND.md). Pergunta ao banco quem deve
// ser avisado agora (az_alvos_notificacao) e envia as notificações push para os aparelhos.
//
// Segredos necessários (Edge Functions → Secrets):
//   VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY  – o par de chaves das notificações
//   AZOTH_CRON_SECRET                    – senha que só o agendamento conhece
//   VAPID_CONTATO (opcional)             – ex.: mailto:voce@exemplo.com
// SUPABASE_URL e SUPABASE_SERVICE_ROLE_KEY já existem automaticamente.
import webpush from "npm:web-push@3.6.7";
import { createClient } from "npm:@supabase/supabase-js@2";

Deno.serve(async (req) => {
  if (req.headers.get("x-azoth-cron") !== Deno.env.get("AZOTH_CRON_SECRET")) {
    return new Response("não autorizado", { status: 401 });
  }
  webpush.setVapidDetails(
    Deno.env.get("VAPID_CONTATO") ?? "mailto:contato@azoth.app",
    Deno.env.get("VAPID_PUBLIC_KEY")!,
    Deno.env.get("VAPID_PRIVATE_KEY")!,
  );
  const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
    auth: { persistSession: false },
  });

  const { data: alvos, error } = await sb.rpc("az_alvos_notificacao");
  if (error) return new Response("erro no banco: " + error.message, { status: 500 });

  let enviados = 0, expirados = 0, falhas = 0;
  await Promise.all((alvos ?? []).map(async (a: { endpoint: string; p256dh: string; auth: string; titulo: string; corpo: string; tag: string }) => {
    try {
      await webpush.sendNotification(
        { endpoint: a.endpoint, keys: { p256dh: a.p256dh, auth: a.auth } },
        JSON.stringify({ titulo: a.titulo, corpo: a.corpo, tag: a.tag }),
        { TTL: 60 * 60 * 6 },
      );
      enviados++;
    } catch (e) {
      const status = (e as { statusCode?: number }).statusCode;
      if (status === 404 || status === 410) { expirados++; await sb.rpc("az_push_expirado", { p_endpoint: a.endpoint }); }
      else { falhas++; console.error("falha ao enviar", status, (e as Error).message); }
    }
  }));

  return new Response(JSON.stringify({ enviados, expirados, falhas }), { headers: { "Content-Type": "application/json" } });
});
