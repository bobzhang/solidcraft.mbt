// Mirroring curves about a line, from `mirror` and `copy_through` in
// `crates/engine/src/cmd/sketch_modify.rs`.

///|
/// What a mirror made: a copy for each curve, in order, and the constraints that hold them to
/// their sources.
pub struct Mirrored {
  curves : Array[String]
  constraints : Array[String]
}

///|
/// The curves and points of the sketch that ids name.
fn entities(
  sk : @sketch.Sketch,
  ids : Array[String],
) -> (Array[Int32], Array[Int32]) raise Refused {
  if ids.is_empty() {
    raise Refused("`entities` must list sketch curves or points")
  }
  let (cs, ps) = ([], [])
  for id in ids {
    if sk.curve_index(id) is Some(c) {
      cs.push(c)
    } else if sk.resolve_point(id) is Some(p) {
      ps.push(p)
    } else {
      raise Refused("unknown sketch entity `\{id}`")
    }
  }
  (cs, ps)
}

///|
/// A fresh id with this prefix, taken by none of the curves and not by `more`.
fn fresh_id(
  taken : Set[String],
  prefix : String,
  counts : Map[String, Int32],
) -> String {
  let mut n = counts.get(prefix).unwrap_or(1)
  while taken.contains("\{prefix}\{n}") {
    n += 1
  }
  counts[prefix] = n + 1
  let id = "\{prefix}\{n}"
  taken.insert(id)
  id
}

///|
/// Copy curves and points through `f`, which is a reflection with `flip`: then arcs turn over.
/// Points that `keep` says yes to are shared. The new curves, one for each of `cs`, then those of the guides of splines
/// among them; and each point with its copy.
fn copy_through(
  sk : @sketch.Sketch,
  cs : Array[Int32],
  ps : Array[Int32],
  f : (@values.Vec2) -> @values.Vec2,
  keep : (@values.Vec2) -> Bool,
  flip~ : Bool = true,
) -> (Array[Int32], Array[(Int32, Int32)]) raise Refused {
  let splines = Set([])
  for c in cs {
    if sk.curves.get(c) is Some({ kind: Spline(..), id, .. }) {
      splines.insert(id)
    }
  }
  let sources = cs.copy()
  for i, c in sk.curves {
    if c.spline_guide_owner() is Some(parent) &&
      splines.contains(parent) &&
      !sources.contains(i) {
      sources.push(i)
    }
  }
  if sk.curves.length() + sources.length() > @sketch.max_curves() {
    raise Refused(words(TooLarge))
  }
  let copies : Map[Int32, Int32] = Map([])
  let map = []
  let copy = (q : Int32) => {
    if !copies.contains(q) {
      let pos = at_point(sk, q)
      let n = if keep(pos) { q } else { new_point(sk, f(pos)) }
      copies[q] = n
      map.push((q, n))
    }
  }
  for c in sources {
    for q in sk.curves[c].kind.point_ids() {
      copy(q)
    }
  }
  for q in ps {
    copy(q)
  }
  let taken = Set(sk.curves.map(c => c.id))
  let counts = Map([])
  let named = Map([])
  let clones = []
  for c in sources {
    let curve = sk.curves[c]
    let kind = curve.kind.map_points(q => copies.get(q).unwrap_or(q))
    let (kind, prefix) = match kind {
      Ellipse(..) => (kind, "e")
      Spline(..) => (kind, "s")
      Conic(..) => (kind, "n")
      Line(..) =>
        (kind, if curve.spline_guide_owner() is Some(_) { "h" } else { "l" })
      Circle(..) => (kind, "c")
      Arc(c~, a~, b~) =>
        (if flip { Arc(c~, a=b, b=a) } else { Arc(c~, a~, b~) }, "a")
    }
    let id = fresh_id(taken, prefix, counts)
    named[curve.id] = id
    clones.push({
      ..curve,
      id,
      kind,
      reversed: curve.reversed != flip,
      link: None,
      centerline: false,
      fixed: false,
      infinite: curve.infinite && kind is Line(..),
      cut_from: None,
    })
  }
  let first = sk.curves.length()
  for clone in clones {
    let owner = (id : String?) => id.bind(id => named.get(id))
    clone.spline_handle_of = owner(clone.spline_handle_of)
    clone.spline_control_polygon_of = owner(clone.spline_control_polygon_of)
    sk.curves.push(clone)
  }
  (Array::makei(clones.length(), i => first + i), map)
}

///|
/// Mirror curves and points, by id, about the straight curve `line`. Every copied point is held
/// symmetric to its source; a point on the line is shared, and held on it; a circle's radius and
/// an ellipse's minor radius are held equal.
pub fn mirror(
  sk : @sketch.Sketch,
  ids : Array[String],
  line : String,
) -> Mirrored raise Refused {
  let (cs, ps) = entities(sk, ids)
  guard sk.curve_index(line) is Some(l) &&
    @sketch.shape_of(sk, l) is Some(Line(a~, b~)) else {
    raise Refused(
      "the mirror must be a straight curve of this sketch or an origin axis in its plane",
    )
  }
  guard (b - a).normalized() is Some(u) else {
    raise Refused("degenerate mirror line")
  }
  let reflect = (q : @values.Vec2) => {
    let foot = a + u.scale((q - a).dot(u))
    foot.scale(2.0) - q
  }
  let on_line = (q : @values.Vec2) => u.cross(q - a).abs() < TOL * 10.0
  // Each curve once: each copy is tied to its source by position below.
  let list = []
  for c in cs {
    if c != l && !list.contains(c) {
      list.push(c)
    }
  }
  let (made, map) = copy_through(sk, list, ps, reflect, on_line)
  let constraints = []
  let ends = sk.curves[l].kind.point_ids()
  for x in map {
    let (o, n) = x
    if o != n {
      constraints.push(add_c(sk, Symmetric(p=o, q=n, l~)))
    } else if !ends.contains(o) {
      // A shared end must stay on the mirror line as the source changes.
      constraints.push(add_c(sk, PointOnCurve(p=o, c=l)))
    }
  }
  for i, c in list {
    if kind_of(sk, c) is Some(Circle(..) | Ellipse(..)) {
      constraints.push(add_c(sk, Equal(a=c, b=made[i])))
    }
  }
  { curves: ids_of(sk, made[:list.length()].to_owned()), constraints, }
}
