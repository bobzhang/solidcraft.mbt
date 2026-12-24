// `crates/sketch/src/profiles.rs`: the groups of curves that are searched on their own
// (`islands`), and which curves are searched at all.
//
// Not ported: the cache of islands by a fingerprint of their geometry (`fingerprint`,
// `hash_seg`, `island_cache`). It changes no result.

///|
/// Box pairs looked at when splitting into islands before giving up and searching the
/// sketch as one island (many long curves lying across each other).
const ISLAND_PAIR_BUDGET : Int64 = 4_000_000L

///|
/// The most boxes one piece of a curve takes, for `parts_for`.
const MAX_PARTS : Int32 = 16

///|
/// Exact single-span control-spline data, independent of direction and point ids:
/// `None` for every other curve. Multi-span conversion can round differently on
/// reversal, so those are kept unchanged, and duplicates are never inferred from
/// sampled chords.
fn bezier_definition(
  sk : @sketch.Sketch,
  kind : @sketch.CurveKind,
) -> (Int32, Array[(UInt64, UInt64)])? {
  guard kind
    is Spline(
      pts~,
      control=true,
      degree~,
      periodic=false,
      nurbs=None,
      handles=[],
    ) &&
    degree >= 1 &&
    degree <= @values.MAX_BEZIER_DEGREE &&
    pts.length() == degree + 1 else {
    return None
  }
  let bits = (v : Double) => {
    if v == 0.0 {
      0UL
    } else {
      v.reinterpret_as_uint64()
    }
  }
  let points = []
  for i in pts {
    guard sk.point(i) is Some(p) && p.is_finite() else { return None }
    points.push((bits(p.x), bits(p.y)))
  }
  let n = points.length()
  for i in 0..<n {
    let c = points[n - 1 - i].compare(points[i])
    if c < 0 {
      points.rev_in_place()
    }
    if c != 0 {
      break
    }
  }
  Some((degree, points))
}

///|
/// The curves profile finding searches, in sketch order.
fn searched_curves(sk : @sketch.Sketch, d : Drawing) -> Array[Int32] {
  // Repeated SVG outlines contribute one graph boundary. Keep the first curve's identity,
  // and retain all source curves in the sketch so editing a duplicate can separate it
  // again.
  let definitions : @hashset.HashSet[(Int32, Array[(UInt64, UInt64)])] = @hashset.HashSet([],
  )
  let out = []
  for i, c in d.curves {
    if !c.drawn {
      continue
    }
    if sk.curves.get(i) is Some(cu) &&
      bezier_definition(sk, cu.kind) is Some(key) {
      if definitions.contains(key) {
        continue
      }
      definitions.insert(key)
    }
    out.push(i)
  }
  out
}

///|
fn finite_box(b : @geom.Aabb2) -> Bool {
  b.min.is_finite() && b.max.is_finite()
}

///|
/// The longer side of a box.
fn extent(b : @geom.Aabb2) -> Double {
  (b.max.x - b.min.x).fmax(b.max.y - b.min.y)
}

///|
/// Groups of profile curves (each in sketch order, groups by their first curve) that can
/// be searched separately: the boxes of their pieces, enlarged by `ISLAND_MARGIN`, touch
/// no box of another group. Every box holds everything the search derives from its curve
/// (the end points, and the sampled points of free-form segments, which lie in their
/// control polygon).
fn islands(d : Drawing, curves : Array[Int32]) -> Array[Array[Int32]] {
  // A long piece is cut into a few boxes so that it does not cover every curve it spans; a
  // drawing of thousands of short segments (an imported outline) is one box each, not
  // sixteen. The pieces are a 64th of the drawing's extent, which is all the sweep needs to
  // tell apart pieces that do not touch. That extent is the union of one box per piece, and
  // a piece no longer than a 64th of it keeps that box: the curves whose pieces need cutting
  // are the few long ones, so no piece is sampled twice for nothing.
  let mut all = @geom.aabb2_empty
  let one = []
  for ci in curves {
    let boxes = piece_boxes(d, ci, @double.infinity)
    for b in boxes {
      if !finite_box(b) {
        return [curves]
      }
      all = all.union(b)
    }
    one.push(boxes)
  }
  let cell = extent(all).fmax(1.0e-9) / 64.0
  let boxes = []
  for k, ci in curves {
    let short = one[k].all(b => extent(b) <= cell)
    for b in (if short { one[k] } else { piece_boxes(d, ci, cell) }) {
      if !finite_box(b) {
        return [curves]
      }
      boxes.push((k, b.inflated(ISLAND_MARGIN)))
    }
  }
  // Sweep along x: a box meets only boxes still open when it starts.
  stable_sort(boxes, (a, b) => total_cmp(a.1.min.x, b.1.min.x))
  let parent = Array::makei(curves.length(), i => i)
  let open = []
  let mut pairs = 0L
  for entry in boxes {
    let (k, b) = entry
    open.retain((o : (Int32, @geom.Aabb2)) => o.1.max.x >= b.min.x)
    pairs += open.length().to_int64()
    if pairs > ISLAND_PAIR_BUDGET {
      return [curves]
    }
    for o in open {
      if o.1.meets(b) {
        @union_find.union(parent, k, o.0)
      }
    }
    open.push(entry)
  }
  let group_of : Map[Int32, Array[Int32]] = Map([])
  let groups = []
  for k, ci in curves {
    let root = @union_find.find(parent, k)
    match group_of.get(root) {
      Some(group) => group.push(ci)
      None => {
        let group = [ci]
        group_of[root] = group
        groups.push(group)
      }
    }
  }
  groups
}

///|
/// Boxes covering a profile curve: its end points, and each of its pieces (lines and arcs in
/// a few parts, so a long diagonal line or a large circle around other curves does not cover
/// them).
fn piece_boxes(d : Drawing, ci : Int32, cell : Double) -> Array[@geom.Aabb2] {
  guard d.curves.get(ci) is Some(c) else { return [] }
  let out : Array[@geom.Aabb2] = []
  if c.kind.ends() is Some((a, b)) {
    for i in [a, b] {
      if d.point(i) is Some(p) {
        out.push({ min: p, max: p, })
      }
    }
  }
  let segs = match d.exact_segs(ci) {
    Some(ex) => ex
    None => d.segs(ci)
  }
  for s in segs {
    seg_boxes(s, cell, out)
  }
  out
}

///|
/// How many boxes a piece of the given length takes, at most `MAX_PARTS`: one when it is no
/// longer than `cell` (an infinite cell: one for every piece).
fn parts_for(len : Double, cell : Double) -> Int32 {
  if !(is_finite(len) && is_finite(cell) && cell > 0.0) || len <= cell {
    return 1
  }
  let n = (len / cell).ceil()
  if n >= MAX_PARTS.to_double() {
    MAX_PARTS
  } else if n >= 1.0 {
    n.to_int()
  } else {
    1
  }
}

///|
fn hull(points : ArrayView[@values.Vec2]) -> @geom.Aabb2 {
  @geom.Aabb2::from_iter(points.iter())
}

///|
/// Boxes covering a segment and everything the search samples from it.
fn seg_boxes(s : @values.Seg2, cell : Double, out : Array[@geom.Aabb2]) -> Unit {
  match s {
    Line(a~, b~) => {
      // Only a line is cut: a curve's length is a numerical integral, and its box is one hull
      // (below) or an arc's own count, so asking for it here would be wasted.
      let parts = parts_for(s.length(), cell)
      let n = parts.to_double()
      for k in 0..<parts {
        let t0 = k.to_double() / n
        let t1 = (k + 1).to_double() / n
        out.push(hull([a + (b - a).scale(t0), a + (b - a).scale(t1)]))
      }
    }
    Arc(center~, radius~, start~, sweep~) => {
      // Each part lies within its chord's box grown by its sagitta.
      let r = radius.abs()
      let n = parts_for(r * sweep.abs(), cell)
      let step = sweep / n.to_double()
      let sag = r * (1.0 - @det.cos(step.abs() * 0.5)) + r * 1.0e-12
      let at = (t : Double) => {
        center + @values.vec2(@det.cos(t), @det.sin(t)).scale(r)
      }
      for k in 0..<n {
        let t0 = start + step * k.to_double()
        let t1 = start + step * (k + 1).to_double()
        out.push(hull([at(t0), at(t1)]).inflated(sag))
      }
    }
    Cubic(p0~, p1~, p2~, p3~) => out.push(hull([p0, p1, p2, p3]))
    Conic(a~, apex~, b~, w~) if is_finite(w) && w > 0.0 =>
      out.push(hull([a, apex, b]))
    Bezier(p) if p.length() >= 2 && p.length() <= @values.MAX_BEZIER_CTRL =>
      out.push(hull(p))
    // Anything else: the very points the search samples.
    _ => out.push(hull(s.polyline(1.0e-3)))
  }
}
