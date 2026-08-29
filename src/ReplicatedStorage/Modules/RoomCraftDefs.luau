-- สูตรคราฟห้องพักจากวัตถุดิบ (เกรดที่คราฟได้ + ต้นทุนวัตถุดิบ)
-- คราฟได้เฉพาะเกรดล่าง-กลาง (F ถึง B) ส่วนเกรดสูง (A ขึ้นไป) ได้จากสุ่มเท่านั้น
local RoomCraftDefs = {}
RoomCraftDefs.List = {
    { grade = 1, cost = { test1 = 5 } },                                 -- F  (สูตรชั่วคราว test1-4 — เดี๋ยวแก้ภายหลัง)
    { grade = 2, cost = { test1 = 12, test2 = 6 } },                     -- E
    { grade = 3, cost = { test1 = 22, test2 = 15, test3 = 8 } },         -- D
    { grade = 4, cost = { test1 = 40, test2 = 28, test3 = 20 } },        -- C
    { grade = 5, cost = { test1 = 65, test2 = 45, test4 = 35 } },        -- B
}
RoomCraftDefs.ByGrade = {}
for _, r in ipairs(RoomCraftDefs.List) do RoomCraftDefs.ByGrade[r.grade] = r end
function RoomCraftDefs.Get(grade) return RoomCraftDefs.ByGrade[grade] end
return RoomCraftDefs
