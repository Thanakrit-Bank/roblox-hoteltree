-- Popup ยืนยันอัปเกรดแท่นสุ่มห้อง (เด้งเมื่อกด "ปุ่มอัปเกรด" ที่จุดสุ่มห้องของตัวเอง)
local Players = game:GetService("Players")
local RS      = game:GetService("ReplicatedStorage")
-- ⏱ WaitForChild ทุกจุดมี timeout — ของไม่มาใน 10 วิ ให้ warn แล้วหยุด ดีกว่าค้างเงียบทั้งเซสชัน
local WAIT = 10
local function waitFor(parent, name)
    local inst = parent and parent:WaitForChild(name, WAIT)
    if not inst then
        warn(("[RollerUpgradeController] ไม่พบ %s ใน %s ภายใน %d วิ"):format(name, parent and parent:GetFullName() or "nil", WAIT))
    end
    return inst
end

local Remotes = waitFor(RS, "Remotes")
local ShowRollerUpgrade    = waitFor(Remotes, "ShowRollerUpgrade")
local ConfirmRollerUpgrade = waitFor(Remotes, "ConfirmRollerUpgrade")
local NumberFormatModule   = waitFor(waitFor(RS, "Modules"), "NumberFormat")
if not (ShowRollerUpgrade and ConfirmRollerUpgrade and NumberFormatModule) then
    warn("[RollerUpgradeController] ของที่จำเป็นไม่ครบ — หยุดทำงาน (popup อัปเกรดแท่นสุ่มจะไม่เด้ง)")
    return
end
local NumberFormat = require(NumberFormatModule)

local gui = script.Parent

local dim = Instance.new("Frame")
dim.Name = "Dim"; dim.Size = UDim2.fromScale(1,1); dim.BackgroundColor3 = Color3.new(0,0,0)
dim.BackgroundTransparency = 0.5; dim.Visible = false; dim.Parent = gui

local panel = Instance.new("Frame")
panel.Name = "Panel"; panel.Size = UDim2.fromOffset(440, 340)
panel.Position = UDim2.new(0.5, -220, 0.5, -170)
panel.BackgroundColor3 = Color3.fromRGB(28, 30, 38); panel.BorderSizePixel = 0
panel.Visible = false; panel.Parent = gui
do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 12); c.Parent = panel end
do local st = Instance.new("UIStroke"); st.Color = Color3.fromRGB(255, 190, 90); st.Thickness = 2; st.Parent = panel end

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -24, 0, 40); title.Position = UDim2.fromOffset(12, 12)
title.BackgroundTransparency = 1; title.Font = Enum.Font.GothamBold; title.TextScaled = true
title.TextColor3 = Color3.fromRGB(255, 215, 130); title.Text = "🎲 Upgrade Roller"; title.Parent = panel
do local ct = Instance.new("UITextSizeConstraint"); ct.MaxTextSize = 26; ct.Parent = title end

local body = Instance.new("TextLabel")
body.Size = UDim2.new(1, -32, 0, 200); body.Position = UDim2.fromOffset(16, 58)
body.BackgroundTransparency = 1; body.Font = Enum.Font.Gotham; body.TextScaled = true
body.TextColor3 = Color3.fromRGB(225, 228, 238); body.TextWrapped = true
body.TextYAlignment = Enum.TextYAlignment.Top; body.Text = ""; body.Parent = panel
do local ct = Instance.new("UITextSizeConstraint"); ct.MaxTextSize = 16; ct.Parent = body end

local function mkBtn(txt, x, color)
    local b = Instance.new("TextButton")
    b.Size = UDim2.fromOffset(180, 48); b.Position = UDim2.fromOffset(x, 272)
    b.BackgroundColor3 = color; b.Font = Enum.Font.GothamBold; b.TextScaled = true
    b.TextColor3 = Color3.new(1,1,1); b.Text = txt; b.BorderSizePixel = 0; b.Parent = panel
    do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 8); c.Parent = b end
    do local ct = Instance.new("UITextSizeConstraint"); ct.MaxTextSize = 18; ct.Parent = b end
    return b
end
local noBtn  = mkBtn("Close",   30, Color3.fromRGB(90, 94, 105))
local yesBtn = mkBtn("Upgrade", 230, Color3.fromRGB(70, 160, 90))

local function hide() panel.Visible = false ; dim.Visible = false end
noBtn.MouseButton1Click:Connect(hide)
yesBtn.MouseButton1Click:Connect(function()
    if not yesBtn.Active then return end   -- เงินไม่พอ/เต็มระดับ = ปิดปุ่มไว้ ไม่ยิง remote
    ConfirmRollerUpgrade:FireServer()
    hide()   -- ปิดทันทีกันกดรัว — server จะเด้ง ShowRollerUpgrade กลับมาเปิดใหม่พร้อมระดับใหม่
end)

ShowRollerUpgrade.OnClientEvent:Connect(function(info)
    if type(info) ~= "table" then return end
    if info.cost then
        body.Text = string.format(
            "Roller Lv.%d → Lv.%d\n\nLuck  ×%.2f → ×%.2f\n\nChance to roll:\n   SS     %.2f%%  →  %.2f%%\n   S       %.2f%%  →  %.2f%%\n   F       %.1f%%  →  %.1f%%\n\nCost: $%s",
            info.level, info.level + 1, info.luck, info.nextLuck,
            info.ssNow, info.ssNext, info.sNow, info.sNext, info.fNow, info.fNext,   -- เกรดสูงสุด SS (ตัด SSS 1 ต.ค. 2026)
            NumberFormat.Abbreviate(info.cost))
        local canAfford = (info.cash or 0) >= info.cost
        yesBtn.Visible = true
        yesBtn.Text = "Upgrade  $"..NumberFormat.Abbreviate(info.cost)
        yesBtn.Active = canAfford            -- เงินไม่พอ = กดไม่ติด (เดิมเปลี่ยนแค่สี แต่ยิง remote ได้เสมอ)
        yesBtn.AutoButtonColor = canAfford
        yesBtn.BackgroundColor3 = canAfford and Color3.fromRGB(70,160,90) or Color3.fromRGB(120,80,80)
        noBtn.Text = "Cancel"
    else
        body.Text = string.format(
            "Roller is at max level (Lv.%d)\n\nLuck ×%.2f\n\nChance to roll:\n   SS     %.2f%%\n   S       %.2f%%\n   F       %.1f%%",
            info.level, info.luck, info.ssNow, info.sNow, info.fNow)
        yesBtn.Visible = false
        yesBtn.Active = false   -- ระดับสูงสุดแล้ว — กันไว้อีกชั้น
        noBtn.Text = "Close"
    end
    panel.Visible = true ; dim.Visible = true
end)
