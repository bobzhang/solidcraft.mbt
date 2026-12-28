// Not a port (see error.mbt), but it answers the original's
// `complete_merged_face_seam` (solidcore-kernel/src/boolean/merge): when a face of the
// second body on the same cylinder or cone as one of the first's may become one with it, the
// first's seam has to run on over it; and the second's over the first's, when only the second's
// goes all the way round. So it is drawn there beforehand; where the two don't join after all,
// it goes again as any edge with one face on both sides.

///|
/// One body's seam where it runs on over a face of the other.
priv struct RunOn {
  face : Int32
  crv : Crv
  t0 : Double
  t1 : Double
  /// A ring's seam goes all round its tube.
  closed : Bool
}

///|
/// Finds the seams that run on, and cuts the edges they cross. Comes before the edges are
/// made into arcs.
fn Work::run_seams_on(self : Work) -> Unit {
  let eps = self.eps
  for i, f in self.faces {
    if !(f.srf is (Cylinder(_, ..) | Cone(_, ..) | Torus(_, ..))) {
      continue
    }
    guard f.srf.axis() is Some(a) else { continue }
    let (lo, hi) = f.map.angles().0
    // (a crest's surface, that goes round more than once, comes back to no seam)
    if hi - lo <= TAU - 1.0e-9 || f.winds() {
      continue
    }
    for j, g in self.faces {
      if g.op == f.op && !(f.op == 0 && i < j && self.bridged(f, g)) {
        continue
      }
      if f.op == 1 {
        // the first body's face gives way only when it is less than a turn
        let (lo, hi) = g.map.angles().0
        if hi - lo > TAU - 1.0e-9 {
          continue
        }
      }
      if !g.srf.turns() || (g.op != f.op && !g.box.meets(f.box, eps)) {
        continue
      }
      let here = if g.op == f.op {
        g.box
      } else {
        f.box.common(g.box, 2.0 * eps)
      }
      guard same_surface(f.srf, g.srf, here.center(), here.diagonal(), eps)
        is Some(_) else {
        continue
      }
      if f.by_form() || g.by_form() {
        // (these aren't joined)
        continue
      }
      // the heights the face spans, along the seam's axis
      let half = 0.5 * g.box.diagonal() + 1.0
      let at = (g.box.center() - a.o).dot(a.z)
      let mut z0 = at - half
      let mut z1 = at + half
      let (e, t) = a.spoke(lo)
      if f.srf is Torus(_, big~, r~) {
        // a circle round the tube
        let c : ConicCrv = { o: along(a.o, big, e), x: e, y: a.z, a: r, b: r, }
        let mids = [0.25, 0.75].map(k => Conic(c).at(TAU * k))
        if mids.all(m => self.on_seam(g, m)) {
          continue
        }
        if self.cut_by_a_seam(g, a, e, t) {
          self.seams.push({
            face: j,
            crv: Conic(c),
            t0: 0.0,
            t1: TAU,
            closed: true,
          })
        }
        continue
      }
      let (r0, k) = match f.srf {
        Cylinder(_, r~) => (r, 0.0)
        Cone(_, r0~, k~, ..) => (r0, k)
        _ => continue
      }
      // not past the apex
      if k > 0.0 {
        z0 = dmax(z0, -r0 / k)
      } else if k < 0.0 {
        z1 = dmin(z1, -r0 / k)
      }
      if !(z0 < z1) {
        continue
      }
      let on = (z : Double) => along(along(a.o, z, a.z), r0 + k * z, e)
      let p = on(z0)
      let q = on(z1)
      let m = on(dmin(dmax(at, z0), z1))
      if self.on_seam(g, m) {
        continue
      }
      if self.cut_by_a_seam(g, a, e, t) {
        self.seams.push({
          face: j,
          crv: Line(p, q - p),
          t0: 0.0,
          t1: 1.0,
          closed: false,
        })
      }
    }
  }
}

///|
/// Cuts the edges of a face where the seam at the angle `e` about the axis comes over them (`t`
/// is the way the turn goes there). False where one of them runs along it.
fn Work::cut_by_a_seam(
  self : Work,
  g : Fac,
  a : Axis,
  e : @values.Vec3,
  t : @values.Vec3,
) -> Bool {
  let eps = self.eps
  let mut runs = false
  for l in g.loops {
    for u in l {
      let x = self.edges[u.edge]
      match
        curve_field(
          x.crv,
          x.t0,
          x.t1,
          p => ((p - a.o).dot(t), t),
          if x.crv is Line(_, _) {
            0
          } else {
            1
          },
          eps,
        ) {
        // (not one straight across the axis from it, in the same plane)
        Along =>
          if (x.crv.at(0.5 * (x.t0 + x.t1)) - a.o).dot(e) > 0.0 {
            runs = true
          }
        At(ts) =>
          for s in ts {
            let p = x.crv.at(s)
            if (p - a.o).dot(e) > 0.0 && !self.at_end(x, p) {
              self.cut(u.edge, s, self.vertex(p))
            }
          }
      }
    }
  }
  !runs
}

///|
/// Whether a face of the second body on the surface of these two of the first goes from the one
/// to the other, as the rod does that takes away the web between two holes in line: the three
/// may become one face, with the seam of the first.
fn Work::bridged(self : Work, f : Fac, g : Fac) -> Bool {
  if !g.srf.turns() {
    return false
  }
  self.faces[self.split:]
  .iter()
  .any(h => {
    h.srf.turns() &&
    [f, g]
    .iter()
    .all(k => {
      h.box.meets(k.box, self.eps) &&
      ({
        let here = h.box.common(k.box, 2.0 * self.eps)
        same_surface(k.srf, h.srf, here.center(), here.diagonal(), self.eps)
        is Some(_)
      })
    })
  })
}

///|
/// Draws the seams that run on.
fn Work::draw_seams(self : Work) -> Unit raise BooleanError {
  for s in self.seams {
    let g = self.faces[s.face]
    let both = self
      .vertices_on(g)
      .filter(v => s.crv.nearest(self.verts[v], s.t0, s.t1).1 <= self.eps)
    for v in self.crossed_by(s) {
      if !both.contains(v) {
        both.push(v)
      }
    }
    if both.length() < 2 {
      continue
    }
    self.draw(
      s.face,
      s.face,
      {
        crv: s.crv,
        t0: s.t0,
        t1: s.t1,
        closed: s.closed,
        tangent: false,
        traced: false,
      },
      both,
    )
    |> ignore
  }
}

///|
/// A vertex wherever the seam goes over an arc drawn in its face between the arc's ends, such as
/// the rim of the hole that a rod makes in a wall of the other body. (`overlay` cuts the arc.)
fn Work::crossed_by(self : Work, s : RunOn) -> Array[Int32] {
  let out = []
  let g = self.faces[s.face]
  guard g.srf.axis() is Some(a) else { return out }
  let m = s.crv.at(0.5 * (s.t0 + s.t1)) - a.o
  let e = unit_or_z(along(m, -m.dot(a.z), a.z))
  let n = unit_or_z(a.z.cross(e))
  for id in g.drawn {
    let x = self.arcs[id]
    let kind = if x.crv is Line(_, _) { 0 } else { 1 }
    guard curve_field(
        x.crv,
        x.t0,
        x.t1,
        p => ((p - a.o).dot(n), n),
        kind,
        self.eps,
      )
      is At(ts) else {
      continue
    }
    for t in ts {
      let p = x.crv.at(t)
      if (p - a.o).dot(e) > 0.0 &&
        self.verts[x.v0].dist(p) > self.eps &&
        self.verts[x.v1].dist(p) > self.eps &&
        s.crv.nearest(p, s.t0, s.t1).1 <= self.eps {
        out.push(self.vertex(p))
      }
    }
  }
  out
}
