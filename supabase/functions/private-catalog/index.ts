import { Buffer } from "node:buffer";
import bplistParser from "npm:bplist-parser@0.3.2";

const SUPABASE_URL = (Deno.env.get("SUPABASE_URL") || "").replace(/\/$/, "");
const SERVICE_KEY = Deno.env.get("SUPABASE_SECRET_KEY") || Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
if (!SUPABASE_URL || !SERVICE_KEY) throw new Error("Supabase server credentials are not configured.");
const BUCKET = "nexus-hack-private";
const TOKEN_TABLE = "private_gateway_tokens";
const CACHE_TTL_MS = 180_000;
const MAX_ASSET_BYTES = 32 * 1024 * 1024;
const PACKAGE_MAGIC = new TextEncoder().encode("3105PATCH\0");

function packageIdentity(bytes: ArrayBuffer): string {
  const data = new Uint8Array(bytes);
  if (data.byteLength <= PACKAGE_MAGIC.length ||
      !PACKAGE_MAGIC.every((value, index) => data[index] === value)) {
    throw new Error("package_magic_invalid");
  }
  const parsed = bplistParser.parseBuffer(Buffer.from(data.subarray(PACKAGE_MAGIC.length)));
  const envelope = Array.isArray(parsed) ? parsed[0] : parsed;
  const packageID = envelope?.packageID;
  if (typeof packageID !== "string" ||
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(packageID)) {
    throw new Error("package_identity_invalid");
  }
  return packageID.toLowerCase();
}

const requiredSlots = new Set([
  "head", "neck", "chest", "drag",
  "head_antena", "body_antena", "neck_antena", "drag_antena",
  "holo_calavera", "holo_fuego", "holo_hallowen", "holo_sangre",
  "holo_gregg_logo", "holo_morty", "holo_bicho_raro", "holo_verde",
  "texture_goku", "texture_gordo", "texture_javier_miller",
  "texture_maduro_nike", "texture_maduro_normal", "texture_maduro_preso_2",
  "texture_presidente_el_salvador", "texture_zelika_gordo", "texture_zelika_normal",
]);

const canonicalHologramSlots: Record<string, string> = {
  holo_calavera: "holo_calavera",
  holo_fuego: "holo_fuego",
  holo_hallowen: "holo_hallowen",
  holo_sangre: "holo_sangre",
  holo_gregg_logo: "holo_gregg",
  holo_morty: "holo_morty",
  holo_bicho_raro: "holo_bicho_verde",
  holo_verde: "holo_verde",
};
const slotToAsset: Record<string, string> = {
  ...canonicalHologramSlots,
  // Compatibilidad con versiones antiguas; el manifiesto nuevo solo usa claves canónicas.
  bubbles: "holo_calavera",
  nexus_logo: "holo_fuego",
  holo_personaje: "holo_hallowen",
  pablo: "holo_sangre",
  mencho: "holo_verde",
  holo_gregg: "holo_gregg",
  holo_bicho_verde: "holo_bicho_verde",
  texture_maduro_preso_2: "texture_maduro_preso",
  texture_presidente_el_salvador: "texture_presidente_del_salvador",
};
const canonicalCatalogSlots: Record<string, string> = {
  ...canonicalHologramSlots,
  texture_maduro_preso_2: "texture_maduro_preso",
  texture_presidente_el_salvador: "texture_presidente_del_salvador",
};
const assetToSlot = Object.fromEntries(
  Object.entries(canonicalCatalogSlots).map(([slot, asset]) => [asset, slot]),
);
const manifestCache = new Map<string, { at: number; body: string }>();

function authHeaders(): Headers {
  const headers = new Headers({ apikey: SERVICE_KEY });
  if (!SERVICE_KEY.startsWith("sb_secret_") && !SERVICE_KEY.startsWith("sb_publishable_")) {
    headers.set("Authorization", "Bearer " + SERVICE_KEY);
  }
  return headers;
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
      "X-Content-Type-Options": "nosniff",
    },
  });
}

function hex(bytes: ArrayBuffer): string {
  return Array.from(new Uint8Array(bytes), (b) => b.toString(16).padStart(2, "0")).join("");
}

async function sha256(bytes: ArrayBuffer): Promise<string> {
  return hex(await crypto.subtle.digest("SHA-256", bytes));
}

async function uuid5(name: string): Promise<string> {
  const namespace = new Uint8Array([
    0x6b, 0xa7, 0xb8, 0x11, 0x9d, 0xad, 0x11, 0xd1,
    0x80, 0xb4, 0x00, 0xc0, 0x4f, 0xd4, 0x30, 0xc8,
  ]);
  const value = new TextEncoder().encode(name);
  const input = new Uint8Array(namespace.length + value.length);
  input.set(namespace);
  input.set(value, namespace.length);
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-1", input));
  digest[6] = (digest[6] & 0x0f) | 0x50;
  digest[8] = (digest[8] & 0x3f) | 0x80;
  const h = Array.from(digest.slice(0, 16), (b) => b.toString(16).padStart(2, "0")).join("");
  return [h.slice(0, 8), h.slice(8, 12), h.slice(12, 16), h.slice(16, 20), h.slice(20)].join("-");
}

function storagePath(path: string): string {
  return path.split("/").map((part) => encodeURIComponent(part)).join("/");
}

async function authorized(req: Request): Promise<boolean> {
  const token = (req.headers.get("X-Asset-Gateway-Token") || "").trim();
  if (token.length < 48 || token.length > 256) return false;
  const hash = await sha256(new TextEncoder().encode(token).buffer);
  const url = new URL(SUPABASE_URL + "/rest/v1/" + TOKEN_TABLE);
  url.searchParams.set("select", "token_hash");
  url.searchParams.set("token_hash", "eq." + hash);
  url.searchParams.set("enabled", "eq.true");
  url.searchParams.set("limit", "1");
  const response = await fetch(url, { headers: authHeaders() });
  if (!response.ok) {
    console.error("Gateway token lookup failed:", response.status);
    return false;
  }
  const rows = await response.json();
  return Array.isArray(rows) && rows.length === 1;
}

async function rowsFor(appId: string) {
  const url = new URL(SUPABASE_URL + "/rest/v1/catalog_assets");
  url.searchParams.set("select", "asset_key,display_name,category,object_path,app_ids,content_type,enabled,metadata");
  url.searchParams.set("app_ids", "cs.{" + appId + "}");
  const response = await fetch(url, { headers: authHeaders() });
  if (!response.ok) throw new Error("catalog_query_http_" + response.status);
  const data = await response.json();
  if (!Array.isArray(data)) throw new Error("catalog_response_invalid");
  const rows = new Map<string, any>();
  for (const row of data) {
    if (typeof row.asset_key !== "string" || !/^[a-z][a-z0-9_]{1,49}$/.test(row.asset_key)) continue;
    if (!Array.isArray(row.app_ids) || !row.app_ids.includes(appId)) continue;
    if (typeof row.object_path !== "string" || !row.object_path || row.object_path.startsWith("/") ||
        row.object_path.split("/").includes("..") || row.object_path.includes("\\") ||
        row.object_path.includes("?") || row.object_path.includes("#")) continue;
    rows.set(row.asset_key, row);
  }
  return rows;
}

async function downloadStorage(path: string): Promise<ArrayBuffer> {
  const url = SUPABASE_URL + "/storage/v1/object/" + encodeURIComponent(BUCKET) + "/" + storagePath(path);
  const response = await fetch(url, { headers: authHeaders() });
  if (!response.ok) throw new Error("storage_download_http_" + response.status);
  const bytes = await response.arrayBuffer();
  if (!bytes.byteLength || bytes.byteLength > MAX_ASSET_BYTES) throw new Error("private_object_size_invalid");
  return bytes;
}

async function signedPreview(path: string): Promise<string> {
  const url = SUPABASE_URL + "/storage/v1/object/sign/" + encodeURIComponent(BUCKET) + "/" + storagePath(path);
  const headers = authHeaders();
  headers.set("Content-Type", "application/json");
  const response = await fetch(url, {
    method: "POST",
    headers,
    body: JSON.stringify({ expiresIn: 600 }),
  });
  if (!response.ok) throw new Error("preview_sign_http_" + response.status);
  const result = await response.json();
  const signed = result.signedURL || result.signedUrl;
  if (typeof signed !== "string" || !signed) throw new Error("preview_sign_response_invalid");
  if (signed.startsWith("http")) return signed;
  if (signed.startsWith("/storage/v1/")) return SUPABASE_URL + signed;
  return SUPABASE_URL + "/storage/v1" + (signed.startsWith("/") ? signed : "/" + signed);
}

async function mapLimit<T, R>(items: T[], limit: number, fn: (item: T) => Promise<R>): Promise<R[]> {
  const output = new Array<R>(items.length);
  let next = 0;
  const workers = Array.from({ length: Math.min(limit, items.length) }, async () => {
    while (true) {
      const index = next++;
      if (index >= items.length) return;
      output[index] = await fn(items[index]);
    }
  });
  await Promise.all(workers);
  return output;
}

async function buildManifest(appId: string): Promise<string> {
  const cached = manifestCache.get(appId);
  if (cached && Date.now() - cached.at < CACHE_TTL_MS) return cached.body;
  const rows = await rowsFor(appId);
  const previews = new Map(
    Array.from(rows.entries()).filter(([, row]) => row.category === "texture_image" && row.enabled === true),
  );
  const packages = Array.from(rows.values()).filter((row) =>
    row.enabled === true && ["control", "hologram", "texture"].includes(row.category)
  );
  const entries = await mapLimit(packages, 6, async (row) => {
    const slot = assetToSlot[row.asset_key] || row.asset_key;
    if (!/^[a-z][a-z0-9_]{1,49}$/.test(slot)) return null;
    const bytes = await downloadStorage(row.object_path);
    const entry: Record<string, unknown> = {
      packageID: packageIdentity(bytes),
      sha256: await sha256(bytes),
      displayName: String(row.display_name || slot).slice(0, 48),
      category: row.category,
      enabled: row.enabled === true,
      deleted: false,
      generation: 1,
    };
    const targetPath = row.metadata?.target_path;
    if (typeof targetPath === "string" && validObjectPath(targetPath)) {
      entry.targetPath = targetPath;
    }
    const previewKey = row.metadata?.preview_asset_key;
    if (typeof previewKey === "string" && previews.has(previewKey)) {
      const preview = previews.get(previewKey)!;
      entry.imageURL = await signedPreview(preview.object_path);
    }
    return [slot, entry] as const;
  });
  const slots: Record<string, unknown> = {};
  for (const item of entries) {
    if (!item) continue;
    const [slot, entry] = item;
    if (slots[slot]) throw new Error("duplicate_catalog_slot");
    slots[slot] = entry;
  }
  // Keep legacy manifest keys during the migration so older 3106 installs
  // continue to read their existing slot names. New 3105 UI uses canonical keys.
  const legacySlotAliases: Record<string, string> = {
    bubbles: "holo_calavera",
    nexus_logo: "holo_fuego",
    holo_personaje: "holo_hallowen",
    pablo: "holo_sangre",
    mencho: "holo_verde",
    holo_gregg: "holo_gregg_logo",
    holo_bicho_verde: "holo_bicho_raro",
  };
  for (const [legacySlot, canonicalSlot] of Object.entries(legacySlotAliases)) {
    const entry = slots[canonicalSlot];
    if (entry) slots[legacySlot] = entry;
  }
  if (Object.keys(slots).length < requiredSlots.size ||
      [...requiredSlots].some((slot) => !slots[slot] || (slots[slot] as any).enabled !== true)) {
    throw new Error("catalog_incomplete");
  }
  // UI configuration is delivered inside the same license- and device-attested
  // catalog response. The iOS client never fetches an unauthenticated UI manifest.
  const mediaRows = Array.from(rows.values()).filter((row) =>
    row.enabled === true && ["image", "video", "model3d", "texture_image"].includes(row.category)
  );
  const mediaItems = await mapLimit(mediaRows, 6, async (row) => {
    const url = await signedPreview(row.object_path);
    const fileName = String(row.object_path).split("/").pop() || "";
    if (!/^[A-Za-z0-9][A-Za-z0-9 _().-]{0,127}$/.test(fileName) || fileName.includes("..")) {
      throw new Error("remote_asset_filename_invalid");
    }
    const materialAssetKey = row.metadata?.material_asset_key;
    const textureAssetKeys = row.metadata?.texture_asset_keys;
    return [row.asset_key, {
      displayName: String(row.display_name || row.asset_key).slice(0, 80),
      category: row.category,
      url,
      contentType: String(row.content_type || "application/octet-stream").slice(0, 120),
      fileName,
      materialAssetKey: typeof materialAssetKey === "string" &&
          /^[a-z][a-z0-9_]{1,49}$/.test(materialAssetKey) ? materialAssetKey : null,
      textureAssetKeys: Array.isArray(textureAssetKeys) &&
          textureAssetKeys.length <= 24 &&
          textureAssetKeys.every((key: unknown) => typeof key === "string" &&
            /^[a-z][a-z0-9_]{1,49}$/.test(key)) ? textureAssetKeys : [],
    }] as const;
  });
  const remoteAssets: Record<string, unknown> = {};
  for (const item of mediaItems) {
    if (remoteAssets[item[0]]) throw new Error("duplicate_remote_asset_key");
    remoteAssets[item[0]] = item[1];
  }
  const uiRows = await adminRest(
    "nexus_remote_ui_config",
    "select=config,version,published_at&app_id=eq." + appId + "&limit=1",
  );
  const uiRecord = Array.isArray(uiRows) ? uiRows[0] : null;
  const uiConfig = uiRecord && uiRecord.config && typeof uiRecord.config === "object" &&
      !Array.isArray(uiRecord.config) ? uiRecord.config : {};
  const uiVersion = Number.isSafeInteger(uiRecord?.version) ? uiRecord.version : 0;
  const body = JSON.stringify({
    version: 2, app_id: appId, slots, backgroundImageURL: null,
    ui_config: JSON.stringify(uiConfig), ui_version: uiVersion,
    remote_assets: remoteAssets,
  });
  manifestCache.set(appId, { at: Date.now(), body });
  return body;
}

async function downloadAsset(appId: string, slot: string): Promise<Response> {
  if (typeof slot !== "string" || !/^[a-z][a-z0-9_]{1,49}$/.test(slot)) return json({ error: "invalid_asset_key" }, 400);
  const assetKey = slotToAsset[slot] || slot;
  const rows = await rowsFor(appId);
  const row = rows.get(assetKey);
  if (!row || row.enabled !== true || !["control", "hologram", "texture"].includes(row.category)) {
    return json({ error: "not_found" }, 404);
  }
  const bytes = await downloadStorage(row.object_path);
  const digest = await sha256(bytes);
  const packageID = packageIdentity(bytes);
  return new Response(bytes, {
    status: 200,
    headers: {
      "Content-Type": row.content_type || "application/octet-stream",
      "Cache-Control": "no-store",
      "X-Content-Type-Options": "nosniff",
      "X-VM-SHA256": digest,
      "X-VM-Package-ID": packageID,
      "Content-Length": String(bytes.byteLength),
    },
  });
}


async function adminAuthorized(req: Request): Promise<boolean> {
  const token = (req.headers.get("X-Nexus-Admin-Token") || "").trim();
  if (token.length < 40 || token.length > 256) return false;
  const hash = await sha256(new TextEncoder().encode(token).buffer);
  const url = new URL(SUPABASE_URL + "/rest/v1/nexus_admin_tokens");
  url.searchParams.set("select", "token_hash");
  url.searchParams.set("token_hash", "eq." + hash);
  url.searchParams.set("enabled", "eq.true");
  url.searchParams.set("limit", "1");
  const response = await fetch(url, { headers: authHeaders() });
  if (!response.ok) return false;
  const rows = await response.json();
  return Array.isArray(rows) && rows.length === 1;
}

function validObjectPath(path: unknown): path is string {
  return typeof path === "string" && path.length > 0 && path.length <= 512 &&
    !path.startsWith("/") && !path.includes("\\") && !path.includes("?") &&
    !path.includes("#") && !path.split("/").includes("..");
}

async function adminRest(table: string, query: string, init: RequestInit = {}): Promise<any> {
  const url = new URL(SUPABASE_URL + "/rest/v1/" + table);
  for (const [key, value] of new URLSearchParams(query)) url.searchParams.set(key, value);
  const headers = authHeaders();
  headers.set("Content-Type", "application/json");
  if (init.headers) new Headers(init.headers).forEach((v, k) => headers.set(k, v));
  const response = await fetch(url, { ...init, headers });
  const raw = await response.text();
  if (!response.ok) throw new Error("admin_db_" + response.status);
  return raw ? JSON.parse(raw) : null;
}

async function adminAudit(appIds: string[], action: string, assetKey: string | null, details: unknown = {}): Promise<void> {
  await adminRest("nexus_catalog_audit", "", {
    method: "POST",
    headers: { Prefer: "return=minimal" },
    body: JSON.stringify({ app_ids: appIds, action, asset_key: assetKey, details }),
  });
}

function validUIConfig(config: any): boolean {
  if (!config || typeof config !== "object" || Array.isArray(config) ||
      config.version !== 1 ||
      typeof config.revision !== "string" || !config.revision.trim() || config.revision.length > 80 ||
      typeof config.accent !== "string" || !/^[0-9a-fA-F]{6}$/.test(config.accent)) return false;
  const objectOfStrings = (value: unknown, max: number): boolean =>
    !!value && typeof value === "object" && !Array.isArray(value) &&
    Object.keys(value as Record<string, unknown>).length <= max &&
    Object.values(value as Record<string, unknown>).every((item) =>
      typeof item === "string" && item.length <= 1024
    );
  if (!objectOfStrings(config.labels, 100) || !objectOfStrings(config.artwork, 100)) return false;
  if (!Array.isArray(config.tabs) || config.tabs.length !== 2 ||
      new Set(config.tabs).size !== 2 ||
      !config.tabs.includes("home") || !config.tabs.includes("holograms")) return false;
  if (!Array.isArray(config.remotePages) || config.remotePages.length > 8 ||
      !config.remotePages.some((page: any) => page?.id === "home" && page.enabled === true) ||
      !config.remotePages.every((page: any) =>
        page && ["home", "holograms", "textures", "status"].includes(page.id) &&
        typeof page.title === "string" && page.title.length > 0 && page.title.length <= 80 &&
        typeof page.enabled === "boolean"
      )) return false;
  if (!Array.isArray(config.previewHolograms) || config.previewHolograms.length > 24 ||
      !config.previewHolograms.every((card: any) =>
        card && typeof card.id === "string" && /^holo_[a-z0-9_]{1,48}$/.test(card.id) &&
        typeof card.title === "string" && card.title.trim().length > 0 && card.title.length <= 80
      )) return false;
  if (config.model3DURL !== null &&
      (typeof config.model3DURL !== "string" || !/^[a-z][a-z0-9_]{1,49}$/.test(config.model3DURL))) return false;
  if (config.backgroundURL !== null &&
      (typeof config.backgroundURL !== "string" ||
       (!/^[a-z][a-z0-9_]{1,49}$/.test(config.backgroundURL) &&
        !(config.backgroundURL.startsWith("https://") && config.backgroundURL.length <= 1024)))) return false;
  if (!config.components || typeof config.components !== "object" || Array.isArray(config.components) ||
      Object.keys(config.components).length > 64 ||
      !Object.entries(config.components).every(([key, value]) =>
        /^[a-z][a-z0-9_.]{1,63}$/.test(key) && typeof value === "number" &&
        Number.isFinite(value) && value >= 0 && value <= 4
      )) return false;
  return true;
}

async function handleAdmin(body: any): Promise<Response> {
  const action = body?.action;
  if (action === "admin_list") {
    const rows = await adminRest(
      "catalog_assets",
      "select=id,asset_key,display_name,category,object_path,app_ids,content_type,file_extension,enabled,metadata,updated_at&order=category.asc,asset_key.asc",
    );
    return json({ ok: true, assets: rows });
  }
  if (action === "admin_upsert") {
    const assetKey = body.asset_key;
    const category = body.category;
    const appIds = body.app_ids;
    if (typeof assetKey !== "string" || !/^[a-z][a-z0-9_]{1,49}$/.test(assetKey) ||
        !["control", "hologram", "texture", "texture_image", "model3d", "image", "video"].includes(category) ||
        typeof body.display_name !== "string" || !body.display_name.trim() || body.display_name.length > 80 ||
        !validObjectPath(body.object_path) ||
        (body.metadata?.target_path !== undefined && !validObjectPath(body.metadata.target_path)) ||
        (!requiredSlots.has(assetKey) && ["control", "hologram", "texture"].includes(category) &&
          !validObjectPath(body.metadata?.target_path)) ||
        !Array.isArray(appIds) || !appIds.length || appIds.some((x: unknown) => x !== "3105" && x !== "3106") ||
        !body.metadata || typeof body.metadata !== "object" || Array.isArray(body.metadata)) {
      return json({ error: "invalid_asset_fields" }, 400);
    }
    const row = {
      asset_key: assetKey, category, display_name: body.display_name.trim(),
      object_path: body.object_path, app_ids: [...new Set(appIds)],
      content_type: typeof body.content_type === "string" ? body.content_type.slice(0, 120) : "application/octet-stream",
      file_extension: typeof body.file_extension === "string" ? body.file_extension.slice(0, 20) : null,
      enabled: body.enabled !== false, metadata: body.metadata,
    };
    const saved = await adminRest(
      "catalog_assets",
      "on_conflict=asset_key",
      { method: "POST", headers: { Prefer: "resolution=merge-duplicates,return=representation" }, body: JSON.stringify(row) },
    );
    await adminAudit(row.app_ids, "update", assetKey, { category });
    for (const appId of row.app_ids) manifestCache.delete(appId);
    return json({ ok: true, asset: Array.isArray(saved) ? saved[0] : saved });
  }
  if (action === "admin_toggle") {
    const assetKey = body.asset_key;
    if (typeof assetKey !== "string" || !/^[a-z][a-z0-9_]{1,49}$/.test(assetKey) || typeof body.enabled !== "boolean") {
      return json({ error: "invalid_toggle" }, 400);
    }
    const updated = await adminRest(
      "catalog_assets",
      "asset_key=eq." + encodeURIComponent(assetKey) + "&select=app_ids",
      { method: "PATCH", headers: { Prefer: "return=representation" }, body: JSON.stringify({ enabled: body.enabled }) },
    );
    if (!Array.isArray(updated) || !updated.length) return json({ error: "not_found" }, 404);
    await adminAudit(updated[0].app_ids, body.enabled ? "enable" : "disable", assetKey);
    for (const appId of updated[0].app_ids) manifestCache.delete(appId);
    return json({ ok: true });
  }
  if (action === "admin_archive") {
    const assetKey = body.asset_key;
    if (typeof assetKey !== "string" || !/^[a-z][a-z0-9_]{1,49}$/.test(assetKey)) {
      return json({ error: "invalid_asset_key" }, 400);
    }
    if (requiredSlots.has(assetKey)) {
      return json({ error: "required_asset_cannot_be_archived" }, 409);
    }
    const existing = await adminRest(
      "catalog_assets",
      "select=app_ids,metadata&asset_key=eq." + encodeURIComponent(assetKey) + "&limit=1",
    );
    if (!Array.isArray(existing) || !existing.length) return json({ error: "not_found" }, 404);
    const metadata = existing[0].metadata && typeof existing[0].metadata === "object"
      ? existing[0].metadata : {};
    const updatedMetadata = { ...metadata, archived: true, archived_at: new Date().toISOString() };
    await adminRest(
      "catalog_assets",
      "asset_key=eq." + encodeURIComponent(assetKey),
      { method: "PATCH", headers: { Prefer: "return=minimal" },
        body: JSON.stringify({ enabled: false, metadata: updatedMetadata }) },
    );
    await adminAudit(existing[0].app_ids, "archive", assetKey);
    for (const appId of existing[0].app_ids) manifestCache.delete(appId);
    return json({ ok: true, archived: true });
  }
  if (action === "admin_upload") {
    const path = body.object_path;
    const encoded = body.file_base64;
    if (!validObjectPath(path) || typeof encoded !== "string" || encoded.length > 46_000_000) {
      return json({ error: "invalid_upload" }, 400);
    }
    let binary: Uint8Array;
    try { binary = Uint8Array.from(atob(encoded), (c) => c.charCodeAt(0)); }
    catch { return json({ error: "invalid_base64" }, 400); }
    if (!binary.length || binary.length > MAX_ASSET_BYTES) return json({ error: "asset_size_invalid" }, 413);
    const url = SUPABASE_URL + "/storage/v1/object/" + encodeURIComponent(BUCKET) + "/" + storagePath(path);
    const headers = authHeaders();
    headers.set("Content-Type", typeof body.content_type === "string" ? body.content_type : "application/octet-stream");
    headers.set("x-upsert", "true");
    const response = await fetch(url, { method: "POST", headers, body: binary });
    if (!response.ok) throw new Error("admin_storage_upload_" + response.status);
    return json({ ok: true, object_path: path, bytes: binary.byteLength });
  }
  if (action === "admin_ui_get") {
    const appId = body.app_id;
    if (appId !== "3105" && appId !== "3106") return json({ error: "invalid_app_id" }, 400);
    const rows = await adminRest("nexus_remote_ui_config",
      "select=app_id,config,version,published_at,updated_at&app_id=eq." + appId + "&limit=1");
    return json({ ok: true, config: rows?.[0] || { app_id: appId, config: {}, version: 1 } });
  }
  if (action === "admin_ui_save") {
    const appId = body.app_id;
    if ((appId !== "3105" && appId !== "3106") || !validUIConfig(body.config)) {
      return json({ error: "invalid_ui_config" }, 400);
    }
    if (typeof body.config.model3DURL === "string") {
      const models = await adminRest("catalog_assets",
        "select=asset_key,category,enabled,app_ids&asset_key=eq." +
          encodeURIComponent(body.config.model3DURL) + "&limit=1");
      if (!Array.isArray(models) || !models.length || models[0].category !== "model3d" ||
          models[0].enabled !== true || !Array.isArray(models[0].app_ids) ||
          !models[0].app_ids.includes(appId)) return json({ error: "model_asset_not_ready" }, 409);
    }
    if (typeof body.config.backgroundURL === "string" &&
        /^[a-z][a-z0-9_]{1,49}$/.test(body.config.backgroundURL)) {
      const backgrounds = await adminRest("catalog_assets",
        "select=asset_key,category,enabled,app_ids&asset_key=eq." +
          encodeURIComponent(body.config.backgroundURL) + "&limit=1");
      if (!Array.isArray(backgrounds) || !backgrounds.length ||
          !["image", "video"].includes(backgrounds[0].category) ||
          backgrounds[0].enabled !== true || !Array.isArray(backgrounds[0].app_ids) ||
          !backgrounds[0].app_ids.includes(appId)) return json({ error: "background_asset_not_ready" }, 409);
    }
    const current = await adminRest("nexus_remote_ui_config",
      "select=version&app_id=eq." + appId + "&limit=1");
    const version = (current?.[0]?.version || 0) + 1;
    const saved = await adminRest("nexus_remote_ui_config", "on_conflict=app_id", {
      method: "POST",
      headers: { Prefer: "resolution=merge-duplicates,return=representation" },
      body: JSON.stringify({ app_id: appId, config: body.config, version, published_at: new Date().toISOString(), updated_at: new Date().toISOString() }),
    });
    await adminAudit([appId], "publish", null, { config_version: version });
    manifestCache.delete(appId);
    return json({ ok: true, config: Array.isArray(saved) ? saved[0] : saved });
  }
  if (action === "admin_audit") {
    const rows = await adminRest("nexus_catalog_audit", "select=id,app_ids,action,asset_key,details,created_at&order=id.desc&limit=100");
    return json({ ok: true, events: rows });
  }
  return json({ error: "invalid_admin_action" }, 400);
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json({ error: "method_not_allowed" }, 405);
  let body: any;
  try { body = await req.json(); }
  catch { return json({ error: "invalid_json" }, 400); }
  try {
    if (body?.action === "login_background") {
      try {
        const appId = body.app_id;
        if (appId !== "3105" && appId !== "3106") return json({ error: "invalid_app_id" }, 400);
        const rows = await rowsFor(appId);
        const asset = rows.get("vm_store_login_video");
        if (!asset || asset.enabled !== true || asset.category !== "video" ||
            asset.content_type !== "video/mp4") return json({ error: "login_background_not_ready" }, 404);
        const url = await signedPreview(asset.object_path);
        return json({ url, content_type: "video/mp4", expires_in: 600 });
      } catch (error) {
        console.error("Login background request failed:", error instanceof Error ? error.message : "unknown");
        return json({ error: "login_background_unavailable" }, 503);
      }
    }
    if (typeof body?.action === "string" && body.action.startsWith("admin_")) {
      if (!(await adminAuthorized(req))) return json({ error: "unauthorized" }, 401);
      return await handleAdmin(body);
    }
    if (!(await authorized(req))) return json({ error: "unauthorized" }, 401);
    const appId = body?.app_id;
    if (appId !== "3105" && appId !== "3106") return json({ error: "invalid_app_id" }, 400);
    if (body.action === "discover_items") {
      const region = body.region;
      const incoming = body.items;
      if (!["sg", "ind", "br"].includes(region) || !Array.isArray(incoming) ||
          incoming.length < 1 || incoming.length > 32) return json({ error: "invalid_discovery_payload" }, 400);
      const clean = incoming.map((item: any) => ({
        item_id: String(item?.item_id ?? ""),
        item_name: typeof item?.item_name === "string" ? item.item_name.slice(0, 120) : null,
        item_type: typeof item?.item_type === "string" ? item.item_type.slice(0, 60) : null,
        source_metadata: item?.source_metadata && typeof item.source_metadata === "object" &&
          !Array.isArray(item.source_metadata) ? item.source_metadata : {},
      })).filter((item: any) => /^[0-9]{1,16}$/.test(item.item_id));
      if (!clean.length) return json({ error: "no_valid_item_ids" }, 400);
      const ids = [...new Set(clean.map((item: any) => item.item_id))];
      const existing = await adminRest(
        "nexus_ff_catalog_items",
        "select=item_id,regions,seen_count&item_id=in.(" + ids.join(",") + ")",
      );
      const byId = new Map((Array.isArray(existing) ? existing : []).map((row: any) => [row.item_id, row]));
      const now = new Date().toISOString();
      const rows = ids.map((id) => {
        const item = clean.find((candidate: any) => candidate.item_id === id)!;
        const old: any = byId.get(id);
        const regions = [...new Set([...(Array.isArray(old?.regions) ? old.regions : []), region])];
        return {
          item_id: id, regions, item_name: item.item_name, item_type: item.item_type,
          source: "freefirecommunity", source_metadata: item.source_metadata,
          first_seen_at: old ? undefined : now, last_seen_at: now,
          seen_count: Number(old?.seen_count || 0) + 1, updated_at: now,
        };
      });
      const saved = await adminRest(
        "nexus_ff_catalog_items", "on_conflict=item_id",
        { method: "POST", headers: { Prefer: "resolution=merge-duplicates,return=representation" }, body: JSON.stringify(rows) },
      );
      return json({
        ok: true, discovered: ids.length,
        new_items: ids.filter((id) => !byId.has(id)).length,
        items: (Array.isArray(saved) ? saved : []).map((row: any) => ({
          item_id: row.item_id, regions: row.regions, thumbnail_status: row.thumbnail_status,
          model_status: row.model_status, first_seen_at: row.first_seen_at,
        })),
      });
    }
    if (body.action === "store_thumbnail") {
      const itemId = String(body.item_id ?? "");
      const encoded = body.image_base64;
      const contentType = body.content_type;
      if (!/^[0-9]{1,16}$/.test(itemId) || typeof encoded !== "string" ||
          encoded.length > 2_000_000 ||
          !["image/png", "image/jpeg", "image/webp"].includes(contentType)) {
        return json({ error: "invalid_thumbnail" }, 400);
      }
      let bytes: Uint8Array;
      try { bytes = Uint8Array.from(atob(encoded), (c) => c.charCodeAt(0)); }
      catch { return json({ error: "invalid_thumbnail_base64" }, 400); }
      if (!bytes.length || bytes.length > 1_500_000) return json({ error: "thumbnail_size_invalid" }, 413);
      const ext = contentType === "image/png" ? "png" : contentType === "image/webp" ? "webp" : "jpg";
      const path = "freefire-thumbnails/" + itemId + "." + ext;
      const headers = authHeaders();
      headers.set("Content-Type", contentType);
      headers.set("x-upsert", "true");
      const upload = await fetch(
        SUPABASE_URL + "/storage/v1/object/" + encodeURIComponent(BUCKET) + "/" + storagePath(path),
        { method: "POST", headers, body: bytes },
      );
      if (!upload.ok) throw new Error("thumbnail_storage_http_" + upload.status);
      await adminRest(
        "nexus_ff_catalog_items",
        "item_id=eq." + itemId,
        { method: "PATCH", headers: { Prefer: "return=minimal" },
          body: JSON.stringify({ thumbnail_path: path, thumbnail_status: "stored", updated_at: new Date().toISOString() }) },
      );
      return json({ ok: true, item_id: itemId, thumbnail_status: "stored" });
    }
    if (body.action === "store_model") {
      const itemId = String(body.item_id ?? "");
      const encoded = body.model_base64;
      if (!/^[0-9]{1,16}$/.test(itemId) || typeof encoded !== "string" ||
          encoded.length > 11_200_000 || body.content_type !== "model/gltf-binary" ||
          body.model_status !== "approximate") {
        return json({ error: "invalid_model_payload" }, 400);
      }
      let bytes: Uint8Array;
      try { bytes = Uint8Array.from(atob(encoded), (c) => c.charCodeAt(0)); }
      catch { return json({ error: "invalid_model_base64" }, 400); }
      if (bytes.length < 32 || bytes.length > 8_000_000 ||
          new TextDecoder().decode(bytes.slice(0, 4)) !== "glTF") {
        return json({ error: "invalid_glb_header" }, 400);
      }
      const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
      if (view.getUint32(4, true) !== 2 || view.getUint32(8, true) !== bytes.length) {
        return json({ error: "invalid_glb_length_or_version" }, 400);
      }
      const jsonLength = view.getUint32(12, true);
      if (jsonLength < 2 || 20 + jsonLength > bytes.length ||
          view.getUint32(16, true) !== 0x4E4F534A) {
        return json({ error: "invalid_glb_json_chunk" }, 400);
      }
      let gltf: any;
      try { gltf = JSON.parse(new TextDecoder().decode(bytes.slice(20, 20 + jsonLength)).trim()); }
      catch { return json({ error: "invalid_glb_json" }, 400); }
      if (gltf?.asset?.version !== "2.0" ||
          gltf?.extras?.approximateGeometry !== true || gltf?.extras?.rigged !== false ||
          gltf?.extras?.validationStatus !== "3D_PENDING") {
        return json({ error: "model_geometry_metadata_invalid" }, 400);
      }
      const path = "freefire-models/" + itemId + ".glb";
      const headers = authHeaders();
      headers.set("Content-Type", "model/gltf-binary");
      headers.set("x-upsert", "true");
      const upload = await fetch(
        SUPABASE_URL + "/storage/v1/object/" + encodeURIComponent(BUCKET) + "/" + storagePath(path),
        { method: "POST", headers, body: bytes },
      );
      if (!upload.ok) throw new Error("model_storage_http_" + upload.status);
      const updated = await adminRest(
        "nexus_ff_catalog_items",
        "item_id=eq." + itemId,
        { method: "PATCH", headers: { Prefer: "return=representation" },
          body: JSON.stringify({ model_path: path, model_status: "approximate", updated_at: new Date().toISOString() }) },
      );
      if (!Array.isArray(updated) || updated.length !== 1) throw new Error("model_catalog_update_failed");
      return json({ ok: true, item_id: itemId, model_status: "approximate",
                    model_url: await signedPreview(path) });
    }
    if (body.action === "catalog_items") {
      const region = body.region;
      const requestedIds = body.item_ids;
      if (region !== undefined && !["sg", "ind", "br"].includes(region)) return json({ error: "invalid_region" }, 400);
      if (requestedIds !== undefined && (!Array.isArray(requestedIds) || requestedIds.length > 32 ||
          requestedIds.some((id: unknown) => typeof id !== "string" || !/^[0-9]{1,16}$/.test(id)))) {
        return json({ error: "invalid_item_ids" }, 400);
      }
      const uniqueIds = Array.isArray(requestedIds) ? [...new Set(requestedIds as string[])] : [];
      const filter = (region ? "&regions=cs.{"+region+"}" : "") +
        (uniqueIds.length ? "&item_id=in.(" + uniqueIds.join(",") + ")" : "");
      const rows = await adminRest(
        "nexus_ff_catalog_items",
        "select=item_id,regions,item_name,item_type,thumbnail_path,thumbnail_status,model_status,model_path,first_seen_at,last_seen_at,seen_count&order=last_seen_at.desc&limit=500" + filter,
      );
      const items = await mapLimit(Array.isArray(rows) ? rows : [], 6, async (row: any) => ({
        ...row,
        thumbnail_url: typeof row.thumbnail_path === "string" && row.thumbnail_path
          ? await signedPreview(row.thumbnail_path) : null,
        model_url: typeof row.model_path === "string" && row.model_path
          ? await signedPreview(row.model_path) : null,
      }));
      return json({ ok: true, count: items.length, items });
    }
    if (body.action === "catalog") {
      return new Response(await buildManifest(appId), {
        status: 200,
        headers: {
          "Content-Type": "application/json; charset=utf-8",
          "Cache-Control": "no-store",
          "X-Content-Type-Options": "nosniff",
        },
      });
    }
    if (body.action === "download") return await downloadAsset(appId, body.asset_key);
    return json({ error: "invalid_action" }, 400);
  } catch (error) {
    console.error("Private catalog request failed:", error instanceof Error ? error.message : "unknown");
    return json({ error: "private_catalog_unavailable" }, 503);
  }
});
