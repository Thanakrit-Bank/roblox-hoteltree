/**
 * แคป mockup แบบ headless ที่ viewport 560x720 + วัด scrollWidth จริง
 *   node "docs/mockup/shoot.js"
 * ต้องรันจากโฟลเดอร์โปรเจกต์ และใช้ playwright ที่ app/node_modules
 */
const path = require("path");
const { chromium } = require(path.join(
  "C:", "Users", "Administrator", "AppData", "Local", "BagIdeaOffice", "app", "node_modules", "playwright"
));

(async () => {
  const dir = __dirname;
  const url = "file:///" + path.join(dir, "health-scan.html").replace(/\\/g, "/");
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 560, height: 720 }, deviceScaleFactor: 1 });
  await page.goto(url, { waitUntil: "load" });
  await page.waitForFunction(() => window.__mock && window.__mock.anchor === 2030);

  const m = await page.evaluate(() => ({
    scrollWidth: document.documentElement.scrollWidth,
    clientWidth: document.documentElement.clientWidth,
    bodyScrollWidth: document.body.scrollWidth,
    scrollHeight: document.documentElement.scrollHeight,
    innerWidth: window.innerWidth,
    ...window.__mock,
  }));

  await page.screenshot({ path: path.join(dir, "health-scan.png") });

  // ภาพที่ 2: เลื่อนไปที่กลุ่ม anchor (2,030) ที่ viewport เดิม เพื่อให้เห็นกลุ่มหลักพัน
  await page.evaluate(() => document.getElementById("g-anc").scrollIntoView({ block: "start" }));
  await page.waitForTimeout(100);
  await page.screenshot({ path: path.join(dir, "health-scan-anchor.png") });

  // เช็กเพิ่ม: กด "แสดงเพิ่มอีก 200 รายการ" 1 ครั้ง แล้ววัดซ้ำ ว่ายังไม่ล้นและไม่ค้าง
  const t0 = Date.now();
  await page.click('#anc-list details:first-of-type .more button');
  await page.waitForTimeout(150);
  const after = await page.evaluate(() => ({
    scrollWidth: document.documentElement.scrollWidth,
    rows: document.querySelectorAll("#anc-list .p").length,
    nodes: document.querySelectorAll("*").length,
  }));
  after.clickMs = Date.now() - t0;

  await browser.close();
  console.log(JSON.stringify({ viewport: "560x720", initial: m, afterShowMore: after }, null, 2));
})();
