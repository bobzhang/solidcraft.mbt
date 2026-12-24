// Bringing a place of one part to a place of another by moving the part, not its bodies. Ported
// from `crates/engine/src/cmd/component_align.rs` and `Vec3::least_turn_to` of
// `solidcore/crates/solidcore-values`.

///|
/// One of the two places, in the world.
pub(all) struct Spot {
  at : (Double, Double, Double)
  /// The way it faces, when it faces one: a flat face's normal, a circle's axis.
  way : (Double, Double, Double)?
}

///|
fn dot(a : @values.Vec3, b : @values.Vec3) -> Double {
  a.x * b.x + a.y * b.y + a.z * b.z
}

///|
fn cross(a : @values.Vec3, b : @values.Vec3) -> @values.Vec3 {
  @values.vec3(
    a.y * b.z - a.z * b.y,
    a.z * b.x - a.x * b.z,
    a.x * b.y - a.y * b.x,
  )
}

///|
fn long(a : @values.Vec3) -> Double {
  dot(a, a).sqrt()
}

///|
/// The axis and angle of the least turn that brings `from` to `to`.
fn least_turn(
  from : @values.Vec3,
  to : @values.Vec3,
) -> (@values.Vec3, Double)? {
  if !(from.is_finite() && to.is_finite() && long(from) > 0 && long(to) > 0) {
    return None
  }
  let unit = (v : @values.Vec3) => {
    let l = long(v)
    if l > 1.0e-9 && @values.is_finite(l) {
      Some(v.scale(1.0 / l))
    } else {
      None
    }
  }
  let over = cross(from, to)
  let angle = @det.atan2(long(over), dot(from, to))
  let axis = match unit(over) {
    Some(axis) => axis
    None => {
      let k = if from.x.abs() < 0.9 {
        @values.vec3(1, 0, 0)
      } else {
        @values.vec3(0, 1, 0)
      }
      unit(cross(from, k)).unwrap_or(@values.vec3_z)
    }
  }
  Some((axis, angle))
}

///|
/// Move an occurrence so that its place `from` comes to `to`, facing it, or with `flip` facing the
/// same way. With `onto`, `to` is a plane or a flat face: the part goes straight along its normal.
/// With `coaxial` it keeps its place along the axis of the circle `to`.
pub fn align(
  model : @build.Model,
  id : UInt64,
  from : Spot,
  to : Spot,
  onto~ : Bool = false,
  coaxial~ : Bool = false,
  flip~ : Bool = false,
  path? : Array[UInt64],
  move_grounded~ : Bool = false,
) -> Unit raise @timeline.Refused {
  if flip && from.way is None && to.way is None {
    refuse(
      "flip needs a face, a face centre, a circle centre, a plane or a frame on one side: two points face no way to turn over",
    )
  }
  if coaxial && !(from.way is Some(_) && to.way is Some(_)) {
    refuse(
      "`coaxial` lines up two round picks: give each side as a circle_center snap or a frame",
    )
  }
  let vec = (p : (Double, Double, Double)) => @values.vec3(p.0, p.1, p.2)
  let facing = (
    own : (Double, Double, Double)?,
    other : (Double, Double, Double)?,
  ) => {
    let way = match (own, other) {
      (Some(own), _) => Some(vec(own))
      (None, other) => other.map(way => vec(way).scale(-1))
    }
    way.bind(way => {
      let l = long(way)
      if l > 0 && @values.is_finite(l) {
        Some(way.scale(1.0 / l))
      } else {
        None
      }
    })
  }
  let (a, b) = (facing(from.way, to.way), facing(to.way, from.way))
  let mut axis = @values.vec3_z
  let mut angle = 0.0
  if (a, b) is (Some(a), Some(b)) {
    // Coaxial, the least turn onto the axis; `flip` turns it over from there.
    let meet = if coaxial && dot(a, b) >= 0 { b } else { b.scale(-1) }
    let want = if flip { meet.scale(-1) } else { meet }
    if least_turn(a, want) is Some((about, turn)) && turn.abs() > 1.0e-12 {
      axis = about
      angle = turn
    }
  }
  let (start, end) = (vec(from.at), vec(to.at))
  let by = match b {
    Some(n) if onto => n.scale(dot(n, end - start))
    Some(n) if coaxial => end - start - n.scale(dot(n, end - start))
    _ => end - start
  }
  if !(by.is_finite() && start.is_finite() && @values.is_finite(angle)) {
    refuse("non-finite alignment transform")
  }
  let three = (v : @values.Vec3) => (v.x, v.y, v.z)
  move_occurrence(
    model,
    id,
    { by: three(by), origin: three(start), axis: three(axis), angle, },
    world=true,
    path?,
    move_grounded~,
  )
}
