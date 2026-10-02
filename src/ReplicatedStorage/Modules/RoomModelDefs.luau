-- ทะเบียนธีม/แบบห้อง (แยกอิสระจากเกรด) — เพิ่มโมเดลใหม่ในอนาคตแค่เพิ่มแถวในตารางนี้
-- id ต้องตรงกับชื่อ Instance ของโมเดลใน ReplicatedStorage.RoomModels เป๊ะ (ใช้หา model จริงฝั่ง server+client)
-- 🏨 Blueprint Craft M1 (2026-10-02 · PLAN_FINAL_v2 §2.2/§5.5): เพิ่มห้องโซน 90 ตัวจาก RoomDesignDefs
--   pool = "pull" (แท่นสุ่ม · StandardRoom1-7 จาก "Pull Room") | "craft" (ห้องโซน · ได้จากคราฟเท่านั้น)
--   ห้องโซน: id = "<Zone>_<Tree>" / "<Zone>_<Tree>_vip" (ASCII · ลงท้าย _vip ⇒ GuestService.padIsVip จับได้)
--            src = ชื่อโมเดลในเพลส Workspace."Hotel Room"."Craft Room".<zone>.Room|"VIP Room" (ใช้ตอน sync เท่านั้น)
local RoomModelDefs = {}

RoomModelDefs.List = {
    -- ห้องพักธรรมดา (ชุดสุ่มปัจจุบัน) — id ต้องตรงชื่อ Instance ใน ReplicatedStorage.RoomModels เป๊ะ
    { id = "StandardRoom1", theme = "Standard", roomType = "Standard 1", displayName = "Standard Room 1", pool = "pull" },
    { id = "StandardRoom2", theme = "Standard", roomType = "Standard 2", displayName = "Standard Room 2", pool = "pull" },
    { id = "StandardRoom3", theme = "Standard", roomType = "Standard 3", displayName = "Standard Room 3", pool = "pull" },
    { id = "StandardRoom4", theme = "Standard", roomType = "Standard 4", displayName = "Standard Room 4", pool = "pull" },
    { id = "StandardRoom5", theme = "Standard", roomType = "Standard 5", displayName = "Standard Room 5", pool = "pull" },
    { id = "StandardRoom6", theme = "Standard", roomType = "Standard 6", displayName = "Standard Room 6", pool = "pull" },
    { id = "StandardRoom7", theme = "Standard", roomType = "Standard 7", displayName = "Standard Room 7", pool = "pull" },
}

-- 🏨 ห้องโซน 90 แถว — เติมจาก RoomDesignDefs (แหล่งเดียวของ ต้น/ห้อง/VIP) ไม่กรอกซ้ำที่นี่
RoomModelDefs.ByDesign = {}   -- [designId] = { normal = modelId, vip = modelId }
local okDD, RoomDesignDefs = pcall(require, script.Parent:WaitForChild("RoomDesignDefs", 5))
if okDD and type(RoomDesignDefs) == "table" and type(RoomDesignDefs.List) == "table" then
    for _, d in ipairs(RoomDesignDefs.List) do
        local base = d.id:gsub("%.", "_")
        RoomModelDefs.ByDesign[d.id] = {}
        for _, pair in ipairs({ { d.models, false }, { d.vipModels, true } }) do
            local src = pair[1] and pair[1][1]
            if src then
                local id = pair[2] and (base .. "_vip") or base
                table.insert(RoomModelDefs.List, {
                    id = id, theme = d.zone, roomType = src, displayName = src,
                    zone = d.zone, design = d.id, vip = pair[2], pool = "craft",
                    src = src, srcFolder = pair[2] and "VIP Room" or "Room",
                })
                RoomModelDefs.ByDesign[d.id][pair[2] and "vip" or "normal"] = id
            end
        end
    end
else
    warn("[RoomModelDefs] โหลด RoomDesignDefs ไม่ได้ — มีแค่ห้อง pull: " .. tostring(RoomDesignDefs))
end

RoomModelDefs.ById = {}
for _, d in ipairs(RoomModelDefs.List) do
    if RoomModelDefs.ById[d.id] then warn("[RoomModelDefs] id ซ้ำ: " .. d.id) end
    RoomModelDefs.ById[d.id] = d
end

-- ห้องใหม่ที่ใส่ใน Workspace."Hotel Room"."Pull Room" แต่ยังไม่มีแถวในตารางนี้ → ได้ entry ค่าเริ่มต้นอัตโนมัติ
-- (theme Standard, roomType/displayName = ชื่อโมเดล, pool = "pull" เว้นแต่ส่ง pool มา) · คืน true ถ้าเพิ่มใหม่
-- เรียกจาก PlotService (RoomSync) ตอน Init ฝั่ง server — แถวที่มีอยู่แล้วไม่ถูกแตะ
function RoomModelDefs.Register(id, pool)
    if type(id) ~= "string" or RoomModelDefs.ById[id] then return false end
    local d = { id = id, theme = "Standard", roomType = id, displayName = id, auto = true, pool = pool or "pull" }
    table.insert(RoomModelDefs.List, d)
    RoomModelDefs.ById[id] = d
    return true
end

-- ฝั่ง client: require หลัง server sync RS.RoomModels เสร็จแล้ว → ลงทะเบียนห้องที่ sync เพิ่มมาให้ Get() เจอเหมือน server
if game:GetService("RunService"):IsClient() then
    local rmFolder = game:GetService("ReplicatedStorage"):FindFirstChild("RoomModels")
    if rmFolder then
        for _, m in ipairs(rmFolder:GetChildren()) do
            if m:IsA("Model") then RoomModelDefs.Register(m.Name) end
        end
    end
end

-- หาโมเดลจริงของ id: RS.RoomModels ก่อน → fallback ในเพลส "Pull Room" (ห้อง pull) / "Craft Room".<zone>.<Room|VIP Room>.<src>
-- (client ที่ replicate ช้า + RoomIconBuilder) · คืน Model หรือ nil ไม่ error
local function findRoomModelOnClient(id)
    if type(id) ~= "string" then return nil end
    local rm = game:GetService("ReplicatedStorage"):FindFirstChild("RoomModels")
    local m = rm and rm:FindFirstChild(id)
    if m and m:IsA("Model") then return m end
    local hotel = workspace:FindFirstChild("Hotel Room")
    if not hotel then return nil end
    local d = RoomModelDefs.ById[id]
    if d and d.src then
        local cr = hotel:FindFirstChild("Craft Room")
        local z = cr and cr:FindFirstChild(d.zone)
        local f = z and z:FindFirstChild(d.srcFolder)
        m = f and f:FindFirstChild(d.src)
    else
        local pool = hotel:FindFirstChild("Pull Room")
        m = pool and pool:FindFirstChild(id)
    end
    if m and m:IsA("Model") then return m end
    return nil
end
-- RoomIconBuilder ใช้ตัวค้นเดียวกันหาโมเดลจริงมาทำไอคอน (คืน Model หรือ nil)
RoomModelDefs.FindModel = findRoomModelOnClient

function RoomModelDefs.Get(id)
    local d = RoomModelDefs.ById[id]
    if d == nil and type(id) == "string" and game:GetService("RunService"):IsClient() and findRoomModelOnClient(id) then
        RoomModelDefs.Register(id)
        d = RoomModelDefs.ById[id]
    end
    return d
end

-- filter = { field = value, … } เช่น { pool = "pull" } [CEO C3: แท่นสุ่ม/คราฟเดิมส่ง pool="pull" เสมอ]
-- ไม่ส่ง filter = สุ่มทุกแถว (พฤติกรรมเดิม) · ไม่มีแถวผ่าน filter = nil + warn
function RoomModelDefs.RandomId(filter)
    local list = RoomModelDefs.List
    if type(filter) == "table" then
        local pick = {}
        for _, d in ipairs(list) do
            local okRow = true
            for k, v in pairs(filter) do if d[k] ~= v then okRow = false break end end
            if okRow then pick[#pick + 1] = d end
        end
        list = pick
    end
    if #list == 0 then warn("[RoomModelDefs] RandomId: ไม่มีแถวผ่าน filter"); return nil end
    return list[math.random(1, #list)].id
end

return RoomModelDefs
