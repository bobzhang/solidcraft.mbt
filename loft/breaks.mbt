// Ported from solidcore-kernel: surface/surface/p6.rs (`calculate_continuities_within`),
// p8.rs (`find_knots_by_max_continuity`), curve/curve/p2.rs (`evaluate_curve_continuity`) and
// topology/brep/p8.rs (`create_faces_from_surface_within`): where a skin is cut into faces.

///|
/// The kernel's continuity angle, in degrees.
const CONTINUITY_ANGLE : Double = 0.5

///|
/// The turn, in degrees, at a corner of two lines that makes two walls:
/// `EFF_ZERO_SQRT * (180.0 / PI)`.
let skin_corner_angle : Double = EFF_ZERO_SQRT * (180.0 / PI)

///|
/// The first two derivatives (in space, by the curve's own parameter) of a rational Bézier
/// span of width `h` at one of its ends.
fn span_end_derivs(
  span : Array[@geom.HPoint],
  h : Double,
  at_end : Bool,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) raise LoftError {
  let p = span.length() - 1
  let q = if at_end { span.rev() } else { span }
  let sign = if at_end { -1.0 } else { 1.0 }
  let a0 = at(q, 0)
  let a1 = at(q, 1)
  let pf = p.to_double()
  let zero = hp(0.0, 0.0, 0.0, 0.0)
  let d1 = combine2(pf, a1, -pf, a0)
  let d2 = if p >= 2 {
    let a2 = at(q, 2)
    let f = pf * (pf - 1.0)
    let s = combine2(1.0, combine2(1.0, a2, -2.0, a1), 1.0, a0)
    h_scaled(s, f)
  } else {
    zero
  }
  let c = h_point(a0)
  let first = (@values.vec3(d1.x, d1.y, d1.z) - c.scale(d1.w)).scale(1.0 / a0.w)
  let second = (@values.vec3(d2.x, d2.y, d2.z) -
  first.scale(2.0 * d1.w) -
  c.scale(d2.w)).scale(1.0 / a0.w)
  (c, first.scale(sign / h), second.scale(1.0 / (h * h)))
}

///|
fn angle_deg(a : @values.Vec3, b : @values.Vec3) -> Double {
  let l = a.len() * b.len()
  if !(l > 0.0) {
    return 0.0
  }
  // the angle from its sine and cosine, exact for small ones
  @det.atan2(a.cross(b).len() / l, a.dot(b) / l) * 180.0 / PI
}

///|
/// The Frenet curvature vector.
fn curvature(d1 : @values.Vec3, d2 : @values.Vec3) -> @values.Vec3 {
  let l = d1.len()
  let across = d1.cross(d2)
  let k = across.len() / (l * l * l)
  let n = across.cross(d1)
  if n.len() > 0.0 {
    n.scale(k / n.len())
  } else {
    v3(0.0, 0.0, 0.0)
  }
}

///|
/// Whether a curve is at most G1 at the joint of two spans, tangents within `angle` degrees
/// taken as one: a corner, or a joint with neither one speed nor one curvature.
fn at_most_g1(
  left : (@values.Vec3, @values.Vec3, @values.Vec3),
  right : (@values.Vec3, @values.Vec3, @values.Vec3),
  angle : Double,
) -> Bool {
  let (_, a1, a2) = left
  let (_, b1, b2) = right
  if a1.len() < EFF_ZERO * (1.0 + largest(a1)) ||
    b1.len() < EFF_ZERO * (1.0 + largest(b1)) {
    return true
  }
  if angle_deg(a1, b1) > angle {
    return true
  }
  let zone = 1.0e-6
  if (a1 - b1).len() < zone * (1.0 + fmax(largest(a1), largest(b1))) {
    return false
  }
  let k1 = curvature(a1, a2)
  let k2 = curvature(b1, b2)
  let c1 = k1.len()
  let c2 = k2.len()
  if !(c1.is_finite() && c2.is_finite()) {
    return true
  }
  let gap = EFF_ZERO_SQRT / 10.0 * (1.0 + fmax(c1, c2))
  if c1 > gap && c2 > gap {
    (c1 - c2).abs() > gap || angle_deg(k1, k2) > angle
  } else {
    (k1 - k2).len() > gap
  }
}

///|
/// The skin's inner knots along the sections where it is at most G1.
fn Skin::creases(self : Skin, angle : Double) -> Array[Double] raise LoftError {
  let mut samples : Array[Double] = []
  for i, u in self.u_knots {
    if i == 0 || u != self.u_knots[i - 1] {
      samples.push(u)
    }
  }
  let first = at(samples, 0)
  let last = at(samples, samples.length() - 1)
  if samples.length() == 2 {
    samples.push(0.5 * (first + last))
  } else if samples.length() > 5 {
    samples = [
      first,
      first + 0.345 * (last - first),
      0.5 * (first + last),
      first + 0.845 * (last - first),
      last,
    ]
  }
  let out : Array[Double] = []
  for u in samples {
    let c = self.iso_u(u)
    let p = at(c.points, 0)
    if c.points.iter().all(q => (h_point(q) - h_point(p)).len() <= EFF_ZERO) {
      continue
    }
    let (spans, widths) = beziers(c)
    let mut v = at(c.knots, 0)
    let inner = interior(c.degree, c.knots)
    for i in 1..<spans.length() {
      v = at(inner, i - 1).0
      if at_most_g1(
          span_end_derivs(spans[i - 1], widths[i - 1], true),
          span_end_derivs(spans[i], widths[i], false),
          angle,
        ) &&
        !out.contains(v) {
        out.push(v)
      }
    }
    ignore(v)
  }
  out.sort()
  out
}

///|
/// The skin cut where its faces are: at its creases along the sections, and at those of
/// `corners` where lines turn at all, and at all `seams`.
fn Skin::pieces(
  self : Skin,
  corners : Array[Double],
  seams~ : Array[Double] = [],
) -> Array[Skin] raise LoftError {
  let cuts = self.creases(CONTINUITY_ANGLE)
  if !corners.is_empty() {
    for v in self.creases(skin_corner_angle) {
      if corners.contains(v) && !cuts.contains(v) {
        cuts.push(v)
      }
    }
    cuts.sort()
  }
  if !seams.is_empty() {
    for v in seams {
      if !cuts.contains(v) {
        cuts.push(v)
      }
    }
    cuts.sort()
  }
  let out : Array[Skin] = []
  let mut rest = self
  for v in cuts {
    let (a, b) = rest.split_v(v)
    out.push(a)
    rest = b
  }
  out.push(rest)
  out
}

///|
/// Whether two pieces of a profile that meet are swept along a spline as one wall: the kernel cuts the swept
/// surface where it is at most G1, each piece kept in its own parameter from 0 to 1. So a line runs on into an
/// arc where both have one speed.
fn swept_as_one(a : @values.Seg2, b : @values.Seg2) -> Bool raise LoftError {
  let plane : @values.Plane = {
    origin: @values.vec3_zero,
    x: v3(1.0, 0.0, 0.0),
    y: v3(0.0, 1.0, 0.0),
  }
  let derivs = (s : @values.Seg2, at_end : Bool) => {
    let (spans, widths) = beziers(segment_curve(plane, s, false))
    let k = if at_end { spans.length() - 1 } else { 0 }
    span_end_derivs(at(spans, k), at(widths, k), at_end)
  }
  !at_most_g1(derivs(a, true), derivs(b, false), CONTINUITY_ANGLE)
}

///|
/// Which pieces of loops run on into the next one's wall, by their numbers counted through the loops. The seam
/// of a loop stays a crease.
fn runs_on(loops : Array[@values.Loop2]) -> Array[Bool] raise LoftError {
  let out = []
  for l in loops {
    for i, s in l.segs {
      out.push(i + 1 < l.segs.length() && swept_as_one(s, at(l.segs, i + 1)))
    }
  }
  out
}
