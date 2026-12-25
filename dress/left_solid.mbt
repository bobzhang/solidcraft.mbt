// New in this port, not ported: shells that SolidCraft's app (0.70.0) doesn't make. Where a pocket is
// sunk from a face just two walls from the opened one and its floor's wall comes out there, its
// kernel refuses the walls, or now and then leaves the body as it was without a word: 37 of 37 such
// shells asked for, 35 of them with an error.

///|
const LEFT_SOLID_NOTE : String = "SolidCraft leaves this body solid; this port hollows it"

///|
/// Whether a shell with its walls `into` the body is one of those.
fn Draft::left_solid(
  self : Draft,
  opened : Array[Int32],
  into : Double,
) -> Bool raise DressError {
  let flat = (i : Int32) => at(self.faces, i).surface is Plane(..)
  // how far the face `b` lies behind the face `a`, if they face opposite ways
  let behind = (a : Int32, b : Int32) => {
    let (p, n) = self.flat_face(a)
    let (q, m) = self.flat_face(b)
    if (n + m).len() < 1.0e-9 {
      Some((q - p).dot(m))
    } else {
      None
    }
  }
  for pocket in self.sunk_pockets() {
    guard pocket.1 is [mouth] && flat(mouth) else { continue }
    for o in opened {
      guard flat(o) &&
        behind(o, mouth) is Some(d) &&
        (d - 2.0 * into).abs() <= 1.0e-6 else {
        continue
      }
      for f in pocket.0 {
        if flat(f) && behind(o, f) is Some(d) && d > 0.0 && d < into - 1.0e-6 {
          return true
        }
      }
    }
  }
  false
}
