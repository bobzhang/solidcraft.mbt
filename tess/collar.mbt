// `solidcore-tess/src/mesher/collar.rs`: the cuts that make every patch of a trimmed face
// four-sided. Each hole gets a square around it in (u, v) (sides on iso-lines, halfway to the
// nearest other feature), joined to the hole at the hole's four 45° points: the ring between
// hole and square is four collar patches (a quarter of the hole's edge, a straight cut, a side
// of the square, a straight cut), the O-grid round a hole. The motorcycle graph then runs with
// the squares as the obstacles (Lyon et al. 2019 §4): a square's corners are its concave peaks,
// so the traces extend the squares' sides, and every patch outside the collars is a rectangle
// bounded by iso-lines.

///|
/// The node of a loop furthest out towards each corner of its box, in the box's own
/// proportions (its 45° points on a round loop), corner by corner from (min, min). `None`
/// for a loop with no width. Of nodes as far out, the last.
fn box_supports(p : ArrayView[@values.Vec2]) -> (Int32, Int32, Int32, Int32)? {
  let b = ParamBox::of(p.to_owned())
  let w = b.u.1 - b.u.0
  let h = b.v.1 - b.v.0
  if !(w > 0.0 && h > 0.0) {
    return None
  }
  let furthest = (dx : Double, dy : Double) => {
    let mut best = 0
    let mut most = -inf
    for i, q in p {
      let reach = dx * (q.x - b.u.0) / w + dy * (q.y - b.v.0) / h
      if reach >= most {
        most = reach
        best = i
      }
    }
    best
  }
  Some(
    (
      furthest(-1.0, -1.0),
      furthest(1.0, -1.0),
      furthest(1.0, 1.0),
      furthest(-1.0, 1.0),
    ),
  )
}

///|
/// The corners of a box, counter-clockwise from (min, min).
fn ParamBox::corners(self : ParamBox) -> FixedArray[@values.Vec2] {
  let { u: (u0, u1), v: (v0, v1), } = self
  [{ x: u0, y: v0, }, { x: u1, y: v0, }, { x: u1, y: v1, }, { x: u0, y: v1, }]
}

///|
/// The face's cuts, given its boundary loops (ranges of `uvs`), the metric `scale` and
/// the face's seed (its node spacing, mm; traces less than a quarter of it apart meet
/// head-on). `flat`: the face is a plane, whose shading does not depend on its interior: a
/// butterfly's square sides take half the facing arc's count there (each wing steps 2:1),
/// instead of the whole count. `None` when the face has no hole, or a hole has no room for a
/// collar (it touches another feature).
fn cut_segments(
  uvs : Array[@values.Vec2],
  loops : Array[(Int32, Int32)],
  scale : @values.Vec2,
  seed : Double,
  flat : Bool,
) -> Array[Segment]? {
  let snap = 0.25 * seed
  let mm = uvs.map(q => @values.Vec2::{ x: q.x * scale.x, y: q.y * scale.y, })
  let unmetric = (q : @values.Vec2) => @values.Vec2::{
    x: q.x / scale.x,
    y: q.y / scale.y,
  }
  // The outer loop encloses the most area; the others are holes.
  let mut outer_at = 0
  let mut most = -inf
  for i, r in loops {
    let m = r.1 - r.0
    let mut area = 0.0
    for k in 0..<m {
      let a = mm[r.0 + k]
      let b = mm[r.0 + (k + 1) % m]
      area += 0.5 * (a.x * b.y - b.x * a.y)
    }
    if area.abs() >= most {
      most = area.abs()
      outer_at = i
    }
  }
  let outer = loops[outer_at]
  let holes = []
  for i, r in loops {
    if i != outer_at {
      holes.push(r)
    }
  }
  let bbox = (r : (Int32, Int32)) => ParamBox::of(mm[r.0:r.1].to_owned())
  // Its four support points as indices into `uvs`, all different.
  let supports = (r : (Int32, Int32)) => {
    guard box_supports(mm[r.0:r.1]) is Some((a, b, c, d)) &&
      a != b &&
      a != c &&
      a != d &&
      b != c &&
      b != d &&
      c != d else {
      return None
    }
    Some([r.0 + a, r.0 + b, r.0 + c, r.0 + d])
  }
  let side_count = (n : Int32) => {
    if flat {
      ((n + 1) / 2).max(1)
    } else {
      n.max(1)
    }
  }
  // The arc of loop `r` (in nodes) between its support points `k` and `k + 1`, the way
  // that passes neither of the other two.
  let arc = (r : (Int32, Int32), p : Array[Int32], k : Int32) => {
    let m = r.1 - r.0
    let from = (j : Int32) => (p[j % 4] - p[k] + m) % m
    let fwd = from(k + 1)
    if from(k + 2) > fwd && from(k + 3) > fwd {
      fwd
    } else {
      m - fwd
    }
  }
  // A face of one round loop (no hole, no concave peak; a disc, an ellipse): the
  // butterfly. A square inside it, its corners halfway from the loop's centre to the
  // loop's four 45° points, each joined to its point; each square side in as many segments
  // as the arc facing it. Five four-sided patches: the square and four wings.
  if holes.is_empty() {
    let alone = uvs[outer.0:outer.1].to_owned()
    if !traces(alone, [(0, alone.length())], scale, snap).is_empty() {
      return None
    }
    guard supports(outer) is Some(p) else { return None }
    let b = bbox(outer)
    let cx = 0.5 * (b.u.0 + b.u.1)
    let cy = 0.5 * (b.v.0 + b.v.1)
    let corners = p.map(i => {
      let q = mm[i]
      unmetric({ x: cx + 0.5 * (q.x - cx), y: cy + 0.5 * (q.y - cy), })
    })
    let segs = []
    for k in 0..<4 {
      segs.push(Segment::{
        a: Point(corners[k]),
        b: Point(corners[(k + 1) % 4]),
        count: Some(side_count(arc(outer, p, k))),
      })
    }
    for k, i in p {
      segs.push({ a: Point(corners[k]), b: Node(i), count: None, })
    }
    return Some(segs)
  }
  // A square needs a strip at least a seed wide between it and the outer loop on every
  // side (and a seed of collar inside it): a hole with less than two seeds to the outer
  // loop on any side has no room for one, so the outer loop is its square, and the collar
  // cuts join the hole's 45° points to the outer loop's.
  let boxes = holes.map(bbox)
  if boxes is [b] {
    let o = bbox(outer)
    if b.u.0 - o.u.0 < 2.0 * seed ||
      b.v.0 - o.v.0 < 2.0 * seed ||
      o.u.1 - b.u.1 < 2.0 * seed ||
      o.v.1 - b.v.1 < 2.0 * seed {
      guard supports(holes[0]) is Some(inner) && supports(outer) is Some(out) else {
        return None
      }
      return Some(
        inner.mapi((k, i) => Segment::{
          a: Node(i),
          b: Node(out[k]),
          count: None,
        }),
      )
    }
  }
  // Distance in the metric from a point to a box.
  let to_box = (p : @values.Vec2, b : ParamBox) => {
    @det.hypot(
      (b.u.0 - p.x).fmax(0.0).fmax(p.x - b.u.1),
      (b.v.0 - p.y).fmax(0.0).fmax(p.y - b.v.1),
    )
  }
  let to_segment = (p : @values.Vec2, a : @values.Vec2, b : @values.Vec2) => {
    let ab = b - a
    let ap = p - a
    let len2 = ab.x * ab.x + ab.y * ab.y
    let t = if len2 > 0.0 {
      ((ap.x * ab.x + ap.y * ab.y) / len2).within(0.0, 1.0)
    } else {
      0.0
    }
    @det.hypot(p.x - a.x - t * ab.x, p.y - a.y - t * ab.y)
  }
  // Each square: the hole's box grown by half its clearance to the outer loop and a
  // quarter of its gap to another hole's box (both squares grow into that gap), so squares
  // never touch.
  let m = outer.1 - outer.0
  let squares : Array[FixedArray[@values.Vec2]] = []
  for i, b in boxes {
    let mut clear = inf
    let corners = b.corners()
    for k in 0..<m {
      let p = mm[outer.0 + k]
      let q = mm[outer.0 + (k + 1) % m]
      clear = clear.fmin(to_box(p, b))
      for c in corners {
        clear = clear.fmin(to_segment(c, p, q))
      }
    }
    for j, other in boxes {
      if j != i {
        // Box to box: the gap along each axis. Each square takes half of it.
        let gx = (other.u.0 - b.u.1).fmax(b.u.0 - other.u.1).fmax(0.0)
        let gy = (other.v.0 - b.v.1).fmax(b.v.0 - other.v.1).fmax(0.0)
        clear = clear.fmin(0.5 * @det.hypot(gx, gy))
      }
    }
    let margin = 0.5 * clear
    if !(margin.is_finite() && margin > 0.0) {
      return None
    }
    let grown : ParamBox = {
      u: (b.u.0 - margin, b.u.1 + margin),
      v: (b.v.0 - margin, b.v.1 + margin),
    }
    squares.push(grown.corners().map(unmetric))
  }
  let segs : Array[Segment] = []
  // Each hole's four 45° points (towards its square's corners, in order).
  let picks = []
  for r in holes {
    guard supports(r) is Some(p) else { return None }
    picks.push(p)
  }
  // Square sides (four per hole, corner k to corner k + 1), each in as many segments as
  // the hole's arc facing it: the wings of the butterfly then have matching opposite
  // sides.
  for i, c in squares {
    for k in 0..<4 {
      segs.push({
        a: Point(c[k]),
        b: Point(c[(k + 1) % 4]),
        count: Some(side_count(arc(holes[i], picks[i], k))),
      })
    }
  }
  for i, c in squares {
    for k in 0..<4 {
      segs.push({ a: Point(c[k]), b: Node(picks[i][k]), count: None, })
    }
  }
  // The motorcycles, with the squares as the obstacles: the outer loop, then each square
  // as a loop of its four corners.
  let domain = uvs[outer.0:outer.1].to_owned()
  let dloops = [(0, m)]
  for c in squares {
    dloops.push((domain.length(), domain.length() + 4))
    for q in c {
      domain.push(q)
    }
  }
  let all = traces(domain, dloops, scale, snap)
  let base = segs.length()
  let far = (i : Int32, q : @values.Vec2) => {
    @det.hypot(
      domain[i].x * scale.x - q.x * scale.x,
      domain[i].y * scale.y - q.y * scale.y,
    )
  }
  for t in all {
    let start : CutEnd = if t.start < m {
      Node(outer.0 + t.start)
    } else {
      Point(domain[t.start])
    }
    let end : CutEnd = match t.end {
      Boundary(a, b) =>
        if a < m && b < m {
          // The nearer end of the boundary segment it reached (a cut never adds a node to
          // the boundary).
          Node(outer.0 + (if far(a, t.b) <= far(b, t.b) { a } else { b }))
        } else if a >= m && b >= m {
          // A side of a square: corners `a` and `b` of square `s`.
          let s = (a - m) / 4
          let la = (a - m) % 4
          let lb = (b - m) % 4
          On(4 * s + (if (la + 1) % 4 == lb { la } else { lb }), t.b)
        } else {
          return None
        }
      Trace(c) => On(base + c, t.b)
      HeadOn(j) => {
        let o = all[j].b
        Point({ x: 0.5 * (t.b.x + o.x), y: 0.5 * (t.b.y + o.y), })
      }
    }
    segs.push({ a: start, b: end, count: None, })
  }
  Some(segs)
}
