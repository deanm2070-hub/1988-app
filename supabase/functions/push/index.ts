// 1998 推播通知（Supabase Edge Function，名稱：push）
// GET  → 回傳推播公鑰（第一次執行時自動產生金鑰）
// POST {event_id} → 由資料庫在有人按「聯絡」時呼叫，發通知給工班或需求的主人
// 部署時請關閉「Verify JWT」。這裡不需要任何密鑰，伺服器金鑰由 Supabase 自動提供。
import webpush from "npm:web-push@3.6.7";
import { createClient } from "npm:@supabase/supabase-js@2.118.0";

const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, {
  auth: { persistSession: false },
});
const APP_URL = "https://deanm2070-hub.github.io/1988-app/";
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
};
const json = (b: unknown, status = 200) =>
  new Response(JSON.stringify(b), { status, headers: { ...cors, "Content-Type": "application/json" } });

let cached: { public_key: string; private_key: string } | null = null;
async function keys() {
  if (cached) return cached;
  let { data } = await sb.from("push_keys").select("public_key, private_key").eq("id", 1).maybeSingle();
  if (!data) {
    const k = webpush.generateVAPIDKeys();
    await sb.from("push_keys").upsert({ id: 1, public_key: k.publicKey, private_key: k.privateKey }, { onConflict: "id", ignoreDuplicates: true });
    ({ data } = await sb.from("push_keys").select("public_key, private_key").eq("id", 1).single());
  }
  cached = data!;
  return cached;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const k = await keys();
    if (req.method === "GET") return json({ publicKey: k.public_key });

    const { event_id } = await req.json().catch(() => ({}));
    if (!event_id) return json({ error: "missing event_id" }, 400);
    const { data: t, error } = await sb.rpc("push_target", { p_event: event_id });
    if (error) throw error;
    if (!t) return json({ sent: 0 });

    const { data: subs } = await sb.from("push_subs").select("endpoint, p256dh, auth").eq("user_id", t.user_id);
    webpush.setVapidDetails(APP_URL, k.public_key, k.private_key);
    const payload = JSON.stringify({ title: t.title, body: t.body, badge: t.unread, url: APP_URL + "#notify" });
    let sent = 0;
    for (const s of subs || []) {
      try {
        await webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, payload, { TTL: 86400 });
        sent++;
      } catch (e) {
        const code = (e as { statusCode?: number }).statusCode;
        if (code === 404 || code === 410) await sb.from("push_subs").delete().eq("endpoint", s.endpoint);
        else console.error("push failed", code, String(e));
      }
    }
    return json({ sent });
  } catch (e) {
    console.error(e);
    return json({ error: String(e) }, 500);
  }
});
