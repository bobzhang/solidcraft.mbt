// Not a port (see error.mbt): what the engine checks of its own work before it gives a
// body back. The record's own validator looks at numbers and references; these look at the
// geometry. A failed check is an error, never a body.

///|
/// The point a face's record parameters stand for.
fn FaceMap::point(self : FaceMap, s : Srf, q : @values.Vec2) -> @values.Vec3? {
  match self {
    Flat(o, du, dv) => Some(along(along(o, q.x, du), q.y, dv))
    Turned(first~, v0~, v1~, z0~, z1~, ..) => {
      guard s.axis() is Some(a) else { return None }
      let out = a.spoke(self.angle_at(q).x).0
      // (only a cylinder's ends lean)
      let r = if s is Cylinder(_, r~) { r } else { 0.0 }
      let (x, y) = (r * out.dot(a.x), r * out.dot(a.y))
      let (lo, hi) = (z0.at(x, y), z1.at(x, y))
      let z = lo +
        ((if first { q.y } else { q.x }) - v0) * ((hi - lo) / (v1 - v0))
      let r = match s {
        Cylinder(_, r~) => r
        Cone(_, r0~, k~, ..) => r0 + k * z
        _ => return None
      }
      Some(along(along(a.o, z, a.z), r, out))
    }
    Ball(first~, lat~, ..) => {
      guard s is (Sphere(a, r~) | Torus(a, r~, ..)) else { return None }
      let big = if s is Torus(_, big~, ..) { big } else { 0.0 }
      let (si, co) = @det.sin_cos(
        spans_angle(lat, if first { q.y } else { q.x }),
      )
      Some(
        along(
          along(a.o, r * si, a.z),
          big + r * co,
          a.spoke(self.angle_at(q).x).0,
        ),
      )
    }
    Ruled(w, first~, v0~, v1~, rise~) => {
      let (u, v) = if first { (q.x, q.y) } else { (q.y, q.x) }
      Some(along(w.base.at(u).0, (v - v0) / (v1 - v0) * rise, w.z))
    }
    Direct(w) => Some(w.jet(q.x, q.y).p)
    Turning(first~, ..) => {
      guard s is Spun(w) else { return None }
      let v = if first { q.y } else { q.x }
      Some(w.lift({ x: w.r * self.angle_at(q).x, y: w.l * (v - w.lo), }))
    }
    Fan(w, first~, v0~, v1~) => {
      let (t, v) = if first { (q.x, q.y) } else { (q.y, q.x) }
      Some(w.over(w.b.at(t).0, (v - v0) / (v1 - v0)))
    }
    Unknown => None
  }
}

///|
/// Checks a new face's loop: every parameter curve starts and ends where its edge does, and
/// runs on into the next one's without a jump round the surface.
fn Work::check_loop(
  self : Work,
  f : Fac,
  l : Array[Half],
  uses : Array[@brep.OrientedEdge],
  written : Map[Int32, Written],
) -> Unit raise BooleanError {
  let n = uses.length()
  let ends = []
  for k, h in l {
    let a = self.arcs[h.arc]
    guard written.get(h.arc) is Some(w) else { return }
    let c = uses[k].pcurve
    let at = (t : Double, p : @values.Vec3) => {
      let q = curve2_at(c, t)
      if f.map.point(f.srf, q) is Some(x) && !(x.dist(p) <= 10.0 * self.eps) {
        raise Failed(
          "an edge of face \{f.idx} and its curve there part near \{show_point(p)}",
        )
      }
      q
    }
    let p = a.crv.at(a.t0)
    let q = a.crv.at(a.t1)
    let x = at(w.interval.0, p)
    let y = at(w.interval.1, q)
    ends.push(if h.forward { (x, y, q) } else { (y, x, p) })
  }
  let axis = f.srf.axis()
  if axis is None && !(f.map is Direct(_)) {
    return
  }
  for k in 0..<n {
    let (_, y, p) = ends[k]
    let (x, _, _) = ends[(k + 1) % n]
    let rho = match axis {
      Some(a) =>
        match a.turn(p) {
          Some((rho, _)) => rho
          None => 0.0
        }
      // a net has no pole, so its loops never jump
      None => inf
    }
    let (g, h) = (f.map.angle_at(x), f.map.angle_at(y))
    if rho > 100.0 * self.eps &&
      !((g.x - h.x).abs() < 0.5 && (g.y - h.y).abs() < 0.5) {
      raise Failed("face \{f.idx} isn't closed near \{show_point(p)}")
    }
  }
}

///|
/// The area of a face's loops, in the sense they run, and their length.
fn Work::loops_area(
  self : Work,
  f : Fac,
  loops : Array[Array[Half]],
) -> (Double, Double) {
  let mut area = 0.0
  let mut length = 0.0
  for l in loops {
    area += loop_measure(f.srf, self.loop_chart(f, l), f.box.center()).1
    for h in l {
      let a = self.arcs[h.arc]
      length += a.box.diagonal()
    }
  }
  (area, length)
}

///|
/// Checks that the parts a face was cut into make up the face.
fn Work::check_parts(
  self : Work,
  f : Fac,
  own : Array[Array[Half]],
  parts : Array[Array[Array[Half]]],
) -> Unit raise BooleanError {
  let (whole, l0) = self.loops_area(f, own)
  let mut sum = 0.0
  let mut length = l0
  for p in parts {
    let (a, l) = self.loops_area(f, p)
    sum += a
    length += l
  }
  if !((sum - whole).abs() <= 8.0 * self.eps * length + 1.0e-9 * whole.abs()) {
    raise Failed("the parts face \{f.idx} was cut into don't make it up")
  }
}

///|
/// Checks that joining faces and edges left the volume as it was.
fn Work::check_volume(
  self : Work,
  before : Double,
  after : Double,
  sheets : Array[Sheet],
) -> Unit raise BooleanError {
  let size = self.boxes[0].diagonal() + self.boxes[1].diagonal()
  let mut length = 0.0
  for s in sheets {
    for l in s.loops {
      for h in l {
        length += self.arcs[h.arc].box.diagonal()
      }
    }
  }
  if !((before - after).abs() <=
    8.0 * self.eps * size * (length + size) + 1.0e-9 * before.abs()) {
    raise Failed("joining its faces changed the volume")
  }
}
