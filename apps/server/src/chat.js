const { WebSocketServer } = require("ws");
const crypto = require("crypto");

const MAX_CHAT_HISTORY = 500;
const MAX_MESSAGE_LENGTH = 1000;

function attachChatServer(server, options) {
  const { adminToken, state, saveState, audit, timingSafeCompare } = options;

  const wss = new WebSocketServer({ server, path: "/ws/chat" });
  const clients = new Set();

  function ensureChat(device) {
    if (!Array.isArray(device.chatHistory)) device.chatHistory = [];
  }

  function pushChat(device, msg) {
    ensureChat(device);
    device.chatHistory.push(msg);
    if (device.chatHistory.length > MAX_CHAT_HISTORY) {
      device.chatHistory = device.chatHistory.slice(-MAX_CHAT_HISTORY);
    }
  }

  function broadcast(deviceId, message) {
    const payload = JSON.stringify(message);
    for (const client of clients) {
      if (client.deviceId === deviceId && client.ws.readyState === 1) {
        try {
          client.ws.send(payload);
        } catch (e) {
          // ignore
        }
      }
    }
  }

  function sendJson(ws, obj) {
    try {
      ws.send(JSON.stringify(obj));
    } catch (e) {
      // ignore
    }
  }

  wss.on("connection", (ws, req) => {
    let client = null;
    const authTimeout = setTimeout(() => {
      if (!client) {
        sendJson(ws, { type: "error", error: "Auth timeout" });
        ws.close();
      }
    }, 10000);

    ws.on("message", (raw) => {
      let data;
      try {
        data = JSON.parse(raw.toString());
      } catch (e) {
        sendJson(ws, { type: "error", error: "Invalid JSON" });
        return;
      }

      // ---- AUTH ----
      if (!client) {
        if (data.type === "auth.admin") {
          const token = String(data.token || "");
          if (!timingSafeCompare(token, adminToken)) {
            sendJson(ws, { type: "error", error: "Invalid admin token" });
            ws.close();
            return;
          }
          client = { role: "admin", deviceId: null, ws };
          clients.add(client);
          clearTimeout(authTimeout);
          sendJson(ws, { type: "auth.ok", role: "admin" });
          return;
        }

        if (data.type === "auth.device") {
          const token = String(data.token || "");
          const suppliedHash = Buffer.from(
            crypto.createHash("sha256").update(token).digest("hex"),
            "hex"
          );
          const device = state.devices.find((item) => {
            if (item.revoked) return false;
            const stored = Buffer.from(item.tokenHash, "hex");
            return (
              stored.length === suppliedHash.length &&
              crypto.timingSafeEqual(stored, suppliedHash)
            );
          });
          if (!device) {
            sendJson(ws, { type: "error", error: "Invalid device token" });
            ws.close();
            return;
          }
          client = { role: "device", deviceId: device.deviceId, ws };
          clients.add(client);
          clearTimeout(authTimeout);
          sendJson(ws, { type: "auth.ok", role: "device", deviceId: device.deviceId });
          return;
        }

        sendJson(ws, { type: "error", error: "Send auth.admin or auth.device first" });
        return;
      }

      // ---- CHAT MESSAGE ----
      if (data.type === "chat.send") {
        const text = String(data.text || "").trim();
        if (!text || text.length > MAX_MESSAGE_LENGTH) {
          sendJson(ws, { type: "error", error: "Message text invalid (max 1000 chars)" });
          return;
        }

        let deviceId = data.deviceId;
        let from;

        if (client.role === "admin") {
          if (!deviceId) {
            sendJson(ws, { type: "error", error: "deviceId required" });
            return;
          }
          from = "mobile";
        } else {
          deviceId = client.deviceId;
          from = "pc";
        }

        const device = state.devices.find(
          (item) => item.deviceId === deviceId && !item.revoked
        );
        if (!device) {
          sendJson(ws, { type: "error", error: "Device not found" });
          return;
        }

        const msg = {
          id: crypto.randomUUID(),
          deviceId,
          from,
          text,
          timestamp: new Date().toISOString()
        };

        pushChat(device, msg);
        if (typeof saveState === "function") saveState();

        // Broadcast to everyone in this room
        broadcast(deviceId, { type: "chat.message", message: msg });
        // Confirm back to sender
        sendJson(ws, { type: "chat.sent", message: msg });
        return;
      }

      // ---- CHAT HISTORY ----
      if (data.type === "chat.history") {
        let deviceId = data.deviceId;
        if (client.role === "device") {
          deviceId = client.deviceId;
        }
        if (!deviceId) {
          sendJson(ws, { type: "error", error: "deviceId required" });
          return;
        }
        const device = state.devices.find((d) => d.deviceId === deviceId);
        if (!device) {
          sendJson(ws, { type: "error", error: "Device not found" });
          return;
        }
        ensureChat(device);
        const limit = Math.min(
          Number.isInteger(data.limit) ? data.limit : 50,
          MAX_CHAT_HISTORY
        );
        sendJson(ws, {
          type: "chat.history",
          deviceId,
          messages: device.chatHistory.slice(-limit)
        });
        return;
      }

      sendJson(ws, { type: "error", error: "Unknown message type" });
    });

    ws.on("close", () => {
      clearTimeout(authTimeout);
      if (client) clients.delete(client);
    });

    ws.on("error", () => {
      clearTimeout(authTimeout);
      if (client) clients.delete(client);
    });

    sendJson(ws, { type: "welcome", message: "Send auth.admin or auth.device" });
  });

  return wss;
}

module.exports = { attachChatServer };