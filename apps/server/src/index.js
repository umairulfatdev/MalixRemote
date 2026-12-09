require("dotenv").config();

const express = require("express");
const multer = require('multer');
const QRCode = require('qrcode');
const helmet = require("helmet");
const cors = require("cors");
const rateLimit = require("express-rate-limit");
const crypto = require("crypto");
const fs = require("fs");
const path = require("path");
const http = require("http");
const os = require("os");
const { Pool } = require('pg');

const { attachChatServer } = require("./chat");
const {
  createCommand,
  getPendingCommands,
  acknowledgeCommand,
  completeCommand,
  getCommandHistory,
  cleanOldCommands
} = require("./commands");

const app = express();

app.use(helmet());
app.use(
  cors({
    origin: (origin, callback) => {
      if (!origin) return callback(null, true);
      const allowed = [
        "http://localhost:8787",
        "http://127.0.0.1:8787",
        "http://10.0.2.2:8787"
      ];
      if (
        allowed.includes(origin) ||
        /^http:\/\/192\.168\.\d+\.\d+(:\d+)?$/.test(origin)
      ) {
        return callback(null, true);
      }
      return callback(new Error("CORS: Origin not allowed"));
    },
    credentials: true
  })
);
app.use(express.json({ limit: "1mb" }));

// Server static files (QR page ke liye)
const PUBLIC_DIR = path.join(__dirname, "..", "public");
app.use(express.static(PUBLIC_DIR));

const PORT = Number(process.env.PORT || 8787);
const HOST = process.env.HOST || "0.0.0.0";
const ADMIN_TOKEN =
  process.env.MALIX_ADMIN_TOKEN || "dev-only-change-this-admin-token";

// ============ DATABASE SETUP (POSTGRESQL) ============
const pool = new Pool({
  connectionString: process.env.DATABASE_URL,
  ssl: process.env.DATABASE_URL ? { rejectUnauthorized: false } : false
});

let state = { devices: [], audit: [] };
const pending = new Map();

async function initDb() {
  try {
    await pool.query(`
      CREATE TABLE IF NOT EXISTS state (
        id INTEGER PRIMARY KEY,
        data JSONB NOT NULL
      );
    `);
    const res = await pool.query('SELECT data FROM state WHERE id = 1');
    if (res.rows.length > 0) {
      state = res.rows[0].data;
      if (!Array.isArray(state.devices)) state.devices = [];
      if (!Array.isArray(state.audit)) state.audit = [];
    }
    console.log("Database connected. Devices loaded:", state.devices.length);
  } catch (err) {
    console.error("Database connection error:", err.message);
  }
}

async function saveState() {
  try {
    await pool.query(
      `INSERT INTO state (id, data) VALUES (1, $1) 
       ON CONFLICT (id) DO UPDATE SET data = EXCLUDED.data`,
      [JSON.stringify(state)]
    );
  } catch (err) {
    console.error("Error saving state to DB:", err.message);
  }
}

// ============ RATE LIMITERS ============
const adminLimiter = rateLimit({
  windowMs: 60 * 1000,
  max: 120,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: "Too many requests. Try again later." }
});

const deviceLimiter = rateLimit({
  windowMs: 60 * 1000,
  max: 300,
  standardHeaders: true,
  legacyHeaders: false,
  message: { error: "Too many requests from device." }
});

// ============ HELPERS ============
function audit(action, details = {}) {
  state.audit.push({
    id: crypto.randomUUID(),
    action,
    details,
    timestamp: new Date().toISOString()
  });
  if (state.audit.length > 2000) {
    state.audit = state.audit.slice(-2000);
  }
  saveState();
}

function hashToken(token) {
  return crypto.createHash("sha256").update(token).digest("hex");
}

function timingSafeCompare(a, b) {
  const bufA = Buffer.from(String(a || ""));
  const bufB = Buffer.from(String(b || ""));
  if (bufA.length !== bufB.length) return false;
  return crypto.timingSafeEqual(bufA, bufB);
}

function adminAuth(req, res, next) {
  const provided = req.headers["x-admin-token"] || "";
  if (!timingSafeCompare(provided, ADMIN_TOKEN)) {
    return res.status(401).json({ error: "Admin authentication failed" });
  }
  next();
}

function deviceAuth(req, res, next) {
  const token = (req.headers.authorization || "").replace(/^Bearer /, "");
  if (!token || token.length > 500) {
    return res.status(401).json({ error: "Invalid device token" });
  }
  const suppliedHash = Buffer.from(hashToken(token), "hex");
  const device = state.devices.find((item) => {
    if (item.revoked) return false;
    const storedHash = Buffer.from(item.tokenHash, "hex");
    return (
      storedHash.length === suppliedHash.length &&
      crypto.timingSafeEqual(storedHash, suppliedHash)
    );
  });
  if (!device) {
    return res.status(401).json({ error: "Invalid or revoked device token" });
  }
  req.device = device;
  next();
}

function publicDevice(device) {
  const { tokenHash, ...safe } = device;
  return safe;
}

const MONITORING_THRESHOLDS = {
  cpuWarningPercent: 85,
  ramWarningPercent: 90,
  diskWarningPercent: 90,
  batteryWarningPercent: 15
};

function buildDeviceAlerts(device) {
  const metrics = device.metrics;
  if (!metrics) return [];
  const alerts = [];
  const add = (code, severity, message, value, threshold) => {
    alerts.push({ code, severity, message, value, threshold });
  };
  if (
    typeof metrics.cpuUsagePercent === "number" &&
    metrics.cpuUsagePercent >= MONITORING_THRESHOLDS.cpuWarningPercent
  ) {
    add(
      "high_cpu",
      metrics.cpuUsagePercent >= 95 ? "critical" : "warning",
      "CPU usage is high",
      metrics.cpuUsagePercent,
      MONITORING_THRESHOLDS.cpuWarningPercent
    );
  }
  if (
    typeof metrics.ramUsedPercent === "number" &&
    metrics.ramUsedPercent >= MONITORING_THRESHOLDS.ramWarningPercent
  ) {
    add(
      "high_ram",
      metrics.ramUsedPercent >= 97 ? "critical" : "warning",
      "RAM usage is high",
      metrics.ramUsedPercent,
      MONITORING_THRESHOLDS.ramWarningPercent
    );
  }
  if (typeof metrics.diskTotalGB === "number" && metrics.diskTotalGB > 0) {
    const diskPercent = (metrics.diskUsedGB / metrics.diskTotalGB) * 100;
    if (diskPercent >= MONITORING_THRESHOLDS.diskWarningPercent) {
      add(
        "low_disk_space",
        diskPercent >= 97 ? "critical" : "warning",
        "Disk space is running low",
        Number(diskPercent.toFixed(1)),
        MONITORING_THRESHOLDS.diskWarningPercent
      );
    }
  }
  if (
    typeof metrics.batteryPercent === "number" &&
    metrics.batteryPercent <= MONITORING_THRESHOLDS.batteryWarningPercent &&
    metrics.batteryCharging !== true
  ) {
    add(
      "low_battery",
      "warning",
      "Battery level is low",
      metrics.batteryPercent,
      MONITORING_THRESHOLDS.batteryWarningPercent
    );
  }
  return alerts;
}

function isDeviceOnline(device, now = Date.now()) {
  const lastSeenTime = device.lastSeen ? new Date(device.lastSeen).getTime() : 0;
  return lastSeenTime > 0 && now - lastSeenTime <= 30000;
}

function getLocalIp() {
  const networkInterfaces = os.networkInterfaces();
  let localIp = "127.0.0.1";
  for (const interfaceName in networkInterfaces) {
    const interfaces = networkInterfaces[interfaceName];
    for (const iface of interfaces) {
      if (iface.family === 'IPv4' && !iface.internal) {
        localIp = iface.address;
        break;
      }
    }
  }
  return localIp;
}

// ============ ROUTES ============

// BASIC
app.get("/", (req, res) => {
  res.json({
    name: "MALIX REMOTE",
    edition: "Advanced Edition",
    status: "running",
    features: ["monitoring", "commands", "chat", "qr-connect"]
  });
});

app.get("/health", (req, res) => {
  res.json({
    success: true,
    server: "MALIX REMOTE",
    status: "healthy",
    timestamp: new Date().toISOString(),
    registeredDevices: state.devices.filter((d) => !d.revoked).length
  });
});

// QR CODE CONNECT
app.get("/api/qr-token", adminLimiter, async (req, res) => {
  try {
    // Railway URL ya Local IP
    let serverUrl = "https://malix-remote-production.up.railway.app";
    if (process.env.NODE_ENV !== 'production') {
      serverUrl = `http://${getLocalIp()}:${PORT}`;
    }
    
    const qrData = JSON.stringify({
      url: serverUrl,
      token: ADMIN_TOKEN
    });
    
    const qrImage = await QRCode.toDataURL(qrData);
    res.json({ success: true, qrImage });
  } catch (err) {
    res.status(500).json({ success: false, error: err.message });
  }
});

// PAIRING
app.post("/api/pairing/request", adminLimiter, (req, res) => {
  const { deviceName, platform } = req.body || {};
  if (
    typeof deviceName !== "string" ||
    typeof platform !== "string" ||
    !deviceName.trim() ||
    !platform.trim()
  ) {
    return res.status(400).json({
      error: "Valid deviceName and platform are required"
    });
  }
  const requestId = crypto.randomUUID();
  const pairCode = String(crypto.randomInt(100000, 1000000));
  pending.set(requestId, {
    requestId,
    pairCode,
    deviceName: deviceName.trim().slice(0, 80),
    platform: platform.trim().slice(0, 30),
    createdAt: Date.now(),
    expiresAt: Date.now() + 5 * 60 * 1000
  });
  res.status(201).json({
    success: true,
    requestId,
    pairCode,
    expiresInSeconds: 300,
    message: "Waiting for owner approval"
  });
});

app.get("/api/admin/pairing/pending", adminAuth, adminLimiter, (req, res) => {
  const now = Date.now();
  for (const [id, item] of pending) {
    if (item.expiresAt < now) pending.delete(id);
  }
  res.json({ success: true, requests: [...pending.values()] });
});

app.post(
  "/api/admin/pairing/:requestId/approve",
  adminAuth,
  adminLimiter,
  (req, res) => {
    const item = pending.get(req.params.requestId);
    if (!item || item.expiresAt < Date.now()) {
      pending.delete(req.params.requestId);
      return res.status(404).json({
        error: "Pairing request not found or expired"
      });
    }
    const deviceId = crypto.randomUUID();
    const deviceToken = crypto.randomBytes(32).toString("hex");
    const device = {
      deviceId,
      deviceName: item.deviceName,
      platform: item.platform,
      tokenHash: hashToken(deviceToken),
      createdAt: new Date().toISOString(),
      lastSeen: null,
      revoked: false,
      commandQueue: [],
      commandHistory: [],
      chatHistory: []
    };
    state.devices.push(device);
    pending.delete(req.params.requestId);
    audit("device.approved", {
      deviceId,
      deviceName: device.deviceName
    });
    res.json({
      success: true,
      message: "Device approved. Save the token securely.",
      device: publicDevice(device),
      deviceToken
    });
  }
);

app.post(
  "/api/admin/pairing/:requestId/reject",
  adminAuth,
  adminLimiter,
  (req, res) => {
    if (!pending.has(req.params.requestId)) {
      return res.status(404).json({ error: "Request not found" });
    }
    pending.delete(req.params.requestId);
    res.json({ success: true, message: "Pairing rejected" });
  }
);

// DEVICE MANAGEMENT
app.get("/api/devices", adminAuth, adminLimiter, (req, res) => {
  res.json({
    success: true,
    devices: state.devices.map(publicDevice)
  });
});

app.patch("/api/devices/:deviceId", adminAuth, adminLimiter, (req, res) => {
  const device = state.devices.find(
    (d) => d.deviceId === req.params.deviceId && !d.revoked
  );
  if (!device) {
    return res.status(404).json({ error: "Active device not found" });
  }
  const { deviceName } = req.body || {};
  if (typeof deviceName !== "string" || !deviceName.trim()) {
    return res.status(400).json({ error: "Valid deviceName is required" });
  }
  device.deviceName = deviceName.trim().slice(0, 80);
  audit("device.renamed", { deviceId: device.deviceId });
  res.json({ success: true, device: publicDevice(device) });
});

app.post(
  "/api/devices/:deviceId/revoke",
  adminAuth,
  adminLimiter,
  (req, res) => {
    const device = state.devices.find((d) => d.deviceId === req.params.deviceId);
    if (!device) {
      return res.status(404).json({ error: "Device not found" });
    }
    if (!device.revoked) {
      device.revoked = true;
      device.revokedAt = new Date().toISOString();
      audit("device.revoked", { deviceId: device.deviceId });
    }
    res.json({ success: true, message: "Device access revoked" });
  }
);

app.delete(
  "/api/devices/:deviceId/permanent",
  adminAuth,
  adminLimiter,
  (req, res) => {
    const index = state.devices.findIndex(
      (d) => d.deviceId === req.params.deviceId
    );
    if (index === -1) {
      return res.status(404).json({ error: "Device not found" });
    }
    const [removed] = state.devices.splice(index, 1);
    audit("device.deleted", {
      deviceId: removed.deviceId,
      deviceName: removed.deviceName
    });
    res.json({ success: true, message: "Device permanently deleted" });
  }
);

// HEARTBEAT
app.post(
  "/api/device/heartbeat",
  deviceLimiter,
  deviceAuth,
  (req, res) => {
    const body = req.body || {};
    const metricKeys = [
      "cpuUsagePercent",
      "ramUsedPercent",
      "ramTotalGB",
      "ramAvailableGB",
      "diskTotalGB",
      "diskUsedGB",
      "diskFreeGB",
      "batteryPercent",
      "batteryCharging"
    ];
    const hasMetrics = metricKeys.some((key) =>
      Object.prototype.hasOwnProperty.call(body, key)
    );
    const now = new Date().toISOString();
    if (hasMetrics) {
      const numeric = [
        "ramUsedPercent",
        "ramTotalGB",
        "ramAvailableGB",
        "diskTotalGB",
        "diskUsedGB",
        "diskFreeGB"
      ];
      for (const key of numeric) {
        if (typeof body[key] !== "number" || !Number.isFinite(body[key])) {
          return res.status(400).json({ error: "Invalid metric: " + key });
        }
      }
      if (
        body.ramUsedPercent < 0 ||
        body.ramUsedPercent > 100 ||
        body.ramTotalGB <= 0 ||
        body.ramAvailableGB < 0 ||
        body.ramAvailableGB > body.ramTotalGB ||
        body.diskTotalGB <= 0 ||
        body.diskUsedGB < 0 ||
        body.diskFreeGB < 0 ||
        body.diskUsedGB > body.diskTotalGB ||
        body.diskFreeGB > body.diskTotalGB
      ) {
        return res
          .status(400)
          .json({ error: "Metric values are outside valid ranges" });
      }
      if (
        body.cpuUsagePercent !== undefined &&
        body.cpuUsagePercent !== null &&
        (typeof body.cpuUsagePercent !== "number" ||
          !Number.isFinite(body.cpuUsagePercent) ||
          body.cpuUsagePercent < 0 ||
          body.cpuUsagePercent > 100)
      ) {
        return res
          .status(400)
          .json({ error: "Invalid CPU usage percentage" });
      }
      if (
        body.batteryPercent !== undefined &&
        body.batteryPercent !== null &&
        (!Number.isInteger(body.batteryPercent) ||
          body.batteryPercent < 0 ||
          body.batteryPercent > 100)
      ) {
        return res.status(400).json({ error: "Invalid battery percentage" });
      }
      if (
        body.batteryCharging !== undefined &&
        body.batteryCharging !== null &&
        typeof body.batteryCharging !== "boolean"
      ) {
        return res
          .status(400)
          .json({ error: "Invalid battery charging status" });
      }
      const capturedDate = body.capturedAt
        ? new Date(body.capturedAt)
        : new Date();
      if (Number.isNaN(capturedDate.getTime())) {
        return res.status(400).json({ error: "Invalid capturedAt timestamp" });
      }
      req.device.metrics = {
        machine:
          typeof body.machine === "string"
            ? body.machine.slice(0, 80)
            : req.device.deviceName,
        os: typeof body.os === "string" ? body.os.slice(0, 120) : "Unknown",
        cpuUsagePercent: body.cpuUsagePercent ?? null,
        ramUsedPercent: body.ramUsedPercent,
        ramTotalGB: body.ramTotalGB,
        ramAvailableGB: body.ramAvailableGB,
        diskTotalGB: body.diskTotalGB,
        diskUsedGB: body.diskUsedGB,
        diskFreeGB: body.diskFreeGB,
        batteryPercent: body.batteryPercent ?? null,
        batteryCharging: body.batteryCharging ?? null,
        capturedAt: capturedDate.toISOString(),
        receivedAt: now
      };
      if (!Array.isArray(req.device.metricsHistory))
        req.device.metricsHistory = [];
      req.device.metricsHistory.push({ ...req.device.metrics });
      if (req.device.metricsHistory.length > 120) {
        req.device.metricsHistory = req.device.metricsHistory.slice(-120);
      }
    }
    req.device.lastSeen = now;
    saveState();
    res.json({
      success: true,
      deviceId: req.device.deviceId,
      metricsSaved: hasMetrics,
      message: hasMetrics
        ? "Heartbeat and metrics received"
        : "Heartbeat received"
    });
  }
);

// MONITORING
app.get("/api/monitoring", adminAuth, adminLimiter, (req, res) => {
  const now = Date.now();
  const devices = state.devices
    .filter((device) => !device.revoked)
    .map((device) => ({
      deviceId: device.deviceId,
      deviceName: device.deviceName,
      platform: device.platform,
      lastSeen: device.lastSeen,
      online: isDeviceOnline(device, now),
      metrics: device.metrics || null,
      alerts: buildDeviceAlerts(device)
    }));
  const alerts = devices.flatMap((device) =>
    device.alerts.map((alert) => ({
      ...alert,
      deviceId: device.deviceId,
      deviceName: device.deviceName
    }))
  );
  res.json({
    success: true,
    generatedAt: new Date(now).toISOString(),
    onlineCount: devices.filter((device) => device.online).length,
    totalDevices: devices.length,
    alertCount: alerts.length,
    thresholds: MONITORING_THRESHOLDS,
    alerts,
    devices
  });
});

app.get(
  "/api/devices/:deviceId/monitoring/history",
  adminAuth,
  adminLimiter,
  (req, res) => {
    const device = state.devices.find(
      (item) => item.deviceId === req.params.deviceId && !item.revoked
    );
    if (!device) {
      return res.status(404).json({ error: "Active device not found" });
    }
    const requestedLimit = Number.parseInt(req.query.limit, 10);
    const limit = Number.isFinite(requestedLimit)
      ? Math.min(120, Math.max(1, requestedLimit))
      : 60;
    const history = Array.isArray(device.metricsHistory)
      ? device.metricsHistory.slice(-limit)
      : [];
    res.json({
      success: true,
      deviceId: device.deviceId,
      deviceName: device.deviceName,
      sampleCount: history.length,
      history
    });
  }
);

app.get(
  "/api/devices/:deviceId/monitoring",
  adminAuth,
  adminLimiter,
  (req, res) => {
    const device = state.devices.find(
      (item) => item.deviceId === req.params.deviceId && !item.revoked
    );
    if (!device) {
      return res.status(404).json({ error: "Active device not found" });
    }
    res.json({
      success: true,
      device: {
        deviceId: device.deviceId,
        deviceName: device.deviceName,
        platform: device.platform,
        lastSeen: device.lastSeen,
        online: isDeviceOnline(device),
        metrics: device.metrics || null,
        alerts: buildDeviceAlerts(device)
      }
    });
  }
);

// FILE TRANSFER
const upload = multer({ storage: multer.memoryStorage(), limits: { fileSize: 50 * 1024 * 1024 } });

app.post("/api/devices/:deviceId/upload", adminAuth, adminLimiter, upload.single('file'), (req, res) => {
  const device = state.devices.find((item) => item.deviceId === req.params.deviceId && !item.revoked);
  if (!device) {
    return res.status(404).json({ error: "Active device not found" });
  }
  if (!req.file) {
    return res.status(400).json({ error: "No file uploaded" });
  }

  const fileData = req.file.buffer.toString('base64');
  
  const command = createCommand(device, "download_file", {
    fileName: req.file.originalname,
    fileData: fileData
  }, req.headers["x-admin-token"]);

  audit("file.sent", { deviceId: device.deviceId, fileName: req.file.originalname });
  
  res.status(201).json({ success: true, message: "File sent to PC", commandId: command.commandId });
});

app.get("/api/devices/:deviceId/download", adminAuth, adminLimiter, (req, res) => {
  const device = state.devices.find((item) => item.deviceId === req.params.deviceId && !item.revoked);
  if (!device) return res.status(404).json({ error: "Device not found" });
  
  const { filePath } = req.query;
  if (!filePath) return res.status(400).json({ error: "File path required" });

  const command = createCommand(device, "upload_file_to_server", { filePath }, req.headers["x-admin-token"]);
  res.json({ success: true, commandId: command.commandId });
});

// COMMANDS
app.post(
  "/api/devices/:deviceId/commands",
  adminAuth,
  adminLimiter,
  (req, res) => {
    const device = state.devices.find(
      (item) => item.deviceId === req.params.deviceId && !item.revoked
    );
    if (!device) {
      return res.status(404).json({ error: "Active device not found" });
    }
    const { type, payload } = req.body || {};
    const allowed = ["ping", "shutdown", "restart", "lock", "sleep", "message", "screenshot"];
    if (!allowed.includes(type)) {
      return res.status(400).json({
        error: "Invalid command type. Allowed: " + allowed.join(", ")
      });
    }
    if (type === "message") {
      const text =
        payload && typeof payload.text === "string"
          ? payload.text.trim()
          : "";
      if (!text || text.length > 500) {
        return res.status(400).json({
          error: "Message text required (max 500 chars)"
        });
      }
    }
    const command = createCommand(
      device,
      type,
      payload || {},
      req.headers["x-admin-token"]
    );
    audit("command.queued", {
      deviceId: device.deviceId,
      commandId: command.commandId,
      type
    });
    res.status(201).json({ success: true, command });
  }
);

app.get(
  "/api/devices/:deviceId/commands/history",
  adminAuth,
  adminLimiter,
  (req, res) => {
    const device = state.devices.find(
      (item) => item.deviceId === req.params.deviceId
    );
    if (!device) {
      return res.status(404).json({ error: "Device not found" });
    }
    const history = getCommandHistory(device, 100);
    res.json({ success: true, deviceId: device.deviceId, history });
  }
);

app.get(
  "/api/device/commands/pending",
  deviceLimiter,
  deviceAuth,
  (req, res) => {
    const commands = getPendingCommands(req.device);
    if (commands.length > 0) {
      saveState();
    }
    res.json({ success: true, commands });
  }
);

app.post(
  "/api/device/commands/:commandId/ack",
  deviceLimiter,
  deviceAuth,
  (req, res) => {
    const ok = acknowledgeCommand(req.device, req.params.commandId);
    if (ok) saveState();
    res.json({ success: ok });
  }
);

app.post(
  "/api/device/commands/:commandId/result",
  deviceLimiter,
  deviceAuth,
  (req, res) => {
    const { success, result, error } = req.body || {};
    const updated = completeCommand(
      req.device,
      req.params.commandId,
      success === true,
      result || null,
      error || null
    );
    if (updated) {
      saveState();
      audit("command.completed", {
        deviceId: req.device.deviceId,
        commandId: req.params.commandId,
        success: success === true
      });
    }
    res.json({ success: updated });
  }
);

// ============ SCREENSHOT (REMOTE SCREEN) ============
app.get("/api/devices/:deviceId/screenshot", adminAuth, adminLimiter, async (req, res) => {
  const device = state.devices.find((item) => item.deviceId === req.params.deviceId && !item.revoked);
  if (!device) return res.status(404).json({ error: "Active device not found" });

  // Agent ko screenshot lene ka command bhejein
  const command = createCommand(device, "screenshot", {}, req.headers["x-admin-token"]);
  
  // 2 second wait karein taake agent screenshot le kar result bhej de
  await new Promise(r => setTimeout(r, 2000));
  
  // Command history se result dhoondein
  const history = getCommandHistory(device, 5);
  const lastCommand = history.find(c => c.type === "screenshot" && c.status === "completed");
  
  if (lastCommand && lastCommand.result && lastCommand.result.imageData) {
    res.json({ success: true, image: lastCommand.result.imageData });
  } else {
    res.status(404).json({ error: "Screenshot not ready yet. Try again." });
  }
});

// AUDIT
app.get("/api/admin/audit", adminAuth, adminLimiter, (req, res) => {
  res.json({
    success: true,
    logs: state.audit.slice(-200).reverse()
  });
});

// ============ START ============
const server = http.createServer(app);
attachChatServer(server, {
  adminToken: ADMIN_TOKEN,
  state,
  saveState,
  audit,
  timingSafeCompare,
  deviceAuth,
  adminAuth
});

setInterval(() => {
  let changed = false;
  for (const device of state.devices) {
    if (cleanOldCommands(device)) changed = true;
  }
  if (changed) saveState();
}, 60 * 1000);

// Database initialize karein aur phir server start karein
initDb().then(() => {
  server.listen(PORT, HOST, () => {
    console.log(`MALIX REMOTE Server: http://${HOST}:${PORT}`);
    console.log(`WebSocket Chat: ws://${HOST}:${PORT}/ws/chat`);
    console.log(`Health Check: http://localhost:${PORT}/health`);
    console.log(`QR Connect Page: http://localhost:${PORT}/qr.html`);
    console.log(`Persistent devices loaded: ${state.devices.length}`);
    if (ADMIN_TOKEN === "dev-only-change-this-admin-token") {
      console.warn("WARNING: Development admin token in use.");
    }
  });
});