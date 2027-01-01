// Zero-dependency ES2022 live GPU backdrop stage for spur-lang.org.
// WebGPU-first (deferred probe, zero canvas lockout) with automatic WebGL2 fallback.
// Executes pure Spur-authored shaders compiled via `spur3 emit wgsl` & `spur3 emit glsl --es300`.

const UNIFORM_FLOATS = 32;
const UNIFORM_BYTES = UNIFORM_FLOATS * 4;

const DEFAULT_WGSL_FRAG_ENTRY = "spur_ns_4spur8backdrop16backdropFragment";
const DEFAULT_GLSL_BLOCK_NAME = "spur_block_spur_ns_4spur8backdrop16backdropFragment_frame";

const WGSL_FULLSCREEN_VERT = `
struct VsOut {
  @builtin(position) pos: vec4<f32>,
  @location(0) uv: vec2<f32>,
};
@vertex
fn vs_main(@builtin(vertex_index) vid: u32) -> VsOut {
  let x = select(-1.0, 3.0, vid == 1u);
  let y = select(-1.0, 3.0, vid == 2u);
  return VsOut(vec4<f32>(x, y, 0.0, 1.0), vec2<f32>(x * 0.5 + 0.5, y * 0.5 + 0.5));
}
`;

// Canonical Apollo palette RGB values (matching website/tokens.css).
const PALETTE = {
  darkBg: [0.0902, 0.1059, 0.1255],      // #171B20
  lightBg: [0.9725, 0.9686, 0.9569],     // #F8F7F4
  darkSurface: [0.1333, 0.1569, 0.1922], // #222831
  lightSurface: [0.9373, 0.9255, 0.8941],// #EFECE4
  terracotta: [0.8471, 0.3765, 0.2118],  // #D86036
  darkOchre: [0.8627, 0.6471, 0.2902],   // #DCA54A
  lightOchre: [0.7882, 0.5843, 0.2118],  // #C99536
  teal: [0.2784, 0.4980, 0.5686],        // #477F91
};

const MODE_NAMES = {
  accretion: 0,
  studio: 0,
  macro: 0,
  tourbillon: 0,
  astrolabe: 0,
  orbital: 0,
  spur: 0,
  polar: 1,
  "polar jet": 1,
  jet: 1,
  cutaway: 1,
  sapphire: 1,
  lattice: 1,
  proof: 1,
  geodesic: 2,
  wireframe: 2,
  cad: 2,
};

function clamp(v, lo, hi) {
  return v < lo ? lo : v > hi ? hi : v;
}

function lerp(a, b, t) {
  return a + (b - a) * t;
}

// Analytical critically-damped harmonic spring integrator (unconditionally stable,
// zero overshoot, tangible physical inertia and continuous velocity).
function stepCriticallyDampedSpring(pos, vel, target, omega, dt) {
  const delta = pos - target;
  const exp = Math.exp(-omega * dt);
  const coeff = vel + omega * delta;
  const nextPos = target + (delta + coeff * dt) * exp;
  const nextVel = (vel - omega * coeff * dt) * exp;
  return [nextPos, nextVel];
}

function parseJsonSafe(raw) {
  if (typeof raw !== "string") return null;
  const trimmed = raw.trim();
  if (!trimmed.startsWith("{")) return null;
  try {
    const parsed = JSON.parse(trimmed);
    return parsed && typeof parsed === "object" ? parsed : null;
  } catch {
    return null;
  }
}

function parseModeValue(val, fallback) {
  if (typeof val === "number" && Number.isFinite(val)) return clamp(val, 0, 2);
  if (typeof val === "string") {
    const key = val.trim().toLowerCase();
    if (Object.hasOwn(MODE_NAMES, key)) return MODE_NAMES[key];
    const num = Number(key);
    if (Number.isFinite(num)) return clamp(num, 0, 2);
  }
  return fallback;
}

function readStageProps(source, el) {
  const fromEl = parseJsonSafe(el?.getAttribute?.("data-spur-props") ?? "");
  const fromChunk = parseJsonSafe(source?.chunk);
  const fromValue = parseJsonSafe(source?.value);
  const direct = source?.props && typeof source.props === "object" ? source.props : null;
  const merged = { ...(fromEl || {}), ...(fromChunk || {}), ...(fromValue || {}), ...(direct || {}) };
  if (source && typeof source === "object") {
    for (const k of ["visualMode", "mode", "theme", "heroFocus", "quality", "shaderBase", "forceBackend", "preserveDrawingBuffer"]) {
      if (source[k] !== undefined && merged[k] === undefined) merged[k] = source[k];
    }
  }
  return merged;
}

function readDocumentTheme(doc, propTheme) {
  if (propTheme === "light" || propTheme === "dark") return propTheme;
  const root = doc?.documentElement;
  const attr = root?.getAttribute?.("data-spur-theme") || root?.getAttribute?.("data-theme") || "";
  if (attr.toLowerCase() === "light") return "light";
  if (attr.toLowerCase() === "dark") return "dark";
  return "dark";
}

function detectWgslFragmentEntry(wgslSource) {
  const m = /@fragment\s+fn\s+([A-Za-z0-9_]+)/.exec(wgslSource);
  return m ? m[1] : DEFAULT_WGSL_FRAG_ENTRY;
}

function detectGlslUniformBlock(glslSource) {
  const m = /layout\s*\(\s*std140\s*\)\s*uniform\s+([A-Za-z0-9_]+)/.exec(glslSource);
  return m ? m[1] : DEFAULT_GLSL_BLOCK_NAME;
}

function resolveShaderUrl(base, filename, buildVersion = "") {
  let href;
  if (base instanceof URL) {
    href = new URL(filename, base).href;
  } else if (typeof base === "string" && base.length > 0) {
    const normalized = base.endsWith("/") ? base : `${base}/`;
    href = `${normalized}${filename}`;
  } else {
    href = new URL(`./shaders/${filename}`, import.meta.url).href;
  }
  const v = typeof buildVersion === "string" && buildVersion.length > 0
    ? buildVersion
    : (typeof globalThis.window !== "undefined" && globalThis.window.__SPUR_BUILD_V
      ? String(globalThis.window.__SPUR_BUILD_V)
      : "");
  if (v && !href.includes("?v=") && !href.includes("&v=")) {
    href += (href.includes("?") ? "&v=" : "?v=") + encodeURIComponent(v);
  }
  return href;
}

async function fetchShaderText(fetchFn, url) {
  const resp = await fetchFn(url);
  if (!resp || !resp.ok) {
    throw new Error(`spur-gfx-stage: failed to fetch shader ${url} (HTTP ${resp?.status ?? 0})`);
  }
  return resp.text();
}

// Deferred WebGPU probe matching spur-gfx/packages/spur-web/gpu_webgl2.mjs:
// acquires adapter + device BEFORE touching any HTMLCanvasElement context.
async function probeWebGpuAsync(navigatorLike) {
  const gpu = navigatorLike?.gpu;
  if (!gpu || typeof gpu.requestAdapter !== "function") return null;
  try {
    const adapter = await gpu.requestAdapter({ powerPreference: "high-performance" });
    if (!adapter || typeof adapter.requestDevice !== "function") return null;
    const device = await adapter.requestDevice();
    if (!device) return null;
    const preferredFormat = typeof gpu.getPreferredCanvasFormat === "function"
      ? gpu.getPreferredCanvasFormat()
      : "bgra8unorm";
    return { gpu, adapter, device, preferredFormat };
  } catch {
    return null;
  }
}

async function createWebGpuRenderer(canvas, probed, wgslFragSource, uniformData, onError) {
  const { device, preferredFormat } = probed;
  const context = canvas.getContext("webgpu");
  if (!context) {
    device.destroy?.();
    return null;
  }

  try {
    context.configure({ device, format: preferredFormat, alphaMode: "opaque" });
  } catch {
    context.configure({ device, format: preferredFormat, alphaMode: "premultiplied" });
  }

  const vertModule = device.createShaderModule({ code: WGSL_FULLSCREEN_VERT });
  const fragModule = device.createShaderModule({ code: wgslFragSource });

  for (const [label, mod] of [["vertex", vertModule], ["fragment", fragModule]]) {
    const info = await mod.getCompilationInfo?.();
    const errs = (info?.messages ?? []).filter((m) => m.type === "error");
    if (errs.length > 0) {
      throw new Error(`spur-gfx-stage: WebGPU ${label} WGSL error: ${errs.map((e) => e.message).join("; ")}`);
    }
  }

  const fragEntry = detectWgslFragmentEntry(wgslFragSource);
  const uniformBuffer = device.createBuffer({
    size: UNIFORM_BYTES,
    usage: 0x0040 | 0x0008, // GPUBufferUsage.UNIFORM | COPY_DST
  });

  const bindGroupLayout = device.createBindGroupLayout({
    entries: [{ binding: 0, visibility: 0x2, buffer: { type: "uniform" } }], // GPUShaderStage.FRAGMENT
  });
  const bindGroup = device.createBindGroup({
    layout: bindGroupLayout,
    entries: [{ binding: 0, resource: { buffer: uniformBuffer } }],
  });

  const createPipeline = device.createRenderPipelineAsync ?? device.createRenderPipeline;
  const pipeline = await createPipeline.call(device, {
    layout: device.createPipelineLayout({ bindGroupLayouts: [bindGroupLayout] }),
    vertex: { module: vertModule, entryPoint: "vs_main" },
    fragment: { module: fragModule, entryPoint: fragEntry, targets: [{ format: preferredFormat }] },
    primitive: { topology: "triangle-list" },
  });

  let lost = false;
  device.lost?.then((info) => {
    lost = true;
    if (info?.reason !== "destroyed") onError?.(new Error(`spur-gfx-stage: WebGPU device lost (${info?.message ?? "unknown"})`));
  });

  const colorAttachment = {
    view: null,
    loadOp: "clear",
    storeOp: "store",
    clearValue: { r: 0.0902, g: 0.1059, b: 0.1255, a: 1 },
  };
  const passDesc = { colorAttachments: [colorAttachment] };

  return {
    backend: "webgpu",
    render() {
      if (lost) return;
      const queue = device.queue;
      queue.writeBuffer(uniformBuffer, 0, uniformData.buffer, uniformData.byteOffset, UNIFORM_BYTES);
      const texture = context.getCurrentTexture();
      colorAttachment.view = texture.createView();
      const encoder = device.createCommandEncoder();
      const pass = encoder.beginRenderPass(passDesc);
      pass.setPipeline(pipeline);
      pass.setBindGroup(0, bindGroup);
      pass.draw(3);
      pass.end();
      queue.submit([encoder.finish()]);
      colorAttachment.view = null;
    },
    dispose() {
      lost = true;
      try { uniformBuffer.destroy?.(); } catch { /* ignore */ }
      try { context.unconfigure?.(); } catch { /* ignore */ }
      try { device.destroy?.(); } catch { /* ignore */ }
    },
  };
}

function createWebGl2Renderer(canvas, glslVertSource, glslFragSource, uniformData, preserveDrawingBuffer) {
  const gl = canvas.getContext("webgl2", {
    alpha: false,
    antialias: false,
    depth: false,
    stencil: false,
    premultipliedAlpha: false,
    preserveDrawingBuffer: Boolean(preserveDrawingBuffer),
    powerPreference: "high-performance",
  });
  if (!gl) return null;

  const compile = (type, label, source) => {
    const shader = gl.createShader(type);
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) {
      const log = gl.getShaderInfoLog(shader) || "unknown GLSL compile error";
      gl.deleteShader(shader);
      throw new Error(`spur-gfx-stage: WebGL2 ${label} shader compile failed: ${log}`);
    }
    return shader;
  };

  const vs = compile(gl.VERTEX_SHADER, "vertex", glslVertSource);
  const fs = compile(gl.FRAGMENT_SHADER, "fragment", glslFragSource);
  const program = gl.createProgram();
  gl.attachShader(program, vs);
  gl.attachShader(program, fs);
  gl.linkProgram(program);
  gl.deleteShader(vs);
  gl.deleteShader(fs);
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) {
    const log = gl.getProgramInfoLog(program) || "unknown GLSL link error";
    gl.deleteProgram(program);
    throw new Error(`spur-gfx-stage: WebGL2 program link failed: ${log}`);
  }

  const blockName = detectGlslUniformBlock(glslFragSource);
  const blockIndex = gl.getUniformBlockIndex(program, blockName);
  if (blockIndex === gl.INVALID_INDEX) {
    gl.deleteProgram(program);
    throw new Error(`spur-gfx-stage: WebGL2 uniform block not found: ${blockName}`);
  }
  gl.uniformBlockBinding(program, blockIndex, 0);

  const ubo = gl.createBuffer();
  gl.bindBuffer(gl.UNIFORM_BUFFER, ubo);
  gl.bufferData(gl.UNIFORM_BUFFER, UNIFORM_BYTES, gl.DYNAMIC_DRAW);
  gl.bindBufferBase(gl.UNIFORM_BUFFER, 0, ubo);

  const vao = gl.createVertexArray();

  return {
    backend: "webgl2",
    render(width, height) {
      if (gl.isContextLost?.()) return;
      gl.viewport(0, 0, width, height);
      gl.useProgram(program);
      gl.bindBuffer(gl.UNIFORM_BUFFER, ubo);
      gl.bufferSubData(gl.UNIFORM_BUFFER, 0, uniformData);
      gl.bindVertexArray(vao);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
      gl.bindVertexArray(null);
    },
    dispose() {
      try { gl.deleteVertexArray(vao); } catch { /* ignore */ }
      try { gl.deleteBuffer(ubo); } catch { /* ignore */ }
      try { gl.deleteProgram(program); } catch { /* ignore */ }
    },
  };
}

function packFrameUniforms(out, st) {
  const tm = st.themeMix;

  // timeViewport: (timeSec, aspect, loadReveal, themeMix)
  out[0] = st.time;
  out[1] = st.aspect;
  out[2] = st.loadReveal;
  out[3] = tm;

  // scrollPointer: (scrollProgress, pointerX, pointerY, scrollVelocity)
  out[4] = st.scrollProgress;
  out[5] = st.pointerX;
  out[6] = st.pointerY;
  out[7] = clamp(st.scrollVelocity, -4, 4);

  // modeCtrl: (visualMode, heroFocus, quality [0=1x fast/mobile, 1=2x RGSS desktop], reducedMotion)
  out[8] = st.visualMode;
  out[9] = st.heroFocus;
  out[10] = st.quality;
  out[11] = st.reducedMotion ? 1 : 0;

  // bgColor
  out[12] = lerp(PALETTE.darkBg[0], PALETTE.lightBg[0], tm);
  out[13] = lerp(PALETTE.darkBg[1], PALETTE.lightBg[1], tm);
  out[14] = lerp(PALETTE.darkBg[2], PALETTE.lightBg[2], tm);
  out[15] = 1.0;

  // surfaceColor
  out[16] = lerp(PALETTE.darkSurface[0], PALETTE.lightSurface[0], tm);
  out[17] = lerp(PALETTE.darkSurface[1], PALETTE.lightSurface[1], tm);
  out[18] = lerp(PALETTE.darkSurface[2], PALETTE.lightSurface[2], tm);
  out[19] = 1.0;

  // terracottaColor
  out[20] = PALETTE.terracotta[0];
  out[21] = PALETTE.terracotta[1];
  out[22] = PALETTE.terracotta[2];
  out[23] = 1.0;

  // ochreColor
  out[24] = lerp(PALETTE.darkOchre[0], PALETTE.lightOchre[0], tm);
  out[25] = lerp(PALETTE.darkOchre[1], PALETTE.lightOchre[1], tm);
  out[26] = lerp(PALETTE.darkOchre[2], PALETTE.lightOchre[2], tm);
  out[27] = 1.0;

  // tealColor
  out[28] = PALETTE.teal[0];
  out[29] = PALETTE.teal[1];
  out[30] = PALETTE.teal[2];
  out[31] = 1.0;
}

/**
 * Mount the Spur-authored live GPU backdrop inside `el`.
 * Compatible with `mountSpurApp({ islands: { "spur-gfx-stage": mountSpurGfxStage } })`.
 * Never adds `.spur-gpu-stage` so page scrolling is never locked.
 */
export async function mountSpurGfxStage(el, ctx = {}) {
  const doc = el?.ownerDocument ?? ctx.doc ?? globalThis.document;
  const win = doc?.defaultView ?? globalThis.window;
  const nav = ctx.env?.navigator ?? win?.navigator ?? globalThis.navigator;
  const fetchFn = ctx.env?.fetch ?? globalThis.fetch?.bind(globalThis);
  const onError = ctx.env?.onError ?? ctx.onError ?? null;
  const rafFn = ctx.env?.requestAnimationFrame ?? win?.requestAnimationFrame?.bind(win) ?? ((cb) => setTimeout(() => cb(performance.now()), 16));
  const cancelRafFn = ctx.env?.cancelAnimationFrame ?? win?.cancelAnimationFrame?.bind(win) ?? clearTimeout;
  const nowFn = ctx.env?.now ?? (() => (globalThis.performance ? performance.now() : Date.now()));

  let props = readStageProps(ctx, el);
  const shaderBase = ctx.shaderBase ?? props.shaderBase ?? null;
  const buildVersion = ctx.buildVersion ?? props.buildVersion ?? (win?.__SPUR_BUILD_V ? String(win.__SPUR_BUILD_V) : "");

  const initialTheme = readDocumentTheme(doc, props.theme);
  const initialMode = parseModeValue(props.visualMode ?? props.mode, 0);

  const motionQuery = win?.matchMedia?.("(prefers-reduced-motion: reduce)") ?? null;

  const st = {
    time: 0,
    aspect: 16 / 9,
    width: 1,
    height: 1,
    dpr: 1,
    loadReveal: 1,
    themeMix: initialTheme === "light" ? 1 : 0,
    targetThemeMix: initialTheme === "light" ? 1 : 0,
    themeVel: 0,
    scrollProgress: 0,
    targetScroll: 0,
    scrollVelocity: 0,
    pointerX: 0,
    pointerY: 0,
    pointerVelX: 0,
    pointerVelY: 0,
    targetPointerX: 0,
    targetPointerY: 0,
    visualMode: initialMode,
    targetVisualMode: initialMode,
    modeVel: 0,
    heroFocus: clamp(Number(props.heroFocus ?? 0) || 0, 0, 1),
    quality: 0,
    reducedMotion: Boolean(motionQuery?.matches),
  };

  const uniforms = new Float32Array(UNIFORM_FLOATS);
  let canvas = null;
  let renderer = null;
  let rafId = 0;
  let disposed = false;
  let paused = Boolean(doc?.hidden);
  let renderedFrames = 0;
  let canvasRevealed = false;
  let lastCssW = 0;
  let lastCssH = 0;
  let cachedViewW = Math.max(1, Number(win?.innerWidth ?? doc?.documentElement?.clientWidth ?? 1280) || 1280);
  let cachedViewH = Math.max(1, Number(win?.innerHeight ?? doc?.documentElement?.clientHeight ?? 720) || 720);
  let cachedMaxScroll = 1;

  function isMobileViewport() {
    return (win?.innerWidth ?? 1280) < 768 || Boolean(win?.matchMedia?.("(pointer: coarse)")?.matches);
  }

  function computeAdaptiveQuality() {
    if (props.quality !== undefined && Number.isFinite(Number(props.quality))) {
      return clamp(Number(props.quality), 0, 1);
    }
    const vw = Number(win?.innerWidth ?? 1280) || 1280;
    return renderer?.backend === "webgpu" && vw >= 900 ? 1.0 : 0.0;
  }

  function createCanvasElement() {
    const c = doc.createElement("canvas");
    c.className = "spur-gfx-backdrop-canvas";
    c.setAttribute("aria-hidden", "true");
    c.style.display = "block";
    c.style.width = "100%";
    c.style.height = "100%";
    c.style.pointerEvents = "none";
    c.style.opacity = "0";
    c.style.transition = st.reducedMotion ? "none" : "opacity 650ms cubic-bezier(0.22, 1, 0.36, 1)";
    c.style.willChange = "opacity";
    renderedFrames = 0;
    canvasRevealed = false;
    if (canvas && canvas.parentNode === el) el.replaceChild(c, canvas);
    else el.appendChild(c);
    canvas = c;
    return c;
  }

  function syncCanvasSize(force = false) {
    if (!canvas) return false;
    const isMobile = isMobileViewport();
    const maxDpr = isMobile ? 1.0 : 2.0;
    const dpr = clamp(Number(win?.devicePixelRatio ?? 1) || 1, 1, maxDpr);
    const rect = el.getBoundingClientRect?.();
    const cssW = Math.max(1, Math.round(rect?.width || el.clientWidth || win?.innerWidth || 1280));
    const cssH = Math.max(1, Math.round(rect?.height || el.clientHeight || win?.innerHeight || 720));
    // On mobile/touch devices, skip tiny vertical-only height deltas from Safari's collapsing URL bar.
    if (!force && lastCssW > 0 && isMobile && cssW === lastCssW && Math.abs(cssH - lastCssH) < 140) {
      return false;
    }
    lastCssW = cssW;
    lastCssH = cssH;
    const pixW = Math.max(1, Math.round(cssW * dpr));
    const pixH = Math.max(1, Math.round(cssH * dpr));
    const changed = canvas.width !== pixW || canvas.height !== pixH;
    if (canvas.width !== pixW) canvas.width = pixW;
    if (canvas.height !== pixH) canvas.height = pixH;
    st.width = pixW;
    st.height = pixH;
    st.dpr = dpr;
    st.aspect = pixW / pixH;
    st.quality = computeAdaptiveQuality();
    return changed;
  }

  function syncScrollMetrics(force = false) {
    if (!win || !doc) return;
    const docEl = doc.documentElement;
    const isMobile = isMobileViewport();
    const nextViewW = Math.max(1, Number(win.innerWidth ?? docEl?.clientWidth ?? 1280) || 1280);
    const nextViewH = Math.max(1, Number(win.innerHeight ?? docEl?.clientHeight ?? 720) || 720);
    // Keep cachedViewH stable mid-scroll on mobile when only Safari's URL bar shifts height.
    if (force || !isMobile || nextViewW !== cachedViewW || Math.abs(nextViewH - cachedViewH) >= 140) {
      cachedViewW = nextViewW;
      cachedViewH = nextViewH;
    }
    const scrollH = Number(docEl?.scrollHeight ?? doc.body?.scrollHeight ?? 0) || 0;
    cachedMaxScroll = Math.max(1, scrollH - cachedViewH);
  }

  function readScrollProgress() {
    if (!win || !doc) return 0;
    const scrollY = Number(win.scrollY ?? win.pageYOffset ?? doc.documentElement?.scrollTop ?? 0) || 0;
    return clamp(scrollY / cachedMaxScroll, 0, 1);
  }

  syncScrollMetrics(true);
  st.targetScroll = readScrollProgress();
  st.scrollProgress = st.targetScroll;

  function renderFrameNow() {
    if (disposed || !renderer || !canvas) return;
    packFrameUniforms(uniforms, st);
    renderer.render(st.width, st.height);
    renderedFrames += 1;
    if (!canvasRevealed && (renderedFrames >= 2 || st.reducedMotion)) {
      canvasRevealed = true;
      canvas.style.opacity = "1";
    }
  }

  // Open backend: WebGPU first (deferred probe before canvas context creation), WebGL2 fallback.
  async function openBackend() {
    const force = props.forceBackend;
    createCanvasElement();
    syncCanvasSize(true);

    if (force !== "webgl2") {
      const probed = await probeWebGpuAsync(nav);
      if (probed && !disposed) {
        try {
          const wgslSrc = await fetchShaderText(fetchFn, resolveShaderUrl(shaderBase, "spur_backdrop_frag.wgsl", buildVersion));
          if (disposed) { probed.device.destroy?.(); return null; }
          const gpuRenderer = await createWebGpuRenderer(canvas, probed, wgslSrc, uniforms, onError);
          if (gpuRenderer) return gpuRenderer;
        } catch (err) {
          onError?.(err);
          try { probed.device.destroy?.(); } catch { /* ignore */ }
          if (disposed) return null;
          // Fresh canvas so WebGL2 is never blocked by an earlier WebGPU context lock.
          createCanvasElement();
          syncCanvasSize(true);
        }
      }
    }

    if (force === "webgpu") {
      throw new Error("spur-gfx-stage: WebGPU backend requested but unavailable");
    }

    const [vertSrc, fragSrc] = await Promise.all([
      fetchShaderText(fetchFn, resolveShaderUrl(shaderBase, "spur_backdrop_vert.glsl", buildVersion)),
      fetchShaderText(fetchFn, resolveShaderUrl(shaderBase, "spur_backdrop_frag.glsl", buildVersion)),
    ]);
    if (disposed) return null;
    const glRenderer = createWebGl2Renderer(canvas, vertSrc, fragSrc, uniforms, props.preserveDrawingBuffer);
    if (!glRenderer) {
      throw new Error("spur-gfx-stage: neither WebGPU nor WebGL2 is available");
    }
    return glRenderer;
  }

  // Event listeners & observers.
  const onScroll = () => {
    if (!st.reducedMotion) return;
    st.targetScroll = readScrollProgress();
    st.scrollProgress = st.targetScroll;
    st.scrollVelocity = 0;
    renderFrameNow();
  };

  const updatePointer = (clientX, clientY) => {
    const vw = Math.max(1, cachedViewW);
    const vh = Math.max(1, cachedViewH);
    st.targetPointerX = clamp((Number(clientX) / vw) * 2 - 1, -1, 1);
    st.targetPointerY = clamp(1 - (Number(clientY) / vh) * 2, -1, 1);
  };

  const onPointerMove = (e) => {
    if (e?.pointerType === "touch") return;
    if (!st.reducedMotion) updatePointer(e.clientX, e.clientY);
  };

  const onResize = () => {
    syncCanvasSize();
    syncScrollMetrics();
    if (st.reducedMotion) {
      st.targetScroll = readScrollProgress();
      st.scrollProgress = st.targetScroll;
      st.scrollVelocity = 0;
      renderFrameNow();
    }
  };

  const onVisibilityChange = () => {
    paused = Boolean(doc?.hidden);
    if (!paused && !st.reducedMotion && !disposed && !rafId) {
      lastMs = nowFn();
      rafId = rafFn(tick);
    }
  };

  const onMotionChange = (e) => {
    st.reducedMotion = Boolean(e?.matches);
    if (st.reducedMotion) {
      st.loadReveal = 1;
      st.themeMix = st.targetThemeMix;
      st.themeVel = 0;
      st.visualMode = st.targetVisualMode;
      st.modeVel = 0;
      st.targetScroll = readScrollProgress();
      st.scrollProgress = st.targetScroll;
      st.scrollVelocity = 0;
      st.pointerX = st.targetPointerX;
      st.pointerY = st.targetPointerY;
      st.pointerVelX = 0;
      st.pointerVelY = 0;
      if (rafId) { cancelRafFn(rafId); rafId = 0; }
      renderFrameNow();
    } else if (!paused && !disposed && !rafId) {
      lastMs = nowFn();
      rafId = rafFn(tick);
    }
  };

  let resizeObserver = null;
  if (typeof globalThis.ResizeObserver === "function" && el) {
    resizeObserver = new globalThis.ResizeObserver(() => {
      syncCanvasSize();
      if (st.reducedMotion) renderFrameNow();
    });
    resizeObserver.observe(el);
  }

  let bodyResizeObserver = null;
  if (typeof globalThis.ResizeObserver === "function" && doc?.body) {
    bodyResizeObserver = new globalThis.ResizeObserver(() => {
      syncScrollMetrics();
      if (st.reducedMotion) {
        st.targetScroll = readScrollProgress();
        st.scrollProgress = st.targetScroll;
        st.scrollVelocity = 0;
        renderFrameNow();
      }
    });
    bodyResizeObserver.observe(doc.body);
  }

  let themeObserver = null;
  if (typeof globalThis.MutationObserver === "function" && doc?.documentElement) {
    themeObserver = new globalThis.MutationObserver(() => {
      const t = readDocumentTheme(doc, null);
      props.theme = undefined;
      st.targetThemeMix = t === "light" ? 1 : 0;
      if (st.reducedMotion) {
        st.themeMix = st.targetThemeMix;
        st.themeVel = 0;
        renderFrameNow();
      }
    });
    themeObserver.observe(doc.documentElement, { attributes: true, attributeFilter: ["data-spur-theme", "data-theme"] });
  }

  win?.addEventListener?.("scroll", onScroll, { passive: true });
  win?.addEventListener?.("pointermove", onPointerMove, { passive: true });
  win?.addEventListener?.("resize", onResize, { passive: true });
  doc?.addEventListener?.("visibilitychange", onVisibilityChange);
  motionQuery?.addEventListener?.("change", onMotionChange);

  let lastMs = nowFn();

  function tick() {
    rafId = 0;
    if (disposed || paused || st.reducedMotion) return;
    const now = nowFn();
    const dt = clamp((now - lastMs) / 1000, 0, 0.06);
    lastMs = now;

    st.time += dt;
    st.loadReveal = 1;

    // Sample scroll directly inside rAF so input is frame-aligned with zero event-timing jitter.
    st.targetScroll = readScrollProgress();

    // Silky critically-damped spring physics for smooth orbital camera and mode transitions.
    [st.scrollProgress, st.scrollVelocity] = stepCriticallyDampedSpring(
      st.scrollProgress,
      st.scrollVelocity,
      st.targetScroll,
      14.0,
      dt,
    );
    if (Math.abs(st.scrollProgress - st.targetScroll) < 0.0001 && Math.abs(st.scrollVelocity) < 0.0005) {
      st.scrollProgress = st.targetScroll;
      st.scrollVelocity = 0;
    }

    [st.pointerX, st.pointerVelX] = stepCriticallyDampedSpring(
      st.pointerX,
      st.pointerVelX,
      st.targetPointerX,
      5.2,
      dt,
    );
    [st.pointerY, st.pointerVelY] = stepCriticallyDampedSpring(
      st.pointerY,
      st.pointerVelY,
      st.targetPointerY,
      5.2,
      dt,
    );

    [st.themeMix, st.themeVel] = stepCriticallyDampedSpring(
      st.themeMix,
      st.themeVel,
      st.targetThemeMix,
      8.5,
      dt,
    );
    if (Math.abs(st.themeMix - st.targetThemeMix) < 0.0005 && Math.abs(st.themeVel) < 0.001) {
      st.themeMix = st.targetThemeMix;
      st.themeVel = 0;
    }

    [st.visualMode, st.modeVel] = stepCriticallyDampedSpring(
      st.visualMode,
      st.modeVel,
      st.targetVisualMode,
      9.0,
      dt,
    );
    if (Math.abs(st.visualMode - st.targetVisualMode) < 0.0005 && Math.abs(st.modeVel) < 0.001) {
      st.visualMode = st.targetVisualMode;
      st.modeVel = 0;
    }

    try {
      renderFrameNow();
    } catch (err) {
      onError?.(err);
      return;
    }
    rafId = rafFn(tick);
  }

  function applyNextProps(nextNode) {
    const next = readStageProps(nextNode, el);
    props = { ...props, ...next };
    if (next.visualMode !== undefined || next.mode !== undefined) {
      st.targetVisualMode = parseModeValue(next.visualMode ?? next.mode, st.targetVisualMode);
    }
    if (next.heroFocus !== undefined) st.heroFocus = clamp(Number(next.heroFocus) || 0, 0, 1);
    if (next.quality !== undefined) st.quality = computeAdaptiveQuality();
    const nextTheme = readDocumentTheme(doc, props.theme);
    st.targetThemeMix = nextTheme === "light" ? 1 : 0;
    if (st.reducedMotion) {
      st.visualMode = st.targetVisualMode;
      st.modeVel = 0;
      st.themeMix = st.targetThemeMix;
      st.themeVel = 0;
      renderFrameNow();
    }
  }

  function dispose() {
    if (disposed) return;
    disposed = true;
    if (rafId) { cancelRafFn(rafId); rafId = 0; }
    resizeObserver?.disconnect?.();
    bodyResizeObserver?.disconnect?.();
    themeObserver?.disconnect?.();
    win?.removeEventListener?.("scroll", onScroll);
    win?.removeEventListener?.("pointermove", onPointerMove);
    win?.removeEventListener?.("resize", onResize);
    doc?.removeEventListener?.("visibilitychange", onVisibilityChange);
    motionQuery?.removeEventListener?.("change", onMotionChange);
    renderer?.dispose?.();
    renderer = null;
    canvas?.remove?.();
    canvas = null;
  }

  try {
    renderer = await openBackend();
  } catch (err) {
    dispose();
    throw err;
  }
  if (disposed || !renderer) {
    dispose();
    return { update() {}, unmount() {}, backend: "" };
  }

  st.quality = computeAdaptiveQuality();

  // Publish live backend telemetry for UI badges.
  if (doc?.documentElement?.dataset) {
    doc.documentElement.dataset.spurGfxBackend = renderer.backend;
  }

  // Render first frame immediately so there is zero blank flash.
  renderFrameNow();

  const detail = {
    backend: renderer.backend,
    canvas,
    visualMode: st.targetVisualMode,
    theme: st.targetThemeMix >= 0.5 ? "light" : "dark",
    quality: st.quality,
  };
  if (typeof globalThis.CustomEvent === "function") {
    el?.dispatchEvent?.(new CustomEvent("spur-gfx-ready", { bubbles: true, detail }));
    win?.dispatchEvent?.(new CustomEvent("spur-gfx-ready", { detail }));
  }

  if (!st.reducedMotion && !paused) {
    lastMs = nowFn();
    rafId = rafFn(tick);
  }

  return {
    get backend() { return renderer?.backend ?? ""; },
    get canvas() { return canvas; },
    uniforms,
    state: st,
    renderOnce: renderFrameNow,
    update(nextNode) {
      if (!disposed) applyNextProps(nextNode);
    },
    unmount: dispose,
    dispose,
  };
}

export default mountSpurGfxStage;
