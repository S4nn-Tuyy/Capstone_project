import type { SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2";

type ServiceAccount = {
  project_id: string;
  client_email: string;
  private_key: string;
};

type WebPush = {
  title: string;
  body: string;
  data: Record<string, string>;
};

type DeviceRegistration = {
  id: string;
  fid: string;
};

const oauthUrl = "https://oauth2.googleapis.com/token";
const webUrl = Deno.env.get("WESBAR_WEB_URL") ??
  "https://s4nn-tuyy.github.io/Capstone_project/";

let cachedAccessToken: string | undefined;
let cachedAccessTokenExpiresAt = 0;

function encodeBase64Url(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replaceAll("+", "-").replaceAll("/", "_").replace(/=+$/, "");
}

function encodeJson(value: unknown): string {
  return encodeBase64Url(new TextEncoder().encode(JSON.stringify(value)));
}

function decodePrivateKey(pem: string): Uint8Array {
  const encoded = pem
    .replaceAll("\\n", "\n")
    .replace("-----BEGIN PRIVATE KEY-----", "")
    .replace("-----END PRIVATE KEY-----", "")
    .replace(/\s/g, "");
  return Uint8Array.from(atob(encoded), (character) => character.charCodeAt(0));
}

function readServiceAccount(): ServiceAccount | null {
  const raw = Deno.env.get("FIREBASE_SERVICE_ACCOUNT_JSON");
  if (!raw) return null;

  try {
    const account = JSON.parse(raw) as Partial<ServiceAccount>;
    if (!account.project_id || !account.client_email || !account.private_key) {
      console.error("Firebase service account secret is missing required fields");
      return null;
    }
    return account as ServiceAccount;
  } catch {
    console.error("Firebase service account secret is not valid JSON");
    return null;
  }
}

async function getAccessToken(account: ServiceAccount): Promise<string> {
  if (cachedAccessToken && cachedAccessTokenExpiresAt > Date.now() + 60_000) {
    return cachedAccessToken;
  }

  const now = Math.floor(Date.now() / 1000);
  const unsigned = `${encodeJson({ alg: "RS256", typ: "JWT" })}.${encodeJson({
    iss: account.client_email,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: oauthUrl,
    iat: now,
    exp: now + 3600,
  })}`;
  const privateKey = await crypto.subtle.importKey(
    "pkcs8",
    decodePrivateKey(account.private_key),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    privateKey,
    new TextEncoder().encode(unsigned),
  );
  const assertion = `${unsigned}.${encodeBase64Url(new Uint8Array(signature))}`;
  const response = await fetch(oauthUrl, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  const result = await response.json();
  if (!response.ok || typeof result.access_token !== "string") {
    throw new Error(`Firebase OAuth token request failed (${response.status})`);
  }

  cachedAccessToken = result.access_token;
  cachedAccessTokenExpiresAt = Date.now() + Number(result.expires_in ?? 3600) * 1000;
  return cachedAccessToken;
}

async function sendToDevice(
  admin: SupabaseClient,
  account: ServiceAccount,
  accessToken: string,
  device: DeviceRegistration,
  push: WebPush,
): Promise<boolean> {
  const response = await fetch(
    `https://fcm.googleapis.com/v1/projects/${account.project_id}/messages:send`,
    {
      method: "POST",
      headers: {
        Authorization: `Bearer ${accessToken}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        message: {
          fid: device.fid,
          notification: { title: push.title, body: push.body },
          data: push.data,
          webpush: {
            fcm_options: { link: webUrl },
            notification: { icon: new URL("icons/Icon-192.png", webUrl).toString() },
          },
        },
      }),
    },
  );

  if (response.ok) return true;

  let errorBody: Record<string, unknown> = {};
  try {
    errorBody = await response.json();
  } catch {
    // The status code is enough to record a non-delivery.
  }
  const fcmError = errorBody.error as Record<string, unknown> | undefined;
  const details = fcmError?.details as Array<Record<string, unknown>> | undefined;
  const unregistered = fcmError?.status === "NOT_FOUND" ||
    details?.some((detail) => detail.errorCode === "UNREGISTERED") === true;
  if (unregistered) {
    await admin.from("fcm_token").delete().eq("id", device.id);
  }
  console.warn("FCM web push was not accepted", response.status, fcmError?.status ?? "unknown");
  return false;
}

export async function sendWebPushToProfiles(
  admin: SupabaseClient,
  profileIds: string[],
  push: WebPush,
): Promise<void> {
  const account = readServiceAccount();
  if (!account) {
    console.warn("FCM web push is not configured; skipping delivery");
    return;
  }

  const uniqueProfileIds = [...new Set(profileIds.filter((id) => id.length > 0))];
  if (uniqueProfileIds.length === 0) return;

  try {
    const devices: DeviceRegistration[] = [];
    for (let offset = 0; offset < uniqueProfileIds.length; offset += 100) {
      const batch = uniqueProfileIds.slice(offset, offset + 100);
      const { data, error } = await admin
        .from("fcm_token")
        .select("id, token")
        .eq("platform", "web")
        .in("profile_id", batch);
      if (error) throw new Error("Could not load push recipients");
      const registrations = (data ?? []) as Array<{ id: string; token: string }>;
      devices.push(...registrations.map((row) => ({
        id: row.id,
        fid: row.token,
      })));
    }

    if (devices.length === 0) return;
    const accessToken = await getAccessToken(account);
    let delivered = 0;
    for (let offset = 0; offset < devices.length; offset += 20) {
      const batch = devices.slice(offset, offset + 20);
      const results = await Promise.all(batch.map((device) =>
        sendToDevice(admin, account, accessToken, device, push).catch((error) => {
          console.warn("FCM web push request failed", error instanceof Error ? error.message : "unknown error");
          return false;
        })
      ));
      delivered += results.filter(Boolean).length;
    }
    console.info("FCM web push delivery attempts finished", {
      recipients: devices.length,
      accepted: delivered,
    });
  } catch (error) {
    console.error("FCM web push delivery failed", error instanceof Error ? error.message : "unknown error");
  }
}
