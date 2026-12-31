// The commands that drag: one entity or a selection, and several points at once, each with the
// solve that follows. Ported from `edit_solved`, `settle`, `move_points` and `drag_frame` in
// `crates/engine/src/cmd/sketch.rs`.

///|
/// Why nothing was moved, in the original's words.
pub(all) suberror Refused {
  Refused(String)
}

///|
/// Run a change of the sketch; what it refuses, this package refuses.
fn[T] asked(f : () -> T raise @sketch.SketchError) -> T raise Refused {
  f() catch {
    Unknown(what) => raise Refused("there is no \{what} in the sketch")
    WrongKind(_, why) | Invalid(why) => raise Refused(why)
    Duplicate(what) => raise Refused("\{what} is there twice")
    TooLarge => raise Refused("the sketch is too large")
  }
}

///|
/// Take what is grabbed at `from`, with the `others` of a selection, toward `to`. A place the
/// constraints don't allow is approached as far as they do.
///
/// `live`: one frame while the pointer moves, with a bounded amount of work; the sketch is then
/// not solved once more where the drag solved it, and there is no report. `report`: the last
/// solve of the sketch, when nothing changed since: what it found fixed isn't tried.
///
/// The sketch's dimensions have to have their values. A text goes along only by the command that
/// moves texts: its curves are linked, and nothing moves.
pub fn drag(
  sk : @sketch.Sketch,
  grab : Grab,
  from : @values.Vec2,
  to : @values.Vec2,
  others~ : Array[Grab] = [],
  live~ : Bool = false,
  report? : @sketch.SolveReport,
) -> (Dragged, @sketch.SolveReport?) raise Refused {
  for place in [("to", to), ("from", from)] {
    if !placeable(place.1) {
      raise Refused(
        "`\{place.0}` must be a point [x, y] of numbers (each below 1e9 in size)",
      )
    }
  }
  let known = (g : Grab) => {
    match g {
      Point(q) => q >= 0 && q < sk.points.length()
      Curve(c) => c >= 0 && c < sk.curves.length()
    }
  }
  guard known(grab) && others.all(known) else {
    raise Refused("unknown sketch entity")
  }
  if others.length() > sk.points.length() + sk.curves.length() {
    raise Refused("`with` lists more entities than the sketch has")
  }
  let before = sk.driving_values()
  let work = sk.copy()
  let (dragged, left) = drag_step(work, grab, others, from, to, live, report)
  let left = if live && report is Some(_) { left } else { left.solve_again() }
  let solved = finish(work, left, before)
  sk.become(work)
  (dragged, solved)
}

///|
/// Solved once more even where the drag solved it, for its report.
fn Left::solve_again(self : Left) -> Left {
  if self is Solved {
    Unsolved
  } else {
    self
  }
}

///|
/// Solve what a drag left. A solve that fails, turns something over, throws points far away or
/// shrinks a curve to a point leaves the sketch as the drag left it.
fn finish(
  sk : @sketch.Sketch,
  left : Left,
  before : Map[String, Double],
) -> @sketch.SolveReport? raise Refused {
  if !(left is MovedFrom(_)) {
    sk.prune_groups_and_axes()
  }
  asked(() => sk.detach_offset_points() |> ignore)
  let offsets = !sk.offsets.is_empty() || sk.has_freeform_offsets()
  if left is Solved && !offsets {
    return None
  }
  asked(() => sk.refresh_offsets())
  let unsolved = sk.copy()
  let report = match left {
    MovedFrom(reference) =>
      if offsets {
        sk.solve_with(reference~, analysis=StatusOnly) |> ignore
        asked(() => sk.refresh_offsets())
        sk.solve_with(reference~)
      } else {
        sk.solve_with(reference~)
      }
    _ =>
      @sketchedit.resolve(sk, before~) catch {
        @sketchedit.Refused(why) => raise Refused(why)
      }
  }
  if !report.keeps_orientation() || thrown(unsolved, sk) || shrunk(unsolved, sk) {
    sk.become(unsolved)
  }
  Some(report)
}

///|
/// Did solving `before` into `after` throw some point further than `FLUNG` times the sketch's
/// size and its largest dimension, or to no number at all?
fn thrown(before : @sketch.Sketch, after : @sketch.Sketch) -> Bool {
  let mut longest = 0.0
  for _, v in after.driving_values() {
    if @values.is_finite(v) {
      longest = more(longest, v.abs())
    }
  }
  let mut lo = @values.vec2(@double.infinity, @double.infinity)
  let mut hi = @values.vec2(@double.neg_infinity, @double.neg_infinity)
  for p in before.points {
    if p.pos.is_finite() {
      lo = @values.vec2(less(lo.x, p.pos.x), less(lo.y, p.pos.y))
      hi = @values.vec2(more(hi.x, p.pos.x), more(hi.y, p.pos.y))
    }
  }
  let size = if lo.x <= hi.x { lo.dist(hi) } else { 0.0 }
  let reach = FLUNG * more(size + longest, 1.0)
  for i, p in after.points {
    if before.point(i) is Some(was) && !(p.pos.dist(was) <= reach) {
      return true
    }
  }
  false
}

///|
/// Did it shrink a line, a circle or an arc to a point?
fn shrunk(before : @sketch.Sketch, after : @sketch.Sketch) -> Bool {
  let size = (sk : @sketch.Sketch, i : Int32) => {
    match sk.curves.get(i) {
      Some({ kind: Line(..), .. }) => line_ends(sk, i).map(e => e.0.dist(e.1))
      Some({ kind: Arc(..) | Circle(..), .. }) => sk.radius(i)
      _ => None
    }
  }
  for i in 0..<before.curves.length() {
    if (size(before, i), size(after, i)) is (Some(was), Some(now)) &&
      was > 1.0e-3 &&
      now < 1.0e-5 {
      return true
    }
  }
  false
}

///|
/// A point to move: by its index, or as the one near a place.
pub(all) enum Which {
  Index(Int32)
  Near(@values.Vec2)
}

///|
/// Where a point went.
pub struct MovedPoint {
  /// Its id.
  point : String
  to : @values.Vec2
  at : @values.Vec2
  /// It came there, to a millionth of a millimetre.
  reached : Bool
}

///|
/// Drag several points, each to its own place, and solve once more. `tolerance` (mm): how far
/// from a place its point may be. Every point is looked for before one moves.
pub fn move_points(
  sk : @sketch.Sketch,
  moves : Array[(Which, @values.Vec2)],
  tolerance~ : Double = 0.1,
  report? : @sketch.SolveReport,
) -> (Array[MovedPoint], @sketch.SolveReport?) raise Refused {
  if moves.is_empty() {
    raise Refused("`moves` must be a list of {point | near, to}")
  }
  if !(tolerance > 0.0) || !@values.is_finite(tolerance) {
    raise Refused("`tolerance` must be a positive length (mm)")
  }
  if moves.length() > sk.points.length() {
    raise Refused("`moves` lists more moves than the sketch has points")
  }
  let picked = []
  for k, entry in moves {
    let (which, to) = entry
    if !placeable(to) {
      raise Refused(
        "moves[\{k}]: `to` must be a point [x, y] of numbers (each below 1e9 in size)",
      )
    }
    let q = match which {
      Index(q) => q
      Near(at) => nearest(sk, at, tolerance, k)
    }
    guard sk.points.get(q) is Some(p) else {
      raise Refused("unknown sketch point")
    }
    if p.exprs is Some(e) {
      let said = []
      if e.x is Some(x) {
        said.push("x = \"\{x}\"")
      }
      if e.y is Some(y) {
        said.push("y = \"\{y}\"")
      }
      raise Refused(
        "point `\{p.id}` is placed by the expression \{said.join(", ")}, so it follows the parameters and does not move",
      )
    }
    picked.push((q, to))
  }
  let before = sk.driving_values()
  let work = sk.copy()
  let mut left : Left = Unsolved
  for i, entry in picked {
    let (q, to) = entry
    // What the last solve found holds for the sketch before the first move.
    let known = if i == 0 { report } else { None }
    left = drag_step(work, Point(q), [], to, to, false, known).1.solve_again()
  }
  let solved = finish(work, left, before)
  let ids = picked.map(p => sk.points[p.0].id)
  sk.become(work)
  let moved = []
  for i, entry in picked {
    let at = match sk.point_index(ids[i]) {
      Some(q) => sk.points[q].pos
      None => raise Refused("unknown sketch point `\{ids[i]}`")
    }
    moved.push({
      point: ids[i],
      to: entry.1,
      at,
      reached: at.dist(entry.1) <= 1.0e-6,
    })
  }
  (moved, solved)
}

///|
fn placeable(p : @values.Vec2) -> Bool {
  p.is_finite() && p.x.abs() < 1.0e9 && p.y.abs() < 1.0e9
}

///|
/// The point nearest to `at`; the refusals name the move `k`.
fn nearest(
  sk : @sketch.Sketch,
  at : @values.Vec2,
  tolerance : Double,
  k : Int32,
) -> Int32 raise Refused {
  if !placeable(at) {
    raise Refused(
      "moves[\{k}]: `near` must be a point [x, y] of numbers (each below 1e9 in size)",
    )
  }
  let mut best = @double.infinity
  let mut second = @double.infinity
  let mut found = -1
  for i, p in sk.points {
    let d = p.pos.dist(at)
    if d < best {
      second = best
      best = d
      found = i
    } else if d < second {
      second = d
    }
  }
  if found < 0 || !(best <= tolerance) {
    raise Refused(
      "moves[\{k}]: no sketch point within \{tolerance} mm of `near` [\{at.x}, \{at.y}]",
    )
  }
  if second - best <= 1.0e-9 {
    raise Refused(
      "moves[\{k}]: two sketch points are as close to `near` [\{at.x}, \{at.y}]; name the point",
    )
  }
  found
}
