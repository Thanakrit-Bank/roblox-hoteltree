Tool = script.Parent
-- ⏱ timeout ทุกจุด — ชิ้นส่วนของ Tool หาย = ที่เหลือไม่มีประโยชน์ หยุดดีกว่าค้าง
Handle = Tool:WaitForChild("Handle", 10)
if not Handle then
	warn("[FlyingCarpet] ไม่พบ Handle ภายใน 10 วิ — หยุดสคริปต์ฝั่ง client ของพรม")
	return
end

Players = game:GetService("Players")
RunService = game:GetService("RunService")

Camera = game:GetService("Workspace").CurrentCamera

Animations = {}
LocalObjects = {}

ServerControl = Tool:WaitForChild("ServerControl", 10)
ClientControl = Tool:WaitForChild("ClientControl", 10)
if not (ServerControl and ClientControl) then
	warn("[FlyingCarpet] ไม่พบ ServerControl/ClientControl ภายใน 10 วิ — หยุดสคริปต์ฝั่ง client ของพรม")
	return
end

Rate = (1 / 60)

-- 🔧 แก้ 2026-08-23: เดิมอ่านทิศจาก `Humanoid.MoveDirection` ซึ่ง **เป็นศูนย์เสมอ**
--    ตอนบิน เพราะสคริปต์ตั้ง `WalkSpeed = 0` + `PlatformStand = true` ⇒ พรมกางและลอยได้ แต่ไม่มีแรงผลัก
--    → อ่านทิศจาก ControlModule ของ PlayerModule แทน (คีย์บอร์ด/จอย/มือถือ ใช้ได้หมด และไม่สนใจ PlatformStand)
local PlayerControls
task.spawn(function()
	local ok, controls = pcall(function()
		local ps = Players.LocalPlayer:WaitForChild("PlayerScripts", 10)
		local pm = ps and ps:WaitForChild("PlayerModule", 10)
		if not pm then
			warn("[FlyingCarpet] ไม่พบ PlayerModule ภายใน 10 วิ — จะใช้การอ่านปุ่มตรงๆ แทน ControlModule")
			return nil
		end
		return require(pm):GetControls()
	end)
	if ok then PlayerControls = controls end
end)

-- คืนเวกเตอร์การเคลื่อนที่ใน "สเปซกล้อง" (x = ขวา, z = หน้าติดลบ) — รูปแบบเดียวกับที่โค้ดเดิมคาดหวัง
-- ⚠️ **อ่านปุ่มตรง ๆ ก่อน**: ตอน `PlatformStand = true` PlayerModule จะบังคับ `GetMoveVector()` เป็นศูนย์
--    (นี่คือสาเหตุที่พรมกางแต่บินไม่ได้) · ControlModule เหลือไว้เป็น fallback เฉย ๆ
local UserInputService = game:GetService("UserInputService")
local function GetControlVector()
	local v = Vector3.new(0, 0, 0)
	if UserInputService:IsKeyDown(Enum.KeyCode.W) or UserInputService:IsKeyDown(Enum.KeyCode.Up)    then v = v + Vector3.new(0, 0, -1) end
	if UserInputService:IsKeyDown(Enum.KeyCode.S) or UserInputService:IsKeyDown(Enum.KeyCode.Down)  then v = v + Vector3.new(0, 0,  1) end
	if UserInputService:IsKeyDown(Enum.KeyCode.A) or UserInputService:IsKeyDown(Enum.KeyCode.Left)  then v = v + Vector3.new(-1, 0, 0) end
	if UserInputService:IsKeyDown(Enum.KeyCode.D) or UserInputService:IsKeyDown(Enum.KeyCode.Right) then v = v + Vector3.new( 1, 0, 0) end
	if v.Magnitude > 0.05 then return v.Unit end
	-- จอย (อนาล็อกซ้าย)
	for _, gp in ipairs(UserInputService:GetConnectedGamepads()) do
		for _, o in ipairs(UserInputService:GetGamepadState(gp)) do
			if o.KeyCode == Enum.KeyCode.Thumbstick1 and o.Position.Magnitude > 0.15 then
				return Vector3.new(o.Position.X, 0, -o.Position.Y)
			end
		end
	end
	if PlayerControls then
		local mv = PlayerControls:GetMoveVector()
		if mv and mv.Magnitude > 0.05 then return mv end
	end
	return Vector3.new(0, 0, 0)
end

SpeedMultiplier = 1.5

CameraSpeed = {
	X = 40*SpeedMultiplier,
	Z = 60*SpeedMultiplier
}

Controls = {
	Forward = {
		Mode = false,
		Keys = {Key = "w", ByteKey = 17}
	},
	Backward = {
		Mode = false,
		Keys = {Key = "s", ByteKey = 18}
	},
	Left = {
		Mode = false,
		Keys = {Key = "a", ByteKey = 20}
	},
	Right = {
		Mode = false,
		Keys = {Key = "d", ByteKey = 19}
	},
}

ToolEquipped = false

function HandleFlightControl()
	if not CheckIfAlive() then
		return
	end
	if FightMonitor then
		FightMonitor:disconnect()
	end
	FightMonitor = Torso.ChildAdded:connect(function(Child)
		if Flying then
			return
		end
		if Child.Name == "FlightHold" then
			local FlightSpin = Torso:FindFirstChild("FlightSpin")
			local FlightPower = Torso:FindFirstChild("FlightPower")
			local FlightHold = Torso:FindFirstChild("FlightHold")
			if not FlightSpin or not FlightPower or not FlightHold then
				return
			end
			Flying = true
			Humanoid.WalkSpeed = 0
			Humanoid.PlatformStand = true
			Humanoid.AutoRotate = false
			DisableJump(true)
			Torso.Velocity = Vector3.new(0, 0, 0)
			Torso.RotVelocity = Vector3.new(0, 0, 0)
			while Flying and FlightSpin.Parent and FlightPower.Parent and FlightHold.Parent and CheckIfAlive() do
				local NewPush = Vector3.new(0, 0, 0)
				local ForwardVector = Camera.CoordinateFrame:vectorToWorldSpace(Vector3.new(0, 0, -1))
				local SideVector = Camera.CoordinateFrame:vectorToWorldSpace(Vector3.new(-1, 0, 0))

				local CoordinateFrame = Camera.CoordinateFrame
				local localControlVector = GetControlVector()
				if localControlVector.Magnitude <= 0.05 then   -- fallback ของเดิม (เผื่อ ControlModule หาไม่เจอ)
					localControlVector = CFrame.new(Vector3.new(0,0,0),CoordinateFrame.lookVector*Vector3.new(1,0,1)):vectorToObjectSpace(Humanoid.MoveDirection)
				end

				NewPush = NewPush + ((ForwardVector * CameraSpeed.Z * -localControlVector.z) or NewPush)
				NewPush = NewPush + ((SideVector * CameraSpeed.X * -localControlVector.x) or NewPush)

				--NewPush = (NewPush + (((Controls.Forward.Mode and not Controls.Backward.Mode) and (ForwardVector * CameraSpeed.Z)) or ((not Controls.Forward.Mode and Controls.Backward.Mode) and (ForwardVector * CameraSpeed.Z * -1)) or NewPush))
				--NewPush = (NewPush + (((Controls.Left.Mode and not Controls.Right.Mode) and (SideVector * CameraSpeed.X)) or ((not Controls.Left.Mode and Controls.Right.Mode) and (SideVector * CameraSpeed.X * -1)) or NewPush))
				FlightSpin.cframe = CFrame.new(Vector3.new(0, 0, 0), ForwardVector)
				if NewPush.magnitude < 1 then
					FlightHold.maxForce = Vector3.new(FlightHold.P, FlightHold.P, FlightHold.P)
					FlightPower.maxForce = Vector3.new(0, 0, 0)
					FlightHold.position = Torso.Position
				else
					FlightHold.maxForce = Vector3.new(0, 0, 0)
					FlightPower.maxForce = Vector3.new((FlightPower.P * 100), (FlightPower.P * 100), (FlightPower.P * 100))
				end
				FlightPower.velocity = NewPush
				wait(Rate)
			end
			Flying = false
			if CheckIfAlive() then
				Torso.Velocity = Vector3.new(0, 0, 0)
				Torso.RotVelocity = Vector3.new(0, 0, 0)
				Humanoid.WalkSpeed = 16
				Humanoid.PlatformStand = false
				Humanoid.AutoRotate = true
				DisableJump(false)
				Humanoid:ChangeState(Enum.HumanoidStateType.Freefall)
			end
		end
	end)
end

function SetAnimation(mode, value)
	if mode == "PlayAnimation" and value and ToolEquipped and Humanoid then
		for i, v in pairs(Animations) do
			if v.Animation == value.Animation then
				v.AnimationTrack:Stop()
				table.remove(Animations, i)
			end
		end
		local AnimationTrack = Humanoid:LoadAnimation(value.Animation)
		table.insert(Animations, {Animation = value.Animation, AnimationTrack = AnimationTrack})
		AnimationTrack:Play(value.FadeTime, value.Weight, value.Speed)
	elseif mode == "StopAnimation" and value then
		for i, v in pairs(Animations) do
			if v.Animation == value.Animation then
				v.AnimationTrack:Stop()
				table.remove(Animations, i)
			end
		end
	end
end

function DisableJump(Boolean)
	if PreventJump then
		PreventJump:disconnect()
	end
	if Boolean then
		PreventJump = Humanoid.Changed:connect(function(Property)
			if Property ==  "Jump" then
				Humanoid.Jump = false
			end
		end)
	end
end

function CheckIfAlive()
	return (((Character and Character.Parent and Humanoid and Humanoid.Parent and Humanoid.Health > 0 and Torso and Torso.Parent and Player and Player.Parent) and true) or false)
end

function KeyPress(Key, Down)
	local Key = string.lower(Key)
	local ByteKey = string.byte(Key)
	for i, v in pairs(Controls) do
		if Key == v.Keys.Key or ByteKey == v.Keys.ByteKey then
			Controls[i].Mode = Down
		end
	end
end

function Equipped(Mouse)
	Character = Tool.Parent
	Player = Players:GetPlayerFromCharacter(Character)
	Humanoid = Character:FindFirstChild("Humanoid")
	Torso = Character:FindFirstChild("HumanoidRootPart")
	ToolEquipped = true
	if not CheckIfAlive() then
		return
	end
	Mouse.KeyDown:connect(function(Key)
		KeyPress(Key, true)
	end)
	Mouse.KeyUp:connect(function(Key)
		KeyPress(Key, false)
	end)
	Spawn(HandleFlightControl)
end

function Unequipped()
	Flying = false
	LocalObjects = {}
	for i, v in pairs(Animations) do
		if v and v.AnimationTrack then
			v.AnimationTrack:Stop()
		end
	end
	for i, v in pairs({PreventJump, FightMonitor}) do
		if v then
			v:disconnect()
		end
	end
	for i, v in pairs(Controls) do
		Controls[i].Mode = false
	end
	Animations = {}
	ToolEquipped = false
end

function InvokeServer(mode, value)
	local ServerReturn
	pcall(function()
		ServerReturn = ServerControl:InvokeServer(mode, value)
	end)
	return ServerReturn
end

function OnClientInvoke(mode, value)
	if mode == "PlayAnimation" and value and ToolEquipped and Humanoid then
		SetAnimation("PlayAnimation", value)
	elseif mode == "StopAnimation" and value then
		SetAnimation("StopAnimation", value)
	elseif mode == "PlaySound" and value then
		value:Play()
	elseif mode == "StopSound" and value then
		value:Stop()
	end
end

ClientControl.OnClientEvent:Connect(OnClientInvoke)   -- ตามฝั่ง server ที่เปลี่ยนเป็น RemoteEvent:FireClient แล้ว (2026-09-18)
Tool.Equipped:connect(Equipped)
Tool.Unequipped:connect(Unequipped)