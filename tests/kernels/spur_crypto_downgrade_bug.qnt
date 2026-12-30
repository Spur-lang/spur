module spur_crypto_downgrade_bug {
  import spur_crypto_types.* from "./spur_crypto_types"
  import spur_crypto_machine.* from "./spur_crypto_machine"
  import spur_crypto_keyring.* from "./spur_crypto_keyring"
  import spur_crypto_invariants.* from "./spur_crypto_invariants"

  // Planted bug: `PostQuantumStrict` admits a classical `compat` suite.
  action step = stepWith({ ...noBugs, strictAcceptsCompat: true })
}
