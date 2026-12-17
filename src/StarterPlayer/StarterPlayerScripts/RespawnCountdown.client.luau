--!strict
-- RespawnCountdown (RESPAWN-TIMES, CEO 15 Dec 2026): plain "Respawn in N s" label while the local player is dead.
-- Reads the RespawnAt attribute (server time) set by PlayerRespawnService. Plain label; styling comes later.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer

local gui = Instance.new("ScreenGui")
gui.Name = "RespawnCountdown"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false
gui.DisplayOrder = 50
gui.Enabled = false

local label = Instance.new("TextLabel")
label.Name = "Countdown"
label.AnchorPoint = Vector2.new(0.5, 0.5)
label.Position = UDim2.fromScale(0.5, 0.4)
label.Size = UDim2.new(0.6, 0, 0, 40)
label.BackgroundColor3 = Color3.new(0, 0, 0)
label.BackgroundTransparency = 0.4
label.TextColor3 = Color3.new(1, 1, 1)
label.Font = Enum.Font.GothamBold
label.TextScaled = true
label.Text = ""
local limit = Instance.new("UITextSizeConstraint")
limit.MaxTextSize = 28
limit.Parent = label
label.Parent = gui
gui.Parent = player:WaitForChild("PlayerGui")

local conn: RBXScriptConnection? = nil
local last = -1

local function stop()
	if conn then
		conn:Disconnect()
		conn = nil
	end
	gui.Enabled = false
	last = -1
end

local function tick()
	local at = player:GetAttribute("RespawnAt")
	if type(at) ~= "number" then
		stop()
		return
	end
	local left = math.max(0, math.ceil(at - workspace:GetServerTimeNow()))
	if left ~= last then
		last = left
		label.Text = ("Respawn in %d s"):format(left)
	end
end

local function refresh()
	if type(player:GetAttribute("RespawnAt")) ~= "number" then
		stop()
		return
	end
	gui.Enabled = true
	tick()
	if not conn then conn = RunService.Heartbeat:Connect(tick) end
end

player:GetAttributeChangedSignal("RespawnAt"):Connect(refresh)
refresh()
