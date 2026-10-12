# Hotel Room pivot-to-bbox-centre — code trace (read-only)

Repo: E:\Roblox-Project\roblox-hoteltree (no Studio, no staging/commits). Scope: PlotService.luau, RoomIconBuilder.luau, save/load path.

## Files touching room-model pivot / bounding box

- `src/ServerScriptService/Services/PlotService.luau` — room placement + door-direction lookup. Every `GetPivot`/`PivotTo`/`GetBoundingBox` call on a room model lives here.
- `src/ReplicatedStorage/Modules/RoomIconBuilder.luau` — icon camera framing. **Never calls GetPivot/PivotTo/PrimaryPart** — only `GetBoundingBox()`.
- No `PrimaryPart` is used on room models anywhere in either file (grep across live `src/` confirms `PrimaryPart` appears only in unrelated systems — plot base part, shop pedestal, craft stand).

## 1. Door-direction lookup — computeDoorAngle (PlotService.luau:78-104)

```
78: local function computeDoorAngle(template)
79:     local pivot = template:GetPivot()
80:     local modelCf, modelSize = template:GetBoundingBox()
...
89:             local doorCf = (door:IsA("BasePart") and door.CFrame)
                    or (door:IsA("Model") and door:GetPivot()) or nil
...
94:                 local _, ry = pivot:ToObjectSpace(doorCf):ToEulerAnglesYXZ()
95:                 local byFacing = math.floor((ry / (math.pi/2)) + 0.5) * (math.pi/2)
...
98:                 local dir = door:IsA("BasePart") and (door.Position - modelCf.Position)
                        or ((door:GetBoundingBox()).Position - modelCf.Position)
99:                 dir = Vector3.new(dir.X, 0, dir.Z)
100:                 if dir.Magnitude >= minReliableDist then
101:                     local dl = pivot:VectorToObjectSpace(dir.Unit)
102:                     local byPos = math.floor((math.atan2(dl.X, -dl.Z) / (math.pi/2)) + 0.5) * (math.pi/2)
```

This runs once per template (via getModelInfo, cached in modelInfoCache, PlotService.luau:114-121) on the RoomModels template, not per placed instance.

**Does centring the pivot help or hurt this lookup? Neither — it is a no-op for door detection, as long as the pivot's rotation is unchanged (per the question's premise):**
- byFacing comes from pivot:ToObjectSpace(doorCf):ToEulerAnglesYXZ(). ToObjectSpace = pivot:Inverse() * doorCf; moving pivot's position only changes the translation component of that result, never the rotation component that ToEulerAnglesYXZ() reads. Only a rotation change to the pivot would move byFacing.
- byPos's dir is computed from modelCf.Position (the bounding-box centre, from GetBoundingBox()), not from the pivot — already independent of pivot placement today.
- dl = pivot:VectorToObjectSpace(dir.Unit) — VectorToObjectSpace transforms a direction vector and ignores CFrame translation entirely (rotation only).
- Net: every quantity feeding computeDoorAngle's result depends only on the pivot's rotation, never its position. Moving the pivot to the bbox centre (rotation unchanged) leaves doorAngle bit-for-bit identical. It neither helps nor hurts — it's simply not read here.

## 2. Door-facing rotation of the placed room — buildRoomVisual (PlotService.luau:125-219)

```
165: local pivotForBase = visual:GetPivot()
166: if modelInfo.doorAngle then
...
191:     local rotationNeeded = modelInfo.doorAngle - targetAngle
192:     pivotForBase = pivotForBase * CFrame.Angles(0, rotationNeeded, 0)
193:     visual:PivotTo(pivotForBase)
194: end
...
197: -- comment: do not use GetBoundingBox here — models with tilted parts (cottoncandy_vip/macaron_vip) give a wrong bbox -> room floats/sinks
198: local lowestY = math.huge
199: for _, prt in ipairs(visual:GetDescendants()) do
        if prt:IsA("BasePart") then
            local pcf, psz = prt.CFrame, prt.Size
            ... -- walks all 8 corners of every BasePart in WORLD space to find the true lowest Y
213: local pivot0 = visual:GetPivot()
214: local bottomOffsetY = lowestY - pivot0.Position.Y
215: local targetBottomY = pad.Position.Y + pad.Size.Y/2
216: visual:PivotTo(CFrame.new(pad.Position.X, targetBottomY - bottomOffsetY, pad.Position.Z) * pivot0.Rotation)
217: visual.Parent = room
```

Line 192 rotates the model around its own current pivot point (pivotForBase * CFrame.Angles(...) — "rotate about the point the pivot is currently at", not about the model's centroid). Line 216 then forcibly re-places the model so that whichever point is currently the pivot ends up exactly at (pad.Position.X, computedY, pad.Position.Z).

**Vertical (Y): unaffected by the pivot move.** lowestY is measured from the true world corners of every part after rotation (a physical, pivot-independent quantity given a fixed rotation), and the algorithm always snaps that true lowest point to targetBottomY. This is exactly the self-correcting logic the comment on line 197 is defending — it already assumes pivot/bbox unreliability and works from real geometry. Centring the pivot does not change Y placement.

**Horizontal (X/Z): this DOES change.** Because line 216 always plants "the pivot" at the pad's exact X/Z centre, whichever point is chosen as the model's pivot is the point that ends up centred on the pad. Moving the pivot from wherever it is today (most likely the model's Studio-authored origin — not necessarily the footprint centre, especially for asymmetric models like the two-wing "ห้องพักธรรมดา-6" room called out in the comment on PlotService.luau:88) to the true bounding-box XZ centre will shift the room's footprint sideways on the pad by the XZ offset between the old pivot and the bbox centre (that offset is carried through the room's current world rotation — the rotation itself is unchanged per §1, only which material point is anchored to the pad centre changes). If a given model's authored pivot already happens to sit at its bbox XZ centre, there is no visible shift for that model; I cannot confirm from the .luau source alone which of StandardRoom1-7 already satisfy that — it needs an in-Studio pivot-vs-bounding-box comparison per model, which is outside this read-only, code-only pass.

## 3. RoomIconBuilder — icon camera framing (RoomIconBuilder.luau)

```
13: local function computeFrontDir(model)
14:     local cf, size = model:GetBoundingBox()
...
36:     local dp = door:IsA("BasePart") and door.Position or (door:GetBoundingBox()).Position
...
89:     local cf, size = clone:GetBoundingBox()
90:     local center = cf.Position
...
103:    camera.CFrame = CFrame.new(center + camDir * maxExtent * (distMult or 1.35), center)
```

No GetPivot, PivotTo, WorldPivot, or PrimaryPart anywhere in this file. Icon framing (RoomIconBuilder.Create, line 108-110, used for both inventory and roll UI) is built entirely from GetBoundingBox() — the camera centres on the bounding-box centre and the door-front direction (computeFrontDir) is likewise computed from bbox centre, never from pivot. **Moving the room model's pivot to the bbox centre has zero effect on RoomIconBuilder.** The icon already behaves as if the pivot were at the bbox centre.

## 4. Save / load path — what CFrame is stored, and does load call PivotTo?

Room placements are not stored as a CFrame at all.

```
570: profile.Plot.Slots[slotId] = { grade = gnum, tier = 1, modelId = modelId }
```
(roll-confirm flow, PlotService.luau:570 — the only fields saved per placed room are grade, tier, modelId.)

Every load / rebuild path re-derives the room's CFrame from scratch by calling buildRoomVisual(pad, slot) fresh, using the pad's live position and the room template's current pivot/bounding box at call time:

```
572:  buildRoomVisual(pad, profile.Plot.Slots[slotId])   -- immediately after placing a new room
1438: if slot and pad then buildRoomVisual(pad, slot) end   -- rebuildTreeForLevel: tree-level upgrade rebuild
1559: if slot and pad then buildRoomVisual(pad, slot) end   -- AssignPlot: fires on every player join/load
```

**So: will already-saved player placements shift on reload? YES.** Not because of a stale/mismatched stored CFrame (none is stored — grade/tier/modelId only), but because buildRoomVisual is a pure function of (pad position, current template pivot+geometry) that reruns on every load (AssignPlot, PlotService.luau:1559) and every tree-level rebuild (PlotService.luau:1438). The moment a StandardRoom template's pivot is moved to its bbox centre and the server restarts (or a player's plot is rebuilt), every already-placed room using that modelId will be rebuilt with the new pivot and will land at a different horizontal (X/Z) spot on its pad per the mechanism in §2 — even though nothing in the save data itself changed. This happens uniformly for old and new placements alike, since both go through the identical buildRoomVisual call.

## (a) StandardRoom1-7 (the 7 models stored by modelId)

Fully covered by §1/§2/§4 above. These are the exact models cloned from ReplicatedStorage.RoomModels (getModelInfo, PlotService.luau:114-122), driven entirely by profile.Plot.Slots[...].modelId. Door-direction lookup: unaffected (§1). Placement: Y unaffected, X/Z will shift on next rebuild/join unless a given model's current pivot already sits at its bbox XZ centre (§2, unverifiable from source alone — needs a live pivot-vs-bbox check per model, e.g. in Studio). Icon: unaffected (§3). Reload: yes, will shift (§4).

## (b) "Craft Room" models across 9 zones

**This does not exist as a separate room-model system in the live src/ tree** — verified by full-repo search (excluding .claude/worktrees/ and _Backup_Before_DropSystem_20260910/, which are stale copies, not live code):

- The 9 "zones" that do exist (src/ReplicatedStorage/Modules/MaterialDefs.luau: Beach, Bone, Cookie, Cosmic, Duck, Glass, Graden, Mushroom, Sweet Zone) are material-harvesting decoration, not hotel-room models — no Room/VIP hotel-room Models are defined there, and nothing there calls GetPivot/PivotTo/PrimaryPart/GetBoundingBox on a room.
- The literal string "Craft Room" only appears as a ProximityPrompt label (PlotService.luau:1406, cPrompt.ObjectText = "Craft Rooms") on the ordinary per-plot crafting table (CraftItemStand) — unrelated to room models.
- The actual crafting feature (CraftService.luau + RoomModelDefs/recipe defs) produces a room by calling RoomModelDefs.RandomId() (same 7-entry RoomModelDefs.List), then places it through the identical PlotService slot/pad pipeline as a rolled room — i.e. a "crafted" room is just a StandardRoom1-7 placement. It is covered by (a), not a separate case.
- Room templates only ever enter ReplicatedStorage.RoomModels via syncRoomModels() (PlotService.luau:1712-1738), which reads only Workspace."Hotel Room"."Standard Room" — no other Workspace folder (a hypothetical "Craft Room" subfolder) is scanned or synced. Anything not under that one folder never goes through computeDoorAngle/buildRoomVisual at all.

**Caveat:** office memory (blueprint gap-close, 2026-09-30) records finding live, on-disk-in-the-.rbxl "Craft Room" zone instances (Cookie/Graden/Glass, 10/10 Room+VIP each) during a Workspace duplicate-name audit of the live place file. That data lives inside place/HotelTree.rbxl (binary), not in any .luau source, so it is invisible to this static/text code search. Based on every code path found, if those live instances are static Workspace decoration outside Workspace."Hotel Room"."Standard Room", they are not touched by PlotService's pivot/door/placement code and not touched by RoomIconBuilder (which only reads ReplicatedStorage.RoomModels/MaterialModels/ShopModels) — a pivot edit to them would need a completely separate, currently-nonexistent code path to have any effect. This one point could not be fully closed without a live Studio look at place/HotelTree.rbxl; flagging it rather than guessing.

## Summary for Souta

| Question | Answer |
|---|---|
| Door-direction lookup (computeDoorAngle) affected by pivot to bbox-centre? | No — depends only on pivot rotation, never position. Neither helps nor hurts. |
| Room placement Y (vertical) affected? | No — self-corrected from real world geometry every rebuild. |
| Room placement X/Z (horizontal) affected? | Yes, potentially — the point centred on the pad changes from "old pivot" to "bbox centre"; exact per-model magnitude needs a live pivot-vs-bbox check (not in source). |
| RoomIconBuilder icon framing affected? | No — already uses GetBoundingBox() exclusively, never pivot. |
| Is a room CFrame stored in save data? | No — only grade/tier/modelId (PlotService.luau:570). |
| Does load call PivotTo from stored data? | No stored CFrame to restore from — but load (AssignPlot, PlotService.luau:1559) and tree-rebuild (PlotService.luau:1438) both call buildRoomVisual fresh, which re-derives placement from the template's current pivot every time. |
| Will already-saved placements shift on reload? | Yes — on the next buildRoomVisual call (player join or tree-level rebuild) for any slot using a re-pivoted modelId, per the X/Z mechanism above. Not a data-corruption risk (no stale CFrame), but a real visible-position change for existing players. |
| "Craft Room" 9-zone models — separate pivot risk? | Not found in src/ — crafted rooms are just StandardRoom1-7 via the same pipeline (case a). If the live place has separate static "Craft Room" zone instances outside Workspace."Hotel Room"."Standard Room", they are outside all pivot/door code found here; unconfirmed without a live Studio look at place/HotelTree.rbxl. |
