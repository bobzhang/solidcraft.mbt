// Ported from crates/kernel-solidcore/src/continuity.rs, crates/kernel-api/src/continuity.rs and
// solidcore-kernel/src/eval/normal_section.rs: how smoothly the two faces at an edge meet.

///|
/// What still counts as meeting: the gap in mm, the angle in degrees, and the jumps of the
/// curvature (1/mm), of its change (1/mm²) and of that change's change (1/mm³).
pub(all) struct SeamLimits {
  gap : Double
  angle : Double
  curvature : Double
  change : Double
  rate : Double
}

///|
pub fn SeamLimits::usual() -> SeamLimits {
  { gap: 1.0e-3, angle: 1.0, curvature: 1.0e-2, change: 1.0e-3, rate: 1.0e-4, }
}

///|
/// The worst value along an edge, where, and how far along it, 0 to 1.
pub struct Worst {
  value : Double
  at : @values.Vec3
  along : Double
}

///|
/// What an edge between two faces is, the best first.
#derive(Eq, @debug.Debug)
pub(all) enum Verdict {
  Smooth
  CurvatureJump
  Sharp
  Gap
}

///|
/// An edge measured.
pub struct Seam {
  edge : Int32
  length : Double
  points : Array[@values.Vec3]
  /// The gap, the angle and the jumps of the curvature, its change and that change's change, in
  /// the units of `SeamLimits`.
  worst : Array[Worst]
  /// The same five at each of `points`, with how far along the edge it is.
  stations : Array[(Double, Array[Double])]
  /// The highest order met: 0 the place, 1 the tangent, 2 the curvature, 3 its change, 4 that
  /// change's change; none where the faces do not meet.
  order : Int32?
  verdict : Verdict
}

///|
pub struct Seams {
  seams : Array[Seam]
  /// Edges that are not between two faces, or past what one call measures.
  skipped : Int32
  /// Edges on which nothing could be measured.
  unmeasured : Int32
}

///|
/// A face's surface, which way is out, and the trims of the edge on it to look from.
priv struct Side {
  surf : Surf
  out : Double
  starts : Array[((Double, Double), @values.Vec3)]
}

///|
/// The two faces of an edge; none for an edge of one face, or of three.
fn sides(edge : @brep.Edge) -> (Int32, Int32)? {
  let mut a = -1
  let mut b = -1
  for u in edge.uses {
    if a == -1 || u.face == a {
      a = u.face
    } else if b == -1 || u.face == b {
      b = u.face
    } else {
      return None
    }
  }
  if b == -1 {
    None
  } else {
    Some((if a < b { a } else { b }, if a < b { b } else { a }))
  }
}

///|
/// Measures the edges between two faces, or only `edges`, at `samples` places along each.
pub fn continuity(
  body : @brep.Brep,
  edges~ : Array[Int32] = [],
  samples~ : Int32 = 33,
  limits~ : SeamLimits = SeamLimits::usual(),
) -> Seams raise Refused {
  if samples < 3 || samples > 257 {
    raise Refused("An edge is measured at 3 to 257 places.")
  }
  let allowed = [
    limits.gap,
    limits.angle,
    limits.curvature,
    limits.change,
    limits.rate,
  ]
  if !allowed.iter().all(x => x >= 0.0 && x < 1.0e9) {
    raise Refused("Each tolerance must be 0 or more.")
  }
  if body.faces.length() > 50000 {
    raise Refused("The body has more than 50000 faces.")
  }
  if body.edges.length() > 4096 {
    raise Refused("The body has more than 4096 edges.")
  }
  let mut skipped = 0
  let chosen : Array[Int32] = []
  if edges.is_empty() {
    for i in 0..<body.edges.length() {
      if sides(body.edges[i]) is Some(_) {
        chosen.push(i)
      } else {
        skipped += 1
      }
    }
  } else {
    for i in edges {
      guard body.edges.get(i) is Some(e) else {
        raise Refused("The body has no edge \{i}.")
      }
      if sides(e) is None {
        raise Refused("That edge is not between two faces.")
      }
      if !chosen.contains(i) {
        chosen.push(i)
      }
    }
    chosen.sort()
  }
  let outward : Map[Int32, Bool] = Map([])
  for shell in body.shells {
    if shell is Faces(faces~, ..) {
      for f in faces {
        if !outward.contains(f.face) {
          outward[f.face] = f.forward
        }
      }
    }
  }
  let seams = []
  let mut unmeasured = 0
  let mut left = 200000
  for i in chosen {
    guard sides(body.edges[i]) is Some((a, b)) else { continue }
    if left < samples {
      skipped += 1
      continue
    }
    left -= samples
    let side = (face : Int32) => {
      Side::of(body, i, face, outward.get(face).unwrap_or(true))
    }
    let seam = measured(body, i, side(a), side(b), samples, allowed) catch {
      _ => None
    }
    match seam {
      Some(seam) => seams.push(seam)
      None => unmeasured += 1
    }
  }
  { seams, skipped, unmeasured, }
}

///|
fn Side::of(
  body : @brep.Brep,
  edge : Int32,
  face : Int32,
  outward : Bool,
) -> Side raise Refused {
  let f = body.faces[face]
  let surf = Surf::of(f)
  let starts = []
  for wire in f.loops {
    guard wire is Edges(edges~) else { continue }
    for e in edges {
      if e.edge != edge {
        continue
      }
      let trim = Trim::of(e.pcurve)
      let (a, b) = (trim.knots[trim.degree], trim.knots[trim.points.length()])
      for k in 0..<=32 {
        let uv = trim.at(a + (b - a) * k.to_double() / 32.0)
        if surf.partials(uv.0, uv.1, 0) is Some(d) {
          starts.push((uv, d[0][0]))
        }
      }
    }
  }
  { surf, out: if outward { 1.0 } else { -1.0 }, starts, }
}

///|
/// The place on the surface nearest to `p`, its outward normal, and the derivatives there.
fn Side::foot(
  self : Side,
  p : @values.Vec3,
) -> (@values.Vec3, @values.Vec3, Array[Array[@values.Vec3]])? {
  let mut near = None
  let mut best = 1.0 / 0.0
  for s in self.starts {
    let d = (s.1 - p).len()
    if d < best {
      best = d
      near = Some(s.0)
    }
  }
  guard near is Some(near) &&
    self.surf.nearest(p, near) is Some((u, v)) &&
    self.surf.partials(u, v, ORDER) is Some(d) &&
    d[1][0].cross(d[0][1]).scale(self.out).normalized() is Some(n) else {
    return None
  }
  Some((d[0][0], n, d))
}

///|
fn measured(
  body : @brep.Brep,
  index : Int32,
  a : Side,
  b : Side,
  samples : Int32,
  allowed : Array[Double],
) -> Seam? raise Refused {
  let edge = body.edges[index]
  let curve = edge.parameters()
  let (t0, t1) = edge.interval
  let points = []
  let stations = []
  let worst : Array[Worst?] = Array::make(5, None)
  for k in 0..<samples {
    let along = k.to_double() / (samples - 1).to_double()
    guard curve_jet(curve, t0 + (t1 - t0) * along) is Some((at, d1, _)) &&
      at.is_finite() &&
      d1.normalized() is Some(tangent) &&
      station(at, tangent, a, b) is Some(values) else {
      continue
    }
    points.push(at)
    stations.push((along, values))
    for i in 0..<5 {
      if values[i].is_finite() && !(worst[i] is Some(w) && values[i] <= w.value) {
        worst[i] = Some({ value: values[i], at, along, })
      }
    }
  }
  let worst = worst.filter_map(w => w)
  if worst.length() < 5 {
    return None
  }
  let mut met = 0
  while met < 5 && worst[met].value <= allowed[met] {
    met += 1
  }
  let mut length = 0.0
  for i in 1..<points.length() {
    length += (points[i] - points[i - 1]).len()
  }
  let verdict = match met {
    0 => Gap
    1 => Sharp
    2 => CurvatureJump
    _ => Smooth
  }
  let order = if met == 0 { None } else { Some(met - 1) }
  Some({ edge: index, length, points, worst, stations, order, verdict, })
}

///|
fn station(
  at : @values.Vec3,
  tangent : @values.Vec3,
  a : Side,
  b : Side,
) -> Array[Double]? {
  guard a.foot(at) is Some((qa, na, da)) &&
    b.foot(at) is Some((qb, nb, db)) &&
    normal_section(da, na, na.cross(tangent)) is Some(ja) &&
    normal_section(db, nb, nb.cross(tangent)) is Some(jb) else {
    return None
  }
  // Where the outward normals are opposed, at a knife edge, the second face's normal and its way
  // across both turn round, and with them the sign of its curvature and of every other
  // derivative.
  let opposed = na.dot(nb) < 0.0
  let jump = (k : Int32) => {
    let turn = if opposed && k % 2 == 0 { -1.0 } else { 1.0 }
    (ja[k] - turn * jb[k]).abs()
  }
  Some([
    (qa - qb).len(),
    @det.acos(na.dot(nb).fmax(-1.0).fmin(1.0)) * 180.0 / 3.141592653589793,
    jump(0),
    jump(1),
    jump(2),
  ])
}

///|
/// The curvature of the curve a plane through the normal and `direction` cuts from the surface,
/// and its first two derivatives by length. The surface's height over the tangent plane is
/// expanded along that curve, order by order.
fn normal_section(
  d : Array[Array[@values.Vec3]],
  normal : @values.Vec3,
  direction : @values.Vec3,
) -> Array[Double]? {
  let cut = direction.cross(normal)
  let (ru, rv) = (d[1][0], d[0][1])
  let (m11, m12, m21, m22) = (
    ru.dot(direction),
    rv.dot(direction),
    ru.dot(cut),
    rv.dot(cut),
  )
  let det = m11 * m22 - m12 * m21
  let scale = ru.len() * rv.len()
  if !(det.abs() > 1.0e-12 * scale && scale.is_finite()) {
    return None
  }
  let du = Array::make(ORDER + 1, 0.0)
  let dv = Array::make(ORDER + 1, 0.0)
  let height = Array::make(ORDER + 1, 0.0)
  for k in 1..<=ORDER {
    // The terms of the second order and up reach x^k only through the numbers below k.
    let (pu, pv) = (powers(du), powers(dv))
    let mut rest = @values.vec3(0.0, 0.0, 0.0)
    for i in 0..<=ORDER {
      for j in 0..<=(ORDER - i) {
        if i + j >= 2 {
          let mut term = 0.0
          for n in 0..<=k {
            term += pu[i][n] * pv[j][k - n]
          }
          rest = rest + d[i][j].scale(term / (factorial(i) * factorial(j)))
        }
      }
    }
    let r1 = (if k == 1 { 1.0 } else { 0.0 }) - rest.dot(direction)
    let r2 = -rest.dot(cut)
    du[k] = (r1 * m22 - m12 * r2) / det
    dv[k] = (m11 * r2 - r1 * m21) / det
    height[k] = rest.dot(normal)
  }
  let curvature = 2.0 * height[2]
  let out = [
    curvature,
    6.0 * height[3],
    24.0 * height[4] - 3.0 * curvature * curvature * curvature,
  ]
  if out.iter().all(x => x.is_finite()) {
    Some(out)
  } else {
    None
  }
}

///|
/// The powers 0 to 4 of a series, up to its fourth term.
fn powers(s : Array[Double]) -> Array[Array[Double]] {
  let out = [[1.0, 0.0, 0.0, 0.0, 0.0]]
  for k in 1..<=ORDER {
    let next = Array::make(ORDER + 1, 0.0)
    for i in 0..<=ORDER {
      for j in 0..<=(ORDER - i) {
        next[i + j] += out[k - 1][i] * s[j]
      }
    }
    out.push(next)
  }
  out
}

///|
fn factorial(n : Int32) -> Double {
  let mut out = 1.0
  for k in 2..<=n {
    out *= k.to_double()
  }
  out
}
