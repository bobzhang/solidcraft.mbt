// The contour flange: an open profile pushed out into walls joined by bends. Ported from
// `SurfaceSheet::contour`, `pushed` and `offset_profile` of
// crates/doc/src/sheet_surface_convert.rs and `SheetContour` of crates/doc/src/eval_more.rs.
// Straight profiles; the original also rolls arcs.

///|
/// Where a contour's profile lies across the sheet's thickness.
pub(all) enum Orientation {
  /// On the sheet's surface.
  Side1
  Center
  Side2
}

///|
pub fn Orientation::parse(name : String?) -> Orientation raise SheetError {
  match name {
    None | Some("side1") => Side1
    Some("center") => Center
    Some("side2") => Side2
    Some(_) =>
      raise Refused("contour flange orientation must be center, side1 or side2")
  }
}

///|
/// Below this angle two lines of a profile run on in one (radians).
const SMOOTH : Double = 1.0e-6

///|
/// The profile `segs`, end to end, pushed `distance` out along the plane's normal (both ways where
/// `symmetric`), with a bend at each corner. `flip` puts the material on the profile's left;
/// `reverse` pushes it out of the plane's other side.
pub fn contour(
  rule : Rule,
  plane : @values.Plane,
  segs : Array[@values.Seg2],
  distance~ : Double,
  radius? : Double,
  orientation~ : Orientation = Side1,
  symmetric~ : Bool = false,
  flip~ : Bool = false,
  reverse~ : Bool = false,
  feature~ : String,
  keys~ : Array[String],
) -> Made raise SheetError {
  guard distance > 0.0 && distance.is_finite() else {
    raise Refused("the contour flange distance must be positive")
  }
  if radius is Some(r) {
    guard r >= 0.0 && r < 1.0e4 else {
      raise Refused("the contour flange bend radius must be non-negative")
    }
    guard r > 0.0 else { raise Refused(KNIFE_EDGE) }
  }
  let rule = { ..rule, bend_radius: radius.unwrap_or(rule.bend_radius), }
  rule.check()
  let t = rule.thickness
  guard plane.origin.is_finite() else { raise Broken("a plane nowhere") }
  let (plane, flip) = if reverse {
    (({ ..plane, y: -plane.y, } : @values.Plane), !flip)
  } else {
    (plane, flip)
  }
  // the profile's corners
  let points = []
  for s in segs {
    match s {
      Line(a~, b~) => {
        let (a, b) = if reverse {
          (v2(a.x, -a.y), v2(b.x, -b.y))
        } else {
          (a, b)
        }
        guard a.x.is_finite() &&
          a.y.is_finite() &&
          b.x.is_finite() &&
          b.y.is_finite() else {
          raise Broken("a profile nowhere")
        }
        guard a.dist2(b) > 1.0e-12 else {
          raise Refused("a zero-length line in the contour")
        }
        match points.last() {
          None => points.push(a)
          Some(p) =>
            if p.dist2(a) > 1.0e-5 {
              raise Broken("a contour's lines don't follow each other")
            }
        }
        points.push(b)
      }
      _ => raise NotCovered("a contour flange with a curve in its profile")
    }
  }
  let n = points.length() - 1
  guard n >= 1 && at(points, 0).dist2(at(points, n)) > 1.0e-5 else {
    raise Refused("a contour flange needs an open profile")
  }
  for i in 0..<n {
    for j in (i + 2)..<n {
      let (a, b) = (at(points, i), at(points, i + 1))
      let (c, d) = (at(points, j), at(points, j + 1))
      let one : @values.Seg2 = Line(a~, b~)
      let two : @values.Seg2 = Line(a=c, b=d)
      if !meetings(one, two).is_empty() {
        raise Refused("a contour flange's profile crosses itself")
      }
    }
  }
  // the sheet's surface, `depth` before the profile
  let depth = match orientation {
    Side1 => 0.0
    Center => t / 2.0
    Side2 => t
  }
  let points = shifted(points, if flip { -depth } else { depth })
  let normal = plane.normal()
  let (back, width) = if symmetric {
    (normal.scale(-distance), distance * 2.0)
  } else {
    (v3(0.0, 0.0, 0.0), distance)
  }
  let origin = plane.origin + back
  let world = (d : @values.Vec2) => plane.x.scale(d.x) + plane.y.scale(d.y)
  let panels = []
  let joints = []
  for i in 0..<n {
    let (a, b) = (at(points, i), at(points, i + 1))
    let len = a.dist2(b)
    guard keys.get(i) is Some(key) else {
      raise Broken("a contour's line without a name")
    }
    panels.push(
      (
        {
          name: (feature + ":", ":" + key),
          region: polygon([
            v2(0.0, 0.0),
            v2(len, 0.0),
            v2(len, width),
            v2(0.0, width),
          ]),
          made: Lined,
          placed: true,
        } : Panel),
    )
    if i + 1 < n {
      let da = way2(a, b)
      let db = way2(b, at(points, i + 2))
      let angle = @det.atan2(da.cross2(db).abs(), da.dot2(db))
      guard angle > SMOOTH else {
        raise NotCovered("a contour flange with two lines in one")
      }
      guard angle < PI - 1.0e-6 else {
        raise Refused("a contour flange turns back on itself")
      }
      // the material is on the right of the profile, or flipped on its left
      let toward = db.dot2(da.left()) * (if flip { 1.0 } else { -1.0 }) > 0.0
      joints.push(
        (
          {
            a: { panel: i, origin: v2(len, 0.0), dir: v2(0.0, 1.0), },
            b: { panel: i + 1, origin: v2(0.0, 0.0), dir: v2(0.0, 1.0), },
            kind: Bent({
              angle,
              radius: rule.bend_radius,
              toward,
              datum: Sharp,
              length: width,
              near: (0.0, width),
              far: (0.0, width),
              relief: (Bare, Bare),
              k_factor: None,
              keeps: [],
            }),
          } : Joint),
      )
    }
  }
  let d = unit_of(world(way2(at(points, 0), at(points, 1))))
  let start = origin + world(at(points, 0))
  let place : @geom.Rigid3 = if flip {
    let y = -normal
    { x: d, y, z: d.cross(y), shift: start + normal.scale(width), }
  } else {
    { x: d, y: normal, z: d.cross(normal), shift: start, }
  }
  let sheet : Sheet = {
    rule,
    place,
    panels,
    joints,
    corners: [],
    cuts: [],
    holes: [],
    kept_ends: [],
    corner_reliefs: [],
    bend_reliefs: [],
    loose: [],
    laid: 0,
    flat_place: None,
    roots: [],
    beads: [],
    perforations: [],
    unfolded: false,
    crossed: false,
    known: [],
  }
  // laid out from the panel with the most material, of like ones the lowest
  let mut laid = 0
  let places = sheet.places()
  let lower = (a : @values.Vec3, b : @values.Vec3) => {
    if a.x != b.x {
      a.x < b.x
    } else if a.y != b.y {
      a.y < b.y
    } else {
      a.z < b.z
    }
  }
  for i, p in sheet.panels {
    let (now, best) = (p.region.area(), at(sheet.panels, laid).region.area())
    if now > best ||
      (now == best && lower(at(places, i).shift, at(places, laid).shift)) {
      laid = i
    }
  }
  { ..sheet, laid, }.built(feature, [])
}

///|
/// An open run of lines moved `by` to its left, its corners where the moved lines meet.
fn shifted(
  points : Array[@values.Vec2],
  by : Double,
) -> Array[@values.Vec2] raise SheetError {
  if by == 0.0 {
    return points
  }
  let n = points.length() - 1
  let ways = []
  for i in 0..<n {
    ways.push(way2(at(points, i), at(points, i + 1)))
  }
  let out = [at(points, 0) + at(ways, 0).left().scale(by)]
  for i in 1..<n {
    let (d, e) = (at(ways, i - 1), at(ways, i))
    let p = at(points, i)
    guard cross_lines(p + d.left().scale(by), d, p + e.left().scale(by), e)
      is Some(q) else {
      raise NotCovered("a contour flange with two lines in one")
    }
    out.push(q)
  }
  out.push(at(points, n) + at(ways, n - 1).left().scale(by))
  for i in 0..<n {
    guard (at(out, i + 1) - at(out, i)).dot2(at(ways, i)) > 1.0e-9 else {
      raise Refused("a contour line is shorter than its shifted corners")
    }
  }
  out
}
