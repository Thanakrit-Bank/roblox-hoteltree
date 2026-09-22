// อ่าน log ของ Studio แบบต่อท้าย
//
// ไฟล์ *_Studio_*_last.log ของจริงที่เครื่องนี้โตได้ถึง ~28 MB การ poll ทุก 1 วินาที
// ด้วย readFileSync ทั้งไฟล์คือการอ่าน 28 MB ทุกวินาทีเปล่าๆ — log เป็น append-only
// จึงอ่านเต็มครั้งเดียว แล้วต่อเฉพาะไบต์ที่งอกหลังจากนั้น
//
// ถ้าไฟล์ "สั้นลง" (Studio หมุน log ใหม่) จะอ่านใหม่ทั้งไฟล์ แล้ว guard จะเห็นเองว่า
// ข้อความสั้นกว่า baseline → ตอบ log-rotated แทนที่จะเดาว่าเซฟผ่าน
"use strict";

const nodeFs = require("fs");

function createLogReader(fs = nodeFs) {
  let cache = null;
  return {
    read(p) {
      let size = 0;
      try { size = fs.statSync(p).size; } catch { return ""; }
      if (!cache || cache.path !== p || size < cache.size) {
        let text = "";
        try { text = fs.readFileSync(p, "utf8"); } catch { text = ""; }
        cache = { path: p, size, text };
        return text;
      }
      if (size > cache.size) {
        const buf = Buffer.alloc(size - cache.size);
        let fd;
        try {
          fd = fs.openSync(p, "r");
          fs.readSync(fd, buf, 0, buf.length, cache.size);
        } catch { return cache.text; }
        finally { if (fd !== undefined) { try { fs.closeSync(fd); } catch { /* ปิดไม่ได้ก็ปล่อย */ } } }
        cache = { path: p, size, text: cache.text + buf.toString("utf8") };
      }
      return cache.text;
    },
    reset() { cache = null; },      // ปล่อยสตริงก้อนใหญ่ทิ้งเมื่อจบงาน
    cached: () => (cache ? { path: cache.path, size: cache.size } : null),
  };
}

// ไล่หา *_Studio_*_last.log ใหม่สุดก่อน
function listStudioLogs(dir, fs = nodeFs) {
  let names = [];
  try { names = fs.readdirSync(dir); } catch { return []; }
  return names
    .filter((n) => /_Studio_.*_last\.log$/i.test(n))
    .map((n) => {
      const p = `${dir}\\${n}`.replace(/[\\/]+/g, "\\");
      try { const st = fs.statSync(p); return { path: p, mtime: st.mtimeMs, size: st.size }; }
      catch { return null; }
    })
    .filter(Boolean)
    .sort((a, b) => b.mtime - a.mtime);
}

module.exports = { createLogReader, listStudioLogs };
