# SPUR Frontend & Semantic Checking Model

The SPUR frontend compiles source files into a typed, effect-checked, MVS-verified flat IR in a single deterministic pipeline with zero hidden macro expansion, zero header files, and strict layer isolation.

```text
  SPUR Source (*.spur)
      │
      ▼  frontend/flat/           (flat integer-table lexer & parser — zero pointer ASTs)
      ▼  frontend/flat_check/     (namespace graph, types, MVS, linearity, effects, secrets, GPU)
      ▼  ir/flat_lower.spur        (canonical MIR lowering)
```

---

## 1. Flat Parser & Namespace-Graph Resolution

- **Flat integer-table parser (`frontend/flat/`):**
  - Stores tokens, expressions, statements, and declarations in dense flat tables indexed by integer IDs rather than pointer-linked heap AST trees.
  - Preserves deterministic spans and O(log n) line indexing (`frontend/flat_check/diag_lines.spur`) for diagnostics.
- **Namespace-graph resolution (`frontend/flat_check/graph.spur`, `type_graph.spur`):**
  - **Zero file-path imports:** Modules reference symbols purely by logical namespace (`use types::mir`), never by relative filesystem paths or `#include` directives.
  - **Multi-file shared namespaces:** Multiple `.spur` files may contribute declarations to the same `namespace foo.bar`; `graph.spur` merges declarations across files into one deterministic symbol graph.

---

## 2. MVS, Linearity & Ownership Rules

- **Mutable Value Semantics (`frontend/flat_check/mvs_*.spur`):**
  - Parameter modes are `read` (immutable borrow), `edit` (exclusive mutable borrow), and `take` (owned value transfer).
  - **`take` parameters are owned and mutable locally** inside the callee without re-borrowing or copying.
  - **`take` is optional on copyable destructuring:** Pattern matching and record destructuring on copyable values do not require `take`; linear/owned bindings require explicit transfer.
  - **Not Rust:** Never apply Rust's `unsafe_op_in_unsafe_fn`, lifetime annotations (`'a`), `Drop`/RAII rules, or `RefCell` interior mutability expectations to SPUR checking.
- **Linearity (`frontend/flat_check/linear_*.spur`, `generics_linear.spur`):**
  - **`must` records** and **`Memory<item>`** are strictly linear: every control-flow path must consume them exactly once (balanced across `if`/`match` joins in `linear_joins.spur`).
  - **`Own<T>`** is a single-owner heap box (deep-copied inside non-`must` aggregates, not unconditionally linear).

---

## 3. Effects, `Secret<T>` Flow & GPU Uniformity

- **9 canonical effects (`frontend/flat_check/effect_sets.spur`, `effects_calls.spur`):**
  - Exact 9-bit capability mask: `alloc`, `io`, `log`, `net`, `hw`, `ffi`, `concurrent`, `fs`, `proc`.
  - Pure functions omit `effects` (`effects none`); callers must declare a superset of every callee's effect mask (including strict callback effect subtyping via `effects_calls.spur::checkCallbackParameter`, with `calls_matching.spur::clampEffects` deferring excess-effect errors to the safety pass).
- **Post-lowering static guarantees (`ir/flat_guarantees.spur`, `ir/guarantees*.spur`):**
  - Functions declaring `guarantees` (`alloc = 0`, `rc = 0`, `locks = 0`, `no_recursion`, `static_scratch <= N`, `deterministic`) are verified fail-closed over the whole lowered MIR call graph (after `lowerSecrets` and `lowerCow`).
- **`Secret<T>` information-flow isolation (`frontend/flat_check/secret_flow.spur`, `secret_closures.spur`):**
  - Enforces compile-time flow isolation across expressions, branches, closures, and containers.
  - Plain internal SPUR `function` signatures may pass and return `Secret<T>`; untrusted foreign ABI seams (`export "..."`, `extern`, `.d.ts`, WIT) reject `Secret<T>` at check time.
- **GPU barrier uniformity (`frontend/flat_check/gpu_uniformity.spur`, `gpu_uniformity_state.spur`, `gpu_uniformity_worklist.spur`):**
  - Fixed-point worklist analysis proves that GPU workgroup barriers execute only under thread-uniform control flow, rejecting divergent barriers before backend lowering.

---

## 4. Trusted Runtime Provenance & Layer Discipline

- **`spur_runtime_*` trusted provenance (`frontend/flat_check/extern_functions.spur`, QA-18):**
  - `extern` function names and link names starting with `spur_runtime_` are reserved exclusively for the SPUR runtime.
  - Untrusted user namespaces declaring `extern function spur_runtime_*` are rejected deterministically at check time.
- **Strict layer boundary (zero downward leakage):**
  - `frontend/` may depend only on `types/`, `kernels/`, `util/`, and `diag/`.
  - **`frontend/` NEVER imports `backends/` or `shell/`.** Target-specific lowering, codegen, and CLI orchestration live strictly downstream.

---

## 5. Common Audit Traps

| Misconception | Ground Truth |
| --- | --- |
| "Mutating a `take` parameter or omitting `take` on copyable destructuring is a bug." | Intentional SPUR MVS: `take` parameters are owned and mutable locally, and copyable destructuring does not require `take`. |
| "Plain `function` taking `Secret<T>` leaks across FFI." | Plain `function` is internal SPURto-SPUR linkage (`spur_fn_*`); foreign boundaries (`export`, `extern`, `.d.ts`, WIT) reject `Secret<T>`. |
| "Split files in the same namespace violate module isolation." | Multi-file shared namespaces are first-class in `frontend/flat_check/graph.spur` (zero file-path imports). |
| "Frontend checks should import target backend structs." | Forbidden: `frontend/` never imports `backends/` or `shell/`. |
