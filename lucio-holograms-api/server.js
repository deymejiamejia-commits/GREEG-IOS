import express from "express";
import crypto from "node:crypto";
import pg from "pg";

const { Pool } = pg;
const app = express();
const port = Number(process.env.PORT || 10000);
const pool = new Pool({
  connectionString: process.env.DATABASE_URL,
  ssl: process.env.DATABASE_URL?.includes("render.com") ? { rejectUnauthorized: false } : undefined,
  max: 5,
  idleTimeoutMillis: 30000,
  connectionTimeoutMillis: 10000
});

const SECTIONS = ["HOLOGRAMAS", "CABEZA", "CUELLO", "PECHO", "DRAG"];
const catalogSeed = [
  { slug: "holo-neblusa", name: "HOLO NEBLUSA", category: "HOLOGRAMAS", imageUrl: "https://i.postimg.cc/ry3P7x0w/HOLO-NEBLUSA.jpg" },
  { slug: "holo-tocino", name: "HOLO TOCINO", category: "HOLOGRAMAS", imageUrl: "https://i.postimg.cc/NGSzZm9f/HOLO-TOCINO.jpg" },
  { slug: "celeste", name: "CELESTE", category: "HOLOGRAMAS", imageUrl: "https://i.postimg.cc/pLXzZ1WC/CELESTE.jpg" },
  { slug: "morado", name: "MORADO", category: "HOLOGRAMAS", imageUrl: "https://i.postimg.cc/L86LT09T/MORADO.jpg" }
];

function validSlug(slug) { return typeof slug === "string" && /^[a-z0-9-]{2,64}$/.test(slug); }
function safeEqual(a, b) {
  if (typeof a !== "string" || typeof b !== "string") return false;
  const aa = Buffer.from(a);
  const bb = Buffer.from(b);
  return aa.length === bb.length && crypto.timingSafeEqual(aa, bb);
}
function tokenFrom(req) {
  const value = req.get("authorization") || "";
  return value.startsWith("Bearer ") ? value.slice(7) : "";
}
let dbReady = false;
function requireDb(_req, res, next) {
  if (!dbReady) return res.status(503).json({ error: "database_not_ready" });
  next();
}
function requireAppToken(req, res, next) {
  if (!process.env.LUCIO_API_TOKEN || !safeEqual(tokenFrom(req), process.env.LUCIO_API_TOKEN)) {
    return res.status(401).json({ error: "unauthorized" });
  }
  next();
}
function requireAdmin(req, res, next) {
  if (!process.env.LUCIO_ADMIN_TOKEN || !safeEqual(tokenFrom(req), process.env.LUCIO_ADMIN_TOKEN)) {
    return res.status(401).json({ error: "admin_unauthorized" });
  }
  next();
}

app.get("/admin", (_req, res) => res.sendFile(new URL("./admin.html", import.meta.url).pathname));

app.get("/healthz", async (_req, res) => {
  try {
    await pool.query("SELECT 1");
    res.json({ ok: true, service: "lucio-holograms-api", database: "connected" });
  } catch {
    res.status(503).json({ ok: false, database: "unavailable" });
  }
});

app.get("/v1/catalog", requireDb, requireAppToken, async (_req, res) => {
  const result = await pool.query(
    "SELECT slug, name, category, image_url AS \"imageUrl\", package_sha256 AS \"packageSha256\", package_size AS \"packageSize\", updated_at AS \"updatedAt\" FROM holograms WHERE enabled = TRUE ORDER BY category, sort_order, name"
  );
  res.set("Cache-Control", "no-store").json({ items: result.rows });
});

app.get("/v1/packages/:slug", requireDb, requireAppToken, async (req, res) => {
  const result = await pool.query(
    "SELECT name, package_data, package_sha256 FROM holograms WHERE slug = $1 AND enabled = TRUE",
    [req.params.slug]
  );
  if (!result.rowCount || !result.rows[0].package_data) return res.status(404).json({ error: "package_not_uploaded" });
  const item = result.rows[0];
  res.set({
    "Content-Type": "application/octet-stream",
    "Content-Disposition": `attachment; filename="${req.params.slug}.bin"`,
    "X-Content-SHA256": item.package_sha256,
    "Cache-Control": "no-store"
  });
  res.send(item.package_data);
});

app.get("/admin/v1/catalog", requireDb, requireAdmin, async (_req, res) => {
  const result = await pool.query("SELECT slug, name, category, image_url, enabled, sort_order, package_sha256, package_size FROM holograms ORDER BY category, sort_order, name");
  const items = result.rows.map(row => ({ slug: row.slug, name: row.name, category: row.category, imageUrl: row.image_url, enabled: row.enabled, sortOrder: row.sort_order, packageSha256: row.package_sha256, packageSize: row.package_size }));
  res.set("Cache-Control", "no-store").json({ items });
});
app.put("/admin/v1/catalog/:slug", requireDb, requireAdmin, express.json({ limit: "32kb" }), async (req, res) => {
  const body = req.body || {};
  const name = body.name;
  const category = body.category || "HOLOGRAMAS";
  const imageUrl = body.imageUrl || null;
  const enabled = body.enabled !== false;
  const sortOrder = Number(body.sortOrder) || 0;
  if (!validSlug(req.params.slug) || typeof name !== "string" || !name.trim() || !SECTIONS.includes(category)) return res.status(400).json({ error: "invalid_catalog_item" });
  const result = await pool.query("INSERT INTO holograms (slug,name,category,image_url,enabled,sort_order) VALUES ($1,$2,$3,$4,$5,$6) ON CONFLICT (slug) DO UPDATE SET name=EXCLUDED.name,category=EXCLUDED.category,image_url=EXCLUDED.image_url,enabled=EXCLUDED.enabled,sort_order=EXCLUDED.sort_order,updated_at=NOW() RETURNING slug,name,category,image_url,enabled,sort_order", [req.params.slug,name.trim(),category,imageUrl,enabled,sortOrder]);
  res.json(result.rows[0]);
});
app.put("/admin/v1/packages/:slug", requireDb, requireAdmin, express.raw({ type: ["application/octet-stream", "application/zip", "application/x-zip-compressed"], limit: "250mb" }), async (req, res) => {
  if (!/^[a-z0-9-]{2,64}$/.test(req.params.slug)) return res.status(400).json({ error: "invalid_slug" });
  if (!Buffer.isBuffer(req.body) || req.body.length === 0) return res.status(400).json({ error: "empty_package" });
  const digest = crypto.createHash("sha256").update(req.body).digest("hex");
  const result = await pool.query(
    `UPDATE holograms SET package_data=$2, package_sha256=$3, package_size=$4, updated_at=NOW()
     WHERE slug=$1 RETURNING slug, name, package_sha256 AS "packageSha256", package_size AS "packageSize"`,
    [req.params.slug, req.body, digest, req.body.length]
  );
  if (!result.rowCount) return res.status(404).json({ error: "catalog_item_not_found" });
  res.json(result.rows[0]);
});

app.delete("/admin/v1/packages/:slug", requireDb, requireAdmin, async (req, res) => {
  const result = await pool.query(
    "UPDATE holograms SET package_data=NULL, package_sha256=NULL, package_size=NULL, updated_at=NOW() WHERE slug=$1 RETURNING slug",
    [req.params.slug]
  );
  if (!result.rowCount) return res.status(404).json({ error: "catalog_item_not_found" });
  res.json({ ok: true, slug: result.rows[0].slug });
});

async function initializeDatabase() {
  await pool.query(`
    CREATE TABLE IF NOT EXISTS holograms (
      slug TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      image_url TEXT,
      enabled BOOLEAN NOT NULL DEFAULT TRUE,
      sort_order INTEGER NOT NULL DEFAULT 0,
      package_data BYTEA,
      package_sha256 TEXT,
      package_size BIGINT,
      created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
      updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
    )
  `);
  await pool.query("ALTER TABLE holograms ADD COLUMN IF NOT EXISTS category TEXT NOT NULL DEFAULT 'HOLOGRAMAS'");
  await pool.query("ALTER TABLE holograms DROP CONSTRAINT IF EXISTS holograms_category_check");
  await pool.query("ALTER TABLE holograms ADD CONSTRAINT holograms_category_check CHECK (category IN ('HOLOGRAMAS','CABEZA','CUELLO','PECHO','DRAG'))");
  for (const [index, item] of catalogSeed.entries()) {
    await pool.query(
      `INSERT INTO holograms (slug, name, category, image_url, sort_order) VALUES ($1, $2, $3, $4, $5) ON CONFLICT (slug) DO UPDATE SET category=EXCLUDED.category`,
      [item.slug, item.name, item.category, item.imageUrl, index + 1]
    );
  }
}

app.listen(port, "0.0.0.0", () => console.log(`LUCIO hologram API listening on ${port}`));
(async () => {
  for (;;) {
    if (!process.env.DATABASE_URL) {
      console.error("DATABASE_URL is not configured; database initialization will retry.");
    } else {
      try {
        await initializeDatabase();
        dbReady = true;
        console.log("LUCIO hologram catalog database is ready.");
        break;
      } catch (error) {
        console.error("Database initialization failed; retrying:", error.message);
      }
    }
    await new Promise(resolve => setTimeout(resolve, 15000));
  }
})();
