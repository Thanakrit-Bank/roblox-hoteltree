# หลักฐานการวัด mockup — Health Scan

2026-09-22 · Oribe Souta · การ์ด `wmubptpa0t` (M0)

## สรุป

| สิ่งที่วัด | ค่าที่วัดได้ | เกณฑ์ | ผล |
|---|---|---|---|
| `document.documentElement.scrollWidth` | **560** | ≤ 560 | ✅ ผ่าน |
| `document.documentElement.clientWidth` | 560 | — | ไม่มี horizontal scroll (scrollWidth = clientWidth พอดี) |
| `document.body.scrollWidth` | 560 | ≤ 560 | ✅ ผ่าน |
| `scrollWidth` หลังกด "แสดงเพิ่มอีก 200 รายการ" | **560** | ≤ 560 | ✅ ยังไม่ล้นหลังเติมแถว |
| จำนวนรายการกลุ่ม anchor | 2,030 | = 2,030 | ✅ ตามข้อมูลจริง |
| จำนวนรายการกลุ่มชื่อซ้ำ | 26 (Dummy 14) | ≥ 14 Dummy | ✅ |
| เวลาสร้าง 2,056 รายการใน memory | 9.7 ms | ไม่ค้าง | ✅ |
| DOM node ตอนเปิดหน้ามาครั้งแรก | **341** node (จากข้อมูล 2,056 รายการ) | ไม่ render ทั้งหมด | ✅ |
| DOM node หลังกด "แสดงเพิ่ม" 1 ครั้ง | 941 node · 250 แถว | — | ✅ |
| เวลาที่ใช้ตอนกด "แสดงเพิ่ม" (click → DOM พร้อม) | 229 ms (รวม 150 ms ที่สคริปต์รอเอง ⇒ งานจริง < 80 ms) | ไม่ค้าง | ✅ |
| `scrollHeight` ของทั้งหน้า | 2,786 px | — | เลื่อนแนวตั้งอย่างเดียว ตามที่ออกแบบ |

**สำคัญ:** ไฟล์ mockup **ไม่ได้ใส่ `overflow-x:hidden`** โดยตั้งใจ (มีคอมเมนต์กำกับไว้ใน CSS)
ถ้าใส่ ค่า `scrollWidth` จะถูกบีบให้เท่ากับ viewport เสมอ → การวัดจะไม่พิสูจน์อะไรเลย
ค่า 560 ข้างบนจึงเป็นค่าที่ layout ไม่ล้นจริง ไม่ใช่ค่าที่ถูกซ่อน

## คำสั่งที่ใช้วัด

รันจากโฟลเดอร์โปรเจกต์ (ใช้ playwright/chromium ที่ติดตั้งไว้แล้วที่ `app/node_modules`):

```bash
cd "C:/Users/Administrator/AppData/Local/BagIdeaOffice/app/workspace/projects/Studio Build Health Panel _ต่อยอด Save Guard_"
node docs/mockup/shoot.js
```

หัวใจของสคริปต์ ([`shoot.js`](shoot.js)):

```js
const page = await browser.newPage({ viewport: { width: 560, height: 720 }, deviceScaleFactor: 1 });
await page.goto("file:///…/docs/mockup/health-scan.html", { waitUntil: "load" });
await page.waitForFunction(() => window.__mock && window.__mock.anchor === 2030);

const m = await page.evaluate(() => ({
  scrollWidth: document.documentElement.scrollWidth,
  clientWidth: document.documentElement.clientWidth,
  bodyScrollWidth: document.body.scrollWidth,
  scrollHeight: document.documentElement.scrollHeight,
  innerWidth: window.innerWidth,
  ...window.__mock,
}));

await page.screenshot({ path: "docs/mockup/health-scan.png" });     // viewport 560×720
```

## ผลดิบที่สคริปต์พิมพ์ออกมา (รอบที่ใช้ทำภาพในโฟลเดอร์นี้)

```json
{
  "viewport": "560x720",
  "initial": {
    "scrollWidth": 560,
    "clientWidth": 560,
    "bodyScrollWidth": 560,
    "scrollHeight": 2786,
    "innerWidth": 560,
    "anchor": 2030,
    "dup": 26,
    "buildMs": 9.7,
    "nodes": 341
  },
  "afterShowMore": {
    "scrollWidth": 560,
    "rows": 250,
    "nodes": 941,
    "clickMs": 229
  }
}
```

## ภาพที่แคปได้

| ไฟล์ | คืออะไร |
|---|---|
| `health-scan.png` | viewport 560×720 จากบนสุด — แท็บ, ปุ่มเดียว, แถวสถานะกำลังสแกน, กลุ่ม (a) ชื่อซ้ำ |
| `health-scan-anchor.png` | viewport 560×720 เลื่อนมาที่กลุ่ม (b) badge `2,030` + model `Workspace.Hotel_Floor2` (612) กางอยู่ 50 แถวแรก |

## ข้อสังเกตจากการวัด

1. **2,030 รายการไม่ค้างเพราะไม่เคยถูก render พร้อมกัน** — 341 node ตอนเปิดหน้า มาจาก
   8 แถว model + 50 แถวแรกของ model แรก + 26 แถวของกลุ่มชื่อซ้ำ ข้อมูลที่เหลืออยู่ใน array เฉยๆ
   กติกา group-by-model → 50 แรก → เติมทีละ 200 (ในข้อ 3.2 ของ `panel-design.md`) ได้ผลตามที่ออกแบบ
2. **การย่อ path กันล้นแนวนอนได้จริง** — path ที่ยาวเกิน 46 ตัวอักษรถูกตัดกลางเป็น
   `Workspace.….Cabinet.Mattress_0` และแถวใช้ `flex + min-width:0 + ellipsis` ⇒ `scrollWidth` ไม่ขยับจาก 560
   แม้ path เต็มจะยาว 60+ ตัวอักษร (path เต็มยังอยู่ใน `title=` และในปุ่ม `⧉`)
3. **`clickMs` 229 ms** รวมเวลา `waitForTimeout(150)` ที่สคริปต์รอเอง ⇒ งานจริงของเบราว์เซอร์ < 80 ms
   ต่อการเติม 200 แถว — ต่อให้กดรัวจนครบ 612 แถวก็ยังไม่รู้สึกหน่วง
4. ตัวเลขทุกตัวใน mockup มาจาก PRNG ที่ seed ตายตัว (`seed = 20260922`) ⇒ รันซ้ำได้ภาพเดิมทุกครั้ง
   ยกเว้น `buildMs` ที่แกว่งตามเครื่อง (วัดได้ 9.7 ms และ 18.4 ms ในสองรอบ)

## ขอบเขตที่ยังไม่ได้พิสูจน์

- ยังไม่ได้ทดสอบใน webview จริงของ panel (รัน chromium headless ล้วน) — ฟอนต์ไทยและความสูงแถวอาจต่างเล็กน้อย → ตรวจซ้ำตอน M2
- ยังไม่ได้ทดสอบ `navigator.clipboard` ใน headless (ไม่มีสิทธิ์ clipboard) — โค้ดมี fallback `execCommand` ไว้แล้ว ต้องพิสูจน์ตอน M2
- ไม่ได้แตะ Studio, ไม่ได้สแกนของจริง — ข้อมูลทั้งหมดในหน้านี้คือ mock
