// `solidcore-nurbs/src/lib.rs`: the bounds the B-spline modules share.
//
// The B-spline basis a kernel and the applications built on it share: the knot
// span used at a parameter, the basis functions alive on it and their
// derivatives (Piegl & Tiller, *The NURBS Book*, A2.1-A2.3, eq. 2.5, 2.7 and
// 2.9), on knot vectors given as plain numbers, and the splines built on it.

///|
/// The highest spline degree the evaluator takes.
pub const MAX_SPLINE_DEGREE : Int32 = 16

///|
/// Basis slots for the highest evaluable degree.
pub const W : Int32 = 17
