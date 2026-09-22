-- Fall damage (server-authoritative) + บันทึก telemetry การตกเป็น attribute บน Player
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local RS = game:GetService("ReplicatedStorage")
local Config = require(RS.Modules.Config)

local CharacterService = {}

-- safe zone: อยู่ภายในขอบเขต plot ของตัวเอง (box ตามขนาดแท่น Plot ใน "พื้นที่เล่น") = โซนปลอดภัย ไม่โดน fall damage
-- (ให้ปีนต้น/สร้างโรงแรมได้โดยไม่ตายถ้าตก — ปลอดภัยเฉพาะใน plot ตัวเอง)
local function plotMarker(plot)
    local zone = workspace:FindFirstChild("พื้นที่เล่น")
    local idx = plot.Name:match("%d+")
    return zone and idx and zone:FindFirstChild("Plot"..idx)
end
local function inOwnSafeZone(plr, pos)
    if not plr then return false end
    local plots = workspace:FindFirstChild("Plots"); if not plots then return false end
    for _, p in ipairs(plots:GetChildren()) do
        if p:GetAttribute("OwnerId") == plr.UserId then
            local marker = plotMarker(p)
            if marker then
                return math.abs(pos.X - marker.Position.X) <= marker.Size.X/2
                   and math.abs(pos.Z - marker.Position.Z) <= marker.Size.Z/2
            end
            local base = p:FindFirstChild("Base"); if not base then return false end
            local r = Config.SafeZoneRadius or 270
            local dx, dz = pos.X - base.Position.X, pos.Z - base.Position.Z
            return (dx*dx + dz*dz) <= r*r
        end
    end
    return false
end

-- ⏱ WaitForChild มี timeout — ชิ้นส่วนไม่มาใน 10 วิ ให้ warn แล้วข้ามตัวนั้น ดีกว่าค้างเงียบ
local WAIT = 10

local function setupFallDamage(character)
    local humanoid = character:WaitForChild("Humanoid", WAIT)
    local hrp = character:WaitForChild("HumanoidRootPart", WAIT)
    if not (humanoid and hrp) then
        warn(("[CharacterService] %s ไม่มี Humanoid/HumanoidRootPart ภายใน %d วิ — ข้าม fall damage ของตัวนี้"):format(character.Name, WAIT))
        return
    end
    local plr = Players:GetPlayerFromCharacter(character)

    local falling = false
    local peakY = 0
    local trackConn
    local function stopTrack()
        if trackConn then trackConn:Disconnect(); trackConn = nil end
    end

    humanoid.StateChanged:Connect(function(_, new)
        if new == Enum.HumanoidStateType.Freefall then
            falling = true
            peakY = hrp.Position.Y
            stopTrack()
            trackConn = RunService.Heartbeat:Connect(function()
                if hrp and hrp.Parent then
                    local y = hrp.Position.Y
                    if y > peakY then peakY = y end
                end
            end)
        elseif new == Enum.HumanoidStateType.Landed
            or new == Enum.HumanoidStateType.Running
            or new == Enum.HumanoidStateType.RunningNoPhysics then
            if falling then
                falling = false
                stopTrack()
                local fallDist = peakY - hrp.Position.Y
                local dmg = 0
                if fallDist > Config.SafeFallDistance and humanoid.Health > 0 and not inOwnSafeZone(plr, hrp.Position) then
                    dmg = (fallDist - Config.SafeFallDistance) * Config.FallDamagePerStud
                    humanoid:TakeDamage(dmg)
                end
                -- telemetry (อ่านได้ข้าม VM เพื่อตรวจสอบ + เผื่อระบบอื่นใช้)
                if plr then
                    plr:SetAttribute("LastFallDistance", math.floor(fallDist * 10) / 10)
                    plr:SetAttribute("LastFallDamage", math.floor(dmg * 10) / 10)
                    plr:SetAttribute("FallEvents", (plr:GetAttribute("FallEvents") or 0) + 1)
                end
            end
        end
    end)

    humanoid.Died:Connect(stopTrack)
end

function CharacterService.Init()
    local function onPlayer(player)
        player.CharacterAdded:Connect(setupFallDamage)
        if player.Character then task.spawn(setupFallDamage, player.Character) end
    end
    Players.PlayerAdded:Connect(onPlayer)
    for _, p in ipairs(Players:GetPlayers()) do onPlayer(p) end
end

return CharacterService
