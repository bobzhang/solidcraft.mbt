// `solidcore-nurbs/src/net.rs`: a B-spline given as data (degrees, full knot vectors,
// control points, optional weights) as the record's spline: the checks a net must pass,
// the homogeneous products `(x·w, y·w, z·w, w)` (one rounding each), and unclamped knot
// vectors clamped by knot insertion (`segment_data`): no refit, the same surface up to the
// rounding of the insertion's affine combinations.
//
// The refusals are typed (`NetFault`); their text is the words STEP import gave.
//
// `split_knots` holds the check a net given to make one face meets that a file is not held
// to: no interior knot that splits the surface in two.

///|
/// Most control points one spline direction may carry (`cad_values::brep`).
pub const MAX_SPLINE_CONTROLS : Int32 = 131_072

///|
/// The two spline kinds of the record's `cad_values::brep::Surface`, whose other kinds are
/// not ported yet.
#derive(Eq, Debug)
pub(all) enum Surface {
  /// A tensor-product B-spline: `points[i][j]`, i along u.
  Spline(
    u_knots~ : Array[Double],
    v_knots~ : Array[Double],
    points~ : Array[Array[@values.Vec3]],
  )
  /// A NURBS surface: homogeneous `(x*w, y*w, z*w, w)` coefficients.
  RationalSpline(
    u_knots~ : Array[Double],
    v_knots~ : Array[Double],
    homogeneous~ : Array[Array[(Double, Double, Double, Double)]],
  )
}

///|
/// Why clamping a spline's unclamped knot vector failed (`clamped`).
#derive(Eq, Debug)
pub(all) suberror ClampFault {
  /// The knot insertion refused (its own reason).
  Segment(SegmentError)
  /// The clamped spline would have more control points than the record takes.
  TooManyPoints(Int32)
}

///|
pub impl Show for ClampFault with fn output(self, logger) {
  logger.write_string(
    match self {
      Segment(e) => e.to_string()
      TooManyPoints(n) =>
        "not supported yet: a B-spline with \{n} control points"
    },
  )
}

///|
pub extend ClampFault with Show::{to_string}

///|
/// Why a net is not a record spline. The text of each is STEP import's message for it.
#derive(Eq, Debug)
pub(all) suberror NetFault {
  /// A degree outside `1..=MAX_SPLINE_DEGREE`.
  Degree(Int32)
  /// A control-point count along one direction outside `2..=MAX_SPLINE_CONTROLS`.
  Count(Int32)
  /// A knot vector whose length is not the count plus the degree plus one: the knots given,
  /// the control points along that direction and the degree along it.
  KnotCount(knots~ : Int32, count~ : Int32, degree~ : Int32)
  /// A knot that is not a finite number, or knots that decrease.
  Knots
  /// `knots[degree] >= knots[count]`: no parameter range.
  EmptyDomain
  /// A control point coordinate that is not a finite number.
  Point
  /// A weight that is not a finite number above zero.
  Weight
  /// Rows of control points of unequal length.
  Ragged
  /// Weights not laid out as the control points (`surface`: a surface's, else a curve's).
  WeightLayout(surface~ : Bool)
  /// A weighted control point `x·w` (or one clamping makes) that is not a finite number.
  NotFinite
  /// Clamping an unclamped knot vector failed (`surface`: a surface's, else a curve's).
  Clamp(surface~ : Bool, why~ : ClampFault)
  /// A record spline whose knot vector is not clamped at its domain's ends (`degree + 1`
  /// equal knots at each end), as a face is made on (not a STEP message: STEP clamps
  /// first).
  Unclamped
  /// A control point with a coordinate farther than `bound` from the origin, in the net's
  /// length unit (not a STEP message).
  TooFar(bound~ : Double)
}

///|
pub impl Show for NetFault with fn output(self, logger) {
  logger.write_string(
    match self {
      Degree(d) => "not supported yet: a B-spline of degree \{d}"
      Count(n) => "not supported yet: a B-spline with \{n} control points"
      KnotCount(knots~, count~, degree~) =>
        "B-spline with \{knots} knots for \{count} points of degree \{degree}"
      Knots => "a B-spline whose knots are not finite and increasing"
      EmptyDomain => "a B-spline whose parameter domain is empty"
      Point => "a B-spline control point that is not a finite number"
      Weight => "a B-spline weight that is not a positive number"
      Ragged => "ragged B-spline surface"
      WeightLayout(surface=true) =>
        "B-spline surface weights and points differ in number"
      WeightLayout(surface=false) =>
        "B-spline weights and points differ in number"
      NotFinite =>
        "a B-spline whose weighted control points are not finite numbers"
      Clamp(surface=true, why~) =>
        "an unclamped B-spline surface: \{why.to_string()}"
      Clamp(surface=false, why~) =>
        "an unclamped B-spline curve: \{why.to_string()}"
      Unclamped =>
        "a B-spline whose knots are not clamped at the ends of its domain"
      TooFar(bound~) =>
        "a B-spline control point with a coordinate farther than \{shown(bound)} from the origin"
    },
  )
}

///|
pub extend NetFault with Show::{to_string}

///|
/// A B-spline curve of `degree` on its full knot vector `knots` over `points`, rational
/// with `weights` when given, as the record holds it: the knots and the homogeneous control
/// points (`w` 1 without weights), an unclamped knot vector clamped by knot insertion
/// (`clamped`: no refit, the same curve up to the insertion's rounding).
///
/// Raises the `NetFault` the net meets first.
pub fn curve_net(
  degree : Int32,
  knots : ArrayView[Double],
  points : ArrayView[@values.Vec3],
  weights? : ArrayView[Double],
) -> (Array[Double], Array[@geom.HPoint]) raise NetFault {
  check_spline(degree, knots.length(), points.length())
  check_knot_values(degree, points.length(), knots)
  check_points(points)
  if weights is Some(w) {
    check_weights(w)
    if w.length() != points.length() {
      raise WeightLayout(surface=false)
    }
  }
  let homogeneous = points.mapi((i, p) => {
    match weights {
      None => @geom.HPoint::{ x: p.x, y: p.y, z: p.z, w: 1.0, }
      Some(w) => product(p, w[i])
    }
  })
  finite_homogeneous(homogeneous)
  let (knots, homogeneous) = clamped(degree, knots, homogeneous) catch {
    why => raise Clamp(surface=false, why~)
  }
  finite_homogeneous(homogeneous)
  (knots, homogeneous)
}

///|
/// `(x·w, y·w, z·w, w)`, one multiplication each.
fn product(p : @values.Vec3, w : Double) -> @geom.HPoint {
  { x: p.x * w, y: p.y * w, z: p.z * w, w, }
}

///|
/// A B-spline surface of degrees `(u, v)` on full knot vectors `(u, v)` over `points` (row
/// i along u, entry j along v), rational with `weights` when given: the record's spline
/// surface, unclamped knots in either direction clamped by knot insertion, line by line (no
/// refit: the same surface up to the insertion's rounding). A polynomial net's points and
/// knots go into the record as they are given (clamped knots), a rational one's as the
/// products `x·w`, one IEEE multiplication each.
///
/// The caller bounds the total number of points first (STEP import by its reader's budget, a
/// given net by the most a face's net is read back with): this checks each direction's.
///
/// Raises the `NetFault` the net meets first.
pub fn tensor_net(
  degree : (Int32, Int32),
  knots : (ArrayView[Double], ArrayView[Double]),
  points : ArrayView[Array[@values.Vec3]],
  weights? : ArrayView[Array[Double]],
) -> Surface raise NetFault {
  let (u_degree, v_degree) = degree
  let (u_knots, v_knots) = knots
  let nu = points.length()
  let nv = match points {
    [first, ..] => first.length()
    [] => 0
  }
  check_spline(u_degree, u_knots.length(), nu)
  check_spline(v_degree, v_knots.length(), nv)
  check_knot_values(u_degree, nu, u_knots)
  check_knot_values(v_degree, nv, v_knots)
  for row in points {
    check_points(row)
  }
  if weights is Some(w) {
    for row in w {
      check_weights(row)
    }
  }
  if points.any(r => r.length() != nv) {
    raise Ragged
  }
  if weights is Some(w) && (w.length() != nu || w.any(r => r.length() != nv)) {
    raise WeightLayout(surface=true)
  }
  // Control point (i, j) is row i (along u), entry j (along v), homogeneous.
  let rows = points.mapi((i, r) => {
    r.mapi((j, p) => {
      product(
        p,
        match weights {
          Some(w) => w[i][j]
          None => 1.0
        },
      )
    })
  })
  // Unclamped knots in either direction are clamped by knot insertion, line by line: every
  // row is a spline in v on the v knots, every column one in u on the u knots, and
  // inserting the same knots into each gives the surface's.
  for row in rows {
    finite_homogeneous(row)
  }
  let (v_knots, rows) = clamped_lines(v_degree, v_knots, rows)
  let (u_knots, columns) = clamped_lines(u_degree, u_knots, transposed(rows))
  let rows = transposed(columns)
  for row in rows {
    finite_homogeneous(row)
  }
  match weights {
    None =>
      Spline(u_knots~, v_knots~, points=rows.map(r => r.map(h => h.xyz())))
    Some(_) =>
      RationalSpline(
        u_knots~,
        v_knots~,
        homogeneous=rows.map(r => r.map(h => (h.x, h.y, h.z, h.w))),
      )
  }
}

///|
/// Every homogeneous control point a finite number: finite coordinates times finite weights
/// can still overflow (the largest number times 2), and so can clamping's knot insertion.
fn finite_homogeneous(points : ArrayView[@geom.HPoint]) -> Unit raise NetFault {
  if points.any(h => !h.is_finite()) {
    raise NotFinite
  }
}

///|
/// Knots that do not decrease and leave the spline of `degree` over `count` points a domain
/// of some width.
fn check_knot_values(
  degree : Int32,
  count : Int32,
  knots : ArrayView[Double],
) -> Unit raise NetFault {
  if !finite_in_order(knots) {
    raise NetFault::Knots
  }
  guard knots.get(degree) is Some(a) && knots.get(count) is Some(b) && a < b else {
    raise EmptyDomain
  }
}

///|
fn check_points(points : ArrayView[@values.Vec3]) -> Unit raise NetFault {
  if points.any(p => !p.is_finite()) {
    raise NetFault::Point
  }
}

///|
/// Weights that are finite numbers above zero.
fn check_weights(weights : ArrayView[Double]) -> Unit raise NetFault {
  if weights.any(w => !(w.is_finite() && w > 0.0)) {
    raise Weight
  }
}

///|
/// A spline of `degree` with `knots` knots over `count` control points, within the record's
/// budgets.
fn check_spline(
  degree : Int32,
  knots : Int32,
  count : Int32,
) -> Unit raise NetFault {
  if degree < 1 || degree > MAX_SPLINE_DEGREE {
    raise NetFault::Degree(degree)
  }
  if count < 2 || count > MAX_SPLINE_CONTROLS {
    raise Count(count)
  }
  if knots != count + degree + 1 {
    raise KnotCount(knots~, count~, degree~)
  }
}

///|
/// The degrees `(u, v)` of the record's B-spline surface `surface`, polynomial or rational
/// (`None`: another surface, of which this package has none), once it is one a face is made
/// on as it is: rows of equal length, degrees from the knot counts within the record's
/// budgets, knots finite, not decreasing and clamped at the domain's ends, a domain of some
/// width, control points finite with every coordinate within `bound` of the origin (a
/// rational point's `x·w` within `bound·w`), weights finite and above zero. Comparisons and
/// products only: nothing is changed or made, and the work is one pass over the net.
///
/// Raises the `NetFault` the first offending part meets.
pub fn record_spline(
  surface : Surface,
  bound : Double,
) -> (Int32, Int32)? raise NetFault {
  let (u, v, rows) = match surface {
    Spline(u_knots~, v_knots~, points~) =>
      (u_knots, v_knots, points.map(r => r.length()))
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (u_knots, v_knots, homogeneous.map(r => r.length()))
  }
  let nu = rows.length()
  let nv = rows.get(0).unwrap_or(0)
  if rows.any(n => n != nv) {
    raise Ragged
  }
  fn degree_of(knots : Array[Double], count : Int32) -> Int32 raise NetFault {
    let degree = knots.length() - count - 1
    if degree < 0 {
      raise KnotCount(knots=knots.length(), count~, degree=0)
    }
    degree
  }

  let du = degree_of(u, nu)
  let dv = degree_of(v, nv)
  check_spline(du, u.length(), nu)
  check_spline(dv, v.length(), nv)
  check_knot_values(du, nu, u)
  check_knot_values(dv, nv, v)
  for direction in [(u, du), (v, dv)] {
    let (knots, d) = direction
    // (compared by their bits, as given)
    let one = (run : ArrayView[Double]) => {
      run.all(k => k.reinterpret_as_int64() == run[0].reinterpret_as_int64())
    }
    if !one(knots[:d + 1]) || !one(knots[knots.length() - d - 1:]) {
      raise Unclamped
    }
  }
  let within = (x : Double, scale : Double) => x.abs() <= bound * scale
  match surface {
    Spline(points~, ..) =>
      for row in points {
        for p in row {
          if !p.is_finite() {
            raise NetFault::Point
          }
          if !(within(p.x, 1.0) && within(p.y, 1.0) && within(p.z, 1.0)) {
            raise TooFar(bound~)
          }
        }
      }
    RationalSpline(homogeneous~, ..) => {
      for row in homogeneous {
        for h in row {
          let (x, y, z, w) = h
          finite_homogeneous([{ x, y, z, w, }])
        }
      }
      for row in homogeneous {
        for h in row {
          let (x, y, z, w) = h
          if !(w > 0.0) {
            raise Weight
          }
          if !(within(x, w) && within(y, w) && within(z, w)) {
            raise TooFar(bound~)
          }
        }
      }
    }
  }
  Some((du, dv))
}

///|
/// A spline of `degree` on `knots` over `homogeneous` control points with an unclamped knot
/// vector (a periodic spline written with uniform knots, its first points repeated at its
/// end) as the same spline over `[knots[degree], knots[n]]` clamped there by knot insertion
/// (no refit: the same spline up to the rounding of the insertion's affine combinations):
/// its parameters unchanged, its ends its own points, as every evaluator and pcurve takes a
/// spline, and a closed one's first and last points one. A clamped one comes back as it is.
///
/// Raises the knot insertion's refusal, or `TooManyPoints` for more control points than the
/// record takes.
pub fn clamped(
  degree : Int32,
  knots : ArrayView[Double],
  homogeneous : ArrayView[@geom.HPoint],
) -> (Array[Double], Array[@geom.HPoint]) raise ClampFault {
  let n = homogeneous.length()
  guard degree >= 0 &&
    knots.get(degree) is Some(a) &&
    knots.get(n) is Some(z) &&
    !(knots[:degree + 1].all(k => k == a) && knots[n:].all(k => k == z)) else {
    return (knots.to_owned(), homogeneous.to_owned())
  }
  let (knots, controls) = segment_data(degree, knots, homogeneous, a, z) catch {
    e => raise Segment(e)
  }
  if controls.length() > MAX_SPLINE_CONTROLS {
    raise TooManyPoints(controls.length())
  }
  (knots, controls)
}

///|
/// Each of `lines`, a spline of `degree` on `knots`, clamped (`clamped`), and the knots they
/// share after it.
fn clamped_lines(
  degree : Int32,
  knots : ArrayView[Double],
  lines : Array[Array[@geom.HPoint]],
) -> (Array[Double], Array[Array[@geom.HPoint]]) raise NetFault {
  let mut shared = knots.to_owned()
  let out = lines.map(line => {
    let (k, c) = clamped(degree, knots, line) catch {
      why => raise Clamp(surface=true, why~)
    }
    shared = k
    c
  })
  (shared, out)
}

///|
/// `grid`'s columns as rows (as many as its first row has entries).
pub fn[T] transposed(grid : ArrayView[Array[T]]) -> Array[Array[T]] {
  let width = match grid {
    [first, ..] => first.length()
    [] => 0
  }
  Array::makei(width, j => grid.filter_map(r => r.get(j)))
}

///|
/// Why a clamped knot vector cannot bound one face as given (`split_knots`, and the kernel's
/// knot rule the caller applies).
#derive(Eq, Debug)
pub(all) suberror SpacingFault {
  /// Two knots that differ but that the kernel's constructors would merge into one or
  /// spread apart (closer than its parameter tolerance), so a face would not be on the
  /// knots given.
  TooClose(values~ : (Double, Double))
  /// An interior knot repeated `degree + 1` times or more: the surface is two pieces there,
  /// which no one face is. The knot's value and how many times it is repeated.
  Split(value~ : Double, multiplicity~ : Int32)
}

///|
pub impl Show for SpacingFault with fn output(self, logger) {
  logger.write_string(
    match self {
      TooClose(values=(a, b)) =>
        "knots \{shown(a)} and \{shown(b)} are different but closer than the kernel keeps knots apart (1.2e-8 of the parameter)"
      Split(value~, multiplicity~) =>
        "the interior knot \{shown(value)} is repeated \{multiplicity} times, which splits the surface in two"
    },
  )
}

///|
pub extend SpacingFault with Show::{to_string}

///|
/// The check a clamped knot vector of `degree` (as `tensor_net` leaves it) meets to bound one
/// face: no interior knot is repeated `degree + 1` times or more. Knots the kernel would read
/// apart from how they are given (too close to tell apart) are the kernel's own rule
/// (`solidcore::nurbs::nurbs_crv::knots_fixup_would_move`), which the caller applies and
/// reports as `TooClose`. Comparisons only: no knot is changed.
///
/// Raises `Split` for the first such knot.
pub fn split_knots(
  knots : ArrayView[Double],
  degree : Int32,
) -> Unit raise SpacingFault {
  let count = knots.length()
  let mut i = 0
  while i < count {
    let value = knots[i]
    let mut end = i
    while end < count && knots[end] == value {
      end += 1
    }
    let multiplicity = end - i
    if value != knots[0] && value != knots[count - 1] && multiplicity > degree {
      raise Split(value~, multiplicity~)
    }
    i += multiplicity.max(1)
  }
}
