// Ported from untessellator-rs v0.4.0 (commit 5934bc11), brep.rs, as it is in SolidCraft's
// crates/feature-mesh-fit. MIT: see LICENSE-MIT and LICENSE-UNTESSELLATOR in this folder.
//
// Where two surfaces meet, and points on them.

///|
/// The point nearest `from` that is on all the surfaces to within `tol`; none when they don't
/// meet within `reach` of it.
fn snap(
  from : Vec3,
  on : Array[Surface],
  tol : Double,
  reach : Double,
) -> Vec3? {
  let worst = (x : Vec3) => {
    let mut d = 0.0
    for s in on {
      d = most(d, s.distance(x).abs())
    }
    d
  }
  let mut x = from
  let mut now = worst(x)
  for _ in 0..<50 {
    if !(now > 1.0e-6 * tol) {
      break
    }
    let d = on.map(s => s.distance(x))
    let n = on.map(s => s.normal(x))
    let mut step = vec3_zero
    if n.length() <= 3 {
      let m = zeros(n.length(), n.length() + 1)
      for i in 0..<n.length() {
        for j in 0..<n.length() {
          m[i][j] = dot(n[i], n[j]) + (if i == j { 1.0e-12 } else { 0.0 })
        }
        m[i][n.length()] = d[i]
      }
      guard solve_scaled(m, n.length()) is Some(y) else { break }
      for i in 0..<n.length() {
        step = step - n[i].scale(y[i])
      }
    } else {
      let a = zeros(3, 3)
      let r : FixedArray[Double] = [0.0, 0.0, 0.0]
      for i in 0..<3 {
        a[i][i] = 1.0e-12
      }
      for k, one in n {
        let row : FixedArray[Double] = [one.x, one.y, one.z]
        for i in 0..<3 {
          r[i] -= row[i] * d[k]
          for j in 0..<3 {
            a[i][j] += row[i] * row[j]
          }
        }
      }
      guard solve3(a, r) is Some(y) else { break }
      step = y
    }
    let mut halvings = 0
    while halvings <= 40 && !(worst(x + step) < now) {
      halvings += 1
      step = step.scale(0.5)
    }
    if halvings > 40 {
      break
    }
    x = x + step
    now = worst(x)
  }
  if is_finite_point(x) && now <= tol && norm(x - from) <= reach {
    Some(x)
  } else {
    None
  }
}

///|
fn is_finite_point(p : Vec3) -> Bool {
  @values.is_finite(p.x) && @values.is_finite(p.y) && @values.is_finite(p.z)
}

///|
/// Points along an edge on both surfaces, with more between where a chord strays from one.
fn refine_edge(
  p : Array[Vec3],
  on : Array[Surface],
  tol : Double,
) -> Array[Vec3]? {
  let out = [p[0]]
  for i in 1..<p.length() {
    if !split_chord(p[i - 1], p[i], on, tol, 12, out) {
      return None
    }
  }
  Some(out)
}

///|
fn split_chord(
  a : Vec3,
  b : Vec3,
  on : Array[Surface],
  tol : Double,
  depth : Int32,
  out : Array[Vec3],
) -> Bool {
  let m = (a + b).scale(0.5)
  if on.all(s => s.distance(m).abs() <= tol) {
    out.push(b)
    return true
  }
  if depth == 0 {
    return false
  }
  guard snap(m, on, tol, most(0.25 * norm(b - a), 100.0 * tol)) is Some(m) else {
    return false
  }
  split_chord(a, m, on, tol, depth - 1, out) &&
  split_chord(m, b, on, tol, depth - 1, out)
}

///|
/// A line or circle where two surfaces meet.
priv enum Meeting {
  Line(at~ : Vec3, dir~ : Vec3)
  Circle(centre~ : Vec3, axis~ : Vec3, radius~ : Double)
}

///|
/// A surface cut by a plane: a point and direction, or a centre and radius.
priv enum Section {
  Straight((Double, Double), (Double, Double))
  Round((Double, Double), Double)
}

///|
/// It through both points: as it is, or moved to them.
fn Meeting::through(
  self : Meeting,
  a : Vec3,
  b : Vec3,
  tol : Double,
) -> Meeting? {
  let on = (m : Meeting) => {
    norm(m.nearest(a) - a) <= tol && norm(m.nearest(b) - b) <= tol
  }
  if on(self) {
    return Some(self)
  }
  let moved = match self {
    Line(dir~, ..) => Meeting::Line(at=a, dir~)
    Circle(centre~, axis~, ..) => {
      let up = 0.5 * (dot(a - centre, axis) + dot(b - centre, axis))
      let centre = centre + axis.scale(up)
      Meeting::Circle(
        centre~,
        axis~,
        radius=0.5 *
          (norm(radial(a, centre, axis)) + norm(radial(b, centre, axis))),
      )
    }
  }
  if on(moved) {
    Some(moved)
  } else {
    None
  }
}

///|
fn Meeting::nearest(self : Meeting, q : Vec3) -> Vec3 {
  match self {
    Line(at~, dir~) => at + dir.scale(dot(q - at, dir))
    Circle(centre~, axis~, radius~) => {
      let r = radial(q, centre, axis)
      let u = if norm(r) > 1.0e-300 { normalize(r) } else { perp(axis) }
      centre + u.scale(radius)
    }
  }
}

///|
/// The line or circle where two surfaces meet along the points: surfaces round one axis meet in
/// circles, surfaces along one direction in lines. Those that only touch too, as fillets do.
fn meeting(a : Surface, b : Surface, p : Array[Vec3], tol : Double) -> Meeting? {
  let mut sum = vec3_zero
  for q in p {
    sum = sum + q
  }
  let mean = sum.scale(1.0 / p.length().to_double())
  let mut extent = 1000.0 * tol
  for q in p {
    extent = most(extent, norm(q - mean))
  }
  let found = match round_meeting(a, b, mean, tol, extent) {
    None => straight_meeting(a, b, mean, tol, extent)
    some => some
  }
  guard found is Some(m) && p.all(q => norm(m.nearest(q) - q) <= 100.0 * tol) else {
    return None
  }
  Some(m)
}

///|
fn round_meeting(
  a : Surface,
  b : Surface,
  mean : Vec3,
  tol : Double,
  extent : Double,
) -> Meeting? {
  let axis_of = (s : Surface) => {
    match s {
      Cylinder(axis~, point~, ..) => Some((point, axis))
      Cone(axis~, apex~, ..) => Some((apex, axis))
      Torus(axis~, center~, ..) => Some((center, axis))
      _ => None
    }
  }
  let (o, axis) = match (axis_of(a), axis_of(b)) {
    (Some(x), _) | (None, Some(x)) => x
    _ =>
      match (a, b) {
        (Plane(normal~, ..), Sphere(center~, ..))
        | (Sphere(center~, ..), Plane(normal~, ..)) => (center, normal)
        (Sphere(center=c, ..), Sphere(center=d, ..)) => (c, normalize(d - c))
        _ => return None
      }
  }
  if !is_finite_point(axis) {
    return None
  }
  let parallel = (u : Vec3) => norm(cross(u, axis)) * extent <= tol
  let on_axis = (q : Vec3) => norm(radial(q, o, axis)) <= tol
  let height = (q : Vec3) => dot(q - o, axis)
  // The surface's outline in height and radius.
  let outline = (s : Surface) => {
    match s {
      Plane(origin~, normal~) if parallel(normal) =>
        Some(Section::Straight((height(origin), 0.0), (0.0, 1.0)))
      Cylinder(axis=u, point~, radius~) if parallel(u) && on_axis(point) =>
        Some(Straight((0.0, radius), (1.0, 0.0)))
      Cone(axis=u, apex~, half_angle~) if parallel(u) && on_axis(apex) => {
        let sign = if dot(u, axis) < 0.0 { -1.0 } else { 1.0 }
        Some(
          Straight(
            (height(apex), 0.0),
            (sign * @det.cos(half_angle), @det.sin(half_angle)),
          ),
        )
      }
      Sphere(center~, radius~) if on_axis(center) =>
        Some(Round((height(center), 0.0), radius))
      Torus(axis=u, center~, major~, minor~) if parallel(u) && on_axis(center) =>
        Some(Round((height(center), major), minor))
      _ => None
    }
  }
  guard outline(a) is Some(pa) && outline(b) is Some(pb) else { return None }
  let near = (height(mean), norm(radial(mean, o, axis)))
  guard meet(pa, pb, near, tol) is Some((z, r)) && r > tol else { return None }
  Some(Meeting::Circle(centre=o + axis.scale(z), axis~, radius=r))
}

///|
fn straight_meeting(
  a : Surface,
  b : Surface,
  mean : Vec3,
  tol : Double,
  extent : Double,
) -> Meeting? {
  let dir = match (a, b) {
    (Cylinder(axis~, ..), _) | (_, Cylinder(axis~, ..)) => axis
    (Plane(normal=n, ..), Plane(normal=m, ..)) => normalize(cross(n, m))
    _ => return None
  }
  if !is_finite_point(dir) {
    return None
  }
  let u = perp(dir)
  let v = cross(dir, u)
  let flat = (q : Vec3) => (dot(q - mean, u), dot(q - mean, v))
  let section = (s : Surface) => {
    match s {
      Plane(origin~, normal~) if dot(normal, dir).abs() * extent <= tol => {
        let along = normalize(cross(normal, dir))
        Some(Section::Straight(flat(origin), (dot(along, u), dot(along, v))))
      }
      Cylinder(axis~, point~, radius~) if norm(cross(axis, dir)) * extent <= tol =>
        Some(Round(flat(point), radius))
      _ => None
    }
  }
  guard section(a) is Some(pa) &&
    section(b) is Some(pb) &&
    meet(pa, pb, (0.0, 0.0), tol) is Some((x, y)) else {
    return None
  }
  Some(Meeting::Line(at=mean + (u.scale(x) + v.scale(y)), dir~))
}

///|
/// Where two sections meet, nearest `near`; where they only just touch or miss, that point.
fn meet(
  a : Section,
  b : Section,
  near : (Double, Double),
  tol : Double,
) -> (Double, Double)? {
  let far = (p : (Double, Double)) => @det.hypot(p.0 - near.0, p.1 - near.1)
  let nearer = (p, q) => if far(p) <= far(q) { p } else { q }
  match (a, b) {
    (Straight(p, d), Straight(q, e)) => {
      let den = d.0 * e.1 - d.1 * e.0
      if den.abs() < 1.0e-12 {
        return None
      }
      let t = ((q.0 - p.0) * e.1 - (q.1 - p.1) * e.0) / den
      Some((p.0 + t * d.0, p.1 + t * d.1))
    }
    (Straight(p, d), Round(c, r)) | (Round(c, r), Straight(p, d)) => {
      let t = (c.0 - p.0) * d.0 + (c.1 - p.1) * d.1
      let foot = (p.0 + t * d.0, p.1 + t * d.1)
      let h = @det.hypot(c.0 - foot.0, c.1 - foot.1)
      if h > r + tol {
        return None
      }
      let s = if r - h <= tol { 0.0 } else { (r * r - h * h).sqrt() }
      Some(
        nearer(
          (foot.0 + s * d.0, foot.1 + s * d.1),
          (foot.0 - s * d.0, foot.1 - s * d.1),
        ),
      )
    }
    (Round(c, r), Round(e, q)) => {
      let dx = e.0 - c.0
      let dy = e.1 - c.1
      let d = @det.hypot(dx, dy)
      if d < 1.0e-12 {
        return None
      }
      let a = (r * r - q * q + d * d) / (2.0 * d)
      let touching = (d - (r + q)).abs() <= tol ||
        (d - (r - q).abs()).abs() <= tol
      if !touching && (d > r + q || d < (r - q).abs()) {
        return None
      }
      let h = if touching { 0.0 } else { most(r * r - a * a, 0.0).sqrt() }
      let x = c.0 + a * dx / d
      let y = c.1 + a * dy / d
      Some(
        nearer(
          (x - h * dy / d, y + h * dx / d),
          (x + h * dy / d, y - h * dx / d),
        ),
      )
    }
  }
}
