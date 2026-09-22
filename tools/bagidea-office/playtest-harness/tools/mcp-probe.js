// Probe: can a plain Node process speak MCP stdio to StudioMCP.exe and see the live Studio?
// Usage: node tools/mcp-probe.js
const { spawn } = require("child_process");
const path = require("path");
const fs = require("fs");

function findStudioMcp() {
  // mcp.bat names the exact build Studio itself is paired with — prefer it.
  const bat = path.join(process.env.LOCALAPPDATA, "Roblox", "mcp.bat");
  if (fs.existsSync(bat)) {
    const m = fs.readFileSync(bat, "utf8").match(/"([A-Za-z]:\\[^"]*StudioMCP\.exe)"/);
    if (m && fs.existsSync(m[1])) return m[1];
  }
  const base = path.join(process.env.LOCALAPPDATA, "Roblox", "Versions");
  for (const dir of fs.readdirSync(base)) {
    const exe = path.join(base, dir, "StudioMCP.exe");
    if (fs.existsSync(exe)) return exe;
  }
  throw new Error("StudioMCP.exe not found");
}

const exe = findStudioMcp();
console.log("exe:", exe);
const child = spawn(exe, [], { stdio: ["pipe", "pipe", "pipe"] });

let buf = "";
child.stdout.on("data", (d) => {
  buf += d.toString("utf8");
  let i;
  while ((i = buf.indexOf("\n")) >= 0) {
    const line = buf.slice(0, i).trim();
    buf = buf.slice(i + 1);
    if (line) console.log("<<", line.slice(0, 2000));
  }
});
child.stderr.on("data", (d) => console.log("[err]", d.toString().trim().slice(0, 500)));
child.on("exit", (c) => console.log("child exit", c));

function send(obj) {
  console.log(">>", JSON.stringify(obj).slice(0, 300));
  child.stdin.write(JSON.stringify(obj) + "\n");
}

send({ jsonrpc: "2.0", id: 1, method: "initialize", params: { protocolVersion: "2024-11-05", capabilities: {}, clientInfo: { name: "probe", version: "0.1" } } });
setTimeout(() => send({ jsonrpc: "2.0", method: "notifications/initialized" }), 800);
setTimeout(() => send({ jsonrpc: "2.0", id: 2, method: "tools/list", params: {} }), 1200);
setTimeout(() => send({ jsonrpc: "2.0", id: 3, method: "tools/call", params: { name: "list_roblox_studios", arguments: {} } }), 2000);
setTimeout(() => { child.kill(); process.exit(0); }, 6000);
