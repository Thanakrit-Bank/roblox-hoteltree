// Minimal MCP stdio client for Roblox StudioMCP.exe.
// Every Claude session in this office talks to Studio through one of these; spawning our own
// is the same thing a session does — the first StudioMCP process is the hub on 127.0.0.1:13469
// and later ones connect to it as clients, so this does not steal anyone's connection.
const { spawn } = require("child_process");
const path = require("path");
const fs = require("fs");

function findStudioMcp() {
  // mcp.bat names the exact build the installed Studio is paired with — prefer it over guessing.
  const bat = path.join(process.env.LOCALAPPDATA, "Roblox", "mcp.bat");
  if (fs.existsSync(bat)) {
    const m = fs.readFileSync(bat, "utf8").match(/"([A-Za-z]:\\[^"]*StudioMCP\.exe)"/);
    if (m && fs.existsSync(m[1])) return m[1];
  }
  const base = path.join(process.env.LOCALAPPDATA, "Roblox", "Versions");
  if (fs.existsSync(base)) {
    for (const dir of fs.readdirSync(base)) {
      const exe = path.join(base, dir, "StudioMCP.exe");
      if (fs.existsSync(exe)) return exe;
    }
  }
  throw new Error("StudioMCP.exe not found under %LOCALAPPDATA%\\Roblox");
}

class McpClient {
  constructor(exe) {
    this.exe = exe || findStudioMcp();
    this.nextId = 1;
    this.pending = new Map();
    this.buf = "";
    this.stderr = [];
  }

  async start() {
    this.child = spawn(this.exe, [], { stdio: ["pipe", "pipe", "pipe"] });
    this.child.stdout.on("data", (d) => this._onData(d));
    this.child.stderr.on("data", (d) => {
      this.stderr.push(d.toString());
      if (this.stderr.length > 200) this.stderr.shift();
    });
    this.child.on("exit", (code) => {
      for (const [, p] of this.pending) p.reject(new Error(`StudioMCP exited (code ${code})`));
      this.pending.clear();
    });
    await this._rpc("initialize", {
      protocolVersion: "2024-11-05",
      capabilities: {},
      clientInfo: { name: "hotelsuite-playtest-harness", version: "1.0" },
    }, 20000);
    this._notify("notifications/initialized");
    // A freshly spawned StudioMCP takes a moment to reach the hub process that owns the
    // Studio connection; calling too early answers "Unable to reach Roblox Studio right now".
    await new Promise((r) => setTimeout(r, 1500));
    return this;
  }

  // list_roblox_studios, retried — the first call after startup can race the hub connection.
  async listStudios(attempts = 6) {
    let lastErr;
    for (let i = 0; i < attempts; i++) {
      try {
        return JSON.parse(await this.call("list_roblox_studios", {}, 30000));
      } catch (e) {
        lastErr = e;
        await new Promise((r) => setTimeout(r, 2000));
      }
    }
    throw lastErr;
  }

  async findStudio(placeId) {
    const studios = await this.listStudios();
    const studio = (studios.studios || []).find((s) => String(s.name).includes(placeId));
    if (!studio) throw new Error(`no connected Studio for place ${placeId} — open the place first`);
    return studio;
  }

  _onData(d) {
    this.buf += d.toString("utf8");
    let i;
    while ((i = this.buf.indexOf("\n")) >= 0) {
      const line = this.buf.slice(0, i).trim();
      this.buf = this.buf.slice(i + 1);
      if (!line) continue;
      let msg;
      try { msg = JSON.parse(line); } catch { continue; }
      if (msg.id != null && this.pending.has(msg.id)) {
        const p = this.pending.get(msg.id);
        this.pending.delete(msg.id);
        clearTimeout(p.timer);
        if (msg.error) p.reject(new Error(`MCP error: ${JSON.stringify(msg.error).slice(0, 400)}`));
        else p.resolve(msg.result);
      }
    }
  }

  _notify(method, params) {
    this.child.stdin.write(JSON.stringify({ jsonrpc: "2.0", method, params: params || {} }) + "\n");
  }

  _rpc(method, params, timeoutMs) {
    const id = this.nextId++;
    return new Promise((resolve, reject) => {
      const timer = setTimeout(() => {
        this.pending.delete(id);
        reject(new Error(`MCP timeout after ${timeoutMs}ms on ${method}`));
      }, timeoutMs || 120000);
      this.pending.set(id, { resolve, reject, timer });
      this.child.stdin.write(JSON.stringify({ jsonrpc: "2.0", id, method, params: params || {} }) + "\n");
    });
  }

  // Returns the joined text content of the tool result.
  async call(name, args, timeoutMs) {
    const res = await this._rpc("tools/call", { name, arguments: args || {} }, timeoutMs);
    const text = (res && res.content ? res.content : [])
      .filter((c) => c.type === "text")
      .map((c) => c.text)
      .join("\n");
    if (res && res.isError) throw new Error(`tool ${name} failed: ${text.slice(0, 600)}`);
    return text;
  }

  close() {
    // Close stdin first and detach the handles: killing while libuv still owns the async
    // handle and then calling process.exit() trips an assertion in src/win/async.c.
    try { this.child.stdin.end(); } catch { /* already gone */ }
    try { this.child.stdout.removeAllListeners("data"); } catch { /* already gone */ }
    try { this.child.stderr.removeAllListeners("data"); } catch { /* already gone */ }
    try { this.child.kill(); } catch { /* already gone */ }
    try { this.child.unref(); } catch { /* already gone */ }
  }
}

module.exports = { McpClient, findStudioMcp };
