module spur_cancel_must_bug {
  import spur_closures_types.* from "./spur_closures_types"
  import spur_closures_machine.* from "./spur_closures_machine"
  import spur_closures_step.* from "./spur_closures_step"
  import spur_closures_invariants.* from "./spur_closures_invariants"

  // Planted bug: cancelling a task silently drops `must` resources it is sending or receiving.
  action step = stepWith({ ...noBugs, leakOnCancel: true })
}
