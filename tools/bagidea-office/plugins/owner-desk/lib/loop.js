"use strict";
// 🔁 ทางเดียวที่ Owner Desk คุยกับปลั๊กอินอื่น (loopback HTTP เข้า daemon ตัวเดียวกัน)
//
// ทุกคำขอผ่าน request() ตัวนี้ตัวเดียว — เทส T-13 ดักที่ transport แล้วนับ path
// และตัวนี้ปฏิเสธ /plugin/state-sync-board เองอีกชั้น (สเปก §0 ข้อ 1: ห้ามเรียกทุกคำสั่ง
// เพราะ status/unit ของมันเขียน units.json)
//
// /cmd ของ host ตอบ HTTP 200 เสมอ — ผลจริงอยู่ใน body.ok / body.httpStatus จึงคืน
// ทั้ง status ของ HTTP และ json ให้ผู้เรียกตัดสินเอง

const http = require("http");

const FORBIDDEN = /^\/plugin\/state-sync-board(\/|$)/i;

// transport จริง: (method, path, bodyObj, timeoutMs) → Promise<{status, text}> | {status:0, error}
function httpTransport(port) {
  return (method, urlPath, body, timeoutMs) => new Promise((resolve) => {
    let done = false;
    const finish = (v) => { if (!done) { done = true; resolve(v); } };
    const payload = body == null ? null : Buffer.from(JSON.stringify(body), "utf8");
    const req = http.request({
      host: "127.0.0.1", port, method, path: urlPath, timeout: timeoutMs,
      headers: payload ? { "content-type": "application/json; charset=utf-8", "content-length": payload.length } : {},
    }, (res) => {
      let text = "";
      res.setEncoding("utf8");
      res.on("data", (c) => { text += c; });
      res.on("end", () => finish({ status: res.statusCode, text }));
    });
    req.on("timeout", () => { finish({ status: 0, error: "timeout" }); try { req.destroy(); } catch {} });
    req.on("error", (e) => finish({ status: 0, error: String((e && e.code) || (e && e.message) || e) }));
    req.end(payload || undefined);
  });
}

// opts: { transport, timeoutMs, now }
function createLoop(opts) {
  const o = opts || {};
  const transport = o.transport;
  const timeoutMs = Number(o.timeoutMs) || 8000;

  // คืน { ok, status, json, reason } — reason ∈ timeout | http-NNN | bad-shape | net-<code>
  async function request(method, urlPath, body, tmo) {
    if (FORBIDDEN.test(String(urlPath))) throw new Error(`owner-desk must never call ${urlPath}`);
    const limit = Number(tmo) || timeoutMs;
    // timeout ซ้อนอีกชั้นที่ระดับ promise — transport ที่ค้างเงียบก็ยังถูกตัดที่ limit
    let timer;
    const guard = new Promise((res) => { timer = setTimeout(() => res({ status: 0, error: "timeout" }), limit); });
    let r;
    try { r = await Promise.race([Promise.resolve().then(() => transport(method, urlPath, body, limit)), guard]); }
    catch (e) { r = { status: 0, error: String((e && e.message) || e) }; }
    finally { clearTimeout(timer); }
    if (!r || !r.status) {
      const reason = r && r.error === "timeout" ? "timeout" : `net-${(r && r.error) || "error"}`;
      return { ok: false, status: 0, json: null, reason };
    }
    let json = null;
    try { json = JSON.parse(r.text); } catch { return { ok: false, status: r.status, json: null, reason: "bad-shape", text: r.text }; }
    return { ok: r.status >= 200 && r.status < 300, status: r.status, json, reason: r.status >= 200 && r.status < 300 ? null : `http-${r.status}` };
  }

  // POST /plugin/<id>/cmd — args เป็น string หรือ object ก็ได้
  function cmd(plugin, name, args, tmo) {
    return request("POST", `/plugin/${plugin}/cmd`, { cmd: name, args: args == null ? "" : args }, tmo);
  }

  // แหล่งสดตามสเปก §2.3: ok:true ก็ต่อเมื่อ HTTP 2xx + json + body.ok !== false
  async function source(plugin, name, args, tmo) {
    const r = await cmd(plugin, name, args, tmo);
    if (!r.ok) return { ok: false, reason: r.reason || "bad-shape", json: r.json };
    if (!r.json || typeof r.json !== "object") return { ok: false, reason: "bad-shape" };
    if (r.json.ok === false) return { ok: false, reason: "ok-false", json: r.json };
    return { ok: true, json: r.json };
  }

  return { request, cmd, source };
}

module.exports = { createLoop, httpTransport, FORBIDDEN };
