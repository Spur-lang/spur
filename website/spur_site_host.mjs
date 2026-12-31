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
      const byteLength = sizeClone ? (await sizeClone.arrayBuffer()).byteLength : lengthHeader;
      return { instance, byteLength };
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
    if (navigator.clipboard && typeof navigator.clipboard.writeText === "function") {
      await navigator.clipboard.writeText(text);
    }
    if (button) {
      const original = button.textContent;
      button.textContent = "Copied";
      setTimeout(() => { if (button.isConnected) button.textContent = original; }, 1400);
    }
  } catch { /* ignore clipboard denial */ }
}

export async function bootSpurSite(options = {}) {
  const url = options.wasmUrl || WASM_URL;
  const doc = options.document || document;
  const mounts = {
    badge: doc.getElementById("spur-wasm-badge-mount"),
    proof: doc.getElementById("spur-proof-mount"),
    target: doc.getElementById("spur-target-mount"),
    pkg: doc.getElementById("spur-package-mount"),
  };
  let raw = null;
  const env = {
    print_text: (s, n) => raw && console.log(decoder.decode(new Uint8Array(raw.memory.buffer, s, n))),
    print_int: (v) => console.log(String(v)),
  };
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
    if (actionBtn && !actionBtn.hasAttribute("disabled")) {
      handleAction(actionBtn.getAttribute("data-spur-action"), actionBtn.getAttribute("data-spur-index"));
      return;
    }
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
  const start = () => bootSpurSite().catch((err) => console.warn("Spur WASM UI fallback active:", err));
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", start, { once: true });
  else start();
}
