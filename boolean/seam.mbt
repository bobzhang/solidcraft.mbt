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
}

///|
/// Finds the seams that run on, and cuts the edges they cross. Comes before the edges are
/// made into arcs.
fn Work::run_seams_on(self : Work) -> Unit {
  let eps = self.eps
  for f in self.faces {
    if !(f.srf is (Cylinder(_, ..) | Cone(_, ..))) {
      continue
    }
    guard f.srf.axis() is Some(a) else { continue }
    let (lo, hi) = f.map.angles().0
    // (a crest's surface, that goes round more than once, comes back to no seam)
    if hi - lo <= TAU - 1.0e-9 || f.winds() {
      continue
    }
    for j, g in self.faces {
      if g.op == f.op {
        continue
      }
      if f.op == 1 {
        // the first body's face gives way only when it is less than a turn
        let (lo, hi) = g.map.angles().0
        if hi - lo > TAU - 1.0e-9 {
          continue
        }
      }
      if !g.box.meets(f.box, eps) || !g.srf.turns() {
        continue
      }
      let here = f.box.common(g.box, 2.0 * eps)
      guard same_surface(f.srf, g.srf, here.center(), here.diagonal(), eps)
        is Some(_) else {
        continue
      }
      // the heights the face spans, along the seam's axis
      let half = 0.5 * g.box.diagonal() + 1.0
      let at = (g.box.center() - a.o).dot(a.z)
      let mut z0 = at - half
      let mut z1 = at + half
      let (e, t) = a.spoke(lo)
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
      if !runs {
        self.seams.push({ face: j, crv: Line(p, q - p), t0: 0.0, t1: 1.0, })
      }
    }
  }
}

///|
/// Draws the seams that run on.
fn Work::draw_seams(self : Work) -> Unit raise BooleanError {
  for s in self.seams {
    let g = self.faces[s.face]
    let both = self
      .vertices_on(g)
      .filter(v => s.crv.nearest(self.verts[v], s.t0, s.t1).1 <= self.eps)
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
        closed: false,
        tangent: false,
        traced: false,
      },
      both,
    )
    |> ignore
  }
}
