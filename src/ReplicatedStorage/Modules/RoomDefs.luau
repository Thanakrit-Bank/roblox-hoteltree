-- เกรดห้อง (จากการสุ่ม): ยิ่งเกรดสูง weight ยิ่งน้อย, รายได้พื้นฐาน+ราคายิ่งสูง
-- แต่ละห้องอัปเกรดเลเวลได้ถึง MaxTier
-- หมายเหตุ: ไม่มี field ขนาด/รูปลักษณ์ในตารางนี้แล้ว (แยกไปอยู่ RoomModelDefs)
-- ขนาดจริงคำนวณสดจาก footprint ของโมเดลที่สุ่มได้ + ตัวคูณตามเกรด (ดู PlotService.buildRoomVisual)
local RoomDefs = {}

RoomDefs.MaxTier = 10

RoomDefs.Grades = {
    { grade = 1, name = "F",   color = Color3.fromRGB(150, 150, 155), weight = 40,  income = 1,     price = 50      },
    { grade = 2, name = "E",   color = Color3.fromRGB(160, 130, 100), weight = 25,  income = 4,     price = 250     },
    { grade = 3, name = "D",   color = Color3.fromRGB(110, 190, 140), weight = 15,  income = 15,    price = 1200    },
    { grade = 4, name = "C",   color = Color3.fromRGB(100, 175, 220), weight = 9,   income = 55,    price = 6000    },
    { grade = 5, name = "B",   color = Color3.fromRGB(170, 120, 220), weight = 5.5, income = 220,   price = 30000   },
    { grade = 6, name = "A",   color = Color3.fromRGB(230, 150, 60),  weight = 3,   income = 900,   price = 150000  },
    { grade = 7, name = "S",   color = Color3.fromRGB(220, 70, 80),   weight = 1.7, income = 3600,  price = 750000  },
    { grade = 8, name = "SS",  color = Color3.fromRGB(255, 205, 50),  weight = 0.7, income = 14000, price = 3500000 },
    { grade = 9, name = "SSS", color = Color3.fromRGB(255, 255, 255), weight = 0.1, income = 55000, price = 15000000 },
}

function RoomDefs.Get(grade) return RoomDefs.Grades[grade] end

function RoomDefs.TotalWeight()
    local t = 0
    for _, d in ipairs(RoomDefs.Grades) do t += d.weight end
    return t
end

return RoomDefs
