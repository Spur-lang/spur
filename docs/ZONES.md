# Architectural Zones & Package-Sealed Visibility (`package.spur`)

Spur enforces architectural boundaries statically with **zero runtime cost** and **zero language-grammar bloat**. Architectural policies live in pure-data `package.spur` manifests alongside your dependency graph and unsafe policy, and are checked automatically by `spur check`, `spur build`, and `spur lsp`.

---

## 1. Why Non-Transitive Architectural Zones?

Spur provides a three-part static guarantee over every program:

| Mechanism | Question Answered | Where It Lives |
| --- | --- | --- |
| `requires` / `ensures` / `law` | **What** code computes | Function & type contracts (`prove/`) |
| `effects [...]` + `package.spur` sandboxing | **What** OS/hardware powers code can touch | Signatures & manifest (`pkg/effect_sandbox.spur`) |
| `zone` / `subzone` / `allow` + package-sealed `private` | **Who** is allowed to call what | Core visibility (`frontend/flat_check/`) & `package.spur` (`pkg/zone_manifest.spur`) |

Ordinary `public` / `private` visibility is **binary** and **transitive** across layers: if `MediaJournal` exposes a function to `CommitOrder`, nothing stops `WorthEngine` or `WorthIndexes` from calling `MediaJournal` directly and bypassing commit ordering.

Spur's **architectural zones** are **explicitly non-transitive**:

- `allow A -> B` and `allow B -> C` does **not** permit `A -> C`.
- Same-zone calls (`A -> A`) are always allowed.
- Subzones inherit their parent's outgoing `allow` edges **only** to external zones — never across sibling subzones.
- Because zone rules live in `package.spur` rather than new language keywords, they add **zero tax** to the grammar, MIR, backends, or Lean/Z3/Quint provers (see [`docs/TENETS.md`](./TENETS.md)).

---

## 2. Package-Sealed `private` Visibility (Core Language Rule)

Before you write a single `zone` rule, Spur enforces package-sealed `private` visibility across all code in `frontend/flat_check/`:

- **Namespace-subtree visibility inside the owning package:** Any `private` declaration (`function`, `record`, `choice`, constant) and any `private` record field is visible only within its declared namespace subtree **inside the package that owns it** (e.g., `private` items in `namespace worth.store` are visible to `worth.store` and `worth.store.commit` within package `worth`).
- **Sealed at the package boundary:** An external package cannot reopen `namespace worth.store` to gain access to `worth`'s `private` items or `private` record fields. Package provenance seals `private` visibility permanently.
- **File-local top-level `private`:** Top-level `private` declarations written outside any `namespace` block are strictly **file-local** — visible only inside the `.spur` file that defines them.

---

## 3. Broad -> Narrow Walkthrough (`WorthStore` Example)

Zones are designed to grow incrementally with a codebase — from coarse layer boundaries down to exact-symbol front doors — without refactoring file trees or splitting packages.

### Stage 1: Coarse Non-Transitive Zones

Start by drawing four high-level layers and the exact directed edges between them:

```spur
package worth "0.1.0"
  sources ["src"]
end

zone WorthIndexes { match worth::indexes::* }
zone WorthTree    { match worth::tree::* }
zone WorthEngine  { match worth::engine::* }
zone WorthStore   { match worth::store::* }

allow WorthIndexes -> WorthTree
allow WorthTree    -> WorthEngine, WorthStore
allow WorthEngine  -> WorthStore
```

- `WorthIndexes -> WorthTree` and `WorthTree -> WorthStore` pass.
- `WorthIndexes -> WorthStore` fails (non-transitive), and `WorthStore -> WorthEngine` fails (no upward dependency).

### Stage 2: Internal Subzone Choke Points (`entry` & `sealed`)

As `WorthStore` grows, subdivide it internally and pin external callers to its declared `entry` subzone:

```spur
zone WorthStore {
  match worth::store::*
  entry PublicApi

  subzone PublicApi     { match worth::store::public::* }
  subzone CommitOrder   { match worth::store::commit::* }
  subzone FrameCache    { match worth::store::cache::* }
  subzone MediaPageFile { match worth::store::pagefile::* }
  subzone MediaJournal  { match worth::store::journal::* }
  subzone RawSyscalls {
    match worth::store::syscalls::*
    sealed
    allow_tests false
  }
}

allow WorthTree, WorthEngine -> WorthStore
allow WorthStore.PublicApi     -> WorthStore.CommitOrder, WorthStore.FrameCache
allow WorthStore.CommitOrder   -> WorthStore.FrameCache, WorthStore.MediaPageFile, WorthStore.MediaJournal
allow WorthStore.FrameCache    -> WorthStore.MediaPageFile
allow WorthStore.MediaPageFile, WorthStore.MediaJournal -> WorthStore.RawSyscalls
```

- Any external edge targeting `WorthStore` enters **only** `WorthStore.PublicApi`; calls into `CommitOrder`, `FrameCache`, `MediaPageFile`, `MediaJournal`, or `RawSyscalls` are rejected.
- Internal siblings are isolated by default (`FrameCache -> MediaJournal` and `CommitOrder -> RawSyscalls` are both rejected).
- **Partial quarantine without `entry`:** If `WorthStore` omits `entry` and declares `subzone RawSyscalls`, external callers with `allow WorthEngine -> WorthStore` may still call top-level `worth::store::*` helpers, while `worth::store::syscalls::*` is immediately quarantined.

### Stage 3: Per-Caller Front Doors (Zero Refactoring)

Give `WorthTree` read/write page access while restricting transaction control to `WorthEngine` using exact-symbol `match` patterns:

```spur
package worth "0.3.0" {
  sources ["src"]

  zone WorthIndexes { match worth::indexes::* }
  zone WorthTree    { match worth::tree::* }
  zone WorthEngine  { match worth::engine::* }

  zone WorthStore {
    match worth::store::*
    entry WorthStore.PageAccess, WorthStore.TxControl

    subzone PageAccess {
      match worth::store::pagedReadPage, worth::store::pagedWritePage
      match worth::store::pagedPin, worth::store::pagedUnpin
    }
    subzone TxControl {
      match worth::store::pagedCommitRoot, worth::store::pagedCheckpoint
      match worth::store::pagedReclaim, worth::store::pagedRollback
    }
    subzone CommitOrder   { match worth::store::commit::* }
    subzone FrameCache    { match worth::store::cache::* }
    subzone MediaPageFile { match worth::store::pagefile::* }
    subzone MediaJournal  { match worth::store::journal::* }
    subzone RawSyscalls {
      match worth::store::syscalls::*
      sealed
    }
  }

  allow WorthIndexes -> WorthTree
  allow WorthTree    -> WorthStore.PageAccess
  allow WorthEngine  -> WorthStore.PageAccess, WorthStore.TxControl
  allow WorthStore.CommitOrder -> WorthStore.FrameCache, WorthStore.MediaPageFile, WorthStore.MediaJournal
  allow WorthStore.FrameCache  -> WorthStore.MediaPageFile
  allow WorthStore.MediaPageFile, WorthStore.MediaJournal -> WorthStore.RawSyscalls
}
```

**Most-specific match wins:** Exact symbol matches (`worth::store::pagedCommitRoot`) beat prefix matches (`worth::store::*`), and longer prefixes (`worth::store::commit::*`) beat shorter prefixes. You achieve capability-grade per-caller boundaries **without moving files, splitting packages, or threading capability-token parameters**.

---

## 4. Zero-Tradeoff Design Guardrails

- **100% opt-in + `strict_zones`:** Repositories without `zone` declarations pay zero ceremony. Once a package is zoned, enable `strict_zones` (TOML: `strict_zones = true`) so any newly added project namespace that matches no zone fails `spur check` instead of silently bypassing policy.
- **Stale-match & manifest-integrity diagnostics:** Every `match` pattern is checked against live resolved symbols; any pattern matching **zero** symbols fails `spur check` with closest-symbol rename suggestions so zones cannot silently rot during refactors. Duplicate zone names, conflicting identical patterns across zones, empty leaf zones, unknown `allow` endpoints, and non-descendant `entry` targets are rejected deterministically during manifest validation (`pkg/zone_manifest.spur`).
- **Behavior vs. Types (`Calls`/constructors vs. `TypeRef`):** By default, `allow` gates **behavior** — function calls, record/variant constructors, and private field access — while permitting public `TypeRef` mentions in signatures so layers can exchange typed values without boilerplate DTO wrappers. Add `opaque` (TOML: `opaque = true`) to a zone when you want to forbid unauthorized callers from even naming its public types.
- **Escaping `Fn` closures (`sealed`):** Respecting [`docs/TENETS.md`](./TENETS.md), Spur intentionally has **no** zone-polymorphic `Fn` types. Passing a function value across a boundary is explicit capability delegation. Marking a zone `sealed` (automatically inherited by all descendant subzones) forbids capturing that zone's functions into escaping `Fn` values, preventing privileged operations like `RawSyscalls` from leaking out via callbacks.
- **First-class `test "..."` support:** `test "..."` blocks inherit the zone of their enclosing namespace and respect `allow_tests` (default `true`). Set `allow_tests false` on internal choke points (such as `RawSyscalls`) for strict black-box test enforcement so unit tests must exercise the public front door.

---

## 5. Syntax Reference (Block-Style & Declarative TOML)

`package.spur` accepts both **block style** (`{ ... }` or `end`-delimited; `zone`/`allow` inside or after `package ... end`) and **declarative TOML**. Both `::` and `.` separators normalize identically (`worth::store::*` == `worth.store.*`).

### Block Style (`package.spur`)

```spur
package worth "0.3.0"
  sources ["src"]
  strict_zones
end

zone WorthEngine
  match worth::engine::*
end

zone WorthStore
  match worth::store::*
  entry PageAccess, TxControl

  subzone PageAccess
    match worth::store::pagedReadPage, worth::store::pagedWritePage
  end
  subzone TxControl
    match worth::store::pagedCommitRoot, worth::store::pagedCheckpoint
    opaque
  end
  subzone RawSyscalls
    match worth::store::syscalls::*
    sealed
    allow_tests false
  end
end

allow WorthEngine -> WorthStore.PageAccess, WorthStore.TxControl
```

### Declarative TOML (`package.spur`)

```toml
name = "worth"
version = "0.3.0"
strict_zones = true

[zones.WorthEngine]
match = ["worth::engine::*"]

[zones.WorthStore]
match = ["worth::store::*"]
entry = ["WorthStore.PageAccess", "TxControl"]

[zones."WorthStore.PageAccess"]
match = ["worth::store::pagedReadPage", "worth::store::pagedWritePage"]

[zones.WorthStore.TxControl]
match = ["worth::store::pagedCommitRoot", "worth::store::pagedCheckpoint"]
opaque = true

[zones."WorthStore.RawSyscalls"]
match = ["worth::store::syscalls::*"]
sealed = true
allow_tests = false

[[allow]]
from = ["WorthEngine"]
to = ["WorthStore.PageAccess", "WorthStore.TxControl"]
```

### Directive Summary

| Block Directive | TOML Equivalent | Meaning |
| --- | --- | --- |
| `zone <Name> { ... }` / `end` | `[zones.<Name>]` | Declare a top-level architectural zone |
| `subzone <Child> { ... }` / `end` | `[zones."<Parent>.<Child>"]` or `[zones.<Parent>.<Child>]` | Declare a nested subzone inside a parent zone |
| `match <pat>[, <pat>...]` | `match = ["<pat>", ...]` | Exact symbol (`a::b::fn`) or namespace prefix (`a::b::*`); repeatable |
| `entry <Sub>[, <Sub>...]` | `entry = ["<Sub>", ...]` | Restrict external callers of this zone to named descendant subzones |
| `sealed [true \| false]` | `sealed = true` | Forbid capturing zone functions into escaping `Fn` values (inherited by subzones) |
| `opaque [true \| false]` | `opaque = true` | Block unauthorized callers from naming this zone's public types (`TypeRef`) |
| `allow_tests [true \| false]` | `allow_tests = false` | Allow (`true`, default) or forbid (`false`) `test "..."` access across boundaries |
| `strict_zones [true \| false]` | `strict_zones = true` | Package-level gate: fail `spur check` if any project namespace matches no zone |
| `allow <From,...> -> <To,...>` | `[[allow]] from = [...] / to = [...]` | Explicit non-transitive call edge between zones/subzones |

---

*See also: [`docs/PACKAGES.md`](./PACKAGES.md) · [`docs/AUDIT_GUIDE.md`](./AUDIT_GUIDE.md) · [`docs/ARCHITECTURE.md`](./ARCHITECTURE.md) · [`docs/TENETS.md`](./TENETS.md)*
