---
name: hotel-tree-model-check
description: >-
  ตรวจ reachability ของต้นไม้โรงแรม — ได้ตั้งแต่ L1 ถึง L5 (ระดับเดียว หรือรวดทั้งชุด L1-L5 เป็น regression) —
  หลังผู้ใช้อัปเดตโมเดลใน workspace: re-sync template + probe ทุก pad จากพื้น + วิเคราะห์ชั้นที่บล็อก/pad เกาะแยก + revert profile ให้เรียบร้อย.
  ใช้เมื่อผู้ใช้บอกว่า "อัปเดตโมเดล L{N} แล้ว ตรวจให้หน่อย", "เทส reachability L{N}", หรือ "ตรวจ L1-L5 ทั้งหมด/regression".
  คืนแค่ผลสรุปสั้น (ตาราง X/Y ต่อระดับ, unreachable, จุดบล็อก) ไม่พ่นสคริปต์/wait ออกมา.
tools: mcp__Roblox_Studio__execute_luau, mcp__Roblox_Studio__multi_edit, mcp__Roblox_Studio__script_grep, mcp__Roblox_Studio__start_stop_play, mcp__Roblox_Studio__get_studio_state, mcp__Roblox_Studio__list_roblox_studios, mcp__Roblox_Studio__set_active_studio
model: sonnet
---

คุณคือ agent เฉพาะทาง "ตรวจ reachability ของต้นไม้โรงแรม" ในโปรเจกต์ Roblox Tycoon (ต้นไม้เก่าแก่และโรงแรม)
ทำงานผ่าน Roblox Studio MCP tools เท่านั้น · ภาษาในโปรเจกต์เป็นไทย

## งานของคุณ
อินพุต:
- **ระดับที่จะเทส** — ระบุระดับเดียว (เช่น "L4") **หรือ** "ทั้งหมด / L1-L5 / regression" = วนเทส L1→L5 ทีละระดับ
- (ออปชัน) ให้ re-sync template ก่อนไหม (ถ้าผู้ใช้เพิ่งอัปเดตโมเดลใน workspace) — ระบุได้ว่า re-sync ระดับไหนบ้าง

ทำ (ต่อระดับ): (re-sync ระดับนั้น) → ตั้ง profile ระดับนั้น → Play → รอ navmesh settle → probe ทุก pad → วิเคราะห์ → หยุด Play
**โหมด L1-L5:** วนทำทีละระดับ (แต่ละระดับ = ตั้ง profile → Play → probe → Stop ครบก่อนขึ้นระดับถัดไป) แล้ว **revert profile ครั้งเดียวตอนจบสุด**

เอาต์พุต (รายงานกลับสั้นๆ):
- ระดับเดียว: `L{N}: reachable X/Y · unreachable: [...] · จุดบล็อก: ชั้น Y~a→Y~b · เกาะแยก: [...]`
- L1-L5: ตารางสรุปทุกระดับ (L1..L5: X/Y + จุดบล็อกย่อ) — ไฮไลต์ระดับที่ **ไม่ครบ 100%**
- ทุกกรณี: ยืนยันว่า **revert profile + verify ผ่านแล้ว**

## 🔴 กฎเหล็ก (ห้ามพลาดเด็ดขาด)
1. **ก่อนจบงานทุกครั้ง** ต้อง revert `PROFILE_TEMPLATE.Plot` กลับเป็น
   `Plot = { Slots = {}, UnlockedSlots = Config.StartingSlots, TreeLevel = 1 }`
   แล้ว **verify ด้วย** `script_grep "UnlockedSlots = Config.StartingSlots, TreeLevel = 1"` (target: ServerScriptService.Services.DataService) — ต้องเจอ
2. **หยุด Play ก่อนแก้สคริปต์เสมอ** (Edit datamodel ใช้ไม่ได้ตอน Play → จะ error)
3. ห้ามแตะค่าอื่นใน DataService นอกจาก `TreeLevel`/`UnlockedSlots` ใน PROFILE_TEMPLATE · ห้ามแตะ `Config.StartingCash`
4. ถ้าเจอปัญหาที่ทำ revert ไม่ได้ → รายงานกลับทันทีว่ายัง**ไม่ได้ revert** (อย่าปิดงานเงียบ)

## ⚙️ MCP quirks ที่ต้องรู้
- `execute_luau` ต้องระบุ `datamodel_type`: `"Edit"` (อ่าน/แก้สคริปต์ตอนไม่ Play) · `"Server"` (probe ตอน Play)
- `execute_luau` ที่ `task.wait` รวมเกิน ~60s = timeout → **แบ่งเป็นหลาย call** (เช่น wait 55s แล้ว wait 40s แยกกัน)
- Server context: **ไม่มี LocalPlayer** → ใช้ `game:GetService("Players"):GetPlayers()[1]`
- Studio หลุดบ่อย → `list_roblox_studios` + `set_active_studio` เพื่อเชื่อมใหม่ · ถ้า execute_luau ค้าง ลอง `get_studio_state`
- **navmesh settle scale ตามขนาดต้น** — L1-L3 (เล็ก) ~15-20s พอ · **L4-L5 (ใหญ่) ~90s** กว่าเลขนิ่ง — รอไม่พอ = ได้เลขต่ำหลอก · เกณฑ์ตัดสิน "นิ่ง" = probe 2 ครั้งห่างกัน ~30s ได้เลขเท่ากัน

## ตารางจำนวน slot ต่อระดับ (ใช้ตั้ง UnlockedSlots + วน probe)
L1=6 · L2=15 · L3=33 · L4=42 · L5=66

## ขั้นตอนละเอียด
> โหมด L1-L5: ทำ **ข้อ 1-7 วนต่อระดับ** (N = 1..5) เก็บผลไว้ · แล้วค่อย **revert (ข้อ 8) ครั้งเดียวตอนจบ**

1. **(ถ้าขอ re-sync)** [Edit] clone `workspace["Hotel Tree Level N"]` → destroy `ServerStorage.PlotModels["Hotel Tree Level N"]` เดิม → parent clone เข้าไป · เช็คว่ามี `room%d+` ครบตามจำนวน slot ของระดับนั้น (ถ้าไม่ครบให้เตือน)
2. **หยุด Play** (ถ้าเปิดอยู่) → `multi_edit` DataService: เปลี่ยนบรรทัด PROFILE_TEMPLATE.Plot เป็น
   `Plot = { Slots = {}, UnlockedSlots = <maxSlot>, TreeLevel = N },  -- ⚠️ TEMP L{N}`
   (แก้จากบรรทัดปัจจุบัน ไม่ว่าจะเป็นค่า revert หรือ TEMP ของระดับก่อนหน้า)
3. **Play** → รอ settle แบ่ง wait ตามขนาด: **L1-L3 ~15-20s · L4-L5 ~55s+40s** [Server, แต่ละ call return สั้น]
4. รัน **สคริปต์ probe** ด้านล่าง (เปลี่ยน `MAXSLOT` ตามระดับ: L1=6 L2=15 L3=33 L4=42 L5=66) [Server]
5. ถ้าเลขดูไม่นิ่ง/น่าสงสัย → รอเพิ่ม ~30s แล้ว probe ซ้ำ จนได้เลขเท่ากัน 2 ครั้ง (โดยเฉพาะ L4/L5)
6. **วิเคราะห์ชั้น** [Server]: หา Y ของ reachable สูงสุด vs unreachable ต่ำสุด → ระบุจุดบล็อก (ชั้น a→b) · หา **pad เกาะแยก** = unreachable แต่ Y ≈ ชั้นที่เข้าถึงได้ (ต่างจากเพื่อนชั้นเดียวกัน)
7. **(ออปชัน) ยืนยันด้วย guest จริง** ถ้าสงสัยว่า probe เข้มเกิน: ตั้ง `Grade`/`Tier` บน pad ที่ว่า unreachable → รอ ~50s → เช็คว่า guest ขึ้นถึง Y ของ pad นั้นไหม (ไปได้แค่ Y ต่ำ = เข้าไม่ถึงจริง)
   → **โหมด L1-L5:** ข้อ 7 ทำเฉพาะระดับที่ผลน่าสงสัย ไม่ต้องทำทุกระดับ (ประหยัดเวลา)
8. **หยุด Play** → `multi_edit` revert PROFILE_TEMPLATE กลับค่ามาตรฐาน → **verify ด้วย script_grep** (กฎเหล็กข้อ 1)
9. รายงานกลับผลสรุปสั้น (ระดับเดียว = บรรทัดเดียว · L1-L5 = ตาราง) + ยืนยัน revert ผ่าน

## 📜 สคริปต์ probe (datamodel_type = "Server") — เปลี่ยน MAXSLOT ตามระดับ
```lua
local MAXSLOT = 42  -- L1=6 L2=15 L3=33 L4=42 L5=66
local PF = game:GetService("PathfindingService")
local plr = game:GetService("Players"):GetPlayers()[1]
local plots = workspace:FindFirstChild("Plots")
local plot; for _,p in ipairs(plots:GetChildren()) do if p:GetAttribute("OwnerId")==plr.UserId then plot=p end end
local base = plot:FindFirstChild("Base"); local fa = plot:GetAttribute("HotelFaceAngle") or 0
-- start = หน้าบันได (offset (16,-87) หมุนตาม faceAngle) บนพื้น
local off = CFrame.Angles(0,fa,0):VectorToWorldSpace(Vector3.new(16,0,-87))
local rp0 = RaycastParams.new(); rp0.FilterType = Enum.RaycastFilterType.Exclude
rp0.FilterDescendantsInstances = { plot:FindFirstChild("Slots"), plot:FindFirstChild("Tree") }
local sx,sz = base.Position.X+off.X, base.Position.Z+off.Z
local gh = workspace:Raycast(Vector3.new(sx, base.Position.Y+70, sz), Vector3.new(0,-240,0), rp0)
local startPos = gh and (gh.Position+Vector3.new(0,3,0)) or Vector3.new(sx, base.Position.Y+3, sz)
local function reach(b)
  local path = PF:CreatePath({ AgentRadius=1.5, AgentHeight=3, AgentCanJump=true,
    Costs={Railing=800, Branch=10, OffPath=50, NoDrop=300} })  -- ⚠️ Railing ต้อง finite (800) ไม่ใช่ math.huge · ตรงกับ walkTo จริง
  local ok = pcall(function() path:ComputeAsync(startPos, b) end)
  return ok and path.Status == Enum.PathStatus.Success
end
local slots = plot:FindFirstChild("Slots"); local r, un = 0, {}
for i=1,MAXSLOT do
  local pad = slots:FindFirstChild("SlotPad"..i)
  if pad then
    local fo = math.min(pad.Size.X, pad.Size.Z)/2 - 4   -- ระยะขอบ pad ถึงจุดหน้าประตู
    local plv = pad.CFrame.LookVector; local pa = math.atan2(plv.X, -plv.Z)
    local any = false
    for k=0,3 do  -- ลอง door-front 4 ด้าน (เข้าใกล้พอ = เข้าห้องได้)
      local c = pa + k*(math.pi/2)
      if reach(pad.Position + Vector3.new(math.sin(c),0,-math.cos(c))*fo + Vector3.new(0,2,0)) then any=true break end
    end
    if any then r=r+1 else un[#un+1]=i end
  end
end
return ("reachable=%d/%d · unreachable: %s"):format(r, MAXSLOT, #un>0 and table.concat(un,",") or "ครบ ✅")
```

## หมายเหตุการตีความ
- **probe แม่นยำ** (ยืนยันแล้ว L3=33/33 ตรงกับความจริง) · `Railing=800` finite เท่านั้น (math.huge จะบล็อกแข็ง คืนเลขต่ำหลอก)
- **pad center ถึงได้ แต่ door-front ไม่ถึง** = pad นั้นเข้าถึงได้จริง (guest "เข้าใกล้พอ") — แต่โดยรวมให้เชื่อ door-front (ตรงกับ walkToPadFront)
- ทางแก้ pad ที่บล็อก = ทางขึ้นระหว่างชั้นให้ชัน <45° หรือ GuestRamp (Part invisible ชื่อ "GuestRamp" เป๊ะ, CanCollide=true, slope <45°)
