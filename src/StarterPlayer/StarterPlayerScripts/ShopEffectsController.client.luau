-- ผลของไอเทมร้านฝั่ง client: คบเพลิง = แสง · เชือก = ลด stamina drain · ยาความเร็ว = +WalkSpeed
-- (โบนัสจอบ/ขวานคิดฝั่ง server ที่ MaterialService — ที่นี่ไม่ยุ่ง)
local Players    = game:GetService("Players")
local RunService = game:GetService("RunService")
local RS         = game:GetService("ReplicatedStorage")
local ShopDefs   = require(RS.Modules.ShopDefs)
local Config     = require(RS.Modules.Config)
local player     = Players.LocalPlayer

-- ไอเทมที่ถืออยู่ตอนนี้ (อ่านจาก attribute ที่ ToolService ติดไว้)
local function heldShopId()
    local char = player.Character
    local tool = char and char:FindFirstChildOfClass("Tool")
    return tool and tool:GetAttribute("ShopItemId") or nil
end

-- 🤚 ไอเทมในมือซ้าย — effect แบบ "ถือไว้" ทำงานเท่ามือขวา (แต่กดใช้ไม่ได้ — ไม่มี Tool)
local function offHandShopId()
    return player:GetAttribute("OffHandItem")
end
local function leftHandPart()
    local char = player.Character
    return char and (char:FindFirstChild("LeftHand") or char:FindFirstChild("Left Arm"))
end

-- 🔦 คบเพลิง: PointLight ติดที่มือที่ถืออยู่ — มือขวา (Handle ของ Tool) หรือมือซ้าย (ชิ้น LeftHand)
local torchLight
RunService.Heartbeat:Connect(function()
    local char = player.Character
    local tool = char and char:FindFirstChildOfClass("Tool")
    local id = tool and tool:GetAttribute("ShopItemId")
    local def = id and ShopDefs.Get(id)
    local host                      -- ชิ้นที่ควรเอาไฟไปเกาะ
    if def and def.effect == "light" then
        host = tool:FindFirstChild("Handle")
    end
    -- TAG-6-FIX6 T: the OffHand Torch light is now server-built inside OffHandVisual (ToolService.ApplyOffHand),
    --   so every player sees it and it goes out when the hand is stowed. This client light is only for a held Tool torch.
    if host then
        if not torchLight or torchLight.Parent ~= host then
            if torchLight then torchLight:Destroy() end
            torchLight = Instance.new("PointLight")
            torchLight.Name = "TorchLight"
            torchLight.Brightness = 2.5
            torchLight.Range = def.value or 30
            torchLight.Color = Color3.fromRGB(255, 190, 120)
            torchLight.Shadows = true
            torchLight.Parent = host
        end
    elseif torchLight then
        torchLight:Destroy(); torchLight = nil
    end
end)

-- 🧵 เชือก: บอก StaminaController ผ่าน attribute ให้ลด drain ครึ่งหนึ่ง
-- ⚡ ยาความเร็ว: server ตั้ง attribute "SpeedBoost" ให้แล้ว — ที่นี่แค่ทำให้ตัวละครเร็วขึ้นจริง
-- 🔔 เดิมโพลค่านี้ทุก 0.3 วิ — แต่ค่าที่มันอ่านมี signal ครบทั้งคู่:
--    มือขวา = Tool เข้า/ออกจาก Character (+ attribute ShopItemId ของชิ้นที่ถือ)
--    มือซ้าย = player attribute "OffHandItem"   ⇒ คิดใหม่เฉพาะตอนของในมือเปลี่ยนจริง
local function applyStaminaMult()
    local mult = 1
    local ids = {}   -- ⚠️ อย่าใส่ nil กลางตารางแล้ว ipairs — มันจะหยุดที่รูทันที (มือซ้ายจะถูกข้าม)
    local h, o = heldShopId(), offHandShopId()
    if h then ids[#ids+1] = h end
    if o then ids[#ids+1] = o end
    for _, id in ipairs(ids) do   -- มือขวาหรือมือซ้ายก็ได้ผลเท่ากัน
        local def = ShopDefs.Get(id)
        if def and def.effect == "stamina" then mult = math.min(mult, def.value or 0.5) end
    end
    player:SetAttribute("StaminaDrainMult", mult)
end

local staminaConns = {}   -- ChildAdded/ChildRemoved ของร่างปัจจุบัน — ร่างใหม่ผูกใหม่ ตัดของเก่าเสมอ
local toolAttrConn        -- attribute ของ Tool ชิ้นที่ถืออยู่ตอนนี้ (ถือทีละชิ้น เก็บช่องเดียวพอ)
local function watchHeldTool(tool)
    if toolAttrConn then toolAttrConn:Disconnect(); toolAttrConn = nil end
    if tool then toolAttrConn = tool:GetAttributeChangedSignal("ShopItemId"):Connect(applyStaminaMult) end
    applyStaminaMult()
end
local function hookToolWatch(char)
    for _, c in ipairs(staminaConns) do if c then c:Disconnect() end end
    table.clear(staminaConns)
    if not char then watchHeldTool(nil); return end
    table.insert(staminaConns, char.ChildAdded:Connect(function(inst)
        if inst:IsA("Tool") then watchHeldTool(inst) end
    end))
    table.insert(staminaConns, char.ChildRemoved:Connect(function(inst)
        if inst:IsA("Tool") then watchHeldTool(char:FindFirstChildOfClass("Tool")) end
    end))
    watchHeldTool(char:FindFirstChildOfClass("Tool"))
end

player:GetAttributeChangedSignal("OffHandItem"):Connect(applyStaminaMult)
player.CharacterAdded:Connect(hookToolWatch)
hookToolWatch(player.Character)

local function applySpeed()
    local char = player.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if not hum then return end
    local boost = player:GetAttribute("SpeedBoost") or 0
    hum:SetAttribute("ShopSpeedBoost", boost)   -- StaminaController อ่านค่านี้ไปบวกกับความเร็วฐาน
end
player:GetAttributeChangedSignal("SpeedBoost"):Connect(applySpeed)
player.CharacterAdded:Connect(function() task.wait(0.5) applySpeed() end)
applySpeed()

-- ⏱️ ป้ายบอกเวลาเอฟเฟคที่เหลือ (ยาความเร็ว) — กินซ้ำ = รีเซ็ตเวลา ไม่ซ้อนทับ
local pg = player:WaitForChild("PlayerGui", 10)   -- ⏱ มี timeout — ไม่มาใน 10 วิ เลิกทำป้ายบัฟ ดีกว่าค้างเงียบๆ
if not pg then
    warn("[ShopEffectsController] ไม่พบ PlayerGui ภายใน 10 วิ — ป้ายเวลาบัฟจะไม่ขึ้น (ส่วนความเร็วด้านบนทำงานปกติ)")
    return
end
local buffGui = Instance.new("ScreenGui")
buffGui.Name = "BuffGui"; buffGui.ResetOnSpawn = false; buffGui.Parent = pg

local buffLbl = Instance.new("TextLabel")
buffLbl.Name = "SpeedBuff"
buffLbl.AnchorPoint = Vector2.new(0.5, 0)
buffLbl.Position = UDim2.new(0.5, 0, 0, 96)
buffLbl.Size = UDim2.fromOffset(190, 34)
buffLbl.BackgroundColor3 = Color3.fromRGB(28, 30, 38)
buffLbl.BackgroundTransparency = 0.15
buffLbl.Font = Enum.Font.GothamBold; buffLbl.TextScaled = true
buffLbl.TextColor3 = Color3.fromRGB(120, 205, 255)
buffLbl.BorderSizePixel = 0; buffLbl.Visible = false; buffLbl.Text = ""
buffLbl.Parent = buffGui
do local c = Instance.new("UICorner"); c.CornerRadius = UDim.new(0, 8); c.Parent = buffLbl
   local st = Instance.new("UIStroke"); st.Color = Color3.fromRGB(90, 190, 240); st.Thickness = 1.5; st.Parent = buffLbl
   local ct = Instance.new("UITextSizeConstraint"); ct.MaxTextSize = 17; ct.Parent = buffLbl end

local function refreshBuff()
    local left = player:GetAttribute("SpeedBoostLeft") or 0
    local boost = player:GetAttribute("SpeedBoost") or 0
    if boost > 0 and left > 0 then
        buffLbl.Text = string.format("⚡ Speed +%d   %ds", boost, left)
        buffLbl.Visible = true
    else
        buffLbl.Visible = false
    end
end
player:GetAttributeChangedSignal("SpeedBoostLeft"):Connect(refreshBuff)
player:GetAttributeChangedSignal("SpeedBoost"):Connect(refreshBuff)
refreshBuff()

-- 🙌 ท่าถือมือซ้าย: เล่น Animation ค้างไว้ตอนมีไอเทมในช่อง off-hand
--   ⚠️ อวตารริกใหม่ของ Roblox (AvatarJointUpgrade) ใช้ `AnimationConstraint` ขับด้วยฟิสิกส์
--      ⇒ การดันท่าด้วยโค้ด (Motor6D.C0 / Attachment / Transform) **ไม่เห็นผล** ต้องเล่นผ่าน Animator เท่านั้น
local holdTrack
local function refreshHoldAnim()
    local id = Config.OffHandHoldAnimId
    if not id or id == "" then return end          -- ยังไม่ได้อัปโหลดแอนิเมชัน → ข้ามเงียบ ๆ
    local char = player.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    local animator = hum and hum:FindFirstChildOfClass("Animator")
    if not animator then return end
    local want = offHandShopId() ~= nil
    if want then
        if not (holdTrack and holdTrack.IsPlaying) then
            local anim = Instance.new("Animation")
            anim.AnimationId = id:match("^%d+$") and ("rbxassetid://" .. id) or id
            local ok, track = pcall(function() return animator:LoadAnimation(anim) end)
            if ok and track then
                holdTrack = track
                track.Priority = Enum.AnimationPriority.Action
                track.Looped = true
                track:Play(0.2)
            end
        end
    elseif holdTrack then
        holdTrack:Stop(0.2) ; holdTrack = nil
    end
end
player:GetAttributeChangedSignal("OffHandItem"):Connect(refreshHoldAnim)
player.CharacterAdded:Connect(function() holdTrack = nil ; task.wait(1) ; refreshHoldAnim() end)
task.defer(refreshHoldAnim)
