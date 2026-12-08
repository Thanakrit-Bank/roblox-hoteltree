-- BlueprintDefs — ใบ Blueprint โซน (Blueprint Craft · PLAN_FINAL_v2 §3.4 [CEO C2])
-- ข้อมูลล้วน: client/server อ่านชุดเดียวกัน · ไม่ require โมดูลอื่น
-- 9 ใบโซนเท่านั้น ไม่มีใบไอเทม (แท็บ Items = "Coming soon" [CEO C9])
-- id ใช้ slug ASCII คงที่ — เปลี่ยนชื่อโซน = แก้ key ใน ZoneKey บรรทัดเดียว เซฟผู้เล่นไม่ต้อง migrate

local BlueprintDefs = {}

-- ชื่อโซนจริง (MaterialDefs.Zones / TreeByModel[*].zone) → slug คงที่
-- จุดเดียวที่ผูกกับ string ชื่อโซน · ชื่อโซนสะกดตามการ์ดเปลี่ยนชื่อ (รันก่อน M1)
BlueprintDefs.ZoneKey = {
	["Sweet Zone"]    = "Sweet",
	["Bone Zone"]     = "Bone",
	["Duck Zone"]     = "Duck",
	["Cosmic Zone"]   = "Cosmic",
	["Garden Zone"]   = "Garden",
	["Beach Zone"]    = "Beach",
	["Mushroom Zone"] = "Mushroom",
	["Cookie Zone"]   = "Cookie",
	["Glass Zone"]    = "Glass",
}

-- ลำดับแสดงผลของ List (slug ไม่เปลี่ยนตามชื่อโซน)
local ORDER = { "Sweet", "Bone", "Duck", "Cosmic", "Garden", "Beach", "Mushroom", "Cookie", "Glass" }

BlueprintDefs.DropChance    = 0.005   -- [CEO 8 ธ.ค. 2026] ค่าจริงถาวร 0.5% (dl-048)
BlueprintDefs.DropIfLearned = false   -- [CEO W1 · rev 2.2] โซนที่เรียนแล้วไม่ทอย/ไม่ดรอป · ใช้กับทุกโซนเท่ากัน รวม Sweet (CEO 12 ต.ค.: Sweet ไม่ฟรีแล้ว)

-- สร้างอัตโนมัติจาก ZoneKey: เฉพาะ slug ที่มีอยู่ใน ZoneKey จริง
local slugs = {}
for _, slug in BlueprintDefs.ZoneKey do
	slugs[slug] = true
end

BlueprintDefs.List = {}
BlueprintDefs.ById = {}
local bySlug = {}
for _, slug in ORDER do
	if slugs[slug] then
		local bp = {
			id   = "bp_zone_" .. slug,
			kind = "zone",
			zone = slug,
			name = slug .. " Zone Blueprint",
		}
		table.insert(BlueprintDefs.List, bp)
		BlueprintDefs.ById[bp.id] = bp
		bySlug[slug] = bp.id
	end
end

-- ชื่อโซนจริง → bpId หรือ nil (ผ่าน ZoneKey เท่านั้น ไม่ derive จาก string)
function BlueprintDefs.ForZone(zoneName)
	if type(zoneName) ~= "string" then
		return nil
	end
	local slug = BlueprintDefs.ZoneKey[zoneName]
	return slug and bySlug[slug] or nil
end

return BlueprintDefs
