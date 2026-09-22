// What the Studio agent gets for one StudioShot job (architecture: docs/tech-spike.md):
// the execute_luau chunk (luau/frame.lua inlined) and the one-turn prompt for ctx.runClaude.
"use strict";

// Luau string literal. UTF-8 (Thai) passes through; quotes, backslashes and control
// chars are escaped (\ddd is padded to 3 digits so a following digit can't join it).
function luaString(s) {
  return '"' + String(s)
    .replace(/[\\"]/g, "\\$&")
    .replace(/[\x00-\x1f\x7f]/g, (c) => "\\" + String(c.charCodeAt(0)).padStart(3, "0")) + '"';
}

// Read-only chunk: finds the target, fits every shot to the live viewport at the preset's
// FOV, and returns JSON {place, model, fov, viewport, gui, hideGui, restore, shots:[{luau, cframe, fov}]}.
// screen_capture's camera_position/look_at_position never touch FieldOfView (spike B1),
// so each shot carries a ready-to-run execute_luau line that sets CFrame + FOV + Focus
// (B2). `hideGui` hides the HUD for the shots — StarterGui.ShowDevelopmentGui off (Edit mode)
// plus the enabled ScreenGuis in the local PlayerGui (Play mode) — and `restore` puts
// ShowDevelopmentGui back, turns exactly those ScreenGuis back on and puts the user's camera
// back afterwards; both return what they did for /gui-state. Shots are line-of-sight
// checked (Frame.shots occlusion): a blocked hero/front/top is swung to a clear yaw and
// every shot reports it as `occlusion`.
function buildLuauChunk(job, frameSrc) {
  return `-- StudioShot job ${job.id}: framing only, changes nothing in the place
local Frame = (function()
${frameSrc}
end)()

local TARGET_KIND = ${luaString(job.target.kind)}
local TARGET_PATH = ${luaString(job.target.path || "")}
local PRESET = ${luaString(job.preset)}
local FRAMES = ${job.frames || "nil"}
local PLACE = ${job.place ? luaString(job.place) : "nil"}

local function where(inst)
	local ok, cf = pcall(function()
		if inst:IsA("Model") then
			return (inst:GetBoundingBox())
		elseif inst:IsA("BasePart") then
			return inst.CFrame
		end
		return nil
	end)
	if not (ok and cf) then
		return ""
	end
	local p = cf.Position
	return string.format(" at (%.1f, %.1f, %.1f)", p.X, p.Y, p.Z)
end

-- Segments are child names. "Name[n]" picks the n-th child of the parent (GetChildren
-- order, 1-based) and checks it is called Name. A name that several siblings share is an
-- error listing each one as Name[n] with its position, never a silent first match.
local function resolvePath(path)
	local node, walked = game, nil
	for seg in string.gmatch(path, "[^%.]+") do
		local child
		if node == game and seg == "game" then
			child = game
		elseif node == game and string.lower(seg) == "workspace" then
			child = workspace
		else
			local kids = node:GetChildren()
			local same = {}
			for i, c in ipairs(kids) do
				if c.Name == seg then
					table.insert(same, i)
				end
			end
			local name, index = string.match(seg, "^(.-)%[(%d+)%]$")
			if #same == 1 then
				child = kids[same[1]]
			elseif #same > 1 then
				local list = {}
				for _, i in ipairs(same) do
					table.insert(list, (walked and walked .. "." or "") .. seg .. "[" .. i .. "]" .. where(kids[i]))
				end
				error("StudioShot: " .. #same .. " instances named " .. seg .. " in " .. (walked or "game")
					.. ", pick one by its order: " .. table.concat(list, "; "), 0)
			elseif name then
				child = kids[tonumber(index)]
				if child and child.Name ~= name then
					error("StudioShot: child " .. index .. " of " .. (walked or "game") .. " is " .. child.Name .. ", not " .. name, 0)
				end
			end
		end
		if not child then
			error("StudioShot: not found: " .. seg .. " (in " .. path .. ")", 0)
		end
		node = child
		walked = (walked and walked .. "." or "") .. seg
	end
	return node
end

local target
if TARGET_KIND == "selection" then
	target = game:GetService("Selection"):Get()[1]
	if not target then
		error("StudioShot: nothing selected in Studio", 0)
	end
else
	target = resolvePath(TARGET_PATH)
end
if not (target:IsA("Model") or target:IsA("BasePart")) then
	error("StudioShot: target must be a Model or BasePart, got " .. target.ClassName, 0)
end

local camera = workspace.CurrentCamera
local viewport = camera.ViewportSize
local shots = Frame.shots(target, PRESET, { frames = FRAMES, aspect = viewport.X / viewport.Y, occlusion = true })

-- On-screen GUI (the game's HUD), two mechanisms. Edit mode draws StarterGui itself:
-- StarterGui.ShowDevelopmentGui hides all of it at once, whatever the ScreenGuis are called.
-- In Play mode the HUD is the local player's PlayerGui copy, which ShowDevelopmentGui doesn't
-- touch, so every enabled ScreenGui there is turned off one by one. Each execute_luau call
-- starts fresh, so hideGui/restore find those again by child indices from PlayerGui,
-- name-checked, with the full name as a fallback when exactly one ScreenGui still has it.
local guis = {}
local ok, root = pcall(function()
	local p = game:GetService("Players").LocalPlayer
	return p and p:FindFirstChildOfClass("PlayerGui")
end)
if ok and root then
	for _, g in ipairs(root:GetDescendants()) do
		if g:IsA("ScreenGui") and g.Enabled then
			local idx, node = {}, g
			while node ~= root do
				table.insert(idx, 1, table.find(node.Parent:GetChildren(), node))
				node = node.Parent
			end
			table.insert(guis, { idx = idx, name = g.Name, path = g:GetFullName() })
		end
	end
end
-- restore puts back the user's own ShowDevelopmentGui (true unless it reads false now).
local devRead, devWas = pcall(function()
	return game:GetService("StarterGui").ShowDevelopmentGui
end)
local DEV_WAS = not (devRead and devWas == false)

-- execute_luau line that sets Enabled on exactly those ScreenGuis and ShowDevelopmentGui to
-- \`dev\`, returning "<word> <n>/<total> dev=<set>" (n = ScreenGuis found, set = the property
-- reads back as \`dev\`). Each is its own pcall, so one that is gone can't stop the rest.
local function guiLine(enabled, dev)
	local list = {}
	for _, g in ipairs(guis) do
		table.insert(list, string.format("{{%s},%q,%q}", table.concat(g.idx, ","), g.name, g.path))
	end
	return "local list, n = {" .. table.concat(list, ",") .. "}, 0 "
		.. "for _, e in ipairs(list) do pcall(function() "
		.. "local root = game:GetService('Players').LocalPlayer:FindFirstChildOfClass('PlayerGui') "
		.. "local g = root for _, i in ipairs(e[1]) do g = g and g:GetChildren()[i] end "
		.. "if not (g and g.Name == e[2] and g:IsA('ScreenGui')) then g = nil "
		.. "local same = {} for _, d in ipairs(root:GetDescendants()) do "
		.. "if d:IsA('ScreenGui') and d:GetFullName() == e[3] then table.insert(same, d) end end "
		.. "if #same == 1 then g = same[1] end end "
		.. "if g then g.Enabled = " .. tostring(enabled) .. " n += 1 end end) end "
		.. "local dev = pcall(function() local s = game:GetService('StarterGui') s.ShowDevelopmentGui = " .. tostring(dev)
		.. " assert(s.ShowDevelopmentGui == " .. tostring(dev) .. ") end) "
		.. "return '" .. (enabled and "gui" or "hidden") .. " ' .. n .. '/' .. #list .. ' dev=' .. tostring(dev)"
end

local function num(v)
	return string.format("%.9g", v)
end
local function cframeArgs(cf)
	local c = { cf:GetComponents() }
	for i, v in ipairs(c) do
		c[i] = num(v)
	end
	return table.concat(c, ", ")
end
local function setCamera(cf, fov, focus, ret)
	return "local c = workspace.CurrentCamera c.CFrame = CFrame.new(" .. cframeArgs(cf) .. ") c.FieldOfView = " .. num(fov)
		.. " c.Focus = CFrame.new(" .. cframeArgs(focus) .. ") return " .. (ret or "'ok'")
end

local out = {
	-- Studio's default names ("Game", "Place1") say nothing: leave place out, the prompt picks one
	place = PLACE or (not (game.Name == "" or game.Name == "Game" or string.match(game.Name, "^Place%d+$")) and game.Name or nil),
	placeId = game.PlaceId,
	model = target.Name,
	path = target:GetFullName(),
	fov = shots[1].FieldOfView,
	viewport = { viewport.X, viewport.Y },
	gui = {},
	hideGui = guiLine(false, false),
	-- GUI first, so a camera error can't leave the HUD off; returns "ok gui <n>/<total> dev=<set>"
	restore = "local gui = (function() " .. guiLine(true, DEV_WAS) .. " end)() "
		.. setCamera(camera.CFrame, camera.FieldOfView, camera.Focus, "'ok ' .. gui"),
	shots = {},
}
for i, g in ipairs(guis) do
	out.gui[i] = g.path
end
for i, s in ipairs(shots) do
	local o = s.Occlusion
	out.shots[i] = {
		luau = setCamera(s.CFrame, s.FieldOfView, s.Focus),
		cframe = { s.CFrame:GetComponents() },
		fov = s.FieldOfView,
		yaw = s.Yaw,
		occlusion = {
			clear = o.Clear,
			blocked = o.Blocked,
			blockers = o.Blockers,
			requestedYaw = o.RequestedYaw,
			requestedBlocked = o.RequestedBlocked,
			requestedBlockers = o.RequestedBlockers,
			tried = o.Tried,
		},
	}
end
return game:GetService("HttpService"):JSONEncode(out)`;
}

// saver: tools/save-capture.ps1 — screen_capture returns the image inline only, so each
// frame is saved from the one PNG Studio writes to its capture cache (tech-spike, ขั้น 2).
// startAt > 1 means this turn resumes a job that already has frames 1..startAt-1 saved
// (studioshot resume=<jobId>, docs/turntable-stall.md "resume" section) — everything else
// (resolve, hideGui/restore) still runs, since a resume is a fresh turn with a fresh Studio
// camera/GUI state; only the per-frame loop's range changes.
function buildPrompt(job, { base, chunk, saver, startAt = 1 }) {
  const what = job.target.kind === "selection" ? "the current Studio selection" : job.target.path;
  const post = (route, body) => `curl -s -X POST ${base}/${route} -H "content-type: application/json" -d '${body}'`;
  const save = (args) => `powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "${saver}" ${args}`;
  const resuming = startAt > 1;
  return [
    `[StudioShot job ${job.id}] ถ่ายภาพ ${what} · preset ${job.preset}${job.frames ? ` · ${job.frames} เฟรม` : ""}${resuming ? ` · resuming from frame ${startAt} (1..${startAt - 1} already saved, don't touch those)` : ""}`,
    `This job comes from the StudioShot plugin. Do all steps in this one turn, in order, then reply with one short line.`,
    `Don't edit anything in the place. The only things you change are the Studio camera and the game's HUD — StarterGui.ShowDevelopmentGui (the HUD Edit mode draws) and the Enabled flag of the ScreenGuis in the local PlayerGui (the HUD in Play mode) — and step 5 puts all of them back.`,
    ``,
    `1. Roblox_Studio: list_roblox_studios and pin one studio_id for the whole job, then get_studio_state. It must be Edit mode (not Play).`,
    `   Otherwise stop and report: ${post("fail", `{"job":"${job.id}","reason":"<why>"}`)}`,
    `2. Run this with execute_luau exactly as written. It changes nothing. It returns JSON {place, model, path, gui, hideGui, restore, shots:[{luau, cframe, fov, yaw, occlusion}]} fitted to the current viewport and already turned away from anything blocking the view. If it errors, report the error via /fail as in step 1 — if several instances share the name it lists them as Name[n]: don't pick one yourself.`,
    "```lua",
    chunk,
    "```",
    `3. Write {"job":"${job.id}","place":<place>,"model":<model>} to a UTF-8 JSON file (names may be Thai; never put them inline in the shell), then:`,
    `   <place> is the chunk's place. If it has none (Studio's default name, e.g. "Place1"), use this studio's name from list_roblox_studios without " (placeId: …)", or "place-<placeId>" if that is empty too.`,
    `   curl -s -X POST ${base}/resolve -H "content-type: application/json" --data-binary @<file>`,
    `   The reply's "outputs" are the ${job.total} PNG paths to fill, in order (reserved as empty files; overwrite them).`,
    `4. Hide the HUD: execute_luau(hideGui) exactly as returned — it sets StarterGui.ShowDevelopmentGui off, turns off the enabled PlayerGui ScreenGuis listed in gui, and returns "hidden <n>/<total> dev=<true|false>". From here on, step 5 is owed no matter what.`,
    `   Report the numbers it actually returned (if it errored: n 0, total 0, dev false): ${post("gui-state", `{"job":"${job.id}","phase":"hide","n":<n>,"total":<total>,"dev":<dev>}`)}`,
    `   Mark the capture cache once: ${save("-Mark")} → prints MARK <n>. Then for i = ${startAt}..${job.total}:`,
    `   a. execute_luau(shots[i].luau) exactly as returned — it sets Camera.CFrame, FieldOfView and Focus. It must return "ok".`,
    `   b. screen_capture(capture_id="studioshot-${job.id}-<i>", studio_id) with NO camera_position / look_at_position: those only aim the camera and leave the FOV wrong.`,
    `   c. ${save(`-Job ${job.id} -I <i> -Since <MARK>`)}`,
    `      It copies the one PNG Studio wrote for this capture over outputs[i] and prints SAVED plus the MARK to use for the next frame. If it errors (no new capture, or more than one), don't pick a file yourself: report it via /fail.`,
    `   d. ${post("frame-done", `{"job":"${job.id}","i":<i>}`)}`,
    `5. Always, even if a step failed (hideGui, a capture, a save, /fail): execute_luau(restore) exactly as returned. It puts ShowDevelopmentGui back, turns the same ScreenGuis back on, then gives the user their camera back, and returns "ok gui <n>/<total> dev=<true|false>" — <n> should match hideGui's. If it errors, run it once more.`,
    `   Then report the numbers it actually returned: ${post("gui-state", `{"job":"${job.id}","phase":"restore","n":<n>,"total":<total>,"dev":<dev>}`)}`,
    `   The job stays open until this arrives, even after the last /frame-done or a /fail.`,
    `6. Reply: how many frames were saved and the folder, and what hideGui and restore returned (both also sent to /gui-state). If a shot's occlusion.clear is false, name its occlusion.blockers; if occlusion.requestedYaw differs from yaw, say the angle was moved.`,
    ``,
    `If a callback is rejected with "job ${job.id} is interrupted" (409), the watchdog already closed this job: still do step 5 to put the HUD and camera back, then say so in your reply and STOP. Do not start another studioshot job and do not retry — a fresh job spawns another turn against the same single Studio, and on 2026-09-17 that cascaded into three overlapping jobs (mu5d4rip9xy2 → mu5dfnkr895l → mu5die3pcs2z) fighting over it. Recovering a stalled job is the owner's call, with studioshot resume=${job.id}.`,
  ].join("\n");
}

// Prefer Souta (he holds screen_capture by name), else any agent with the Studio MCP.
function pickAgent(reg, preferred = "oribe-souta") {
  const agents = (reg && reg.agents) || {};
  const hasStudio = (a) => Array.isArray(a && a.tools) && a.tools.some((t) => /^mcp:roblox_studio$/i.test(t) || /^mcp__Roblox_Studio__/.test(t));
  if (hasStudio(agents[preferred])) return preferred;
  return Object.keys(agents).find((id) => hasStudio(agents[id])) || preferred;
}

// Who fired this /cmd — the job's *caller*, which is not the agent that runs the turn
// (that one is pickAgent's, and lives in job.runner). job.agent used to hold pickAgent's
// answer, so every job in data/job.json read "oribe-souta" — including job mu8gpj81hxxt,
// which Rin fired (docs/qa-turntable-20260919.md §5). The log credited the wrong agent.
//
// The daemon hands onCommand the raw POST body as a 4th argument
// (daemon/plugins.js: `p.mod.onCommand(payload.cmd, payload.args, reply, payload)`) and
// adds no identity of its own — no request header reaches a plugin — so a caller has to
// name itself: `by=<agent-id>` in the args (documented in plugin.json, which the office
// injects into every agent's prompt) or `{by|agent|caller|from}` in the JSON body.
// A name that isn't an agent of this office is refused with a warning instead of stored:
// guessing is what produced the wrong attribution in the first place, and an unsigned
// call is recorded as unknown (null), never as a default or as the previous job's caller.
const PANEL_CALLERS = new Set(["panel", "owner", "you"]);

function callerOf(payload, parsed, reg) {
  const claimed = [parsed && parsed.by, payload && payload.by, payload && payload.agent, payload && payload.caller, payload && payload.from]
    .find((v) => typeof v === "string" && v.trim());
  if (!claimed) return { by: null, warnings: [] };
  const id = claimed.trim().slice(0, 64);
  const agents = (reg && reg.agents) || {};
  if (PANEL_CALLERS.has(id.toLowerCase())) return { by: "panel", warnings: [] };
  if (Object.prototype.hasOwnProperty.call(agents, id)) return { by: id, warnings: [] };
  return { by: null, warnings: [`ignored by=${JSON.stringify(id)}: not an agent of this office`] };
}

module.exports = { luaString, buildLuauChunk, buildPrompt, pickAgent, callerOf };
