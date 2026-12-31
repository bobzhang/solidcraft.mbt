// Not a port (see error.mbt). A body two of whose own faces cross each other bounds no volume
// that inside and outside could be told by: near the other body the original refuses it ("an
// operand self-intersects"), and away from it works with it as it is. So does this.

///|
/// Raises where, within the other body's reach, a body crosses itself.
fn Work::crosses_itself(self : Work) -> Unit raise BooleanError {
  let region = self.boxes[0].common(self.boxes[1], self.eps)
  let near = self.faces.map(f => {
    !(f.srf is Other(_)) && f.box.meets(region, self.eps)
  })
  self.edges_through(region, near)
  self.faces_through(region, near)
  self.looked_through(region, near)
}

///|
/// An edge right through another face of its body.
fn Work::edges_through(
  self : Work,
  region : Box,
  near : Array[Bool],
) -> Unit raise BooleanError {
  let eps = self.eps
  for e in self.edges {
    guard e.box.meets(region, eps) else { continue }
    let ends = [self.verts[e.v0], self.verts[e.v1]]
    for i, f in self.faces {
      guard f.op == e.op &&
        near[i] &&
        !e.faces.contains(i) &&
        f.box.meets(e.box, eps) else {
        continue
      }
      let meets = curve_surface(e.crv, e.t0, e.t1, f.srf, eps) catch {
        // (what can't be told here is left to the steps after this)
        _ => continue
      }
      guard meets is At(ts) else { continue }
      for t in ts {
        let p = e.crv.at(t)
        // (faces that only touch, or meet at a corner, don't cross)
        guard region.holds(p, eps) &&
          ends.all(q => q.dist(p) > CLEAR) &&
          goes_through(e, f, t) &&
          self.place(f, p) is In else {
          continue
        }
        raise crossed(e.op, p)
      }
    }
  }
}

///|
/// How far from a corner a crossing has to be to count, and how far apart the edge has to get
/// from the face on both sides.
const CLEAR : Double = 1.0e-3

///|
/// Whether the edge at `t` comes from one side of the face's surface and goes on on the other.
fn goes_through(e : Edg, f : Fac, t : Double) -> Bool {
  let p = e.crv.at(t)
  let side = (way : Double) => {
    let mut step = way * 1.0e-4 * (e.t1 - e.t0)
    for _ in 0..<12 {
      let s = t + step
      if s < e.t0 || s > e.t1 {
        return 0.0
      }
      let d = f.srf.dist(e.crv.at(s))
      if d.abs() > CLEAR {
        return d
      }
      if e.crv.at(s).dist(p) > 1.0 {
        return 0.0
      }
      step *= 2.0
    }
    0.0
  }
  side(-1.0) * side(1.0) < 0.0
}

///|
fn places(x : Double) -> String {
  ((x * 1.0e4).round() / 1.0e4).to_string()
}

///|
/// Raises where a ray from `p` along `d`, which leaves a body or comes into it at `hits`, runs
/// through a place within the other body's reach that the first covers twice, or inside out.
fn Work::once(
  self : Work,
  op : Int32,
  hits : Array[(Double, Bool)],
  p : @values.Vec3,
  d : @values.Vec3,
) -> Unit raise BooleanError {
  guard hits.length() > 1 && self.boxes.length() == 2 else { return }
  let region = self.boxes[0].common(self.boxes[1], self.eps)
  hits.sort_by((a, b) => b.0.compare(a.0))
  // how often the place before each is covered, from the far end, where nothing is
  let mut times = 0
  for i, h in hits {
    times += if h.1 { 1 } else { -1 }
    guard times != 0 && times != 1 else { continue }
    let before = if i + 1 < hits.length() { hits[i + 1].0 } else { 0.0 }
    guard h.0 - before > CLEAR else { continue }
    for k in 0..<=16 {
      let q = along(p, before + k.to_double() / 16.0 * (h.0 - before), d)
      if region.holds(q, 0.0) {
        raise BadOperand(
          "the \{if op == 0 { "first" } else { "second" }} body crosses itself near \{show_point(q)}",
        )
      }
    }
  }
}

///|
/// Two flat or round faces of a body across each other, clear of the edges of both. (They may
/// cross in a curve that ends on edges outside the other body's reach.)
fn Work::faces_through(
  self : Work,
  region : Box,
  near : Array[Bool],
) -> Unit raise BooleanError {
  let eps = self.eps
  let plain = (s : Srf) => {
    s is (Plane(..) | Cylinder(_, ..) | Cone(_, ..) | Sphere(_, ..))
  }
  let edges = self.faces.mapi((i, f) => {
    let on : Map[Int32, Bool] = Map([])
    if near[i] {
      for l in f.loops {
        for u in l {
          on[u.edge] = true
        }
      }
    }
    on
  })
  for i, f in self.faces {
    guard near[i] && plain(f.srf) else { continue }
    for j in (i + 1)..<self.faces.length() {
      let g = self.faces[j]
      guard g.op == f.op && near[j] && plain(g.srf) && f.box.meets(g.box, eps) else {
        continue
      }
      let here = f.box.common(g.box, eps)
      guard here.meets(region, eps) &&
        !edges[i].keys().any(e => edges[j].contains(e)) else {
        continue
      }
      let here = here.common(region, eps)
      let found = sections(f.srf, g.srf, here, [], eps) catch { _ => continue }
      for c in found {
        guard !c.tangent else { continue }
        for k in 0..<PROBES {
          let t = c.t0 +
            (k.to_double() + 0.5) / PROBES.to_double() * (c.t1 - c.t0)
          let p = c.crv.at(t)
          guard here.holds(p, 0.0) &&
            self.place(f, p) is In &&
            self.place(g, p) is In else {
            continue
          }
          raise crossed(f.op, p)
        }
      }
    }
  }
}

///|
/// At how many places a curve in which two faces may cross is looked at.
const PROBES : Int32 = 48

///|
/// Lines right through the free-form walls within the other body's reach: one wall may fold
/// over itself, or two cross in a closed curve. (The layer it covers twice may be thin, but the
/// piece of wall that is folded over is not.)
fn Work::looked_through(
  self : Work,
  region : Box,
  near : Array[Bool],
) -> Unit raise BooleanError {
  let far = self.boxes[0].diagonal() + self.boxes[1].diagonal()
  for i, f in self.faces {
    guard near[i] else { continue }
    let w = match f.srf {
      Net(w) => w
      Spun(s) => s.skin
      Cap(c) => c.skin
      _ => continue
    }
    let at = []
    for patch in w.patches {
      for k in 0..<9 {
        let g = patch.jet(
          0.171 + 0.33 * (k % 3).to_double(),
          0.163 + 0.33 * (k / 3).to_double(),
        )
        if region.holds(g.p, 0.0) && unit(g.u.cross(g.v)) is Some(n) {
          at.push((g.p, n))
        }
      }
    }
    let count = if at.length() < LINES { at.length() } else { LINES }
    for k in 0..<count {
      let (q, d) = at[k * at.length() / count]
      let p = along(q, -far, d)
      if self.hits(f.op, p, d) is Some(hits) {
        self.once(f.op, hits, p, d)
      }
    }
  }
}

///|
/// How many lines go through one wall.
const LINES : Int32 = 32

///|
/// Where the ray from `p` along `d` comes into the body or leaves it, unless it comes near an
/// edge.
fn Work::hits(
  self : Work,
  op : Int32,
  p : @values.Vec3,
  d : @values.Vec3,
) -> Array[(Double, Bool)]? {
  let hits = []
  for f in self.faces {
    guard f.op == op && f.box.hit(p, d) else { continue }
    guard f.srf.ray(p, d) is Some(ts) else { return None }
    for t in ts {
      let q = along(p, t, d)
      match self.place(f, q) {
        Out => ()
        On(_) => return None
        In => hits.push((t, f.outward(q).dot(d) > 0.0))
      }
    }
  }
  Some(hits)
}

///|
fn crossed(op : Int32, p : @values.Vec3) -> BooleanError {
  BadOperand(
    "the \{if op == 0 { "first" } else { "second" }} body crosses itself: two of its faces cross at (\{places(p.x)}, \{places(p.y)}, \{places(p.z)})",
  )
}
