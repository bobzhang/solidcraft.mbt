// The sketch editing commands of SolidCraft (`crates/engine/src/cmd/sketch_modify.rs` and
// `sketch.rs`): short names for the plane geometry they use, small number helpers with the
// exact meaning the original's arithmetic has, and the refusals.

///|
/// Why an edit was refused, in the original's words. The sketch may be part changed by
/// then: work on a copy, or go through `edit`.
#derive(Eq, Debug)
pub(all) suberror Refused {
  Refused(String)
}

///|
/// The reason a sketch gives, in words.
fn words(error : @sketch.SketchError) -> String {
  match error {
    Unknown(what) => "there is no \{what} in the sketch"
    WrongKind(_, why) => why
    Duplicate(what) => "\{what} is there twice"
    Invalid(why) => why
    TooLarge => "the sketch is too large"
  }
}

///|
/// Run a call on the sketch; what it refuses, this package refuses.
fn[T] asked(f : () -> T raise @sketch.SketchError) -> T raise Refused {
  f() catch {
    e => raise Refused(words(e))
  }
}

///|
/// Solve a sketch and put its offsets back on their sources, as a design does (`solve_sketch_once`
/// in `crates/doc/src/document.rs`). Where dimensions changed since it was solved, `before` is
/// their old values (`driving_values`).
pub fn resolve(
  sk : @sketch.Sketch,
  before? : Map[String, Double],
) -> @sketch.SolveReport raise Refused {
  let stored = before.unwrap_or_else(() => sk.driving_values())
  let report = sk.solve_after_value_edit(stored)
  if sk.offsets.is_empty() &&
    sk.freeform_offsets.is_empty() &&
    sk.freeform_chain_offsets.is_empty() {
    return report
  }
  asked(() => sk.refresh_offsets())
  let report = if report.ok() {
    sk.solve()
  } else {
    sk.solve_after_value_edit(stored)
  }
  if report.ok() || report.oversized is Some(_) {
    return report
  }
  // An offset something is fastened to can keep its source from moving at all.
  sk.solve_after_offset_edit(stored).unwrap_or(report)
}

///|
/// Run `f` on a copy of the sketch, solve it as a command does, and keep it. With
/// `strict`, an edit that makes the constraints unsolvable is refused. A refusal leaves the
/// sketch as it was.
pub fn[T] edit(
  sk : @sketch.Sketch,
  f : (@sketch.Sketch) -> T raise Refused,
  strict~ : Bool = false,
) -> (T, @sketch.SolveReport) raise Refused {
  let work = sk.copy()
  let out = f(work)
  let report = resolve(work)
  if strict && !report.keeps_orientation() {
    raise Refused(
      report.failure(_ => "the change makes the constraints unsolvable"),
    )
  }
  sk.become(work)
  (out, report)
}

///|
/// The dot-callable names this package itself uses.
extend @values.Vec2 with @geom.Vec2Geom::{
  angle,
  angle_between,
  cross,
  dist,
  dot,
  len,
  len2,
  normalized,
  perp,
}

///|
extend @values.Seg2 with @profile.Seg2Geom::{
  closest_param,
  derivative,
  point_at,
  reversed,
}

///|
/// Lengths closer than this are one place (mm).
const TOL : Double = 1.0e-7

///|
const PI : Double = 3.141592653589793

///|
const TAU : Double = @values.TAU

///|
/// The larger number; the other one where one is NaN.
fn fmax(a : Double, b : Double) -> Double {
  if a.is_nan() || a < b {
    b
  } else {
    a
  }
}

///|
/// The smaller number; the other one where one is NaN.
fn fmin(a : Double, b : Double) -> Double {
  if a.is_nan() || a > b {
    b
  } else {
    a
  }
}

///|
/// The remainder of `x / y` that is at least 0.
fn rem_euclid(x : Double, y : Double) -> Double {
  let r = x % y
  if r < 0.0 {
    r + y.abs()
  } else {
    r
  }
}

///|
/// 1 with the sign of `x`, for a zero too; NaN stays NaN.
fn signum(x : Double) -> Double {
  if x.is_nan() {
    x
  } else if x.reinterpret_as_int64() < 0L {
    -1.0
  } else {
    1.0
  }
}

///|
/// Rust's `f64::total_cmp`: IEEE 754's total order.
fn total_cmp(a : Double, b : Double) -> Int32 {
  let key = (x : Double) => {
    let bits = x.reinterpret_as_int64()
    bits ^ ((bits >> 63).reinterpret_as_uint64() >> 1).reinterpret_as_int64()
  }
  key(a).compare(key(b))
}

///|
/// Sort by `key`, equal ones staying in their order.
fn[T] sort_by_number(list : Array[T], key : (T) -> Double) -> Unit {
  for i in 1..<list.length() {
    let x = list[i]
    let k = key(x)
    let mut j = i
    while j > 0 && total_cmp(key(list[j - 1]), k) > 0 {
      list[j] = list[j - 1]
      j -= 1
    }
    list[j] = x
  }
}

///|
/// The position of a point; the origin for one that is not there.
fn at_point(sk : @sketch.Sketch, i : Int32) -> @values.Vec2 {
  sk.point(i).unwrap_or(@values.vec2_zero)
}

///|
/// The id of a curve; empty for one that is not there.
fn curve_id(sk : @sketch.Sketch, ci : Int32) -> String {
  match sk.curves.get(ci) {
    Some(c) => c.id
    None => ""
  }
}

///|
/// The id of a point; empty for one that is not there.
fn point_id(sk : @sketch.Sketch, i : Int32) -> String {
  match sk.points.get(i) {
    Some(p) => p.id
    None => ""
  }
}

///|
fn kind_of(sk : @sketch.Sketch, ci : Int32) -> @sketch.CurveKind? {
  sk.curves.get(ci).map(c => c.kind)
}

///|
/// The two end points of a curve, if it has ends.
fn ends_of(sk : @sketch.Sketch, ci : Int32) -> (Int32, Int32)? {
  match sk.curves.get(ci) {
    Some(c) => c.kind.ends()
    None => None
  }
}

///|
fn is_line(sk : @sketch.Sketch, ci : Int32) -> Bool {
  kind_of(sk, ci) is Some(Line(..))
}

///|
fn new_point(sk : @sketch.Sketch, at : @values.Vec2) -> Int32 raise Refused {
  asked(() => sk.add_point(at))
}

///|
fn add_c(
  sk : @sketch.Sketch,
  kind : @sketch.ConstraintKind,
) -> String raise Refused {
  asked(() => sk.add_constraint(kind))
}

///|
fn put_c(
  sk : @sketch.Sketch,
  kind : @sketch.ConstraintKind,
) -> Unit raise Refused {
  add_c(sk, kind) |> ignore
}

///|
/// Put point `to` in place of point `from` on curve `ci`.
fn swap_point(
  sk : @sketch.Sketch,
  ci : Int32,
  from : Int32,
  to : Int32,
) -> Unit {
  if sk.curves.get(ci) is Some(c) {
    c.kind = c.kind.map_points(p => if p == from { to } else { p })
  }
}

///|
/// Drop the constraints that `keep` answers no to. `keep` may change one.
fn keep_constraints(
  sk : @sketch.Sketch,
  keep : (@sketch.Constraint) -> Bool,
) -> Unit {
  sk.constraints.retain(keep)
}

///|
/// The ids of curves.
pub fn ids_of(sk : @sketch.Sketch, curves : Array[Int32]) -> Array[String] {
  curves.map(c => curve_id(sk, c))
}

///|
/// Canonical point indices for shared and transitively coincident sketch ends.
fn coincident_points(sk : @sketch.Sketch) -> Array[Int32] {
  let n = sk.points.length()
  let parent = Array::makei(n, i => i)
  fn root(i : Int32) -> Int32 {
    let mut i = i
    while parent[i] != i {
      parent[i] = parent[parent[i]]
      i = parent[i]
    }
    i
  }

  for c in sk.constraints {
    if c.kind is Coincident(p~, q~) && p >= 0 && p < n && q >= 0 && q < n {
      let (rp, rq) = (root(p), root(q))
      if rp != rq {
        parent[rp] = rq
      }
    }
  }
  Array::makei(n, root)
}

///|
/// Degrees of freedom of a sketch as it is.
fn dof_now(sk : @sketch.Sketch) -> Int32 {
  sk.copy().solve_with(analysis=Freedom).dof
}
