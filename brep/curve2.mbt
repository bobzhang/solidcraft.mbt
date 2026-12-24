// Pcurves: solidcore/crates/cad-values/src/brep/curve2.rs.

///|
/// The active parameter interval `(knots[degree], knots[count])`.
pub fn Curve2::interval(self : Curve2) -> (Double, Double)? {
  let (k, count) = match self {
    Spline(knots~, points~) => (knots, points.length())
    RationalSpline(knots~, homogeneous~) => (knots, homogeneous.length())
  }
  match (k.get(k.length() - 1 - count), k.get(count)) {
    (Some(a), Some(b)) => Some((a, b))
    _ => None
  }
}

///|
/// The structure of one pcurve record from outside the kernel, as `Brep::validate` checks an
/// oriented edge's, counted against `budget`.
pub fn check_curve2(c : Curve2, budget : Budget) -> Unit raise Invalid {
  budget.count(1)
  match c {
    Spline(knots=k, points~) => {
      knots(k, points.length(), budget)
      budget.count(points.length())
      require(
        points.all(p => sized(p.x) && sized(p.y)),
        "non-finite or excessive coordinate",
      )
    }
    RationalSpline(knots=k, homogeneous~) => {
      knots(k, homogeneous.length(), budget)
      budget.count(homogeneous.length())
      require(
        homogeneous.all(p => sized(p.x) && sized(p.y) && sized(p.z)),
        "non-finite or excessive coordinate",
      )
      require(
        homogeneous.all(p => p.z >= 1.0e-12),
        "non-positive rational weight",
      )
    }
  }
}
