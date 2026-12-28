# limits

How far a joint moves before its parts meet: `joint.find_limits` and `joint.sweep` of SolidCraft, ported from
`crates/engine/src/cmd/motion_sweep.rs`, `contact_sweep.rs` and `crates/geom/src/bvh.rs`.

`Scene::find_limits` takes each value of a joint from where it is both ways. It drives the value in steps
so small that no part jumps another, measures how near the parts' meshes come at each, and halves the last
step until no part moves more than `refine` (0.01 mm) between the last clear place and the parts meeting.
A side ends where two parts meet, where a closed loop can't close, at another value's limit, after a turn, or
as far as the parts reach. The design is only read. `build/` makes the scene from a model
(`Model::joint_limits`).

`Scene::sweep` takes one value from a place to another the same way, in steps of `step` when that is given,
and tells each clear place, what stopped it, and with `gaps` the least gap at each place and the nearest every
part came to another. `Model::sweep_joint(…, apply=true)` leaves the joint where the sweep ended; an expression
the value had is dropped. It ends with `ran_out` after 4,096 steps, 64 halvings, 500 million triangle
checks or too many shared volumes.

## Parts that touch at the start

A door on its frame or a bolt's head on a block stops the motion only once it goes into the other part. The
original encloses how deep, and goes by the volume they share where that leaves it open; this package goes
by the volume at once. The stops are the same within `refine`.

The volume comes from the meshes for parts that are flat all over, which is exact, and from `boolean/`
for others. An answer of `boolean/` that the meshes rule out isn't taken. A round part that only turns about its
own axis (a shaft in its bore) can't go deeper and is told in `turning`.

Parts already in each other at the start are told in `overlapping`, with how deep. They stop the motion only once
they go deeper; with round faces, where what they share first grows.

## Pairs meant to meet

The pairs of a design's `assembly.intended_contacts` aren't checked, and are told in `intended`.

## Not covered, and said so

- Touching parts with round faces whose shared volume `boolean/` can't work out.

`exclude_pairs`, `contact_sets`, `budget_s`, `against: "*"` and pairs declared only for a session have no
argument here.

## Measured in SolidCraft 0.70.0

- While limits are searched, a joint nothing grounded reaches is moved all the same. A drive that
  is to stay leaves it where it is.
- A value given by an expression is searched like any other, and keeps its expression.
- A part that follows through a motion link counts for how fine the steps are: with a steep ratio the search may
  end at a `Budget` before a whole turn.
