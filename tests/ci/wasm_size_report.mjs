#!/usr/bin/env node
// Zero-dependency WebAssembly binary section profiler & leak-check gate for Spur CI.
import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";

const SEC = ["Custom", "Type", "Import", "Function", "Table", "Memory", "Global", "Export", "Start", "Element", "Code", "Data", "DataCount"];
const fmtB = (n) => `${n.toLocaleString("en-US")} B`;
const fmtP = (a, b) => (b > 0 ? `${((a * 100) / b).toFixed(1)}%` : "0.0%");

function uleb(b, p) {
  let v = 0, s = 0;
  while (p < b.length) {
    const c = b[p++]; v |= (c & 0x7f) << s;
    if ((c & 0x80) === 0) return [v >>> 0, p];
    if ((s += 7) > 35) throw new Error("Invalid LEB128 varint");
  }
  throw new Error("Truncated LEB128 varint");
}
const readStr = (b, p) => { const [n, q] = uleb(b, p); return [b.subarray(q, q + n).toString("utf8"), q + n]; };
const skipLimits = (b, p) => { const f = b[p++]; const [, q] = uleb(b, p); return (f & 1) ? uleb(b, q)[1] : q; };

function parseWasm(b) {
  if (b.length < 8 || b.readUInt32BE(0) !== 0x0061736d || b.readUInt32LE(4) !== 1) throw new Error("Invalid WASM header");
  const sections = new Map(), funcExports = new Map(), customNames = new Map(), bodies = [];
  let p = 8, importedFuncs = 0, definedFuncs = 0, exportCount = 0;
  while (p < b.length) {
    const secStart = p, id = b[p++], [len, payStart] = uleb(b, p), payEnd = payStart + len;
    if (payEnd > b.length) throw new Error(`Truncated WASM section id=${id}`);
    const label = SEC[id] ?? `Unknown(${id})`;
    sections.set(label, (sections.get(label) ?? 0) + (payEnd - secStart));
    if (id === 0) {
      const [cname, cstart] = readStr(b, payStart);
      for (let q = cstart; cname === "name" && q < payEnd; ) {
        const sub = b[q++], [slen, s0] = uleb(b, q);
        if (sub === 1) {
          let [cnt, r] = uleb(b, s0);
          for (let i = 0; i < cnt; i++) { const [idx, r1] = uleb(b, r), [nm, r2] = readStr(b, r1); customNames.set(idx, nm); r = r2; }
        }
        q = s0 + slen;
      }
    } else if (id === 2) {
      let [cnt, q] = uleb(b, payStart);
      for (let i = 0; i < cnt; i++) {
        q = readStr(b, readStr(b, q)[1])[1]; const k = b[q++];
        if (k === 0) { importedFuncs++; q = uleb(b, q)[1]; }
        else if (k === 1) q = skipLimits(b, q + 1);
        else if (k === 2) q = skipLimits(b, q);
        else if (k === 3) q += 2;
        else if (k === 4) q = uleb(b, q + 1)[1];
        else throw new Error(`Unsupported WASM import kind 0x${k.toString(16)}`);
      }
    } else if (id === 3) { definedFuncs = uleb(b, payStart)[0]; }
    else if (id === 7) {
      let [cnt, q] = uleb(b, payStart); exportCount = cnt;
      for (let i = 0; i < cnt; i++) {
        const [nm, q1] = readStr(b, q), k = b[q1], [idx, q2] = uleb(b, q1 + 1);
        if (k === 0 && !funcExports.has(idx)) funcExports.set(idx, nm); q = q2;
      }
    } else if (id === 10) {
      let [cnt, q] = uleb(b, payStart); if (definedFuncs === 0) definedFuncs = cnt;
      for (let i = 0; i < cnt; i++) { const [blen, q1] = uleb(b, q); bodies.push({ index: importedFuncs + i, bytes: blen }); q = q1 + blen; }
    }
    p = payEnd;
  }
  const code = sections.get("Code") ?? 0, data = sections.get("Data") ?? 0, exp = sections.get("Export") ?? 0;
  const top5 = bodies.map((x) => ({ ...x, name: funcExports.get(x.index) ?? customNames.get(x.index) ?? `func#${x.index}` }))
    .sort((a, z) => z.bytes - a.bytes || a.index - z.index).slice(0, 5);
  return { raw: b.length, code, data, exp, other: b.length - code - data - exp, exportCount, funcCount: importedFuncs + definedFuncs, importedFuncs, definedFuncs, sections, top5 };
}

async function verifySiteBoot(buf) {
  const dec = new TextDecoder("utf-8"), { instance } = await WebAssembly.instantiate(buf, { env: { print_text: () => {}, print_int: () => {} } });
  const raw = instance.exports;
  if (typeof raw.spur_release !== "function" || typeof raw.spur_live_blocks !== "function") return { ok: false, liveBlocks: null, reason: "missing allocator exports" };
  const readSpurStr = (h) => { if (!h) return ""; const len = new DataView(raw.memory.buffer).getUint32(h + 12, true); const out = dec.decode(new Uint8Array(raw.memory.buffer, h + 16, len)); raw.spur_release(h); return out; };
  let state = raw["website::app::createSiteState"](BigInt(buf.length));
  const rendered = ["renderWasmLiveBadge", "renderProofWalkthrough", "renderTargetInspector", "renderPackageExplorer"].map((fn) => readSpurStr(raw[`website::app::${fn}`](state)));
  if (rendered.some((s) => s.length === 0)) { raw.spur_release(state); return { ok: false, liveBlocks: raw.spur_live_blocks(), reason: "empty render output" }; }
  const step = (fn, ...args) => { const next = raw[`website::app::${fn}`](state, ...args); raw.spur_release(state); state = next; };
  step("selectProofStep", 2n); step("selectTarget", 1n); step("selectPackage", 1n); step("pingLiveBadge");
  readSpurStr(raw["website::app::proofCopyText"](raw["website::app::currentProofStep"](state)));
  readSpurStr(raw["website::app::packageManifestCopyText"](raw["website::app::currentPackageIndex"](state)));
  readSpurStr(raw["website::app::packageCommandsCopyText"](raw["website::app::currentPackageIndex"](state)));
  step("resetSite"); raw.spur_release(state);
  const liveBlocks = raw.spur_live_blocks();
  return { ok: liveBlocks === 0n, liveBlocks, reason: liveBlocks === 0n ? "" : `leaked ${liveBlocks} blocks` };
}

async function main() {
  const argv = process.argv.slice(2), specs = [], failures = [], rows = [], details = [];
  for (let i = 0; i < argv.length; i++) {
    if (argv[i] === "--target" && i + 1 < argv.length) { const [name, wasmPath, maxRaw = "0", mode = "validate"] = argv[++i].split("|"); specs.push({ name, wasmPath, maxBytes: Number(maxRaw) || 0, mode }); }
    else if (!argv[i].startsWith("-")) specs.push({ name: path.basename(argv[i], ".wasm"), wasmPath: argv[i], maxBytes: 0, mode: "validate" });
  }
  if (!specs.length) throw new Error("Usage: wasm_size_report.mjs --target 'name|path|maxBytes|mode' ...");
  for (const s of specs) {
    const buf = fs.readFileSync(s.wasmPath), mjs = fs.existsSync(`${s.wasmPath}.mjs`) ? fs.statSync(`${s.wasmPath}.mjs`).size : 0;
    const gzip = zlib.gzipSync(buf, { level: 9 }).length, prof = parseWasm(buf), errs = [];
    if (!WebAssembly.validate(buf)) errs.push("WebAssembly.validate failed");
    if (s.maxBytes > 0 && prof.raw > s.maxBytes) errs.push(`raw ${prof.raw} B > ceiling ${s.maxBytes} B`);
    const boot = s.mode === "site-boot" ? await verifySiteBoot(buf) : null;
    if (boot && !boot.ok) errs.push(`site boot failed (${boot.reason})`);
    const gate = errs.length ? `FAIL: ${errs.join("; ")}` : boot ? `PASS (liveBlocks=${boot.liveBlocks}n)` : s.maxBytes > 0 ? `PASS (<=${s.maxBytes} B)` : "PASS";
    if (errs.length) failures.push(`${s.name}: ${errs.join("; ")}`);
    rows.push([s.name, fmtB(prof.raw), fmtB(gzip), mjs ? fmtB(mjs) : "-", String(prof.exportCount), String(prof.funcCount), fmtB(prof.code), fmtB(prof.data), fmtB(prof.exp), fmtB(prof.other), gate]);
    details.push({ s, prof });
  }
  const hdr = ["Target", "Raw", "Gzip", ".wasm.mjs", "Exports", "Funcs", "Code", "Data", "Export", "Other", "Gate"];
  const w = hdr.map((h, i) => Math.max(h.length, ...rows.map((r) => r[i].length)));
  const row = (r) => "| " + r.map((c, i) => (i === 0 || i === r.length - 1 ? c.padEnd(w[i]) : c.padStart(w[i]))).join(" | ") + " |";
  console.log("=== Spur WASM Size & Section Profiler ===\n" + row(hdr) + "\n|-" + w.map((n) => "-".repeat(n)).join("-|-") + "-|");
  for (const r of rows) console.log(row(r));
  for (const { s, prof } of details) {
    console.log(`\n--- ${s.name} (${fmtB(prof.raw)}, ${prof.definedFuncs} defined / ${prof.importedFuncs} imported funcs) ---\n  Sections: ${["Header=8 B", ...[...prof.sections].map(([k, v]) => `${k}=${fmtB(v)} (${fmtP(v, prof.raw)})`)].join(", ")}\n  Top 5 Code bodies:\n${prof.top5.map((fn) => `    - ${fn.name}: ${fmtB(fn.bytes)} (${fmtP(fn.bytes, prof.code)} of Code)`).join("\n")}`);
  }
  if (failures.length) { console.error(`\nFAIL: ${failures.join(" | ")}`); process.exit(1); }
  console.log(`\nPASS: all ${specs.length} WASM size & leak gates passed`);
}
main().catch((e) => { console.error(`FAIL: ${e.message}`); process.exit(1); });
