-- RoomDesignDefs (M1 ขั้น 4/9) — แบบห้อง 45 แบบ (1 แบบ = 1 ต้น) · ข้อมูลล้วน ไม่ require โมดูลอื่น
-- ที่มา: PLAN_FINAL_v2 §2.2 (id = "<Zone>.<Tree>") + §2.3 (ตาราง 45 แถว = แหล่งเดียวของ ต้น/ห้อง/VIP)
-- zone = ชื่อโซนเต็มตามเพลส (ตรง MaterialDefs.TreeByModel) · tree = ชื่อต้นตัด "BaseDrop_"
--   (RecipeDefs.BuildRooms ต่อ "BaseDrop_" .. tree เอง ห้ามใส่ prefix ซ้ำ)
-- models / vipModels = ชื่อโมเดลในเพลส Workspace."Hotel Room"."Craft Room".<zone>.Room / ."VIP Room"
--   จับคู่จากตารางที่เขียนมือเท่านั้น ห้าม derive จาก string · แถว 🟡 = ตามตาราง (Q-MAP ยังเปิด แก้ทีละแถว)

local RoomDesignDefs = {}

local function row(zone: string, tree: string, room: string, vip: string): any
	return { zone = zone, tree = tree, name = room, models = { room }, vipModels = { vip } }
end

-- เรียงตามตาราง §2.3 · order ในโซนนับตามลำดับแถว (เติมตอนโหลด)
local Rows = {
	-- Sweet
	row("Sweet Zone", "CandyTree", "Candy Stick Room", "Candy Stick Room VIP"),
	row("Sweet Zone", "MacaronMushroom", "Macaron Room", "Macaron Room VIP"),
	row("Sweet Zone", "CottonCandyFruit", "Cotton Candy Room", "Cotton Candy Room VIP"),
	row("Sweet Zone", "MintIceCreamTree", "Mint Choc Room", "Mint Choc Room VIP"),
	row("Sweet Zone", "OrangeCakeTree", "Orange Cake Room", "Orange Cake Room VIP"),
	-- Mushroom
	row("Mushroom Zone", "ClawMushroom", "Claw Room", "Claw Skeleton Control VIP"),
	row("Mushroom Zone", "EnmoMushroom", "Enmo Room", "Enmo Bubble Spore Room VIP"),
	row("Mushroom Zone", "NeoMoMushroom", "Neo Mo Room", "Neo Mo Garden VIP"),
	row("Mushroom Zone", "PurpleStingyMushroom", "Purple Mushroom", "Purple Shroom Room VIP"),
	row("Mushroom Zone", "RedvyMushroom", "Red Mushroom", "Red Rest Garden VIP"),
	-- Garden (rev 2.2)
	row("Garden Zone", "ReddyCherryTree", "ReddyCherry Room", "ReddyCherry Sheep Room VIP"),
	row("Garden Zone", "DuckdelionFlower", "Duckdelion Room", "Duckdelion Lounge VIP"),
	row("Garden Zone", "DuckGrapeTree", "DuckGrape Room", "DuckGrape Garden Room VIP"),
	row("Garden Zone", "CarrotDog", "CarrotDog Room", "CarrotDog Dream Rest VIP"),
	row("Garden Zone", "StrawberryTree", "Strawberry Room", "Strawberry Bubble Room VIP"),
	-- Glass
	row("Glass Zone", "GlassBubble", "Bubble Room", "Bubble Garden VIP"),
	row("Glass Zone", "GlassFlowerPink", "Flower Room", "Pink Time VIP"), -- 🟡 VIP
	row("Glass Zone", "RedGlassFruit", "Red Glass Room", "Red Glass Garden VIP"),
	row("Glass Zone", "BambooGlass", "Bamboo Room", "Bamboo Camp VIP"),
	row("Glass Zone", "BlueGlassDrop", "Blueberry Glass Room", "Crystal of Sleep VIP"), -- 🟡 VIP
	-- Duck (rev 2.2)
	row("Duck Zone", "PoomDuck", "PoomDuck Room", "PoomDuck Room VIP"),
	row("Duck Zone", "DuckPool", "DuckPool Room", "DuckPool Room VIP"),
	row("Duck Zone", "GoldenEggTree", "GoldenEgg Room", "GoldenEgg Room VIP"),
	row("Duck Zone", "DuckMushroom", "DuckMushroom Room", "DuckMushroom Room VIP"),
	row("Duck Zone", "CornStalk", "Corn Room", "CornStalk Room VIP"),
	-- Cosmic
	row("Cosmic Zone", "AtomisOrb", "Atoma Room", "The Scarlet Distortion VIP"), -- 🟡 VIP
	row("Cosmic Zone", "CosmicDelPlant", "Della Room", "Shrine of the Deep Sovereign VIP"), -- 🟡 VIP
	row("Cosmic Zone", "SunordStar", "Sun Room", "Cosmic Blue Sun VIP"),
	row("Cosmic Zone", "CosmicCapMold", "Cappo Room", "Passage of the Dusky Souls VIP"), -- 🟡 VIP
	row("Cosmic Zone", "MoonnyOrb", "ONMO Room", "The Weightless Haven VIP"), -- 🟡 ทั้งคู่
	-- Cookie
	row("Cookie Zone", "OroOCookieTree", "Cookie Top Ore Room", "Two-Tone Garden VIP"), -- 🟡 ทั้งคู่
	row("Cookie Zone", "RedVelvetCookieTree", "Red Velvet Room", "Red Velvet Garden VIP"),
	row("Cookie Zone", "ChoccoMashCookie", "Choco Mash Cookie Room", "Mallow Choco Cookie Camp VIP"),
	row("Cookie Zone", "ChocChipTree", "ChocoChip Room", "Choco ChipChip Garden VIP"),
	row("Cookie Zone", "BlackCookieAndCream", "ReOry Room", "Oreo Cookies Garden VIP"), -- 🟡 ห้อง
	-- Bone
	row("Bone Zone", "SkullFlowerTrio", "Tri Flower Room", "Final Rest Room VIP"), -- 🟡 VIP
	row("Bone Zone", "GiantSkullTree", "Giant Bone Room", "Catacomb Core Room VIP"), -- 🟡 VIP
	row("Bone Zone", "Coffin", "Coffin Room", "Coffin Tree Sanctuary VIP"),
	row("Bone Zone", "GhostlightFlower", "Light Room", "Resting Soul Lounge Room VIP"), -- 🟡 VIP
	row("Bone Zone", "HandSkullFlower", "Last Hand Room", "Skele-Hand Throne VIP"),
	-- Beach
	row("Beach Zone", "ShellJa", "Shell Bungalow", "Deep Sleep Room VIP"), -- 🟡 VIP
	row("Beach Zone", "RubberRingTree", "Ring Tree Bungalow", "Green Chill VIP"), -- 🟡 VIP
	row("Beach Zone", "CrabPuYes", "Red Crab Room", "Oh King Crab VIP"),
	row("Beach Zone", "StarBoard", "Surf Bungalow", "Summer Surf and Chill VIP"), -- 🟡 ทั้งคู่
	row("Beach Zone", "CoconutTree", "Coconut Bungalow", "Coconut Oasis VIP"),
}

-- ดัชนีตอนโหลด: id = "<slug>.<tree>" (slug = ชื่อโซนตัด " Zone") · order = ลำดับในโซน
RoomDesignDefs.List = {}
RoomDesignDefs.ById = {}
RoomDesignDefs.ByZone = {}  -- [zone] = { design… } เรียงตาม order
RoomDesignDefs.ByModel = {} -- [ชื่อโมเดลในเพลส] = { design = id, vip = bool }

for _, d in ipairs(Rows) do
	local slug = d.zone:gsub(" Zone$", "")
	d.id = slug .. "." .. d.tree
	local z = RoomDesignDefs.ByZone[d.zone]
	if not z then
		z = {}
		RoomDesignDefs.ByZone[d.zone] = z
	end
	d.order = #z + 1
	if RoomDesignDefs.ById[d.id] then warn("[RoomDesignDefs] id ซ้ำ: " .. d.id) end
	RoomDesignDefs.ById[d.id] = d
	table.insert(z, d)
	table.insert(RoomDesignDefs.List, d)
	for _, pair in ipairs({ { d.models, false }, { d.vipModels, true } }) do
		for _, m in ipairs(pair[1]) do
			if RoomDesignDefs.ByModel[m] then warn("[RoomDesignDefs] ชื่อโมเดลซ้ำ: " .. m) end
			RoomDesignDefs.ByModel[m] = { design = d.id, vip = pair[2] }
		end
	end
end

return RoomDesignDefs
