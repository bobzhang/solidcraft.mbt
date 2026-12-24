// The picks of a blend that take an edge whose faces meet tangentially all along it: ported
// from `without_smooth` of `crates/doc/src/eval.rs` and `resolve` of
// `crates/kernel-solidcore/src/blend_smlib.rs`. Which edges those are is measured here at the
// stations of `crates/kernel-solidcore/src/smooth_edges.rs`.

///|
/// The largest angle between two faces' normals that counts as tangent (`ANGLE`).
let smooth_angle : Double = 0.5 * (@values.TAU / 2.0) / 180.0

///|
/// The stations along an edge between its ends (`STATIONS`).
const SMOOTH_STATIONS : Int32 = 8

///|
/// A spline's point and derivative at `t`, its points already times their weights.
fn spline_way(
  knots : Array[Double],
  points : Array[(@values.Vec3, Double)],
  t : Double,
) -> ((@values.Vec3, Double), (@values.Vec3, Double))? {
  let n = points.length()
  let degree = knots.length() - n - 1
  guard degree >= 1 && n > degree else { return None }
  let t = fmin(fmax(t, knots[degree]), knots[n])
  let mut span = degree
  while span + 1 < n && knots[span + 1] <= t {
    span += 1
  }
  let row = Array::makei(degree + 1, k => points[span - degree + k])
  let mut way = (@values.vec3_zero, 0.0)
  for r in 1..<=degree {
    if r == degree {
      let width = knots[span + 1] - knots[span]
      let (p, w) = row[degree - 1]
      let (q, v) = row[degree]
      if width > 0.0 {
        let k = degree.to_double() / width
        way = ((q - p).scale(k), (v - w) * k)
      }
    }
    for j = degree; j >= r; j = j - 1 {
      let k = span - degree + j
      let width = knots[k + degree - r + 1] - knots[k]
      let a = if width > 0.0 { (t - knots[k]) / width } else { 0.0 }
      let (p, w) = row[j - 1]
      let (q, v) = row[j]
      row[j] = (p.scale(1.0 - a) + q.scale(a), w * (1.0 - a) + v * a)
    }
  }
  Some((row[degree], way))
}

///|
/// The normal of a free surface at `(u, v)`, its net of points times their weights.
fn net_normal(
  u_knots : Array[Double],
  v_knots : Array[Double],
  net : Array[Array[(@values.Vec3, Double)]],
  u : Double,
  v : Double,
) -> @values.Vec3? {
  let at = []
  let along = []
  for row in net {
    guard spline_way(v_knots, row, v) is Some((p, d)) else { return None }
    at.push(p)
    along.push(d)
  }
  guard spline_way(u_knots, at, u) is Some(((p, w), (pu, wu))) &&
    spline_way(u_knots, along, u) is Some(((pv, wv), _)) &&
    w > 0.0 else {
    return None
  }
  let point = p.scale(1.0 / w)
  let su = (pu - point.scale(wu)).scale(1.0 / w)
  let sv = (pv - point.scale(wv)).scale(1.0 / w)
  guard su.normalized() is Some(a) && sv.normalized() is Some(b) else {
    return None
  }
  // Undefined at a pole or an apex.
  if a.cross(b).len() < 1.0e-9 {
    None
  } else {
    a.cross(b).normalized()
  }
}

///|
/// The way out of the material of a face at `p`, where `use_` runs at `t`.
fn outward(
  face : @brep.Face,
  forward : Bool,
  use_ : @brep.OrientedEdge,
  p : @values.Vec3,
  t : Double,
) -> @values.Vec3? {
  let across = (frame : @brep.Frame) => {
    let axis = frame.x_axis.cross(frame.y_axis)
    let d = p - frame.origin
    let h = d.dot(axis)
    (axis, h, d - axis.scale(h))
  }
  let uv = () => {
    let found = match use_.pcurve {
      Spline(knots~, points~) =>
        spline_way(
          knots,
          points.map(q => (@values.vec3(q.x, q.y, 0.0), 1.0)),
          t,
        ).map(r => r.0)
      RationalSpline(knots~, homogeneous~) =>
        spline_way(
          knots,
          homogeneous.map(q => (@values.vec3(q.x, q.y, 0.0), q.z)),
          t,
        ).map(r => r.0)
    }
    let (p, w) = found.unwrap_or((@values.vec3_zero, 0.0))
    if w > 0.0 {
      Some(p.scale(1.0 / w))
    } else {
      None
    }
  }
  let by_net = () => {
    match (face.parameters(), uv()) {
      (Spline(u_knots~, v_knots~, points~), Some(at)) =>
        net_normal(
          u_knots,
          v_knots,
          points.map(row => row.map(q => (q, 1.0))),
          at.x,
          at.y,
        )
      (RationalSpline(u_knots~, v_knots~, homogeneous~), Some(at)) =>
        net_normal(
          u_knots,
          v_knots,
          homogeneous.map(row => {
            row.map(h => (@values.vec3(h.x, h.y, h.z), h.w))
          }),
          at.x,
          at.y,
        )
      _ => None
    }
  }
  let normal = match face.surface {
    Plane(..) | PlaneThrough(..) =>
      flat_side(face.surface).bind(side => side.1.normalized())
    Cylinder(frame~, ..) => across(frame).2.normalized()
    Cone(frame~, half_angle~, ..) => {
      let (axis, _, out) = across(frame)
      out
      .normalized()
      .map(out => {
        out.scale(@det.cos(half_angle)) - axis.scale(@det.sin(half_angle))
      })
    }
    Sphere(frame~, ..) => (p - frame.origin).normalized()
    Torus(frame~, major_radius~, ..) => {
      let (axis, h, out) = across(frame)
      out
      .normalized()
      .bind(n => (out - n.scale(major_radius) + axis.scale(h)).normalized())
    }
    _ => by_net()
  }
  // (`forward` is by the face's own parameters, whose normal may be the other way)
  let normal = match (normal, by_net()) {
    (Some(n), Some(m)) if n.dot(m) < 0.0 => Some(-n)
    _ => normal
  }
  normal.map(n => if forward { n } else { -n })
}

///|
/// Whether the faces along an edge meet tangentially all along it.
fn is_smooth_edge(brep : @brep.Brep, edge : Int32) -> Bool {
  guard brep.edges.get(edge) is Some(e) && e.uses.length() == 2 else {
    return false
  }
  let sides = []
  for u in e.uses {
    guard brep.faces.get(u.face) is Some(face) &&
      face.loops.get(u.loop_) is Some(Edges(edges~)) &&
      edges.get(u.position) is Some(use_) else {
      return false
    }
    let mut forward = true
    for shell in brep.shells {
      if shell is Faces(faces~, ..) {
        if faces.search_by(f => f.face == u.face) is Some(k) {
          forward = faces[k].forward
          break
        }
      }
    }
    sides.push((face, forward, use_))
  }
  let (t0, t1) = e.interval
  let mut told = false
  for k in 0..<=(SMOOTH_STATIONS + 1) {
    let s = if k == 0 {
      0.0
    } else if k > SMOOTH_STATIONS {
      1.0
    } else {
      (k.to_double() - 0.5) / SMOOTH_STATIONS.to_double()
    }
    let t = t0 + (t1 - t0) * s
    let p = curve_point(e, t)
    let normals = sides.filter_map(side => outward(side.0, side.1, side.2, p, t))
    guard normals is [a, b] else { continue }
    told = true
    if !(a.dot(b) > 0.0 && a.cross(b).len() <= smooth_angle) {
      return false
    }
  }
  told
}

///|
/// The edge a pick takes when its faces meet tangentially, `None` when it takes one to blend.
fn smooth_pick(brep : @brep.Brep, p : @values.Vec3) -> Int32? {
  let mut any : (Double, Int32)? = None
  // The line a round face closes on is no edge to pick (`is_seam`). An edge that can't be the
  // nearest isn't measured; `Err` keeps how far it is at least.
  let distances : Array[Result[Double, Double]] = []
  for i, e in brep.edges {
    if e.uses is [one, other] && one.face == other.face {
      distances.push(Ok(@double.infinity))
      continue
    }
    if any is Some((best, _)) && (e.interval.0 + e.interval.1).is_finite() {
      let least = edge_reach(e.parameters(), p)
      if least > best {
        distances.push(Err(least))
        continue
      }
    }
    let d = edge_distance(e, p)
    distances.push(Ok(d))
    if !(any is Some((best, _)) && best <= d) {
      any = Some((d, i))
    }
  }
  guard any is Some((least, nearest)) &&
    least < @double.infinity &&
    is_smooth_edge(brep, nearest) else {
    return None
  }
  // As near to a sharp edge, it takes that.
  let tie = fmax(exact_size(brep) * 1.0e-6, 1.0e-6)
  for i, d in distances {
    let d = match d {
      Ok(d) => d
      Err(far) =>
        if far > least + tie {
          continue
        } else {
          edge_distance(brep.edges[i], p)
        }
    }
    if d <= least + tie && !is_smooth_edge(brep, i) {
      return None
    }
  }
  Some(nearest)
}

///|
/// `x` with three digits after the point.
fn thousandths(x : Double) -> String {
  let whole = (x.abs() * 1000.0).round()
  if !(whole < 1.0e15) {
    return shown(x)
  }
  let n = whole.to_int64()
  let sign = if x < 0.0 { "-" } else { "" }
  "\{sign}\{n / 1000L}.\{(n % 1000L).to_string().pad_start(3, '0')}"
}

///|
/// The points without those on smooth edges, and what is said of these. A lone pick on one, or
/// nothing but such picks, is refused; `alone`: no other body has picks.
fn without_smooth(
  brep : @brep.Brep,
  points : Array[@values.Vec3],
  alone : Bool,
) -> (Array[@values.Vec3], String?) raise Failure {
  let kept = []
  let gone = []
  let mut first = None
  for p in points {
    match smooth_pick(brep, p) {
      Some(edge) => {
        if first is None {
          first = Some(edge)
        }
        gone.push("(\{show_mm(p.x)}, \{show_mm(p.y)}, \{show_mm(p.z)})")
      }
      None => kept.push(p)
    }
  }
  guard first is Some(edge) else { return (points, None) }
  if !alone {
    raise NotCovered("smooth edges picked on several bodies")
  }
  if kept.is_empty() {
    let at = match brep.edges.get(edge) {
      Some(e) => curve_point(e, 0.5 * (e.interval.0 + e.interval.1))
      None => @values.vec3_zero
    }
    raise Kernel(
      "the edge at (\{thousandths(at.x)}, \{thousandths(at.y)}, \{thousandths(at.z)}) is smooth: its faces meet tangentially, so there is nothing to round",
    )
  }
  let said = match gone {
    [one] =>
      "1 edge skipped: its faces meet tangentially, so there is nothing to blend (the edge at \{one})"
    _ =>
      "\{gone.length()} edges skipped: their faces meet tangentially, so there is nothing to blend (the edges at \{gone.join(", ")})"
  }
  (kept, Some(said))
}
