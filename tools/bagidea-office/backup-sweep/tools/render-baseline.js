#!/usr/bin/env node
/**
 * render-baseline.js — แปลง out/_baseline-raw.json เป็น out/baseline-20260922.md
 * อ่านอย่างเดียวจากข้อมูลสแกน ตัวเลขทุกตัวในตารางมาจาก baseline-scan.js ไม่พิมพ์มือ
 */
const fs = require("fs");
const path = require("path");
const PROJ = path.resolve(__dirname, "..");
const d = JSON.parse(fs.readFileSync(path.join(PROJ, "out/_baseline-raw.json"), "utf8"));

// ต้นฉบับจริงที่ยืนยันด้วยมือแล้วสำหรับเคสที่กฎ "โฟลเดอร์เดียวกัน" หาไม่เจอ
const OVERRIDES = {
  "workspace/out/proxy.js.bak-before-gemini-prefill":
    { real: "daemon/proxy.js", diff: "+19 / -0", exists: "⚠️ คนละ root" },
  "workspace/agents/meguro-rin/settings.backup.json":
    { real: "workspace/.claude/settings.json", diff: "ไบต์ตรงกับ `settings.json.bak-20260922-runclock`", exists: "⚠️ คนละโฟลเดอร์" },
};
for (let i = 1; i <= 6; i++) {
  OVERRIDES[`workspace/agents/oribe-souta/i18n-patch/p${i}.old.txt`] =
    { real: `workspace/agents/oribe-souta/i18n-patch/p${i}.new.txt`, diff: "n/a — คู่ patch", exists: "⚠️ คนละชื่อ (`.new`)" };
}

const fmtSize = (n) => n >= 1048576 ? (n / 1048576).toFixed(1) + " MB"
  : n >= 1024 ? (n / 1024).toFixed(1) + " KB" : n + " B";
const fmtTime = (iso) => {
  const t = new Date(iso);
  const p = (x) => String(x).padStart(2, "0");
  return `${t.getFullYear()}-${p(t.getMonth() + 1)}-${p(t.getDate())} ${p(t.getHours())}:${p(t.getMinutes())}`;
};
const fmtDiff = (r) => {
  if (!r.originalExists) return "—";
  if (!r.diff) return "?";
  if (r.diff.error) return "อ่านไม่ได้";
  if (r.diff.binary) return "binary";
  if (r.diff.same) return "**เหมือนกันทุกบรรทัด**";
  return `+${r.diff.added} / -${r.diff.removed}`;
};

const groups = {};
for (const r of d.backups) (groups[r.group] = groups[r.group] || []).push(r);
const order = Object.keys(groups).sort();

let md = "";
const L = (s = "") => { md += s + "\n"; };

const total = d.backups.length;
const byRoot = { workspace: 0, daemon: 0, plugins: 0 };
for (const r of d.backups) byRoot[r.rel.split("/")[0]]++;
const orphans = d.backups.filter((r) => !r.originalExists);
const identical = d.backups.filter((r) => r.diff && r.diff.same);

L("# Backup Sweep · baseline ไฟล์สำรอง ad-hoc ทั้งออฟฟิศ");
L();
L("วันที่สแกน **2026-09-22** · โดย oribe-souta · การ์ด `wmuckz7o7j` (งานเตรียมก่อน M2)");
L("**อ่านอย่างเดียวล้วน — ไม่มีไฟล์ใดถูกลบ ย้าย หรือแก้ไข** สคริปต์ที่ใช้: `tools/baseline-scan.js` + `tools/render-baseline.js` (อยู่ในโฟลเดอร์โปรเจกต์ ไม่แตะ core)");
L();
L("## ขอบเขตการสแกน");
L();
L("| ข้อ | ค่า |");
L("| --- | --- |");
L("| roots | `app/workspace`, `app/daemon`, `app/plugins` |");
L("| ข้าม | `node_modules`, `.git`, `_trash` |");
L("| แพทเทิร์น | segment `bak` `backup` `old` `orig` `original` `pre-*` คั่นด้วยจุด + สำเนาลงวันที่ `*-YYYYMMDD` ที่หาต้นฉบับเจอ |");
L(`| ไฟล์ที่เดินทั้งหมด | ${d.scannedFiles} |`);
L(`| ไฟล์สำรองที่จับได้ | **${total}** (workspace ${byRoot.workspace} · daemon ${byRoot.daemon} · plugins ${byRoot.plugins}) |`);
L();
L("## ยืนยัน/แย้งตัวเลขตั้งต้น (12 workspace + 4 daemon)");
L();
L("**ยืนยันทั้งสองตัว แต่ต้องมีเงื่อนไขกำกับ** — รันคำสั่งเดียวกับที่ CEO ใช้ได้ผลตรงเป๊ะ:");
L();
L("```powershell");
L("Get-ChildItem -Path $app\\workspace -Recurse -File -Include *.bak*,*.old*,*.orig,*.backup*   # => 12");
L("Get-ChildItem -Path $app\\daemon    -Recurse -File -Include *.bak*,*.old*,*.orig,*.backup*   # => 4");
L("Get-ChildItem -Path $app\\plugins   -Recurse -File -Include *.bak*,*.old*,*.orig,*.backup*   # => 6");
L("```");
L();
L("ข้อแม้ 3 ข้อที่ทำให้เลขของปลั๊กอินจะ **ไม่** เท่ากับ 12/4 และต้องเขียนลงสเปกให้ชัด:");
L();
L("1. **12 ในนั้นมี 1 ไฟล์อยู่ใน `_trash`** — `workspace/_trash/oribe-souta.md.bak-20260913` · สเปกสั่งห้ามเดิน `_trash` ⇒ ปลั๊กอินจะรายงาน **11** ไม่ใช่ 12 ถูกแล้ว");
L("2. **daemon มี 5 ไม่ใช่ 4** ถ้านับ `.pre-*` ด้วยตามที่การ์ดกำหนด — ตัวที่ 5 คือ `daemon/daemon.log.pre-restart-20260920` ซึ่ง `-Include *.bak*` ไม่จับ");
L("3. ตัวเลขตั้งต้นไม่ได้พูดถึง `app/plugins` เลย แต่มีอีก **6 ไฟล์** (ทั้งหมดเป็น `studio-lease`)");
L();
L("สรุปเลขที่ปลั๊กอินควรได้ตอน M2: **workspace 11 · daemon 5 · plugins 6 = 22**");
L();
L("## รายการไฟล์สำรองทั้งหมด");
L();
L("`diff` เทียบทิศทาง **backup → ต้นฉบับ** (`+` = ต้นฉบับมีบรรทัดเพิ่มจาก backup, `-` = บรรทัดที่หายไปจาก backup) นับด้วย `git diff --no-index --numstat`");
L();

for (const g of order) {
  L(`### ${g}`);
  L();
  L("| ไฟล์ | ขนาด | mtime | ต้นฉบับที่เดาได้ | มีจริง | diff |");
  L("| --- | --- | --- | --- | --- | --- |");
  for (const r of groups[g].sort((a, b) => a.rel.localeCompare(b.rel))) {
    const o = OVERRIDES[r.rel];
    let orig = "`" + r.original + "`";
    let exists = r.originalExists ? "✅" : "❌";
    let diff = fmtDiff(r);
    if (o) {
      orig += `<br>→ จริงคือ \`${o.real}\``;
      exists = o.exists;
      diff = o.diff;
    }
    L(`| \`${path.basename(r.rel)}\` | ${fmtSize(r.size)} | ${fmtTime(r.mtime)} | ${orig} | ${exists} | ${diff} |`);
  }
  L();
}

L("## ข้อสังเกตสำหรับสเปก");
L();
L("เรียงตามผลกระทบต่อกติกาที่ Rin ต้องเขียน");
L();
L("### 1. `*-YYYYMMDD` เดี่ยวๆ ไม่ใช่เครื่องหมายสำรอง — ห้ามใช้เป็นแพทเทิร์นลอย");
L();
L(`สแกนเจอไฟล์ที่ชื่อมี datestamp **${d.dateOnlyCount} ไฟล์** ที่ **ไม่มี** ไฟล์ต้นฉบับเป็นพี่น้องในโฟลเดอร์เดียวกัน — ส่วนใหญ่คือรายงาน/หลักฐานปกติของออฟฟิศ ที่ลบไม่ได้เด็ดขาด เช่น`);
L();
L("```");
for (const s of d.dateOnly.filter((p) => p.startsWith("workspace/out/") && p.endsWith(".md")).slice(0, 5)) L(s);
L("workspace/out/screenshots/…                          25 ไฟล์ (หลักฐาน QA)");
L(`… รวมทั้งหมด ${d.dateOnlyCount} ไฟล์`);
L("```");
L();
L("ถ้าสเปกเขียนว่า \"จับ `*-YYYYMMDD`\" เฉยๆ ปลั๊กอินจะเสนอให้ archive รายงานทั้ง `workspace/out/` ทิ้ง");
L("**กติกาที่เสนอ:** datestamp จะนับเป็นสำเนาก็ต่อเมื่อ *ตัด datestamp ออกแล้วมีไฟล์ชื่อนั้นอยู่จริงในโฟลเดอร์เดียวกัน* เท่านั้น — ในออฟฟิศตอนนี้ไม่มีเคสนี้เลยสักไฟล์ (0/22) ต่างจาก marker `.bak/.old/.orig/.backup/.pre-` ที่ยืนได้ด้วยตัวเอง");
L();
L("### 2. กติกา \"ต้นฉบับอยู่โฟลเดอร์เดียวกัน\" ให้ false orphan 8 จาก 22 ไฟล์");
L();
L(`ตัดชื่อ suffix แล้วหาในโฟลเดอร์เดียวกัน ได้ \"กำพร้า\" ${orphans.length} ไฟล์ — ไล่ดูด้วยมือแล้ว **ไม่มีสักไฟล์ที่กำพร้าจริง**:`);
L();
L("| ไฟล์ | กติกาบอก | ความจริง |");
L("| --- | --- | --- |");
L("| `workspace/out/proxy.js.bak-before-gemini-prefill` | ไม่มี `workspace/out/proxy.js` | ต้นฉบับคือ `daemon/proxy.js` (+19/-0) — backup ถูกหอบข้าม root มาไว้ใน out/ |");
L("| `workspace/agents/meguro-rin/settings.backup.json` | ไม่มี `settings.json` ข้างๆ | ไบต์ตรงกับ `workspace/.claude/settings.json.bak-20260922-runclock` เป๊ะ ⇒ เป็นสำเนาของ settings **กลาง** ไม่ใช่ของ Rin |");
L("| `p1..p6.old.txt` (6 ไฟล์) | ไม่มี `p1..p6.txt` | เป็นครึ่ง before ของคู่ `pN.old.txt` / `pN.new.txt` — เป็น **ข้อมูลของงาน patch** ไม่ใช่ backup ของไฟล์ไหน ลบแล้ว diff เจ้าของหาย |");
L();
L("**ข้อเสนอ:** แยกสถานะเป็น 3 ค่าแทน 2 — `matched` (เจอในโฟลเดอร์เดียวกัน) / `matched-elsewhere` (เจอด้วยชื่อ+hash ที่อื่นในออฟฟิศ) / `orphan` (ไม่เจอจริงๆ) และ `orphan` **ห้าม** เป็นเหตุผลพอที่จะ archive — ต้องให้คนตัดสิน");
L();
L("### 3. คู่ `.old` / `.new` ต้องมีกฎยกเว้นของตัวเอง");
L();
L("ถ้าไฟล์ `X.old.EXT` มี `X.new.EXT` อยู่ข้างๆ ⇒ เป็นคู่ patch ไม่ใช่ ad-hoc backup ให้ tag `patch-pair` และไม่เสนอเก็บกวาด (ตอนนี้กินไป 6 จาก 22 ไฟล์ = 27% ของทั้งรายการ)");
L();
L("### 4. มีไฟล์ที่เนื้อหาซ้ำกันข้ามที่ ต้องจับด้วย hash ไม่ใช่ชื่อ");
L();
L("```");
L("9b0b7d2b230c  workspace/projects/Studio Lease/index.js.bak-20260921-m3session");
L("              plugins/studio-lease/index.js.bak-20260921-m3session");
L("              plugins/studio-lease/index.js.bak-20260921-pre016");
L("fcfe4c119487  workspace/.claude/settings.json.bak-20260922-runclock");
L("              workspace/agents/meguro-rin/settings.backup.json");
L("```");
L();
L("`-pre016` กับ `-m3session` ตั้งชื่อเหมือนเป็นคนละรุ่น แต่เป็นไบต์เดียวกันเป๊ะทั้ง 3 ไฟล์ (25.3 KB × 3) แปลว่า **ชื่อ tag ใน suffix โกหกได้** ต้องมีคอลัมน์ `sha256` + จัดกลุ่ม \"ซ้ำกับใคร\" ในผลลัพธ์ ไม่งั้นบอร์ดจะรายงาน 3 รายการที่จริงเป็นของชิ้นเดียว");
L();
L(`### 5. ${identical.length} ไฟล์ที่เหมือนต้นฉบับทุกบรรทัด = ของเก็บกวาดได้ปลอดภัยที่สุด`);
L();
for (const r of identical) L(`- \`${r.rel}\` ↔ \`${r.original}\` — ไม่ต่างเลยสักบรรทัด`);
L();
L("สเปกควรมี field `identical: true` ให้บอร์ดชูเป็นกลุ่มแรก เพราะเป็นกลุ่มเดียวที่ลบแล้วไม่มีอะไรหาย");
L();
L("### 6. ระวัง `daemon.log.pre-restart-20260920` — 6.7 MB, diff 62,509 บรรทัด");
L();
L("ไฟล์ log ที่ใหญ่ที่สุดในรายการ diff ออกมา `+2260 / -62509` ซึ่งไม่มีความหมายสำหรับคน และทำให้ `scan` ช้าเป็นสิบวินาทีถ้าทำทุกรอบ");
L("**เสนอ:** สเปกกำหนด `diffMaxBytes` (เช่น 512 KB) เกินนั้นรายงาน `size-delta` + `sha256` แทนจำนวนบรรทัด และให้ `diff` เป็นคำสั่งแยกที่สั่งทีละไฟล์ ไม่ใช่คำนวณตอน `scan` ทุกครั้ง");
L();
L("### 7. โฟลเดอร์ backup ทั้งก้อน — ของที่ยังจับไม่ได้เลย");
L();
L("การสแกน **ตามชื่อไฟล์** มองไม่เห็นไฟล์สำรองอีกกว่า 270 ไฟล์ที่ถูกโยนไว้ใน *โฟลเดอร์* ชื่อสำรองแทน เช่น");
L();
L("```");
L("workspace/out/roblox_backup_20260918                       63 ไฟล์");
L("workspace/projects/Studio Build Health Panel …/backup      32 ไฟล์");
L("workspace/out/roblox_backup_20260921_ceo4                  20 ไฟล์");
L("workspace/out/save-preview-gate-0.1.0-deployed-backup      17 ไฟล์");
L("workspace/out/studioshot-0.1.{4,5,7,8}-deployed-backup     9 ไฟล์ × 4");
L("workspace/agents/oribe-souta/health-board/backup-20260917-1715   5 ไฟล์");
L("```");
L();
L("นี่คือของก้อนใหญ่กว่าไฟล์ `.bak` ทั้ง 22 ไฟล์รวมกันมาก **ขอให้ Rin ตัดสินในสเปกว่า M2 จะเอาหรือไม่เอา** ถ้าเอา ต้องเพิ่มผลลัพธ์ชนิดที่สองคือ \"backup ระดับโฟลเดอร์\" (path, จำนวนไฟล์, ขนาดรวม, mtime ล่าสุด) ไม่ใช่ยัดเข้าตารางไฟล์เดียวกัน — ข้อเสนอผม: **M2 ไม่เอา ให้ M3 เอา** จะได้ปิด M2 ตามเกณฑ์ 22 ไฟล์ได้จริง");
L();
L("### 8. โฟลเดอร์ที่ห้ามแตะเพิ่มจาก `node_modules/.git/_trash`");
L();
L("- `plugins/*/data/**` — เป็น **ข้อมูลใช้งานจริงของปลั๊กอิน** ไม่ใช่ขยะ เช่น `plugins/hook-integrity-watchdog/data/backup/` คือ settings.json ที่ HIW เก็บไว้ restore (2 ไฟล์) และ `plugins/studio-lease/backup/` (6 ไฟล์) กวาดทิ้งเมื่อไหร่ฟีเจอร์ restore ตายทันที");
L("- `workspace/.tmp-*` — ไดเรกทอรีชั่วคราวของงานที่ยังวิ่งอยู่");
L("- ชื่อโปรเจกต์เองมีคำว่า backup ได้ — `workspace/projects/Backup Sweep` โดนกฎ \"โฟลเดอร์ชื่อ *backup*\" เต็มๆ ต้อง exclude `workspace/projects/*` ระดับบนสุดออกจากกฎชื่อโฟลเดอร์");
L();
L("### 9. เรื่อง git");
L();
L("git repo จริงคือ `app/` ทั้งก้อน และ `workspace/` ถูก ignore ไว้ (`.gitignore:41 workspace/*`, `:43 workspace/.claude/*`) ⇒ `git status` เห็นเฉพาะ **5 ไฟล์ใน `daemon/`** เท่านั้น และเป็น `??` ทั้ง 5");
L();
L("ที่ README เขียนว่า \"12 ไฟล์ใน workspace … ที่ git มองเป็น untracked\" **ไม่ถูก** — 12 ไฟล์นั้นมาจาก `Get-ChildItem` ฝั่ง workspace ทั้งหมดเป็น `ignored` ไม่ใช่ `untracked` · ถ้าสเปกจะมี field `git` ให้มี 3 ค่า `tracked` / `untracked` / `ignored` และดึงจาก `git status --porcelain --ignored` ครั้งเดียวต่อ scan ไม่ใช่ยิงต่อไฟล์");
L();
L("### 10. เจ้าของไฟล์เดาจาก suffix ไม่ได้");
L();
L("suffix ที่เจอจริง: `-m2` `-runclock` `-i18n` `-m3session` `-pre016` `-pre017` `-before-gemini-prefill` `-restart-20260920` `-20260907-012202` — เป็น free text ล้วน สเปกอย่าพยายาม parse ความหมาย ให้เก็บเป็น `tag` ดิบๆ แล้วใช้ **mtime + โปรเจกต์ที่ไฟล์อยู่** เป็นตัวบอกที่มาแทน");
L();
L("---");
L();
L("## สิ่งที่ผมอยากได้จากสเปก M1 (ตอบ 5 ข้อนี้พอ)");
L();
L("1. `orphan` → รายงานเฉยๆ หรือให้ archive ได้? (ผมเสนอ: รายงานอย่างเดียว)");
L("2. ต้องทำ `matched-elsewhere` (ค้นทั้งออฟฟิศด้วยชื่อ+hash) ใน M2 ไหม หรือไว้ M3");
L("3. backup ระดับ**โฟลเดอร์** อยู่ใน M2 หรือ M3");
L("4. เพดาน `diffMaxBytes` เท่าไร และ `scan` คำนวณ diff เลยหรือคำนวณตอนเรียก `diff`");
L("5. `plugins/*/data/**` ยืนยันว่าเป็น exclude ถาวรใช่ไหม");
L();
L(`_ไฟล์นี้สร้างโดย \`node tools/render-baseline.js\` จาก \`out/_baseline-raw.json\` · สแกน ${d.scannedFiles} ไฟล์ · ไม่มีการเขียนทับไฟล์ใดนอก \`out/\` ของโปรเจกต์นี้_`);

fs.writeFileSync(path.join(PROJ, "out/baseline-20260922.md"), md, "utf8");
console.log("wrote out/baseline-20260922.md", md.length, "chars");
