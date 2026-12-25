// Not a port (see error.mbt): the side of an extruded spline that lies in a plane for part of
// its way, as a curve does whose control points stand in a row for a while. Such a stretch
// begins and ends at knots; there the side and the plane are cut, and the stretch between is a
// face both have.

///|
/// The stretches of the wall's curve that lie in a plane along the wall: whole spans of it,
/// for a span with a stretch in the plane lies there all over.
fn Wall::strips(self : Wall, s : Srf) -> Array[(Double, Double)] {
  let out : Array[(Double, Double)] = []
  guard s is Plane(n~, ..) && n.dot(self.z).abs() < SQUARE else { return out }
  let marks = [self.lo]
  for k in self.flat.knots {
    if k > marks[marks.length() - 1] + 1.0e-9 && k < self.hi - 1.0e-9 {
      marks.push(k)
    }
  }
  marks.push(self.hi)
  let at = (t : Double) => self.flat.at(t).0
  for i in 1..<marks.length() {
    let (a, b) = (marks[i - 1], marks[i])
    let flat = (0)
      .until(8, inclusive=true)
      .all(k => s.dist(at(a + (b - a) * k.to_double() / 8.0)).abs() < 1.0e-9)
    if !flat {
      continue
    }
    match out.last() {
      Some((c, d)) if d == a => out[out.length() - 1] = (c, b)
      _ => out.push((a, b))
    }
  }
  // (one shorter than can be told from a touch is a touch)
  out.filter(x => at(x.0).dist(at(x.1)) > 1.0e-2)
}

///|
/// Whether the wall's curve stays by the plane, as near as the tolerance, from `u` to one of
/// the stretches that lie in it.
fn Wall::beside(
  self : Wall,
  s : Srf,
  strips : Array[(Double, Double)],
  u : Double,
  eps : Double,
) -> Bool {
  strips
  .iter()
  .any(x => {
    let end = if u < x.0 { x.0 } else if u > x.1 { x.1 } else { u }
    (0)
    .until(16, inclusive=true)
    .all(k => {
      s.dist(self.flat.at(u + (end - u) * k.to_double() / 16.0).0).abs() <= eps
    })
  })
}

///|
/// Where the wall's curve crosses (true) or only touches (false) a plane it lies in for part
/// of its way; the stretches begin and end like a crossing.
fn Wall::meets_beside(
  self : Wall,
  h : Double,
  s : Srf,
  strips : Array[(Double, Double)],
  eps : Double,
) -> Array[(Double, Bool)] raise BooleanError {
  let c = self.lifted(h)
  let off = (t : Double) => s.dist(c.at(t).0)
  let found = []
  let mut from = self.lo
  let gaps = []
  for x in strips {
    gaps.push((from, x.0))
    from = x.1
  }
  gaps.push((from, self.hi))
  for gap in gaps {
    let (a, b) = gap
    if c.at(a).0.dist(c.at(b).0) < eps && b - a < 1.0e-9 {
      continue
    }
    guard curve_field(
        Spline(c),
        a,
        b,
        p => (s.dist(p), s.grad(p)),
        1,
        eps,
        at=[a, ..self.ts.filter(t => t > a && t < b), b],
      )
      is At(ts) else {
      raise NotCovered("a spline surface that all but runs along a plane")
    }
    let ts = ts.filter(t => {
      off(t).abs() <= eps && !self.beside(s, strips, t, eps)
    })
    let side = (a : Double, b : Double) => {
      let mut most = 0.0
      for f in [0.5, 0.25, 0.75, 0.1, 0.9] {
        let d = off(a + f * (b - a))
        if d.abs() > most.abs() {
          most = d
        }
      }
      most
    }
    for i, t in ts {
      let before = side(if i > 0 { ts[i - 1] } else { a }, t)
      let after = side(t, if i + 1 < ts.length() { ts[i + 1] } else { b })
      found.push((t, !(before * after > 0.0)))
    }
  }
  for x in strips {
    for t in [x.0, x.1] {
      if (t > self.lo && t < self.hi) || self.closed {
        found.push((t, true))
      }
    }
  }
  found
}

///|
/// The stretches in the plane `f` of a wall the edge bounds.
fn Work::strips_of(
  self : Work,
  e : Edg,
  f : Fac,
) -> (Wall, Array[(Double, Double)])? {
  guard e.crv is Spline(_) && f.srf is Plane(..) else { return None }
  for i in e.faces {
    if self.faces[i].srf is Wall(w) {
      let strips = w.strips(f.srf)
      if !strips.is_empty() {
        return Some((w, strips))
      }
    }
  }
  None
}

///|
/// Cuts the edge `k` of a wall where the wall comes into the plane of the face `i` and leaves
/// it, and tells which of the meetings `ts` are others.
fn Work::cut_strips(
  self : Work,
  k : Int32,
  i : Int32,
  ts : Array[Double],
) -> Array[Double] raise BooleanError {
  let e = self.edges[k]
  let f = self.faces[i]
  guard self.strips_of(e, f) is Some((w, strips)) else { return ts }
  for x in strips {
    for u in [x.0, x.1] {
      if u <= w.lo || u >= w.hi {
        continue
      }
      let q = w.flat.at(u).0
      let d = w.sides(u).0
      let across = Srf::Plane(o=q, x=w.z.cross(d), y=w.z, n=d)
      guard curve_surface(e.crv, e.t0, e.t1, across, self.eps) is At(found) else {
        continue
      }
      for t in found {
        let p = e.crv.at(t)
        let v = p - q
        if along(v, -v.dot(w.z), w.z).len() > 0.1 * self.eps ||
          self.at_end(e, p) {
          continue
        }
        self.cross(k, i, t, p, false)
      }
    }
  }
  ts.filter(t => !w.beside(f.srf, strips, w.foot(e.crv.at(t)).u, self.eps))
}

///|
/// Cuts the edge `k` of a face in whose plane the wall `i` lies for part of its way: what the
/// edge has in common with the wall is on the straight lines in which the plane meets it.
/// False when there is no such face.
fn Work::cut_over_strips(
  self : Work,
  k : Int32,
  i : Int32,
) -> Bool raise BooleanError {
  let e = self.edges[k]
  let f = self.faces[i]
  guard f.srf is Wall(w) else { return false }
  for j in e.faces {
    let plane = self.faces[j].srf
    guard plane is Plane(n~, ..) else { continue }
    let strips = w.strips(plane)
    if strips.is_empty() {
      continue
    }
    let along_ = unit_or_z(n.cross(w.z))
    for m in w.meets_beside(0.0, plane, strips, self.eps) {
      let q = w.flat.at(m.0).0
      let across = Srf::Plane(o=q, x=w.z, y=w.z.cross(along_), n=along_)
      guard curve_surface(e.crv, e.t0, e.t1, across, self.eps) is At(found) else {
        // (along that line itself)
        continue
      }
      for t in found {
        let p = e.crv.at(t)
        if across.dist(p).abs() > self.eps || self.at_end(e, p) {
          continue
        }
        let on_strip = strips.iter().any(x => m.0 == x.0 || m.0 == x.1)
        let sine = f.srf.grad(p).dot(unit_or_z(e.crv.ders(t).1)).abs()
        self.cross(k, i, t, p, m.1 && !on_strip && sine > 1.0e-3)
      }
    }
    return true
  }
  false
}

///|
/// Whether one of two faces is a wall and the other in a plane it lies in part of the way.
fn shares_a_strip(a : Srf, b : Srf) -> Bool {
  match (a, b) {
    (Wall(w), Plane(..)) => !w.strips(b).is_empty()
    (Plane(..), Wall(w)) => !w.strips(a).is_empty()
    _ => false
  }
}

///|
/// Whether a sheet is a stretch of a wall that lies in the plane, all of it.
fn Work::is_strip(self : Work, s : Sheet, plane : Srf) -> Bool {
  guard self.faces[s.face].srf is Wall(w) && plane is Plane(..) else {
    return false
  }
  let strips = w.strips(plane)
  !strips.is_empty() &&
  s.loops
  .iter()
  .all(l => {
    l
    .iter()
    .all(h => {
      let a = self.arcs[h.arc]
      [0.0, 0.5, 1.0]
      .iter()
      .all(k => {
        let u = w.foot(a.crv.at(a.t0 + k * (a.t1 - a.t0))).u
        strips.iter().any(x => u >= x.0 - 1.0e-4 && u <= x.1 + 1.0e-4)
      })
    })
  })
}

///|
/// Whether the bodies only touch, and do where a flat stretch in the midst of a wall lies on
/// a flat face. SolidCraft 0.70.0 failed at 15 of 18 such joins and kept the bodies apart in 3.
/// (Where the stretch goes on to the wall's end, or the bodies overlap too, it often joins
/// them.)
fn Work::rests_on_stretch(self : Work, parts : Array[Part]) -> Bool {
  !parts.iter().any(p => p.side is Inside) &&
  parts
  .iter()
  .any(p => {
    let f = self.faces[p.face]
    p.side is Opposite &&
    f.srf is Wall(w) &&
    self.faces
    .iter()
    .any(g => {
      g.op != f.op &&
      g.srf is Plane(..) &&
      g.box.meets(f.box, self.eps) &&
      w
      .strips(g.srf)
      .iter()
      .any(x => {
        // (the one it touches with: there may be another at the wall's end)
        let u = w.foot(self.arcs[p.loops[0][0].arc].middle()).u
        u >= x.0 - 1.0e-4 &&
        u <= x.1 + 1.0e-4 &&
        x.0 > w.lo + 1.0e-9 &&
        x.1 < w.hi - 1.0e-9
      }) &&
      self.is_strip(
        {
          face: p.face,
          members: [p.face],
          forward: f.out,
          loops: p.loops,
          whole: false,
        },
        g.srf,
      )
    })
  })
}

///|
/// The arcs over which a stretch of a wall goes to a flat face it lies in the plane of, with
/// the two sheets, and the stretches that do.
fn Work::lent(
  self : Work,
  sheets : Array[Sheet],
  uses : Map[Int32, Array[(Int32, Half)]],
) -> (Map[Int32, (Int32, Int32)], Map[Int32, Bool]) {
  let lent : Map[Int32, (Int32, Int32)] = Map([])
  let gives : Map[Int32, Bool] = Map([])
  for id, u in uses {
    let a = self.arcs[id]
    guard a.on_a && a.on_b && u is [(i, _), (j, _)] else { continue }
    for turn in [(i, j), (j, i)] {
      let (s, t) = (sheets[turn.0], sheets[turn.1])
      let (f, g) = (self.faces[s.face], self.faces[t.face])
      if !self.is_strip(s, g.srf) {
        continue
      }
      let p = a.middle()
      let n = f.outward(p).scale(if s.forward == f.out { 1.0 } else { -1.0 })
      let m = g.outward(p).scale(if t.forward == g.out { 1.0 } else { -1.0 })
      if n.dot(m) > 0.0 {
        lent[id] = turn
        gives[turn.0] = true
      }
    }
  }
  (lent, gives)
}
