# joints

The joints of an assembly: reading and writing them, placing the parts by them, and the commands
that make, change, drive and delete them. Ported from `crates/doc/src/joints*.rs` and
`crates/engine/src/cmd/joints.rs` of SolidCraft.

A `Setting` is what a solve asks of the design: its occurrences, its parameters, and where a
joint's origin on a face, an edge or a sketch is. An `Assembly` is what the design saves.
Every command gives a `Placed`: the `Assembly` to save, the transforms to write, and what the
solve said (conflicts, joints that could not be worked out, the freedom left).

## When to solve

Measured in SolidCraft 0.70.0:

- **Opening a design does not solve its joints.** The parts stay where they were saved.
- **After a joint command the app solves twice**: the command solves, and once it is done the app
  solves again from the result. Whoever runs `create`, `as_built`, `edit`, `limits` or `delete`
  calls `resolve(count=false)` once more on the `Setting` with the parts moved (`Setting::moved`).
  Without it parts on an origin plane, and loops that don't close, end up elsewhere.
- **A drive does not solve again**, nor does a rigid group that moved nothing (`Grouped.settled`).

- **After any other change of the design the app solves once**: `resolve`, as
  `Model::solve_joints` in `build/` does.

## Occurrences the file doesn't list

A component without a listed occurrence gets one when the design is read, with the next free id.
Before a change that saves joints or places, in this order: keep the copy for undoing, call
`Design::write_missing_occurrences`, and only then take the joint's id. In any other order the
joint may take the id of a part. `build/` does this in every joint change.

## What is refused

Cams, flexible linked components and origins that the `Setting` can't find are refused with a
message (`NotCovered`), and then no part of the design is moved.
