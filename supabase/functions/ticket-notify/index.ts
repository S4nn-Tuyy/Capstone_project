import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { sendWebPushToProfiles } from "../_shared/fcm.ts";

declare const EdgeRuntime: {
  waitUntil(promise: Promise<unknown>): void;
};

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Content-Type": "application/json",
};

const uuidPattern = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

type TicketHistory = {
  id: string;
  tiket_id: string;
  actor_id: string | null;
  aksi: "dibuat" | "status" | "eskalasi";
  level_sesudah: "rt" | "rw" | null;
};

type Ticket = {
  id: string;
  pelapor_id: string | null;
  rt_id: string;
};

type PushGroup = {
  profileIds: string[];
  title: string;
  body: string;
};

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status, headers: corsHeaders });
}

async function verifiedManagers(
  admin: ReturnType<typeof createClient>,
  role: "pengurus_rt" | "pengurus_rw" | "admin",
  rtId?: string,
): Promise<string[]> {
  let query = admin
    .from("profiles")
    .select("id")
    .eq("role", role)
    .eq("verification_status", "terverifikasi");
  if (rtId) query = query.eq("rt_id", rtId);

  const { data, error } = await query;
  if (error) throw new Error("Could not load ticket notification recipients");
  return ((data ?? []) as Array<{ id: string }>).map((row) => row.id);
}

async function pushGroupsForEvent(
  admin: ReturnType<typeof createClient>,
  history: TicketHistory,
  ticket: Ticket,
): Promise<PushGroup[]> {
  if (history.aksi === "dibuat") {
    const managers = await verifiedManagers(admin, "pengurus_rt", ticket.rt_id);
    return managers.length === 0 ? [] : [{
      profileIds: managers,
      title: "Tiket layanan baru",
      body: "Ada tiket layanan baru yang perlu ditinjau. Buka Wesbar untuk melihat detail.",
    }];
  }

  if (history.aksi === "status") {
    if (!ticket.pelapor_id || ticket.pelapor_id === history.actor_id) return [];
    return [{
      profileIds: [ticket.pelapor_id],
      title: "Pembaruan tiket layanan",
      body: "Status tiket layananmu diperbarui. Buka Wesbar untuk melihat detail.",
    }];
  }

  if (history.aksi === "eskalasi" && history.level_sesudah === "rw") {
    const [rwManagers, admins] = await Promise.all([
      verifiedManagers(admin, "pengurus_rw"),
      verifiedManagers(admin, "admin"),
    ]);
    const groups: PushGroup[] = [];
    if (ticket.pelapor_id && ticket.pelapor_id !== history.actor_id) {
      groups.push({
        profileIds: [ticket.pelapor_id],
        title: "Pembaruan tiket layanan",
        body: "Tiket layananmu diteruskan untuk tindak lanjut. Buka Wesbar untuk melihat detail.",
      });
    }
    const managers = [...new Set([...rwManagers, ...admins])].filter((id) =>
      id !== history.actor_id
    );
    if (managers.length > 0) {
      groups.push({
        profileIds: managers,
        title: "Tiket layanan perlu tindak lanjut",
        body: "Ada tiket layanan yang diteruskan ke tingkat RW. Buka Wesbar untuk melihat detail.",
      });
    }
    return groups;
  }

  return [];
}

async function sendTicketPush(
  admin: ReturnType<typeof createClient>,
  groups: PushGroup[],
  historyId: string,
): Promise<void> {
  for (const group of groups) {
    await sendWebPushToProfiles(admin, group.profileIds, {
      title: group.title,
      body: group.body,
      data: { type: "ticket" },
    });
  }
  console.info("Ticket push attempt finished", { history_id: historyId });
}

Deno.serve(async (request: Request) => {
  if (request.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (request.method !== "POST") return jsonResponse({ error: "Method not allowed" }, 405);

  const authorization = request.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) {
    return jsonResponse({ error: "Authentication required" }, 401);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const publishableKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !publishableKey || !serviceRoleKey) {
    console.error("Required Supabase Edge Function secrets are unavailable");
    return jsonResponse({ error: "Server configuration error" }, 500);
  }

  const caller = createClient(supabaseUrl, publishableKey, {
    global: { headers: { Authorization: authorization } },
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: userData, error: authError } = await caller.auth.getUser();
  if (authError || !userData.user) return jsonResponse({ error: "Invalid session" }, 401);

  let body: { history_id?: unknown };
  try {
    body = await request.json();
  } catch {
    return jsonResponse({ error: "Invalid JSON body" }, 400);
  }
  if (typeof body.history_id !== "string" || !uuidPattern.test(body.history_id)) {
    return jsonResponse({ error: "history_id must be a UUID" }, 400);
  }

  if (!Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON")) {
    console.warn("FCM web push is not configured; skipping ticket notification");
    return jsonResponse({ notification: "not_configured" }, 202);
  }

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: historyData, error: historyError } = await admin
    .from("tiket_riwayat")
    .select("id, tiket_id, actor_id, aksi, level_sesudah")
    .eq("id", body.history_id)
    .maybeSingle();
  if (historyError) {
    console.error("Could not load ticket history event", historyError.message);
    return jsonResponse({ error: "Could not load ticket event" }, 500);
  }
  const history = historyData as TicketHistory | null;
  if (!history) return jsonResponse({ error: "Ticket event not found" }, 404);
  if (history.actor_id !== userData.user.id) {
    return jsonResponse({ error: "Ticket event is not owned by caller" }, 403);
  }
  if (!["dibuat", "status", "eskalasi"].includes(history.aksi)) {
    return jsonResponse({ error: "Unsupported ticket event" }, 400);
  }

  const { data: ticketData, error: ticketError } = await admin
    .from("tiket")
    .select("id, pelapor_id, rt_id")
    .eq("id", history.tiket_id)
    .maybeSingle();
  if (ticketError) {
    console.error("Could not load ticket for push notification", ticketError.message);
    return jsonResponse({ error: "Could not load ticket" }, 500);
  }
  const ticket = ticketData as Ticket | null;
  if (!ticket) return jsonResponse({ error: "Ticket not found" }, 404);
  if (history.aksi === "dibuat" && ticket.pelapor_id !== userData.user.id) {
    return jsonResponse({ error: "Only the ticket reporter can request this event" }, 403);
  }

  let groups: PushGroup[];
  try {
    groups = await pushGroupsForEvent(admin, history, ticket);
  } catch (error) {
    console.error("Could not prepare ticket notification", error instanceof Error ? error.message : "unknown error");
    return jsonResponse({ error: "Could not prepare ticket notification" }, 500);
  }
  if (groups.length === 0) return jsonResponse({ notification: "no_recipients" }, 202);

  const { error: claimError } = await admin
    .from("tiket_push_attempts")
    .insert({ riwayat_id: history.id });
  if (claimError?.code === "23505") {
    return jsonResponse({ notification: "already_attempted" }, 202);
  }
  if (claimError) {
    console.error("Could not claim ticket push attempt", claimError.message);
    return jsonResponse({ error: "Could not record ticket notification" }, 500);
  }

  EdgeRuntime.waitUntil(sendTicketPush(admin, groups, history.id));
  return jsonResponse({ notification: "queued" }, 202);
});
