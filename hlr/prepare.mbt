// The preparation of a body in `solidcore-hlr/src/hlr.rs`: its curves, the chart and the boundary
// of every face, and which edges are drawn.

///|
/// What an edge is to a drawing.
#derive(Eq, Debug)
pub(all) enum EdgeKind {
  /// Its faces meet at an angle, or it has one face or none.
  Sharp
  /// Its two faces go on into each other.
  Tangent
  /// Both sides are one surface: never drawn.
  Seam
}

///|
priv struct EdgeData {
  curve : C3
  acc : CurveAccuracy
  faces : Array[Int32]
  kind : EdgeKind
  /// The parts of the curve that are drawn; all of it when absent.
  mut ranges : Array[Pair]?
}

///|
priv struct FaceData {
  surface : S3
  analytic : AnalyticSurface
  /// The faces on the same quadric or torus, itself among them, in order.
  group : Array[Int32]
  trim : Trim
  lo : Vec3
  hi : Vec3
  freeform : Bool
  bound : Double
}

///|
/// A body prepared for drawing, moved to its own centre.
pub struct Prepared {
  priv edges : Array[EdgeData]
  priv faces : Array[FaceData]
  /// What was taken from every position.
  priv offset : Vec3
  priv lo : Vec3
  priv hi : Vec3
  /// Whether every edge is used twice.
  priv closed : Bool
  /// Where straight outlines aren't drawn.
  priv outline_clips : Array[OutlineClip]
  /// The faces that are neither planes nor quadrics nor tori.
  freeform_faces : Array[Int32]
  /// The faces whose boundary could not be charted, and why.
  unsupported_trims : Array[(Int32, String)]
}

///|
/// What an edge is to a drawing.
pub fn Prepared::edge_kind(self : Prepared, edge : Int32) -> EdgeKind? {
  self.edges.get(edge).map(e => e.kind)
}

///|
/// Leaves these edges out of the drawing.
pub fn Prepared::omit_edges(self : Prepared, edges : Array[Int32]) -> Unit {
  for i in edges {
    if self.edges.get(i) is Some(edge) {
      edge.ranges = Some([])
    }
  }
}

///|
/// Draws only these parts, fractions along it, of a straight edge. Says whether it could: they must
/// be in order and apart, and the edge a line.
pub fn Prepared::restrict_line_edge(
  self : Prepared,
  index : Int32,
  ranges : Array[(Double, Double)],
) -> Bool {
  guard self.edges.get(index) is Some(edge) && edge.curve is Line(..) else {
    return false
  }
  if ranges.length() > MAX_ITEMS ||
    !ranges.all(r => 0.0 <= r.0 && r.0 < r.1 && r.1 <= 1.0) {
    return false
  }
  for i in 1..<ranges.length() {
    if !(ranges[i - 1].1 <= ranges[i].0) {
      return false
    }
  }
  edge.ranges = Some(ranges.copy())
  true
}

///|
/// Whether two recognised surfaces are one, to `tol`.
fn same_analytic(
  a : AnalyticSurface,
  b : AnalyticSurface,
  tol : Double,
) -> Bool {
  let close = (x : Vec3, y : Vec3, scale : Double) => {
    x.dist(y) <= tol * (1.0 + scale)
  }
  match (a, b) {
    (Cylinder(p~, a~, r~), Cylinder(p=q, a=b, r=s)) =>
      (r - s).abs() <= tol * r &&
      a.cross(b).len() <= tol &&
      (q - p).cross(a).len() <= tol * (1.0 + r)
    // The axes by their angle, as for cylinders and tori (a dot product would compare its square).
    (Cone(apex~, a~, half~), Cone(apex=other, a=b, half=h)) =>
      (half - h).abs() <= tol &&
      a.cross(b).len() <= tol &&
      a.dot(b) > 0.0 &&
      close(apex, other, apex.len())
    (Sphere(c~, r~), Sphere(c=d, r=s)) =>
      (r - s).abs() <= tol * r && close(c, d, r)
    (Torus(c~, a~, major~, minor~), Torus(c=d, a=b, major=m, minor=n)) =>
      (major - m).abs() <= tol * major &&
      (minor - n).abs() <= tol * major &&
      a.cross(b).len() <= tol &&
      close(c, d, major)
    _ => false
  }
}

///|
/// Whether the face on `s` meets itself at an angle along its seam `c`: at a quarter, the middle and
/// three quarters of the seam, the point's two (u, v) on opposite ends of the chart's domain, and the
/// chart's normals there, more than 1e-4 rad apart at one of them. Anything that does not evaluate
/// says it does not.
fn seam_is_a_crease(s : S3, c : C3) -> Bool {
  let dom = s.domain()
  if !(finite(dom.0.0) && finite(dom.0.1) && finite(dom.1.0) && finite(dom.1.1)) {
    return false
  }
  let (t0, t1) = c.domain()
  [0.25, 0.5, 0.75].any(k => crease_at(s, dom, c.at(t0 + (t1 - t0) * k)))
}

///|
fn crease_at(s : S3, dom : (Pair, Pair), m : Vec3) -> Bool {
  guard s.inverse(m, None) is Some(uv) else { return false }
  // The other end of the domain in the direction the point is at an end of.
  let mut found : (Int32, Pair)? = None
  for i in 0..<2 {
    let (lo, hi) = pick(dom, i)
    let at = pick(uv, i)
    let near = 1.0e-6 * (hi - lo)
    let end = if (at - lo).abs() <= near {
      hi
    } else if (hi - at).abs() <= near {
      lo
    } else {
      continue
    }
    if pick(s.periods(), i) is None {
      found = Some((i, with_entry(uv, i, end)))
      break
    }
  }
  guard found is Some((i, other)) else { return false }
  let size = 1.0e-6 * (1.0 + m.len())
  let on = (uv : Pair) => (s.point(uv) - m).len() <= size
  // The same other coordinate, or, where the two ends are parametrised differently, the point found
  // from it on that end.
  let other = if on(other) {
    other
  } else {
    match s.inverse(m, Some(other)) {
      Some(q) if (pick(q, i) - pick(other, i)).abs() <=
        1.0e-6 * (1.0 + pick(other, i).abs()) => q
      _ => return false
    }
  }
  if !(on(uv) && on(other)) {
    return false
  }
  match (s.normal(uv), s.normal(other)) {
    (Some(a), Some(b)) => a.cross(b).len() >= 1.0e-4 || a.dot(b) < 0.0
    _ => false
  }
}

///|
/// The centre of the box of the body's vertices.
fn HlrBody::anchor(self : HlrBody) -> Vec3 {
  guard self.vertices is [first, .. rest] else { return vec3_zero }
  let mut lo = first
  let mut hi = first
  for p in rest {
    lo = lo.min(p)
    hi = hi.max(p)
  }
  let c = (lo + hi).scale(0.5)
  if finite3(c) {
    c
  } else {
    vec3_zero
  }
}

///|
/// The body prepared for drawing.
pub fn prepare(b : HlrBody, opts : Options) -> Prepared raise HlrError {
  guard prepare_until(b, opts, false) is Some(p) else {
    raise Invalid("freeform face")
  }
  p
}

///|
/// The body prepared for drawing, or `None` when `opts` leaves freeform faces out and the body has
/// one, found before trimming any face.
pub fn prepare_unless_freeform(
  b : HlrBody,
  opts : Options,
) -> Prepared? raise HlrError {
  prepare_until(b, opts, !opts.freeform)
}

///|
/// The chart a face is trimmed and met in, and what its surface is recognised as.
fn charted(
  f : HlrFace,
  curves : Array[C3],
) -> (S3, AnalyticSurface) raise HlrError {
  let mut surface = S3::of_face(f)
  let analytic = match ball_sphere(f) {
    Some(sphere) => sphere
    None => {
      // A flat spline patch is a plane: trimmed and intersected as one.
      if surface.flat(1.0e-9) is Some(plane) {
        surface = plane
      }
      surface.analytic(1.0e-9)
    }
  }
  // Recognised spline surfaces are trimmed and intersected in their own analytic chart.
  if surface is Nurbs(_) {
    let axis = match analytic {
      Cylinder(p~, a~, ..) => Some((p, a))
      Cone(apex~, a~, ..) => Some((apex, a))
      _ => None
    }
    let used = uses(f).filter_map(u => curves.get(u.0))
    let h = match axis {
      Some((p, a)) => {
        let mut lo = MAX
        let mut hi = -MAX
        for c in used {
          let (t0, t1) = c.domain()
          for i in 0..<=64 {
            let q = c.at(t0 + (t1 - t0) * i.to_double() / 64.0)
            lo = (q - p).dot(a).fmin(lo)
            hi = (q - p).dot(a).fmax(hi)
          }
        }
        // Generous: the chart only has to contain the face; the trim bounds it exactly.
        let pad = 0.01 * (hi - lo).abs() + 1.0e-6
        (lo - pad, hi + pad)
      }
      None => (0.0, 0.0)
    }
    let toward = match analytic {
      Sphere(c~, ..) => {
        let mut sum = vec3_zero
        for u in used {
          let (t0, t1) = u.domain()
          sum = sum + u.at(0.5 * (t0 + t1))
        }
        let n = @cmp.maximum(used.length(), 1).to_double()
        vec3(sum.x / n, sum.y / n, sum.z / n) - c
      }
      _ => vec3_zero
    }
    if S3::from_analytic(analytic, h, toward) is Some(chart) {
      surface = chart
    }
  }
  // A freeform patch that is a revolution is charted as one: its silhouettes are then traced along
  // its profile, not on a grid. It stays freeform.
  if analytic is Other &&
    surface is Nurbs(n) &&
    n.revolution(1.0e-9) is Some(rev) {
    surface = Rev(rev)
  }
  (surface, analytic)
}

///|
/// What an edge with curve `c` is, from the faces using it (`list`, one entry per use).
fn kind_of(
  c : C3,
  list : Array[Int32],
  surfaces : Array[(S3, AnalyticSurface)],
) -> EdgeKind {
  let distinct = list.copy()
  distinct.sort()
  distinct.dedup()
  if list.length() >= 2 && distinct.length() == 1 {
    // A face's own seam is a crease where its two sides meet at an angle there.
    return match surfaces.get(distinct[0]) {
      Some((s, _)) if seam_is_a_crease(s, c) => Sharp
      _ => Seam
    }
  }
  guard distinct is [f1, f2] else { return Sharp }
  let (s1, a1) = surfaces[f1]
  let (s2, a2) = surfaces[f2]
  if same_analytic(a1, a2, 1.0e-9) {
    return Seam
  }
  let (t0, t1) = c.domain()
  let parallel = [0.25, 0.5, 0.75].all(k => {
    let m = c.at(t0 + (t1 - t0) * k)
    let normal = (s : S3) => s.inverse(m, None).bind(uv => s.normal(uv))
    match (normal(s1), normal(s2)) {
      (Some(a), Some(b)) => a.cross(b).len() < 1.0e-6
      _ => false
    }
  })
  if parallel {
    Tangent
  } else {
    Sharp
  }
}

///|
/// The kind and size of a quadric or torus: only surfaces of one kind whose size agrees can be one.
fn AnalyticSurface::size(self : AnalyticSurface) -> (Int32, Double)? {
  match self {
    Cylinder(r~, ..) => Some((0, r))
    Cone(half~, ..) => Some((1, half))
    Sphere(r~, ..) => Some((2, r))
    Torus(major~, ..) => Some((3, major))
    Plane | Other => None
  }
}

///|
/// Per face, the faces on the same quadric or torus.
fn surface_groups(
  analytics : Array[AnalyticSurface],
) -> Array[Array[Int32]] raise HlrError {
  let sorted : Array[(Int32, Double, Int32)] = []
  for j, a in analytics {
    if a.size() is Some((k, v)) {
      sorted.push((k, v, j))
    }
  }
  stable_sort(sorted, (a, b) => {
    let c = a.0.compare(b.0)
    if c != 0 {
      c
    } else {
      total_cmp(a.1, b.1)
    }
  })
  let mut compared = 0
  let groups = []
  for i, analytic in analytics {
    let group = [i]
    if analytic.size() is Some((kind, v)) {
      // Wider than any match allows.
      let reach = 2.0e-9 * v.abs().fmax(1.0)
      let first = partition_point(sorted[:], c => {
        c.0 < kind || (c.0 == kind && c.1 < v - reach)
      })
      for k in first..<sorted.length() {
        let (kd, size, j) = sorted[k]
        if !(kd == kind && size <= v + reach) {
          break
        }
        compared += 1
        if compared > 50_000_000 {
          raise Budget("surface group")
        }
        if j != i && same_analytic(analytic, analytics[j], 1.0e-9) {
          group.push(j)
        }
      }
    }
    group.sort()
    groups.push(group)
  }
  groups
}

///|
/// The body prepared, or `None` before the trims when `stop_at_freeform` and a face is freeform.
fn prepare_until(
  b : HlrBody,
  opts : Options,
  stop_at_freeform : Bool,
) -> Prepared? raise HlrError {
  if !(opts.trim_samples >= 1 && opts.trim_samples <= MAX_TRIM_SAMPLES) {
    raise Invalid("trim samples")
  }
  if !b.faces.all(f => f.bound >= 0.0 && finite(f.bound)) {
    raise Invalid("face bound")
  }
  // The body moved to its own centre: rounding in ray and inversion formulas grows with the
  // coordinates, and a part may be modelled far from the origin.
  let offset = b.anchor()
  let b = b.moved(vec3(-offset.x, -offset.y, -offset.z))
  let curves = []
  for e in b.edges {
    curves.push(C3::of_edge(e))
  }
  let shapes = curves.map(c => c.0)
  let users : Array[Array[Int32]] = Array::makei(b.edges.length(), _ => [])
  let surfaces = []
  let freeform_faces = []
  for fi, f in b.faces {
    let (surface, analytic) = charted(f, shapes)
    for u in uses(f) {
      if users.get(u.0) is Some(list) {
        list.push(fi)
      }
    }
    if analytic is Other {
      freeform_faces.push(fi)
    }
    surfaces.push((surface, analytic))
  }
  let edges = curves.mapi((ei, c) => {
    let list = users[ei]
    let kind = kind_of(c.0, list, surfaces)
    { curve: c.0, acc: c.1, faces: list, kind, ranges: None, }
  })
  let groups = surface_groups(surfaces.map(s => s.1))
  if stop_at_freeform && !freeform_faces.is_empty() {
    return None
  }
  let closed = !users.is_empty() && users.all(u => u.length() == 2)
  let unsupported_trims = []
  let faces = []
  let mut lo = vec3(MAX, MAX, MAX)
  let mut hi = vec3(-MAX, -MAX, -MAX)
  let far = offset.x.abs().fmax(offset.y.abs()).fmax(offset.z.abs())
  for fi, f in b.faces {
    let (surface, analytic) = surfaces[fi]
    let trim = Trim::new(f, shapes, surface, opts.trim_samples)
    if trim.unsupported is Some(why) {
      unsupported_trims.push((fi, why))
    }
    let mut flo = trim.lo
    let mut fhi = trim.hi
    // Curved faces can bulge past their boundary: bound them by the whole surface's box.
    if !(surface is Plane(..)) && surface.bound() is Some((blo, bhi)) {
      flo = flo.min(blo)
      fhi = fhi.max(bhi)
    }
    // Every face is padded, planes too: a box flat along the normal would cull the plane's own hit.
    let pad = (fhi - flo).len() * 1.0e-6 + 1.0e-12 * far
    let pad = vec3(pad, pad, pad)
    flo = flo - pad
    fhi = fhi + pad
    lo = lo.min(flo)
    hi = hi.max(fhi)
    faces.push({
      surface,
      analytic,
      group: groups[fi],
      trim,
      lo: flo,
      hi: fhi,
      freeform: analytic is Other,
      bound: f.bound,
    })
  }
  if faces.is_empty() || !finite3(lo) || !finite3(hi) {
    raise Invalid("empty or unbounded body")
  }
  Some({
    edges,
    faces,
    offset,
    outline_clips: [],
    lo,
    hi,
    closed,
    freeform_faces,
    unsupported_trims,
  })
}
