module spur_cow_own_secret_bug {
  import spur_cow_own_core.* from "./spur_cow_own"

  // Planted bug: makeUnique copies a Secret<Own<T>> box without its secret mark, so the private copy escapes the
  // zero-scrub at its final release.
  action step = stepWith({ ...noBugs, dropSecret: true })
}
