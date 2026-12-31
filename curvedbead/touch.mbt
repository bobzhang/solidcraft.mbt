// What finding a joint asks of its parts: which face a point lies on, the way into a face from an
// edge, the faces running on smoothly. Ported from `crates/feature-weld/src/weld_touch.rs` and the
// kernel's questions `weld_contact.rs` uses.

///|
/// How near (mm) the other part a point lies on it.
const TOUCH = 0.05

///|
/// The edges beside a face turn no more than this (radians, 2 degrees) where it runs on smoothly.
const TANGENT_CHAIN : Double = 2.0 * PI / 180.0

///|
/// The curve of an edge.
fn Body::curve(self : Body, edge : Int32) -> EdgeCurve? {
  self.brep.edges.get(edge).bind(e => EdgeCurve::of(e))
}

///|
/// The faces on both sides of an edge, the same twice at a seam.
fn Body::beside(self : Body, edge : Int32) -> (Int32, Int32)? {
  match self.brep.edges.get(edge) {
    Some({ uses: [a, b], .. }) => Some((a.face, b.face))
    _ => None
  }
}

///|
/// How far `p` is from the edge.
fn Rim::off(self : Rim, p : Vec3) -> Double {
  let mut k = 0
  let mut least = @double.infinity
  for i, q in self.ps {
    let d = (q - p).len()
    if d < least {
      least = d
      k = i
    }
  }
  let mut a = self.us[(k - 1).max(0)]
  let mut b = self.us[(k + 1).min(self.us.length() - 1)]
  let far = (u : Double) => {
    match self.curve.point(u) {
      Some(q) => (q - p).len()
      None => @double.infinity
    }
  }
  for _ in 0..<60 {
    let (u, v) = (a + (b - a) / 3.0, b - (b - a) / 3.0)
    let (du, dv) = (far(u), far(v))
    least = least.min(du).min(dv)
    if du < dv {
      b = v
    } else {
      a = u
    }
  }
  least
}

///|
/// How far `p` is from a face, where that is within `reach`.
fn Body::off_face(
  self : Body,
  face : Int32,
  p : Vec3,
  reach : Double,
) -> Double? {
  guard self.boxes.get(face) is Some((lo, hi)) else { return None }
  if p.x < lo.x - reach ||
    p.y < lo.y - reach ||
    p.z < lo.z - reach ||
    p.x > hi.x + reach ||
    p.y > hi.y + reach ||
    p.z > hi.z + reach {
    return None
  }
  let { surf, rims, } = self.shape(face)
  let mut best = @double.infinity
  match surf {
    Some(s) => {
      let off = s.off(p).abs()
      if off > reach {
        return None
      }
      if self.lies_on(face, s.onto(p), 1.0e-6) {
        return Some(off)
      }
    }
    None => {
      let mut at = reach
      while at > 1.0e-7 && self.lies_on(face, p, at) {
        best = at
        at *= 0.5
      }
    }
  }
  for rim in rims {
    if !rim.far(p, reach) {
      best = best.min(rim.off(p))
    }
  }
  if best <= reach {
    Some(best)
  } else {
    None
  }
}

///|
/// The face nearest `p` within `reach`, and how far it is.
fn Body::near(self : Body, p : Vec3, reach : Double) -> (Double, Int32)? {
  let mut best : (Double, Int32)? = None
  for f in 0..<self.boxes.length() {
    if self.off_face(f, p, reach) is Some(d) &&
      (best is None || (best is Some(b) && d < b.0)) {
      best = Some((d, f))
    }
  }
  best
}

///|
fn Body::touches(self : Body, p : Vec3) -> Bool {
  self.near(p, TOUCH) is Some(_)
}

///|
/// The point of a face `p` lies on or near, within `reach`.
fn Body::onto_face(
  self : Body,
  face : Int32,
  p : Vec3,
  reach : Double,
) -> Vec3? {
  match self.shape(face).surf {
    Some(s) => {
      let q = s.onto(p)
      if (q - p).len() <= reach && self.lies_on(face, q, 1.0e-6) {
        Some(q)
      } else if self.off_face(face, p, 1.0e-3.min(reach)) is Some(_) {
        Some(q)
      } else {
        None
      }
    }
    None => if self.lies_on(face, p, reach) { Some(p) } else { None }
  }
}

///|
/// The unit normal out of the material at a point of a face, or past its outline.
fn Body::normal(self : Body, face : Int32, p : Vec3) -> Vec3? {
  if self.shape(face).surf is Some(s) {
    return s.normal(p)
  }
  let n = made(() => self.caster.outward(face, p)) catch {
    why => {
      if self.broken is None {
        self.broken = Some(why)
      }
      return None
    }
  }
  n.normalized()
}

///|
/// The way into a face from the middle of its edge, square to the edge.
fn Body::inward(self : Body, edge : Int32, face : Int32) -> Vec3? {
  guard self.curve(edge) is Some(curve) else { return None }
  let (a, b) = curve.interval
  let u = 0.5 * (a + b)
  guard curve.point(u) is Some(p) &&
    curve.tangent(u) is Some(t) &&
    self.normal(face, p) is Some(n) &&
    n.cross(t).normalized() is Some(d) else {
    return None
  }
  for step in ([0.1, 0.01, 0.001] : Array[Double]) {
    let on = (q : Vec3) => {
      self.lies_on(face, self.shape(face).surf.map_or(q, s => s.onto(q)), step)
    }
    match (on(p + d.scale(step)), on(p - d.scale(step))) {
      (true, false) => return Some(d)
      (false, true) => return Some(-d)
      _ => ()
    }
  }
  None
}

///|
/// The faces that run on smoothly from `face`, itself first.
fn Body::running_on(self : Body, face : Int32) -> Array[Int32] {
  let out = [face]
  let mut k = 0
  while k < out.length() {
    let f = out[k]
    k += 1
    for e in 0..<self.brep.edges.length() {
      guard self.beside(e) is Some((a, b)) && a != b && (a == f || b == f) else {
        continue
      }
      let g = if a == f { b } else { a }
      if !out.contains(g) && self.smooth(e, f, g) {
        out.push(g)
      }
    }
  }
  out
}

///|
fn Body::smooth(self : Body, edge : Int32, f : Int32, g : Int32) -> Bool {
  guard self.curve(edge) is Some(curve) else { return false }
  let (a, b) = curve.interval
  ([0.25, 0.5, 0.75] : Array[Double]).all(s => {
    curve.point(a + (b - a) * s) is Some(p) &&
    self.normal(f, p) is Some(n) &&
    self.normal(g, p) is Some(m) &&
    n.dot(m) >= @det.cos(TANGENT_CHAIN)
  })
}

///|
/// The nearest face past `TOUCH` that the half line from `p` along `way` meets.
fn Body::hit(self : Body, p : Vec3, way : Vec3) -> Double? {
  let hits = made(() => self.caster.hits(p, way)) catch {
    why => {
      if self.broken is None {
        self.broken = Some(why)
      }
      return None
    }
  }
  let mut best : Double? = None
  for h in hits {
    if h.distance > TOUCH &&
      (best is None || (best is Some(b) && h.distance < b)) {
      best = Some(h.distance)
    }
  }
  best
}
