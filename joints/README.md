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

## Moving a part by a point

`Setting::reach` brings a point of a part (and an axis, when one is given) as near to a target as
the joints between it and the grounded parts let it, and says what stops it: `limits`,
`stopped_by_loop`, or in `reason` why nothing can move. `scope` keeps the reach to the part's own
joint or to its component. Like a drive it is not solved again.

A drag is `take_hold`, a `drag_frame` for each place of the pointer and `let_go`. Every frame starts
from the values the one before it ended with, and letting go keeps what the last one showed. A part
on a ball joint to a fixed part turns like a trackball, as in SolidCraft's window by default.

Refused: parts placed by a mirror, and designs with contact sets on.

## Assembly constraints

A constraint (`Setting::constrain`) is a joint of the kind its rule needs, with the rule in
`Joint.constraint`. It starts where the parts are, so b moves no further than the rule asks. A
tangent's `offset` is the gap over the radius, always kept as an expression.

## Cams

`Setting::couple` with `Cam` makes a joint that slides or turns (b) ride the outline of the part that a
revolute joint (a) turns. The outline is a closed profile of a sketch, or edges picked on the part: one
is enough, the loop goes on along the edges in its plane. What touches it is a knife, a roller or a
flat face; one that swings needs its `tip`.

- The follower's values over a turn are kept on the link as a table of 360, read between them by a
  curve that goes past none. `refreshed` makes it again, so it follows the sketch and the parameters.
- Its line goes through its tip where one is given. The guide is the side of its joint fewer moving
  joints from what the cam turns against.
- It rides from the side it is on now (`Ride::reverse`); `flip` is the other. A cam that is replaced
  keeps what isn't given.
- An outline that is missed at some angle, a follower that would jump, a cam on a part that slides and
  an outline on a part the joint doesn't turn are refused as in SolidCraft.
- A picked edge is the one nearest the point, however far; its name finds it again.

`Setting` gets the outlines (`outline`), the boxes of components (`bounds`) and their names from
`build/`.

## Flexible linked subassemblies

A linked subassembly that is placed several times can be flexible in some of the places: each of
those has its own copy of what is inside, moved by the joints of the linked design. The design
keeps, per occurrence, which joints are its own (`links.*.tree.flexible`, read by `read_linked`
into `Setting.trees`) and where its copies stand (`assembly.poses`, `Setting.poses`). The
transforms of the occurrences stay as the linked design has them.

- A solve works on an occurrence for each copy that moves (`Setting::expand`) and gives them back
  in `Solution.placed`; `Written.poses` is what to save, `None` when nothing moved.
- `Setting::path_world` and `Poses::in_parent` tell where a path of occurrences shows a part.
- `pick_on` and `on_copy` make a side on one copy; a side that names only the part inside goes
  through the first occurrence of the subassembly.
- `edit`, `limits`, `delete` and the motion links refuse the linked design's own joints, in
  SolidCraft's words. Driving them is allowed: the values are this design's.
- A pose or a link that isn't sound is left out when the design is read, as SolidCraft does.

Inserting, updating or breaking a link, and making an occurrence flexible or rigid, isn't here.

## Occurrences the file doesn't list

A component without a listed occurrence gets one when the design is read, with the next free id.
Before a change that saves joints or places, in this order: keep the copy for undoing, call
`Design::write_missing_occurrences`, and only then take the joint's id. In any other order the
joint may take the id of a part. `build/` does this in every joint change.

## What is refused

Origins that the `Setting` can't find are refused with a message (`NotCovered`), and then no part of the design is moved.
