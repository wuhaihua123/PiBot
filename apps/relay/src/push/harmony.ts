import type { PushRequest } from "@pibot/link/room";
import { readJson } from "./body.ts";
import type { ExpoResult } from "./expo.ts";

const HARMONY_PREFIX = "HarmonyPushToken[";
const HARMONY_PUSH_BASE = "https://push-api.cloud.huawei.com/v3";
const DEFAULT_TOKEN_URI = "https://oauth-login.cloud.huawei.com/oauth2/v3/token";
const JWT_TTL_SECONDS = 3600;
const JWT_REFRESH_BUFFER_MS = 300_000;

export interface HarmonyServiceAccount {
  project_id: string;
  key_id: string;
  sub_account: string;
  private_key: string;
  token_uri?: string;
}

interface CachedJwt {
  cacheKey: string;
  token: string;
  expiresAtMs: number;
}

let cachedJwt: CachedJwt | null = null;

function base64UrlEncode(bytes: Uint8Array): string {
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/g, "");
}

function base64UrlJson(value: Record<string, unknown>): string {
  return base64UrlEncode(new TextEncoder().encode(JSON.stringify(value)));
}

function pemToPkcs8Bytes(pem: string): ArrayBuffer {
  const normalized = pem
    .replace(/\\n/g, "\n")
    .replace(/-----BEGIN [^-]+-----/g, "")
    .replace(/-----END [^-]+-----/g, "")
    .replace(/\s+/g, "");
  const binary = atob(normalized);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) bytes[i] = binary.charCodeAt(i);
  return bytes.buffer;
}

export function parseHarmonyServiceAccount(raw: string): HarmonyServiceAccount | null {
  try {
    const parsed = JSON.parse(raw) as Partial<HarmonyServiceAccount>;
    if (
      typeof parsed.project_id !== "string" ||
      !parsed.project_id ||
      typeof parsed.key_id !== "string" ||
      !parsed.key_id ||
      typeof parsed.sub_account !== "string" ||
      !parsed.sub_account ||
      typeof parsed.private_key !== "string" ||
      !parsed.private_key
    ) {
      return null;
    }
    return {
      project_id: parsed.project_id,
      key_id: parsed.key_id,
      sub_account: parsed.sub_account,
      private_key: parsed.private_key,
      token_uri: typeof parsed.token_uri === "string" && parsed.token_uri ? parsed.token_uri : DEFAULT_TOKEN_URI,
    };
  } catch {
    return null;
  }
}

/**
 * Sign a short-lived Huawei Push Kit REST v3 JWT (PS256 / RSASSA-PSS with SHA-256)
 * using Web Crypto so it runs natively in both Node.js and Cloudflare Workers.
 */
export async function signHarmonyPushJwt(
  account: HarmonyServiceAccount,
  nowMs: number = Date.now(),
): Promise<string> {
  const cacheKey = `${account.project_id}:${account.sub_account}:${account.key_id}`;
  if (cachedJwt && cachedJwt.cacheKey === cacheKey && cachedJwt.expiresAtMs - JWT_REFRESH_BUFFER_MS > nowMs) {
    return cachedJwt.token;
  }
  const iat = Math.floor(nowMs / 1000);
  const exp = iat + JWT_TTL_SECONDS;
  const header = base64UrlJson({ alg: "PS256", kid: account.key_id, typ: "JWT" });
  const payload = base64UrlJson({
    iss: account.sub_account,
    aud: account.token_uri ?? DEFAULT_TOKEN_URI,
    iat,
    exp,
  });
  const signingInput = `${header}.${payload}`;
  const cryptoKey = await crypto.subtle.importKey(
    "pkcs8",
    pemToPkcs8Bytes(account.private_key),
    { name: "RSA-PSS", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = await crypto.subtle.sign(
    { name: "RSA-PSS", saltLength: 32 },
    cryptoKey,
    new TextEncoder().encode(signingInput),
  );
  const token = `${signingInput}.${base64UrlEncode(new Uint8Array(signature))}`;
  cachedJwt = { cacheKey, token, expiresAtMs: exp * 1000 };
  return token;
}

const bodies = {
  approval: "有 Bot 需要你审批 · Approval requested",
  run_done: "任务已完成 · Task completed",
  run_failed: "任务未完成 · Task failed",
} as const;

export function isHarmonyPushToken(token: string): boolean {
  return token.startsWith(HARMONY_PREFIX) && token.endsWith("]");
}

function unwrapHarmonyToken(token: string): string {
  return token.slice(HARMONY_PREFIX.length, -1);
}

/**
 * Forward privacy-preserving push notices or wake signals to Huawei Push Kit REST v3.
 * Never carries chat or approval plaintext; route stays end-to-end encrypted.
 */
export async function sendHarmonyPush(
  push: PushRequest,
  projectId: string,
  accessToken: string,
  signal: AbortSignal,
  transport: typeof fetch = fetch,
): Promise<ExpoResult> {
  const rawToken = unwrapHarmonyToken(push.expoToken);
  const url = `${HARMONY_PUSH_BASE}/${encodeURIComponent(projectId)}/messages:send`;
  const payload =
    push.kind === "wake"
      ? {
          payload: {
            extraData: JSON.stringify({ kind: "wake", id: push.route }),
          },
          target: { token: [rawToken] },
          pushOptions: { ttl: 30 },
        }
      : {
          payload: {
            notification: {
              category: "IM",
              title: "Pi Bot",
              body: bodies[push.kind],
              clickAction: {
                actionType: 0,
                data: { route: push.route, kind: push.kind },
              },
            },
          },
          target: { token: [rawToken] },
        };

  const response = await transport(url, {
    method: "POST",
    redirect: "manual",
    signal,
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${accessToken}`,
      "push-type": push.kind === "wake" ? "6" : "0",
    },
    body: JSON.stringify(payload),
  });
  if (!response.ok) {
    await response.body?.cancel();
    return "failed";
  }
  try {
    const body = (await readJson(response.body, signal)) as { code?: unknown };
    if (body.code === "80000000") return "ok";
    // 80300007 = invalid/expired push token; tell desktop to forget it.
    if (body.code === "80300007") return "unregistered";
    return "failed";
  } catch {
    return "failed";
  }
}
