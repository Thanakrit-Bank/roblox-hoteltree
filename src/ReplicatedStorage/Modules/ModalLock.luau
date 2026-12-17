--!strict
-- ModalLock (TAG-6-FIX5 A, 13 Dec 2026): one shared "modal open" state for the client.
-- A window joins with ModalLock.watch(name, guiObject, closeFn); its Visible property is the truth,
-- so every open/close path (button, key, archive hop, UILifecycle) is covered without extra calls.
-- While any watched window is open: movement controls are disabled and the server is told (SetModalOpen),
-- and the server refuses punch/weapon use. Server fires ModalForceClose when the player takes damage.
-- Death and respawn force-close every watched window, so the lock can never outlive the body.
-- TAG-6-FIX7: while open, Inputs.PlayContext (hand/punch/hotbar keys) and world prompts are off and held Tools are put away.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local PPS = game:GetService("ProximityPromptService")

local ModalLock = {}
local player = Players.LocalPlayer
local openSet: { [string]: boolean } = {}
local closers: { [string]: () -> () } = {}
local sentState = false
local sentOnly: string? = nil -- EUI-S2: the window name sent with the last SetModalOpen(true, ...)
local lockApplied = false -- EUI-S2: the lock side effects have run for the lock that is open now
local controls: any = nil
local setRemote: RemoteEvent? = nil

local function getControls(): any
	if controls then return controls end
	local ps = player:FindFirstChild("PlayerScripts")
	local pm = ps and ps:FindFirstChild("PlayerModule")
	if pm and pm:IsA("ModuleScript") then
		local ok, m = pcall(require, pm)
		if ok and type(m) == "table" and m.GetControls then controls = m:GetControls() end
	end
	return controls
end

function ModalLock.IsOpen(): boolean
	return next(openSet) ~= nil
end

local function applyEffects(nowOpen: boolean) -- EUI-S2: runs once per lock and on every unlock, not on a set change
	local c = getControls()
	if c then
		if nowOpen then c:Disable() else c:Enable() end
	end
	local inputs = RS:FindFirstChild("Inputs")
	local ctx = inputs and inputs:FindFirstChild("PlayContext")
	if ctx and ctx:IsA("InputContext") then ctx.Enabled = not nowOpen end
	PPS.Enabled = not nowOpen
	if nowOpen then
		local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if hum then
			hum:Move(Vector3.zero)
			hum:UnequipTools()
		end
	end
end

-- EUI-S2: "Inventory" only when it is the one and only watched window open (the server lifts the swap gate for it)
local function soleWindow(): string?
	local first = next(openSet)
	if first == "Inventory" and next(openSet, first) == nil then return first end
	return nil
end

local function apply()
	local nowOpen = next(openSet) ~= nil
	if not (nowOpen and lockApplied) then
		lockApplied = nowOpen
		applyEffects(nowOpen)
	end
	local only = if nowOpen then soleWindow() else nil
	if (nowOpen ~= sentState or (nowOpen and only ~= sentOnly)) and setRemote then
		sentState = nowOpen
		sentOnly = only
		if nowOpen then setRemote:FireServer(true, only) else setRemote:FireServer(false) end
	end
end

function ModalLock.CloseAll()
	for name in pairs(table.clone(openSet)) do
		local fn = closers[name]
		if fn then
			local ok, err = pcall(fn)
			if not ok then warn("[ModalLock] close failed for " .. name .. ": " .. tostring(err)) end
		end
		openSet[name] = nil
	end
	apply()
end

function ModalLock.watch(name: string, gui: GuiObject, closeFn: () -> ())
	closers[name] = closeFn
	local function sync()
		openSet[name] = gui.Visible or nil
		apply()
	end
	gui:GetPropertyChangedSignal("Visible"):Connect(sync)
	if gui.Visible then sync() end
end

local function hookDeath(char: Model?)
	if not char then return end
	local hum = char:FindFirstChildOfClass("Humanoid") or char:WaitForChild("Humanoid", 10)
	if hum and hum:IsA("Humanoid") then
		hum.Died:Connect(ModalLock.CloseAll)
	end
end

player.CharacterAdded:Connect(function(char)
	sentState = false -- the server clears its copy on respawn
	ModalLock.CloseAll()
	hookDeath(char)
end)
task.spawn(hookDeath, player.Character)

task.spawn(function()
	local folder = RS:WaitForChild("Remotes", 30)
	if not folder then return end
	local s = folder:WaitForChild("SetModalOpen", 30)
	if s and s:IsA("RemoteEvent") then
		setRemote = s
		apply()
	end
	local f = folder:WaitForChild("ModalForceClose", 30)
	if f and f:IsA("RemoteEvent") then
		f.OnClientEvent:Connect(function()
			sentState = false -- the server released the lock in the same step
			ModalLock.CloseAll()
		end)
	end
end)

return ModalLock
