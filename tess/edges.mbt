// `solidcore-tess/src/mesher/edges.rs`: edge nodes. Every edge of a body is sampled once, so
// the faces on either side share the very same boundary points (watertight by construction).

///|
/// How near, as a fraction of its segment's parameter length, a node put in on
/// an edge may lie to another before it is that node.
const NEAR : Double = 1.0e-6

///|
/// Most nodes on one edge.
const MAX_EDGE_NODES : Int32 = 20000

///|
/// Deepest bisection of one edge segment.
const MAX_DEPTH : Int32 = 24

///|
/// The most of its curve's turn one segment may span: a quarter turn, with
/// rounding room.
const QUARTER_TURN : Double = FRAC_PI_2 * (1.0 + 1.0e-9)

///|
/// Which bound of the sampling stopped a chord that still wanted splitting.
#warnings("-unused_constructor")
priv enum EdgeCap {
  Nodes
  Depth
}

///|
/// An edge's nodes, from its start vertex to its end vertex.
priv struct Nodes {
  mut points : Array[@values.Vec3]
  /// The curve's parameter at each node.
  mut params : Array[Double]
  /// The parameters of the nodes that are another edge's node, where the two
  /// edges touch within the chord tolerance.
  snapped : Array[Double]
  /// Where a bound of the sampling stopped a chord: the bound and the farthest
  /// any chord lies from the curve (mm).
  capped : (EdgeCap, Double)?
}

///|
fn Nodes::whole(points : Array[@values.Vec3], params : Array[Double]) -> Nodes {
  { points, params, snapped: [], capped: None, }
}

///|
/// How many segments the nodes make.
fn Nodes::segments(self : Nodes) -> Int32 {
  (self.points.length() - 1).max(0)
}

///|
/// Angle (radians) between two directions; zero when either is empty or not
/// finite. Each is first scaled by its largest component.
fn turn(a : @values.Vec3, b : @values.Vec3) -> Double {
  let unit = (v : @values.Vec3) => {
    let m = v.x.abs().fmax(v.y.abs()).fmax(v.z.abs())
    if v.is_finite() && m > 0.0 {
      Some(@values.vec3(v.x / m, v.y / m, v.z / m))
    } else {
      None
    }
  }
  match (unit(a), unit(b)) {
    (Some(a), Some(b)) =>
      @det.acos((a.dot(b) / (a.len() * b.len())).within(-1.0, 1.0))
    _ => 0.0
  }
}

///|
/// What a chord of an edge measures against the rules: its length and sag (mm),
/// the turn of the curve over it, the turn between the curve's direction at its
/// middle and the chord (radians), and the sag such a turn would have on an arc
/// across the chord (mm).
priv struct Chord {
  length : Double
  sag : Double
  bend : Double
  across : Double
  across_sag : Double
}

///|
/// By how much a chord a bound stopped breaks its rules: the largest of every
/// rule, each its measure over its limit.
fn excess(turn : Turn?, tol : Double, h : Double, c : Chord) -> Double {
  let facet = (angle : Double, sag : Double) => {
    match turn {
      Some(t) if t.exceeds(angle, sag) =>
        if t.angle > 0.0 {
          angle / t.angle
        } else {
          2.0
        }
      _ => 0.0
    }
  }
  (c.sag / tol)
  .fmax(if h > 0.0 { c.length / h } else { 0.0 })
  .fmax(c.bend / QUARTER_TURN)
  .fmax(c.across / (0.5 * QUARTER_TURN))
  .fmax(facet(c.bend, c.sag))
  .fmax(facet(c.across, c.across_sag))
}

///|
fn edge_failed(ei : Int32, why : String) -> TessError {
  Failed("edge \{ei}: \{why}")
}

///|
/// Edge `ei` of `b`; the refusal where there is none.
fn edge_of(b : @brep.Brep, ei : Int32) -> @brep.Edge raise TessError {
  match b.edges.get(ei) {
    Some(e) => e
    None => raise Invalid("edge \{ei}: no such edge")
  }
}

///|
/// The curve edge `ei` is parameterised on, as it is evaluated.
fn edge_curve(ei : Int32, edge : @brep.Edge) -> CurveEval raise TessError {
  match CurveEval::of(edge.parameters()) {
    Ok(c) => c
    Err(why) =>
      match edge.parameters() {
        Polyline(..) =>
          raise Unsupported(kind="polyline", what="edge \{ei}: \{why}")
        SurfaceIntersection(..) =>
          raise Unsupported(
            kind="surface intersection",
            what="edge \{ei}: \{why}",
          )
        _ => raise Invalid("edge \{ei}: \{why}")
      }
  }
}

///|
/// Nodes of edge `ei` of `b` from its start to its end: every chord within the
/// tolerance of the curve (checked at the quarter points), at most `h` long,
/// within the rules' facet angle and never spanning more than a quarter turn of
/// the curve. The end nodes are the vertices' own points, so edges meeting at a
/// vertex meet exactly.
fn sample_edge(
  b : @brep.Brep,
  ei : Int32,
  rules : Rules,
  h : Double,
) -> Nodes raise TessError {
  let edge = edge_of(b, ei)
  let vertex = (v : Int32) => {
    match b.vertices.get(v) {
      Some(v) if v.point.is_finite() => v.point
      Some(_) => raise TessError::Invalid("edge \{ei}: non-finite vertex")
      None => raise TessError::Invalid("edge \{ei}: no such vertex")
    }
  }
  let front = vertex(edge.vertices.0)
  let back = vertex(edge.vertices.1)
  let (t0, t1) = edge.interval
  if !(t0.is_finite() && t1.is_finite() && t1 > t0) {
    raise Invalid("edge \{ei}: interval [\{t0}, \{t1}]")
  }
  if edge.curve is Line(..) {
    if h == inf {
      return Nodes::whole([front, back], [t0, t1])
    }
    // Evenly, as few segments as keep each at most `h`. The ends are the
    // vertices' own points: `front + (back − front) · 1` is not `back` to the
    // last bit.
    let n = if h > 0.0 {
      (front.dist(back) / h)
      .ceil()
      .within(1.0, (MAX_EDGE_NODES - 1).to_double())
      .to_int()
    } else {
      1
    }
    let at = (i : Int32) => i.to_double() / n.to_double()
    let points = Array::makei(n + 1, i => {
      if i == n {
        back
      } else {
        front + (back - front).scale(at(i))
      }
    })
    let params = Array::makei(n + 1, i => {
      if i == n {
        t1
      } else {
        t0 + (t1 - t0) * at(i)
      }
    })
    let side = front.dist(back) / n.to_double()
    let capped = if h > 0.0 && side > h * (1.0 + 1.0e-9) {
      Some((EdgeCap::Nodes, 0.0))
    } else {
      None
    }
    return { points, params, snapped: [], capped, }
  }
  let curve = edge_curve(ei, edge)
  let at = (t : Double) => {
    match curve.point(t) {
      Some(p) => p
      None => raise edge_failed(ei, "the curve does not evaluate at t = \{t}")
    }
  }
  // A closed curve's chord between its ends is empty: start it from a few
  // segments. An open one starts whole.
  let initial = if edge.vertices.0 == edge.vertices.1 { 4 } else { 1 }
  // A circle needs no direction: the angle at any point of an arc turning θ
  // gives the point rules its whole turn.
  let directed = !(edge.curve is Circle(..))
  let direction = (t : Double) => {
    if directed && curve.derivs(t) is Some((_, d)) && d.is_finite() {
      Some(d)
    } else {
      None
    }
  }
  let side = trim_gap_limit(b, edge, rules, h)
  bisect_at(at, direction, (t0, t1), (front, back), initial, rules, side)
}

///|
/// The longest side of a chord of `edge` from its two ends. On a cone a straight
/// segment in the face's (angle, height) chart bows between its ends. A plane
/// cut at a slant to the axis can be nearly straight in 3D, so curve sag alone
/// misses this: how far the chart midpoint of two nodes lies off the plane is
/// limited, to 5 microns even for a coarse view.
fn trim_gap_limit(
  b : @brep.Brep,
  edge : @brep.Edge,
  rules : Rules,
  h : Double,
) -> (@values.Vec3, @values.Vec3) -> Double {
  let plain = (_ : @values.Vec3, _ : @values.Vec3) => h
  let mut cone = None
  let surfaces = []
  for u in edge.uses {
    if b.faces.get(u.face) is Some(f) {
      surfaces.push(f.surface)
      if cone is None && f.surface is Cone(frame~, ..) {
        cone = Some(frame)
      }
    }
  }
  guard cone is Some(frame) else { return plain }
  let origin = frame.origin
  let axis = frame.x_axis.cross(frame.y_axis)
  let mut slanted = None
  for s in surfaces {
    let (p, n) = match s {
      Plane(origin~, u_axis~, v_axis~) => (origin, u_axis.cross(v_axis))
      PlaneThrough(origin~, u_point~, v_point~) =>
        (origin, (u_point - origin).cross(v_point - origin))
      _ => continue
    }
    if n.normalized() is Some(n) && n.cross(axis).len() > 1.0e-9 {
      slanted = Some((p, n))
      break
    }
  }
  guard slanted is Some((plane, normal)) else { return plain }
  // The cone's point halfway between two of its points in its chart: the mean
  // height, the mean radius and the mean angle.
  let chart_mid = (a : @values.Vec3, b : @values.Vec3) => {
    let ha = (a - origin).dot(axis)
    let hb = (b - origin).dot(axis)
    let ra = a - origin - axis.scale(ha)
    let rb = b - origin - axis.scale(hb)
    if ra.normalized() is Some(na) &&
      rb.normalized() is Some(nb) &&
      (na + nb).normalized() is Some(towards) {
      Some(
        origin +
        axis.scale(0.5 * (ha + hb)) +
        towards.scale(0.5 * (ra.len() + rb.len())),
      )
    } else {
      None
    }
  }
  let limit = rules.tol.fmin(0.005)
  (a, b) => {
    let gap = match chart_mid(a, b) {
      Some(m) => (m - plane).dot(normal).abs()
      None => 0.0
    }
    if gap > limit {
      h.fmin(a.dist(b) * (limit / gap).sqrt())
    } else {
      h
    }
  }
}

///|
/// A segment still to be split, the worst first.
priv struct Pending {
  a : Double
  b : Double
  pa : @values.Vec3
  pb : @values.Vec3
  m : Double
  pm : @values.Vec3
  q1 : @values.Vec3
  q3 : @values.Vec3
  sag : Double
  over : Double
  depth : Int32
}

///|
/// Whether `x` is split before `y`: worse, or as bad and nearer the start.
fn Pending::before(x : Pending, y : Pending) -> Bool {
  let c = total_cmp(x.over, y.over)
  c > 0 || (c == 0 && total_cmp(x.a, y.a) < 0)
}

///|
fn heap_push(heap : Array[Pending], x : Pending) -> Unit {
  heap.push(x)
  let mut k = heap.length() - 1
  while k > 0 {
    let up = (k - 1) / 2
    if !heap[k].before(heap[up]) {
      break
    }
    heap.swap(k, up)
    k = up
  }
}

///|
fn heap_pop(heap : Array[Pending]) -> Pending? {
  let n = heap.length()
  if n == 0 {
    return None
  }
  heap.swap(0, n - 1)
  let top = heap.pop()
  let n = n - 1
  let mut k = 0
  while true {
    let left = 2 * k + 1
    if left >= n {
      break
    }
    let next = if left + 1 < n && heap[left + 1].before(heap[left]) {
      left + 1
    } else {
      left
    }
    if !heap[next].before(heap[k]) {
      break
    }
    heap.swap(k, next)
    k = next
  }
  top
}

///|
/// The nodes of a curve over `(t0, t1)` by bisection: from `initial` even
/// segments, each split, the worst first, until its chord is within the
/// tolerance of the curve, at most `h` of its two ends long, within the rules'
/// facet angle and spanning at most a quarter turn. The end nodes are `ends`
/// themselves. `at` evaluates the curve, `direction` its derivative where it has
/// one: a segment whose middle direction leaves its chord by more than half a
/// quarter turn is split too (points alone can't show a coil taken whole turns at
/// a time).
fn bisect_at(
  at : (Double) -> @values.Vec3 raise TessError,
  direction : (Double) -> @values.Vec3?,
  ts : (Double, Double),
  ends : (@values.Vec3, @values.Vec3),
  initial : Int32,
  rules : Rules,
  h : (@values.Vec3, @values.Vec3) -> Double,
) -> Nodes raise TessError {
  let (t0, t1) = ts
  let tol = rules.tol
  let initial = initial.max(1)
  let t_at = (i : Int32) => t0 + (t1 - t0) * i.to_double() / initial.to_double()
  let evaluate = (
    a : Double,
    b : Double,
    pa : @values.Vec3,
    pb : @values.Vec3,
    mid : @values.Vec3?,
    depth : Int32,
  ) => {
    let m = 0.5 * (a + b)
    let pm = match mid {
      Some(p) => p
      None => at(m)
    }
    let q1 = at(a + 0.25 * (b - a))
    let q3 = at(a + 0.75 * (b - a))
    let sag = 0.0
      .fmax(q1.dist_to_segment(pa, pb))
      .fmax(pm.dist_to_segment(pa, pb))
      .fmax(q3.dist_to_segment(pa, pb))
    let h_seg = h(pa, pb)
    let len = pa.dist(pb)
    // The two half chords of an arc turning θ differ by θ/2.
    let bend = 2.0 * turn(pm - pa, pb - pm)
    let across = match direction(m) {
      Some(d) => turn(d, pb - pa)
      None => 0.0
    }
    let across_sag = 0.5 * len * @det.tan(0.5 * across.fmin(QUARTER_TURN))
    let short = !(len > h_seg * (1.0 + 1.0e-9))
    let past = (angle : Double, sag : Double) => {
      match rules.turn {
        Some(t) => t.exceeds(angle, sag)
        None => false
      }
    }
    let ok = short &&
      !past(bend, sag) &&
      bend <= QUARTER_TURN &&
      across <= 0.5 * QUARTER_TURN &&
      !past(across, across_sag) &&
      sag <= tol
    let over = excess(rules.turn, tol, h_seg, {
      length: len,
      sag,
      bend,
      across,
      across_sag,
    })
    ({ a, b, pa, pb, m, pm, q1, q3, sag, over, depth, }, ok)
  }
  let mut worst_sag = 0.0
  let mut capped = None
  let done : Array[(Double, Double, @values.Vec3)] = []
  let heap : Array[Pending] = []
  let take = (found : (Pending, Bool)) => {
    let (seg, ok) = found
    if ok || seg.depth >= MAX_DEPTH {
      worst_sag = worst_sag.fmax(seg.sag)
      if !ok && capped is None {
        capped = Some(EdgeCap::Depth)
      }
      done.push((seg.a, seg.b, seg.pb))
    } else {
      heap_push(heap, seg)
    }
  }
  let starts = []
  for i in 0..<(initial + 1) {
    starts.push(at(t_at(i)))
  }
  for i in 0..<initial {
    take(evaluate(t_at(i), t_at(i + 1), starts[i], starts[i + 1], None, 0))
  }
  while 1 + done.length() + heap.length() < MAX_EDGE_NODES {
    guard heap_pop(heap) is Some(sg) else { break }
    take(evaluate(sg.a, sg.m, sg.pa, sg.pm, Some(sg.q1), sg.depth + 1))
    take(evaluate(sg.m, sg.b, sg.pm, sg.pb, Some(sg.q3), sg.depth + 1))
  }
  for sg in heap {
    worst_sag = worst_sag.fmax(sg.sag)
    capped = Some(Nodes)
    done.push((sg.a, sg.b, sg.pb))
  }
  done.sort_by((x, y) => total_cmp(x.0, y.0))
  let points = [ends.0]
  let params = [t0]
  for i, seg in done {
    let last = i == done.length() - 1
    points.push(if last { ends.1 } else { seg.2 })
    params.push(if last { t1 } else { seg.1 })
  }
  let capped = match capped {
    Some(c) => Some((c, worst_sag))
    None => None
  }
  { points, params, snapped: [], capped, }
}

///|
/// The point at parameter `m` of a segment of edge `ei`: on its curve, or on a
/// line a fraction along the segment.
fn on_segment(
  ei : Int32,
  curve : CurveEval?,
  p : @values.Vec3,
  q : @values.Vec3,
  f : Double,
  m : Double,
) -> @values.Vec3 raise TessError {
  match curve {
    None => p + (q - p).scale(f)
    Some(c) =>
      match c.point(m) {
        Some(p) => p
        None => raise edge_failed(ei, "the curve does not evaluate at t = \{m}")
      }
  }
}

///|
/// The curve nodes put in on edge `ei` lie on: `None` for a line, whose nodes lie
/// along their segment.
fn inserted_on(b : @brep.Brep, ei : Int32) -> CurveEval? raise TessError {
  let edge = edge_of(b, ei)
  if edge.curve is Line(..) {
    None
  } else {
    Some(edge_curve(ei, edge))
  }
}

///|
fn too_many_nodes(ei : Int32) -> TessError {
  edge_failed(ei, "more than \{MAX_EDGE_NODES} nodes")
}

///|
/// Edge `ei`'s nodes with every one of its segments halved at the middle of its
/// curve parameters.
fn split_segments(
  b : @brep.Brep,
  ei : Int32,
  nodes : Nodes,
) -> Unit raise TessError {
  let curve = inserted_on(b, ei)
  let n = nodes.points.length().min(nodes.params.length())
  if n + nodes.segments() > MAX_EDGE_NODES {
    raise too_many_nodes(ei)
  }
  let points = []
  let params = []
  for k in 0..<n {
    let p = nodes.points[k]
    let t = nodes.params[k]
    points.push(p)
    params.push(t)
    if k + 1 >= n {
      break
    }
    let u = nodes.params[k + 1]
    let m = 0.5 * (t + u)
    if !(m > t.fmin(u) && m < t.fmax(u)) {
      continue
    }
    let q = nodes.points[k + 1]
    points.push(
      match curve {
        None => (p + q).scale(0.5)
        Some(_) => on_segment(ei, curve, p, q, 0.5, m)
      },
    )
    params.push(m)
  }
  nodes.points = points
  nodes.params = params
}

///|
/// Edge `ei`'s nodes with a node put in at each of the curve parameters `ts`
/// that lies strictly inside a segment, in order. `shaping`: a parameter within
/// `NEAR` of its segment's length from a node is that node, and more nodes than an
/// edge may have leave it unchanged (false); else only a point that is new counts,
/// and too many nodes are an error.
fn insert_nodes(
  b : @brep.Brep,
  ei : Int32,
  nodes : Nodes,
  ts : Array[Double],
  shaping : Bool,
) -> Bool raise TessError {
  let curve = inserted_on(b, ei)
  let ts = ts.filter(t => t.is_finite())
  ts.sort_by(total_cmp)
  let n = nodes.points.length().min(nodes.params.length())
  let points = []
  let params = []
  let mut next = 0
  let mut added = 0
  for k in 0..<n {
    let p = nodes.points[k]
    let t = nodes.params[k]
    points.push(p)
    params.push(t)
    if k + 1 >= n {
      break
    }
    let q = nodes.points[k + 1]
    let u = nodes.params[k + 1]
    // The last node of the segment so far.
    let mut last = t
    while next < ts.length() && ts[next] < u {
      let m = ts[next]
      next += 1
      let near = if shaping { NEAR * (u - t) } else { 0.0 }
      if !(m - last > near && u - m > near) {
        continue
      }
      let pm = on_segment(ei, curve, p, q, (m - t) / (u - t), m)
      // A step that evaluates to an existing point forms no new side.
      if pm == p || pm == q || points[points.length() - 1] == pm {
        continue
      }
      last = m
      if n + added >= MAX_EDGE_NODES {
        if shaping {
          return false
        }
        raise too_many_nodes(ei)
      }
      added += 1
      points.push(pm)
      params.push(m)
    }
  }
  nodes.points = points
  nodes.params = params
  true
}

///|
/// Edge `ei`'s nodes with `add` (each a parameter strictly inside a segment and
/// the point there) put in, each marked as snapped: the point is another edge's
/// node within the chord tolerance of this edge's chord there, so the two edges
/// share it.
fn snap_nodes(
  ei : Int32,
  nodes : Nodes,
  add : Array[(Double, @values.Vec3)],
) -> Unit raise TessError {
  let add = add.filter(x => x.0.is_finite() && x.1.is_finite())
  stable_sort(add, (a, b) => total_cmp(a.0, b.0))
  if nodes.points.length() + add.length() > MAX_EDGE_NODES {
    raise too_many_nodes(ei)
  }
  let n = nodes.points.length().min(nodes.params.length())
  let points = []
  let params = []
  let mut next = 0
  for k in 0..<n {
    let t = nodes.params[k]
    points.push(nodes.points[k])
    params.push(t)
    if k + 1 >= n {
      break
    }
    let u = nodes.params[k + 1]
    while next < add.length() && add[next].0 < u {
      let (m, q) = add[next]
      next += 1
      // (a second point at one parameter is left out)
      if m > t && m != params[params.length() - 1] {
        points.push(q)
        params.push(m)
        nodes.snapped.push(m)
      }
    }
  }
  nodes.points = points
  nodes.params = params
}
