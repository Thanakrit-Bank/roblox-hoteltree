local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CAS = game:GetService("ContextActionService")
local TweenService = game:GetService("TweenService")

-- ⏱ WaitForChild ทุกจุดมี timeout — ของไม่มาใน 10 วิ ให้ warn แล้วหยุด ดีกว่าค้างเงียบทั้งเซสชัน
local WAIT = 10
local function waitFor(parent, name)
    local inst = parent and parent:WaitForChild(name, WAIT)
    if not inst then
        warn(("[StaminaController] ไม่พบ %s ใน %s ภายใน %d วิ"):format(name, parent and parent:GetFullName() or "nil", WAIT))
    end
    return inst
end

local ConfigModule = waitFor(waitFor(RS, "Modules"), "Config")
if not ConfigModule then
    warn("[StaminaController] ไม่พบ Config — หยุดทำงาน (แถบ stamina จะไม่ขึ้น)")
    return
end
local Config = require(ConfigModule)
local player = Players.LocalPlayer
local gui = script.Parent

-- ===== สถานะ =====
local stamina = Config.MaxStamina
local sprintHeld = false
local exhausted = false
local lastDrain = 0

-- ===== UI: stamina bar =====
local container = Instance.new("Frame")
container.Name = "Bar"
container.AnchorPoint = Vector2.new(0.5, 1)
container.Position = UDim2.new(0.5, 0, 1, -78)
container.Size = UDim2.new(0, 230, 0, 16)
container.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
container.BackgroundTransparency = 0.25
container.BorderSizePixel = 0
container.Parent = gui
do
    local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(1, 0); c.Parent = container
    local sc = Instance.new("UISizeConstraint"); sc.MaxSize = Vector2.new(280, 18); sc.Parent = container
end

local fill = Instance.new("Frame")
fill.Name = "Fill"
fill.Position = UDim2.fromOffset(2, 2)
fill.Size = UDim2.new(1, -4, 1, -4)
fill.BackgroundColor3 = Color3.fromRGB(90, 200, 120)
fill.BorderSizePixel = 0
fill.Parent = container
do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(1, 0); c.Parent = fill end

local label = Instance.new("TextLabel")
label.BackgroundTransparency = 1
label.Size = UDim2.fromScale(1, 1)
label.Font = Enum.Font.GothamBold
label.Text = "STAMINA"
label.TextColor3 = Color3.new(1, 1, 1)
label.TextStrokeTransparency = 0.5
label.TextScaled = true
label.Parent = container
do local p = Instance.new("UIPadding"); p.PaddingTop=UDim.new(0,2); p.PaddingBottom=UDim.new(0,2); p.Parent = label end

-- ===== helper =====
local function getHumanoid()
    local char = player.Character
    return char and char:FindFirstChildOfClass("Humanoid")
end

-- ===== safe zone: อยู่ในขอบเขต plot ตัวเอง (box ตามแท่น Plot) → stamina ไม่จำกัด =====
local myMarker = nil
local function inOwnSafeZone()
    local char = player.Character
    local hrp = char and char:FindFirstChild("HumanoidRootPart")
    if not hrp then return false end
    if not (myMarker and myMarker.Parent) then
        myMarker = nil
        local plots = workspace:FindFirstChild("Plots")
        local zone = workspace:FindFirstChild("พื้นที่เล่น")
        if plots and zone then
            for _, p in ipairs(plots:GetChildren()) do
                if p:GetAttribute("OwnerId") == player.UserId then
                    local idx = p.Name:match("%d+")
                    myMarker = idx and zone:FindFirstChild("Plot"..idx)
                    break
                end
            end
        end
    end
    if not myMarker then return false end
    return math.abs(hrp.Position.X - myMarker.Position.X) <= myMarker.Size.X/2
       and math.abs(hrp.Position.Z - myMarker.Position.Z) <= myMarker.Size.Z/2
end

-- ===== input (PC Shift + ปุ่มมือถือ + gamepad) =====
local function onSprintAction(_, state)
    if state == Enum.UserInputState.Begin then
        sprintHeld = true
    elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
        sprintHeld = false
    end
    return Enum.ContextActionResult.Pass
end

CAS:BindAction("Sprint", onSprintAction, true, Enum.KeyCode.LeftShift, Enum.KeyCode.ButtonL3)
CAS:SetTitle("Sprint", "Sprint")
local touchBtn = CAS:GetButton("Sprint")
if touchBtn then
    touchBtn.Position = UDim2.new(1, -130, 1, -160)
    touchBtn.Size = UDim2.fromOffset(78, 78)
end

-- ===== loop =====
RunService.Heartbeat:Connect(function(dt)
    local hum = getHumanoid()
    if not hum then return end

    -- safezone: อยู่ใน plot ตัวเอง → stamina ไม่จำกัด (เต็มตลอด ไม่ drain)
    local inSafe = inOwnSafeZone()
    if inSafe then stamina = Config.MaxStamina; exhausted = false end

    -- (Studio test hook เท่านั้น — ไม่มีผลในเกมจริง เพราะ gate ด้วย IsStudio)
    local testSprint = RunService:IsStudio() and player:GetAttribute("__TestSprint") == true
    -- ไม่ยุ่งกับ WalkSpeed ตอนขี่พรมบิน/นั่ง (PlatformStand) เพื่อไม่ชนกับ FlyingCarpet
    local controlSpeed = not (hum.PlatformStand or hum.Sit)
    local wantSprint = controlSpeed and (sprintHeld or testSprint) and not exhausted and stamina > 0
    local moving = hum.MoveDirection.Magnitude > 0.1 or testSprint

    -- 🏪 ผลไอเทมร้าน: ยาความเร็ว (+WalkSpeed ชั่วคราว) · เชือก (ลด stamina drain ตอนถือ)
    local speedBoost = player:GetAttribute("SpeedBoost") or 0
    local drainMult  = player:GetAttribute("StaminaDrainMult") or 1

    if wantSprint then
        hum.WalkSpeed = Config.SprintSpeed + speedBoost
        if moving and not inSafe then
            stamina = math.max(0, stamina - Config.StaminaDrain * drainMult * dt)
            lastDrain = os.clock()
            if stamina <= 0 then exhausted = true end
        end
    else
        if controlSpeed then hum.WalkSpeed = Config.WalkSpeed + speedBoost end
        if (os.clock() - lastDrain) >= Config.StaminaRegenDelay then
            stamina = math.min(Config.MaxStamina, stamina + Config.StaminaRegen * dt)
        end
        if exhausted and stamina >= Config.StaminaMinToSprint then
            exhausted = false
        end
    end

    -- อัปเดตแถบ
    local frac = stamina / Config.MaxStamina
    player:SetAttribute("Stamina", math.floor(stamina))
    fill.Size = UDim2.new(frac, -4, 1, -4)
    if exhausted then
        fill.BackgroundColor3 = Color3.fromRGB(210, 70, 70)
    elseif frac < 0.3 then
        fill.BackgroundColor3 = Color3.fromRGB(230, 170, 60)
    else
        fill.BackgroundColor3 = Color3.fromRGB(90, 200, 120)
    end

    -- ซ่อนแถบเมื่อเต็มและไม่ได้วิ่ง (ลดความรก)
    local shouldShow = frac < 0.999 or wantSprint
    local targetT = shouldShow and 0.25 or 1
    container.BackgroundTransparency = container.BackgroundTransparency + (targetT - container.BackgroundTransparency) * math.min(1, dt * 6)
    fill.BackgroundTransparency = shouldShow and 0 or container.BackgroundTransparency
    label.TextTransparency = shouldShow and 0 or 1
    label.TextStrokeTransparency = shouldShow and 0.5 or 1
end)
