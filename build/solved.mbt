// A sketch as the features after it read it. Ported from `SolvedSketch` and
// `eval_sketch` of `crates/doc/src/eval.rs`; `loose_ends` of `crates/sketch/src/ends.rs`.

///|
/// What a link of a sketch says of where it comes from.
priv struct LinkInfo {
  id : String
  kind : String
  /// The kind of its source: `face`, `body`, `edge`…
  source : String
  lost : Bool
  profile_boundary : Array[String]
}

///|
/// A sketch, solved, with the profiles it has.
priv struct Solved {
  name : String
  plane : @values.Plane
  /// As the design has it, before it was solved for this.
  given : @sketch.Sketch
  sketch : @sketch.Sketch
  /// What was wrong when it was solved.
  trouble : String?
  links : Array[LinkInfo]
  profiles : Array[@regions.Profile]
  /// The search for profiles stopped at its limit.
  incomplete : Bool
  curves : SketchCurves
  /// Different for every one worked out.
  revision : Int32
}

///|
fn links_in(sketch : Json?) -> Array[LinkInfo] {
  guard sketch is Some(Object(sketch)) else { return [] }
  let out = []
  for item in list_in(sketch, "links") {
    guard item is Object(link) && link.get("id") is Some(String(id)) else {
      continue
    }
    out.push({
      id,
      kind: match link.get("kind") {
        Some(String(kind)) => kind
        _ => ""
      },
      source: match link.get("source") {
        Some(Object({ "type": String(source), .. })) => source
        _ => ""
      },
      lost: is_on(link, "lost"),
      profile_boundary: match link.get("profile_boundary") {
        Some(ids) => texts(ids).unwrap_or([])
        None => []
      },
    })
  }
  out
}

///|
fn Solved::new(
  name : String,
  plane : @values.Plane,
  given : @sketch.Sketch,
  trouble : String?,
  links : Array[LinkInfo],
) -> Solved {
  let (sketch, trouble) = if trouble is Some(_) {
    (given, trouble)
  } else {
    @design.settled(given)
  }
  let search = @regions.find_profiles_checked(sketch)
  revisions.val += 1
  {
    revision: revisions.val,
    name,
    plane,
    given,
    sketch,
    trouble,
    links,
    profiles: search.profiles,
    incomplete: search.incomplete,
    curves: SketchCurves::new(sketch),
  }
}

///|
/// The same sketch seen from another component.
fn Solved::placed(self : Solved, placement : Placement) -> Solved raise Failure {
  guard placement.plane(self.plane) is Some(plane) else {
    raise Invalid("profile sketch frame is invalid")
  }
  { ..self, plane, }
}

///|
fn Solved::link(self : Solved, id : String) -> LinkInfo? {
  for link in self.links {
    if link.id == id {
      return Some(link)
    }
  }
  None
}

///|
fn Solved::curve(self : Solved, id : String) -> @sketch.Curve? {
  match self.sketch.curve_index(id) {
    Some(i) => self.sketch.curves.get(i)
    None => None
  }
}

///|
/// Whether curve `id` is there and neither construction nor a centreline.
fn Solved::is_drawn(self : Solved, id : String) -> Bool {
  self.curve(id) is Some(c) && !c.construction && !c.centerline
}

///|
/// How close an end has to be to another curve to touch it.
const END_TOL : Double = 1.0e-5

///|
/// Ends looked at, at most.
const MAX_ENDS : Int32 = 100000

///|
/// Curves profiles are made of.
fn profile_curve(sketch : @sketch.Sketch, i : Int32) -> Bool {
  sketch.curves.get(i) is Some(c) &&
  !(c.construction || c.centerline || c.infinite)
}

///|
/// The pieces of curve `i` that ends are held to.
fn drawn_pieces(sketch : @sketch.Sketch, i : Int32) -> Array[@values.Seg2] {
  match @sketch.line_or_arc_seg(sketch, i) {
    Some(seg) => [seg]
    None => sketch.exact_pieces(i)
  }
}

///|
/// The ends of drawn curves that touch no other curve, as point numbers in order: the
/// `open` list of `loose_ends`, which is all the refusal of a sketch without profiles
/// reads. A point held on a curve just past its end, where the profile search still
/// makes one corner of the two (`joined_end_corners`), counts as open here.
fn open_ends(sketch : @sketch.Sketch) -> Array[Int32] {
  let n = sketch.points.length()
  let group = Array::makei(n, i => i)
  for c in sketch.constraints {
    if c.kind is Coincident(p~, q~) {
      @union_find.union(group, p, q)
    }
  }
  let ends_at = Array::make(n, 0)
  let held = Array::make(n, false)
  let ends = []
  for i, c in sketch.curves {
    if !profile_curve(sketch, i) {
      continue
    }
    guard c.kind.ends() is Some((a, b)) else { continue }
    for p in [a, b] {
      let g = @union_find.find(group, p)
      if ends_at.get(g) is Some(k) {
        ends_at[g] = k + 1
      }
    }
    let degenerate = c.kind is Line(..) &&
      sketch.point(a) is Some(pa) &&
      sketch.point(b) is Some(pb) &&
      pa.dist(pb) <= END_TOL
    if c.link is None && !degenerate {
      ends.push((a, i))
      if b != a {
        ends.push((b, i))
      }
    }
  }
  if ends.length() > MAX_ENDS {
    return []
  }
  for c in sketch.constraints {
    let (p, target) = match c.kind {
      PointOnCurve(p~, c~) | PointAlong(p~, c~, ..) => (p, c)
      Midpoint(p~, l~) => (p, l)
      _ => continue
    }
    if !profile_curve(sketch, target) {
      continue
    }
    let g = @union_find.find(group, p)
    if ends_at.get(g) is Some(1) &&
      sketch.point(p) is Some(at) &&
      at.is_finite() &&
      drawn_pieces(sketch, target).any(s => s.distance_to(at) <= END_TOL) {
      held[g] = true
    }
  }
  let free = []
  for end in ends {
    let (p, i) = end
    let g = @union_find.find(group, p)
    if ends_at.get(g).unwrap_or(0) >= 2 || held.get(g).unwrap_or(false) {
      continue
    }
    if sketch.point(p) is Some(at) && at.is_finite() {
      free.push((p, i, at))
    }
  }
  let touches = Array::make(free.length(), false)
  for i, c in sketch.curves {
    if free.is_empty() || !profile_curve(sketch, i) {
      continue
    }
    let curve_ends = c.kind.ends()
    let pieces = drawn_pieces(sketch, i)
    for k, end in free {
      if touches[k] {
        continue
      }
      let (p, own, at) = end
      let at_end = curve_ends is Some((a, b)) &&
        [a, b].any(q => {
          q != p && sketch.point(q) is Some(v) && v.dist(at) <= END_TOL
        })
      if at_end || (i != own && pieces.any(s => s.distance_to(at) <= END_TOL)) {
        touches[k] = true
      }
    }
  }
  let open = []
  for k, end in free {
    if !touches[k] && !open.contains(end.0) {
      open.push(end.0)
    }
  }
  open.sort()
  open
}

///|
/// The refusal of a sketch without a closed profile, which says where it is open.
fn no_closed_profiles(ss : Solved) -> Failure {
  // A coordinate a hair below zero reads 0, not -0.
  let coordinate = (v : Double) => {
    if v.abs() < 5.0e-7 {
      "0"
    } else {
      show_mm(v)
    }
  }
  let open = open_ends(ss.sketch)
  let named = []
  for p in open {
    if named.length() < 4 && ss.sketch.point(p) is Some(v) {
      named.push("(\{coordinate(v.x)}, \{coordinate(v.y)})")
    }
  }
  let count = open.length()
  let at = match named {
    [] => ""
    [one] => one
    [.. first, last] if count <= named.length() =>
      "\{first.to_owned().join(", ")} and \{last}"
    all => "\{all.join(", ")} and \{count - all.length()} more"
  }
  let where_open = if named.is_empty() {
    ""
  } else if count == 1 {
    ": an end of its curves touches no other curve, at \{at} in the sketch (after sketch.edit, sketch.loose_ends lists the open ends)"
  } else {
    ": \{count} ends of its curves touch no other curve, at \{at} in the sketch (after sketch.edit, sketch.loose_ends lists them and sketch.constraint.coincident joins two ends)"
  }
  Invalid("\{ss.name} has no closed profiles\{where_open}")
}
