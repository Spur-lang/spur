# Spur: The Math-Native Systems Paradigm

Every serious math-heavy system today is held together with duct tape. A robotics team prototypes control laws in Python, rewrites them in C++ for real-time speed, writes separate CUDA or WGSL shaders for the GPU, and prays nobody mixed meters with feet or WorldSpace with CameraSpace. A fintech team builds ledgers in Go or Java, bolts on a heap-allocated `BigDecimal` library, and still hits runtime panics in production. An AI team ships a 4 GB Python + PyTorch runtime just to differentiate a tiny neural controller that should fit in 40 KB on a drone.

**Spur is not Rust with a math crate, and it is not Python with a C extension.** Spur is a **Math-Native Systems Paradigm**: pure functions by default, value semantics with zero garbage collection, a built-in theorem prover, and native CPU, embedded, WASM, and GPU compilation in one language.

In older languages, safety slows you down and speed forces you into undefined behavior. In Spur, **mathematical safety is what unlocks speed**: when the compiler can *prove* an index is in bounds, an integer never overflows, or a function obeys an algebraic law, it deletes the runtime checks and unlocks hardware optimizations automatically.

> [!IMPORTANT]
> **Strict Honesty Split (For Humans & Reviewing AI Agents):**
> This document is divided cleanly into two parts:
> - **Part 1** lists only what **ships and compiles in this repository today**, with exact file paths you can inspect directly.
> - **Part 2** lays out the **Spur Math Powerhouse Roadmap** (planned target design). Every Part 2 code block is explicitly marked `-- Planned roadmap syntax` so nobody mistakes a roadmap design for today's parser.

---

## Part 1 — What Ships & Compiles Today (Verifiable Receipts)

Spur already ships the foundation of a math-native systems language—not as third-party libraries, but wired straight into the parser, typechecker, prover, and backends.

### 1. Overflow-Trapping Integers & Lean-Proved Arithmetic Kernel

Silent integer wraparound is the root cause of countless robotics crashes, crypto bugs, and buffer overflows. In Spur, `+`, `-`, `*`, and unary `-` on all signed and unsigned integer widths (`Int8..128`, `UInt8..128`, with `Int = Int64`) check for overflow and trap cleanly (`Overflow`). Division or remainder by zero traps (`DivZero`), and narrowing `as` casts trap on out-of-range values (`Cast`). When you genuinely *want* wraparound math (hashes, ring buffers, checksums), you ask for it explicitly with `wrappingAdd`, `wrappingSub`, and `wrappingMul`.

The compiler's own arithmetic predicates and interval bounds live in a pure, Lean-proved microkernel (`kernels/arith.spur`), wired directly into constant folding (`frontend/flat_check/const_eval.spur`), range optimization (`ir/opt_ranges.spur`), and the VM (`backends/vm/integer.spur`).

```spur
function safeDelta(current: UInt8, step: UInt8) returns Int
do
  let wrapped: UInt8 = wrappingAdd(current, step)
  let exact: Int = (current as Int) + (step as Int)
  return exact - (wrapped as Int)
end
```

### 2. Built-In Exact Base-10 `Decimal` (Money Without Rounding Drift)

In IEEE-754 binary floating point, `0.1 + 0.2 != 0.3`. Spur ships a first-class, stack-value 128-bit exact base-10 `Decimal` (up to 34 significant digits, fractional scales `0..28`). Addition, subtraction, multiplication, unary negation, and comparisons are exact—and unrounded `/` and `%` are **rejected at compile time** so silent financial rounding never slips into a ledger.

- **Receipts:** Exact scaling, alignment, and rounding modes (`RoundTrunc`, `RoundHalfEven`, `RoundHalfAway`) live in [`kernels/decimal.spur`](../../kernels/decimal.spur) and are tested up to 34-digit boundaries in [`runtime/spur/values_abi_tests.spur`](../../runtime/spur/values_abi_tests.spur).

```spur
function invoiceTotal(unitCents: Int, qty: Int) returns Decimal
do
  let price = decimalFromScaled(unitCents, 2)
  let count = decimalFromInt(qty)
  let taxFee: Decimal = 1.25
  return price * count + taxFee
end
```

### 3. Zero-Cost Nominal `unit` Types

NASA lost the $125M Mars Climate Orbiter because one module spoke pound-seconds and another spoke newton-seconds—both stored as bare numbers. Spur lets you wrap any numeric base type (`Int`, `Int8..128`, `UInt8..128`, `Float`, `Float32`, `Float64`, `Decimal`) in a nominal `unit` that compiles to the exact same machine register at **zero runtime cost**:

```spur
unit Meters: Int
unit Feet: Int

function altitudeMargin(actual: Meters, floor: Meters) returns Meters
do
  return actual - floor
end

-- Won't compile: `Meters` and `Feet` cannot be mixed or cast directly.
-- let broken = 100 Meters + 300 Feet
```

### 4. Refined Integer Types, Record `invariant`s, Contracts, Quantifiers & `law`s

You do not need an external formal-methods dialect to state mathematical facts about your code. Spur builds specifications directly into the language:

- **Refined integer types (`type ... where`):** `type Port = Int where self >= 1 and self <= 65535` checks constants at compile time and enforces bounds automatically.
- **Record `invariant`s:** Rules like `invariant balance >= 0` and `invariant balance <= limit` live inside the `record` itself.
- **Contracts (`requires` / `ensures`), quantifiers (`forall` / `exists`), `implies`, and algebraic `law` blocks:**

```spur
type Percent = Int where self >= 0 and self <= 100

function boundedMidpoint(low: Int, high: Int) returns Int
  requires low >= 0 and low <= high and high <= 1_000_000
  ensures result >= low and result <= high
do
  return low + (high - low) / 2
end

function allNonNegative(values: List<Int>) returns Bool
  ensures result implies (forall i in 0..listLength(values) => listGet(values, i) >= 0)
do
  for i in 0..listLength(values)
    if listGet(values, i) < 0
      return false
    end
  end
  return true
end

law midpointSymmetric(a: Int, b: Int)
  requires a >= 0 and a <= b and b <= 1_000_000
  ensures boundedMidpoint(a, b) >= a and boundedMidpoint(a, b) <= b
end
```

- **Receipts:** Real `law` declarations with Lean proofs ship in [`kernels/arith.spur`](../../kernels/arith.spur) (e.g., `addFitsCommutes`, `intervalAddSound`); quantifier parsing and verification live in [`frontend/flat/parse_atoms.spur`](../../frontend/flat/parse_atoms.spur) and [`prove/walk_quantifiers.spur`](../../prove/walk_quantifiers.spur).

### 5. Built-In Tiered Verification Stack & `--elide-proved` (Safety That Makes Code Faster)

Spur's built-in prover (`prove/VERIFICATION_MODEL.md`) is fail-closed and tiered:

1. **Tier 0 local prover** ([`prove/tier0_intervals.spur`](../../prove/tier0_intervals.spur), [`prove/entail.spur`](../../prove/entail.spur)): instant interval, constant, and structural proofs with zero external dependencies.
2. **7-rule non-searching certificate kernel** ([`prove/cert_types.spur`](../../prove/cert_types.spur), [`prove/cert_rules.spur`](../../prove/cert_rules.spur)): a tiny trusted checker validating acyclic proof DAGs across exactly 7 mathematical-integer rules (`CertKnown`, `CertCombine`, `CertDivRound`, `CertCaseSplit`, `CertMulNonNeg`, `CertCongruence`, `CertLaw`).
3. **External SMT & Lean 4 backends** (`--solver auto|tier0|z3|bitwuzla|cross|lean`): escalates to Z3, Bitwuzla, dual-solver cross-checking ([`prove/solver_schedule.spur`](../../prove/solver_schedule.spur)), or Lean 4 kernel proofs ([`backends/formal/lean_emit.spur`](../../backends/formal/lean_emit.spur))—backed by 20 pure Lean-proved microkernels in `kernels/*.spur` (`0 sorry`, standard axioms only).
4. **Certified check elision (`--elide-proved`, default on in `--release`):** When the prover proves an overflow check, division check, cast, or bounds check can never fail, the Lean-proved elision gate ([`kernels/elide.spur`](../../kernels/elide.spur)) issues a per-site certificate ([`prove/elision_raw_certs.spur`](../../prove/elision_raw_certs.spur) -> `CertifiedRawTable` in [`ir/verify_raw_certs.spur`](../../ir/verify_raw_certs.spur)) and **deletes the runtime check completely**. Uncertified `$raw.*` ops are rejected fail-closed at the IR boundary.

That is the paradigm payoff in one sentence: **checked-by-default math with zero runtime check overhead wherever the prover proves safety.**

### 6. Native SIMD Vectors/Matrices & 4 GPU Shader Targets in One Language

Math-heavy code shouldn't have to leave its host language to hit vector hardware or GPUs. Today Spur ships built-in GPU/SIMD math types (`Vec2f`, `Vec3f`, `Vec4f`, `Vec2h`, `Vec4h`, `Vec2i`, `Vec3i`, `Vec4i`, `Vec2u`, `Vec3u`, `Vec4u`, `Mat2f`, `Mat3f`, `Mat4f`, and GPU layout `Float16`) with exact portable `std140`/`std430`/Metal layout verification (`gpu_layout`), plus **4 GPU shader targets** compiled through one shared `compileDeviceModule` pipeline:

- **SPIR-V** (`backends/devices/spirv_emit.spur`)
- **WGSL** (`backends/devices/wgsl.spur`)
- **Metal Shading Language / MSL** (`backends/devices/msl_emit.spur`)
- **GLSL** (`backends/devices/glsl_webgl*.spur`)

Even GPU traps are sound: all 4 emitters share a barrier-safe first-fault-wins trap protocol ([`backends/devices/gpu_trap_emit.spur`](../../backends/devices/gpu_trap_emit.spur)) so masked lanes never diverge across workgroup barriers, paired with GPU check elision ([`prove/gpu_elision.spur`](../../prove/gpu_elision.spur)).

- **Receipts:** [`frontend/flat_check/gpu_types.spur`](../../frontend/flat_check/gpu_types.spur), [`backends/BACKENDS_MODEL.md`](../../backends/BACKENDS_MODEL.md), and [`backends/devices/gpu_pipeline.spur`](../../backends/devices/gpu_pipeline.spur).

```spur
gpu_layout record TransformParams
  mvp: Mat4f
  gain: Float32
end

gpu vertex function transformPoint(params: Uniform<TransformParams>, pos: Vec4f) returns Vec4f
do
  let p = uniformRead(params)
  return mat4fMulVec4f(p.mvp, pos)
end
```

---

## Part 2 — The Spur Math Powerhouse Roadmap (Planned / Target Design)

> [!NOTE]
> Everything in Part 2 is **planned target design**—not parsed by today's compiler yet. Every code snippet below is tagged `-- Planned roadmap syntax`.

Why can Spur deliver all 17 of these superpowers cohesively where C, Rust, Go, and Zig struggle to bolt them on? Because Spur already has the four structural pillars these features require:

1. **Pure functions by default (`effects none`)** (no hidden global mutation breaking differentiation, symbolic simplification, solver inlining, or GPU offload).
2. **Value semantics with O(1) CoW and no aliasing pointers** (no `restrict` guesswork, no borrow-checker fights on matrices or CAD graphs, and instant zero-copy snapshots/undo).
3. **A built-in prover and `law` system** (safety contracts, matrix structure, and algebraic rules are first-class compiler knowledge, not comments).
4. **One compiler pipeline across CPU, bare-metal embedded, WASM, and 4 GPU backends** (write a physical, ML, or CAD math kernel once, verify it once, run it anywhere).

---

### Superpower 1: Level 3 Units of Measure (CPU, Embedded & GPU)

Today's `unit` catches `Meters + Feet`, which is Level 1 (distinct labels). **Level 3 Units of Measure** gives the compiler full **dimensional exponent algebra**—just like F# units of measure, except working at **zero runtime cost across native CPU, bare-metal microcontrollers, and GPU shaders**.

Multiply `Meters * Meters` and the compiler infers `Meters^2`. Divide `Meters / Seconds` and you get velocity. Take `sqrt(Meters^2)` and you get `Meters`; try `sqrt(Meters)` and the compiler stops you cold with a crystal-clear dimensional error. Define named aliases like `unit Newtons = Kilograms * Meters / Seconds^2` and they unify seamlessly with their expanded dimensions.

```spur
-- Planned roadmap syntax
unit Meters: Float64
unit Seconds: Float64
unit Kilograms: Float64
unit Newtons = Kilograms * Meters / Seconds^2

function kineticForce(mass: Kilograms, distance: Meters, dt: Seconds) returns Newtons
  requires dt > 0.0 Seconds
do
  let accel: Meters / Seconds^2 = (2.0 * distance) / (dt * dt)
  return mass * accel
end

function diagonal(w: Meters, h: Meters) returns Meters
do
  return sqrt(w * w + h * h)   -- sqrt(Meters^2) -> Meters!
end

-- Compile error: `sqrt` requires even dimension exponents; got `Meters^1`
-- let invalid = sqrt(5.0 Meters)
```

- **Why other languages struggle:** In C++ and Rust, dimensional analysis is bolted on via giant template/const-generic trait libraries (`uom`, `mp-units`) that explode compile times, produce 80-line type errors, and vanish the moment you cross into a GPU shader. Making dimension exponents a tiny built-in integer vector in Spur's typechecker makes errors 1 line long, compile time instant, and GPU/CPU sharing effortless.

---

### Superpower 2: Chained Mathematical Comparisons

Every mathematician, physicist, and engineer writes `0 <= x < n` or `1 <= port <= 65535`. Almost every systems language forces you to repeat the middle variable (`x >= 0 and x < n`), inviting subtle copy-paste typos (`x >= 0 and y < n`) and double-evaluating expressions.

Spur will support clean, single-evaluation chained comparisons everywhere—in `if`, `where`, `requires`, `ensures`, and `invariant`:

```spur
-- Planned roadmap syntax
type Port = Int where 1 <= self <= 65535

function isInsideBox(x: Int, y: Int, width: Int, height: Int) returns Bool
do
  return 0 <= x < width and 0 <= y < height
end
```

- **Why it fits Spur:** Because Spur's contracts, refinements, and `invariant`s are everyday code, letting bounds read like real math cuts visual noise in half and reduces bugs for both humans and code-generating AIs.

---

### Superpower 3: Compile-Time Shape-Checked Matrices & Tensors

In NumPy, PyTorch, and C++ Eigen, a shape mismatch (`3x4` times `5x2`) often compiles fine and crashes hours into a training run or mid-flight on a robot. In Spur, matrix and tensor dimensions are checked at compile time—and **compose cleanly with Level 3 Units of Measure**:

```spur
-- Planned roadmap syntax
function projectVelocity(
  jacobian: Matrix<3, 4, Float32>,
  jointRates: Vector<4, Radians / Seconds>
) returns Vector<3, Meters / Seconds>
do
  return jacobian * jointRates   -- (3x4) * (4x1) -> (3x1), shape & units checked at compile time!
end

-- Compile error: cannot multiply `Matrix<3, 4>` by `Matrix<5, 2>` (inner dimensions 4 != 5)
-- let broken = a_3x4 * b_5x2
```

- **Why other languages struggle:** Python checks shapes at runtime; Rust's `const` generics still lack stable arithmetic expressions (`N + M`, `M * K`) without nightly hacks; C++ templates hide simple dimension bugs under pages of SFINAE noise. Spur's typechecker already includes an integer solver (`tier0`), making compile-time dimension checking a first-class feature.

---

### Superpower 4: Coordinate-Space-Safe Vectors

In 3D games, VR headsets, drones, and autonomous vehicles, one of the deadliest silent bugs is adding a vector in `WorldSpace` to a vector in `CameraSpace` or `RobotBodySpace`. Both have type `Vec3f`. Both have units `Meters`. The math runs without a single warning—and the drone steers into a wall.

Spur tags vectors with a **zero-cost phantom coordinate space**, so the compiler physically refuses to mix frames unless you apply an explicit typed `Transform<FromSpace, ToSpace>`:

```spur
-- Planned roadmap syntax
space WorldSpace
space CameraSpace
space RobotFrame

function targetInCamera(
  worldToCamera: Transform<WorldSpace, CameraSpace>,
  obstacle: Vec3<Meters, WorldSpace>
) returns Vec3<Meters, CameraSpace>
do
  return worldToCamera * obstacle
end

-- Compile error: cannot add `Vec3<Meters, WorldSpace>` and `Vec3<Meters, CameraSpace>`
-- let crash = worldPos + cameraOffset
```

- **Why it fits Spur:** Zero extra bytes in memory, identical SIMD instructions to raw `Vec3f`, and enforced seamlessly across both CPU game/robotics logic and GPU vertex/compute shaders.

---

### Superpower 5: Zero-`NaN` & Prover-Elided Math Contracts

In C, C++, Rust, and JavaScript, `sqrt(-1.0)` or `acos(1.00001)` silently produces `NaN`. That single `NaN` quietly poisons every downstream sum, matrix multiply, and PID loop until an entire simulation or trading book turns to garbage.

Spur turns math domains into **proved contracts**—and then uses `--elide-proved` to delete the runtime checks whenever your preconditions guarantee validity:

```spur
-- Planned roadmap syntax
function safeSqrt(x: FiniteFloat64) returns FiniteFloat64
  requires x >= 0.0
  ensures result >= 0.0
do
  return sqrt(x)       -- domain check `x >= 0.0` proved & elided at compile time!
end

function safeRatio(a: FiniteFloat64, b: FiniteFloat64) returns FiniteFloat64
  requires b != 0.0
do
  return a / b         -- div-by-zero check proved & elided; never returns NaN or Inf!
end
```

- **Why other languages struggle:** Without a built-in prover, checking `sqrt`, `acos`, `log`, and `/` on every call either costs runtime branches or gets abandoned in favor of silent `NaN` propagation. Spur checks by default *and* proves the checks away in `--release`.

---

### Superpower 6: All Real-World Number Systems in One Language

Real engineering does not live on `Int64` and `Float64` alone. Different domains need fundamentally different number semantics—and Spur puts all of them under one consistent, zero-GC roof:

| Number System | Status | Built For | Key Guarantee |
|---|---|---|---|
| **`Int8..128` / `UInt8..128`** | **Ships today** | Systems, parsers, indexing, crypto | Overflow-trapping by default; explicit `wrapping*` |
| **`Float32` / `Float64`** | **Ships today** | General scientific & GPU math | IEEE-754 hardware speed |
| **`Decimal`** | **Ships today** | Money, invoices, tax, accounting | Exact base-10 (34 digits); no hidden `/` rounding |
| **`Rational`** | **Planned** | Exact geometry, CAD, music/timing, symbolic math | Exact fractions: `1/3 + 1/3 + 1/3 == 1` with zero drift |
| **`Fixed<Bits, Scale>`** | **Planned** | No-FPU microcontrollers, audio/DSP, deterministic lockstep games | Bit-for-bit identical across x86, ARM, RISC-V, WASM |
| **`Complex<T>`** | **Planned** | FFTs, radar, RF signal processing, quantum & control theory | Native real+imag value type lowering cleanly to SIMD |
| **`Quaternion`** | **Planned** | 3D games, drones, satellites, robotics | Built-in `invariant normSquared == 1.0`—zero gimbal lock |

```spur
-- Planned roadmap syntax
function exactThirds() returns Rational
do
  let third: Rational = 1 / 3
  return third + third + third    -- exact `1`, never 0.9999999999999999
end

function dspLowPass(sample: Fixed<32, 16>, prev: Fixed<32, 16>, alpha: Fixed<32, 16>) returns Fixed<32, 16>
do
  return prev + alpha * (sample - prev)   -- bit-identical on Cortex-M0, x86, and WASM
end
```

---

### Superpower 7: Built-In Automatic Differentiation (`grad` / `diff`) on CPU, Embedded & GPU

Training neural networks, optimizing trajectories, solving inverse kinematics, or pricing financial derivatives all need exact gradients. Today that forces you to pull in a 4 GB Python + PyTorch/JAX runtime, build dynamic tape graphs at runtime, and lose static safety.

Because Spur functions are **pure value functions** with explicit effects, the compiler itself can generate exact forward-mode (`diff`) and reverse-mode (`grad`) derivatives at compile time—with **zero tape allocation**, **zero Python runtime**, and direct compilation to native CPU, 32 KB microcontrollers, and GPU shaders:

```spur
-- Planned roadmap syntax
function loss(weight: Float32, bias: Float32, x: Float32, target: Float32) returns Float32
do
  let pred = weight * x + bias
  let err = pred - target
  return err * err
end

function trainStep(w: Float32, b: Float32, x: Float32, y: Float32, lr: Float32) returns (Float32, Float32)
do
  let (dw, db) = grad(loss, wrt: (w, b))(w, b, x, y)
  return (w - lr * dw, b - lr * db)
end
```

- **Why other languages struggle:** Differentiating arbitrary C++ or Rust code is a nightmare because of aliased pointers, hidden side effects, and heap mutation inside functions. Spur's pure-by-default value semantics make compiler-level automatic differentiation clean, local, and safe to lower straight onto a GPU compute kernel or bare-metal flight controller.

---

### Superpower 8: Proved `law`s Unlocking Faster-Than-C Optimizations

Why do C and Rust compilers frequently refuse to auto-vectorize loops or fuse numerical pipelines? Two reasons:

1. **Aliasing & side effects:** The compiler cannot be sure two pointers don't overlap or that a helper function doesn't mutate global state.
2. **Unproved algebra:** Reassociating `(a + b) + c` into SIMD lanes is illegal in general unless the programmer slams the global `-ffast-math` sledgehammer—which silently breaks NaNs, infinities, and precision across the entire binary.

Spur already has pure value functions (zero pointer aliasing!) and first-class `law` blocks. In the Math Powerhouse roadmap, **proved `law`s feed directly into the optimizer**:

- Proved **associativity & commutativity** legally unlock parallel SIMD tree reductions and GPU workgroup reductions—without `-ffast-math`!
- Proved **monotonicity & interval bounds** legally eliminate bounds checks, overflow checks, and dead branches across entire loops.
- Proved **purity & fusion laws** (`map(f, map(g, xs)) == map(compose(f, g), xs)`) legally fuse multi-pass array pipelines into a single cache-hot loop or single GPU dispatch.

```spur
-- Planned roadmap syntax
law combineAssociative(a: Energy, b: Energy, c: Energy)
  ensures combine(combine(a, b), c) == combine(a, combine(b, c))
end

-- Because `combineAssociative` is proved, the compiler may legally tree-reduce
-- `reduce(items, combine)` across AVX-512 SIMD lanes or a GPU workgroup.
```

**Safety does not compete with performance in Spur. Proofs *are* the optimization hints—except the compiler verifies them instead of trusting you blindly.**

---

### Superpower 9: Verified Numeric Error Bounds (Interval / Precision Proofs)

For aerospace guidance, medical devices, and quantitative finance, "it passed 10,000 unit tests" is not enough. You want a mathematical guarantee that a fast approximation (say, a polynomial `sin` or a fixed-point filter) stays within `±1e-6` of the true real-number value across **every single valid input**, not just the test cases you happened to pick.

Building directly on Spur's existing interval domain (`kernels/arith.spur`, `prove/tier0_intervals.spur`) and Lean/SMT extractors, Spur will let you write and verify numeric error envelopes right on the function signature:

```spur
-- Planned roadmap syntax
function fastSin(x: Float32) returns Float32
  requires -3.1415927 <= x <= 3.1415927
  ensures abs(result - realSin(x)) <= 1.0e-5
do
  -- Chebyshev / minimax polynomial approximation verified across the full interval
  ...
end
```

---

### Superpower 10: Compile-Time Symbolic Simplification & Numerical Stability

In real scientific and engineering code, writing the textbook formula is often both slow and numerically fragile. Subtracting two nearly equal floating-point numbers (`sqrt(x + 1.0) - sqrt(x)` for large `x`, or `exp(x) - 1.0` near `0`) causes **catastrophic cancellation**, silently wiping out digits of precision. Meanwhile, composed formulas built from generic helpers or `grad` derivatives accumulate redundant terms like `(a + b) - a` or `sin(x)^2 + cos(x)^2`.

Spur puts **Mathematica-style symbolic simplification and stability rewrites directly inside the compiler**—canceling redundant algebraic terms and rewriting numerically unstable patterns into stable hardware primitives (`log1p`, `expm1`, `hypot`, rationalized conjugates) *before* emitting native CPU SIMD or GPU machine code:

```spur
-- Planned roadmap syntax
function stableStep(x: Float64) returns Float64
  requires x >= 0.0
do
  -- Written naturally like a textbook formula:
  -- Compiler simplifies `sqrt(x + 1.0) - sqrt(x)` -> `1.0 / (sqrt(x + 1.0) + sqrt(x))`
  -- and rewrites `log(1.0 + x)` -> `log1p(x)` before emitting SIMD/GPU code!
  return (sqrt(x + 1.0) - sqrt(x)) + log(1.0 + x)
end
```

- **Why it fits Spur:** C/C++ compilers can't do this safely because arbitrary expressions hide side effects and unproved domains, forcing developers into unsafe `-ffast-math`. Spur's pure functions (`effects none`), value semantics, and built-in prover let the compiler verify domain preconditions (like `x >= 0.0`) so symbolic simplifications and stability rewrites are both mathematically sound and automatic across CPU and GPU.

---

### Superpower 11: Structured Matrices (`Orthogonal`, `Symmetric`, `PositiveDefinite`, `Sparse`)

Most math libraries treat every matrix as a dense bag of floats until runtime. Calling `inverse(M)` on a 3D rotation matrix runs a full Gaussian elimination when the exact inverse is just its transpose (`M^T`)—100× faster and with **zero rounding error**. Solving `A * x = b` on a covariance matrix runs general LU decomposition instead of Cholesky (`L * L^T`) because the compiler has no idea `A` is symmetric positive-definite.

Spur lets you tag mathematical matrix structure directly in the type system (`Orthogonal`, `Symmetric`, `PositiveDefinite`, `Sparse`), so the compiler selects the fastest exact algorithm automatically and **rejects mathematically invalid operations at compile time**:

```spur
-- Planned roadmap syntax
function undoRotation(
  rot: Orthogonal<Matrix<3, 3, Float64>>,
  v: Vec3<Float64>
) returns Vec3<Float64>
do
  return inv(rot) * v    -- Lowers to transpose(rot) * v: 100x faster, zero rounding drift!
end

function solveCovariance(
  cov: PositiveDefinite<Matrix<64, 64, Float64>>,
  rhs: Vector<64, Float64>
) returns Vector<64, Float64>
do
  return solveLinear(cov, rhs)   -- Automatically selects Cholesky (L * L^T) SIMD/GPU kernel!
end

-- Compile error: `cholesky` requires `PositiveDefinite`, got unconstrained `Matrix<64, 64, Float64>`
-- let bad = cholesky(arbitraryMatrix)
```

- **Why it fits Spur:** Algebraic closure rules (`Orthogonal * Orthogonal -> Orthogonal`) integrate cleanly with Spur's contracts and prover; value semantics + O(1) CoW avoid defensive matrix copies; and specialized dense/sparse kernels lower cleanly to AVX/NEON SIMD and GPU compute shaders without runtime dispatch overhead.

---

### Superpower 12: Bit-Identical Reproducible Sums & GPU Reductions (`sumExact`)

Because floating-point addition is not associative (`(a + b) + c != a + (b + c)`), parallel reductions across CPU threads, SIMD lane widths, and GPU workgroups produce subtly different answers from run to run—and completely different answers between x86, ARM, and Metal/Vulkan. In AI training, quantitative finance, climate/physics simulation, and deterministic rollback netcode, that non-deterministic drift turns debugging into a nightmare.

Spur provides first-class **bit-identical reproducible sums and parallel reductions (`sumExact`)** backed by compensated / exact superaccumulator reductions that produce the **exact same bit pattern** regardless of thread count, SIMD width, CPU architecture, or GPU backend:

```spur
-- Planned roadmap syntax
function totalPortfolioRisk(exposures: List<Float64>) returns Float64
do
  -- Bit-for-bit identical across x86 AVX-512, Apple Silicon NEON, WASM, and GPU compute!
  return sumExact(exposures)
end

gpu compute function reduceEnergy(values: StorageBuffer<Float32>) returns Float32
do
  -- Deterministic workgroup reduction with zero thread-scheduling drift
  return sumExact(values)
end
```

- **Why it fits Spur:** Pure functions and alias-free value semantics guarantee reduction inputs never race or mutate mid-pass, and Spur's unified compiler pipeline lets one `sumExact` primitive lower consistently across CPU SIMD and all 4 GPU shader targets (SPIR-V, WGSL, MSL, GLSL).

---

### Superpower 13: Native Projective Geometric Algebra (PGA)

3D graphics, robotics, and physics engines normally juggle six incompatible types—points, direction vectors, lines, planes, quaternions, and 4×4 homogeneous matrices—plus dozens of special-case intersection and transformation formulas.

**Projective Geometric Algebra (PGA)** replaces all of them with **one unified algebraic object**: points, lines, planes, and rigid motions (`Motor3D`, combining rotation *and* translation without gimbal lock) all live in the same algebra, transform with one sandwich product (`motor * geom * ~motor`), and intersect via the meet (`^`) and join (`v`) operators:

```spur
-- Planned roadmap syntax
function moveCameraRay(
  pose: Motor3D<Float32>,
  ray: Line3D<Float32>,
  wall: Plane3D<Float32>
) returns Point3D<Float32>
do
  let movedRay = pose * ray * ~pose   -- One unified rigid transform (rotation + translation, zero gimbal lock)
  return movedRay ^ wall              -- Exact line-plane intersection via the PGA meet operator
end
```

- **Why it fits Spur:** In C++ or Python, geometric algebra libraries either bloat runtime structs with unused zero blades or drown users in unreadable expression templates. Spur's pure value semantics and compile-time symbolic grade pruning eliminate every zero blade at compile time, packing a `Motor3D` straight into two `Vec4f` SIMD registers and lowering identically to CPU and GPU shaders.

---

### Superpower 14: First-Class Probability Distributions (`Normal`, `Uniform`, `Bernoulli`)

Statistical modeling and Monte Carlo simulation today mean either slow Python scripts (`scipy.stats`) or hand-rolled C++ RNG code where negative standard deviations (`std = -0.5`) or invalid probabilities (`p = 1.2`) blow up silently at runtime—and global mutable RNG state ruins reproducibility.

Spur makes probability distributions (`Normal`, `Uniform`, `Bernoulli`) first-class value types with **compile-time proved parameters** (`0.0 <= p <= 1.0`, `std > 0.0`, `low < high`), explicit deterministic seeds that compile straight to vectorized SIMD/GPU Monte Carlo kernels, and seamless integration with Spur's deterministic simulation testing (`dst`):

```spur
-- Planned roadmap syntax
function simulateOptionPayoff(
  spot: Float64,
  strike: Float64,
  vol: Float64,
  seed: UInt64,
  paths: Int
) returns Float64
  requires spot > 0.0 and vol > 0.0 and paths > 0
do
  let shocks = Normal(mean: 0.0, std: vol)   -- `std > 0.0` proved & elided at compile time!
  let rng = Rng::seeded(seed)
  let payoffs = monteCarlo(rng, paths, |sampleRng| do
    let z = sample(shocks, sampleRng)
    return max(0.0, spot * exp(z) - strike)
  end)
  return sumExact(payoffs) / (paths as Float64)
end
```

- **Why it fits Spur:** Spur's prover checks distribution invariants statically and deletes runtime guards via `--elide-proved`; explicit value-threaded RNG state means zero hidden global mutation, making parallel SIMD/GPU Monte Carlo runs 100% deterministic and directly replayable inside `dst`.

---

### Superpower 15: Native Pure-Function Numerical Solvers (`solve`, `minimize`, `integrate`)

Finding a root (`f(x) = 0`), minimizing a cost function, or computing a definite integral normally means calling a C/Fortran library through opaque function pointers (blocking inlining and GPU offload) or handing the problem to Python/SciPy at 100× slower runtime speed.

In Spur, `solve`, `minimize`, and `integrate` are first-class compiler-known numerical primitives operating on pure `effects none` functions. The compiler inlines the target function straight into the solver loop, wires `minimize` automatically to compiler-generated `grad` derivatives, and lowers directly to zero-allocation CPU, bare-metal embedded, or batched GPU loops:

```spur
-- Planned roadmap syntax
function brakingDistance(v: Float64) returns Float64
do
  return 0.05 * v * v + 0.7 * v
end

function maxSafeSpeed(runwayMeters: Float64) returns Float64
  requires runwayMeters > 0.0
do
  -- Root finding inlined into a zero-allocation tight native loop
  return solve(|v| brakingDistance(v) - runwayMeters, bracket: 0.0..200.0, tol: 1.0e-6)
end

function minControlEnergy(initialGain: Float64) returns Float64
do
  -- Automatically differentiates `controlCost` via `grad` at compile time!
  return minimize(controlCost, start: initialGain, tol: 1.0e-6)
end
```

- **Why it fits Spur:** Because Spur functions are pure (`effects none`) with alias-free value semantics, the compiler can freely inline, differentiate (`grad`), symbolically simplify, and even map thousands of independent solves across GPU compute lanes without heap allocation or callback overhead.

---

### Superpower 16: Built-In `BigInt` & Arbitrary-Precision Numbers

Fixed-width 64-bit and 128-bit integers cover systems programming, and 34-digit `Decimal` covers finance—but cryptography, combinatorics, number theory, exact symbolic algebra, and ultra-high-precision scientific constants need numbers that never overflow at any bit width.

Spur adds first-class **`BigInt`** (overflow-free arbitrary-precision integers) and **`BigFloat`** (configurable arbitrary-precision floating point) using Spur's exact same arithmetic operators (`+`, `-`, `*`, `/`, comparisons), contracts, and O(1) Copy-on-Write value semantics:

```spur
-- Planned roadmap syntax
function factorial(n: Int) returns BigInt
  requires n >= 0
do
  var acc: BigInt = 1
  for i in 2..=n
    acc = acc * (i as BigInt)   -- In-place mutation when uniquely owned (O(1) CoW), zero GC!
  end
  return acc
end
```

- **Why it fits Spur:** In GC languages, arbitrary-precision math churns the heap; in C++, big-integer types are awkward bolt-on classes with aliasing and move-semantics traps. Spur's value semantics with O(1) CoW let `BigInt` share buffers cheaply across snapshots and mutate in place when uniquely owned, with zero garbage collection and full compatibility with Spur's prover and `law`s.

---

### Superpower 17: Exact Geometric Predicates & GPU F-Rep / Analytic CAD Geometry

Traditional CAD kernels (OpenCASCADE, Parasolid, ACIS) are 40-year-old C++ monoliths plagued by two notorious nightmares: **floating-point B-Rep boolean crashes** (tiny rounding errors tear non-manifold holes in edges and fillets) and **slow CPU-bound tessellation** that chokes interactive modeling and CNC toolpath generation.

Spur's paradigm fuses three capabilities into a next-generation **120 FPS CAD / CNC geometry stack**:

1. **Instant parametric undo & non-destructive branching:** Model B-Rep topology and CSG feature trees in `Pool<T>` / `Id<T>` arenas backed by Spur's **O(1) Copy-on-Write**—checkpointing or branching an entire 100,000-feature assembly takes O(1) time with zero GC pauses and zero dangling pointers.
2. **Crash-free exact geometric predicates:** Fast floating-point orientation/incircle filters (`orient2d`, `orient3d`, `incircle`) automatically fall back to exact `Rational` / `BigInt` arithmetic only in near-degenerate cases—permanently eliminating floating-point B-Rep boolean crashes while running at native float speed 99.9% of the time.
3. **Hybrid Analytic CSG + GPU F-Rep / Signed Distance Fields with `grad`:** Write smooth blends, fillets, lattices, and analytic CSG surfaces as pure Spur functions, compile them straight to all 4 GPU backends at 120 FPS, and use Spur's built-in `grad` to get **exact analytical surface normals and curvature** at every point—no noisy finite differences required!

```spur
-- Planned roadmap syntax
function filletedBracketSdf(p: Vec3<Millimeters>) returns Millimeters
do
  let plate = sdBox(p, halfSize: Vec3(40.0, 20.0, 5.0))
  let bore = sdCylinderZ(p - Vec3(15.0, 0.0, 0.0), radius: 6.0)
  return smoothSubtract(plate, bore, radius: 1.5)
end

gpu fragment function shadeCadSurface(p: Vec3<Millimeters>) returns Vec3f
do
  -- Exact analytical normal via compile-time `grad` on the GPU—zero finite-difference artifacts!
  let normal = normalize(grad(filletedBracketSdf, wrt: p)(p))
  return normal * 0.5 + Vec3f(0.5, 0.5, 0.5)
end

function robustEdgeSide(a: Vec2<Float64>, b: Vec2<Float64>, c: Vec2<Float64>) returns Sign
do
  -- Fast float filter with automatic exact Rational/BigInt fallback: never misclassifies coplanar edges
  return orient2dExact(a, b, c)
end
```

- **Why it fits Spur:** No other systems language brings every ingredient of modern CAD into one cohesive model—`Pool<T>`/`Id<T>` + O(1) CoW for instant undo/branching, exact `Rational`/`BigInt` geometric predicates for crash-free topology, pure functions + `grad` for exact analytical normals/curvature, Level 3 `Millimeters`/`Inches` units, and native 4-target GPU shaders for 120 FPS F-Rep rendering and CNC simulation.

---

## Why Spur Wins Across Math-Heavy Domains

Instead of stitching together four incompatible languages, runtimes, and verification bolt-ons, one Spur codebase covers the entire stack:

| Domain | Today's Duct-Tape Stack | The Spur Math-Native Paradigm |
|---|---|---|
| **Robotics & Aerospace** | Python prototypes + C++ real-time code + custom unit macros + external formal tools | One zero-GC language with Level 3 units, `WorldSpace`/`RobotFrame` safety, `Quaternion`s, proved bounds, and bare-metal `--no-runtime` compilation |
| **Fintech & Ledgers** | Go/Java + heap `BigDecimal` + runtime overflow/rounding surprises + separate audit models | Built-in stack-value 34-digit `Decimal` (ships today), banned unrounded `/`, record `invariant`s, and Lean/SMT-verified financial rules |
| **AI / ML & Edge Inference** | 4 GB Python + PyTorch + hand-written CUDA/Triton + separate C++ edge export | Pure value kernels with compile-time shape checks, built-in `grad`, and direct compilation to native CPU, microcontrollers, and 4 GPU shader targets |
| **3D Engines & Games** | C++ + separate HLSL/WGSL/MSL shaders + silent `NaN`s + frame-mix bugs | Shared CPU/GPU math types (`Vec*`/`Mat*`, ships today) + 4 shader targets + `WorldSpace`/`CameraSpace` + `Quaternion`s + deterministic `Fixed` lockstep |
| **Embedded & Audio / DSP** | C + manual fixed-point bit-shifting + undefined behavior + zero static proofs | Checked math + `Fixed<Bits, Scale>` + `Complex` + verified error bounds + 8 KiB embedded stack budget + `--elide-proved` zero-overhead release code |
| **CAD / Computational Geometry** | Legacy C++ B-Rep monoliths + floating-point boolean crashes + manual undo stacks + separate GPU shaders | `Pool<T>`/`Id<T>` + O(1) CoW instant undo/branching + exact `Rational`/`BigInt` geometric predicates + hybrid Analytic CSG / GPU F-Rep with `grad` exact normals & 120 FPS shaders |

---

## Related Reading

- **[Chapter 03 — Types & Data Modeling](./03_types_and_data_modeling.md):** Today's exact syntax and runnable examples for checked integers, `Decimal`, `unit`, `type ... where`, `record` `invariant`s, `choice`, and `flags`.
- **[Verification Model](../../prove/VERIFICATION_MODEL.md):** Deep dive into Spur's fail-closed prover pipeline, 7-rule certificate kernel, SMT/Lean solvers, and `--elide-proved`.
- **[Backends Model](../../backends/BACKENDS_MODEL.md):** How one canonical MIR lowers to LLVM native, bare-metal C11, WASM, and 4 GPU shader targets (SPIR-V, WGSL, MSL, GLSL).
- **[Whole-System Certification Blueprint](./CERTIFICATION_VISION.md):** Companion blueprint covering Spur's frozen `Core MIR` seam, whole-system formal verification, and the sovereign Lean-4-proved `spur-cert/` native backend.
