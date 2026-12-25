// Gussets: the outline of a triangular plate in the corner between two flat faces, and the strips by
// which it must lie on them. Ported from `crates/feature-frames/src/gusset.rs` and
// `crates/feature-frames/src/ops/frame_gusset.rs` (References there: Farin, Curves and Surfaces for
// CAGD, sections 5.2 and 12.4; Piegl and Tiller, The NURBS Book, sections 1.4 and 7.3).
//
// The faces come in with their loops in order, so nothing is chained here, and one plane in the
// plate's own frame stands for the original's two with the matrices between them. Whether the strips are
// covered is for the caller to measure.

///|
/// A gusset's side of the joint plane: half the thickness on either side, all on the positive side, or
/// all on the negative one.
#derive(Eq, @debug.Debug)
pub(all) enum GussetSide {
  Center
  Positive
  Negative
}

///|
/// A gusset's sizes in millimetres: the length on each support, the thickness, the relief of the inner
/// corner, the clip of the outer tips, and the signed offset along the joint.
pub(all) struct GussetSizes {
  leg1 : Double
  leg2 : Double
  thickness : Double
  relief : Double
  clip : Double
  offset : Double
}

///|
/// What a gusset lies on: a plane, its normal out of the material, and the material there in its
/// coordinates.
pub(all) struct GussetSupport {
  plane : @values.Plane
  regions : Array[@values.Region2]
}

///|
/// A strip that a support must cover, in the support plane's coordinates, and the most of its area that
/// may stay uncovered.
pub(all) struct GussetContact {
  region : @values.Region2
  maximum_uncovered : Double
}

///|
/// A gusset's outline in its plane, the levels it is extruded between, and the strips its two supports
/// must cover.
pub(all) struct GussetPlan {
  plane : @values.Plane
  profile : @values.Region2
  start : Double
  end : Double
  contacts : (GussetContact, GussetContact)
}

///|
/// How closely the extent of a curved edge is found, mm.
const EXTENT_TOLERANCE : Double = 1.0e-9

///|
/// Checks that another face of a support lies in the first one's plane (`same_plane`).
pub fn gusset_same_plane(
  first : @values.Plane,
  other : @values.Plane,
  size : Double,
  tolerance : Double,
) -> Unit raise FrameError {
  let n = first.x.cross(first.y)
  let m = other.x.cross(other.y)
  let tilt = m.cross(n).len() * fmax(size, 1.0)
  if !tilt.is_finite() ||
    tilt > tolerance ||
    (other.origin - first.origin).dot(n).abs() > tolerance {
    raise Invalid("gusset support's faces don't lie in one plane")
  }
}

///|
/// The control points of a curved piece with their weights; `None` for a line or an arc.
fn bezier_form(
  s : @values.Seg2,
) -> Array[(@values.Vec2, Double)]? raise FrameError {
  let control = match s {
    Line(..) | Arc(..) => return None
    Cubic(p0~, p1~, p2~, p3~) => [(p0, 1.0), (p1, 1.0), (p2, 1.0), (p3, 1.0)]
    Conic(a~, apex~, b~, w~) => [(a, 1.0), (apex, w), (b, 1.0)]
    Bezier(points) => points.iter().map(p => (p, 1.0)).collect()
  }
  if control.any(c => !c.0.is_finite() || !c.1.is_finite() || c.1 <= 0.0) {
    raise Invalid(
      "gusset support edge has a non-finite point or a weight that isn't positive",
    )
  }
  Some(control)
}

///|
/// The least and the greatest of `e · p` over a piece of an outline.
pub fn seg_extent(
  s : @values.Seg2,
  e : @values.Vec2,
) -> (Double, Double) raise FrameError {
  let a = s.start().dot2(e)
  let b = s.end().dot2(e)
  let mut lo = fmin(a, b)
  let mut hi = fmax(a, b)
  match s {
    Line(..) => ()
    Arc(center~, radius~, start~, sweep~) => {
      let (t0, t1) = if sweep >= 0.0 {
        (start, start + sweep)
      } else {
        (start + sweep, start)
      }
      for extreme in [e.angle(), e.angle() + PI] {
        let turns = ((t0 - extreme) / @values.TAU).ceil()
        if extreme + turns * @values.TAU <= t1 {
          let at = center +
            v2(@det.cos(extreme), @det.sin(extreme)).scale(radius)
          let v = at.dot2(e)
          lo = fmin(lo, v)
          hi = fmax(hi, v)
        }
      }
    }
    _ => {
      let control = bezier_form(s).unwrap_or([])
      let (l, h) = scalar_extent(control.map(c => (c.0.dot2(e) * c.1, c.1)), 24)
      lo = fmin(lo, l)
      hi = fmax(hi, h)
    }
  }
  if !lo.is_finite() || !hi.is_finite() {
    raise Invalid("gusset support edge can't be measured")
  }
  (lo, hi)
}

///|
/// The extent of a rational Bézier curve on a line, its control values as (weight × value, weight),
/// every weight positive: halved until each part lies within its ends.
fn scalar_extent(
  h : Array[(Double, Double)],
  depth : Int32,
) -> (Double, Double) raise FrameError {
  if h.any(c => !c.0.is_finite() || !c.1.is_finite() || c.1 <= 0.0) {
    raise Invalid("gusset support edge has a weight that isn't positive")
  }
  guard h is [f, ..] && h is [.., l] else {
    raise Invalid("gusset support edge has an empty Bézier piece")
  }
  let first = f.0 / f.1
  let last = l.0 / l.1
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for c in h {
    lo = fmin(lo, c.0 / c.1)
    hi = fmax(hi, c.0 / c.1)
  }
  let elo = fmin(first, last)
  let ehi = fmax(first, last)
  if lo >= elo - EXTENT_TOLERANCE && hi <= ehi + EXTENT_TOLERANCE {
    return (
      fmin(elo, fmax(lo, elo - EXTENT_TOLERANCE)),
      fmax(ehi, fmin(hi, ehi + EXTENT_TOLERANCE)),
    )
  }
  if depth <= 0 {
    raise Invalid("gusset support edge's extent couldn't be resolved")
  }
  let left = []
  let right = []
  let mut level = h
  while level is [f, ..] && level is [.., l] {
    left.push(f)
    right.push(l)
    let next = []
    for i in 1..<level.length() {
      next.push(
        (
          (level[i - 1].0 + level[i].0) * 0.5,
          (level[i - 1].1 + level[i].1) * 0.5,
        ),
      )
    }
    level = next
  }
  right.rev_in_place()
  let (l1, h1) = scalar_extent(left, depth - 1)
  let (l2, h2) = scalar_extent(right, depth - 1)
  (fmin(l1, l2), fmax(h1, h2))
}

///|
/// Where a support's material lies along `d`.
fn GussetSupport::interval(
  self : GussetSupport,
  d : @values.Vec3,
) -> (Double, Double) raise FrameError {
  let e = v2(self.plane.x.dot(d), self.plane.y.dot(d))
  let k = self.plane.origin.dot(d)
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for region in self.regions {
    for ring in [region.outer, ..region.holes] {
      for s in ring.segs {
        let (a, b) = seg_extent(s, e)
        lo = fmin(lo, a)
        hi = fmax(hi, b)
      }
    }
  }
  if !lo.is_finite() || !hi.is_finite() {
    raise Invalid("gusset support face has no measurable extent")
  }
  (lo + k, hi + k)
}

///|
/// The strip of a gusset's edge on `face`, from `along.0` to `along.1` on its leg and between the plate's
/// two levels.
fn gusset_contact(
  face : GussetSupport,
  origin : @values.Vec3,
  leg : @values.Vec3,
  direction : @values.Vec3,
  along : (Double, Double),
  levels : (Double, Double),
) -> GussetContact raise FrameError {
  let (from, to) = along
  let (start, end) = levels
  if to <= from {
    raise Invalid("gusset contact was consumed by the relief/clipping")
  }
  let at = (l : Double, d : Double) => {
    let p = origin + leg.scale(l) + direction.scale(d) - face.plane.origin
    v2(p.dot(face.plane.x), p.dot(face.plane.y))
  }
  let ring = @values.Loop2::polygon([
    at(from, start),
    at(to, start),
    at(to, end),
    at(from, end),
  ])
  {
    region: { outer: ring.ccw(), holes: [], },
    maximum_uncovered: (to - from) * (end - start) * 1.0e-6 + 1.0e-8,
  }
}

///|
/// The outline of a gusset between two supports, and the strips they must cover (`plan`).
pub fn gusset_plan(
  a : GussetSupport,
  b : GussetSupport,
  sizes : GussetSizes,
  side : GussetSide,
) -> GussetPlan raise FrameError {
  let { leg1: l1, leg2: l2, thickness: t, relief: r, clip: c, offset, } = sizes
  for
    x in [
      (l1, true),
      (l2, true),
      (t, true),
      (r, false),
      (c, false),
      (offset, false),
    ] {
    if !x.0.is_finite() || x.0.abs() > 1.0e6 || (x.1 && x.0 < 0.01) {
      raise Invalid(
        "gusset sizes must be 0.01…1e6 mm; offsets must be finite and within 1e6 mm",
      )
    }
  }
  if r < 0.0 || c < 0.0 || r + c >= l1 || r + c >= l2 {
    raise Invalid(
      "relief and clipping must be nonnegative and together shorter than each leg",
    )
  }
  let n1 = a.plane.x.cross(a.plane.y)
  let n2 = b.plane.x.cross(b.plane.y)
  let dot = n1.dot(n2)
  let denom = 1.0 - dot * dot
  if !denom.is_finite() || denom < 1.0e-8 {
    raise Invalid("gusset supports must not be parallel or nearly parallel")
  }
  guard n1.cross(n2).normalized() is Some(direction) else {
    raise Invalid("gusset joint has no direction")
  }
  guard (n2 - n1.scale(dot)).normalized() is Some(u) else {
    raise Invalid("gusset first leg is degenerate")
  }
  guard (n1 - n2.scale(dot)).normalized() is Some(v) else {
    raise Invalid("gusset second leg is degenerate")
  }
  let h1 = n1.dot(a.plane.origin)
  let h2 = n2.dot(b.plane.origin)
  let foot = n1.scale((h1 - dot * h2) / denom) +
    n2.scale((h2 - dot * h1) / denom)
  let ia = a.interval(direction)
  let ib = b.interval(direction)
  let lo = fmax(ia.0, ib.0)
  let hi = fmin(ia.1, ib.1)
  if hi - lo < 0.01 {
    raise Invalid("support faces have no common joint span")
  }
  let origin = foot +
    direction.scale((lo + hi) * 0.5 - foot.dot(direction) + offset)
  if !origin.is_finite() || origin.len() > 1.0e9 {
    raise Invalid("gusset joint exceeds the coordinate limit")
  }
  let (start, end) = match side {
    Center => (-t / 2.0, t / 2.0)
    Positive => (0.0, t)
    Negative => (-t, 0.0)
  }
  let contacts = (
    gusset_contact(a, origin, u, direction, (r, l1 - c), (start, end)),
    gusset_contact(b, origin, v, direction, (r, l2 - c), (start, end)),
  )
  guard u.normalized() is Some(x) &&
    x.cross(direction.cross(u)).normalized() is Some(n) &&
    n.cross(x).normalized() is Some(y) else {
    raise Invalid("gusset plane is degenerate")
  }
  let p1 = u.scale(l1)
  let p2 = v.scale(l2)
  let diagonal = p2 - p1
  let distance = diagonal.len()
  if distance <= 2.0 * c {
    raise Invalid("outer clipping consumes the gusset diagonal")
  }
  let points = [u.scale(r)]
  if c > 0.0 {
    points.push(p1 - u.scale(c))
    points.push(p1 + diagonal.scale(c / distance))
    points.push(p2 - diagonal.scale(c / distance))
    points.push(p2 - v.scale(c))
  } else {
    points.push(p1)
    points.push(p2)
  }
  if r > 0.0 {
    points.push(v.scale(r))
  }
  let flat = points.map(p => v2(p.dot(x), p.dot(y)))
  flat.rev_in_place()
  let outer = @values.Loop2::polygon(flat).ccw()
  if outer.signed_area() < 1.0e-6 {
    raise Invalid("gusset profile has no usable area")
  }
  {
    plane: { origin, x, y, },
    profile: { outer, holes: [], },
    start,
    end,
    contacts,
  }
}
