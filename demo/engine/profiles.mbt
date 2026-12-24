// Which regions of a sketch a step takes, as SolidCraft keeps a pick of them: by the curves
// round each region and the side of each it lies on, which stay when the sketch changes. Ported
// from `capture_profile_selection` and `picked_sides` of `crates/doc/src/profile_refs.rs` and
// `drawn_profile_regions` of `crates/engine/src/cmd/features.rs`; `curve_sides` as in build/.

///|
const MAX_SIDED_PROFILES : Int32 = 1024

///|
const MAX_SIDED_LOOP_CURVES : Int32 = 512

///|
const MAX_SIDED_CURVES : Int32 = 65536

///|
/// The `profiles` of a step: the regions clicked, or `default` when none was.
fn regions_taken(
  s : Session,
  sketch : @design.SavedSketch,
  given : Map[String, Json],
  default : String,
) -> Json raise Unfit {
  guard given.get("points") is Some(Array([_, ..] as points)) else {
    return { "type": Json::string(default) }
  }
  let index = s.model.design.sketches.search_by(k => k.id == sketch.id)
  let drawn = s.model.design.sketch(index.unwrap_or(0)).sketch catch {
      e => raise Unfit(reason(e))
    }
  let profiles = @regions.find_profiles(drawn)
  let picked = []
  for p in points {
    guard p is Array([Number(x, ..), Number(y, ..)]) &&
      @regions.profile_at_point(profiles, { x, y, }) is Some(i) else {
      raise Unfit("A picked region is no longer there. Pick it again.")
    }
    if !picked.contains(i) {
      picked.push(i)
    }
  }
  picked.sort()
  kept_by_curves(drawn, profiles, picked).unwrap_or({
    "type": "points",
    "points": Json::array(points),
  })
}

///|
fn texts(ids : Array[String]) -> Json {
  Json::array(ids.map(id => Json::string(id)))
}

///|
/// The same curves, whatever their order.
fn same_curves(a : Array[String], b : Array[String]) -> Bool {
  a.length() == b.length() &&
  ({
    let (a, b) = (a.copy(), b.copy())
    a.sort()
    b.sort()
    a == b
  })
}

///|
/// The pick by curves; `None` where the regions hold text, projected outlines or offsets, which
/// have ways of their own: a point in each region finds those.
fn kept_by_curves(
  drawn : @sketch.Sketch,
  profiles : Array[@regions.Profile],
  picked : Array[Int32],
) -> Json? {
  guard drawn.links.is_empty() &&
    drawn.offsets.is_empty() &&
    drawn.freeform_offsets.is_empty() &&
    drawn.freeform_chain_offsets.is_empty() &&
    picked.length() <= MAX_SIDED_PROFILES else {
    return None
  }
  let own = picked.map(i => profiles[i])
  let repeats = (ids : Array[String]) => {
    @regions.distinct_curves(ids).length() != ids.length()
  }
  if own.any(p => repeats(p.outer_curves) || p.hole_curves.any(repeats)) {
    // A free curve bounds it in several spans: the curves are named whole.
    let whole = own.filter_map(p => p.whole_curve_boundaries())
    guard whole.length() == own.length() &&
      whole.all(w => {
        profiles.filter(p => p.whole_curve_boundaries() == Some(w)).length() ==
        1
      }) else {
      return None
    }
    return Some({
      "type": "whole_boundaries",
      "profiles": Json::array(
        whole.map(w => {
          "outer": texts(w.0),
          "holes": Json::array(w.1.map(texts)),
        }),
      ),
    })
  }
  guard own.all(p => !p.outer_curves.is_empty()) else { return None }
  let sided = own.map(p => curve_sides(drawn, p))
  let mut count = 0
  for one in sided {
    count += one.map_or(0, one => one.length())
  }
  let lines = (one : Map[String, String]) => {
    let ids = one.keys().to_array()
    ids.sort()
    Json::array(
      ids.map(id => {
        "curve": Json::string(id),
        "side": Json::string(one.get(id).unwrap_or("")),
      }),
    )
  }
  if own.any(p => {
      profiles.filter(o => same_curves(o.outer_curves, p.outer_curves)).length() !=
      1
    }) {
    // Curves that bound two regions: the sides tell them apart.
    guard count <= MAX_SIDED_CURVES &&
      sided.all(one => {
        one is Some(one) &&
        profiles.filter(p => curve_sides(drawn, p) == Some(one)).length() == 1
      }) else {
      return None
    }
    return Some({
      "type": "sided_curves",
      "loops": Json::array(sided.map(one => lines(one.unwrap_or(Map([]))))),
    })
  }
  let out : Map[String, Json] = Map([
    ("type", Json::string("curves")),
    ("loops", Json::array(own.map(p => texts(p.outer_curves)))),
  ])
  // Sides that name other curves than the outline does are left out.
  let sides = own.mapi((k, p) => {
    match sided[k] {
      Some(one) if same_curves(
          one.keys().to_array(),
          @regions.distinct_curves(p.outer_curves),
        ) => lines(one)
      _ => []
    }
  })
  if count <= MAX_SIDED_CURVES && sides.any(one => one is Array([_, ..])) {
    out["sides"] = Json::array(sides)
  }
  Some(Json::object(out))
}

///|
/// How far, relative to its size, a piece of a loop may lie from a curve and still be a
/// piece of it.
const SIDE_TOL : Double = 1.0e-9

///|
/// Whether the left of the piece `a`–`b` is the left of the line `p`–`q` it lies on;
/// `None` when it lies elsewhere.
fn left_side_along_line(
  a : @values.Vec2,
  b : @values.Vec2,
  p : @values.Vec2,
  q : @values.Vec2,
  tol : Double,
) -> Bool? {
  let u = q - p
  let len = u.len()
  let size = 1.0 + len + p.len()
  if !(@values.is_finite(tol) &&
    tol >= 0.0 &&
    @values.is_finite(len) &&
    @values.is_finite(size) &&
    len > tol * (1.0 + len)) {
    return None
  }
  let off = (x : @values.Vec2) => {
    let d = x - p
    (d.x * u.y - d.y * u.x).abs()
  }
  if !(off(a) <= tol * size * len && off(b) <= tol * size * len) {
    return None
  }
  let along = (b - a).dot(u)
  if along > 0.0 {
    Some(true)
  } else if along < 0.0 {
    Some(false)
  } else {
    None
  }
}

///|
/// Whether the left of an arc lies inside the circle about `c` it lies on; `None` when it
/// lies elsewhere.
fn left_side_inside_circle(
  centre : @values.Vec2,
  radius : Double,
  sweep : Double,
  c : @values.Vec2,
  r : Double,
  tol : Double,
) -> Bool? {
  let size = 1.0 + r.abs() + c.len()
  if !(@values.is_finite(tol) &&
    tol >= 0.0 &&
    @values.is_finite(size) &&
    @values.is_finite(sweep) &&
    sweep != 0.0) {
    return None
  }
  if centre.dist(c) <= tol * size &&
    (radius.abs() - r.abs()).abs() <= tol * size {
    Some(sweep > 0.0)
  } else {
    None
  }
}

///|
/// The side of each curve of a profile's outer loop that the profile lies on, by the
/// curves' ids; `None` when a curve is free-form, or a piece lies on none or several.
fn curve_sides(
  sketch : @sketch.Sketch,
  profile : @regions.Profile,
) -> Map[String, String]? {
  let ids = @regions.distinct_curves(profile.outer_curves)
  let segs = profile.region.outer.segs
  if ids.is_empty() ||
    ids.length() > MAX_SIDED_LOOP_CURVES ||
    segs.length() > 4096 {
    return None
  }
  // Each curve as a line through two points, or a circle.
  let carriers : Array[(String, @values.Vec2, @values.Vec2, Double?)] = []
  for id in ids {
    guard sketch.curve_index(id) is Some(i) &&
      sketch.curves.get(i) is Some(curve) else {
      return None
    }
    match curve.kind {
      Line(a~, b~) => {
        guard (sketch.point(a), sketch.point(b)) is (Some(a), Some(b)) else {
          return None
        }
        carriers.push((id, a, b, None))
      }
      Circle(c~, r~) => {
        guard sketch.point(c) is Some(c) else { return None }
        carriers.push((id, c, c, Some(r)))
      }
      Arc(c~, a~, ..) => {
        guard (sketch.point(c), sketch.point(a)) is (Some(c), Some(a)) else {
          return None
        }
        carriers.push((id, c, c, Some(c.dist(a))))
      }
      _ => return None
    }
  }
  let sides : Map[String, String] = Map([])
  for seg in segs {
    let mut on = None
    for carrier in carriers {
      let (id, p, q, radius) = carrier
      let side = match (seg, radius) {
        (Line(a~, b~), None) =>
          match left_side_along_line(a, b, p, q, SIDE_TOL) {
            Some(true) => "left"
            Some(false) => "right"
            None => continue
          }
        (Arc(center~, radius~, sweep~, ..), Some(r)) =>
          match left_side_inside_circle(center, radius, sweep, p, r, SIDE_TOL) {
            Some(true) => "inside"
            Some(false) => "outside"
            None => continue
          }
        _ => continue
      }
      if on is Some(_) {
        return None
      }
      on = Some((id, side))
    }
    guard on is Some((id, side)) else { return None }
    match sides.get(id) {
      None => sides[id] = side
      Some(was) => if was != side { sides[id] = "both" }
    }
  }
  if sides.length() == ids.length() {
    Some(sides)
  } else {
    None
  }
}
