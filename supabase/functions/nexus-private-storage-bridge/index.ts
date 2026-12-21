import { createClient } from "npm:@supabase/supabase-js@2.50.0";
import { Buffer } from "node:buffer";
import bplistParser from "npm:bplist-parser@0.3.2";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") || "";
const secretKeysRaw = Deno.env.get("SUPABASE_SECRET_KEYS") || "";
let serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
if (secretKeysRaw) {
  try { serviceKey = JSON.parse(secretKeysRaw).default || serviceKey; } catch { /* use legacy key */ }
}
if (!SUPABASE_URL || !serviceKey) throw new Error("Supabase server credentials are not configured.");
const admin = createClient(SUPABASE_URL, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
const BUCKET = "nexus-hack-private";
const PUBLIC_KEYS: Record<string, string> = {
  "3105": "tlnrxnnlmom2KUIngPI9Po0aihvouQcShAqGZoRziGA=",
  "3106": "8VxZNvbbg51SpLnLRn9HsgkqUwnxQOMgB3yCoPWWezM=",
};
const SLOT_ALIASES: Record<string, string> = {};
const ALLOWED_QUOTA_KINDS = new Set(["ip", "key", "download", "catalog"]);
const ALLOWED_EVENTS = new Set([
  "license_denied", "device_mismatch", "suspicious_traffic",
  "private_storage_failure", "integrity_failure", "multiple_devices",
  "distributed_quota_exceeded",
]);
const ALLOWED_SLOTS = [
  "head","neck","chest","drag","head_antena","body_antena","neck_antena","drag_antena",
  "holo_calavera","holo_fuego","holo_hallowen","holo_sangre",
  "holo_verde","holo_relieve","holo_plasmatic"
];

function b64(s: string): Uint8Array {
  const raw = atob(s);
  return Uint8Array.from(raw, c => c.charCodeAt(0));
}
function canonical(v: unknown): string {
  if (Array.isArray(v)) return "[" + v.map(canonical).join(",") + "]";
  if (v && typeof v === "object") {
    const o = v as Record<string, unknown>;
    return "{" + Object.keys(o).sort().map(k => JSON.stringify(k) + ":" + canonical(o[k])).join(",") + "}";
  }
  return JSON.stringify(v);
}
function json(v: unknown, status = 200): Response {
  return new Response(JSON.stringify(v), { status, headers: {
    "Content-Type": "application/json; charset=utf-8",
    "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff",
  }});
}
async function sha256(bytes: Uint8Array): Promise<string> {
  const hash = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(new Uint8Array(hash), x => x.toString(16).padStart(2, "0")).join("");
}
async function verifyP256(publicKeyB64: string, signatureB64: string, message: string): Promise<boolean> {
  const pub = b64(publicKeyB64), sig = b64(signatureB64);
  if (pub.length !== 65 || pub[0] !== 4 || sig.length !== 64) return false;
  const key = await crypto.subtle.importKey("raw", pub, { name: "ECDSA", namedCurve: "P-256" }, false, ["verify"]);
  return await crypto.subtle.verify({ name: "ECDSA", hash: "SHA-256" }, key, sig, new TextEncoder().encode(message));
}
async function activeDevice(appId: string, licenseHash: string, deviceHash: string): Promise<boolean> {
  const { data: key, error } = await admin.from("itunes_store_license_keys")
    .select("status,bound_app_id,bound_device_id,expires_at")
    .eq("key_hash", licenseHash).maybeSingle();
  return !error && !!key && key.status === "active" && key.bound_app_id === appId &&
    key.bound_device_id === deviceHash && new Date(key.expires_at).getTime() > Date.now();
}
async function consumeChallenge(id: string): Promise<boolean> {
  const { data, error } = await admin.from("nexus_attestation_challenges")
    .update({ consumed_at: new Date().toISOString() }).eq("id", id)
    .is("consumed_at", null).select("id");
  return !error && !!data && data.length === 1;
}

const PACKAGE_MAGIC = new TextEncoder().encode("3105PATCH\0");
function validTargetPath(value: unknown): value is string {
  return typeof value === "string" && value.length > 0 && value.length <= 512 &&
    !value.startsWith("/") && !value.includes("\\\\") &&
    !value.split("/").includes("..") &&
    value.split("/").every(part => part.length > 0 && part !== ".");
}
function packageMetadata(bytes: Uint8Array): { packageID: string; targetPath?: string } {
  if (bytes.length <= PACKAGE_MAGIC.length ||
      !PACKAGE_MAGIC.every((v, i) => bytes[i] === v)) throw new Error("package_magic_invalid");
  const parsed = bplistParser.parseBuffer(Buffer.from(bytes.subarray(PACKAGE_MAGIC.length)));
  const envelope = Array.isArray(parsed) ? parsed[0] : parsed;
  const packageID = envelope?.packageID;
  if (typeof packageID !== "string" ||
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(packageID)) {
    throw new Error("package_identity_invalid");
  }
  let found: string | undefined;
  let visited = 0;
  const visit = (value: unknown, depth: number) => {
    if (depth > 8 || !value || typeof value !== "object" ||
        value instanceof Uint8Array || value instanceof ArrayBuffer) return;
    if (++visited > 20000) throw new Error("package_metadata_too_complex");
    if (Array.isArray(value)) { for (const item of value) visit(item, depth + 1); return; }
    for (const [key, item] of Object.entries(value as Record<string, unknown>)) {
      if (["targetPath", "relativePath", "relative_path"].includes(key) &&
          typeof item === "string" && validTargetPath(item)) {
        if (found && found !== item) throw new Error("ambiguous_package_target_path");
        found = item;
      } else visit(item, depth + 1);
    }
  };
  visit(envelope, 0);
  return { packageID: packageID.toLowerCase(), ...(found ? { targetPath: found } : {}) };
}
async function buildCatalogMetadata(appId: string): Promise<Response> {
  const { data: rows, error } = await admin.from("catalog_assets")
    .select("asset_key,display_name,category,object_path,content_type,enabled,metadata,app_ids")
    .contains("app_ids", [appId]);
  if (error || !Array.isArray(rows)) return json({ error: "catalog_query_failed" }, 503);
  const byKey = new Map(rows.map((row: any) => [row.asset_key, row]));
  const slots: Record<string, unknown> = {};
  for (const slot of ALLOWED_SLOTS) {
    const row: any = byKey.get(slot);
    if (!row || row.enabled !== true || !row.app_ids?.includes(appId) ||
        !["control", "hologram"].includes(row.category)) {
      return json({ error: "catalog_incomplete", slot }, 503);
    }
    const { data: file, error: storageError } = await admin.storage.from(BUCKET).download(row.object_path);
    if (storageError || !file) return json({ error: "package_unavailable", slot }, 503);
    const bytes = new Uint8Array(await file.arrayBuffer());
    if (!bytes.length || bytes.length > 32 * 1024 * 1024) return json({ error: "invalid_package_size", slot }, 503);
    const identity = packageMetadata(bytes);
    const entry: Record<string, unknown> = {
      packageID: identity.packageID,
      sha256: await sha256(bytes),
      displayName: String(row.display_name || slot).slice(0, 48),
      category: row.category,
      enabled: true,
      deleted: false,
      generation: 1,
    };
    const configuredTarget = row.metadata?.target_path;
    const targetPath = validTargetPath(configuredTarget) ? configuredTarget : identity.targetPath;
    if (!targetPath) return json({ error: "package_target_path_missing", slot }, 503);
    entry.targetPath = targetPath;
    const previewKey = row.metadata?.preview_asset_key;
    const preview: any = typeof previewKey === "string" ? byKey.get(previewKey) : null;
    if (preview && preview.enabled === true && Array.isArray(preview.app_ids) && preview.app_ids.includes(appId) && ["image", "texture_image"].includes(preview.category)) {
      const signed = await admin.storage.from(BUCKET).createSignedUrl(preview.object_path, 86400);
      if (!signed.error && signed.data?.signedUrl) {
        const raw = signed.data.signedUrl;
        entry.imageURL = raw.startsWith("https://") ? raw :
          raw.startsWith("/storage/v1/") ? SUPABASE_URL + raw :
          SUPABASE_URL + "/storage/v1" + (raw.startsWith("/") ? raw : "/" + raw);
      }
    }
    slots[slot] = entry;
  }
  const body = JSON.stringify({ version: 2, app_id: appId, slots, backgroundImageURL: null });
  const bytes = new TextEncoder().encode(body);
  return new Response(bytes, { status: 200, headers: {
    "Content-Type": "application/json; charset=utf-8",
    "Content-Length": String(bytes.length),
    "X-VM-SHA256": await sha256(bytes),
    "Cache-Control": "no-store, private",
    "X-Content-Type-Options": "nosniff",
  }});
}

async function downloadAsset(appId: string, slot: string): Promise<Response> {
  if (!/^[a-z0-9_]{1,64}$/.test(slot)) return json({ error: "invalid_slot" }, 400);
  const assetKey = SLOT_ALIASES[slot] || slot;
  const { data: row, error } = await admin.from("catalog_assets")
    .select("asset_key,object_path,content_type,category,app_ids")
    .eq("asset_key", assetKey).eq("enabled", true).maybeSingle();
  if (error || !row || !Array.isArray(row.app_ids) || !row.app_ids.includes(appId) ||
      !["control", "hologram"].includes(row.category)) {
    return json({ error: "package_not_found" }, 404);
  }
  const { data: file, error: storageError } = await admin.storage.from(BUCKET).download(row.object_path);
  if (storageError || !file) return json({ error: "package_unavailable" }, 503);
  const bytes = new Uint8Array(await file.arrayBuffer());
  if (!bytes.length || bytes.length > 32 * 1024 * 1024) return json({ error: "invalid_package_size" }, 503);
  const hash = await sha256(bytes);
  return new Response(bytes, { status: 200, headers: {
    "Content-Type": row.content_type || "application/octet-stream",
    "Content-Length": String(bytes.length), "X-VM-SHA256": hash,
    "Cache-Control": "no-store, private", "X-Content-Type-Options": "nosniff",
  }});
}
Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204 });
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  try {
    const raw = await req.text();
    if (raw.length > 3_000_000) return json({ error: "payload_too_large" }, 413);
    const p = JSON.parse(raw);
    const { op, app_id: appId, slot, sent_at: sentAt, nonce } = p ?? {};
    if (!["3105", "3106"].includes(appId) || typeof op !== "string" ||
        typeof slot !== "string" || !/^[A-Za-z0-9_]{1,50}$/.test(slot) ||
        !Number.isSafeInteger(sentAt) || Math.abs(Date.now() - sentAt) > 60_000 ||
        typeof nonce !== "string" || !/^[a-f0-9]{32}$/.test(nonce)) return json({ error: "invalid_request" }, 400);
    const publicKey = await crypto.subtle.importKey("raw", b64(PUBLIC_KEYS[appId]), { name: "Ed25519" }, false, ["verify"]);
    const signature = req.headers.get("X-VM-Signature") || "";
    let verified = false;
    try { verified = await crypto.subtle.verify({ name: "Ed25519" }, publicKey, b64(signature), new TextEncoder().encode(canonical(p))); } catch { verified = false; }
    if (!verified) return json({ error: "unauthorized" }, 401);
    const { error: nonceError } = await admin.from("nexus_bridge_nonces").insert({
      nonce, app_id: appId, expires_at: new Date(Date.now() + 120_000).toISOString(),
    });
    if (nonceError) return json({ error: "request_replayed" }, 409);
    await admin.from("nexus_bridge_nonces").delete().lt("expires_at", new Date().toISOString());

    if (op === "download" && slot === "catalog_metadata_v2") return await buildCatalogMetadata(appId);
    if (op === "download") return await downloadAsset(appId, slot);

    if (op === "quota") {
      if (slot !== "security" || !ALLOWED_QUOTA_KINDS.has(p.kind) ||
          typeof p.subject_hash !== "string" || !/^[a-f0-9]{64}$/.test(p.subject_hash) ||
          !Number.isInteger(p.limit) || p.limit < 1 || p.limit > 500) return json({ error: "invalid_quota" }, 400);
      const since = new Date(Date.now() - 60_000).toISOString();
      const { count, error } = await admin.from("nexus_distributed_quota_events")
        .select("id", { count: "exact", head: true }).eq("app_id", appId)
        .eq("kind", p.kind).eq("subject_hash", p.subject_hash).gte("created_at", since);
      if (error) return json({ error: "quota_unavailable" }, 503);
      if ((count ?? 0) >= p.limit) return json({ allowed: false }, 429);
      const { error: insertError } = await admin.from("nexus_distributed_quota_events")
        .insert({ app_id: appId, kind: p.kind, subject_hash: p.subject_hash });
      if (insertError) return json({ error: "quota_unavailable" }, 503);
      return json({ allowed: true });
    }

    if (op === "event") {
      if (slot !== "security" || !ALLOWED_EVENTS.has(p.event_code) ||
          typeof p.subject_hash !== "string" || !/^[a-f0-9]{64}$/.test(p.subject_hash) ||
          !["warning", "critical"].includes(p.severity)) return json({ error: "invalid_event" }, 400);
      const { error } = await admin.from("nexus_security_events").insert({
        app_id: appId, event_code: p.event_code, subject_hash: p.subject_hash, severity: p.severity,
      });
      return error ? json({ error: "event_unavailable" }, 503) : json({ ok: true });
    }

    if (op === "device") {
      if (slot !== "security" || typeof p.license_hash !== "string" ||
          !/^[a-f0-9]{64}$/.test(p.license_hash) || typeof p.device_hash !== "string" ||
          !/^[a-f0-9]{64}$/.test(p.device_hash)) return json({ error: "invalid_device" }, 400);
      const { data: observations, error } = await admin.from("nexus_device_observations")
        .select("device_hash").eq("app_id", appId).eq("license_fingerprint", p.license_hash);
      if (error) return json({ error: "device_lookup_unavailable" }, 503);
      const anomaly = !!observations?.some(d => d.device_hash !== p.device_hash);
      const { error: upsertError } = await admin.from("nexus_device_observations").upsert({
        app_id: appId, license_fingerprint: p.license_hash, device_hash: p.device_hash,
        last_seen_at: new Date().toISOString(),
      }, { onConflict: "app_id,license_fingerprint,device_hash" });
      if (upsertError) return json({ error: "device_observation_unavailable" }, 503);
      return json({ anomaly });
    }

    if (op === "attest_challenge") {
      if (slot !== "security" || !["enroll", "request"].includes(p.purpose) ||
          typeof p.request_scope !== "string" || p.request_scope.length > 120 ||
          typeof p.license_hash !== "string" || !/^[a-f0-9]{64}$/.test(p.license_hash) ||
          typeof p.device_hash !== "string" || !/^[a-f0-9]{64}$/.test(p.device_hash)) return json({ error: "invalid_challenge_request" }, 400);
      if ((p.purpose === "enroll" && (p.request_scope !== "register" || p.key_id !== null)) ||
          (p.purpose === "request" && (!p.key_id || (p.request_scope !== "/api/v1/catalog" &&
            p.request_scope !== "/api/v1/freefire/profile" && !p.request_scope.startsWith("/api/v1/patches/") && !p.request_scope.startsWith("/api/v1/ui-assets/"))))) return json({ error: "invalid_challenge_scope" }, 400);
      if (!await activeDevice(appId, p.license_hash, p.device_hash)) return json({ error: "license_denied" }, 403);
      if (p.purpose === "request") {
        const { data: registered, error } = await admin.from("nexus_client_attestation_keys").select("id")
          .eq("app_id", appId).eq("license_hash", p.license_hash).eq("device_hash", p.device_hash)
          .eq("key_id", p.key_id).is("revoked_at", null).gt("expires_at", new Date().toISOString()).maybeSingle();
        if (error || !registered) return json({ error: "client_key_not_registered", re_enroll: true }, 409);
      }
      const challengeId = crypto.randomUUID();
      const random = new Uint8Array(32); crypto.getRandomValues(random);
      const challenge = Array.from(random, x => x.toString(16).padStart(2, "0")).join("");
      const { error } = await admin.from("nexus_attestation_challenges").insert({
        id: challengeId, app_id: appId, device_hash: p.device_hash, license_hash: p.license_hash,
        purpose: p.purpose, request_scope: p.request_scope, key_id: p.key_id,
        challenge_hash: await sha256(new TextEncoder().encode(challenge)),
        expires_at: new Date(Date.now() + 60_000).toISOString(),
      });
      if (error) return json({ error: "challenge_creation_failed" }, 503);
      return json({ challenge_id: challengeId, challenge });
    }

    if (op === "attest_register") {
      if (slot !== "security" || typeof p.license_hash !== "string" || !/^[a-f0-9]{64}$/.test(p.license_hash) ||
          typeof p.license_signing_hash !== "string" || !/^[a-f0-9]{64}$/.test(p.license_signing_hash) ||
          typeof p.device_hash !== "string" || !/^[a-f0-9]{64}$/.test(p.device_hash) ||
          typeof p.key_id !== "string" || p.key_id.length > 80 || typeof p.challenge_id !== "string" ||
          typeof p.challenge !== "string" || typeof p.public_key_b64 !== "string" ||
          typeof p.encryption_public_key_b64 !== "string" || typeof p.client_signature !== "string") return json({ error: "invalid_registration" }, 400);
      const encryptionPublic = b64(p.encryption_public_key_b64);
      if (encryptionPublic.length !== 65 || encryptionPublic[0] !== 4) return json({ error: "invalid_encryption_public_key" }, 400);
      const { data: ch, error } = await admin.from("nexus_attestation_challenges")
        .select("id,challenge_hash").eq("id", p.challenge_id).eq("app_id", appId)
        .eq("license_hash", p.license_hash).eq("device_hash", p.device_hash)
        .eq("purpose", "enroll").eq("request_scope", "register").is("consumed_at", null)
        .gt("expires_at", new Date().toISOString()).maybeSingle();
      if (error || !ch || ch.challenge_hash !== await sha256(new TextEncoder().encode(p.challenge))) return json({ error: "challenge_invalid" }, 403);
      if (!await activeDevice(appId, p.license_hash, p.device_hash)) return json({ error: "license_denied" }, 403);
      // The DB license_hash is the bot's private HMAC fingerprint. The iOS
      // client signs SHA-256(raw key), carried separately as license_signing_hash.
      const message = ["VMSTORE-CLIENT-KEY-ENROLL-V1", appId, p.license_signing_hash, p.device_hash,
        p.challenge_id, p.challenge, p.key_id, p.public_key_b64, p.encryption_public_key_b64].join("\n");
      if (!await verifyP256(p.public_key_b64, p.client_signature, message)) return json({ error: "client_signature_invalid" }, 403);
      if (!await consumeChallenge(p.challenge_id)) return json({ error: "challenge_replayed" }, 409);
      const { error: insertError } = await admin.from("nexus_client_attestation_keys").insert({
        app_id: appId, license_hash: p.license_hash, device_hash: p.device_hash,
        key_id: p.key_id, public_key_b64: p.public_key_b64,
        encryption_public_key_b64: p.encryption_public_key_b64,
      });
      if (insertError) return json({ error: "client_key_registration_failed" }, 409);
      return json({ registered: true });
    }

    if (op === "attest_verify") {
      if (slot !== "security" || typeof p.license_hash !== "string" || !/^[a-f0-9]{64}$/.test(p.license_hash) ||
          typeof p.license_signing_hash !== "string" || !/^[a-f0-9]{64}$/.test(p.license_signing_hash) ||
          typeof p.device_hash !== "string" || !/^[a-f0-9]{64}$/.test(p.device_hash) ||
          typeof p.key_id !== "string" || typeof p.challenge_id !== "string" || typeof p.challenge !== "string" ||
          typeof p.request_scope !== "string" || p.method !== "POST" || p.path !== p.request_scope ||
          typeof p.body_sha256 !== "string" || !/^[a-f0-9]{64}$/.test(p.body_sha256) ||
          !Number.isSafeInteger(p.sent_at_ms) || Math.abs(Date.now() - p.sent_at_ms) > 60_000 ||
          typeof p.client_signature !== "string") return json({ attested: false }, 400);
      const { data: ch, error } = await admin.from("nexus_attestation_challenges")
        .select("id,challenge_hash").eq("id", p.challenge_id).eq("app_id", appId)
        .eq("license_hash", p.license_hash).eq("device_hash", p.device_hash)
        .eq("purpose", "request").eq("request_scope", p.request_scope).eq("key_id", p.key_id)
        .is("consumed_at", null).gt("expires_at", new Date().toISOString()).maybeSingle();
      if (error || !ch || ch.challenge_hash !== await sha256(new TextEncoder().encode(p.challenge)) ||
          !await activeDevice(appId, p.license_hash, p.device_hash)) return json({ attested: false }, 403);
      const { data: clientKey, error: keyError } = await admin.from("nexus_client_attestation_keys")
        .select("id,public_key_b64,encryption_public_key_b64").eq("app_id", appId).eq("license_hash", p.license_hash)
        .eq("device_hash", p.device_hash).eq("key_id", p.key_id).is("revoked_at", null)
        .gt("expires_at", new Date().toISOString()).maybeSingle();
      if (keyError || !clientKey) return json({ attested: false }, 403);
      const message = ["VMSTORE-CLIENT-REQUEST-V1", appId, p.license_signing_hash, p.device_hash,
        p.challenge_id, p.challenge, p.request_scope, p.method, p.path,
        p.body_sha256, String(p.sent_at_ms)].join("\n");
      if (!await verifyP256(clientKey.public_key_b64, p.client_signature, message) ||
          !await consumeChallenge(p.challenge_id)) return json({ attested: false }, 409);
      await admin.from("nexus_client_attestation_keys").update({ last_used_at: new Date().toISOString() }).eq("id", clientKey.id);
      if (typeof clientKey.encryption_public_key_b64 !== "string" || !clientKey.encryption_public_key_b64) return json({ attested: false }, 403);
      return json({ attested: true, encryption_public_key_b64: clientKey.encryption_public_key_b64 });
    }

    if (op === "license_sync") {
      if (slot !== "security" || typeof p.license_hash !== "string" || !/^[a-f0-9]{64}$/.test(p.license_hash) ||
          typeof p.expires_at !== "string") return json({ ok: false, error: "invalid_license_mirror" }, 400);
      const { data: key, error } = await admin.from("itunes_store_license_keys")
        .select("status,bound_app_id,expires_at").eq("key_hash", p.license_hash).maybeSingle();
      if (error || !key || key.status !== "active" || key.bound_app_id !== appId ||
          Date.parse(key.expires_at) <= Date.now()) return json({ ok: false, error: "license_mirror_unavailable" }, 403);
      return json({ ok: true });
    }

    if (op === "license") {
      if (slot !== "security" || typeof p.license_hash !== "string" || !/^[a-f0-9]{64}$/.test(p.license_hash) ||
          typeof p.device_hash !== "string" || !/^[a-f0-9]{64}$/.test(p.device_hash)) return json({ valid: false }, 400);
      const { data: key, error } = await admin.from("itunes_store_license_keys")
        .select("status,bound_app_id,bound_device_id,expires_at").eq("key_hash", p.license_hash).maybeSingle();
      if (error || !key || key.status !== "active" || key.bound_app_id !== appId ||
          key.bound_device_id !== p.device_hash || new Date(key.expires_at).getTime() <= Date.now()) {
        return json({ valid: false });
      }
      return json({ valid: true, expires_at: key.expires_at, allowed_slots: ALLOWED_SLOTS });
    }

    return json({ error: "unsupported_operation" }, 400);
  } catch (error) {
    console.error("NEXUS private bridge error", error instanceof Error ? error.message : "unknown");
    return json({ error: "internal_error" }, 500);
  }
});
