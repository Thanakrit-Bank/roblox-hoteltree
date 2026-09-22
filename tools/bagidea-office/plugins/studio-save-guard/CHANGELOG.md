# CHANGELOG — 💾 Studio Save Guard

## 0.2.3 — 2026-09-22
- `scan-status` ไม่ค้างที่ `attach / 10%` ทั้งรอบอีกแล้ว: route `/scan-batch` เรียก `onProgress` กลับเข้า `lib/scanner.js` ทุก pass → step `walk` พร้อม `pass n/maxPasses`, `walked/total`, `passMs`, `elapsedMs` และเปอร์เซ็นต์ที่ขยับจริง (12→70) โดยห้ามถอยหลัง
- `scan-status` เพิ่มคีย์ `lastPasses` = ตารางเวลาต่อ pass ของรอบล่าสุด (อยู่ต่อหลังรอบจบ) ไว้ดูว่า pass ท้ายๆ ช้าลงไหมโดยไม่ต้องนั่งจับเวลาเอง · เทส J1–J7

## 0.2.1 — 2026-09-22
- `lib/logscan.js`: regex `noChanges` รับช่อง `[FLog::CreatorOutput]` ด้วย (Studio 0.739 พิมพ์ `No changes to the place detected. Did not save.` ลงช่องนี้) — รอบ `ssg_1790068941376` เคยรอจนหมดเวลา 35.9s แล้วตอบ `timeout` ทั้งที่ควรตอบ `no-changes` ทันที · เทส 16b-1 / 16b-2 / 32

## 0.2.0 — 2026-09-22
- เพิ่มแท็บ 🩺 Health Scan: ตรวจชื่อซ้ำ / ชิ้นที่ควร anchor แต่ไม่ anchor / สถานะการเซฟจริง แบบอ่านอย่างเดียว (คำสั่ง `scan`, `scan-status`, `scan-history`)

## 0.1.0 — 2026-09-21
- เซฟผ่านเมนู File ▸ Save to Roblox ด้วย UIA (ไม่ใช่ SendKeys) เฉพาะผู้ถือ studio-lease แล้วพิสูจน์จาก log ของ Studio เอง (คำสั่ง `save`, `status`, `history`, `capture`)
