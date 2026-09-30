-- ทะเบียนธีม/แบบห้อง (แยกอิสระจากเกรด) — เพิ่มโมเดลใหม่ในอนาคตแค่เพิ่มแถวในตารางนี้
-- id ต้องตรงกับชื่อ Instance ของโมเดลใน ReplicatedStorage.RoomModels เป๊ะ (ใช้หา model จริงฝั่ง server+client)
local RoomModelDefs = {}

RoomModelDefs.List = {
    -- ห้องพักธรรมดา (ชุดสุ่มปัจจุบัน) — id ต้องตรงชื่อ Instance ใน ReplicatedStorage.RoomModels เป๊ะ
    { id = "StandardRoom1", theme = "Standard", roomType = "Standard 1", displayName = "Standard Room 1" },
    { id = "StandardRoom2", theme = "Standard", roomType = "Standard 2", displayName = "Standard Room 2" },
    { id = "StandardRoom3", theme = "Standard", roomType = "Standard 3", displayName = "Standard Room 3" },
    { id = "StandardRoom4", theme = "Standard", roomType = "Standard 4", displayName = "Standard Room 4" },
    { id = "StandardRoom5", theme = "Standard", roomType = "Standard 5", displayName = "Standard Room 5" },
    { id = "StandardRoom6", theme = "Standard", roomType = "Standard 6", displayName = "Standard Room 6" },
    { id = "StandardRoom7", theme = "Standard", roomType = "Standard 7", displayName = "Standard Room 7" },
    -- ⚠️ ยังไม่มีห้อง VIP ในชุดนี้ — ระบบเช็ค VIP จาก id ลงท้าย "_vip" (ดู GuestService.padIsVip)
}

RoomModelDefs.ById = {}
for _, d in ipairs(RoomModelDefs.List) do RoomModelDefs.ById[d.id] = d end

-- ห้องใหม่ที่ใส่ใน Workspace."Hotel Room"."Standard Room" แต่ยังไม่มีแถวในตารางนี้ → ได้ entry ค่าเริ่มต้นอัตโนมัติ
-- (theme Standard, roomType/displayName = ชื่อโมเดล) · RandomId สุ่มเท่ากันทุกแถว ไม่มีน้ำหนัก/ราคาต่อห้อง · คืน true ถ้าเพิ่มใหม่
-- เรียกจาก PlotService (RoomSync) ตอน Init ฝั่ง server — แถวที่มีอยู่แล้วไม่ถูกแตะ
function RoomModelDefs.Register(id)
    if type(id) ~= "string" or RoomModelDefs.ById[id] then return false end
    local d = { id = id, theme = "Standard", roomType = id, displayName = id, auto = true }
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

-- ฝั่ง client: ห้องใหม่อาจ replicate มาถึงหลัง require (เน็ตช้า) → หาไม่เจอให้ค้นใหม่ใน RS.RoomModels
-- และ Workspace."Hotel Room"."Standard Room" ทุกครั้ง แล้ว Register (server ไม่เข้าทางนี้ ใช้ RoomSync เหมือนเดิม)
local function findRoomModelOnClient(id)
    local rm = game:GetService("ReplicatedStorage"):FindFirstChild("RoomModels")
    local m = rm and rm:FindFirstChild(id)
    if m and m:IsA("Model") then return m end
    local hotel = workspace:FindFirstChild("Hotel Room")
    local pool = hotel and hotel:FindFirstChild("Standard Room")
    m = pool and pool:FindFirstChild(id)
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

function RoomModelDefs.RandomId()
    local list = RoomModelDefs.List
    return list[math.random(1, #list)].id
end

return RoomModelDefs
