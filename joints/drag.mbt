// Dragging a part by a point of it, frame by frame. Ported from
// `crates/ui-egui/src/joint_drag.rs`.

///|
/// A drag under way: what a frame leaves for the next.
struct Drag {
  occurrence : UInt64
  path : Array[UInt64]
  /// The joints it moves.
  scope : Scope
  /// The point held, in the world where the design has the part, and in the part.
  at : @values.Vec3
  own : @values.Vec3
  pivot : Pivot?
  carry : Carry
  /// Where the pointer was.
  mut pointer : @values.Vec3
  /// Where the last frame shows the part, and the values it shows of the joints that stand
  /// elsewhere than in the design.
  mut world : Mat
  mut shown : Array[(UInt64, Array[Double])]
  /// With contact sets on a frame goes on from where the last one left the parts: how it stops them,
  /// the same for the whole drag, and that last frame.
  contact : (Assembly, (Double) -> (Setting, Assembly) raise JointError) -> Touch? raise JointError
  mut last : Reached?
}

///|
/// The point a part turns about, and how far its far side is from there.
priv struct Pivot {
  at : @values.Vec3
  radius : Double
}

///|
/// Takes hold of a part at a point of the world. A part on a ball joint to a fixed part turns like
/// a trackball; `corners` are those of the box round its bodies, in its component. `path` says which
/// copy of a part placed more than once, from the root down, and `scope` which joints move.
pub fn Setting::take_hold(
  self : Setting,
  assembly : Assembly,
  occurrence : UInt64,
  at : @values.Vec3,
  corners~ : Array[@values.Vec3] = [],
  path~ : Array[UInt64] = [],
  scope~ : Scope = Chain,
) -> Drag raise JointError {
  let world = self.shown_at(occurrence, path)
  guard world.inverse() is Some(inverse) else {
    raise Invalid("occurrence transform")
  }
  let fixed = self.solve(assembly).fixed
  let mut pivot = None
  for j in assembly.joints {
    if j.suppressed || j.kind != Ball {
      continue
    }
    let own_a = j.a.occurrence == occurrence
    let other = if own_a { j.b.occurrence } else { j.a.occurrence }
    if (own_a || j.b.occurrence == occurrence) && fixed.contains(other) {
      let own = if own_a { j.a } else { j.b }
      let about = world.times(self.origin_frame(own)).point(@values.vec3_zero)
      let mut radius = 0.0
      for corner in corners {
        radius = fmax(radius, (world.point(corner) - about).len())
      }
      pivot = Some({ at: about, radius, })
      break
    }
  }
  {
    occurrence,
    path,
    scope,
    at,
    own: inverse.point(at),
    pivot,
    carry: Carry::new(),
    pointer: at,
    world,
    shown: [],
    contact: self.contact,
    last: None,
  }
}

///|
/// Where the point held is shown.
pub fn Drag::point(self : Drag) -> @values.Vec3 {
  self.world.point(self.own)
}

///|
/// What to ask for so that the point held goes to `to`, from where the last frame has the part.
fn Drag::target(
  self : Drag,
  world : Mat,
  to : @values.Vec3,
  z : @values.Vec3?,
) -> Target {
  {
    ..Target::new(self.occurrence, self.at, to),
    path: self.path,
    scope: self.scope,
    axis: z.map(z => (world.axis(2), z)),
    from: if self.last is Some(_) {
      []
    } else {
      self.shown
    },
  }
}

///|
/// The point held and the part's z, turned about the pivot as far as the pointer moved across
/// the line from there.
fn Drag::turned(
  self : Drag,
  pivot : Pivot,
  to : @values.Vec3,
) -> (@values.Vec3, @values.Vec3) {
  let still = (self.point(), self.world.axis(2))
  let arm = self.point() - pivot.at
  guard arm.normalized() is Some(out) else { return still }
  let moved = to - self.pointer
  let across = moved - out.scale(moved.dot(out))
  let angle = across.len() / fmax(arm.len(), pivot.radius)
  guard angle > 0.0 &&
    @values.is_finite(angle) &&
    out.cross(across).normalized() is Some(k) else {
    return still
  }
  let (sin, cos) = (@det.sin(angle), @det.cos(angle))
  let turn = (v : @values.Vec3) => {
    v.scale(cos) + k.cross(v).scale(sin) + k.scale(k.dot(v) * (1.0 - cos))
  }
  guard turn(self.world.axis(2)).normalized() is Some(z) else { return still }
  (pivot.at + turn(arm), z)
}

///|
/// One frame: the design with the point held as near as it goes to `to`, the pointer's place.
/// The design itself stays the one the drag began on.
pub fn Setting::drag_frame(
  self : Setting,
  assembly : Assembly,
  drag : Drag,
  to : @values.Vec3,
) -> Reached raise JointError {
  let (aim, z) = match drag.pivot {
    None => (to, None)
    Some(pivot) => {
      let (aim, z) = drag.turned(pivot, to)
      (aim, Some(z))
    }
  }
  drag.pointer = to
  let r = { ..self, contact: drag.contact, }.reach(
    assembly,
    drag.target(self.shown_at(drag.occurrence, drag.path), aim, z),
    carry=drag.carry,
    shown?=drag.last.map(r => r.placed.written),
  )
  if r.reason is Some(_) {
    return r
  }
  if assembly.rest.get("contact_enabled") is Some(True) {
    drag.last = Some(r)
  }
  drag.world = self.moved(r.placed.written).shown_at(drag.occurrence, drag.path)
  let shown = []
  for j in r.placed.written.assembly.joints {
    if assembly.joint(j.id) is Some(was) && was.values != j.values {
      shown.push(
        (
          j.id,
          j.values.mapi((i, v) => {
            if j.kind.is_angle(i) {
              degrees(v)
            } else {
              v
            }
          }),
        ),
      )
    }
  }
  drag.shown = shown
  r
}

///|
/// Lets go: the design where the last frame showed it.
pub fn Setting::let_go(
  self : Setting,
  assembly : Assembly,
  drag : Drag,
) -> Reached raise JointError {
  if drag.last is Some(r) {
    return r
  }
  let z = drag.pivot.map(_ => drag.world.axis(2))
  self.reach(
    assembly,
    drag.target(self.shown_at(drag.occurrence, drag.path), drag.point(), z),
  )
}
