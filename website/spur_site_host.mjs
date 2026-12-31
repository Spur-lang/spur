// Zero-dependency ES module host for Spur-compiled website/app/*.spur -> spur_site.wasm.
const WASM_URL = new URL("./spur_site.wasm", import.meta.url);
const NS = "website::app::";
const decoder = new TextDecoder("utf-8");

function readSpurString(raw, handle) {
  if (!handle) return "";
  const view = new DataView(raw.memory.buffer);
  const text = decoder.decode(new Uint8Array(raw.memory.buffer, handle + 16, view.getUint32(handle + 12, true)));
  if (typeof raw.spur_release === "function") raw.spur_release(handle);
  return text;
}

async function loadSpurWasm(options, env) {
  if (options.spur) return { raw: options.spur.exports || options.spur, byteLength: Number(options.byteLength || 0) };
  if (options.wasmBytes) {
    const { instance } = await WebAssembly.instantiate(options.wasmBytes, { env });
    return { raw: instance.exports, byteLength: options.wasmBytes.byteLength };
  }
  const url = options.wasmUrl || WASM_URL;
  const response = await fetch(url);
  if (!response.ok) throw new Error(`Failed to fetch ${url} (HTTP ${response.status})`);
  const lengthHeader = Number(response.headers.get("content-length") || 0);
  const contentType = response.headers.get("content-type") || "";
  if (typeof WebAssembly.instantiateStreaming === "function" && contentType.includes("application/wasm")) {
    const sizeClone = lengthHeader > 0 ? null : response.clone();
    try {
      const { instance } = await WebAssembly.instantiateStreaming(response, { env });
      return { raw: instance.exports, byteLength: sizeClone ? (await sizeClone.arrayBuffer()).byteLength : lengthHeader };
    } catch {
      const buf = sizeClone ? await sizeClone.arrayBuffer() : await (await fetch(url)).arrayBuffer();
      const { instance } = await WebAssembly.instantiate(buf, { env });
      return { raw: instance.exports, byteLength: buf.byteLength };
    }
  }
  const buffer = await response.arrayBuffer();
  const { instance } = await WebAssembly.instantiate(buffer, { env });
  return { raw: instance.exports, byteLength: buffer.byteLength };
}

async function copyText(text, button) {
  if (!text) return;
  try {
    if (navigator.clipboard && typeof navigator.clipboard.writeText === "function") await navigator.clipboard.writeText(text);
    if (button) { const orig = button.textContent; button.textContent = "Copied"; setTimeout(() => { if (button.isConnected) button.textContent = orig; }, 1400); }
  } catch { /* ignore clipboard denial */ }
}

function initChromeControls(doc) {
  const root = doc.documentElement, themeBtn = doc.getElementById("theme-toggle"), meta = doc.querySelector('meta[name="theme-color"]');
  const applyTheme = (theme, persist) => {
    root.dataset.theme = theme;
    if (meta) meta.setAttribute("content", theme === "light" ? "#F8F7F4" : "#171B20");
    if (themeBtn) themeBtn.setAttribute("aria-pressed", String(theme === "light"));
    if (persist) { try { localStorage.setItem("spur-theme", theme); } catch { /* ignore */ } }
  };
  applyTheme(root.dataset.theme === "light" ? "light" : "dark", false);
  if (themeBtn) themeBtn.addEventListener("click", () => applyTheme(root.dataset.theme === "light" ? "dark" : "light", true));
  const navBtn = doc.getElementById("nav-toggle"), drawer = doc.getElementById("mobile-nav-drawer");
  if (!navBtn || !drawer) return;
  const setDrawer = (open) => { navBtn.setAttribute("aria-expanded", String(open)); navBtn.setAttribute("aria-label", open ? "Close navigation menu" : "Open navigation menu"); drawer.hidden = !open; };
  navBtn.addEventListener("click", () => setDrawer(drawer.hidden));
  drawer.addEventListener("click", (e) => { if (e.target && e.target.closest && e.target.closest("a")) setDrawer(false); });
  doc.addEventListener("keydown", (e) => { if (e.key === "Escape" && !drawer.hidden) { setDrawer(false); navBtn.focus(); } });
  if (typeof window !== "undefined") window.addEventListener("resize", () => { if (window.innerWidth >= 860 && !drawer.hidden) setDrawer(false); });
}

export async function bootSpurSite(options = {}) {
  const doc = options.document || document;
  const mounts = { badge: doc.getElementById("spur-wasm-badge-mount"), proof: doc.getElementById("spur-proof-mount"), target: doc.getElementById("spur-target-mount"), pkg: doc.getElementById("spur-package-mount") };
  let raw = null;
  const env = { print_text: (s, n) => raw && console.log(decoder.decode(new Uint8Array(raw.memory.buffer, s, n))), print_int: (v) => console.log(String(v)) };
  const { raw: loadedRaw, byteLength } = await loadSpurWasm(options, env);
  raw = loadedRaw;
  const call = (name, ...args) => raw[NS + name](...args);
  let state = call("createSiteState", BigInt(byteLength));
  const renderAll = () => {
    if (mounts.badge) mounts.badge.innerHTML = readSpurString(raw, call("renderWasmLiveBadge", state));
    if (mounts.proof) mounts.proof.innerHTML = readSpurString(raw, call("renderProofWalkthrough", state));
    if (mounts.target) mounts.target.innerHTML = readSpurString(raw, call("renderTargetInspector", state));
    if (mounts.pkg) mounts.pkg.innerHTML = readSpurString(raw, call("renderPackageExplorer", state));
  };
  const transition = (name, ...args) => { const next = call(name, state, ...args); if (typeof raw.spur_release === "function") raw.spur_release(state); state = next; renderAll(); };
  const handleAction = (action, rawIndex) => {
    const idx = BigInt(Number.parseInt(rawIndex || "0", 10) || 0);
    if (action === "proof") transition("selectProofStep", idx);
    else if (action === "target") transition("selectTarget", idx);
    else if (action === "package") transition("selectPackage", idx);
    else if (action === "ping") transition("pingLiveBadge");
    else if (action === "reset") transition("resetSite");
  };
  const readCopyPayload = (kind) => {
    if (kind === "proof") return readSpurString(raw, call("proofCopyText", call("currentProofStep", state)));
    if (kind === "manifest") return readSpurString(raw, call("packageManifestCopyText", call("currentPackageIndex", state)));
    if (kind === "commands") return readSpurString(raw, call("packageCommandsCopyText", call("currentPackageIndex", state)));
    return "";
  };
  const onClick = (event) => {
    const el = event.target && typeof event.target.closest === "function" ? event.target : null;
    if (!el) return;
    const actionBtn = el.closest("[data-spur-action]");
    if (actionBtn && !actionBtn.hasAttribute("disabled")) { handleAction(actionBtn.getAttribute("data-spur-action"), actionBtn.getAttribute("data-spur-index")); return; }
    const copyBtn = el.closest("[data-spur-copy]");
    if (copyBtn) void copyText(readCopyPayload(copyBtn.getAttribute("data-spur-copy")), copyBtn);
  };
  doc.addEventListener("click", onClick);
  const dispose = () => { if (typeof doc.removeEventListener === "function") doc.removeEventListener("click", onClick); if (state && typeof raw.spur_release === "function") { raw.spur_release(state); state = 0; } };
  renderAll();
  return { raw, byteLength, getState: () => state, liveBlocks: () => (raw.spur_live_blocks ? raw.spur_live_blocks() : 0n), handleAction, readCopyPayload, dispose };
}

if (typeof document !== "undefined") {
  document.addEventListener("click", (event) => { const el = event.target && typeof event.target.closest === "function" ? event.target.closest("[data-copy]") : null; if (el) void copyText(el.getAttribute("data-copy"), el); });
  const start = () => { initChromeControls(document); bootSpurSite().catch((err) => console.warn("Spur WASM UI fallback active:", err)); };
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", start, { once: true }); else start();
}
