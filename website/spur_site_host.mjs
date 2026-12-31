// Zero-dependency ES module host for Spur-compiled website/app/*.spur -> spur_site.wasm.
const WASM_URL = new URL("./spur_site.wasm", import.meta.url);
const decoder = new TextDecoder("utf-8");

function readSpurString(raw, handle) {
  if (!handle) return "";
  const view = new DataView(raw.memory.buffer);
  const byteLength = view.getUint32(handle + 12, true);
  const text = decoder.decode(new Uint8Array(raw.memory.buffer, handle + 16, byteLength));
  if (typeof raw.spur_release === "function") raw.spur_release(handle);
  return text;
}

async function loadSpurWasm(url, env) {
  const response = await fetch(url);
  if (!response.ok) throw new Error(`Failed to fetch ${url} (HTTP ${response.status})`);
  const lengthHeader = Number(response.headers.get("content-length") || 0);
  const contentType = response.headers.get("content-type") || "";
  if (typeof WebAssembly.instantiateStreaming === "function" && contentType.includes("application/wasm")) {
    const sizeClone = lengthHeader > 0 ? null : response.clone();
    try {
      const { instance } = await WebAssembly.instantiateStreaming(response, { env });
      return { instance, byteLength: sizeClone ? (await sizeClone.arrayBuffer()).byteLength : lengthHeader };
    } catch {
      const buf = sizeClone ? await sizeClone.arrayBuffer() : await (await fetch(url)).arrayBuffer();
      const { instance } = await WebAssembly.instantiate(buf, { env });
      return { instance, byteLength: buf.byteLength };
    }
  }
  const buffer = await response.arrayBuffer();
  const { instance } = await WebAssembly.instantiate(buffer, { env });
  return { instance, byteLength: buffer.byteLength };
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
  const url = options.wasmUrl || WASM_URL, doc = options.document || document;
  const mounts = { badge: doc.getElementById("spur-wasm-badge-mount"), proof: doc.getElementById("spur-proof-mount"), target: doc.getElementById("spur-target-mount"), pkg: doc.getElementById("spur-package-mount") };
  let raw = null;
  const env = { print_text: (s, n) => raw && console.log(decoder.decode(new Uint8Array(raw.memory.buffer, s, n))), print_int: (v) => console.log(String(v)) };
  const { instance, byteLength } = await loadSpurWasm(url, env);
  raw = instance.exports;
  let state = raw["website::app::createSiteState"](BigInt(byteLength));
  const renderAll = () => {
    if (mounts.badge) mounts.badge.innerHTML = readSpurString(raw, raw["website::app::renderWasmLiveBadge"](state));
    if (mounts.proof) mounts.proof.innerHTML = readSpurString(raw, raw["website::app::renderProofWalkthrough"](state));
    if (mounts.target) mounts.target.innerHTML = readSpurString(raw, raw["website::app::renderTargetInspector"](state));
    if (mounts.pkg) mounts.pkg.innerHTML = readSpurString(raw, raw["website::app::renderPackageExplorer"](state));
  };
  const transition = (fn, ...args) => {
    const next = raw[fn](state, ...args);
    if (typeof raw.spur_release === "function") raw.spur_release(state);
    state = next;
    renderAll();
  };
  const handleAction = (action, rawIndex) => {
    const idx = BigInt(Number.parseInt(rawIndex || "0", 10) || 0);
    if (action === "proof") transition("website::app::selectProofStep", idx);
    else if (action === "target") transition("website::app::selectTarget", idx);
    else if (action === "package") transition("website::app::selectPackage", idx);
    else if (action === "ping") transition("website::app::pingLiveBadge");
    else if (action === "reset") transition("website::app::resetSite");
  };
  const readCopyPayload = (kind) => {
    if (kind === "proof") return readSpurString(raw, raw["website::app::proofCopyText"](raw["website::app::currentProofStep"](state)));
    if (kind === "manifest") return readSpurString(raw, raw["website::app::packageManifestCopyText"](raw["website::app::currentPackageIndex"](state)));
    if (kind === "commands") return readSpurString(raw, raw["website::app::packageCommandsCopyText"](raw["website::app::currentPackageIndex"](state)));
    return "";
  };
  doc.addEventListener("click", (event) => {
    const el = event.target && typeof event.target.closest === "function" ? event.target : null;
    if (!el) return;
    const actionBtn = el.closest("[data-spur-action]");
    if (actionBtn && !actionBtn.hasAttribute("disabled")) { handleAction(actionBtn.getAttribute("data-spur-action"), actionBtn.getAttribute("data-spur-index")); return; }
    const copyBtn = el.closest("[data-spur-copy]");
    if (copyBtn) void copyText(readCopyPayload(copyBtn.getAttribute("data-spur-copy")), copyBtn);
  });
  renderAll();
  return { raw, byteLength, getState: () => state, liveBlocks: () => (raw.spur_live_blocks ? raw.spur_live_blocks() : 0n), handleAction, readCopyPayload };
}

if (typeof document !== "undefined") {
  document.addEventListener("click", (event) => {
    const el = event.target && typeof event.target.closest === "function" ? event.target.closest("[data-copy]") : null;
    if (el) void copyText(el.getAttribute("data-copy"), el);
  });
  const start = () => { initChromeControls(document); bootSpurSite().catch((err) => console.warn("Spur WASM UI fallback active:", err)); };
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", start, { once: true });
  else start();
}
