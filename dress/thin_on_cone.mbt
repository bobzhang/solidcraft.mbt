// New in this port, not ported: what the design is told of a narrow chamfer with two distances beside
// a cone, which SolidCraft's app makes wider than they say.

///|
const THIN_ON_A_CONE_NOTE : String = "this chamfer has the two distances given, and SolidCraft may make one this narrow beside a cone much wider"

///|
/// Whether one of the chamfers `cuts` runs round a cone with two distances of which the smaller is so
/// small that the app takes off more than they say. Found from the app's volumes, not derived: of 182
/// chamfers on cones of 12 slants the 71 with the smaller distance times the sine of the angle
/// between the faces' normals up to 0.0412 have it, by 0.3 % to 350 % of what they take off, and the
/// 111 from 0.0424 on don't. With equal distances, and between flat faces and cylinders, it has none.
fn Draft::thin_on_a_cone(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
) -> Bool raise DressError {
  for c in cuts {
    guard c.2 is Flat(a, b) && a != b && at(self.edges, c.1).curve is Circle(..) else {
      continue
    }
    let (f, g) = self.edge_faces(c.1)
    guard at(self.faces, f).surface is Cone(..) ||
      at(self.faces, g).surface is Cone(..) else {
      continue
    }
    let turn = self.normal_of(f, c.1).cross(self.normal_of(g, c.1)).len()
    if fmin(a, b) * turn < 0.0425 {
      return true
    }
  }
  false
}
