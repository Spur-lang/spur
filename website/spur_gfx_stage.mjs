// Zero-dependency ES2022 live GPU backdrop stage for spur-lang.org.
// WebGPU-first (deferred probe, zero canvas lockout) with automatic WebGL2 fallback.
// Executes pure Spur-authored shaders compiled via `spur3 emit wgsl` & `spur3 emit glsl --es300`.

const UNIFORM_FLOATS = 40;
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
  auto: -1,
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

function smoothstep(edge0, edge1, x) {
  if (edge1 <= edge0) return x >= edge1 ? 1 : 0;
  const t = clamp((x - edge0) / (edge1 - edge0), 0, 1);
  return t * t * (3 - 2 * t);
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
  if (typeof val === "number" && Number.isFinite(val)) return clamp(Math.round(val), -1, 2);
  if (typeof val === "string") {
    const key = val.trim().toLowerCase();
    if (Object.hasOwn(MODE_NAMES, key)) return MODE_NAMES[key];
    const num = Number(key);
    if (Number.isFinite(num)) return clamp(Math.round(num), -1, 2);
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

const CHAPTER_SCENES = { hero: 0, ai: 0, proof: 2, gpu: 1, ecosystem: 0, install: 0 };
const CHAPTER_CAMERA = {
  hero: [0, 0, 0, 1],
  ai: [0.25, 0, 0, 0],
  proof: [1, 0, 0, 0],
  gpu: [1, 1, 0, 0],
  ecosystem: [1, 1, 1, 0],
  install: [1, 1, 1, 0],
};
const SCENES = ["Accretion", "Polar jet", "Geodesic"];
const LIVE_DEFAULTS = { lensing: 0.385, doppler: 0.73, exposure: 1 };
const LIVE_RANGES = { lensing: [0.05, 0.75], doppler: [-0.9, 0.9], exposure: [0.35, 2] };
const LIVE_KEYS = Object.keys(LIVE_DEFAULTS);

function createSceneControls(st, el, win, render) {
  const targets = { ...LIVE_DEFAULTS, jetMix: 0, gridMix: 0, camBank: 0, camDive: 0, camExit: 0, camHero: 1 };
  const keys = Object.keys(targets);
  const speeds = Object.fromEntries(keys.map(key => [key, 0]));
  const autoState = { chapter: "hero", gridMix: 0, jetMix: 0, scene: 0 };
  let initialized = false;
  let lastDispatched = "";

  function emitChapter(chapter, autoMode, activeScene) {
    const sig = `${chapter}|${autoMode ? 1 : 0}|${activeScene}`;
    if (sig === lastDispatched) return;
    lastDispatched = sig;
    if (typeof win?.CustomEvent === "function") {
      const detail = { chapter, autoMode, activeScene };
      const target = el.isConnected ? el : win;
      target.dispatchEvent(new win.CustomEvent("spur-gfx-chapter", { bubbles: true, detail }));
    }
  }

  function applyTargets(chapter, mode, gridTarget, jetTarget, scene) {
    const autoMode = mode === -1;
    const activeScene = SCENES[scene];
    targets.gridMix = clamp(gridTarget, 0, 1);
    targets.jetMix = clamp(jetTarget, 0, 1);
    Object.assign(st, { mode, chapter, autoMode, activeScene, visualMode: scene });
    if (!initialized || st.reducedMotion) {
      advance(0, true);
      initialized = true;
    }
    emitChapter(chapter, autoMode, activeScene);
  }

  function setCameraTargets(bank, dive, exitFlight, hero) {
    targets.camBank = clamp(bank, 0, 1);
    targets.camDive = clamp(dive, 0, 1);
    targets.camExit = clamp(exitFlight, 0, 1);
    targets.camHero = clamp(hero, 0, 1);
    if (!initialized || st.reducedMotion) {
      advance(0, true);
    }
  }

  function updateAutoBlend(chapter, gridMix, jetMix, camera) {
    const g = clamp(gridMix, 0, 1);
    const j = clamp(jetMix, 0, 1);
    const discreteScene = Object.hasOwn(CHAPTER_SCENES, chapter) ? CHAPTER_SCENES[chapter] : 0;
    const scene = st.reducedMotion ? discreteScene : (j >= 0.5 ? 1 : g >= 0.5 ? 2 : 0);
    const nextGrid = st.reducedMotion ? (discreteScene === 2 ? 1 : 0) : g;
    const nextJet = st.reducedMotion ? (discreteScene === 1 ? 1 : 0) : j;
    const pose = st.reducedMotion ? (CHAPTER_CAMERA[chapter] || CHAPTER_CAMERA.hero) : camera;
    if (pose) setCameraTargets(pose[0], pose[1], pose[2], pose[3]);
    autoState.chapter = chapter;
    autoState.gridMix = nextGrid;
    autoState.jetMix = nextJet;
    autoState.scene = scene;
    if (st.mode === -1) {
      applyTargets(chapter, -1, nextGrid, nextJet, scene);
    } else {
      st.chapter = chapter;
      if (!initialized) setMode(st.mode);
      else emitChapter(chapter, false, st.activeScene);
    }
  }

  function setMode(mode) {
    const nextMode = clamp(Math.round(mode), -1, 2);
    if (nextMode === -1) {
      applyTargets(autoState.chapter, -1, autoState.gridMix, autoState.jetMix, autoState.scene);
    } else {
      applyTargets(
        autoState.chapter || st.chapter || "hero",
        nextMode,
        nextMode === 2 ? 1 : 0,
        nextMode === 1 ? 1 : 0,
        nextMode,
      );
    }
  }

  function advance(dt, snap = false) {
    for (const key of keys) {
      if (snap || (Math.abs(st[key] - targets[key]) < 0.0001 && Math.abs(speeds[key]) < 0.001)) {
        st[key] = targets[key];
        speeds[key] = 0;
      } else {
        const omega = key === "jetMix" || key === "gridMix" ? 4.6 : 12.0;
        [st[key], speeds[key]] = stepCriticallyDampedSpring(st[key], speeds[key], targets[key], omega, dt);
      }
    }
  }

  function setLiveUniforms(values = {}) {
    let changed = false;
    for (const key of LIVE_KEYS) {
      if (Number.isFinite(values[key])) {
        const nextVal = clamp(values[key], ...LIVE_RANGES[key]);
        if (Math.abs(nextVal - targets[key]) > 1e-6) changed = true;
        targets[key] = nextVal;
      }
    }
    if (st.reducedMotion && changed) {
      advance(0, true);
      render();
    }
  }

  return {
    updateAutoBlend,
    setMode,
    advance,
    setLiveUniforms,
    resetLiveUniforms: () => setLiveUniforms(LIVE_DEFAULTS),
    getLiveUniforms: () => ({ lensing: targets.lensing, doppler: targets.doppler, exposure: targets.exposure }),
    getTargets: () => ({ gridMix: targets.gridMix, jetMix: targets.jetMix }),
  };
}

// Cache document-space section Y positions on layout changes only
// (mount, ResizeObserver, window.resize). Inside tick(), compute continuous
// smoothstep scene and camera choreography weights purely from scrollY + cachedViewH * 0.44
// with zero per-frame DOM reads.
function createChapterLayout({ doc, win, st, controls }) {
  let chapters = [];
  let bands = {
    hasSections: false,
    hasProof: false,
    hasGpu: false,
    hasEco: false,
    heroStart: 0,
    heroEnd: 1,
    b1s: 0,
    b1e: 1,
    b2s: 0,
    b2e: 1,
    b3s: 0,
    b3e: 1,
  };
  let sampledOffset;
  let height = 1;
  let maxScroll = 1;

  function measure(viewHeight, scrollLimit) {
    height = viewHeight;
    maxScroll = scrollLimit;
    const offset = win.scrollY || 0;
    const find = id => doc.querySelector?.(`#${id}, [data-spur-id="${id}"]`);
    const next = [];
    const byName = Object.create(null);
    for (const name of Object.keys(CHAPTER_SCENES)) {
      const node = find(name);
      if (!node) continue;
      const bounds = node.getBoundingClientRect();
      if (!bounds.height) continue;
      const topY = bounds.top + offset;
      const bottomY = bounds.bottom + offset;
      const entry = {
        name,
        top: topY,
        bottom: bottomY,
        center: (topY + bottomY) * 0.5,
        height: bounds.height,
      };
      next.push(entry);
      byName[name] = entry;
    }

    chapters = next;
    const hero = byName.hero;
    const ai = byName.ai;
    const proof = byName.proof;
    const gpu = byName.gpu;
    const eco = byName.ecosystem || byName.install;

    const b1s = ai
      ? Math.max(height * 0.50, lerp(ai.top, ai.center, 0.45))
      : hero
        ? Math.max(hero.bottom * 0.90, height * 0.50)
        : height * 0.50;
    const b1e = proof ? Math.max(b1s + 140, proof.top + Math.min(proof.height * 0.25, height * 0.22)) : b1s + 600;
    const b2s = proof ? Math.max(b1e + 80, lerp(proof.center, proof.bottom, 0.15)) : b1e + 300;
    const b2e = gpu ? Math.max(b2s + 140, gpu.top + Math.min(gpu.height * 0.28, height * 0.24)) : b2s + 600;
    const b3s = gpu ? Math.max(b2e + 80, lerp(gpu.center, gpu.bottom, 0.20)) : b2e + 300;
    let b3e = eco ? Math.max(b3s + 140, eco.top + Math.min(eco.height * 0.52, height * 0.48)) : b3s + 600;
    const maxProbe = maxScroll + height * 0.44;
    if (maxScroll > 1 && b3e > maxProbe && maxProbe > b3s + 120) {
      b3e = maxProbe;
    }
    const heroStart = hero ? Math.max(height * 0.44, hero.top + hero.height * 0.42) : height * 0.44;
    const heroEnd = ai
      ? Math.max(heroStart + 120, ai.top + Math.min(ai.height * 0.28, height * 0.28))
      : proof
        ? b1e
        : heroStart + 420;

    bands = {
      hasSections: Boolean(proof || gpu || eco),
      hasProof: Boolean(proof),
      hasGpu: Boolean(gpu),
      hasEco: Boolean(eco),
      heroStart,
      heroEnd,
      b1s,
      b1e,
      b2s,
      b2e,
      b3s,
      b3e,
    };

    sampledOffset = undefined;
    select(offset);
  }

  function select(offset, force = false) {
    if (!force && sampledOffset === offset) return false;
    sampledOffset = offset;
    const prevChapter = st.chapter;
    const prevScene = st.activeScene;
    const probeY = offset + height * 0.44;
    let active = chapters[0]?.name === "hero" ? chapters[0] : null;
    for (const item of chapters) {
      const atEnd = item.name === "install" && maxScroll > 1 && offset >= maxScroll - 2;
      if (atEnd || item.top <= probeY) active = item;
    }

    let gridTarget = 0;
    let jetTarget = 0;
    let camera;
    if (bands.hasSections) {
      const b1 = bands.hasProof ? smoothstep(bands.b1s, bands.b1e, probeY) : 0;
      const b2 = bands.hasGpu ? smoothstep(bands.b2s, bands.b2e, probeY) : 0;
      const b3 = bands.hasEco ? smoothstep(bands.b3s, bands.b3e, probeY) : 0;
      const heroWeight = 1 - smoothstep(bands.heroStart, bands.heroEnd, probeY);
      gridTarget = b1 * (1 - b2);
      jetTarget = b2 * (1 - b3);
      camera = [b1, b2, b3, heroWeight];
    } else {
      const s = clamp(offset / maxScroll, 0, 1);
      camera = [
        smoothstep(0.0, 0.34, s),
        smoothstep(0.27, 0.61, s),
        smoothstep(0.60, 0.94, s),
        1 - smoothstep(0.01, 0.30, s),
      ];
    }

    const chapterName = active?.name ?? "hero";
    controls.updateAutoBlend(chapterName, gridTarget, jetTarget, camera);
    return chapterName !== prevChapter || st.activeScene !== prevScene;
  }

  function dispose() {
    chapters = [];
  }
  return { measure, select, dispose };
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

  // modeCtrl: (jetMix, heroFocus, quality [0=1x fast/mobile, 1=2x RGSS desktop], reducedMotion)
  out[8] = st.jetMix;
  out[9] = st.heroFocus;
  out[10] = st.quality;
  out[11] = st.reducedMotion ? 1 : 0;

  // bgColor (.w carries canvas pixel height for resolution-independent ring anti-aliasing)
  out[12] = lerp(PALETTE.darkBg[0], PALETTE.lightBg[0], tm);
  out[13] = lerp(PALETTE.darkBg[1], PALETTE.lightBg[1], tm);
  out[14] = lerp(PALETTE.darkBg[2], PALETTE.lightBg[2], tm);
  out[15] = st.height;

  // surfaceColor
  out[16] = lerp(PALETTE.darkSurface[0], PALETTE.lightSurface[0], tm);
  out[17] = lerp(PALETTE.darkSurface[1], PALETTE.lightSurface[1], tm);
  out[18] = lerp(PALETTE.darkSurface[2], PALETTE.lightSurface[2], tm);
  out[19] = 0;

  // terracottaColor
  out[20] = PALETTE.terracotta[0];
  out[21] = PALETTE.terracotta[1];
  out[22] = PALETTE.terracotta[2];
  out[23] = 0;

  // ochreColor
  out[24] = lerp(PALETTE.darkOchre[0], PALETTE.lightOchre[0], tm);
  out[25] = lerp(PALETTE.darkOchre[1], PALETTE.lightOchre[1], tm);
  out[26] = lerp(PALETTE.darkOchre[2], PALETTE.lightOchre[2], tm);
  out[27] = 0;

  // tealColor
  out[28] = PALETTE.teal[0];
  out[29] = PALETTE.teal[1];
  out[30] = PALETTE.teal[2];
  out[31] = 0;

  // liveControls: (lensStrength, doppler, exposure, gridMix)
  out[32] = st.lensing;
  out[33] = st.doppler;
  out[34] = st.exposure;
  out[35] = st.gridMix;

  // cameraChoreo: (bank, dive, exitFlight, hero)
  out[36] = st.camBank;
  out[37] = st.camDive;
  out[38] = st.camExit;
  out[39] = st.camHero;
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
  const initialMode = parseModeValue(props.mode ?? props.visualMode, -1);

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
    mode: initialMode,
    autoMode: initialMode === -1,
    chapter: "hero",
    visualMode: initialMode === -1 ? 0 : initialMode,
    activeScene: SCENES[initialMode === -1 ? 0 : initialMode],
    jetMix: initialMode === 1 ? 1 : 0,
    gridMix: initialMode === 2 ? 1 : 0,
    lensing: LIVE_DEFAULTS.lensing,
    doppler: LIVE_DEFAULTS.doppler,
    exposure: LIVE_DEFAULTS.exposure,
    camBank: 0,
    camDive: 0,
    camExit: 0,
    camHero: 1,
    heroFocus: clamp(Number(props.heroFocus ?? 0) || 0, 0, 1),
    quality: 0,
    reducedMotion: Boolean(motionQuery?.matches),
  };

  const controls = createSceneControls(st, el, win, renderFrameNow);
  const layout = createChapterLayout({ doc, win, st, controls });
  const uniforms = new Float32Array(UNIFORM_FLOATS);
  let canvas = null;
  let renderer = null;
  let rafId = 0;
  let revealTimer = 0;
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

  function releaseRevealLayer(targetCanvas) {
    if (revealTimer) {
      clearTimeout(revealTimer);
      revealTimer = 0;
    }
    if (targetCanvas && targetCanvas.style.willChange !== "auto") {
      targetCanvas.style.willChange = "auto";
    }
  }

  function createCanvasElement() {
    releaseRevealLayer(canvas);
    const c = doc.createElement("canvas");
    c.className = "spur-gfx-backdrop-canvas";
    c.setAttribute("aria-hidden", "true");
    c.style.display = "block";
    c.style.width = "100%";
    c.style.height = "100%";
    c.style.pointerEvents = "none";
    c.style.opacity = "0";
    c.style.transition = st.reducedMotion ? "none" : "opacity 650ms cubic-bezier(0.22, 1, 0.36, 1)";
    c.style.willChange = st.reducedMotion ? "auto" : "opacity";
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
    if (!win || !doc) return false;
    const docEl = doc.documentElement;
    const isMobile = isMobileViewport();
    const nextViewW = Math.max(1, Number(win.innerWidth ?? docEl?.clientWidth ?? 1280) || 1280);
    const nextViewH = Math.max(1, Number(win.innerHeight ?? docEl?.clientHeight ?? 720) || 720);
    let changed = false;
    // Keep cachedViewH stable mid-scroll on mobile when only Safari's URL bar shifts height.
    if (force || !isMobile || nextViewW !== cachedViewW || Math.abs(nextViewH - cachedViewH) >= 140) {
      if (nextViewW !== cachedViewW || nextViewH !== cachedViewH) changed = true;
      cachedViewW = nextViewW;
      cachedViewH = nextViewH;
    }
    const scrollH = Number(docEl?.scrollHeight ?? doc.body?.scrollHeight ?? 0) || 0;
    const nextMaxScroll = Math.max(1, scrollH - cachedViewH);
    if (nextMaxScroll !== cachedMaxScroll) changed = true;
    cachedMaxScroll = nextMaxScroll;
    return changed;
  }

  function readScrollProgress() {
    if (!win || !doc) return 0;
    st.scrollY = Number(win.scrollY ?? win.pageYOffset ?? doc.documentElement?.scrollTop ?? 0) || 0;
    return clamp(st.scrollY / cachedMaxScroll, 0, 1);
  }

  syncScrollMetrics(true);
  st.targetScroll = readScrollProgress();
  st.scrollProgress = st.targetScroll;
  layout.measure(cachedViewH, cachedMaxScroll);

  function renderFrameNow() {
    if (disposed || !renderer || !canvas) return;
    packFrameUniforms(uniforms, st);
    renderer.render(st.width, st.height);
    renderedFrames += 1;
    if (!canvasRevealed && (renderedFrames >= 2 || st.reducedMotion)) {
      canvasRevealed = true;
      const revealedCanvas = canvas;
      revealedCanvas.style.opacity = "1";
      if (st.reducedMotion) {
        releaseRevealLayer(revealedCanvas);
      } else {
        const onRevealEnd = (ev) => {
          if (ev && ev.propertyName && ev.propertyName !== "opacity") return;
          revealedCanvas.removeEventListener?.("transitionend", onRevealEnd);
          releaseRevealLayer(revealedCanvas);
        };
        revealedCanvas.addEventListener?.("transitionend", onRevealEnd);
        revealTimer = setTimeout(() => {
          revealedCanvas.removeEventListener?.("transitionend", onRevealEnd);
          releaseRevealLayer(revealedCanvas);
        }, 760);
      }
    }
  }

  // Open backend: WebGPU first (deferred probe before canvas context creation), WebGL2 fallback.
  // Never fetch or preload WGSL on clients where navigator.gpu is absent.
  async function openBackend() {
    const force = props.forceBackend;
    createCanvasElement();
    syncCanvasSize(true);

    const hasWebGpu = Boolean(nav?.gpu && typeof nav.gpu.requestAdapter === "function");
    if (force !== "webgl2" && hasWebGpu) {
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

  // Under prefers-reduced-motion: reduce, only re-render on discrete chapter/scene changes,
  // never on every scroll pixel.
  const onScroll = () => {
    if (!st.reducedMotion) return;
    st.targetScroll = readScrollProgress();
    const chapterChanged = layout.select(st.scrollY);
    if (!chapterChanged) return;
    st.scrollProgress = st.targetScroll;
    st.scrollVelocity = 0;
    controls.advance(0, true);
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
    if (disposed) return;
    const canvasChanged = syncCanvasSize();
    const metricsChanged = syncScrollMetrics();
    if (!canvasChanged && !metricsChanged) return;
    layout.measure(cachedViewH, cachedMaxScroll);
    if (st.reducedMotion) {
      st.targetScroll = readScrollProgress();
      st.scrollProgress = st.targetScroll;
      st.scrollVelocity = 0;
      layout.select(st.scrollY, true);
      controls.advance(0, true);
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
      st.targetScroll = readScrollProgress();
      layout.select(st.scrollY, true);
      controls.advance(0, true);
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
    resizeObserver = new globalThis.ResizeObserver(onResize);
    resizeObserver.observe(el);
    if (doc?.body) resizeObserver.observe(doc.body);
  }

  let themeObserver = null;
  if (typeof globalThis.MutationObserver === "function" && doc?.documentElement) {
    themeObserver = new globalThis.MutationObserver(() => {
      const t = readDocumentTheme(doc, null);
      props.theme = undefined;
      const nextThemeMix = t === "light" ? 1 : 0;
      if (nextThemeMix === st.targetThemeMix) return;
      st.targetThemeMix = nextThemeMix;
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

    // Cover fast jumps over the observer band and short final chapters.
    layout.select(st.scrollY);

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
      6.2,
      dt,
    );
    if (Math.abs(st.themeMix - st.targetThemeMix) < 0.0005 && Math.abs(st.themeVel) < 0.001) {
      st.themeMix = st.targetThemeMix;
      st.themeVel = 0;
    }

    controls.advance(dt);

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
    let changed = false;
    if (next.visualMode !== undefined || next.mode !== undefined) {
      const prevMode = st.mode;
      const prevScene = st.activeScene;
      controls.setMode(parseModeValue(next.mode ?? next.visualMode, st.mode));
      if (st.mode !== prevMode || st.activeScene !== prevScene) changed = true;
    }
    if (next.heroFocus !== undefined) {
      const nextFocus = clamp(Number(next.heroFocus) || 0, 0, 1);
      if (nextFocus !== st.heroFocus) changed = true;
      st.heroFocus = nextFocus;
    }
    if (next.quality !== undefined) {
      const nextQuality = computeAdaptiveQuality();
      if (nextQuality !== st.quality) changed = true;
      st.quality = nextQuality;
    }
    const nextTheme = readDocumentTheme(doc, props.theme);
    const nextThemeMix = nextTheme === "light" ? 1 : 0;
    if (nextThemeMix !== st.targetThemeMix) changed = true;
    st.targetThemeMix = nextThemeMix;
    if (st.reducedMotion && changed) {
      controls.advance(0, true);
      st.themeMix = st.targetThemeMix;
      st.themeVel = 0;
      renderFrameNow();
    }
  }

  function dispose() {
    if (disposed) return;
    disposed = true;
    if (rafId) { cancelRafFn(rafId); rafId = 0; }
    releaseRevealLayer(canvas);
    resizeObserver?.disconnect?.();
    layout.dispose();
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
    visualMode: st.visualMode,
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
    setLiveUniforms: controls.setLiveUniforms,
    resetLiveUniforms: controls.resetLiveUniforms,
    getLiveUniforms: controls.getLiveUniforms,
    getTargets: controls.getTargets,
    update(nextNode) {
      if (!disposed) applyNextProps(nextNode);
    },
    unmount: dispose,
    dispose,
  };
}

export default mountSpurGfxStage;
