// How far an extrude goes, and what its caps are called. Ported from `Extent` of
// `crates/doc/src/document.rs`; `extent_sides`, `second_side`, `extrude_cap_names` and
// `extrude_within_reach` of `crates/doc/src/eval.rs`; `extrude_cap_role` of
// `crates/doc/src/lineage.rs`; `symmetric_offset_intervals` of
// `solidcore/crates/cad-geom/src/extrude.rs`; and the steps `format/v28`, `v51` and `v76`
// of older designs.

///|
priv enum Direction {
  Positive
  Negative
  Symmetric
}

///|
/// What an extrude stores of its extent, as far as straight ones use it.
priv struct Extent {
  distance : String
  direction : Direction
  /// The distance of a symmetric extent is its whole length, not one side's.
  total_distance : Bool
  distance2 : String?
  start_offset : String?
  symmetric_offset : Bool
  /// The second side lies the other way from where the first went.
  second_follows_first : Bool
  taper : String?
  taper2 : String?
  corners : @extrude.CornerRule
  /// The way a symmetric extent went when it had one side.
  one_sided : Direction?
  /// It runs through every body instead of its distance, a join only to their far corner;
  /// older designs took the side from the direction alone.
  through_all : Bool
  to_corner : Bool
  by_direction : Bool
  through_all2 : Bool
  /// What it starts and ends at, and its second side.
  from : ExtentObject?
  to : ExtentObject?
  to2 : ExtentObject?
  /// A join leaves the body it runs to alone.
  to_body_apart : Bool
  /// What else it says that this package does not work out.
  beyond : String?
}

///|
/// A face or a point an extrude starts or ends at.
priv struct ExtentObject {
  point : @values.Vec3
  /// Which of the feature's face names is its face's.
  name : Int32
  offset : String?
}

///|
/// How a pick of the extent is called.
fn extent_object(
  fields : Map[String, Json],
  name : String,
  offset : String,
  index : Int32,
) -> ExtentObject? raise Failure {
  guard field(fields, name) is Some(json) else { return None }
  guard points_in(Some([json])) is Some([point]) else {
    raise Invalid("damaged design: `\{name}` is not a point")
  }
  Some({ point, name: index, offset: expression_in(fields, offset), })
}

///|
fn direction_in(
  fields : Map[String, Json],
  name : String,
) -> Direction? raise Failure {
  match field(fields, name) {
    None => None
    Some(String("positive")) => Some(Positive)
    Some(String("negative")) => Some(Negative)
    Some(String("symmetric")) => Some(Symmetric)
    Some(other) =>
      raise Invalid("damaged design: `\{name}` is \{other.stringify()}")
  }
}

///|
/// The expression `name`.
fn expression_in(
  fields : Map[String, Json],
  name : String,
) -> String? raise Failure {
  match field(fields, name) {
    None => None
    Some(String(e)) => Some(e)
    Some(_) => raise Invalid("damaged design: `\{name}` is not an expression")
  }
}

///|
fn Extent::read(json : Json?, format : UInt32) -> Extent raise Failure {
  guard json is Some(Object(fields)) else {
    raise Invalid("damaged design: the extrude has no `extent`")
  }
  guard expression_in(fields, "distance") is Some(distance) else {
    raise Invalid("damaged design: the extent has no `distance`")
  }
  let distance2 = expression_in(fields, "distance2")
  let direction = direction_in(fields, "direction").unwrap_or(Positive)
  // The step to format 28: a second side used to turn the first one's back.
  let direction = if format < 28 &&
    distance2 is Some(_) &&
    direction is Negative {
    Positive
  } else {
    direction
  }
  // The step to format 51: the second side used to follow where the first went.
  let followed = format < 51 &&
    distance2 is Some(_) &&
    field(fields, "to") is None &&
    !is_on(fields, "through_all") &&
    !(direction is Symmetric)
  let mut beyond = None
  for name in ["to_ref", "from_ref", "to2_ref"] {
    if field(fields, name) is Some(_) {
      beyond = Some("an extrude to a construction plane or point")
    }
  }
  if is_on(fields, "to_next") {
    beyond = Some("an extrude to the next body")
  }
  let to = extent_object(fields, "to", "to_offset", 0)
  let from = extent_object(
    fields,
    "from",
    "",
    if to is Some(_) {
      1
    } else {
      0
    },
  )
  let to2 = extent_object(
    fields,
    "to2",
    "to_offset2",
    (if to is Some(_) { 1 } else { 0 }) + (if from is Some(_) { 1 } else { 0 }),
  )
  {
    distance,
    direction,
    total_distance: match field(fields, "convention") {
      None | Some(String("legacy_per_side")) => false
      Some(String("total_distance")) => true
      Some(other) =>
        raise Invalid("damaged design: `convention` is \{other.stringify()}")
    },
    distance2,
    start_offset: expression_in(fields, "start_offset"),
    symmetric_offset: is_on(fields, "symmetric_offset"),
    second_follows_first: followed || is_on(fields, "second_follows_first"),
    taper: expression_in(fields, "taper"),
    taper2: expression_in(fields, "taper2"),
    corners: match fields.get("corner") {
      Some(String("round")) => Round
      Some(String("tangent")) => Tangent
      _ => PreserveCurvature
    },
    one_sided: direction_in(fields, "one_sided_direction"),
    through_all: is_on(fields, "through_all"),
    to_corner: is_on(fields, "through_all_to_corner"),
    by_direction: is_on(fields, "through_all_by_direction"),
    through_all2: is_on(fields, "through_all2"),
    from,
    to,
    to2,
    to_body_apart: is_on(fields, "to_body_apart"),
    beyond,
  }
}

///|
/// What names the caps of a prism.
priv enum CapRoles {
  ByHeight
  TwoSided
  Named(String, String)
}

///|
/// One prism an extrude makes of each region: from `lo` to `hi` along the sketch's
/// normal, with the names of its low and its high cap, and the others each answers to.
priv struct Interval {
  lo : Double
  hi : Double
  caps : (String, String)
  cap_synonyms : (Array[String], Array[String])
  lean : Lean?
  /// The other side, where it leans on its own: the two become one tool.
  beside : Interval?
}

///|
/// How the sides of a prism lean: its section `z` over `from` is the profile moved out by
/// `slope * z`.
priv struct Lean {
  from : Double
  slope : Double
  /// How corners that open are closed.
  corners : @extrude.CornerRule
}

///|
fn Interval::new(
  lo : Double,
  hi : Double,
  roles : CapRoles,
  one_sided? : Direction,
) -> Interval {
  let caps = match roles {
    TwoSided => ("bottom", "top")
    Named(low, high) => (low, high)
    ByHeight => (cap_role(lo), cap_role(hi))
  }
  let spans = caps.0 == "bottom" && caps.1 == "top" && !(roles is TwoSided)
  let (low, high) = match one_sided {
    Some(Positive) if spans => (["start"], [])
    Some(Negative) if spans => ([], ["start"])
    _ => ([], [])
  }
  if roles is ByHeight {
    low.push("cap:low")
    high.push("cap:high")
  }
  { lo, hi, caps, cap_synonyms: (low, high), lean: None, beside: None, }
}

///|
/// The role of a cap by how high it lies over the sketch plane.
fn cap_role(height : Double) -> String {
  let tol = 1.0e-6 * (1.0 + height.abs())
  if height.abs() <= tol {
    "start"
  } else if height > 0.0 {
    "top"
  } else {
    "bottom"
  }
}

///|
/// The side of the sketch the second distance goes to, 1 along the normal or -1 against
/// it.
fn second_side(first : Double, negative : Bool, follows_first : Bool) -> Double {
  let along = if follows_first { first < 0.0 } else { negative }
  if along {
    1.0
  } else {
    -1.0
  }
}

///|
/// The two intervals of a symmetric extent whose halves start `gap` off the sketch.
fn symmetric_offset_intervals(
  gap : Double,
  half : Double,
) -> ((Double, Double), (Double, Double)) {
  let gap = gap.abs()
  ((gap, gap + half), (-gap - half, -gap))
}

///|
const HALF_TURN : Double = 3.141592653589793

///|
/// How far from its sketch plane an extrusion may end.
const MAX_EXTRUDE_REACH : Double = 1.0e7

///|
fn within_reach(ends : Array[Double]) -> Unit raise Failure {
  for x in ends {
    if x.abs() >= MAX_EXTRUDE_REACH {
      raise Invalid(
        "the extrusion is too long: its end is \{shown(x)} mm from the sketch plane, past the limit of 10000000 mm",
      )
    }
  }
}

///|
/// Where the second side of an extrude ends when no distance says it.
priv enum SecondEnd {
  /// So far, the other way from the first side.
  Reach(Double)
  Level(Double)
}

///|
/// Where the two ends of the extent lie before it is offset, the first distance worked
/// out as `d` (`extent_sides`).
fn Document::sides(
  self : Document,
  extent : Extent,
  d : Double,
  direction : Direction,
  second_end : SecondEnd?,
) -> (Double, Double) raise Failure {
  match (extent.distance2, direction) {
    (Some(e), direction) => {
      let negative = direction is Negative
      let first = if negative { -d } else { d }
      match second_end {
        Some(Reach(reach)) =>
          return (if first < 0.0 { reach } else { -reach }, first)
        Some(Level(level)) => return (level, first)
        None => ()
      }
      let second = self.val(e, Length) *
        second_side(
          first,
          negative,
          extent.second_follows_first ||
          extent.to is Some(_) ||
          extent.through_all,
        )
      (second, first)
    }
    (None, Positive) => (0.0, d)
    (None, Negative) => (-d, 0.0)
    (None, Symmetric) => {
      let half = if extent.total_distance && !extent.through_all {
        d * 0.5
      } else {
        d
      }
      (-half, half)
    }
  }
}

///|
/// How far the bodies' corners reach each way from `start` along the sketch's normal: below
/// it, then above it (`through_all_side_reaches`). Without names, of every body.
fn Run::side_reaches(
  self : Run,
  f : Feature,
  plane : @values.Plane,
  start : Double,
  named : Array[String],
  exact : Bool,
) -> (Double, Double) raise Failure {
  let n = plane.normal()
  let mut below = 0.0
  let mut above = 0.0
  let mut any = false
  let here = self.document.component_transform(f.component)
  for body in self.bodies {
    if !named.is_empty() && !named.contains(body.name) {
      continue
    }
    let world = self.world(body)
    // A body the extrude names is met where it is shown.
    let shape = if named.is_empty() || world == here {
      body.shape
    } else {
      guard here.inverse() is Some(back) else {
        raise Invalid("the component has a singular placement")
      }
      body.shape.at(back.times(world))
    }
    guard shape.brep is Some(brep) else {
      if exact {
        raise NotCovered("`\{body.name}`, which this step works on,")
      }
      any = true
      continue
    }
    let box = if exact {
      exact_box(brep) catch {
        _ => measured_box(brep)
      }
    } else {
      finite_box(brep)
    }
    if box.lo.x > box.hi.x {
      continue
    }
    any = true
    for i in 0..<8 {
      let p = @values.vec3(
        if (i & 1) == 0 {
          box.lo.x
        } else {
          box.hi.x
        },
        if (i & 2) == 0 {
          box.lo.y
        } else {
          box.hi.y
        },
        if (i & 4) == 0 {
          box.lo.z
        } else {
          box.hi.z
        },
      )
      let h = (p - plane.origin).dot(n) - start
      if h < 0.0 {
        below = fmax(below, -h)
      } else {
        above = fmax(above, h)
      }
    }
  }
  if !any {
    raise Invalid("through all needs a body to cut")
  }
  (below, above)
}

///|
/// How far through all goes from `start`, past every body on either side.
fn Run::through_all(
  self : Run,
  f : Feature,
  plane : @values.Plane,
  start : Double,
  named : Array[String],
  exact~ : Bool = false,
) -> Double raise Failure {
  let (below, above) = self.side_reaches(f, plane, start, named, exact)
  fmax(below, above) * 1.02 + 1.0
}

///|
/// How high over the sketch the picked face or point lies (`object_height`), and the body the
/// face is of. Only faces parallel to the sketch are here, and points on no other face.
fn Run::object_level(
  self : Run,
  f : Feature,
  object : ExtentObject,
  plane : @values.Plane,
) -> (Double, String?) raise Failure {
  let n = plane.normal()
  let here = self.document.component_transform(f.component)
  guard here.inverse() is Some(back) else {
    raise Invalid("the component has a singular placement")
  }
  let pinned = match f.fields.get("extent") {
    Some(Object(extent)) => !list_in(extent, "picked_placements").is_empty()
    _ => false
  }
  // The level of a flat face parallel to the sketch, seen from the feature's component.
  let level = (surface : @brep.Surface, by : Placement) => {
    match flat_side(surface) {
      Some((origin, normal)) => {
        let q = by.point(origin)
        let m = by.vector(normal)
        if m.cross(n).len() < 1.0e-9 * m.len() {
          Some((q - plane.origin).dot(n))
        } else {
          None
        }
      }
      None => None
    }
  }
  let name = f.names("face_names").get(object.name).unwrap_or("")
  let own = (object.point - plane.origin).dot(n)
  if name != "" {
    let found : Array[(Double, String)] = []
    let mut loose = false
    for body in self.bodies {
      guard EdgeTable::of(body.shape) is Some(table) else {
        loose = true
        continue
      }
      let by = back.times(self.world(body))
      let only = table.only_side(name, into_body(by, object.point))
      for i, face in table.brep.faces {
        match only {
          Some(only) => if !only.contains(i) { continue }
          None =>
            match table.level(i, name) {
              None => continue
              Some(l) if !l.exactly() => {
                loose = true
                continue
              }
              _ => ()
            }
        }
        if pinned && !by.is_identity() {
          raise NotCovered("an extrude to a body of another component")
        }
        guard level(face.surface, by) is Some(h) else {
          raise NotCovered("an extrude to a curved or slanted face")
        }
        found.push((h, body.name))
      }
    }
    // A face that is a piece now, or another piece than it was, is found as face edits find it.
    if found.is_empty() &&
      here.is_identity() &&
      self.bodies.all(b => self.world(b).is_identity()) &&
      FaceFinder::new(self, f).locate(None, name, object.point) is At(b, i) &&
      EdgeTable::of(self.bodies[b].shape) is Some(table) {
      guard level(table.brep.faces[i].surface, back) is Some(h) else {
        raise NotCovered("an extrude to a curved or slanted face")
      }
      found.push((h, self.bodies[b].name))
    }
    guard found is [first, ..] else {
      if loose || self.unsure || (needs_more(name) && !self.unheard_of(name)) {
        raise NotCovered("finding the face `\{elided(name)}` again")
      }
      raise reselect(f, name)
    }
    if found.any(hit => (hit.0 - first.0).abs() > 1.0e-9) {
      raise NotCovered("finding the face `\{elided(name)}` again")
    }
    let on = if found.all(hit => hit.1 == first.1) {
      first.1
    } else {
      raise NotCovered("telling whose face `\{elided(name)}` is")
    }
    return (first.0, Some(on))
  }
  // A point: the nearest face, where it is parallel to the sketch, gives its own level.
  guard self.nearest_pick(object.point, back, n) is Some(hit) else {
    raise NotCovered("an extrude to an unnamed face")
  }
  guard hit is Some((body, face)) else { return (own, None) }
  let body = self.bodies[body]
  guard body.shape.brep is Some(brep) else { return (own, None) }
  guard level(brep.faces[face].surface, back.times(self.world(body))) is Some(h) else {
    raise NotCovered("an extrude to an unnamed face")
  }
  // Off it the point is on a plane of its own.
  let off = (h - own).abs()
  if off <= 1.0e-9 {
    (h, Some(body.name))
  } else if off > fmax(brep.tolerance, 1.0e-6) * 2.0 {
    (own, None)
  } else {
    raise NotCovered("an extrude to an unnamed face")
  }
}

///|
/// Whether a piece's name is of a face that no body has any part of: however SolidCraft looks for
/// a piece, it starts from the faces with its stem.
fn Run::unheard_of(self : Run, name : String) -> Bool {
  let stem = strip_piece(name)
  name.contains("#[") &&
  !needs_more(stem) &&
  self.bodies.all(body => {
    EdgeTable::of(body.shape) is Some(table) && table.with_stem(name).is_empty()
  })
}

///|
/// The prisms of a straight extent, and the bodies it runs to, which a join takes in.
fn Run::intervals(
  self : Run,
  f : Feature,
  extent : Extent,
  plane : @values.Plane,
  operation : String,
) -> (Array[Interval], Array[String]) raise Failure {
  if extent.beyond is Some(what) {
    raise NotCovered(what)
  }
  let document = self.document
  let angle = (e : String?, other : Double) => {
    match e {
      Some(e) => document.val(e, Angle)
      None => other
    }
  }
  let taper = angle(extent.taper, 0.0)
  if (taper != 0.0 || angle(extent.taper2, 0.0) != 0.0) &&
    (extent.through_all2 || extent.to2 is Some(_)) {
    raise Invalid(
      "not supported yet: a taper with the second side Through All or To Object; give the second side a Distance, or leave out the taper",
    )
  }
  if extent.taper2 is Some(_) && extent.distance2 is None {
    raise Invalid("`taper2` goes with `distance2` (the second side's taper)")
  }
  let taper2 = angle(extent.taper2, taper)
  if taper.abs() >= HALF_TURN / 2.0 - 1.0e-3 ||
    taper2.abs() >= HALF_TURN / 2.0 - 1.0e-3 {
    raise Invalid("taper must be between −90° and 90°")
  }
  let to_bodies = []
  let from = match extent.from {
    Some(object) => self.object_level(f, object, plane).0
    None => 0.0
  }
  let off = from +
    (match extent.start_offset {
      Some(e) => document.val(e, Length)
      None => 0.0
    })
  let named = f.names("targets")
  let length = (e : String?) => {
    match e {
      Some(e) => document.val(e, Length)
      None => 0.0
    }
  }
  let end = (object : ExtentObject, what : String) => {
    let (h, body) = self.object_level(f, object, plane)
    if body is Some(name) && !extent.to_body_apart && !to_bodies.contains(name) {
      to_bodies.push(name)
    }
    let past = length(object.offset)
    // Past the face by the offset, in the direction travelled.
    let to = h + (if h >= off { past } else { -past })
    if (to - off).abs() < 1.0e-9 {
      raise Failure::Invalid("\{what} object is where the extrude starts")
    }
    to - off
  }
  let saved = Some(document.val(extent.distance, Length)) catch { _ => None }
  let kept_below = !extent.by_direction && saved is Some(d) && d < 0.0
  let symmetric = extent.direction is Symmetric &&
    extent.distance2 is None &&
    extent.to is None
  let to_corner = extent.through_all &&
    extent.to_corner &&
    operation == "join" &&
    extent.to is None
  // A cut runs past the bodies, wherever it ends.
  let ends_show = !(operation is ("cut" | "intersect"))
  let d = match extent.to {
    Some(object) => end(object, "the To")
    None if to_corner => {
      let (below, above) = self.side_reaches(f, plane, off, named, true)
      let down = match extent.direction {
        Symmetric => extent.distance2 is Some(_) && kept_below
        Negative => !kept_below
        Positive => kept_below
      }
      let reach = if symmetric {
        fmax(below, above)
      } else if down {
        below
      } else {
        above
      }
      // Pointing away from the bodies, it goes as far as any other.
      let reach = if !symmetric && !(reach > 0.0) {
        self.through_all(f, plane, off, named, exact=ends_show)
      } else {
        reach
      }
      if kept_below {
        -reach
      } else {
        reach
      }
    }
    None if extent.through_all => {
      let reach = self.through_all(f, plane, off, named, exact=ends_show)
      if kept_below {
        -reach
      } else {
        reach
      }
    }
    None => document.val(extent.distance, Length)
  }
  let second_end = match (extent.to2, extent.through_all2) {
    (Some(object), _) => Some(Level(end(object, "the second side's To")))
    (None, true) =>
      Some(Reach(self.through_all(f, plane, off, named, exact=ends_show)))
    (None, false) => None
  }
  // To an object it goes one way only.
  let direction = if extent.to is Some(_) {
    Direction::Positive
  } else {
    extent.direction
  }
  let (a, b) = document.sides(extent, d, direction, second_end)
  let two_ways = extent.distance2 is Some(_) ||
    (extent.to is None && extent.direction is Symmetric)
  if two_ways && (taper != 0.0 || taper2 != 0.0) {
    if field(f.fields, "thin") is Some(_) {
      raise Invalid(
        "not supported yet: a taper on a thin extrude with two sides or symmetric",
      )
    }
    if direction is Symmetric && extent.symmetric_offset && off.abs() > 1.0e-9 {
      raise Invalid("not supported yet: a taper with symmetric offset")
    }
    return ([tapered_sides(extent, a, b, off, taper, taper2)], to_bodies)
  }
  // A negative distance flips the side.
  let (lo, hi) = if a <= b { (a, b) } else { (b, a) }
  let (lo, hi) = if to_corner && symmetric {
    let (below, above) = self.side_reaches(f, plane, off, named, true)
    (-below, above)
  } else {
    (lo, hi)
  }
  if direction is Symmetric && extent.symmetric_offset && off.abs() > 1.0e-9 {
    if extent.distance2 is Some(_) {
      raise Invalid(
        "not supported yet: symmetric offset with a second distance",
      )
    }
    if extent.from is Some(_) {
      raise Invalid("not supported yet: symmetric offset with From Object")
    }
    let (above, below) = symmetric_offset_intervals(off, hi)
    within_reach([below.0, above.1])
    return (
      [
        Interval::new(above.0, above.1, Named("bottom_pos", "top_pos")),
        Interval::new(below.0, below.1, Named("bottom_neg", "top_neg")),
      ],
      to_bodies,
    )
  }
  within_reach([lo + off, hi + off])
  if taper != 0.0 || taper2 != 0.0 {
    let up = hi > 0.0
    let slope = @det.tan(taper)
    let made = Interval::new(lo + off, hi + off, ByHeight)
    let lean : Lean = {
      from: off,
      slope: if up {
        slope
      } else {
        -slope
      },
      corners: extent.corners,
    }
    return ([{ ..made, lean: Some(lean), }], to_bodies)
  }
  let one_sided = match (direction, extent.distance2) {
    (Symmetric, None) => extent.one_sided
    _ => None
  }
  (
    [
      Interval::new(
        lo + off,
        hi + off,
        if extent.distance2 is Some(_) {
          TwoSided
        } else {
          ByHeight
        },
        one_sided?,
      ),
    ],
    to_bodies,
  )
}
