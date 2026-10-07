# State Sync reconcile — card tokens (2026-10-07)

ไฟล์นี้คือ **reconcile เท่านั้น ไม่มีการเปลี่ยนโค้ด** — โค้ดของทุก unit ข้างล่างถูก export + commit + push ไปแล้วใน commit เดิมที่ระบุแค่เวอร์ชันเพลส
โทเค็น (card id / dl-id) ถูกเติมย้อนหลังที่นี่ เพราะ commit ก่อน 7 ต.ค. 2026 ไม่ได้ใส่ card id ทำให้ State Sync Board จับขั้น "Committed (hoteltree)" ไม่ได้
กฎใหม่ใน OFFICE.md ตั้งแต่ 7 ต.ค. 2026: ทุก save/publish note และ commit message ต้องมี card id หรือ dl-id

ตรวจ hash ด้วย `git log -1 --format="%h %cs %s"` และ ledger row ด้วย ship-board `history` เมื่อ 2026-10-07 — ตรงทุกแถว

| unit (token) | เพลส | commit ที่มีโค้ดอยู่แล้ว | ledger row (ship-board) | งาน |
|---|---|---|---|---|
| wmumytm3p4 | v3514 | 76e9520 (2026-09-30) sync: export live scripts after StandardRoom rename + migration v2 + zone Part A/B (place v3514) | sb_1790703950236_89lkf | StandardRoom rename + migration v2 |
| wmuorns326 | v3600 | 3c789ac (2026-10-01) sync: export live scripts after HotelRoom 1 Oct 2026 work (place v3600) | sb_1790812841217_qw8f3 | HotelRoom pass 2 (Door/Garden/Mushroom) |
| wmuphc38qf | v3603 | a50af5c (2026-10-01) sync: export HotbarController after room displayName in hotbar (place v3603) | sb_1790856188886_doevk | HotbarController room displayName |
| wmupio1vfh | v3604 | 4e05e54 (2026-10-01) feat(tools): room tool name shows displayName (grade) (place v3604) | sb_1790858247024_sej40 | ToolService tool name displayName |
| wmupp0jcd10 | v3610 | c25cb95 (2026-10-01) feat(grades): cut SSS, 8 grades F..SS with profile migration v3 (place v3610) | sb_1790868970558_1a39h | grade8 rename F..SS |
| wmuq3vehi1y | v3661 | 7709d72 (2026-10-03) fix(shop): x0 - server re-sends a rate-limited ShopSync once after 1 s (place v3661) | sb_1790966644592_7y25k | Seam-B + x0 |
| wmuwfzhsq1 | v3741 | 0d6090d + 662c471 + c985551 (2026-10-06) export Blueprint craft M3-M9 / CraftBook client pull / 11c + Garden MaxActivationDistance + load test | sb_1791276973834_m9z0s | CEO order 1 (6 ต.ค.) publish as-is |
| dl-026 | v3287 → v3340 | 192e1b5 (2026-09-27) feat(hud): gathering-yard warp button + CollisionFidelity=Box on 3 drop unions — ส่วน Box ×9 sweet zone เป็นการแก้ instance ในเพลส ไม่มีสคริปต์ | sb_1790499748803_b0l0b (v3287), sb_1790542299838_hp5vs (v3340) | Box ×9 sweet zone |
