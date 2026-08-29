-- ทะเบียนธีม/แบบห้อง (แยกอิสระจากเกรด) — เพิ่มโมเดลใหม่ในอนาคตแค่เพิ่มแถวในตารางนี้
-- id ต้องตรงกับชื่อ Instance ของโมเดลใน ReplicatedStorage.RoomModels เป๊ะ (ใช้หา model จริงฝั่ง server+client)
local RoomModelDefs = {}

RoomModelDefs.List = {
    -- ห้องพักธรรมดา (ชุดสุ่มปัจจุบัน) — id ต้องตรงชื่อ Instance ใน ReplicatedStorage.RoomModels เป๊ะ
    { id = "ห้องพักธรรมดา-1", theme = "Standard", roomType = "Standard 1", displayName = "Standard Room 1" },
    { id = "ห้องพักธรรมดา-2", theme = "Standard", roomType = "Standard 2", displayName = "Standard Room 2" },
    { id = "ห้องพักธรรมดา-3", theme = "Standard", roomType = "Standard 3", displayName = "Standard Room 3" },
    { id = "ห้องพักธรรมดา-4", theme = "Standard", roomType = "Standard 4", displayName = "Standard Room 4" },
    { id = "ห้องพักธรรมดา-5", theme = "Standard", roomType = "Standard 5", displayName = "Standard Room 5" },
    { id = "ห้องพักธรรมดา-6", theme = "Standard", roomType = "Standard 6", displayName = "Standard Room 6" },
    { id = "ห้องพักธรรมดา-7", theme = "Standard", roomType = "Standard 7", displayName = "Standard Room 7" },
    -- ⚠️ ยังไม่มีห้อง VIP ในชุดนี้ — ระบบเช็ค VIP จาก id ลงท้าย "_vip" (ดู GuestService.padIsVip)
}

RoomModelDefs.ById = {}
for _, d in ipairs(RoomModelDefs.List) do RoomModelDefs.ById[d.id] = d end

function RoomModelDefs.Get(id) return RoomModelDefs.ById[id] end

function RoomModelDefs.RandomId()
    local list = RoomModelDefs.List
    return list[math.random(1, #list)].id
end

return RoomModelDefs
