module spur_direct_own_noop_bug {
  import spur_direct_own_core.* from "./spur_direct_own"

  // Planted bug (SPUR 1.1.4 red-team P0-1): every copy-on-write mutation promotes the handle to
  // `Exclusive`, even a no-op one (duplicate insert, absent remove, out-of-bounds set) that
  // leaves the cell at `rc == 2`, or one on a maybe-null handle that allocates nothing.
  action step = stepWith(false, true)
}
