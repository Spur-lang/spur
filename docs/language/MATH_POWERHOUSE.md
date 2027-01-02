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

### 2. Stack-Inline 128-Bit Exact Base-10 `Decimal` (Money Without Rounding Drift or Heap Allocation)

In IEEE-754 binary floating point, `0.1 + 0.2 != 0.3`. Spur ships a first-class **stack-inline 128-bit exact base-10 `Decimal`** (up to 34 significant digits, fractional scales `0..28`, zero heap allocation, zero reference counting, genuinely `effects none`, and passing `guarantees alloc = 0, rc = 0, deterministic`). Addition, subtraction, multiplication, unary negation, comparisons, and `const` folding are exact—and unrounded `/` and `%` are **rejected at compile time** so silent financial rounding never slips into a ledger.

- **Receipts:** Exact scaling, alignment, and rounding modes (`RoundTrunc`, `RoundHalfEven`, `RoundHalfAway`) live in [`kernels/decimal.spur`](../../kernels/decimal.spur); stack-inline 128-bit packing and native/C11 lowering live in [`ir/decimal_pack.spur`](../../ir/decimal_pack.spur), [`backends/llvm/decimals.spur`](../../backends/llvm/decimals.spur), [`backends/text/c11_decimals.spur`](../../backends/text/c11_decimals.spur), and [`runtime/spur/values_abi_tests.spur`](../../runtime/spur/values_abi_tests.spur).

```spur
function invoiceTotal(unitCents: Int, qty: Int) returns Decimal
  guarantees alloc = 0, rc = 0, deterministic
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
- **Contracts (`requires` / `ensures`), lowered quantifiers (`forall` / `exists` across `ProofMir`/`FIR`, Tier 0, SMT-LIB, Lean 4, and Quint), `implies`, and algebraic `law` blocks:**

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

- **Receipts:** Real `law` declarations with Lean proofs ship in [`kernels/arith.spur`](../../kernels/arith.spur) (e.g., `addFitsCommutes`, `intervalAddSound`); end-to-end `forall`/`exists` parsing, `ProofMir`/`FIR` lowering, Tier 0 walking, and SMT-LIB/Lean 4/Quint emission ship in [`frontend/flat/parse_atoms.spur`](../../frontend/flat/parse_atoms.spur), [`ir/flat_quantifiers.spur`](../../ir/flat_quantifiers.spur), [`ir/fir_expression_lower.spur`](../../ir/fir_expression_lower.spur), [`prove/walk_quantifiers.spur`](../../prove/walk_quantifiers.spur), [`backends/formal/smt_terms.spur`](../../backends/formal/smt_terms.spur), [`backends/formal/lean_expression.spur`](../../backends/formal/lean_expression.spur), [`backends/formal/quint_expression.spur`](../../backends/formal/quint_expression.spur), and [`prove/quantifiers_lowering_tests.spur`](../../prove/quantifiers_lowering_tests.spur).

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

Why can Spur deliver all 21 of these superpowers cohesively where C, Rust, Go, and Zig struggle to bolt them on? Because Spur already has the four structural pillars these features require:

1. **Pure functions by default (`effects none`)** (no hidden global mutation breaking differentiation, symbolic simplification, solver inlining, or GPU offload).
2. **Value semantics with O(1) CoW and no aliasing pointers** (no `restrict` guesswork, no borrow-checker fights on matrices or CAD graphs, and instant zero-copy snapshots/undo).
3. **A built-in prover and `law` system** (safety contracts, matrix structure, and algebraic rules are first-class compiler knowledge, not comments).
4. **One compiler pipeline across CPU, bare-metal embedded, WASM, and 4 GPU backends** (write a physical, ML, or CAD math kernel once, verify it once, run it anywhere).

### Architecture & Grammar Spec (Agent-Ready Implementation Contract)

To keep Spur's grammar tiny and unambiguous across all 21 superpowers, every roadmap capability follows three locked rules:

1. **`guarantees deterministic` IEEE-754 Float Policy:** Inside `guarantees deterministic` functions, deterministic IEEE-754 basic operations (`+`, `-`, `*`, `/`, `sqrt` with FMA contraction disabled and canonical quiet NaN), `sumExact`, and the portable correctly-rounded transcendentals (`exactLn`, `exactSin`, `exactCos`, `exactExp`, `exactPow`) are **allowed**. Host `libm` transcendentals (`ln`, `sin`, `cos`, `exp`, `pow`) and non-`sumExact` float reductions remain **banned** under `guarantees deterministic`.
2. **Minimal Grammar Extensions (4 total — no `space` keyword, no user operator overloading):**
   - **D.1:** Level 3 `unit` dimensional algebra (`unit Newtons = Kilograms * Meters / Seconds^2`) and affine units (`affine unit Celsius: Float64 delta DeltaCelsius`).
   - **D.2:** Single-evaluation chained comparisons (`<`, `<=`, `>`, `>=`, `==`, `!=`).
   - **D.19:** Linear conserved units (`must unit USD: Decimal<2>`).
   - **D.21:** Contextual `guarantees branchless` clause (in `frontend/flat/parse_guarantees.spur`).
   - **Zero `space` keyword:** Coordinate spaces (D.4) use empty nominal marker records (`record WorldSpace end`) plus phantom type parameters—zero new syntax.
3. **Compiler Built-Ins vs. Stdlib Free-Functions Boundary:**

| Layer | Capabilities | Notes |
|---|---|---|
| **Compiler Built-Ins** *(native operators / typechecker / MIR lowering)* | Integer generic parameters (`<rows: Int, cols: Int>`, lowercase per `GRAMMAR.md`), Level 3 `unit`s, `FiniteFloat32` / `FiniteFloat64`, `Decimal<scale>`, `Fixed<bits, scale>`, `Rational`, `BigInt` / `BigFloat`, `Matrix<rows, cols, t>` / `Vector<n, t>`, `SoA<t>`, `grad` / `diff`, proved-`law` optimizer hooks | Lower directly across LLVM, VM, WASM, C11, GPU, and prover where target-supported. |
| **Stdlib / Builtin Free Functions** *(zero user operator overloading, zero new grammar)* | `Complex<t>` *(migrating/unifying existing `stdlib/math/complex.spur`)*, `Quaternion` *(migrating existing `stdlib/math/linalg.spur::Quatf`)*, PGA `Motor3D` / `Point3D` / `Line3D` / `Plane3D` (`pgaTransform`, `pgaMeet`, `pgaJoin`), `Normal` / `Uniform` / `Bernoulli` / `monteCarlo` *(using existing `stdlib::rand::rngFromSeed` + `edit`)*, `solve` / `minimize` / `integrate`, `convertUnit`, `sumExact`, `exactLn` / `exactSin` / `exactCos` / `exactExp` / `exactPow`, `near`, `roundToInt` / `floorToInt` / `ceilToInt` / `approxFloat64` / `exactFloat64`, `roundTo` / `split` / `allocate`, `mortonEncode3D` / `mortonDecode3D` / `floatSortKey` / `floatFromSortKey`, `orient2dExact` / `orient3dExact` | Clean free-function APIs (`read` / `edit` / `take` modes); zero hidden trait dispatch or custom infix operators. |

---

### Superpower 1: Level 3 Units of Measure (CPU, Embedded & GPU)

Today's `unit` catches `Meters + Feet`, which is Level 1 (distinct labels). **Level 3 Units of Measure** gives the compiler full **dimensional exponent algebra**—just like F# units of measure, except working at **zero runtime cost across native CPU, bare-metal microcontrollers, and GPU shaders**.

Multiply `Meters * Meters` and the compiler infers `Meters^2`. Divide `Meters / Seconds` and you get velocity. Take `sqrt(Meters^2)` and you get `Meters`; try `sqrt(Meters)` and the compiler stops you cold with a crystal-clear dimensional error. Define named aliases like `unit Newtons = Kilograms * Meters / Seconds^2` and they unify seamlessly with their expanded dimensions. And when converting between scaled or angular units (`Meters` ↔ `Feet`, `Degrees` ↔ `Radians`), `convertUnit` performs **exact rational scaling with a single final rounding**, eliminating chained float conversion drift and manual `0.01745329...` constant typos.

Spur also distinguishes **affine point units from linear delta units** (such as absolute temperature `Celsius`/`Kelvin` vs. `DeltaKelvin`, or `Timestamp` vs. `Duration`): subtracting two temperatures yields a temperature difference (`t2 - t1 -> DeltaCelsius`), adding a difference shifts a temperature (`t1 + dt -> Celsius`), `convertUnit<Kelvin>(25.0 Celsius)` handles exact affine offsets, and accidentally adding two absolute temperatures (`20.0 Celsius + 20.0 Celsius`) is rejected at compile time.

```spur
-- Planned roadmap syntax
unit Meters: Float64
unit Seconds: Float64
unit Kilograms: Float64
unit Degrees: Float64
unit Radians: Float64
unit DeltaCelsius: Float64
affine unit Celsius: Float64 delta DeltaCelsius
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

function headingCos(heading: Degrees) returns Float64
do
  let rad: Radians = convertUnit<Radians>(heading)  -- exact rational scale, single rounding
  return cos(rad)
end

function tempRise(start: Celsius, finish: Celsius) returns DeltaCelsius
do
  return finish - start                            -- point - point -> linear delta!
end

-- Compile error: cannot add two affine `Celsius` temperatures (`20.0 Celsius + 20.0 Celsius`)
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

Spur tags vectors with a **zero-cost phantom coordinate space** using ordinary empty marker records (`record WorldSpace end`)—requiring **zero new grammar keywords**—so the compiler physically refuses to mix frames unless you apply an explicit typed `Transform<from, to>`:

```spur
-- Planned roadmap syntax
record WorldSpace end
record CameraSpace end
record RobotFrame end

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
| **`Fixed<bits, scale>`** | **Planned** | No-FPU microcontrollers, audio/DSP, deterministic lockstep games | Bit-for-bit identical across x86, ARM, RISC-V, WASM |
| **`Complex<t>`** | **Planned** *(migrating `stdlib/math/complex.spur`)* | FFTs, radar, RF signal processing, quantum & control theory | Stdlib value type + free functions lowering cleanly to SIMD |
| **`Quaternion`** | **Planned** *(migrating `stdlib/math/linalg.spur::Quatf`)* | 3D games, drones, satellites, robotics | Built-in `invariant normSquared == 1.0`—zero gimbal lock |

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

Because Spur functions are **pure value functions** with explicit effects, the compiler itself can generate exact forward-mode (`diff`) and reverse-mode (`grad`) derivatives at compile time (with **zero tape allocation**, **zero Python runtime**, and direct compilation to native CPU, 32 KB microcontrollers, and GPU shaders). It also composes cleanly with outward-rounded `Interval` enclosures (interval automatic differentiation), so certified Krawczyk and interval-Newton solvers get exact Jacobian bounds with zero hand-derived analytical derivatives:

```spur
-- Planned roadmap syntax
record ParamsGrad
  dw: Float32
  db: Float32
end

record UpdatedParams
  weight: Float32
  bias: Float32
end

function loss(weight: Float32, bias: Float32, x: Float32, target: Float32) returns Float32
do
  let pred = weight * x + bias
  let err = pred - target
  return err * err
end

function trainStep(w: Float32, b: Float32, x: Float32, y: Float32, lr: Float32) returns UpdatedParams
do
  let grads: ParamsGrad = grad(loss, wrt: (w, b))(w, b, x, y)
  return UpdatedParams(weight: w - lr * grads.dw, bias: b - lr * grads.db)
end
```

- **Why other languages struggle:** Differentiating arbitrary C++ or Rust code is a nightmare because of aliased pointers, hidden side effects, and heap mutation inside functions. Spur's pure-by-default value semantics make compiler-level automatic differentiation clean, local, and safe to lower straight onto a GPU compute kernel or bare-metal flight controller.

---

### Superpower 8: Proved `law`s Unlocking Faster-Than-C Optimizations

Why do C and Rust compilers frequently refuse to auto-vectorize loops or fuse numerical pipelines? Two reasons:

1. **Aliasing & side effects:** The compiler cannot be sure two pointers don't overlap or that a helper function doesn't mutate global state.
2. **Unproved algebra:** Reassociating `(a + b) + c` into SIMD lanes is illegal in general unless the programmer slams the global `-ffast-math` sledgehammer—which silently breaks NaNs, infinities, and precision across the entire binary.

Spur already has pure value functions (zero pointer aliasing!) and first-class `law` blocks. In the Math Powerhouse roadmap, **proved `law`s feed directly into the optimizer**:

- Proved **associativity, commutativity & monoid/rollup `law`s** legally unlock parallel SIMD tree reductions, streaming time-window rollups, and GPU workgroup reductions—without `-ffast-math` and without paying runtime `O(N^3)` associativity/identity law checks in tests or production!
- Proved **monotonicity & interval bounds** legally eliminate bounds checks, overflow checks, and dead branches across entire loops.
- Proved **purity & fusion laws** (`map(f, map(g, xs)) == map(compose(f, g), xs)`) legally fuse multi-pass array pipelines into a single cache-hot loop or single GPU dispatch.

```spur
-- Planned roadmap syntax
law combineAssociative(a: Energy, b: Energy, c: Energy)
  ensures combine(combine(a, b), c) == combine(a, combine(b, c))
end

law combineIdentity(a: Energy)
  ensures combine(zeroEnergy(), a) == a and combine(a, zeroEnergy()) == a
end

-- Because both monoid/rollup laws are proved at compile time (no runtime O(N^3) checks),
-- the compiler may legally tree-reduce `reduce(items, combine)` across AVX-512 SIMD lanes,
-- streaming rollup buckets, or a GPU workgroup.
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

### Superpower 12: Bit-Identical Reproducible Sums, GPU Reductions & Portable Transcendentals (`sumExact`, `exactLn`, `exactSin`, `exactCos`, `exactExp`, `exactPow`)

Two silent sources of cross-platform floating-point drift break AI training, quantitative finance, search ranking, climate/physics simulation, and deterministic rollback netcode:

1. **Non-associative parallel reductions:** Because `(a + b) + c != a + (b + c)`, parallel sums across CPU threads, SIMD lane widths, and GPU workgroups produce subtly different answers from run to run.
2. **OS/libm transcendental ULP drift:** Standard `ln`, `sin`, `cos`, `exp`, and `pow` return slightly different last-bit answers between macOS `libSystem`, Linux `glibc`/`musl`, Windows UCRT, ARM vs. x86, WASM, and GPU shader intrinsics—breaking bit-exact replay even on single-threaded code!

Spur solves both at the language level—and codifies a crisp **`guarantees deterministic` IEEE-754 float policy**: inside `guarantees deterministic`, deterministic IEEE-754 basic ops (`+`, `-`, `*`, `/`, `sqrt` with FMA contraction disabled and canonical quiet NaN), `sumExact`, and `exactLn`/`exactSin`/`exactCos`/`exactExp`/`exactPow` are **allowed**, while host `libm` transcendentals and non-`sumExact` float reductions remain **banned**:

- **`sumExact`:** First-class compensated / exact superaccumulator sums and parallel reductions producing the **exact same bit pattern** regardless of thread count, SIMD width, CPU architecture, or GPU backend.
- **Portable correctly-rounded transcendentals (`exactLn`, `exactSin`, `exactCos`, `exactExp`, `exactPow`):** Bit-identical across macOS, Linux, Windows, ARM, x86, WASM, and GPU—permitted inside `guarantees deterministic` functions so you never accidentally inherit host `libm` drift.

```spur
-- Planned roadmap syntax
function totalPortfolioRisk(exposures: List<Float64>) returns Float64
  guarantees deterministic
do
  -- Bit-for-bit identical across x86 AVX-512, Apple Silicon NEON, WASM, and GPU compute!
  return sumExact(exposures)
end

function deterministicBm25Idf(docCount: FiniteFloat64, docFreq: FiniteFloat64) returns FiniteFloat64
  requires docCount > 0.0 and 0.0 <= docFreq <= docCount
  guarantees deterministic
do
  -- Inside `guarantees deterministic`, IEEE-754 basic ops (no FMA contraction, canonical NaN)
  -- and `exactLn` guarantee identical bits across macOS, Linux, Windows, ARM, x86, WASM, and GPU.
  let ratio = (docCount - docFreq + 0.5) / (docFreq + 0.5)
  return exactLn(1.0 + ratio)
end

gpu compute (workgroup = (64, 1, 1)) function reduceEnergy(values: StorageRead<Float32>, out: StorageReadWrite<Float32>) returns Unit
do
  -- Deterministic workgroup reduction with zero thread-scheduling drift
  storageWrite(out, 0, sumExact(values))
end
```

- **Why it fits Spur:** Pure functions and alias-free value semantics guarantee reduction inputs never race or mutate mid-pass; `guarantees deterministic` is already a compiler-verified MIR contract; and Spur's unified compiler pipeline lowers `sumExact` and `exact*` transcendentals consistently across CPU SIMD, WASM, and all 4 GPU shader targets (SPIR-V, WGSL, MSL, GLSL).

---

### Superpower 13: Native Projective Geometric Algebra (PGA)

3D graphics, robotics, and physics engines normally juggle six incompatible types—points, direction vectors, lines, planes, quaternions, and 4×4 homogeneous matrices—plus dozens of special-case intersection and transformation formulas.

**Projective Geometric Algebra (PGA)** replaces all of them with **one unified algebraic object**: points (`Point3D`), lines (`Line3D`), planes (`Plane3D`), and rigid motions (`Motor3D`, combining rotation *and* translation without gimbal lock) all live in the same algebra, exposed as clean stdlib free functions (`pgaTransform`, `pgaMeet`, `pgaJoin`)—with **zero custom operator overloading** and compile-time SIMD packing straight into `Vec4f` register pairs:

```spur
-- Planned roadmap syntax
function moveCameraRay(
  pose: Motor3D<Float32>,
  ray: Line3D<Float32>,
  wall: Plane3D<Float32>
) returns Point3D<Float32>
do
  let movedRay = pgaTransform(pose, ray)   -- Unified rigid transform (rotation + translation, zero gimbal lock)
  return pgaMeet(movedRay, wall)           -- Exact line-plane intersection via PGA meet (zero operator overloading)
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
  var rng = rngFromSeed(seed)
  let payoffs = monteCarlo(edit rng, paths, function(edit sampleRng: Rng) returns Float64 do
    let z = sample(shocks, edit sampleRng)
    return max(0.0, spot * exactExp(z) - strike)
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
  return solve(
    function(v: Float64) returns Float64 do
      return brakingDistance(v) - runwayMeters
    end,
    low: 0.0,
    high: 200.0,
    tol: 1.0e-6
  )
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
unit Millimeters32: Float32

function filletedBracketSdf(p: Vec3<Millimeters32>) returns Millimeters32
do
  -- GPU shaders use Float32-backed units (GPU targets reject Float64 per BACKEND_MATRIX.md)
  let plate = sdBox(p, halfSize: vec3fNew(40.0, 20.0, 5.0))
  let bore = sdCylinderZ(p - vec3fNew(15.0, 0.0, 0.0), radius: 6.0)
  return smoothSubtract(plate, bore, radius: 1.5)
end

gpu fragment function shadeCadSurface(p: Vec3<Millimeters32>) returns Vec3f
do
  -- Exact analytical normal via compile-time `grad` on the GPU—zero finite-difference artifacts!
  let normal = vec3fNormalize(grad(filletedBracketSdf, wrt: p)(p))
  return vec3fAdd(vec3fMul(normal, vec3fSplat(0.5)), vec3fNew(0.5, 0.5, 0.5))
end

function robustEdgeSide(a: Vec2<Float64>, b: Vec2<Float64>, c: Vec2<Float64>) returns Sign
do
  -- Fast CPU float filter with automatic exact Rational/BigInt fallback: never misclassifies coplanar edges
  return orient2dExact(a, b, c)
end
```

- **Why it fits Spur:** No other systems language brings every ingredient of modern CAD into one cohesive model—`Pool<T>`/`Id<T>` + O(1) CoW for instant undo/branching, exact `Rational`/`BigInt` geometric predicates for crash-free topology, pure functions + `grad` for exact analytical normals/curvature, Level 3 `Millimeters`/`Inches` units, and native 4-target GPU shaders for 120 FPS F-Rep rendering and CNC simulation.

---

### Superpower 18: Exact Float Tolerance (`near`) & Safe Explicit Conversions (`roundToInt`, `floorToInt`, `ceilToInt`, `approxFloat64`, `exactFloat64`)

Two quiet numeric footguns plague almost every systems codebase:

1. **Broken float comparisons:** Writing `abs(a - b) <= eps` fails across magnitudes, breaks near zero, or misbehaves on extreme exponents—forcing teams in testing, geometry, and finance to hand-roll fragile IEEE-754 bit-unpacking or big-int tolerance helpers.
2. **Silent `as` truncation and precision loss:** In C, Rust, and Go, casting `3.9 as Int` silently truncates toward zero, out-of-range float-to-int casts trigger undefined behavior or silent saturation, and converting a 64-bit `Int` above `2^53` to `Float64` quietly drops low bits without a peep.

Spur replaces guesswork with **exact tolerance predicates and explicit, intention-revealing numeric conversions**:

- **`near(a, b, abs: ..., rel: ...)`:** Exact tolerance comparison evaluated with exact multi-precision semantics (no intermediate rounding drift, no overflow on `a - b`, and zero manual IEEE-754 bit-unpacking).
- **`roundToInt`, `floorToInt`, `ceilToInt`:** Explicit rounding policy for float-to-integer conversions with checked overflow traps (or prover-elided checks under `--elide-proved`)—eliminating silent `as` truncation.
- **`exactFloat64` vs. `approxFloat64`:** Converting an integer to `Float64` forces you to state whether precision loss is allowed (`approxFloat64`) or forbidden (`exactFloat64`, statically proved when `|n| <= 2^53` or checked at the boundary).

```spur
-- Planned roadmap syntax
record PixelSample
  pixel: Int
  timestampApprox: Float64
end

function quantizedSamplesMatch(measured: FiniteFloat64, target: FiniteFloat64, count: Int) returns Bool
  requires -9_007_199_254_740_992 <= count <= 9_007_199_254_740_992
do
  -- Proved lossless Int -> Float64 conversion (`|count| <= 2^53` discharged at compile time)
  let exactCount: FiniteFloat64 = exactFloat64(count)
  let scaled = measured * exactCount
  -- Exact absolute + relative tolerance without manual IEEE-754 bit-unpacking
  return near(scaled, target, abs: 1.0e-9, rel: 1.0e-6)
end

function pixelIndex(coord: FiniteFloat64, bigTimestamp: Int) returns PixelSample
  requires 0.0 <= coord <= 16384.0
do
  let px: Int = floorToInt(coord)          -- Explicit rounding; bounds check elided by prover
  let tsApprox: Float64 = approxFloat64(bigTimestamp)  -- Explicitly opts in to >2^53 rounding
  return PixelSample(pixel: px, timestampApprox: tsApprox)
end
```

- **Why it fits Spur:** Spur already rejects silent integer wraparound and silent `Decimal` division rounding. Applying the exact same explicit-intent rule to float comparisons and float/int conversions removes the last remaining silent precision traps—while `--elide-proved` keeps the generated machine code just as fast as raw hardware instructions.

---

### Superpower 19: Fixed-Scale & Conserved Financial Math (`Decimal<scale>`, `must unit`, `FxRate`, `roundTo`, `split`, `allocate`)

Spur's built-in 128-bit `Decimal` already eliminates binary float drift (`0.1 + 0.2 != 0.3`) and bans unrounded `/`. Production ledgers, payment rails, and multi-currency clearing systems need three even stronger compile-time guarantees:

1. **Fixed-scale `Decimal<scale>` (with explicit bare `Decimal` interop):** Encode currency decimal places directly in the type (`Decimal<2>` for USD/EUR cents, `Decimal<0>` for JPY yen, `Decimal<6>` for FX quotes) so mismatched scales are caught at compile time with zero runtime rescaling overhead. Bare `Decimal` remains the dynamic-scale 128-bit base-10 type; explicit `roundTo<Decimal<scale>>(value, mode)` and `fixed as Decimal` bridge cleanly between them with zero implicit rescaling.
2. **Single-round FX arithmetic (`FxRate<to, from>` + `convertCurrency` + `roundTo`):** Converting `EUR` with `FxRate<USD, EUR>` (or Level 3 `USD / EUR`) computes the exact intermediate product and forces a single explicit rounding boundary (`roundTo<USD>(..., RoundHalfEven)`)—preventing double-rounding and inverted-rate bugs (`USD/EUR` vs `EUR/USD`). Division always goes through explicit `decimalDivRound` (never bare `/`).
3. **Linear conserved money (`must unit USD: Decimal<2>`):** Marking a currency `must unit` makes money **linear**: the compiler physically forbids duplicating, dropping, or inventing pennies anywhere outside privileged `zone` `mint`/`burn` functions! Splitting an amount uses proved value-conserving `split(take total, firstPart)` (`left + right == total`, returning a linear `must record SplitPair<t>`) and exact proportional `allocate(take total, weights)` (distributing remainder pennies deterministically with zero penny loss).

```spur
-- Planned roadmap syntax
must unit USD: Decimal<2>
must unit EUR: Decimal<2>
unit FxRate<to, from>: Decimal<6>

must record SplitPair<t>
  left: t
  right: t
end

function settleCrossCurrency(
  take invoice: EUR,
  rate: FxRate<USD, EUR>,
  feeBps: Int
) returns SplitPair<USD>
  requires 0 <= feeBps <= 10_000
do
  -- Single exact multiply + one explicit Banker's rounding step into conserved USD
  let gross: USD = roundTo<USD>(convertCurrency(take invoice, rate), RoundHalfEven)
  let feeShare: Decimal<2> = decimalDivRound(
    (gross as Decimal<2>) * decimalFromInt(feeBps),
    10_000.00,
    RoundHalfEven
  )
  -- `split` consumes `gross` linearly and proves `left + right == gross` with zero penny leakage!
  return split(take gross, feeShare)
end

-- Compile error: `USD` is a linear `must unit`; cannot drop `left` or duplicate `gross`
-- outside a privileged `zone` with `mint`/`burn` capability!
```

- **Why other languages struggle:** In Java, Go, Python, and Rust, money is an ordinary copyable struct or heap `BigDecimal`—nothing stops a bug from dropping a fee, double-crediting a balance, or rounding twice during FX conversion. Spur already has linear `must` types, `Decimal`, nominal `unit`s, and `package.spur` `zone`s—combining them turns double-entry conservation of money into a zero-cost compile-time invariant.

---

### Superpower 20: Spatial & Index Bit-Math Builtins (`mortonEncode3D` / `mortonDecode3D`, `floatSortKey` / `floatFromSortKey`)

High-performance 3D CAD octrees, BVH collision trees, geospatial grids, B-trees, LSM-tree indexes, and SIMD radix sorts all rely on two tricky bit-level primitives: **3D Morton Z-order codes** and **total-ordered floating-point sort keys**. In C, C++, and Rust, engineers end up writing unreadable bit-dilation masks, platform-specific x86 BMI2 `#ifdef`s, and `unsafe` IEEE-754 bit-cast tricks that quietly break on `-0.0`, negative numbers, or `NaN`.

Spur provides **verified, hardware-accelerated spatial and index bit-math builtins**:

- **`mortonEncode3D` / `mortonDecode3D`:** Verified 3D bit-interleaving that lowers straight to single-cycle hardware BMI2 `PDEP`/`PEXT` instructions on x86-64 (and verified branchless bit-gather/scatter on ARM, RISC-V, WASM, and GPU shaders) with proved round-trip identity.
- **`floatSortKey` / `floatFromSortKey`:** A proved order-preserving bijection from `FiniteFloat64` (and `FiniteFloat32`) to unsigned integers (`a < b` if and only if `floatSortKey(a) < floatSortKey(b)`)—powering B-tree byte keys, database indexes, and radix sorts with zero `unsafe` casts and zero `NaN` corruption.

```spur
-- Planned roadmap syntax
type MortonCoord = UInt32 where self < 2_097_152

function voxelCellKey(x: MortonCoord, y: MortonCoord, z: MortonCoord) returns UInt64
  guarantees alloc = 0, deterministic
do
  -- Lowers to BMI2 PDEP on x86-64 and verified branchless bit-interleave on ARM/GPU
  return mortonEncode3D(x, y, z)
end

function priceBucketKey(price: FiniteFloat64) returns UInt64
  guarantees alloc = 0, deterministic
do
  -- Proved total order: `a < b` iff `floatSortKey(a) < floatSortKey(b)`, no unsafe bit-twiddling
  return floatSortKey(price)
end
```

- **Why it fits Spur:** Because these builtins carry Lean-proved bit-level specifications and target-independent semantics, the compiler emits optimal ISA instructions (`PDEP`/`PEXT` on x86, NEON/scalar elsewhere) automatically while keeping user code 100% safe, portable, and verifiable by `spur prove`.

---

### Superpower 21: Zero-Jitter Kernels & Certified Drop-In Packaging (`guarantees branchless`, `SoA<T>`, `spur build --kernel`)

You shouldn't have to rewrite an entire existing C++, Rust, Python, or OCaml platform just to get Spur's verified math speed on your hottest inner loops. Quant/HFT desks, database engines, audio/DSP plugins, and robotics stacks need **zero-jitter numeric kernels** that drop straight into an existing codebase with machine-checkable proof of what they guarantee.

Spur pairs two performance-determinism primitives with one-command certified kernel packaging:

1. **`guarantees branchless`:** A post-lowering static guarantee (alongside `alloc = 0, rc = 0, locks = 0, deterministic`) verifying that hot conditionals lower strictly to branchless `cmov` / SIMD lane masks—eliminating CPU branch-misprediction stalls for flat p99.99 tail latency (and constant-time execution).
2. **`SoA<Record>` (Structure-of-Arrays layout):** First-class columnar storage over normal Spur value records so inner loops load contiguous fields straight into AVX-512 / NEON / GPU SIMD lanes without manual array-splitting boilerplate. Across `export`, `SoA<Quote>` lowers to a deterministic C-ABI struct of contiguous column pointers plus element length in the generated `.h` header (`struct QuoteSoA { const double *bid; const double *ask; const double *weight; size_t len; };`).
3. **`spur build --kernel`:** Packages verified Spur kernels into a drop-in bundle: a multi-ISA SIMD-dispatched native library (`.a`/`.so` selecting AVX-512, AVX2, or NEON cleanly), a clean C ABI `.h` header, generated Rust / Python / OCaml bindings, optional GPU shaders, and a **signed `.spurproof` certificate** attesting zero UB, zero allocations, branchless execution, and verified `±ε` error bounds.

```spur
-- Planned roadmap syntax
record Quote
  bid: FiniteFloat64
  ask: FiniteFloat64
  weight: FiniteFloat64
end

export "spur_weighted_mid"
function weightedMidpoint(quotes: SoA<Quote>, threshold: FiniteFloat64) returns FiniteFloat64
  guarantees alloc = 0, rc = 0, locks = 0, branchless, deterministic
do
  var weightedSum: FiniteFloat64 = 0.0
  var totalWeight: FiniteFloat64 = 0.0
  -- Contiguous SIMD loads over `SoA<Quote>` (exported C ABI: column pointer struct + length);
  -- conditionals lower strictly to branchless cmov/SIMD masks.
  for i in 0..quotes.length()
    let spread = quotes.ask[i] - quotes.bid[i]
    let active =
      if spread <= threshold
        quotes.weight[i]
      else
        0.0
      end
    let mid = (quotes.bid[i] + quotes.ask[i]) * 0.5
    weightedSum = weightedSum + mid * active
    totalWeight = totalWeight + active
  end
  if totalWeight > 0.0
    return weightedSum / totalWeight
  else
    return 0.0
  end
end

-- Build command (planned):
-- spur build --kernel --release pricing_kernel.spur
--   -> libpricing_kernel.{a,so} (multi-ISA AVX-512/AVX2/NEON dispatch)
--   -> pricing_kernel.h + Rust/Python/OCaml bindings + GPU shader bundle
--   -> pricing_kernel.spurproof (signed certificate: 0 UB, alloc=0, branchless, ±ε bounds)
```

- **Why it fits Spur:** Spur already enforces post-lowering MIR `guarantees` (`alloc = 0, rc = 0, locks = 0, no_recursion, static_scratch <= N, deterministic`), zero-aliasing value semantics, and HMAC-signed proof artifacts (`SPURFACT-MAC`). Adding `guarantees branchless`, `SoA<T>`, and `spur build --kernel` turns Spur into an instant, drop-in verified math accelerator for any language ecosystem.

### Out-of-Band Stdlib & Ecosystem Packages

To keep the core compiler lean, two adjacent math domains intentionally live in first-party packages built *on top of* Batch D rather than adding core grammar:

- **DSP & Streaming Signal Processing (`stdlib::dsp`):** Fixed-capacity `RingWindow`, numerically stable Welford variance/mean, Kalman filters, FIR/IIR biquads, and radix-2/4 FFTs—composed cleanly from Batch D's `Complex<t>`, `Fixed<bits, scale>`, integer generic parameters, `guarantees alloc = 0, branchless, deterministic`, and proved monoid rollups.
- **Finite-Field & Modular Arithmetic (`Mod<p>`, `GF(2^n)`):** Prime-field and binary-extension-field arithmetic for error-correcting codes, ZK proofs, and post-quantum cryptography—composed cleanly from Batch D's integer generics, `BigInt`, `Secret<T>`, and `guarantees branchless`.
- **Pre-D.19 Bridge (`decimalDivRound`):** Exposing the already-proved rounding modes in `kernels/decimal.spur` (`RoundTrunc`, `RoundHalfEven`, `RoundHalfAway`) as a user-facing `decimalDivRound` builtin gives financial code explicit rounded `Decimal` division immediately in Wave D0, before full fixed-scale `Decimal<scale>` and `must unit` land in D.19.

---

## Why Spur Wins Across Math-Heavy Domains

Instead of stitching together four incompatible languages, runtimes, and verification bolt-ons, one Spur codebase covers the entire stack:

| Domain | Today's Duct-Tape Stack | The Spur Math-Native Paradigm |
|---|---|---|
| **Robotics & Aerospace** | Python prototypes + C++ real-time code + custom unit macros + external formal tools | One zero-GC language with Level 3 units, `WorldSpace`/`RobotFrame` safety, `Quaternion`s, proved bounds, and bare-metal `--no-runtime` compilation |
| **Fintech & Ledgers** | Go/Java + heap `BigDecimal` + runtime overflow/rounding surprises + penny-leakage bugs + separate audit models | Built-in 34-digit `Decimal` (ships today), fixed-scale `Decimal<scale>`, single-round `FxRate`, linear `must unit` conserved money (`split`/`allocate`) with `zone`-gated `mint`/`burn`, and Lean/SMT-verified financial rules |
| **Quant / HFT & Drop-In Kernels** | Hand-tuned C++/intrinsics + branch-misprediction p99.99 spikes + libm OS drift + fragile Python/OCaml FFI wrappers | `guarantees branchless, alloc = 0, deterministic`, `SoA<T>` SIMD layouts, proved monoid rollups, bit-identical `sumExact`/`exact*`, and `spur build --kernel` (multi-ISA native lib + C/Rust/Python/OCaml bindings + signed `.spurproof`) |
| **AI / ML & Edge Inference** | 4 GB Python + PyTorch + hand-written CUDA/Triton + separate C++ edge export | Pure value kernels with compile-time shape checks, built-in `grad`, and direct compilation to native CPU, microcontrollers, and 4 GPU shader targets |
| **3D Engines & Games** | C++ + separate HLSL/WGSL/MSL shaders + silent `NaN`s + frame-mix bugs | Shared CPU/GPU math types (`Vec*`/`Mat*`, ships today) + 4 shader targets + `WorldSpace`/`CameraSpace` + `Quaternion`s + deterministic `Fixed` lockstep |
| **Embedded & Audio / DSP** | C + manual fixed-point bit-shifting + undefined behavior + zero static proofs | Checked math + `Fixed<bits, scale>` + `Complex<t>` + verified error bounds + 8 KiB embedded stack budget + `--elide-proved` zero-overhead release code |
| **CAD / Spatial Indexes** | Legacy C++ B-Rep monoliths + floating-point boolean crashes + hand-rolled Morton/IEEE-754 bit hacks + separate GPU shaders | `Pool<T>`/`Id<T>` + O(1) CoW instant undo/branching + exact `Rational`/`BigInt` geometric predicates + `mortonEncode3D`/`floatSortKey` + exact `near` tolerance + GPU F-Rep with `grad` exact normals & 120 FPS shaders |

---

## Related Reading

- **[Chapter 03 — Types & Data Modeling](./03_types_and_data_modeling.md):** Today's exact syntax and runnable examples for checked integers, `Decimal`, `unit`, `type ... where`, `record` `invariant`s, `choice`, and `flags`.
- **[Verification Model](../../prove/VERIFICATION_MODEL.md):** Deep dive into Spur's fail-closed prover pipeline, 7-rule certificate kernel, SMT/Lean solvers, and `--elide-proved`.
- **[Backends Model](../../backends/BACKENDS_MODEL.md):** How one canonical MIR lowers to LLVM native, bare-metal C11, WASM, and 4 GPU shader targets (SPIR-V, WGSL, MSL, GLSL).
- **[Whole-System Certification Blueprint](./CERTIFICATION_VISION.md):** Companion blueprint covering Spur's frozen `Core MIR` seam, whole-system formal verification, and the sovereign Lean-4-proved `spur-cert/` native backend.
