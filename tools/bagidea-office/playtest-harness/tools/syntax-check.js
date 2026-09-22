// Compile-check the harness Luau without running it and without touching the place:
// the source is wrapped in a function that is never called, so Studio only has to compile it.
// Read-only — safe to run in Edit mode while someone else holds the Studio lease.
const fs = require("fs");
const path = require("path");
const { McpClient } = require("../lib/mcp");

const ROOT = path.join(__dirname, "..");
const PLACE_ID = "136109169657302";

(async () => {
  const mcp = await new McpClient().start();
  try {
    const studio = await mcp.findStudio(PLACE_ID);
    const state = await mcp.call("get_studio_state", { studio_id: studio.id }, 30000);
    const dm = /Current Studio Mode:\s*Edit/i.test(state) ? "Edit" : "Server";

    for (const file of ["harness/PlaytestHarness.lua", "harness/ClientRecorder.lua"]) {
      const src = fs.readFileSync(path.join(ROOT, file), "utf8");
      if (src.includes("]=====]")) throw new Error(`${file} contains ]=====]`);
      const code = `local function __syntax_check()\n${src}\nend\nreturn "compiled ok: ${file}"`;
      try {
        const out = await mcp.call("execute_luau", { code, datamodel_type: dm, studio_id: studio.id }, 60000);
        console.log(`${file}: ${out.trim().slice(0, 200)}`);
      } catch (e) {
        console.error(`${file}: ${e.message}`);
        process.exitCode = 1;
      }
    }
  } finally {
    mcp.close();
  }
})();
