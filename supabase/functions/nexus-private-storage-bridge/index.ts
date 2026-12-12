import { createClient } from "npm:@supabase/supabase-js@2.50.0";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL") || "";
const secretKeysRaw = Deno.env.get("SUPABASE_SECRET_KEYS") || "";
let serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
if (secretKeysRaw) {
  try { serviceKey = JSON.parse(secretKeysRaw).default || serviceKey; } catch { /* use legacy key */ }
}
if (!SUPABASE_URL || !serviceKey) throw new Error("Supabase server credentials are not configured.");
const admin = createClient(SUPABASE_URL, serviceKey, { auth: { persistSession: false, autoRefreshToken: false } });
const BUCKET = "gregg-catalogo-privado";
const PUBLIC_KEYS: Record<string, string> = {
  "3105": "MEXfDeTix7t3p4+A2SpJltaT93xO4t9JIJvw3srvfHc=",
  "3106": "YekIZCiYMdXVqEwKwOQhbxifuymGhwIim+860nRzHi0=",
};
const SLOT_ALIASES: Record<string, string> = {
  bubbles: "holo_calavera", nexus_logo: "holo_fuego",
  holo_personaje: "holo_hallowen", pablo: "holo_sangre",
  mencho: "holo_verde", sky_nexus: "sky_cartas",
  // 3106 uses canonical slot names; Storage retains the shared legacy asset keys.
  holo_gregg_logo: "holo_gregg",
  holo_bicho_raro: "holo_bicho_verde",
  texture_maduro_preso_2: "texture_maduro_preso",
  texture_presidente_el_salvador: "texture_presidente_del_salvador",
};
const ALLOWED_QUOTA_KINDS = new Set(["ip", "key", "download", "catalog"]);
const ALLOWED_EVENTS = new Set([
  "license_denied", "device_mismatch", "suspicious_traffic",
  "private_storage_failure", "integrity_failure", "multiple_devices",
  "distributed_quota_exceeded",
]);
const ALLOWED_SLOTS = [
  "head","neck","chest","drag","head_antena","body_antena","neck_antena","drag_antena",
  "bubbles","nexus_logo","holo_personaje","pablo","mencho","holo_morty","holo_bicho_verde",
  "holo_gregg","holo_gregg_logo","holo_bicho_raro","holo_calavera","holo_fuego",
  "holo_hallowen","holo_sangre","holo_verde","sky_mia","sky_scarface","sky_nexus",
  "texture_goku","texture_gordo","texture_javier_miller","texture_maduro_nike",
  "texture_maduro_normal","texture_maduro_preso_2","texture_presidente_el_salvador",
  "texture_zelika_gordo","texture_zelika_normal"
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
async function activeDevice(appId: string, deviceHash: string): Promise<boolean> {
  const { data: devices, error } = await admin.from("nexus_devices").select("license_id")
    .eq("app_id", appId).eq("device_hash", deviceHash).is("deactivated_at", null).limit(1);
  if (error || !devices?.length) return false;
  const { data: lic, error: le } = await admin.from("nexus_licenses")
    .select("id,status,expires_at").eq("id", devices[0].license_id).maybeSingle();
  return !le && !!lic && lic.status === "active" && new Date(lic.expires_at).getTime() > Date.now();
}
async function consumeChallenge(id: string): Promise<boolean> {
  const { data, error } = await admin.from("nexus_attestation_challenges")
    .update({ consumed_at: new Date().toISOString() }).eq("id", id)
    .is("consumed_at", null).select("id");
  return !error && !!data && data.length === 1;
}
async function downloadAsset(appId: string, slot: string): Promise<Response> {
  if (!/^[a-z0-9_]{1,64}$/.test(slot)) return json({ error: "invalid_slot" }, 400);
  const assetKey = SLOT_ALIASES[slot] || slot;
  const { data: row, error } = await admin.from("catalog_assets")
    .select("asset_key,object_path,content_type,category,app_ids")
    .eq("asset_key", assetKey).eq("enabled", true).maybeSingle();
  if (error || !row || !Array.isArray(row.app_ids) || !row.app_ids.includes(appId) ||
      !["control", "hologram", "sky", "texture", "image"].includes(row.category)) {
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
            p.request_scope !== "/api/v1/freefire/profile" && p.request_scope !== "/api/v1/freefire/model/status" && !p.request_scope.startsWith("/api/v1/freefire/catalog") && !p.request_scope.startsWith("/api/v1/patches/") && !p.request_scope.startsWith("/api/v1/ui-assets/"))))) return json({ error: "invalid_challenge_scope" }, 400);
      if (!await activeDevice(appId, p.device_hash)) return json({ error: "license_denied" }, 403);
      if (p.purpose === "request") {
        const { data: registered, error } = await admin.from("nexus_client_attestation_keys").select("id")
          .eq("app_id", appId).eq("license_hash", p.license_hash).eq("device_hash", p.device_hash)
          .eq("key_id", p.key_id).is("revoked_at", null).gt("expires_at", new Date().toISOString()).maybeSingle();
        if (error || !registered) return json({ error: "client_key_not_registered" }, 403);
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
      if (!await activeDevice(appId, p.device_hash)) return json({ error: "license_denied" }, 403);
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
          !await activeDevice(appId, p.device_hash)) return json({ attested: false }, 403);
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
          typeof p.device_hash !== "string" || !/^[a-f0-9]{64}$/.test(p.device_hash) ||
          typeof p.expires_at !== "string") return json({ ok: false, error: "invalid_license_mirror" }, 400);
      const expiry = Date.parse(p.expires_at);
      if (!Number.isFinite(expiry) || expiry <= Date.now()) return json({ ok: false, error: "invalid_license_expiry" }, 400);
      const { data: lic, error } = await admin.from("nexus_licenses").upsert({
        app_id: appId, license_hash: p.license_hash, status: "active",
        expires_at: new Date(expiry).toISOString(), max_devices: 1,
      }, { onConflict: "app_id,license_hash" }).select("id").single();
      if (error || !lic) return json({ ok: false, error: "license_mirror_unavailable" }, 503);
      const { data: activeDevices, error: lookupError } = await admin.from("nexus_devices").select("id,device_hash")
        .eq("license_id", lic.id).eq("app_id", appId).is("deactivated_at", null);
      if (lookupError) return json({ ok: false, error: "device_mirror_unavailable" }, 503);
      // Gregg is the authoritative license/device validator. Reaching this
      // operation means it has already accepted this exact app_id + device_id.
      // Reconcile the private attestation mirror to that confirmed binding:
      // retire stale device rows before inserting the currently authorized one.
      const staleIds = (activeDevices || [])
        .filter((device: { id: string; device_hash: string }) => device.device_hash !== p.device_hash)
        .map((device: { id: string }) => device.id);
      if (staleIds.length) {
        const { error: retireError } = await admin.from("nexus_devices")
          .update({ deactivated_at: new Date().toISOString() }).in("id", staleIds);
        if (retireError) return json({ ok: false, error: "device_mirror_retire_failed" }, 503);
      }
      const existing = (activeDevices || []).find(
        (device: { id: string; device_hash: string }) => device.device_hash === p.device_hash
      );
      if (existing) {
        const { error: updateError } = await admin.from("nexus_devices")
          .update({ last_seen_at: new Date().toISOString() }).eq("id", existing.id);
        if (updateError) return json({ ok: false, error: "device_mirror_update_failed" }, 503);
      } else {
        const { error: insertError } = await admin.from("nexus_devices").insert({
          license_id: lic.id, app_id: appId, device_hash: p.device_hash,
        });
        if (insertError) return json({ ok: false, error: "device_mirror_insert_failed" }, 409);
      }
      return json({ ok: true });
    }

    if (op === "license") {
      if (slot !== "security" || typeof p.license_hash !== "string" || !/^[a-f0-9]{64}$/.test(p.license_hash) ||
          typeof p.device_hash !== "string" || !/^[a-f0-9]{64}$/.test(p.device_hash)) return json({ valid: false }, 400);
      const { data: lic, error } = await admin.from("nexus_licenses")
        .select("id,status,expires_at,max_devices").eq("app_id", appId)
        .eq("license_hash", p.license_hash).maybeSingle();
      if (error || !lic || lic.status !== "active" || new Date(lic.expires_at).getTime() <= Date.now()) return json({ valid: false });
      const { data: device, error: deviceError } = await admin.from("nexus_devices").select("id")
        .eq("license_id", lic.id).eq("app_id", appId).eq("device_hash", p.device_hash)
        .is("deactivated_at", null).maybeSingle();
      if (deviceError) return json({ valid: false }, 503);
      if (device) {
        await admin.from("nexus_devices").update({ last_seen_at: new Date().toISOString() }).eq("id", device.id);
      } else {
        const { count, error: countError } = await admin.from("nexus_devices").select("id", { count: "exact", head: true })
          .eq("license_id", lic.id).is("deactivated_at", null);
        if (countError || (count ?? 0) >= lic.max_devices) return json({ valid: false, state: "device_mismatch" });
        const { error: insertError } = await admin.from("nexus_devices").insert({
          license_id: lic.id, app_id: appId, device_hash: p.device_hash,
        });
        if (insertError) return json({ valid: false, state: "device_mismatch" });
      }
      return json({ valid: true, expires_at: lic.expires_at, allowed_slots: ALLOWED_SLOTS });
    }

    return json({ error: "unsupported_operation" }, 400);
  } catch (error) {
    console.error("NEXUS private bridge error", error instanceof Error ? error.message : "unknown");
    return json({ error: "internal_error" }, 500);
  }
});
