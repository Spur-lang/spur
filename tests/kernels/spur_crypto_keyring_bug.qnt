module spur_crypto_keyring_bug {
  import spur_crypto_types.* from "./spur_crypto_types"
  import spur_crypto_machine.* from "./spur_crypto_machine"
  import spur_crypto_keyring.* from "./spur_crypto_keyring"
  import spur_crypto_invariants.* from "./spur_crypto_invariants"

  // Planted bug: rotation destroys the previous key while messages sealed under it are in flight.
  action step = stepWith({ ...noBugs, rotateDropsPrevious: true })
}
