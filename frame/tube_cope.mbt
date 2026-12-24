// Ported from crates/feature-frames/src/tube_cope.rs: round-tube copes, a tube's straight end cut to
// fit the outside cylinders of mating tubes. How a mate fits the end (the distance of its axis from the
// endpoint, the joint's sine, how far the cut reaches into the tube and where it lies along the mate),
// and the cut unwrapped onto the tube's outside as a 1:1 template with a bounded interpolation error.
//
// The cut is where each mate's outside cylinder leaves the tube. At section angle `theta` the tube's
// outside point is `radial = r * (x*cos(theta) + y*sin(theta))`. For a mate of radius `R` whose axis `m`
// meets the tube's at the endpoint, with `c = axis . m`, `w = radial . m` and `a = 1 - c^2`, the point
// `radial + t*axis` leaves the cylinder at the larger root
// `t = (c*w + sqrt(w^2 + a*(R^2 - r^2))) / a`. The stock beyond the largest such `t` over the mates
// survives.
//
// Left out: cancelling a template, and its half of one test.

///|
/// Sketch roundoff (mm) by which a mate's axis may miss the endpoint and still be snapped to it.
pub const AXIS_SNAP : Double = 1.0e-7

///|
/// The smallest joint sine a cope takes: below it the cut runs too far along the tube.
pub const MIN_SINE : Double = 1.0e-3

///|
/// Clearance (mm) a cut keeps from a mate's ends and from the tube's other end or bend.
const COPE_CLEAR : Double = 1.0e-5

///|
/// Fewest template segments, however loose the tolerance.
const MIN_COPE_SEGMENTS : Double = 16.0

///|
/// The straight end of a tube: `axis` into the stock, `axis = x × y`, and the straight length.
#derive(Eq, @debug.Debug)
pub(all) struct Terminal {
  origin : @values.Vec3
  axis : @values.Vec3
  x : @values.Vec3
  y : @values.Vec3
  length : Double
}

///|
/// A mating tube's outside cylinder, and how far its own copes reach in from its two ends.
#derive(Eq, @debug.Debug)
pub(all) struct Mate {
  origin : @values.Vec3
  axis : @values.Vec3
  radius : Double
  length : Double
  coped_start : Double
  coped_end : Double
}

///|
#derive(Eq, @debug.Debug)
pub(all) struct Box3 {
  min : @values.Vec3
  max : @values.Vec3
}

///|
/// Where a mate's axis starts once snapped to the endpoint, and how far the cut reaches in.
#derive(Eq, @debug.Debug)
pub(all) struct CopeFit {
  origin : @values.Vec3
  depth : Double
}

///|
/// Why a mate can't be used.
#derive(Eq, @debug.Debug)
pub(all) enum CopeRefusal {
  OffAxis(Double)
  Smaller(mate_diameter~ : Double, tube_diameter~ : Double)
  Parallel(Double)
  PastTerminal
  MateEnd
  MateCope
  MeetsOther
}

///|
/// Why a cut can't be unwrapped.
#derive(Eq, @debug.Debug)
pub(all) enum TemplateRefusal {
  TooManySegments
  OutsideDepth
}

///|
/// A cut unwrapped: x is arc length on the outside from the seam, y the station into the stock.
#derive(Eq, @debug.Debug)
pub(all) struct CopeTemplate {
  points : Array[(Double, Double)]
  seam_direction : @values.Vec3
  circumference : Double
  outer_diameter : Double
}

///|
/// The square root of `x`, zero for an `x` not above zero: a cosine a rounding past 1 gives a sine
/// of zero.
fn root(x : Double) -> Double {
  if x <= 0.0 {
    0.0
  } else {
    x.sqrt()
  }
}

///|
fn unit3(v : @values.Vec3) -> @values.Vec3 raise FrameError {
  guard v.normalized() is Some(u) else {
    raise Invalid("invalid input: zero-length vector")
  }
  u
}

///|
/// Whether two boxes meet, touching counted.
fn Box3::meets(self : Box3, o : Box3) -> Bool {
  self.min.x <= o.max.x &&
  o.min.x <= self.max.x &&
  self.min.y <= o.max.y &&
  o.min.y <= self.max.y &&
  self.min.z <= o.max.z &&
  o.min.z <= self.max.z
}

///|
fn padded(min : @values.Vec3, max : @values.Vec3, pad : Double) -> Box3 {
  let p = @values.vec3(pad, pad, pad)
  { min: min - p, max: max + p, }
}

///|
/// A box holding a straight swept piece from `a` to `b` whose section reaches `pad` from its
/// centreline.
pub fn line_box(a : @values.Vec3, b : @values.Vec3, pad : Double) -> Box3 {
  padded(
    @values.vec3(fmin(a.x, b.x), fmin(a.y, b.y), fmin(a.z, b.z)),
    @values.vec3(fmax(a.x, b.x), fmax(a.y, b.y), fmax(a.z, b.z)),
    pad,
  )
}

///|
/// A box holding a circular bend through `a` about `center` whose section reaches `pad` from its
/// centreline: the ball of the bend's radius plus `pad` about its centre.
pub fn arc_box(a : @values.Vec3, center : @values.Vec3, pad : Double) -> Box3 {
  padded(center, center, a.dist(center) + pad)
}

///|
fn near_origin(v : @values.Vec3) -> Bool {
  v.x.is_finite() && v.y.is_finite() && v.z.is_finite() && v.len() <= 2.0e9
}

///|
fn is_unit(v : @values.Vec3) -> Bool {
  near_origin(v) && (v.len() - 1.0).abs() <= 1.0e-8
}

///|
/// The end with its axes rescaled to exactly unit length. `Terminal::ok` accepts axes up to 1e-8 off
/// unit length, but the cut's formulas assume unit axes, and near `MIN_SINE` the sine taken from
/// `1 - cosine^2` magnifies that error.
fn Terminal::unit_axes(self : Terminal) -> Terminal raise FrameError {
  { ..self, axis: unit3(self.axis), x: unit3(self.x), y: unit3(self.y), }
}

///|
/// Whether it is a usable end: finite, unit and orthonormal axes with `axis = x × y`, and a straight
/// length in (1e-6, 2e9] mm.
pub fn Terminal::ok(self : Terminal) -> Bool {
  near_origin(self.origin) &&
  is_unit(self.axis) &&
  is_unit(self.x) &&
  is_unit(self.y) &&
  self.x.cross(self.y).dist(self.axis) <= 1.0e-8 &&
  self.x.dot(self.y).abs() <= 1.0e-8 &&
  self.length.is_finite() &&
  self.length > 1.0e-6 &&
  self.length <= 2.0e9
}

///|
fn tube_radius_ok(r : Double) -> Bool {
  r.is_finite() && r >= 0.005 && r <= 5000.0
}

///|
/// Whether it is a usable mate cylinder: finite, a unit axis, radius in [0.005, 5000] mm, length in
/// [1e-6, 2e9] mm and copes reaching no less than 0 and no further than its length.
pub fn Mate::ok(self : Mate) -> Bool {
  let within = (v : Double) => v >= 0.0 && v <= self.length
  near_origin(self.origin) &&
  is_unit(self.axis) &&
  tube_radius_ok(self.radius) &&
  self.length.is_finite() &&
  self.length >= 1.0e-6 &&
  self.length <= 2.0e9 &&
  within(self.coped_start) &&
  within(self.coped_end)
}

///|
/// The end of a swept path as a `Terminal`, from the section plane there (`origin`, unit `x` and `y`,
/// its normal `x × y` along the path) and the straight length from it. At the path's start the stock
/// lies along the normal; at its end (`at_end`) it lies against it, and `y` turns over so that
/// `y = axis × x` still.
pub fn terminal_at(
  origin : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
  length : Double,
  at_end : Bool,
) -> Terminal raise FrameError {
  let normal = x.cross(y)
  let t : Terminal = if at_end {
    { origin, axis: -normal, x, y: -y, length, }
  } else {
    { origin, axis: normal, x, y, length, }
  }
  if !t.ok() {
    raise Invalid(
      "the section plane at a tube's end is not orthonormal or its length is out of range",
    )
  }
  t
}

///|
/// Fit mate `m` to this end of a tube of outside radius `radius`, whose other swept pieces lie in the
/// boxes `others`. A mate the cut cannot use is answered as a `CopeRefusal`.
///
/// The cut covers the whole end disk only when the mate's axis meets the endpoint, the mate is at
/// least as large as the tube and the joint is not nearly parallel; then its removed part joins the
/// end. Over the tube's section it reaches at most `(R + |c|*r)/sine` into the tube, and spans
/// `along + min(0, c*depth) - r*sine .. along + max(0, c*depth) + r*sine` along the mate, where `along`
/// is the endpoint's station on the mate's axis.
pub fn Terminal::fit(
  self : Terminal,
  radius : Double,
  m : Mate,
  others : Array[Box3],
) -> Result[CopeFit, CopeRefusal] raise FrameError {
  if !self.ok() || !m.ok() || !tube_radius_ok(radius) {
    raise Invalid("a tube end, mate cylinder or tube radius is out of range")
  }
  let t = self.unit_axes()
  let axis = unit3(m.axis)
  let q = t.origin - m.origin
  let along = q.dot(axis)
  let distance = (q - axis.scale(along)).len()
  let cosine = t.axis.dot(axis)
  let sine = root(1.0 - cosine * cosine)
  if distance > AXIS_SNAP {
    return Err(OffAxis(distance))
  }
  if m.radius < radius {
    return Err(
      Smaller(mate_diameter=m.radius * 2.0, tube_diameter=radius * 2.0),
    )
  }
  if sine < MIN_SINE {
    return Err(Parallel(sine))
  }
  let origin = t.origin - axis.scale(along)
  let depth = (m.radius + cosine.abs() * radius) / sine
  if depth >= t.length - COPE_CLEAR {
    return Err(PastTerminal)
  }
  let lo = along + fmin(cosine * depth, 0.0) - radius * sine
  let hi = along + fmax(cosine * depth, 0.0) + radius * sine
  if lo <= COPE_CLEAR || hi >= m.length - COPE_CLEAR {
    return Err(MateEnd)
  }
  if lo <= m.coped_start + COPE_CLEAR ||
    hi >= m.length - m.coped_end - COPE_CLEAR {
    return Err(MateCope)
  }
  let tool = line_box(origin, origin + axis.scale(m.length), m.radius)
  if others.any(b => b.meets(tool)) {
    return Err(MeetsOther)
  }
  Ok({ origin, depth, })
}

///|
/// The cope of this end of a tube of outside radius `radius` against `mates` (each a unit axis and a
/// radius) reaching at most `depth`, unwrapped from `seam` (radians from the end's `x`, right-handed
/// about its axis) with at most `tolerance` mm between the drawn and the true cut, in at most
/// `max_segments` segments.
///
/// Each exit station has the derivative bound `L = r*(1 + |c|)/sine`, and their maximum the largest of
/// those, even at cusps and where one mate takes over from another. With angular step `h` the axial
/// interpolation error is at most `L*h/2` and the wrapped radial sag at most `r*h^2/8`; each gets half
/// the tolerance.
pub fn Terminal::template(
  self : Terminal,
  radius : Double,
  mates : Array[(@values.Vec3, Double)],
  depth : Double,
  seam : Double,
  tolerance : Double,
  max_segments : Int32,
) -> Result[CopeTemplate, TemplateRefusal] raise FrameError {
  if !self.ok() ||
    !tube_radius_ok(radius) ||
    mates.is_empty() ||
    !seam.is_finite() ||
    seam.abs() > 1.0e6 ||
    !tolerance.is_finite() ||
    tolerance <= 0.0 ||
    !depth.is_finite() ||
    depth <= 0.0 {
    raise Invalid(
      "a cope template's end, radius, mates, seam, tolerance or depth is out of range",
    )
  }
  let t = self.unit_axes()
  let unusable = FrameError::Invalid(
    "a cope template's mate is not a unit axis at least the tube's size, off parallel",
  )
  let mut lipschitz = 0.0
  for mate in mates {
    let (axis, r) = mate
    if !is_unit(axis) {
      raise unusable
    }
    let cosine = fmax(-1.0, fmin(1.0, t.axis.dot(unit3(axis))))
    let sine = root(1.0 - cosine * cosine)
    if !r.is_finite() || sine < MIN_SINE || r < radius {
      raise unusable
    }
    lipschitz = fmax(lipschitz, radius * (1.0 + cosine.abs()) / sine)
  }
  let step = fmin(tolerance / lipschitz, root(4.0 * tolerance / radius))
  let count = fmax((@values.TAU / step).ceil(), MIN_COPE_SEGMENTS)
  if !count.is_finite() || count > max_segments.to_double() {
    return Err(TooManySegments)
  }
  let n = count.to_int()
  let points = []
  for i in 0..<=n {
    let theta = seam +
      @values.TAU * (if i == n { 0.0 } else { i.to_double() / n.to_double() })
    let radial = (t.x.scale(@det.cos(theta)) + t.y.scale(@det.sin(theta))).scale(
      radius,
    )
    let mut station = 0.0
    for mate in mates {
      let (axis, r) = mate
      let axis = unit3(axis)
      let cosine = t.axis.dot(axis)
      let a = 1.0 - cosine * cosine
      let w = radial.dot(axis)
      let d = w * w + a * (r * r - radius * radius)
      station = fmax(station, (cosine * w + root(d)) / a)
    }
    if !station.is_finite() || station < 0.0 || station > depth + COPE_CLEAR {
      return Err(OutsideDepth)
    }
    points.push((radius * @values.TAU * i.to_double() / n.to_double(), station))
  }
  Ok({
    points,
    seam_direction: t.x.scale(@det.cos(seam)) + t.y.scale(@det.sin(seam)),
    circumference: @values.TAU * radius,
    outer_diameter: 2.0 * radius,
  })
}

///|
/// Whether the two end cuts of one straight tube, reaching `start` and `end` mm in from its two ends,
/// may cross: within its straight `length` they must stay clear of each other. Anything not finite
/// counts as crossing.
pub fn ends_cross(start : Double, end : Double, length : Double) -> Bool {
  !(start.is_finite() && end.is_finite() && length.is_finite()) ||
  start + end >= length - COPE_CLEAR
}
