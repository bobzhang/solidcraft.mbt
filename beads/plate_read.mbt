// What two plates show of the groove between them (`read_plate`, `plate_levels`, `arrow_up`,
// `groove_sides` and `plate` of the original's weld_build.rs), for plates that run straight.

///|
/// How near the other plate a groove face must come.
const GROOVE_REACH = 60.0

///|
/// The sine of the lean at which a flat groove face still stands square to its plate.
const SQUARE_FACE = 0.02

///|
/// What one plate shows of a groove.
priv struct PlateRead {
  /// Each groove face, with its edges' points and how far each is from the other plate.
  gap : Array[(Int32, Array[(Vec3, Double)])]
  /// The faces beside them but for the plate's ends: the normal, how wide the groove is where they
  /// meet, and the middle.
  beside : Array[(Int32, Vec3, Double, Vec3)]
  /// Each flat groove face, its normal and a point of it.
  flat : Array[(Int32, Vec3, Vec3)]
}

///|
/// A plate's outer face on one side, and its groove faces from there.
priv struct GrooveSide {
  outer : Int32
  faces : Array[Int32]
}

///|
fn Part::areas(self : Part) -> Array[Double] raise Refusal {
  let mesh = made(() => @tess.tessellate(self.brep, Display(Normal)))
  let areas = Array::make(self.brep.faces.length(), 0.0)
  for k, t in mesh.triangles {
    let a = mesh.positions[t.0]
    let (b, c) = (mesh.positions[t.1], mesh.positions[t.2])
    areas[mesh.face_of_triangle[k]] += length(cross(b - a, c - a)) / 2.0
  }
  areas
}

///|
/// The two largest faces: a plate's sides. Of equal ones, the first.
fn Part::two_largest(self : Part) -> Array[Int32] raise Refusal {
  let areas = self.areas()
  let out = []
  for _ in 0..<areas.length().min(2) {
    let mut best = -1
    for f, area in areas {
      if !out.contains(f) && (best < 0 || area > areas[best] * (1.0 + 1.0e-9)) {
        best = f
      }
    }
    out.push(best)
  }
  out
}

///|
/// The points of an edge that are measured: of a curved one's many, nine spread along it.
fn sampled(points : Array[Vec3]) -> Array[Vec3] {
  let n = points.length()
  if n <= EDGE_SAMPLES {
    points
  } else {
    Array::makei(EDGE_SAMPLES, k => points[k * (n - 1) / (EDGE_SAMPLES - 1)])
  }
}

///|
fn mean(points : Array[Vec3]) -> Vec3? {
  if points.is_empty() {
    None
  } else {
    Some(
      points
      .fold(init=vec3(0.0, 0.0, 0.0), (a, b) => a + b)
      .scale(1.0 / points.length().to_double()),
    )
  }
}

///|
/// The groove faces of a plate across from `other`: those joined to the one nearest it that look
/// towards it, are none of the plate's sides and don't reach its far end. `None` where it shows
/// none.
fn read_plate(body : Part, other : Part) -> PlateRead? raise Refusal {
  let edges = body.edges()
  let count = body.brep.faces.length()
  let measured = []
  for e in edges {
    let line = []
    for p in sampled(e.1) {
      line.push((p, other.distance(p, 1.0e9)))
    }
    measured.push(line)
  }
  let points : Array[Array[(Vec3, Double)]] = Array::makei(count, _ => [])
  for i, e in edges {
    for f in e.0 {
      points[f].append(measured[i])
    }
  }
  let middle = (f : Int32) => mean(points[f].map(p => p.0))
  let at_face = (f : Int32) => {
    match middle(f) {
      Some(m) if body.on(f, m, GROOVE_REACH) is Some(found) => Some(found)
      _ =>
        match points[f].get(0) {
          Some((p, _)) => body.on(f, p, TOUCH)
          None => None
        }
    }
  }
  let sides = body.two_largest()
  // how far the plate reaches from the other one
  let mut far = 0.0
  for line in points {
    for p in line {
      if p.1 < @double.infinity {
        far = far.max(p.1)
      }
    }
  }
  for f in sides {
    if at_face(f) is Some((v, _)) {
      far = far.max(other.distance(v, 1.0e9))
    }
  }
  let margin = (0.02 * far).max(0.5)
  // those that look at the other plate, and those that lie against it: a closed root, through
  // which the faces above and below it are joined
  let fitting = []
  let closed = []
  for f in 0..<count {
    if sides.contains(f) || points[f].is_empty() {
      continue
    }
    let reach = points[f].fold(init=@double.neg_infinity, (a, p) => a.max(p.1))
    let nearest = points[f].fold(init=@double.infinity, (a, p) => a.min(p.1))
    guard reach < far - margin &&
      nearest <= GROOVE_REACH &&
      at_face(f) is Some((v, n)) else {
      continue
    }
    let d = other.distance(v, 1.0e9)
    if d <= TOUCH {
      closed.push(f)
    } else {
      let step = 0.5 * d.min(1.0)
      if other.distance(v + n.scale(step), 1.0e9) < d - 0.05 * step {
        fitting.push(f)
      }
    }
  }
  let mut start = -1
  let mut least = @double.infinity
  for f in fitting {
    let d = points[f].fold(init=@double.infinity, (a, p) => a.min(p.1))
    if start < 0 || d < least {
      start = f
      least = d
    }
  }
  if start < 0 {
    return None
  }
  let faces = [start]
  let mut at = 0
  while at < faces.length() {
    let f = faces[at]
    at += 1
    for e in edges {
      if e.0.contains(f) {
        for g in e.0 {
          if (fitting.contains(g) || closed.contains(g)) && !faces.contains(g) {
            faces.push(g)
          }
        }
      }
    }
  }
  faces.retain(f => fitting.contains(f))
  // the joint runs from end to end of their longest edge
  let mut longest = -1.0
  let mut run = vec3(0.0, 0.0, 0.0)
  for e in edges {
    if e.1 is [first, .., last] && e.0.any(f => faces.contains(f)) {
      let mut long = 0.0
      for k in 1..<e.1.length() {
        long += length(e.1[k] - e.1[k - 1])
      }
      if long >= longest {
        longest = long
        run = last - first
      }
    }
  }
  guard unit(run) is Some(along) else {
    uncovered("a butt weld of round parts")
  }
  let beside = []
  for f in 0..<count {
    if faces.contains(f) || closed.contains(f) {
      continue
    }
    let shared = []
    for i, e in edges {
      if e.0.contains(f) && e.0.any(g => faces.contains(g)) {
        shared.append(measured[i].map(p => p.1))
      }
    }
    guard !shared.is_empty() &&
      middle(f) is Some(m) &&
      at_face(f) is Some((_, n)) &&
      dot(n, along).abs() < 0.5 else {
      continue
    }
    let wide = shared.fold(init=0.0, (a, b) => a + b) /
      shared.length().to_double()
    beside.push((f, n, wide, m))
  }
  let flat = []
  for f in faces {
    if body.flat(f) && at_face(f) is Some((v, n)) {
      flat.push((f, n, v))
    }
  }
  Some({ gap: faces.map(f => (f, points[f])), beside, flat, })
}

///|
/// A plate's groove faces by level along `up`: those opening up, those where the plate comes
/// nearest the other one, and those opening down.
fn PlateRead::levels(
  self : PlateRead,
  up : Vec3,
) -> (Array[Int32], Array[Int32], Array[Int32]) {
  let mut nearest = @double.infinity
  for face in self.gap {
    for p in face.1 {
      nearest = nearest.min(p.1)
    }
  }
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for face in self.gap {
    for p in face.1 {
      if p.1 <= nearest + 0.05 {
        lo = lo.min(dot(p.0, up))
        hi = hi.max(dot(p.0, up))
      }
    }
  }
  let top = []
  let root = []
  let bottom = []
  for face in self.gap {
    let (f, points) = face
    let mut min = @double.infinity
    let mut max = @double.neg_infinity
    for p in points {
      min = min.min(dot(p.0, up))
      max = max.max(dot(p.0, up))
    }
    // one that stands square to the plate opens to no side, whatever the other plate leaves bare
    let square = points.any(p => p.1 <= nearest + 0.05) &&
      self.flat.any(g => g.0 == f && dot(g.1, up).abs() < SQUARE_FACE)
    if square {
      root.push(f)
    } else if min >= hi - 0.01 {
      top.push(f)
    } else if max <= lo + 0.01 {
      bottom.push(f)
    } else {
      root.push(f)
    }
  }
  (top, root, bottom)
}

///|
/// Out of the face beside the groove where it opens widest; where it opens the same both ways, on
/// the side nearer `near`, else on the upper one.
fn arrow_up(a : PlateRead, b : PlateRead, near : Vec3?) -> Vec3? {
  let lead = if b.gap.length() > a.gap.length() { b } else { a }
  let widest = lead.beside.fold(init=@double.neg_infinity, (w, c) => w.max(c.2))
  let level = lead.beside.filter(c => c.2 >= widest - 0.1)
  let mut best : (Double, Vec3)? = None
  for c in level {
    let score = match near {
      Some(q) if level.length() > 1 => dot(c.3 - q, c.3 - q)
      _ => -c.3.z
    }
    // of equal ones the first by nearness, the last by height
    let better = match best {
      None => true
      Some((had, _)) =>
        score < had ||
        (score == had && !(near is Some(_) && level.length() > 1))
    }
    if better {
      best = Some((score, c.1))
    }
  }
  best.map(b => b.1)
}

///|
/// How far some of a plate's groove faces reach along `up`.
fn PlateRead::height(
  self : PlateRead,
  faces : Array[Int32],
  up : Vec3,
) -> Double {
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for face in self.gap {
    if faces.contains(face.0) {
      for p in face.1 {
        lo = lo.min(dot(p.0, up))
        hi = hi.max(dot(p.0, up))
      }
    }
  }
  if hi >= lo {
    hi - lo
  } else {
    0.0
  }
}

///|
/// The arrow side and the other side of one plate's groove. The faces where it comes nearest the
/// other plate belong to the arrow side, and to the other one where nothing opens to that.
fn PlateRead::sides(self : PlateRead, up : Vec3) -> (GrooveSide?, GrooveSide?) {
  let outer = (sign : Double) => {
    let mut best : (Double, Int32)? = None
    for c in self.beside {
      let facing = sign * dot(c.1, up)
      if facing > 0.5 && !(best is Some((had, _)) && facing < had) {
        best = Some((facing, c.0))
      }
    }
    best.map(b => b.1)
  }
  let (top, root, bottom) = self.levels(up)
  let arrow = [..top, ..root]
  let other = if bottom.is_empty() { root } else { bottom }
  let side = (outer : Int32?, faces : Array[Int32]) => {
    match outer {
      Some(outer) if !faces.is_empty() => Some({ outer, faces, })
      _ => None
    }
  }
  (side(outer(1.0), arrow), side(outer(-1.0), other))
}

///|
/// Each plate's sides of a groove of several faces a plate, whatever was picked. `None` for one
/// with a face a plate, which the picks say on their own.
fn groove_sides(
  a : Part,
  b : Part,
  near : Vec3?,
) -> ((GrooveSide?, GrooveSide?), (GrooveSide?, GrooveSide?))? raise Refusal {
  let (ra, rb) = match (read_plate(a, b), read_plate(b, a)) {
    (Some(ra), Some(rb)) => (ra, rb)
    (None, None) => return None
    _ => uncovered("a butt weld of a T joint")
  }
  let flat = (body : Part) => {
    let sides = body.two_largest()
    sides.all(f => body.flat(f))
  }
  let curved = (read : PlateRead, body : Part) => {
    read.gap.any(f => !body.flat(f.0))
  }
  if ra.gap.length() < 2 &&
    rb.gap.length() < 2 &&
    !(flat(a) && flat(b) && (curved(ra, a) || curved(rb, b))) {
    return None
  }
  guard arrow_up(ra, rb, near) is Some(up) else { return None }
  let mut sa = ra.sides(up)
  let mut sb = rb.sides(up)
  // open to the arrow side only, it has just the gap at its root on the other one: none where one
  // plate's root stands much higher than the other's
  if ra.levels(up).2.is_empty() &&
    rb.levels(up).2.is_empty() &&
    sa.1 is Some(oa) &&
    sb.1 is Some(ob) {
    let (ha, hb) = (ra.height(oa.faces, up), rb.height(ob.faces, up))
    if ha.max(hb) > 1.5 * ha.min(hb) + 0.1 {
      sa = (sa.0, None)
      sb = (sb.0, None)
    }
  }
  Some((sa, sb))
}
