// New in this port, not ported: what the design is told of a narrow chamfer with two distances beside
// a cone, a ball or a tilted cylinder, which the original makes wider than they say.

///|
const THIN_ON_A_CONE_NOTE : String = "this chamfer has the two distances given, and SolidCraft may make one this narrow beside a round face much wider"

///|
/// Whether one of the chamfers `cuts` runs round an arc with two distances of which the smaller is so
/// small that the original takes off more than they say. Against setbacks that fold where the angle
/// between the faces varies, it measures them at a wider angle, up to a bound on the widest, where
/// the smaller times the sine of the angle is under 1000 of the edge's tolerances (`unfolded_wedge`
/// and `FOLD_MARGIN` in solidcore-blend's session/two_offsets.rs). The bound is not tight on faces
/// that aren't along the axes, so it does this where the angle is one all along too. The edges'
/// tolerances are the app's as seen from 358 of its volumes: 4.2e-5 beside a cone (the 96 that differ
/// are under 0.0412, those from 0.0424 on don't), 1e-5 beside a ball or a tilted cylinder (the 5 that
/// differ are at most 0.01, those from 0.0117 on don't).
fn Draft::thin_on_a_cone(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
) -> Bool raise DressError {
  for c in cuts {
    guard c.2 is Flat(a, b) && a != b && at(self.edges, c.1).curve is Circle(..) else {
      continue
    }
    let (f, g) = self.edge_faces(c.1)
    let mut limit = 0.0
    for face in [f, g] {
      let own = match at(self.faces, face).surface {
        Plane(..) => 0.0
        Cone(..) => 0.0425
        Cylinder(frame~, ..) => {
          let axis = frame.x_axis.cross(frame.y_axis)
          let most = fmax(axis.x.abs(), fmax(axis.y.abs(), axis.z.abs()))
          if most > 1.0 - 1.0e-12 {
            0.0
          } else {
            0.0105
          }
        }
        _ => 0.0105
      }
      limit = fmax(limit, own)
    }
    let turn = self.normal_of(f, c.1).cross(self.normal_of(g, c.1)).len()
    if fmin(a, b) * turn < limit {
      return true
    }
  }
  false
}
