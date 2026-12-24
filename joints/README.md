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

## What is refused

Cams, flexible linked components and origins that the `Setting` can't find are refused with a
message; no part is moved by them.
