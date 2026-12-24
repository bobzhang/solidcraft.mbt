// Origins on planes and axes of placed components, and origins as they are picked. Ported from
// `DatumRef` of `crates/doc/src/construct.rs`, `Document::placement_frame`, `axis_ref` and
// `resolve_snap` of `crates/doc/src/joints.rs`, and `origin_param` of
// `crates/engine/src/cmd/joints.rs`.

///|
/// A plane or axis of a placement's own origin: `o:2/3/origin/XY`.
priv struct Datum {
  /// The occurrences of the placement, the outermost first.
  path : Array[UInt64]
  /// `O`, `X`, `Y`, `Z`, `XY`, `XZ` or `YZ`.
  item : String
}

///|
/// What a datum is, where its placement has it.
priv enum DatumPart {
  AtPlane(@values.Plane)
  AtAxis(@values.Vec3, @values.Vec3)
  AtOrigin
}

///|
fn Datum::key(self : Datum) -> String {
  "o:\{self.path.map(id => id.to_string()).join("/")}/origin/\{self.item}"
}

///|
fn Datum::parse(key : String) -> Datum? {
  if key.length() > 2048 {
    return None
  }
  guard key.strip_prefix("o:") is Some(rest) else { return None }
  guard rest.rev_find("/origin/") is Some(at) else { return None }
  let item = rest[at + 8:].to_owned().to_upper()
  if !["O", "X", "Y", "Z", "XY", "XZ", "YZ"].contains(item) {
    return None
  }
  let path = []
  for id in rest[:at].split("/") {
    let id = id.to_owned()
    let n = @string.parse_uint64(id) catch { _ => return None }
    if n == 0 || n.to_string() != id {
      return None
    }
    path.push(n)
  }
  if path.is_empty() || path.length() > 64 {
    None
  } else {
    Some({ path, item, })
  }
}

///|
/// The datum a plane or an axis of an origin names, if it names one.
fn Datum::of(json : Json) -> Datum? {
  match json {
    { "type": "datum", "datum": String(key), .. } => Datum::parse(key)
    _ => None
  }
}

///|
fn Datum::to_json(self : Datum) -> Json {
  Json::object({
    "type": Json::string("datum"),
    "datum": Json::string(self.key()),
  })
}

///|
/// Where a placement given by its path is (`placement_frame`).
fn Setting::placement_frame(
  self : Setting,
  path : ArrayView[UInt64],
) -> Mat raise JointError {
  if path.length() > 64 || self.parts.length() > 100_000 {
    raise Invalid("the placement path exceeds work limits")
  }
  let mut frame = Mat::identity()
  let mut component = 0UL
  let seen : Set[UInt64] = Set([])
  for id in path {
    if id == 0 || !seen.insert_and_check(id) {
      raise Invalid("invalid placement path")
    }
    let found = self.parts
      .iter()
      .find_first(p => {
        p.id == id && p.parent == component && !self.inactive.contains(id)
      })
    guard found is Some(p) else {
      raise Invalid("the placement no longer exists")
    }
    frame = frame.times(p.transform)
    component = p.component
  }
  frame
}

///|
/// A plane carried by `m`, or itself where that leaves no plane.
fn carried(plane : @values.Plane, m : Mat) -> @values.Plane? {
  @geom.plane_new(m.point(plane.origin), m.vector(plane.x), m.vector(plane.y))
}

///|
fn Setting::datum(self : Setting, d : Datum) -> DatumPart raise JointError {
  let m = self.placement_frame(d.path)
  match d.item {
    "O" => AtOrigin
    "X" => AtAxis(m.point(@values.vec3_zero), m.vector(@values.vec3_x))
    "Y" => AtAxis(m.point(@values.vec3_zero), m.vector(@values.vec3_y))
    "Z" => AtAxis(m.point(@values.vec3_zero), m.vector(@values.vec3_z))
    name => {
      guard @values.Plane::named(name) is Some(plane) else {
        raise Unknown("plane `\{name}`")
      }
      AtPlane(carried(plane, m).unwrap_or(plane))
    }
  }
}

///|
/// A plane of an origin in the world, where it needs no model: `None` for the others.
fn Setting::world_plane(
  self : Setting,
  plane : Json,
) -> @values.Plane? raise JointError {
  match plane {
    { "type": "origin", "name": String(name), .. } => @values.Plane::named(name)
    _ =>
      match Datum::of(plane) {
        Some(d) =>
          match self.datum(d) {
            AtPlane(p) => Some(p)
            _ =>
              raise Invalid(
                "the datum is not a plane (pick the XY, XZ or YZ of a component)",
              )
          }
        None => None
      }
  }
}

///|
/// A line of an origin, seen from the part it is on, where it needs no model.
fn Setting::part_axis(
  self : Setting,
  o : Origin,
  axis : Json,
) -> (@values.Vec3, @values.Vec3)? raise JointError {
  if origin_axis(axis) is Some(direction) {
    return Some((@values.vec3_zero, direction))
  }
  guard Datum::of(axis) is Some(d) else { return None }
  let inverse = self.in_side(o)
  match self.datum(d) {
    AtAxis(origin, dir) => Some((inverse.point(origin), inverse.vector(dir)))
    _ =>
      raise Invalid(
        "the datum is not an axis (pick the X, Y or Z of a component)",
      )
  }
}

///|
/// The path of an occurrence, the outermost first (`occurrence_path`).
pub fn Setting::path_of(self : Setting, occurrence : UInt64) -> Array[UInt64] {
  let index = Index::of(self.parts)
  let path = []
  let mut at = index.by_id.get(occurrence)
  for _ in 0..<64 {
    guard at is Some(p) else { break }
    path.push(p.id)
    if p.parent == 0 {
      break
    }
    at = index.first(p.parent)
  }
  path.rev()
}

///|
/// An origin as it is picked, in the coordinates of the world. A length of it is in mm.
pub(all) enum Pick {
  /// A frame of its own.
  AtFrame(origin~ : @values.Vec3, z~ : @values.Vec3, x~ : @values.Vec3?)
  /// A point, its z along the part's own where none is given.
  AtPoint(point~ : @values.Vec3, z~ : @values.Vec3?, x~ : @values.Vec3?)
  /// A plane: `XY`, `XZ` or `YZ` of the part itself, or of a placement (`o:2/origin/XY`).
  OnPlane(name~ : String, pick~ : @values.Vec3?, x~ : @values.Vec3?)
  /// An axis: `X`, `Y` or `Z` of the part itself, or of a placement (`o:2/origin/Z`).
  OnAxis(name~ : String, pick~ : @values.Vec3?, x~ : @values.Vec3?)
  /// A snap on the part's geometry, in the part's own coordinates already.
  OnPart(Snap)
}

///|
/// The origin a pick on an occurrence is kept as (`origin_param`): it stays with the part, and
/// turns no more than the part does when the joints are solved again.
pub fn Setting::pick(
  self : Setting,
  occurrence : UInt64,
  pick : Pick,
) -> Origin raise JointError {
  let _ = self.component_of(occurrence)
  guard self.world(occurrence).inverse() is Some(inverse) else {
    raise Invalid("occurrence transform")
  }
  let turn = (x : @values.Vec3?) => {
    match x {
      None => None
      Some(d) => {
        if !@values.is_finite(d.len()) || d.len() <= 1.0e-9 {
          raise JointError::Invalid(
            "`x` is a direction [x, y, z], a face's name, or {face: [x, y, z]}",
          )
        }
        Some(XRef::Direction(inverse.vector(d)))
      }
    }
  }
  match pick {
    AtFrame(origin~, z~, x~) =>
      self.settled(
        Origin::new(
          occurrence,
          Frame(
            origin=inverse.point(origin),
            z=inverse.vector(z),
            x=x.map(d => inverse.vector(d)),
          ),
        ),
      )
    AtPoint(point~, z~, x~) => {
      let z = z.map(d => inverse.vector(d))
      let x = x.map(d => inverse.vector(d))
      if x is Some(x) &&
        (
          !@values.is_finite(x.len()) ||
          x.cross(z.unwrap_or(@values.vec3_z)).len() <=
          1.0e-9 * fmax(x.len(), 1.0)
        ) {
        raise Invalid("a point origin's `x` must be a direction off its z axis")
      }
      self.settled(
        Origin::new(occurrence, Point(point=inverse.point(point), z~, x~)),
      )
    }
    OnPlane(name~, pick~, x~) => {
      let plane = match Datum::parse(name) {
        Some(d) => d.to_json()
        None => {
          let item = name.to_upper()
          if !["XY", "XZ", "YZ"].contains(item) {
            raise Invalid("no plane `\{name}`")
          }
          if occurrence == 0 {
            Json::object({
              "type": Json::string("origin"),
              "name": Json::string(item),
            })
          } else {
            Datum::{ path: self.path_of(occurrence), item, }.to_json()
          }
        }
      }
      self.settled(
        Origin::new(
          occurrence,
          Plane(plane~, pick=pick.map(p => inverse.point(p)), x=turn(x)),
        ),
      )
    }
    OnAxis(name~, pick~, x~) => {
      let axis = match Datum::parse(name) {
        Some(d) => d.to_json()
        None => {
          let item = name.to_upper()
          if !["X", "Y", "Z"].contains(item) {
            raise Invalid("no axis `\{name}`")
          }
          Json::object({
            "type": Json::string("origin"),
            "axis": Json::string(item),
          })
        }
      }
      self.settled(
        Origin::new(
          occurrence,
          Axis(axis~, pick=pick.map(p => inverse.point(p)), x=turn(x)),
        ),
      )
    }
    OnPart(snap) => self.settled(Origin::new(occurrence, snap))
  }
}

///|
/// An origin just made, checked, with the turn it has now and, on a datum, the place it has now
/// (`settle`).
fn Setting::settled(self : Setting, o : Origin) -> Origin raise JointError {
  let m = self.origin_frame(o)
  let turn = Some(XRef::Direction(m.axis(0)))
  let snap = match o.snap {
    FaceCenter(pick~, face~, x=None) => Snap::FaceCenter(pick~, face~, x=turn)
    CircleCenter(pick~, face~, end~, x=None) =>
      CircleCenter(pick~, face~, end~, x=turn)
    Plane(plane~, pick~, x~) =>
      Plane(
        plane~,
        pick=if pick is None && Datum::of(plane) is Some(_) {
          Some(m.axis(3))
        } else {
          pick
        },
        x=if x is None { turn } else { x },
      )
    Axis(axis~, pick~, x~) =>
      Axis(
        axis~,
        pick=if pick is None && Datum::of(axis) is Some(_) {
          Some(m.axis(3))
        } else {
          pick
        },
        x=if x is None { turn } else { x },
      )
    snap => snap
  }
  { ..o, snap, }
}
