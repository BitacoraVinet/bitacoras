// Edge Function "invitar": solo el administrador puede invitar.
// Guarda el permiso y envía el correo de invitación (la persona crea su contraseña al abrirlo).
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const ADMIN = "crodriguez@vinet.co.cr";
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};
const json = (o: unknown, status = 200) =>
  new Response(JSON.stringify(o), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const token = (req.headers.get("Authorization") ?? "").replace("Bearer ", "");
    const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);

    const { data: { user } } = await admin.auth.getUser(token);
    if (!user || (user.email ?? "").toLowerCase() !== ADMIN) return json({ error: "Solo el administrador puede invitar." }, 403);

    const { correo, rol, redirectTo } = await req.json();
    const mail = String(correo ?? "").trim().toLowerCase();
    if (!/^[a-z0-9._+-]+@[a-z0-9.-]+\.[a-z]{2,}$/.test(mail)) return json({ error: "Correo no válido." }, 400);
    if (!["editor", "lector"].includes(rol)) return json({ error: "Permiso no válido." }, 400);

    const { error: e1 } = await admin.from("accesos").upsert({ id: mail, d: { rol } });
    if (e1) return json({ error: e1.message }, 500);

    const { error: e2 } = await admin.auth.admin.inviteUserByEmail(mail, { redirectTo });
    if (e2) {
      // Si la persona ya tiene cuenta, el permiso queda guardado y puede ingresar con su contraseña.
      if (/already|registered|exists/i.test(e2.message)) return json({ ok: true, aviso: "Ya tenía cuenta; el permiso quedó actualizado." });
      return json({ error: e2.message }, 500);
    }
    return json({ ok: true });
  } catch (e) {
    return json({ error: String(e) }, 500);
  }
});
