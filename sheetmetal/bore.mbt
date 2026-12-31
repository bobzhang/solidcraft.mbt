// Bores lying in a flat panel, drilled into its rim: `surface_hole_cut` of
// `crates/doc/src/eval_more.rs` and `SheetBore` of `crates/doc/src/sheet.rs`.

///|
/// A straight round bore of a panel, in that panel's chart: from `base` along `axis` for `height`,
/// a hair past the rim where the panel's material ends.
pub(all) struct SheetBore {
  panel : Int32
  base : @values.Vec3
  axis : @values.Vec3
  radius : Double
  height : Double
}

///|
/// The bore that a drill from `base` along the unit `axis` for `height` is of the one flat panel it
/// runs along, inside its thickness. `None` where it is none.
pub fn Sheet::bore_along(
  self : Sheet,
  base : @values.Vec3,
  axis : @values.Vec3,
  radius : Double,
  height : Double,
) -> SheetBore? raise SheetError {
  let t = self.rule.thickness
  let tol = 1.0e-7
  let flat = self.settle().0.flat()
  let pieces = flat.pieces()
  let mut found : SheetBore? = None
  for i, place in self.all_charts() {
    if !self.unfolded && at(self.panels, i).wound is Some(_) {
      continue
    }
    let inverse = place.inverse()
    let b = inverse.point(base)
    let a = inverse.vector(axis)
    if a.z.abs() > 1.0e-9 || b.z - radius > t + tol || b.z + radius < -tol {
      continue
    }
    let back = at(flat.places, i).inverse()
    let mut ends : (Double, Double)? = None
    for p in pieces {
      if p.0 == OfPanel(i) || (p.0 is TabOf(panel~, ..) && panel == i) {
        let own = carried(back, p.1)
        if extent_across(own, v2(b.x, b.y), v2(a.x, a.y)) is Some((lo, hi)) {
          ends = match ends {
            Some((l, h)) => Some((fmin(l, lo), fmax(h, hi)))
            None => Some((lo, hi))
          }
        }
      }
    }
    guard ends is Some((s0, s1)) else { continue }
    let u0 = fmax(s0, fmin(height, 0.0))
    let u1 = fmin(s1, fmax(height, 0.0))
    if !(u0 < u1) {
      continue
    }
    guard b.z - radius > tol && b.z + radius < t - tol && found is None else {
      return None
    }
    let hair = t * 1.0e-2
    let before = if u0 <= s0 + tol { hair } else { 0.0 }
    let after = if u1 >= s1 - tol { hair } else { 0.0 }
    found = Some({
      panel: i,
      base: b + a.scale(u0 - before),
      axis: a,
      radius,
      height: u1 - u0 + before + after,
    })
  }
  found
}
