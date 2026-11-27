export interface RelayEnv {
  DB: D1Database;
  APNS_TEAM_ID?: string;
  APNS_KEY_ID?: string;
  APNS_PRIVATE_KEY?: string;
  APNS_TOPIC?: string;
  sendAPNs?: (url: string, init: RequestInit) => Promise<Response>;
}

type RelayContext = { waitUntil(promise: Promise<unknown>): void };
type ChannelRow = { id: string; mac_name: string; upload_token_hash: string; snapshot_json: string | null; snapshot_version: number; last_upload_at: string | null };
type DeviceRow = { id: string; channel_id: string; name: string; read_token_hash: string; apns_token: string | null; apns_environment: string | null; last_push_at: string | null; push_type: "background" | "widgets"; session_notifications_enabled: number };
type SessionEvent = { schemaVersion: 1; eventID: string; kind: "finished" | "error" | "permission_needed"; sessionTitle: string; workspaceName: string; occurredAt: string };
type SessionEventRow = { event_id: string; kind: SessionEvent["kind"]; session_title: string; workspace_name: string; occurred_at: string };
type RemoteToolRow = { id: string; channel_id: string; name: string; symbol_name: string; website_url: string | null; write_token_hash: string; snapshot_json: string | null; created_at: string; last_upload_at: string | null };
type FeedbackSubmission = { schemaVersion: 1; content: string; platform: string; systemVersion: string; architecture: string; locale: string; language: string; appVersion: string; appBuild: string; appBundleIdentifier: string; submittedAt: string };

const encoder = new TextEncoder();
const pairingAlphabet = "0123456789";
const pairingLifetimeMs = 10 * 60_000;
const quotaPushIntervalMs = 20 * 60_000;
const maximumBodyBytes = 256 * 1024;
let cachedProviderToken: { value: string; createdAt: number } | undefined;
let schemaReady: Promise<void> | undefined;

export async function handleRelayRequest(request: Request, env: RelayEnv, ctx: RelayContext): Promise<Response | null> {
  const url = new URL(request.url);
  if (!url.pathname.startsWith("/api/v1/")) return null;
  // Respond to browser preflight requests without granting any cross-origin access.
  // Native Mac and iOS clients never send preflights; browser origins are denied by omission.
  if (request.method === "OPTIONS") return new Response(null, { status: 204 });
  if (!env.DB) return json({ error: "Relay storage is unavailable." }, 503);

  try {
    await ensureRelaySchema(env.DB);
    if (request.method === "POST" && url.pathname === "/api/v1/feedback") {
      const address = clientAddress(request);
      await enforceRateLimit(env.DB, `feedback-hour:${address}`, 10, 60 * 60_000);
      await enforceRateLimit(env.DB, `feedback-day:${address}`, 30, 24 * 60 * 60_000);
      ctx.waitUntil(pruneFeedback(env.DB));
      const payload = await readJSON(request);
      validateFeedback(payload);
      const feedback = payload as FeedbackSubmission;
      const id = crypto.randomUUID();
      const receivedAt = new Date().toISOString();
      await env.DB.prepare(
        `INSERT INTO app_feedback (id, content, platform, system_version, architecture, locale,
         language, app_version, app_build, app_bundle_identifier, submitted_at, received_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
      ).bind(
        id, feedback.content.trim(), feedback.platform, feedback.systemVersion,
        feedback.architecture, feedback.locale, feedback.language, feedback.appVersion,
        feedback.appBuild, feedback.appBundleIdentifier, feedback.submittedAt, receivedAt
      ).run();
      return json({ id, receivedAt }, 201);
    }

    if (request.method === "POST" && url.pathname === "/api/v1/channels") {
      await enforceRateLimit(env.DB, `create:${clientAddress(request)}`, 10, 60 * 60_000);
      const payload = await readJSON(request) as { macName?: string };
      const macName = cleanName(payload.macName, "Mac");
      const channelID = crypto.randomUUID();
      const uploadToken = randomToken("usg_mac_");
      const now = new Date();
      await env.DB.prepare("INSERT INTO relay_channels (id, mac_name, upload_token_hash, created_at) VALUES (?, ?, ?, ?)")
        .bind(channelID, macName, await sha256(uploadToken), now.toISOString()).run();
      const pairing = await createPairing(env.DB, channelID, now);
      return json({ channelID, uploadToken, macName, ...pairing }, 201);
    }

    if (request.method === "POST" && url.pathname === "/api/v1/pairings/claim") {
      // Per-IP rate limit is the only brute-force protection here.
      // A wrong code yields a null row (lookup is by code_hash), so failed_attempts cannot be
      // incremented per pairing — the column exists but is not used.
      // Code space: 10^8 combinations × 10-minute expiry × ≤20 attempts per 15 min ≈ negligible
      // guessing probability; 20/15 min is intentionally tight.
      await enforceRateLimit(env.DB, `claim:${clientAddress(request)}`, 20, 15 * 60_000);
      ctx.waitUntil(pruneRateLimits(env.DB));
      const payload = await readJSON(request) as { code?: string; deviceName?: string };
      const normalizedCode = normalizeCode(payload.code);
      const pairing = await env.DB.prepare(
        "SELECT id, channel_id, expires_at, claimed_at FROM relay_pairings WHERE code_hash = ?"
      ).bind(await sha256(normalizedCode)).first<{ id: string; channel_id: string; expires_at: string; claimed_at: string | null }>();
      if (!pairing || pairing.claimed_at || Date.parse(pairing.expires_at) <= Date.now()) {
        return json({ error: "That pairing code is invalid or expired." }, 400);
      }
      const deviceID = crypto.randomUUID();
      const readToken = randomToken("usg_ios_");
      const now = new Date().toISOString();
      const deviceName = cleanName(payload.deviceName, "iPhone");
      const claim = await env.DB.prepare("UPDATE relay_pairings SET claimed_at = ? WHERE id = ? AND claimed_at IS NULL")
        .bind(now, pairing.id).run();
      if ((claim.meta.changes ?? 0) !== 1) return json({ error: "That pairing code is invalid or expired." }, 400);
      const inserted = await insertDeviceWithinLimit(env.DB, {
        id: deviceID, channelID: pairing.channel_id, name: deviceName, readTokenHash: await sha256(readToken), now,
      });
      if (!inserted) {
        // Hand the code back so the Mac's list does not show a phantom device.
        await env.DB.prepare("UPDATE relay_pairings SET claimed_at = NULL WHERE id = ?").bind(pairing.id).run();
        return json({ error: "This Mac already has the maximum number of paired devices." }, 409);
      }
      const channel = await channelByID(env.DB, pairing.channel_id);
      return json({ channelID: pairing.channel_id, deviceID, readToken, macName: channel?.mac_name ?? "Mac" }, 201);
    }

    if (request.method === "POST" && url.pathname === "/api/v1/tool-pairings/claim") {
      // Same brute-force design as /pairings/claim: per-IP rate limit only (see comment there).
      await enforceRateLimit(env.DB, `tool-claim:${clientAddress(request)}`, 20, 15 * 60_000);
      const payload = await readJSON(request) as { code?: string; toolName?: string; symbolName?: string; websiteURL?: string };
      const normalizedCode = normalizeCode(payload.code);
      const pairing = await env.DB.prepare(
        "SELECT id, channel_id, expires_at, claimed_at FROM relay_tool_pairings WHERE code_hash = ?"
      ).bind(await sha256(normalizedCode)).first<{ id: string; channel_id: string; expires_at: string; claimed_at: string | null }>();
      if (!pairing || pairing.claimed_at || Date.parse(pairing.expires_at) <= Date.now()) {
        return json({ error: "That pairing code is invalid or expired." }, 400);
      }
      const toolID = crypto.randomUUID();
      const writeToken = randomToken("usg_tool_");
      const now = new Date().toISOString();
      const toolName = cleanName(payload.toolName, "Remote AI Tool");
      const symbolName = cleanSymbolName(payload.symbolName);
      const websiteURL = cleanWebsiteURL(payload.websiteURL);
      const claim = await env.DB.prepare("UPDATE relay_tool_pairings SET claimed_at = ? WHERE id = ? AND claimed_at IS NULL")
        .bind(now, pairing.id).run();
      if ((claim.meta.changes ?? 0) !== 1) return json({ error: "That pairing code is invalid or expired." }, 400);
      const inserted = await env.DB.prepare(
        `INSERT INTO relay_remote_tools (id, channel_id, name, symbol_name, website_url, write_token_hash, created_at)
         SELECT ?1, ?2, ?3, ?4, ?5, ?6, ?7
         WHERE (SELECT COUNT(*) FROM relay_remote_tools WHERE channel_id = ?2) < ?8`
      ).bind(toolID, pairing.channel_id, toolName, symbolName, websiteURL, await sha256(writeToken), now, maximumRemoteToolsPerChannel).run();
      if ((inserted.meta.changes ?? 0) !== 1) {
        await env.DB.prepare("UPDATE relay_tool_pairings SET claimed_at = NULL WHERE id = ?").bind(pairing.id).run();
        return json({ error: "This Mac already has the maximum number of remote tools." }, 409);
      }
      const uploadURL = `${url.origin}/api/v1/channels/${pairing.channel_id}/tools/${toolID}/snapshot`;
      return json({ channelID: pairing.channel_id, toolID, writeToken, uploadURL }, 201);
    }

    const channelMatch = url.pathname.match(/^\/api\/v1\/channels\/([^/]+)(?:\/(.*))?$/);
    if (!channelMatch) return json({ error: "Not found." }, 404);
    const channelID = channelMatch[1];
    const tail = channelMatch[2] ?? "";
    const channel = await channelByID(env.DB, channelID);
    if (!channel) return json({ error: "This connection is no longer available.", code: "channel_not_found" }, 404);

    if (request.method === "POST" && tail === "pairings") {
      if (!await authorizeMac(request, channel)) return unauthorized();
      // A person pairs a handful of devices; a leaked upload token must not fill the table.
      await enforceRateLimit(env.DB, `pairings:${channelID}`, 30, 60 * 60_000);
      return json(await createPairing(env.DB, channelID, new Date()), 201);
    }

    if (request.method === "POST" && tail === "tool-pairings") {
      if (!await authorizeMac(request, channel)) return unauthorized();
      await enforceRateLimit(env.DB, `tool-pairings:${channelID}`, 30, 60 * 60_000);
      return json(await createToolPairing(env.DB, channelID, new Date()), 201);
    }

    const watchDeviceMatch = tail.match(/^watch-devices\/([^/]+)$/);
    if (watchDeviceMatch && request.method === "POST") {
      const provisioningToken = bearer(request);
      if (!provisioningToken?.startsWith("usg_ios_")) return unauthorized();
      const phone = await authorizePhone(request, env.DB, channelID);
      if (!phone) return unauthorized();
      const watchDeviceID = watchDeviceMatch[1].toLowerCase();
      if (!isUUID(watchDeviceID)) return json({ error: "Invalid Watch device identifier." }, 400);
      const existing = await env.DB.prepare("SELECT channel_id FROM relay_devices WHERE id = ?")
        .bind(watchDeviceID).first<{ channel_id: string }>();
      if (existing && existing.channel_id !== channelID) {
        return json({ error: "That Watch device identifier is already in use." }, 409);
      }
      const payload = await readJSON(request) as { deviceName?: string };
      const deviceName = cleanName(payload.deviceName, "Apple Watch");
      const readToken = randomToken("usg_watch_");
      const now = new Date().toISOString();
      const inserted = await insertDeviceWithinLimit(env.DB, {
        id: watchDeviceID, channelID, name: deviceName, readTokenHash: await sha256(readToken), now, parentPhoneID: phone.id,
      });
      if (!inserted) return json({ error: "This Mac already has the maximum number of paired devices." }, 409);
      return json({ channelID, deviceID: watchDeviceID, readToken, macName: channel.mac_name }, 201);
    }

    if (request.method === "PUT" && tail === "snapshot") {
      if (!await authorizeMac(request, channel)) return unauthorized();
      // A Mac uploads only when its rail changes, at most about once a second; 600 an hour leaves
      // room for a busy session while bounding what a leaked token or retry loop can write.
      await enforceRateLimit(env.DB, `snapshot:${channelID}`, 600, 60 * 60_000);
      const payload = await readJSON(request);
      validateSnapshot(payload);
      const canonical = JSON.stringify(payload);
      const sessionStatusChanged = sessionStatusSignature(payload)
        !== sessionStatusSignature(channel.snapshot_json ? JSON.parse(channel.snapshot_json) : null);
      const snapshotHash = await sha256(canonical);
      const now = new Date().toISOString();
      const existingHash = await env.DB.prepare("SELECT snapshot_hash FROM relay_channels WHERE id = ?").bind(channelID).first<{ snapshot_hash: string | null }>();
      const changed = existingHash?.snapshot_hash !== snapshotHash;
      await env.DB.prepare(
        `UPDATE relay_channels SET snapshot_json = ?, snapshot_hash = ?, last_upload_at = ?,
         snapshot_version = snapshot_version + ? WHERE id = ?`
      ).bind(canonical, snapshotHash, now, changed ? 1 : 0, channelID).run();
      const updated = await channelByID(env.DB, channelID);
      if (changed && updated) ctx.waitUntil(pushChannel(env, updated, sessionStatusChanged));
      return json({ version: updated?.snapshot_version ?? channel.snapshot_version, serverReceivedAt: now, changed });
    }

    if (request.method === "POST" && tail === "session-events") {
      if (!await authorizeMac(request, channel)) return unauthorized();
      await enforceRateLimit(env.DB, `events:${channelID}`, 240, 60 * 60_000);
      const event = await readJSON(request);
      validateSessionEvent(event);
      event.occurredAt = clampedOccurredAt(event.occurredAt);
      // Any paired device keeps an Activities inbox, so the event is stored for
      // it; only devices that asked for alerts are pushed (see pushSessionEvent).
      const pairedDevice = await env.DB.prepare(
        "SELECT id FROM relay_devices WHERE channel_id = ? LIMIT 1"
      ).bind(channelID).first<{ id: string }>();
      if (!pairedDevice) return json({ accepted: true, delivered: false }, 202);
      const inserted = await storeSessionEvent(env.DB, channelID, event);
      if (inserted) ctx.waitUntil(pushSessionEvent(env, channel, event));
      return json({ accepted: true, duplicate: !inserted }, 202);
    }

    if (request.method === "GET" && tail === "snapshot") {
      const device = await authorizePhone(request, env.DB, channelID);
      if (!device) return unauthorized();
      await markDeviceSeen(env.DB, device.id);
      if (!channel.snapshot_json) return json({ error: "The Mac has not uploaded limits yet." }, 404);
      const etag = `\"${channel.snapshot_version}\"`;
      if (request.headers.get("if-none-match") === etag) return new Response(null, { status: 304, headers: { etag } });
      return json({ schemaVersion: 1, version: channel.snapshot_version, serverReceivedAt: channel.last_upload_at, macName: channel.mac_name, snapshot: JSON.parse(channel.snapshot_json) }, 200, { etag });
    }

    if (request.method === "GET" && tail === "session-events") {
      const device = await authorizePhone(request, env.DB, channelID);
      if (!device) return unauthorized();
      await markDeviceSeen(env.DB, device.id);
      const rows = await env.DB.prepare(
        "SELECT event_id, kind, session_title, workspace_name, occurred_at FROM relay_session_events WHERE channel_id = ? ORDER BY occurred_at DESC, received_at DESC LIMIT 100"
      ).bind(channelID).all<SessionEventRow>();
      return json({ events: rows.results.map(event => ({
        id: event.event_id,
        kind: event.kind,
        sessionTitle: event.session_title,
        workspaceName: event.workspace_name,
        occurredAt: event.occurred_at,
      })) });
    }

    if (request.method === "GET" && tail === "devices") {
      if (!await authorizeMac(request, channel)) return unauthorized();
      const rows = await env.DB.prepare("SELECT id, name, created_at, last_seen_at, parent_phone_id FROM relay_devices WHERE channel_id = ? ORDER BY created_at")
        .bind(channelID).all();
      return json({ devices: rows.results });
    }

    if (request.method === "GET" && tail === "tools") {
      if (!await authorizeMac(request, channel)) return unauthorized();
      const rows = await env.DB.prepare("SELECT id, name, symbol_name, website_url, snapshot_json, created_at, last_upload_at FROM relay_remote_tools WHERE channel_id = ? ORDER BY created_at")
        .bind(channelID).all<RemoteToolRow>();
      return json({ tools: rows.results.map(tool => ({
        id: tool.id,
        name: tool.name,
        symbolName: tool.symbol_name,
        websiteURL: tool.website_url,
        createdAt: tool.created_at,
        lastUploadAt: tool.last_upload_at,
        snapshot: tool.snapshot_json ? JSON.parse(tool.snapshot_json) : null,
      })) });
    }

    const toolSnapshotMatch = tail.match(/^tools\/([^/]+)\/snapshot$/);
    if (toolSnapshotMatch && request.method === "PUT") {
      const tool = await remoteToolByID(env.DB, channelID, toolSnapshotMatch[1]);
      if (!tool || !await authorizeRemoteTool(request, tool)) return unauthorized();
      await enforceRateLimit(env.DB, `tool-snapshot:${tool.id}`, 600, 60 * 60_000);
      const payload = await readJSON(request);
      validateRemoteToolSnapshot(payload);
      const now = new Date().toISOString();
      await env.DB.prepare("UPDATE relay_remote_tools SET snapshot_json = ?, last_upload_at = ? WHERE id = ? AND channel_id = ?")
        .bind(JSON.stringify(payload), now, tool.id, channelID).run();
      return json({ accepted: true, serverReceivedAt: now });
    }

    const remoteToolMatch = tail.match(/^tools\/([^/]+)$/);
    if (remoteToolMatch && request.method === "DELETE") {
      if (!await authorizeMac(request, channel)) return unauthorized();
      await env.DB.prepare("DELETE FROM relay_remote_tools WHERE id = ? AND channel_id = ?")
        .bind(remoteToolMatch[1], channelID).run();
      return new Response(null, { status: 204 });
    }

    const deviceMatch = tail.match(/^devices\/([^/]+)$/);
    if (deviceMatch && request.method === "PUT") {
      const device = await authorizePhone(request, env.DB, channelID);
      if (!device || device.id !== deviceMatch[1]) return unauthorized();
      const payload = await readJSON(request) as { apnsToken?: string; environment?: string; pushType?: "widgets" | "background"; sessionNotificationsEnabled?: boolean };
      if (!/^[a-fA-F0-9]{32,256}$/.test(payload.apnsToken ?? "") || !["sandbox", "production"].includes(payload.environment ?? "")) {
        return json({ error: "Invalid APNs registration." }, 400);
      }
      if (payload.sessionNotificationsEnabled != null && typeof payload.sessionNotificationsEnabled !== "boolean") {
        return json({ error: "Invalid notification preference." }, 400);
      }
      if (payload.pushType !== undefined && payload.pushType !== "widgets" && payload.pushType !== "background") {
        return json({ error: "Invalid push type." }, 400);
      }
      const pushType = payload.pushType ?? "background";
      if (pushType === "widgets" && payload.sessionNotificationsEnabled === true) {
        return json({ error: "Widget devices cannot receive session alerts." }, 400);
      }
      // A client that only refreshes its APNs token leaves the notification preference alone.
      const notificationsEnabled = pushType === "widgets" ? 0
        : payload.sessionNotificationsEnabled == null ? null : Number(payload.sessionNotificationsEnabled);
      await env.DB.prepare("UPDATE relay_devices SET apns_token = ?, apns_environment = ?, session_notifications_enabled = COALESCE(?, session_notifications_enabled), push_type = ?, last_seen_at = ? WHERE id = ?")
        .bind(payload.apnsToken!.toLowerCase(), payload.environment, notificationsEnabled, pushType, new Date().toISOString(), device.id).run();
      return json({ registered: true });
    }

    if (deviceMatch && request.method === "DELETE") {
      const macAuthorized = await authorizeMac(request, channel);
      const phone = macAuthorized ? null : await authorizePhone(request, env.DB, channelID);
      if (!macAuthorized && phone?.id !== deviceMatch[1]) return unauthorized();
      await env.DB.prepare("DELETE FROM relay_devices WHERE id = ? AND channel_id = ?").bind(deviceMatch[1], channelID).run();
      return new Response(null, { status: 204 });
    }

    if (request.method === "DELETE" && tail === "") {
      if (!await authorizeMac(request, channel)) return unauthorized();
      await env.DB.prepare("DELETE FROM relay_channels WHERE id = ?").bind(channelID).run();
      return new Response(null, { status: 204 });
    }
    return json({ error: "Not found." }, 404);
  } catch (error) {
    if (error instanceof RelayError) return json({ error: error.message }, error.status);
    return json({ error: "Relay request failed." }, 500);
  }
}

async function ensureRelaySchema(db: D1Database) {
  if (!schemaReady) {
    schemaReady = (async () => {
      await db.batch([
        db.prepare("CREATE TABLE IF NOT EXISTS relay_channels (id TEXT PRIMARY KEY NOT NULL, mac_name TEXT NOT NULL, upload_token_hash TEXT NOT NULL UNIQUE, snapshot_json TEXT, snapshot_hash TEXT, snapshot_version INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL, last_upload_at TEXT)"),
        db.prepare("CREATE TABLE IF NOT EXISTS relay_pairings (id TEXT PRIMARY KEY NOT NULL, channel_id TEXT NOT NULL REFERENCES relay_channels(id) ON DELETE CASCADE, code_hash TEXT NOT NULL UNIQUE, expires_at TEXT NOT NULL, claimed_at TEXT, failed_attempts INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL)"),
        db.prepare("CREATE TABLE IF NOT EXISTS relay_devices (id TEXT PRIMARY KEY NOT NULL, channel_id TEXT NOT NULL REFERENCES relay_channels(id) ON DELETE CASCADE, name TEXT NOT NULL, read_token_hash TEXT NOT NULL UNIQUE, apns_token TEXT, apns_environment TEXT, last_push_at TEXT, push_type TEXT NOT NULL DEFAULT 'background', session_notifications_enabled INTEGER NOT NULL DEFAULT 0, parent_phone_id TEXT, created_at TEXT NOT NULL, last_seen_at TEXT NOT NULL)"),
        db.prepare("CREATE INDEX IF NOT EXISTS relay_devices_channel_idx ON relay_devices(channel_id)"),
        db.prepare("CREATE TABLE IF NOT EXISTS relay_tool_pairings (id TEXT PRIMARY KEY NOT NULL, channel_id TEXT NOT NULL REFERENCES relay_channels(id) ON DELETE CASCADE, code_hash TEXT NOT NULL UNIQUE, expires_at TEXT NOT NULL, claimed_at TEXT, created_at TEXT NOT NULL)"),
        db.prepare("CREATE TABLE IF NOT EXISTS relay_remote_tools (id TEXT PRIMARY KEY NOT NULL, channel_id TEXT NOT NULL REFERENCES relay_channels(id) ON DELETE CASCADE, name TEXT NOT NULL, symbol_name TEXT NOT NULL, website_url TEXT, write_token_hash TEXT NOT NULL UNIQUE, snapshot_json TEXT, created_at TEXT NOT NULL, last_upload_at TEXT)"),
        db.prepare("CREATE INDEX IF NOT EXISTS relay_remote_tools_channel_idx ON relay_remote_tools(channel_id)"),
        db.prepare("CREATE TABLE IF NOT EXISTS relay_session_events (id TEXT PRIMARY KEY NOT NULL, channel_id TEXT NOT NULL REFERENCES relay_channels(id) ON DELETE CASCADE, event_id TEXT NOT NULL, kind TEXT NOT NULL, session_title TEXT NOT NULL, workspace_name TEXT NOT NULL, occurred_at TEXT NOT NULL, received_at TEXT NOT NULL)"),
        db.prepare("CREATE UNIQUE INDEX IF NOT EXISTS relay_session_events_channel_event_idx ON relay_session_events(channel_id, event_id)"),
        db.prepare("CREATE INDEX IF NOT EXISTS relay_session_events_channel_time_idx ON relay_session_events(channel_id, occurred_at DESC)"),
        db.prepare("CREATE TABLE IF NOT EXISTS relay_rate_limits (key TEXT PRIMARY KEY NOT NULL, count INTEGER NOT NULL, window_started_at TEXT NOT NULL)"),
        db.prepare("CREATE TABLE IF NOT EXISTS app_feedback (id TEXT PRIMARY KEY NOT NULL, content TEXT NOT NULL, platform TEXT NOT NULL, system_version TEXT NOT NULL, architecture TEXT NOT NULL, locale TEXT NOT NULL, language TEXT NOT NULL, app_version TEXT NOT NULL, app_build TEXT NOT NULL, app_bundle_identifier TEXT NOT NULL, submitted_at TEXT NOT NULL, received_at TEXT NOT NULL)"),
        db.prepare("CREATE INDEX IF NOT EXISTS app_feedback_received_at_idx ON app_feedback(received_at DESC)"),
      ]);
      const columns = await db.prepare("PRAGMA table_info(relay_devices)").all<{ name: string }>();
      for (const [name, type] of [
        ["session_notifications_enabled", "INTEGER NOT NULL DEFAULT 0"],
        ["parent_phone_id", "TEXT"],
        ["push_type", "TEXT NOT NULL DEFAULT 'background'"],
      ]) {
        if (columns.results.some(column => column.name === name)) continue;
        try {
          await db.prepare(`ALTER TABLE relay_devices ADD COLUMN ${name} ${type}`).run();
        } catch (error) {
          const refreshed = await db.prepare("PRAGMA table_info(relay_devices)").all<{ name: string }>();
          if (!refreshed.results.some(column => column.name === name)) throw error;
        }
      }
    })().catch(error => { schemaReady = undefined; throw error; });
  }
  await schemaReady;
}

class RelayError extends Error {
  readonly status: number;
  constructor(message: string, status: number) { super(message); this.status = status; }
}
async function readJSON(request: Request): Promise<unknown> {
  const length = Number(request.headers.get("content-length") ?? 0);
  if (length > maximumBodyBytes) throw new RelayError("Request body is too large.", 413);
  const text = await request.text();
  if (encoder.encode(text).byteLength > maximumBodyBytes) throw new RelayError("Request body is too large.", 413);
  try { return JSON.parse(text || "{}"); } catch { throw new RelayError("Request body must be valid JSON.", 400); }
}
function validateSnapshot(value: unknown): asserts value is Record<string, unknown> {
  const root = value as { schemaVersion?: unknown; generatedAt?: unknown; tools?: unknown; sessionStatus?: unknown };
  if (!root || !hasOnlyKeys(root, ["schemaVersion", "generatedAt", "tools", "sessionStatus"]) || root.schemaVersion !== 1 || !isDateString(root.generatedAt) || !Array.isArray(root.tools) || root.tools.length > 100 || (root.sessionStatus != null && !isSessionStatus(root.sessionStatus))) {
    throw new RelayError("Invalid snapshot schema.", 400);
  }
  for (const tool of root.tools as Array<{ id?: unknown; name?: unknown; symbolName?: unknown; resetCredits?: unknown; limits?: unknown; sessionStatus?: unknown }>) {
    if (!hasOnlyKeys(tool, ["id", "name", "symbolName", "resetCredits", "limits", "sessionStatus"]) || !isBoundedString(tool.id, 128) || !isBoundedString(tool.name, 128) || !isBoundedString(tool.symbolName, 128) || (tool.resetCredits != null && !isResetCredits(tool.resetCredits)) || !Array.isArray(tool.limits) || tool.limits.length > 100 || (tool.sessionStatus != null && !isSessionStatus(tool.sessionStatus))) {
      throw new RelayError("Invalid tool snapshot.", 400);
    }
    for (const limit of tool.limits as Array<{ id?: unknown; name?: unknown; planType?: unknown; primary?: unknown; secondary?: unknown }>) {
      if (!hasOnlyKeys(limit, ["id", "name", "planType", "primary", "secondary"]) || !isBoundedString(limit.id, 256) || !isBoundedString(limit.name, 128) || (limit.planType != null && !isBoundedString(limit.planType, 128)) || !isWindow(limit.primary) || (limit.secondary != null && !isWindow(limit.secondary))) {
        throw new RelayError("Invalid limit snapshot.", 400);
      }
    }
  }
}

function validateFeedback(value: unknown): asserts value is FeedbackSubmission {
  const feedback = value as Partial<FeedbackSubmission> | null;
  const keys = ["schemaVersion", "content", "platform", "systemVersion", "architecture", "locale", "language", "appVersion", "appBuild", "appBundleIdentifier", "submittedAt"];
  if (!feedback || !hasOnlyKeys(feedback, keys) || feedback.schemaVersion !== 1
    || !isBoundedString(feedback.content, 4_000) || feedback.content.trim().length === 0
    || !isBoundedString(feedback.platform, 64) || !isBoundedString(feedback.systemVersion, 256)
    || !isBoundedString(feedback.architecture, 64) || !isBoundedString(feedback.locale, 128)
    || !isBoundedString(feedback.language, 128) || !isBoundedString(feedback.appVersion, 64)
    || !isBoundedString(feedback.appBuild, 64) || !isBoundedString(feedback.appBundleIdentifier, 256)
    || !isDateString(feedback.submittedAt)) {
    throw new RelayError("Invalid feedback schema.", 400);
  }
}
function sessionStatusSignature(value: unknown) {
  const root = value as { tools?: unknown } | null;
  if (!root || !Array.isArray(root.tools)) return "[]";
  return JSON.stringify(root.tools.map(tool => {
    const value = tool as { id?: unknown; sessionStatus?: unknown };
    return [value.id, value.sessionStatus ?? null];
  }));
}
function isResetCredits(value: unknown) {
  const credits = value as { availableCount?: unknown; expiresAt?: unknown; credits?: unknown } | null;
  return !!credits
    && hasOnlyKeys(credits, ["availableCount", "expiresAt", "credits"])
    && Number.isInteger(credits.availableCount)
    && Number(credits.availableCount) >= 0
    && Number(credits.availableCount) <= 1_000
    && (credits.expiresAt == null || isDateString(credits.expiresAt))
    && (credits.credits === undefined || isResetCreditList(credits.credits));
}
function isResetCreditList(value: unknown) {
  if (!Array.isArray(value) || value.length > 20) return false;
  const ids = new Set<string>();
  for (const entry of value as unknown[]) {
    const credit = entry as { id?: unknown; title?: unknown; expiresAt?: unknown; detail?: unknown } | null;
    if (!credit || !hasOnlyKeys(credit, ["id", "title", "expiresAt", "detail"])
      || !isBoundedString(credit.id, 128)
      || !isBoundedString(credit.title, 80)
      || (credit.expiresAt !== undefined && !isDateString(credit.expiresAt))
      || (credit.detail !== undefined && !isBoundedString(credit.detail, 300))
      || ids.has(credit.id)) {
      return false;
    }
    ids.add(credit.id);
  }
  return true;
}
function isSessionStatus(value: unknown) {
  const status = value as { phase?: unknown; updatedAt?: unknown } | null;
  return !!status
    && hasOnlyKeys(status, ["phase", "updatedAt"])
    && typeof status.phase === "string"
    && ["idle", "thinking", "complete", "needsInput", "error"].includes(status.phase)
    && isDateString(status.updatedAt);
}
function validateRemoteToolSnapshot(value: unknown): asserts value is Record<string, unknown> {
  const root = value as { schemaVersion?: unknown; generatedAt?: unknown; limits?: unknown };
  if (!root || !hasOnlyKeys(root, ["schemaVersion", "generatedAt", "limits"]) || root.schemaVersion !== 1 || !isDateString(root.generatedAt) || !Array.isArray(root.limits) || root.limits.length > 100) {
    throw new RelayError("Invalid remote tool snapshot schema.", 400);
  }
  for (const limit of root.limits as Array<{ id?: unknown; name?: unknown; planType?: unknown; primary?: unknown; secondary?: unknown }>) {
    if (!hasOnlyKeys(limit, ["id", "name", "planType", "primary", "secondary"]) || !isBoundedString(limit.id, 256) || !isBoundedString(limit.name, 128) || (limit.planType != null && !isBoundedString(limit.planType, 128)) || !isWindow(limit.primary) || (limit.secondary != null && !isWindow(limit.secondary))) {
      throw new RelayError("Invalid remote tool limit.", 400);
    }
  }
}
function validateSessionEvent(value: unknown): asserts value is SessionEvent {
  const event = value as Partial<SessionEvent> | null;
  if (!event || !hasOnlyKeys(event, ["schemaVersion", "eventID", "kind", "sessionTitle", "workspaceName", "occurredAt"])
    || event.schemaVersion !== 1
    || !isBoundedString(event.eventID, 256)
    || !["finished", "error", "permission_needed"].includes(event.kind ?? "")
    || !isBoundedString(event.sessionTitle, 160)
    || !isBoundedString(event.workspaceName, 160)
    || !isDateString(event.occurredAt)) {
    throw new RelayError("Invalid session event.", 400);
  }
}
function isBoundedString(value: unknown, maximum: number): value is string {
  // `maximum` counts characters; the byte cap stops four-byte characters from storing four times the intended size.
  return typeof value === "string" && value.length > 0 && [...value].length <= maximum && encoder.encode(value).length <= maximum * 4;
}
/// Events dated in the future would sit at the top of the retention window for good; clock
/// skew gets a few minutes of tolerance and anything beyond that is stamped with arrival time.
const futureEventToleranceMs = 5 * 60_000;
function clampedOccurredAt(occurredAt: string) {
  const now = Date.now();
  return Date.parse(occurredAt) > now + futureEventToleranceMs ? new Date(now).toISOString() : occurredAt;
}
function isDateString(value: unknown): value is string { return typeof value === "string" && value.length <= 64 && Number.isFinite(Date.parse(value)); }
function isUUID(value: unknown): value is string { return typeof value === "string" && /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(value); }
function hasOnlyKeys(value: object, allowed: string[]) { return Object.keys(value).every(key => allowed.includes(key)); }
function isWindow(value: unknown) {
  const window = value as { remainingPercent?: unknown; resetAt?: unknown; windowDurationMinutes?: unknown } | null;
  return !!window
    && hasOnlyKeys(window, ["remainingPercent", "resetAt", "windowDurationMinutes"])
    && typeof window.remainingPercent === "number" && Number.isFinite(window.remainingPercent) && window.remainingPercent >= 0 && window.remainingPercent <= 100
    && (window.resetAt == null || isDateString(window.resetAt))
    && (window.windowDurationMinutes == null || (Number.isInteger(window.windowDurationMinutes) && Number(window.windowDurationMinutes) >= 0 && Number(window.windowDurationMinutes) <= 525_600));
}
async function channelByID(db: D1Database, id: string) { return db.prepare("SELECT * FROM relay_channels WHERE id = ?").bind(id).first<ChannelRow>(); }
async function remoteToolByID(db: D1Database, channelID: string, id: string) { return db.prepare("SELECT * FROM relay_remote_tools WHERE id = ? AND channel_id = ?").bind(id, channelID).first<RemoteToolRow>(); }
async function authorizeMac(request: Request, channel: ChannelRow) { const token = bearer(request); return !!token && timingSafeEqual(await sha256(token), channel.upload_token_hash); }
async function authorizeRemoteTool(request: Request, tool: RemoteToolRow) { const token = bearer(request); return !!token && timingSafeEqual(await sha256(token), tool.write_token_hash); }
/// Polling every few seconds should not turn each read into a write, so last-seen only moves
/// once it is a few minutes old; the WHERE clause makes a fresh one a no-op.
async function markDeviceSeen(db: D1Database, deviceID: string) {
  const now = Date.now();
  await db.prepare("UPDATE relay_devices SET last_seen_at = ? WHERE id = ? AND last_seen_at < ?")
    .bind(new Date(now).toISOString(), deviceID, new Date(now - deviceSeenIntervalMs).toISOString()).run();
}
const deviceSeenIntervalMs = 5 * 60_000;
async function authorizePhone(request: Request, db: D1Database, channelID: string) {
  const token = bearer(request); if (!token) return null;
  return db.prepare("SELECT * FROM relay_devices WHERE channel_id = ? AND read_token_hash = ?").bind(channelID, await sha256(token)).first<DeviceRow>();
}
function bearer(request: Request) { const value = request.headers.get("authorization") ?? ""; return value.startsWith("Bearer ") ? value.slice(7) : null; }
function unauthorized() { return json({ error: "Unauthorized." }, 401); }
function json(value: unknown, status = 200, headers: HeadersInit = {}) { return Response.json(value, { status, headers: { "cache-control": "no-store", ...headers } }); }
function cleanName(value: unknown, fallback: string) { const name = typeof value === "string" ? value.trim().slice(0, 80) : ""; return name || fallback; }
function cleanSymbolName(value: unknown) { const symbol = typeof value === "string" ? value.trim() : ""; return /^[a-z0-9.-]{1,64}$/i.test(symbol) ? symbol : "cpu"; }
function cleanWebsiteURL(value: unknown) {
  if (typeof value !== "string" || value.length > 2048) return null;
  try { const url = new URL(value); return ["http:", "https:"].includes(url.protocol) ? url.toString() : null; } catch { return null; }
}
function normalizeCode(value: unknown) {
  const raw = typeof value === "string" ? value.trim().toUpperCase() : "";
  const pattern = `[${pairingAlphabet}]{8}`;
  if (!new RegExp(`^(?:${pattern}|[${pairingAlphabet}]{4}[- ][${pairingAlphabet}]{4})$`).test(raw)) {
    throw new RelayError("That pairing code is invalid or expired.", 400);
  }
  return raw.replace(/[- ]/g, "");
}
function randomToken(prefix: string) { const bytes = crypto.getRandomValues(new Uint8Array(32)); return prefix + base64url(bytes); }
function randomCode() {
  // Rejection sampling: 256 is not a multiple of 10, so bytes at or above 250 are discarded to
  // keep every digit equally likely.
  const limit = 256 - (256 % pairingAlphabet.length);
  const digits: string[] = [];
  while (digits.length < 8) {
    for (const byte of crypto.getRandomValues(new Uint8Array(16))) {
      if (byte < limit && digits.length < 8) digits.push(pairingAlphabet[byte % pairingAlphabet.length]);
    }
  }
  return digits.join("");
}
/// Inserts a device only while the channel is under its device limit, in one statement so two
/// concurrent registrations cannot both squeeze in at nine. A newly provisioned Watch records the
/// authenticated phone even when it is rotating an existing Watch credential. Keep that identifier
/// after a phone is revoked: a Watch has its own revocable connection.
async function insertDeviceWithinLimit(db: D1Database, device: { id: string; channelID: string; name: string; readTokenHash: string; now: string; parentPhoneID?: string }) {
  const existingClause = device.parentPhoneID ? "OR EXISTS (SELECT 1 FROM relay_devices WHERE id = ?1 AND channel_id = ?2)" : "";
  const conflict = device.parentPhoneID
    ? `ON CONFLICT(id) DO UPDATE SET name = excluded.name, read_token_hash = excluded.read_token_hash,
        last_seen_at = excluded.last_seen_at, parent_phone_id = excluded.parent_phone_id
       WHERE relay_devices.channel_id = excluded.channel_id
         AND (relay_devices.parent_phone_id IS NOT NULL OR substr(relay_devices.id, 15, 1) = '5')`
    : "";
  const result = await db.prepare(
    `INSERT INTO relay_devices (id, channel_id, name, read_token_hash, created_at, last_seen_at, parent_phone_id)
     SELECT ?1, ?2, ?3, ?4, ?5, ?5, ?7
     WHERE (SELECT COUNT(*) FROM relay_devices WHERE channel_id = ?2) < ?6
        ${existingClause}
     ${conflict}`
  ).bind(device.id, device.channelID, device.name, device.readTokenHash, device.now, maximumDevicesPerChannel, device.parentPhoneID ?? null).run();
  return (result.meta.changes ?? 0) === 1;
}
async function createPairing(db: D1Database, channelID: string, now: Date) {
  const code = randomCode(); const expiresAt = new Date(now.getTime() + pairingLifetimeMs).toISOString();
  await db.prepare("INSERT INTO relay_pairings (id, channel_id, code_hash, expires_at, created_at) VALUES (?, ?, ?, ?, ?)")
    .bind(crypto.randomUUID(), channelID, await sha256(code), expiresAt, now.toISOString()).run();
  return { pairingCode: code, expiresAt };
}
async function createToolPairing(db: D1Database, channelID: string, now: Date) {
  const code = randomCode(); const expiresAt = new Date(now.getTime() + pairingLifetimeMs).toISOString();
  await db.prepare("INSERT INTO relay_tool_pairings (id, channel_id, code_hash, expires_at, created_at) VALUES (?, ?, ?, ?, ?)")
    .bind(crypto.randomUUID(), channelID, await sha256(code), expiresAt, now.toISOString()).run();
  return { pairingCode: code, expiresAt };
}
async function sha256(value: string) { return Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256", encoder.encode(value)))).map(v => v.toString(16).padStart(2, "0")).join(""); }
function timingSafeEqual(a: string, b: string) { if (a.length !== b.length) return false; let result = 0; for (let i = 0; i < a.length; i++) result |= a.charCodeAt(i) ^ b.charCodeAt(i); return result === 0; }
function base64url(bytes: Uint8Array) { let binary = ""; for (const byte of bytes) binary += String.fromCharCode(byte); return btoa(binary).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_"); }
function clientAddress(request: Request) { return request.headers.get("cf-connecting-ip") ?? "unknown"; }
async function enforceRateLimit(db: D1Database, key: string, maximum: number, windowMs: number) {
  // One atomic upsert: start a new window when the old one has expired, otherwise increment,
  // and read the resulting count back. No SELECT-then-UPDATE gap for concurrent isolates to slip
  // through, and rejected attempts still count against the window.
  const hashed = await sha256(key);
  const nowISO = new Date().toISOString();
  const row = await db.prepare(
    `INSERT INTO relay_rate_limits (key, count, window_started_at) VALUES (?1, 1, ?2)
     ON CONFLICT(key) DO UPDATE SET
       count = CASE WHEN (julianday(?2) - julianday(window_started_at)) * 86400000 >= ?3 THEN 1 ELSE count + 1 END,
       window_started_at = CASE WHEN (julianday(?2) - julianday(window_started_at)) * 86400000 >= ?3 THEN ?2 ELSE window_started_at END
     RETURNING count`
  ).bind(hashed, nowISO, windowMs).first<{ count: number }>();
  if ((row?.count ?? 1) > maximum) throw new RelayError("Too many requests. Try again later.", 429);
}
const rateLimitRetentionMs = 24 * 60 * 60_000;
const sessionEventRetentionMs = 7 * 24 * 60 * 60_000;
const maximumDevicesPerChannel = 10;
const maximumRemoteToolsPerChannel = 10;
const feedbackRetentionMs = 180 * 24 * 60 * 60_000;
/// Feedback is read within weeks of arriving; nothing needs it after half a year.
async function pruneFeedback(db: D1Database) {
  const cutoff = new Date(Date.now() - feedbackRetentionMs).toISOString();
  await db.prepare("DELETE FROM app_feedback WHERE received_at < ?").bind(cutoff).run();
}
/// Drops rate-limit rows whose window ended more than a day ago so the table stays bounded.
async function pruneRateLimits(db: D1Database) {
  const cutoff = new Date(Date.now() - rateLimitRetentionMs).toISOString();
  await db.prepare("DELETE FROM relay_rate_limits WHERE window_started_at < ?").bind(cutoff).run();
}

async function pushChannel(env: RelayEnv, channel: ChannelRow, bypassThrottle = false) {
  if (!env.APNS_TEAM_ID || !env.APNS_KEY_ID || !env.APNS_PRIVATE_KEY || !env.APNS_TOPIC) return;
  const devices = await env.DB.prepare("SELECT * FROM relay_devices WHERE channel_id = ? AND apns_token IS NOT NULL").bind(channel.id).all<DeviceRow>();
  for (const device of devices.results) {
    const now = new Date();
    const isWidget = device.push_type === "widgets";
    const interval = bypassThrottle && !isWidget ? 0 : quotaPushIntervalMs;
    const cutoff = new Date(now.getTime() - interval).toISOString();
    const claimed = await env.DB.prepare("UPDATE relay_devices SET last_push_at = ? WHERE id = ? AND (last_push_at IS NULL OR last_push_at <= ?)")
      .bind(now.toISOString(), device.id, cutoff).run();
    if ((claimed.meta.changes ?? 0) !== 1) continue;
    const host = device.apns_environment === "sandbox" ? "https://api.sandbox.push.apple.com" : "https://api.push.apple.com";
    const response = await (env.sendAPNs ?? fetch)(`${host}/3/device/${device.apns_token}`, {
      method: "POST",
      headers: {
        authorization: `bearer ${await providerToken(env)}`,
        "apns-topic": isWidget ? `${env.APNS_TOPIC}.push-type.widgets` : env.APNS_TOPIC,
        "apns-push-type": isWidget ? "widgets" : "background",
        "apns-priority": "5",
        "content-type": "application/json",
      },
      body: JSON.stringify(isWidget ? { aps: { "content-changed": true } }
        : { aps: { "content-available": 1 }, relayVersion: channel.snapshot_version }),
    });
    if (!response.ok) {
      const reason = (await response.json().catch(() => ({})) as { reason?: string }).reason;
      if (["BadDeviceToken", "DeviceTokenNotForTopic", "Unregistered"].includes(reason ?? "")) {
        await env.DB.prepare("UPDATE relay_devices SET apns_token = NULL, apns_environment = NULL WHERE id = ? AND apns_token = ? AND apns_environment = ? AND push_type = ?").bind(device.id, device.apns_token, device.apns_environment, device.push_type).run();
      }
    }
  }
}
async function pushSessionEvent(env: RelayEnv, channel: ChannelRow, event: SessionEvent) {
  if (!env.APNS_TEAM_ID || !env.APNS_KEY_ID || !env.APNS_PRIVATE_KEY || !env.APNS_TOPIC) return;
  const devices = await env.DB.prepare(
    "SELECT * FROM relay_devices WHERE channel_id = ? AND apns_token IS NOT NULL AND session_notifications_enabled = 1"
  ).bind(channel.id).all<DeviceRow>();
  const copy = sessionEventCopy(event);
  for (const device of devices.results) {
    const host = device.apns_environment === "sandbox" ? "https://api.sandbox.push.apple.com" : "https://api.push.apple.com";
    const response = await (env.sendAPNs ?? fetch)(`${host}/3/device/${device.apns_token}`, {
      method: "POST",
      headers: {
        authorization: `bearer ${await providerToken(env)}`,
        "apns-topic": env.APNS_TOPIC,
        "apns-push-type": "alert",
        "apns-priority": "10",
        "content-type": "application/json",
      },
      body: JSON.stringify({
        aps: {
          alert: { title: copy.title, body: copy.body },
          sound: "default",
          category: "USAGE_HUD_SESSION_EVENT",
          "thread-id": channel.id,
        },
        sessionEvent: { id: event.eventID, channelID: channel.id, kind: event.kind, occurredAt: event.occurredAt },
      }),
    });
    if (!response.ok) {
      const reason = (await response.json().catch(() => ({})) as { reason?: string }).reason;
      if (["BadDeviceToken", "DeviceTokenNotForTopic", "Unregistered"].includes(reason ?? "")) {
        await env.DB.prepare("UPDATE relay_devices SET apns_token = NULL, apns_environment = NULL WHERE id = ? AND apns_token = ? AND apns_environment = ? AND push_type = ?").bind(device.id, device.apns_token, device.apns_environment, device.push_type).run();
      }
    }
  }
}
async function storeSessionEvent(db: D1Database, channelID: string, event: SessionEvent) {
  const receivedAt = new Date().toISOString();
  const result = await db.prepare(
    "INSERT OR IGNORE INTO relay_session_events (id, channel_id, event_id, kind, session_title, workspace_name, occurred_at, received_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)"
  ).bind(`${channelID}:${event.eventID}`, channelID, event.eventID, event.kind, event.sessionTitle, event.workspaceName, event.occurredAt, receivedAt).run();
  if ((result.meta.changes ?? 0) !== 1) return false;
  const retentionCutoff = new Date(Date.now() - sessionEventRetentionMs).toISOString();
  await db.prepare(
    "DELETE FROM relay_session_events WHERE channel_id = ? AND (received_at < ? OR id NOT IN (SELECT id FROM relay_session_events WHERE channel_id = ? ORDER BY occurred_at DESC, received_at DESC LIMIT 100))"
  ).bind(channelID, retentionCutoff, channelID).run();
  return true;
}
function sessionEventCopy(event: SessionEvent) {
  const title = event.kind === "finished" ? "Session Finished"
    : event.kind === "error" ? "Session Error" : "Permission Needed";
  const body = event.workspaceName === event.sessionTitle
    ? event.sessionTitle : `${event.sessionTitle} · ${event.workspaceName}`;
  return { title, body };
}
async function providerToken(env: RelayEnv) {
  const now = Date.now(); if (cachedProviderToken && now - cachedProviderToken.createdAt < 50 * 60_000) return cachedProviderToken.value;
  const header = base64url(encoder.encode(JSON.stringify({ alg: "ES256", kid: env.APNS_KEY_ID })));
  const claims = base64url(encoder.encode(JSON.stringify({ iss: env.APNS_TEAM_ID, iat: Math.floor(now / 1000) })));
  const pem = env.APNS_PRIVATE_KEY!.replace(/\\n/g, "\n");
  const der = Uint8Array.from(atob(pem.replace(/-----[^-]+-----|\s/g, "")), c => c.charCodeAt(0));
  const key = await crypto.subtle.importKey("pkcs8", der, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const signature = new Uint8Array(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, encoder.encode(`${header}.${claims}`)));
  const value = `${header}.${claims}.${base64url(signature)}`; cachedProviderToken = { value, createdAt: now }; return value;
}

export const relayTestSupport = { normalizeCode, randomCode, enforceRateLimit, validateSnapshot, validateRemoteToolSnapshot, validateSessionEvent, validateFeedback, sessionEventCopy, sessionStatusSignature, isUUID, sha256, isBoundedString, clampedOccurredAt };
