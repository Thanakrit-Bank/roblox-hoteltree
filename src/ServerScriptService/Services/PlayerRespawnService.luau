--!strict
-- PlayerRespawnService (RESPAWN-TIMES, CEO 15 Dec 2026): a dead player waits Config.PlayerRespawnSec before coming back.
-- Roblox auto-load does the wait (Players.RespawnTime), so every route (reset button included) waits the same time,
-- and the dead body stays in Workspace until the new character replaces it.
-- The player gets attribute RespawnAt (server time) for the client countdown; cleared on the next CharacterAdded.
local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")

local Config = require(RS.Modules.Config)

local PlayerRespawnService = {}
local started = false

-- PLAYER-CORPSE-INTACT (CEO 15 Dec 2026): the body stays whole (BreakJointsOnDeath = false) and falls over; once it
-- has settled it is frozen like a monster corpse: anchored, walk-through, no touch, not a hit or ray target.
-- Joints are left as they are (no ragdoll swap), so R6 Motor6D and R15 AnimationConstraint rigs behave the same.
local SETTLE_MIN = 0.4 -- s before a still body counts as settled
local SETTLE_MAX = 2.5 -- s; frozen at this point even if it still moves
local STILL_SPEED = 0.5 -- studs/s and rad/s
local FALL_LIMIT = 12 -- studs below the death spot = fell through; laid back down at the death spot
local UPRIGHT = 0.5 -- root UpVector.Y above this = still standing (R6 keeps its feet when joints stay); laid down
local LIE_HEIGHT = 0.6 -- studs from the ground to the lying root

-- Fixed lying pose: flat on the ground under `at`, same facing.
local function layDown(char: Model, at: CFrame)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { char }
	local hit = workspace:Raycast(at.Position + Vector3.new(0, 1, 0), Vector3.new(0, -20, 0), params)
	local groundY = if hit then hit.Position.Y else at.Position.Y - 3
	local _, yaw = at:ToEulerAnglesYXZ()
	char:PivotTo(CFrame.new(at.Position.X, groundY + LIE_HEIGHT, at.Position.Z) * CFrame.Angles(0, yaw, 0) * CFrame.Angles(-math.pi / 2, 0, 0))
end

local function freezeCorpse(char: Model, deathCF: CFrame)
	local root = char:FindFirstChild("HumanoidRootPart")
	local t0 = os.clock()
	while char.Parent and os.clock() - t0 < SETTLE_MAX do
		task.wait(0.1)
		if root and root:IsA("BasePart") and os.clock() - t0 >= SETTLE_MIN
			and root.AssemblyLinearVelocity.Magnitude < STILL_SPEED and root.AssemblyAngularVelocity.Magnitude < STILL_SPEED then
			break
		end
	end
	if not char.Parent then return end
	for _, d in ipairs(char:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanTouch = false
			d.CanQuery = false
		end
	end
	if root and root:IsA("BasePart") then
		if root.Position.Y < deathCF.Position.Y - FALL_LIMIT then
			layDown(char, deathCF)
		elseif root.CFrame.UpVector.Y > UPRIGHT then
			layDown(char, root.CFrame)
		end
	end
end

local function onCharacter(player: Player, char: Model)
	player:SetAttribute("RespawnAt", nil)
	local hum = char:FindFirstChildOfClass("Humanoid") or char:WaitForChild("Humanoid", 10)
	if not hum or not hum:IsA("Humanoid") then return end
	hum.BreakJointsOnDeath = false
	hum.Died:Once(function()
		hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		local root = char:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then task.spawn(freezeCorpse, char, root.CFrame) end
		if player.Parent == Players and player.Character == char then
			player:SetAttribute("RespawnAt", workspace:GetServerTimeNow() + Players.RespawnTime)
		end
		-- DL-2 (CEO 75-77): death loss at Died, never at respawn, so leaving during the wait cannot skip it
		local okDL, errDL = pcall(function() require(script.Parent.DeathLossService).OnDied(player) end)
		if not okDL then warn("[PlayerRespawnService] death loss failed:", errDL) end
	end)
end

local function onPlayer(player: Player)
	player.CharacterAdded:Connect(function(char) onCharacter(player, char) end)
	if player.Character then task.spawn(onCharacter, player, player.Character) end
end

function PlayerRespawnService.Init()
	if started then return end
	started = true
	local sec = (Config :: any).PlayerRespawnSec
	if type(sec) == "number" and sec >= 0 then
		Players.RespawnTime = sec
	else
		warn("[PlayerRespawnService] Config.PlayerRespawnSec missing, RespawnTime left at", Players.RespawnTime)
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, p in ipairs(Players:GetPlayers()) do onPlayer(p) end
	-- Leaving during the wait removes the body at once.
	Players.PlayerRemoving:Connect(function(player)
		local char = player.Character
		if char then char:Destroy() end
	end)
end

return PlayerRespawnService
