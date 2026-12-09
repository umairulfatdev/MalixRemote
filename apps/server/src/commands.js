const crypto = require("crypto");

const ALLOWED_TYPES = ["ping", "shutdown", "restart", "lock", "sleep", "message"];
const MAX_HISTORY = 200;
const MAX_QUEUE_AGE_MS = 10 * 60 * 1000;
const MAX_QUEUE_SIZE = 50;

function ensureArrays(device) {
  if (!Array.isArray(device.commandQueue)) device.commandQueue = [];
  if (!Array.isArray(device.commandHistory)) device.commandHistory = [];
}

function createCommand(device, type, payload, adminTokenHint) {
  ensureArrays(device);
  const command = {
    commandId: crypto.randomUUID(),
    type,
    payload: payload || {},
    status: "pending",
    createdAt: new Date().toISOString(),
    ackedAt: null,
    completedAt: null,
    result: null,
    error: null
  };
  device.commandQueue.push(command);
  if (device.commandQueue.length > MAX_QUEUE_SIZE) {
    const dropped = device.commandQueue.shift();
    device.commandHistory.push({ ...dropped, status: "dropped" });
  }
  return command;
}

function getPendingCommands(device) {
  ensureArrays(device);
  const now = Date.now();
  const pending = [];
  for (let i = device.commandQueue.length - 1; i >= 0; i--) {
    const cmd = device.commandQueue[i];
    const age = now - new Date(cmd.createdAt).getTime();
    if (cmd.status === "pending" && age <= MAX_QUEUE_AGE_MS) {
      cmd.status = "delivered";
      cmd.deliveredAt = new Date().toISOString();
      pending.push({ ...cmd });
    } else if (age > MAX_QUEUE_AGE_MS) {
      device.commandQueue.splice(i, 1);
      device.commandHistory.push({ ...cmd, status: "expired" });
    }
  }
  return pending.reverse();
}

function acknowledgeCommand(device, commandId) {
  ensureArrays(device);
  const cmd = device.commandQueue.find((c) => c.commandId === commandId);
  if (!cmd) return false;
  cmd.status = "running";
  cmd.ackedAt = new Date().toISOString();
  return true;
}

function completeCommand(device, commandId, success, result, error) {
  ensureArrays(device);
  const index = device.commandQueue.findIndex((c) => c.commandId === commandId);
  if (index === -1) return false;
  const [cmd] = device.commandQueue.splice(index, 1);
  cmd.status = success ? "completed" : "failed";
  cmd.completedAt = new Date().toISOString();
  cmd.result = result;
  cmd.error = error;
  device.commandHistory.push(cmd);
  if (device.commandHistory.length > MAX_HISTORY) {
    device.commandHistory = device.commandHistory.slice(-MAX_HISTORY);
  }
  return true;
}

function getCommandHistory(device, limit = 100) {
  ensureArrays(device);
  const arr = [...device.commandHistory].reverse();
  return arr.slice(0, Math.min(limit, MAX_HISTORY));
}

function cleanOldCommands(device) {
  ensureArrays(device);
  const now = Date.now();
  const before = device.commandQueue.length;
  device.commandQueue = device.commandQueue.filter((cmd) => {
    if (cmd.status === "completed" || cmd.status === "failed") return false;
    const age = now - new Date(cmd.createdAt).getTime();
    if (age > MAX_QUEUE_AGE_MS) {
      device.commandHistory.push({ ...cmd, status: "expired" });
      return false;
    }
    return true;
  });
  if (device.commandHistory.length > MAX_HISTORY) {
    device.commandHistory = device.commandHistory.slice(-MAX_HISTORY);
  }
  return device.commandQueue.length !== before;
}

module.exports = {
  ALLOWED_TYPES,
  createCommand,
  getPendingCommands,
  acknowledgeCommand,
  completeCommand,
  getCommandHistory,
  cleanOldCommands
};