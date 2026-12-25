// What a solve asks of the design its joints are in.

///|
/// Two parts of a contact set that met on the way of a drive.
pub(all) struct Touch {
  a : String
  b : String
  /// How far of the way that is, from 0 to 1.
  fraction : Double
  /// How much earlier SolidCraft may stop, mm: it measures round parts on their meshes.
  early : Double
}

///|
/// An occurrence: a component placed in another one (0 for the design itself).
#derive(Eq, Debug)
pub(all) struct Part {
  id : UInt64
  name : String
  component : UInt64
  parent : UInt64
  grounded : Bool
  transform : Mat
}

///|
/// The design around the joints, as its other parts know it.
pub(all) struct Setting {
  parts : Array[Part]
  /// Copies a component pattern places, each with the occurrence it follows. Only among those
  /// that are placed now.
  copies : Map[UInt64, UInt64]
  /// Mirror images, each with the occurrence it follows. Only among those that are placed now.
  images : Map[UInt64, UInt64]
  /// The occurrences that aren't placed now: copies of a pattern that is suppressed or after the
  /// marker, those a configuration leaves out, and what only these hold.
  inactive : Array[UInt64]
  /// What links keep of the designs they link to.
  trees : Array[LinkTree]
  /// Where flexible occurrences show the parts inside them, in order (`poses_in_order`).
  poses : Array[PlacedPose]
  /// An expression's value, in mm or radians.
  eval : (String, @expr.Kind) -> Double raise JointError
  /// What a name in an expression stands for.
  parameter : (String) -> @expr.Value raise @expr.ExprError
  /// The frame of an origin that needs the model, in the coordinates of its part. It is given the
  /// setting as it is then. What this port can't find is `NotCovered`, which stops a solve; for any
  /// other error the joint is left out of it, as the original does.
  frame : (Setting, Origin) -> Mat raise JointError
  /// The radius of the round face an origin is on.
  radius : (Origin) -> Double raise JointError
  /// How far along a drive the parts of contact sets first touch, and the two that do; it is given
  /// the design a part of the way along, from 0 to 1.
  contact : (Assembly, (Double) -> (Setting, Assembly) raise JointError) -> Touch? raise JointError
  /// Component names.
  names : Map[UInt64, String]
  /// The component a sketch is in.
  sketch_owner : (UInt64) -> UInt64 raise JointError
  /// A cam's outline on a component, as that has it, and its size. The frame's z is the cam's axis.
  outline : (UInt64, CamProfile, Mat) -> (Array[@values.Vec3], Double) raise JointError
  /// The box round a component's bodies, empty without any.
  bounds : (UInt64) -> @geom.Aabb3 raise JointError
  /// The size of a component's largest body.
  size : (UInt64) -> Double
  /// The end of a component's round face centred at a point of it.
  round_end : (UInt64, @values.Vec3) -> Snap? raise JointError
}

///|
/// A value of a joint: its id and which one.
type Var = (UInt64, Int32)

///|
type Vars = @sorted_set.SortedSet[(UInt64, Int32)]

///|
type Ids = @sorted_set.SortedSet[UInt64]

///|
/// The values of joints, by id.
pub type Values = @sorted_map.SortedMap[UInt64, Array[Double]]

///|
/// Values kept as they are, each with the value it moves from.
pub type Held = @sorted_map.SortedMap[(UInt64, Int32), Double]

///|
/// Placements by occurrence.
pub type Worlds = @sorted_map.SortedMap[UInt64, Mat]

///|
/// Largest offset or value an expression may give a joint (mm, or radians for an angle).
const MAX_VALUE : Double = 1.0e9

///|
/// How deep a placement goes.
const MAX_PLACEMENT_DEPTH : Int32 = 64

///|
/// How deep occurrences are followed.
const MAX_DEPTH : Int32 = 1000

///|
/// `Setting::parts` by occurrence, by component its first occurrence, and the poses by the
/// occurrence they are for.
priv struct Index {
  by_id : Map[UInt64, Part]
  first_of : Map[UInt64, UInt64]
  poses : Poses
}

///|
fn Index::of(setting : Setting) -> Index {
  let by_id = Map([])
  let first_of = Map([])
  for p in setting.parts {
    if !by_id.contains(p.id) {
      by_id[p.id] = p
    }
    if !first_of.contains(p.component) {
      first_of[p.component] = p.id
    }
  }
  { by_id, first_of, poses: Poses::of(setting.poses), }
}

///|
/// The part the component `c` is placed by first.
fn Index::first(self : Index, c : UInt64) -> Part? {
  match self.first_of.get(c) {
    Some(id) => self.by_id.get(id)
    None => None
  }
}

///|
/// An occurrence's placement in the world, through its parents (`occurrence_world`).
fn Index::world(self : Index, occurrence : UInt64) -> Mat {
  if !self.poses.by.is_empty() {
    return self.along(self.chain(occurrence))
  }
  let mut m = Mat::identity()
  let mut at = self.by_id.get(occurrence)
  for _ in 0..<MAX_DEPTH {
    guard at is Some(p) else { break }
    m = p.transform.times(m)
    if p.parent == 0 {
      break
    }
    at = self.first(p.parent)
  }
  m
}

///|
/// How many occurrences are above it.
fn Index::depth(self : Index, occurrence : UInt64) -> Int32 {
  let mut at = occurrence
  let mut depth = 0
  for _ in 0..<MAX_DEPTH {
    guard self.by_id.get(at) is Some(p) else { break }
    if p.parent == 0 {
      break
    }
    depth += 1
    guard self.first_of.get(p.parent) is Some(up) else { break }
    at = up
  }
  depth
}

///|
/// An occurrence's placement from its own transform and the nearest one above it that is
/// placed already.
fn Index::solved_world(
  self : Index,
  placed : Worlds,
  occurrence : UInt64,
) -> Mat {
  guard self.by_id.get(occurrence) is Some(p) else { return Mat::identity() }
  let mut m = p.transform
  let mut parent = p.parent
  for _ in 0..<MAX_DEPTH {
    if parent == 0 {
      break
    }
    guard self.first_of.get(parent) is Some(id) else { break }
    if placed.get(id) is Some(w) {
      return w.times(m)
    }
    guard self.by_id.get(id) is Some(up) else { break }
    m = up.transform.times(m)
    parent = up.parent
  }
  m
}

///|
/// An occurrence's placement in the world.
pub fn Setting::world(self : Setting, occurrence : UInt64) -> Mat {
  Index::of(self).world(occurrence)
}

///|
/// Every occurrence's placement in the world.
pub fn Setting::worlds(self : Setting) -> Map[UInt64, Mat] {
  let index = Index::of(self)
  let out : Map[UInt64, Mat] = Map([])
  for p in self.parts {
    out[p.id] = index.world(p.id)
  }
  out
}

///|
/// The component an occurrence places (0 for the root).
pub fn Setting::component_of(
  self : Setting,
  occurrence : UInt64,
) -> UInt64 raise JointError {
  if occurrence == 0 {
    return 0
  }
  for p in self.parts {
    if p.id == occurrence {
      return p.component
    }
  }
  raise Unknown("occurrence \{occurrence}")
}

///|
/// From an origin's part to its occurrence, through the occurrences inside
/// (`inside_transform`).
fn Setting::inside_transform(
  self : Setting,
  o : Origin,
) -> Mat raise JointError {
  let mut m = Mat::identity()
  if o.inside.is_empty() {
    return m
  }
  let mut component = self.component_of(o.occurrence)
  if !self.poses.is_empty() {
    let index = Index::of(self)
    let path = index.chain(o.occurrence).map(p => p.id)
    for id in o.inside {
      guard index.by_id.get(id) is Some(p) && p.parent == component else {
        raise Invalid(
          "joint origin: its part is no longer in that sub-assembly",
        )
      }
      path.push(id)
      m = m.times(index.poses.in_parent(path, p.transform))
      component = p.component
    }
    return m
  }
  for id in o.inside {
    let found = self.parts
      .iter()
      .find_first(p => p.id == id && p.parent == component)
    guard found is Some(p) else {
      raise Invalid("joint origin: its part is no longer in that sub-assembly")
    }
    m = m.times(p.transform)
    component = p.component
  }
  m
}

///|
/// The world seen from the part a side is on (`in_side`).
pub fn Setting::in_side(self : Setting, o : Origin) -> Mat raise JointError {
  if o.occurrence == 0 && o.inside.is_empty() {
    return Mat::identity()
  }
  let world = self.world(o.occurrence).times(self.inside_transform(o))
  guard world.inverse() is Some(inverse) else {
    raise Invalid("joint origin: the occurrence's placement is singular")
  }
  inverse
}

///|
/// Why a frame can't be made at an origin.
fn degenerate(snap : Snap) -> JointError {
  Invalid(
    if snap.strict_alignment() {
      "secondary alignment: the direction is parallel to the primary axis or the frame is degenerate"
    } else {
      "joint origin: degenerate frame"
    },
  )
}

///|
/// The direction an `x` gives without the model: `Some(None)` for none.
fn plain_x(x : XRef?) -> @values.Vec3?? {
  match x {
    None => Some(None)
    Some(Direction(v)) => Some(Some(v))
    _ => None
  }
}

///|
/// The frame of an origin on a plane, given in the coordinates of its part.
pub fn plane_frame(
  plane : @values.Plane,
  pick : @values.Vec3?,
  x : @values.Vec3?,
  strict_x~ : Bool = false,
) -> Mat? {
  guard plane.x.cross(plane.y).normalized() is Some(n) else { return None }
  let origin = match pick {
    Some(p) => p - n.scale((p - plane.origin).dot(n))
    None => plane.origin
  }
  frame(origin, n, Some(x.unwrap_or(plane.x)), strict_x~)
}

///|
/// The frame of an origin on a line, given in the coordinates of its part.
pub fn axis_frame(
  origin : @values.Vec3,
  direction : @values.Vec3,
  pick : @values.Vec3?,
  x : @values.Vec3?,
  strict_x~ : Bool = false,
) -> Mat? {
  guard direction.normalized() is Some(z) else { return None }
  let origin = match pick {
    Some(p) => origin + z.scale((p - origin).dot(z))
    None => origin
  }
  frame(origin, z, x, strict_x~)
}

///|
/// An origin's frame in the coordinates of its part.
pub fn Setting::on_part(self : Setting, o : Origin) -> Mat raise JointError {
  let made = match o.snap {
    Frame(origin~, z~, x~) => frame(origin, z, x)
    Point(point~, z~, x~) => frame(point, z.unwrap_or(@values.vec3_z), x)
    Plane(plane~, pick~, x~) if plain_x(x) is Some(x) => {
      guard self.world_plane(plane) is Some(world) else {
        return (self.frame)(self, o)
      }
      match carried(world, self.in_side(o)) {
        Some(plane) => plane_frame(plane, pick, x)
        None => None
      }
    }
    Axis(axis~, pick~, x~) if plain_x(x) is Some(x) => {
      guard self.part_axis(o, axis) is Some((origin, direction)) else {
        return (self.frame)(self, o)
      }
      axis_frame(origin, direction, pick, x)
    }
    _ => return (self.frame)(self, o)
  }
  guard made is Some(m) else { raise degenerate(o.snap) }
  m
}

///|
/// The direction of an origin axis: `"X"` or `{"type": "origin", "axis": "X"}`.
fn origin_axis(axis : Json) -> @values.Vec3? {
  let name = match axis {
    String(name) => name
    { "type": "origin", "axis": String(name), .. } => name
    _ => return None
  }
  match name {
    "X" | "x" => Some(@values.vec3_x)
    "Y" | "y" => Some(@values.vec3_y)
    "Z" | "z" => Some(@values.vec3_z)
    _ => None
  }
}

///|
/// An origin's frame in the coordinates of its occurrence (`resolve_origin`).
pub fn Setting::origin_frame(
  self : Setting,
  o : Origin,
) -> Mat raise JointError {
  let on_part = self.on_part(o)
  if o.inside.is_empty() {
    on_part
  } else {
    self.inside_transform(o).times(on_part)
  }
}

///|
/// The points a joint turns its parts about, in the world: A's origin with the joint's lateral
/// offsets, and B's.
pub fn Setting::pivots(
  self : Setting,
  j : Joint,
) -> (@values.Vec3, @values.Vec3) raise JointError {
  let at = (o : Origin) => self.world(o.occurrence).times(self.origin_frame(o))
  let origin = @values.vec3(0.0, 0.0, 0.0)
  (j.offset_frame_a(at(j.a)).point(origin), at(j.b).point(origin))
}

///|
/// A's frame with the joint's lateral offsets.
fn Joint::offset_frame_a(self : Joint, frame : Mat) -> Mat {
  if self.offset_x == 0.0 && self.offset_y == 0.0 {
    frame
  } else {
    frame.times(shift(self.offset_x, self.offset_y, 0))
  }
}

///|
fn in_range(v : Double) -> Bool {
  @values.is_finite(v) && v.abs() < MAX_VALUE
}

///|
/// The joint with its offsets, angle and values worked out from their expressions
/// (`expressed`).
pub fn Setting::expressed(self : Setting, j : Joint) -> Joint raise JointError {
  let eval = (e : String?, kind : @expr.Kind, what : String, now : Double) => {
    guard e is Some(e) else { return now }
    let v = (self.eval)(e, kind) catch {
      err => raise Invalid("joint \{j.name}: \{what} `\{e}`: \{err.message()}")
    }
    if !in_range(v) {
      raise Invalid("joint \{j.name}: \{what} `\{e}` gives \{shown(v)}")
    }
    v
  }
  let x = j.exprs
  let offset_x = eval(x.offset_x, Length, "offset_x", j.offset_x)
  let offset_y = eval(x.offset_y, Length, "offset_y", j.offset_y)
  let offset = eval(x.offset, Length, "offset", j.offset)
  let angle = eval(x.angle, Angle, "angle", j.angle)
  let values = j.values.copy()
  for i, e in x.values {
    if e is None || i >= j.kind.count() {
      continue
    }
    let kind : @expr.Kind = if j.kind.is_angle(i) { Angle } else { Length }
    let v = eval(e, kind, j.kind.dofs()[i], 0.0)
    while values.length() <= i {
      values.push(0.0)
    }
    values[i] = v
  }
  { ..j, offset_x, offset_y, offset, angle, values, }
}

///|
/// A joint's limits worked out from their expressions (`expressed_limits`).
pub fn Setting::expressed_limits(
  self : Setting,
  j : Joint,
) -> Array[(Double, Double)?] raise JointError {
  let limits = j.limits.copy()
  for i, ends in j.exprs.limits {
    if ends is (None, None) || i >= j.kind.count() {
      continue
    }
    let kind : @expr.Kind = if j.kind.is_angle(i) { Angle } else { Length }
    let name = j.kind.dofs()[i]
    let (lo, hi) = limits.get(i).unwrap_or(None).unwrap_or((0.0, 0.0))
    let end = (e : String?, which : String, now : Double) => {
      guard e is Some(e) else { return now }
      let v = (self.eval)(e, kind) catch {
        err =>
          raise Invalid(
            "joint \{j.name}: \{name} \{which} `\{e}`: \{err.message()}",
          )
      }
      if !in_range(v) {
        raise Invalid(
          "joint \{j.name}: \{name} \{which} `\{e}` gives \{shown(v)}",
        )
      }
      v
    }
    let lo = end(ends.0, "minimum", lo)
    let hi = end(ends.1, "maximum", hi)
    if lo > hi {
      raise Invalid(
        "joint \{j.name}: \{name} limits: the minimum comes out above the maximum",
      )
    }
    while limits.length() <= i {
      limits.push(None)
    }
    limits[i] = Some((lo, hi))
  }
  limits
}
