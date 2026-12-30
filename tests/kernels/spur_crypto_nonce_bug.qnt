module spur_crypto_nonce_bug {
  import spur_crypto_types.* from "./spur_crypto_types"
  import spur_crypto_machine.* from "./spur_crypto_machine"
  import spur_crypto_keyring.* from "./spur_crypto_keyring"
  import spur_crypto_invariants.* from "./spur_crypto_invariants"

  // Planted bug: sealing leaves the `EphemeralNonce` live, so it can be reused.
  action step = stepWith({ ...noBugs, reuseNonce: true })
}
