// Involute teeth as a hob or a rack cuts them, with the fillets it leaves, and the hub that runs
// on them. Ported from `crates/feature-shaft-spline/src/involute.rs`.

///|
/// The involute of an angle: `tan a - a`.
pub fn inv(angle : Double) -> Double {
  @det.tan(angle) - angle
}

///|
/// What the module, the count and the pressure angle fix.
priv struct Base {
  m : Double
  z : Double
  sin : Double
  cos : Double
  /// The radius of the pitch circle, and of the base circle.
  r : Double
  rb : Double
  pitch : Double
  inv : Double
}

///|
fn Base::new(
  modul : Double,
  teeth : Int32,
  pressure_angle : Double,
) -> Base raise Failure {
  let m = in_range("module", modul, 0.0, 1000.0)
  if teeth < 3 || teeth > MAX_TEETH {
    raise OutOfRange(
      what="teeth",
      value=teeth.to_double(),
      above=2.0,
      up_to=MAX_TEETH.to_double(),
    )
  }
  let alpha = radians(in_range("pressure angle", pressure_angle, 1.0, 50.0))
  let (sin, cos) = @det.sin_cos(alpha)
  let z = teeth.to_double()
  let r = m * z / 2.0
  { m, z, sin, cos, r, rb: r * cos, pitch: PI * m, inv: inv(alpha), }
}

///|
/// As Rust's `f64::to_radians`.
fn radians(degrees : Double) -> Double {
  degrees * (PI / 180.0)
}

///|
/// As Rust's `f64::to_degrees`.
fn degrees(radians : Double) -> Double {
  radians * 57.29577951308232
}

///|
/// How far the involute has turned from the base circle to `radius`.
fn Base::turned(self : Base, radius : Double) -> Double? {
  if is_finite(radius) && radius >= self.rb {
    let roll = (radius * radius - self.rb * self.rb).sqrt() / self.rb
    Some(roll - @det.atan(roll))
  } else {
    None
  }
}

///|
/// The teeth of a shaft. Lengths are in modules except the module and the thinning (mm).
#derive(Eq, Debug)
pub(all) struct External {
  modul : Double
  teeth : Int32
  /// In degrees.
  pressure_angle : Double
  addendum : Double
  dedendum : Double
  shift : Double
  tool_tip_radius : Double
  /// Taken from the thickness of a tooth on the pitch circle.
  thinning : Double
}

///|
/// The teeth worked out. A place on the flank is given by the height `v` of the point of contact
/// above the pitch line, one on the fillet by how far the rack has rolled.
priv struct Cut {
  base : Base
  /// The thickness of a tooth on the pitch circle.
  s : Double
  rho : Double
  /// The middle of the round of the tool's tip.
  uc : Double
  vc : Double
  ra : Double
  rf : Double
  phi_root : Double
  phi_join : Double
  v_join : Double
  v_tip : Double
  undercut : Bool
  tip_half_angle : Double
}

///|
/// The upper flank of the tooth on the x axis.
priv struct Flank {
  r : Double
  s : Double
  sin : Double
  cos : Double
  from : Double
  to : Double
}

///|
fn Flank::point(self : Flank, v : Double) -> Point {
  let phi = (self.s / 2.0 - v / (self.sin * self.cos)) / self.r
  let (sn, cs) = @det.sin_cos(phi)
  let along = v * self.cos / self.sin
  pt((self.r + v) * cs - along * sn, (self.r + v) * sn + along * cs)
}

///|
fn Flank::bend(self : Flank, lo : Double, hi : Double) -> Bend {
  let (r, sin, cos) = (exact(self.r), exact(self.sin), exact(self.cos))
  let (one, two) = (exact(1.0), exact(2.0))
  let v = between(lo, hi)
  let sc = sin * cos
  let k = one / (r * sc)
  let cot = cos / sin
  let phi = (exact(self.s) * exact(0.5) - v / sc) / r
  let rv = r + v
  let first = (one + k * v * cot, cot - k * rv)
  let second = (
    two * k * cot - squared(k) * rv,
    opposite(two * k) - squared(k) * v * cot,
  )
  {
    first: turned_box(phi, first),
    second: turned_box(phi, second),
    second_size: magnitude(second),
  }
}

///|
/// How far `p`, worked out at `v`, can be from the flank.
fn Flank::off(self : Flank, v : Double, p : Point) -> Double {
  let (r, sin, cos) = (exact(self.r), exact(self.sin), exact(self.cos))
  let v = exact(v)
  let phi = (exact(self.s) * exact(0.5) - v / (sin * cos)) / r
  off(p, turned_box(phi, (r + v, v * cos / sin)))
}

///|
/// A half plane that the upper fillet has to stay in.
priv enum Wedge {
  /// Above the middle of its tooth.
  AboveMiddle
  /// Below the middle of the space after it.
  BelowSpace
}

///|
/// The upper fillet: the envelope of the round of the tool's tip.
priv struct Fillet {
  r : Double
  uc : Double
  vc : Double
  rho : Double
  z : Double
  phi_root : Double
  phi_join : Double
}

///|
fn Fillet::point(self : Fillet, phi : Double) -> Point {
  let du = self.r * phi - self.uc
  let dv = -self.vc
  let len = @det.hypot(du, dv)
  let qu = self.uc - self.rho * du / len
  let qv = self.vc - self.rho * dv / len
  let (sn, cs) = @det.sin_cos(phi)
  let along = qu - self.r * phi
  pt((self.r + qv) * cs - along * sn, (self.r + qv) * sn + along * cs)
}

///|
/// The place and its two derivatives before the turn by `phi`.
fn Fillet::placed(self : Fillet, phi : Ivl) -> (Box, Box, Box) {
  let (r, vc, rho) = (exact(self.r), exact(self.vc), exact(self.rho))
  let (one, two) = (exact(1.0), exact(2.0))
  let w = r * phi - exact(self.uc)
  let len2 = squared(w) + squared(vc)
  let len = len2.sqrt()
  let lam = one + rho / len
  let lam1 = opposite(rho * r * w / (len2 * len))
  let lam2 = opposite(
    rho * squared(r) * (squared(vc) - two * squared(w)) / (len2 * len2 * len),
  )
  let (a, b) = (r + vc * lam, opposite(w * lam))
  let (q1x, q1y) = (vc * lam1, opposite(r * lam + w * lam1))
  let (q2x, q2y) = (vc * lam2, opposite(two * r * lam1 + w * lam2))
  ((a, b), (q1x - b, q1y + a), (q2x - two * q1y - a, q2y + two * q1x - b))
}

///|
/// How far inside the wedge, once turned.
fn Fillet::height(self : Fillet, wedge : Wedge, angle : Ivl, v : Box) -> Ivl {
  match wedge {
    AboveMiddle => turned_box(angle, v).1
    BelowSpace => {
      let beta = pi() / exact(self.z)
      opposite(turned_box(angle + opposite(beta), v).1)
    }
  }
}

///|
fn Fillet::value(self : Fillet, wedge : Wedge, phi : Double) -> Ivl {
  let at = exact(phi)
  self.height(wedge, at, self.placed(at).0)
}

///|
fn Fillet::value_and_slope(
  self : Fillet,
  wedge : Wedge,
  phi : Double,
) -> (Ivl, Ivl) {
  let at = exact(phi)
  let (q, first, _) = self.placed(at)
  (self.height(wedge, at, q), self.height(wedge, at, first))
}

///|
/// The heights from `p0` to `p1`; the ends of the fillet are looked at on their own.
fn Fillet::enclosure(
  self : Fillet,
  wedge : Wedge,
  p0 : Double,
  p1 : Double,
  at_start : Bool,
  at_end : Bool,
) -> Ivl {
  let (m, r) = half_width(p0, p1)
  let (value, slope) = self.value_and_slope(wedge, m)
  let stretch = between(p0, p1)
  let curvature = self.height(wedge, stretch, self.placed(stretch).2)
  let mut best = taylor(value, slope, curvature, r)
  let h = @numerics.next_up(p1 - p0)
  if at_start {
    let (value, slope) = self.value_and_slope(wedge, p0)
    best = higher(best, taylor_from_end(value, slope, curvature, h, true))
  }
  if at_end {
    let (value, slope) = self.value_and_slope(wedge, p1)
    best = higher(best, taylor_from_end(value, slope, curvature, h, false))
  }
  best
}

///|
/// That with the higher lower end.
fn higher(a : Ivl, b : Ivl) -> Ivl {
  if b.lo > a.lo || (a.lo.is_nan() && !b.lo.is_nan()) {
    b
  } else {
    a
  }
}

///|
/// The most stretches the proof that the fillets keep apart may look at.
const MAX_SEPARATION_PIECES : Int32 = 4096

///|
/// Refuses teeth whose fillets meet each other.
fn Fillet::check_separation(self : Fillet) -> Unit raise Failure {
  self.check_inside(AboveMiddle)
  self.check_inside(BelowSpace)
}

///|
fn Fillet::check_inside(self : Fillet, wedge : Wedge) -> Unit raise Failure {
  let refused = Invalid(
    match wedge {
      AboveMiddle => CutThrough
      BelowSpace => FilletsCross
    },
  )
  let unproved = (reached : Double) => {
    NotProved(what=FILLET_SEPARATION, asked=0.0, reached~)
  }
  if !(is_finite(self.phi_root) && is_finite(self.phi_join)) {
    raise unproved(@double.infinity)
  }
  let (lo, hi) = if self.phi_root <= self.phi_join {
    (self.phi_root, self.phi_join)
  } else {
    (self.phi_join, self.phi_root)
  }
  if lo == hi {
    let at = self.value(wedge, lo)
    if at.lo > 0.0 {
      return
    }
    if at.hi <= 0.0 {
      raise refused
    }
    raise unproved(nan_up(at.lo))
  }
  let waiting = [(lo, hi)]
  let mut reached = @double.infinity
  let mut looked_at = 0
  while waiting.pop() is Some((p0, p1)) {
    if looked_at >= MAX_SEPARATION_PIECES {
      raise unproved(reached)
    }
    looked_at += 1
    let enclosed = self.enclosure(wedge, p0, p1, p0 == lo, p1 == hi)
    if enclosed.lo > 0.0 {
      continue
    }
    if enclosed.lo < reached {
      reached = enclosed.lo
    }
    let (m, _) = half_width(p0, p1)
    if [p0, m, p1].iter().any(t => self.value(wedge, t).hi <= 0.0) {
      raise refused
    }
    if m > p0 && m < p1 {
      waiting.push((m, p1))
      waiting.push((p0, m))
    } else {
      raise unproved(reached)
    }
  }
}

///|
fn Fillet::bend(self : Fillet, lo : Double, hi : Double) -> Bend {
  let stretch = between(lo, hi)
  let (_, first, second) = self.placed(stretch)
  {
    first: turned_box(stretch, first),
    second: turned_box(stretch, second),
    second_size: magnitude(second),
  }
}

///|
fn Fillet::off(self : Fillet, phi : Double, p : Point) -> Double {
  let at = exact(phi)
  off(p, turned_box(at, self.placed(at).0))
}

///|
fn Cut::upper_flank(self : Cut) -> Flank {
  let b = self.base
  {
    r: b.r,
    s: self.s,
    sin: b.sin,
    cos: b.cos,
    from: self.v_join,
    to: self.v_tip,
  }
}

///|
fn Cut::upper_fillet(self : Cut) -> Fillet {
  {
    r: self.base.r,
    uc: self.uc,
    vc: self.vc,
    rho: self.rho,
    z: self.base.z,
    phi_root: self.phi_root,
    phi_join: self.phi_join,
  }
}

///|
/// Half the angle a tooth takes up at a radius.
fn Cut::half_angle(self : Cut, radius : Double) -> Double? {
  self.base
  .turned(radius)
  .map(turned => self.s / (2.0 * self.base.r) + self.base.inv - turned)
}

///|
/// The place on the flank at a radius.
fn Cut::flank_height(self : Cut, radius : Double) -> Double {
  let b = self.base
  -b.r * b.sin * b.sin +
  b.sin * larger(radius * radius - b.rb * b.rb, 0.0).sqrt()
}

///|
/// Where the fillet of an undercut tooth cuts its flank: the place on each.
fn Cut::crossing(
  self : Cut,
  phi_tangent : Double,
) -> (Double, Double) raise Failure {
  let steps = 4096
  let fillet = self.upper_fillet()
  let outside = (phi : Double) => {
    let p = fillet.point(phi)
    self.half_angle(radius_of(p)) is Some(half) && @det.atan2(p.y, p.x) >= half
  }
  let at = (i : Int32) => {
    self.phi_root +
    (phi_tangent - self.phi_root) * i.to_double() / steps.to_double()
  }
  if outside(at(0)) {
    raise Invalid(FilletMissesFlank)
  }
  let mut first = 1
  while first <= steps && !outside(at(first)) {
    first += 1
  }
  if first > steps {
    raise Invalid(FilletMissesFlank)
  }
  let mut inside_at = at(first - 1)
  let mut outside_at = at(first)
  for _ in 0..<200 {
    let mid = 0.5 * (inside_at + outside_at)
    if outside(mid) {
      outside_at = mid
    } else {
      inside_at = mid
    }
  }
  let p = fillet.point(outside_at)
  let v = self.flank_height(radius_of(p))
  let f = self.upper_flank().point(v)
  if @det.hypot(f.x - p.x, f.y - p.y) > 1.0e-9 * (1.0 + self.base.r) {
    raise Invalid(FilletMissesFlank)
  }
  (outside_at, v)
}

///|
/// The teeth with their fillets, before anything is asked of them.
fn External::joined(self : External) -> Cut raise Failure {
  let b = Base::new(self.modul, self.teeth, self.pressure_angle)
  let addendum = in_range("addendum", self.addendum, 0.0, 5.0)
  let dedendum = in_range("dedendum", self.dedendum, 0.0, 5.0)
  let shift = in_range("profile shift", self.shift, -5.0, 5.0)
  let rho = zero_up_to("tool tip radius", self.tool_tip_radius, 5.0) * b.m
  let thinning = in_range("thinning", self.thinning, -MAX_LENGTH, MAX_LENGTH)
  let tan = b.sin / b.cos
  let s = b.pitch / 2.0 + 2.0 * shift * b.m * tan - thinning
  if !(s > 0.0 && s < b.pitch) {
    raise Invalid(ToothThickness)
  }
  let depth = (dedendum - shift) * b.m
  let vc = rho - depth
  if !(vc < 0.0) {
    raise Invalid(RootAboveTipRound)
  }
  let rf = b.r - depth
  if !(rf > 1.0e-9 * b.m) {
    raise Invalid(RootInsideAxis)
  }
  let uc = s / 2.0 + (rho - vc * b.sin) / b.cos
  if uc > b.pitch / 2.0 * (1.0 + 1.0e-12) {
    raise Invalid(TipRoundsOverlap)
  }
  let v_tangent = vc - rho * b.sin
  let phi_tangent = (uc - vc * b.cos / b.sin) / b.r
  let v_base = -b.r * b.sin * b.sin
  let cut : Cut = {
    base: b,
    s,
    rho,
    uc,
    vc,
    ra: b.r + (addendum + shift) * b.m,
    rf,
    phi_root: uc / b.r,
    phi_join: phi_tangent,
    v_join: v_tangent,
    v_tip: 0.0,
    undercut: v_tangent < v_base - 1.0e-12 * b.r,
    tip_half_angle: 0.0,
  }
  if cut.undercut {
    let (phi_join, v_join) = cut.crossing(phi_tangent)
    { ..cut, phi_join, v_join, }
  } else {
    cut
  }
}

///|
fn External::cut(self : External) -> Cut raise Failure {
  let cut = self.joined()
  cut.upper_fillet().check_separation()
  let (ra, rb) = (cut.ra, cut.base.rb)
  let flank = cut.upper_flank()
  let join = radius_of(flank.point(cut.v_join))
  if !(ra > join * (1.0 + 1.0e-12) && ra > rb) {
    raise Invalid(NoFlankLeft)
  }
  let v_tip = cut.flank_height(ra)
  let tip = flank.point(v_tip)
  let tip_half_angle = @det.atan2(tip.y, tip.x)
  if !(tip_half_angle > 0.0) {
    raise Invalid(PointedBelowTip)
  }
  { ..cut, v_tip, tip_half_angle, }
}

///|
/// The radii of teeth that can be cut.
#derive(Eq, Debug)
pub struct Radii {
  pitch : Double
  base : Double
  tip : Double
  root : Double
  /// Where the flanks begin.
  form : Double
  /// The fillets cut into the flanks.
  undercut : Bool
  /// On the pitch circle.
  thickness : Double
}

///|
fn Cut::form_radius(self : Cut) -> Double {
  radius_of(self.upper_flank().point(self.v_join))
}

///|
pub fn External::radii(self : External) -> Radii raise Failure {
  let cut = self.cut()
  {
    pitch: cut.base.r,
    base: cut.base.rb,
    tip: cut.ra,
    root: cut.rf,
    form: cut.form_radius(),
    undercut: cut.undercut,
    thickness: cut.s,
  }
}

///|
/// Half the angle a tooth takes up at a radius on its flanks (rad).
pub fn External::half_angle_at(
  self : External,
  radius : Double,
) -> Double raise Failure {
  let cut = self.cut()
  let r = in_range(
    "radius",
    radius,
    cut.form_radius() * (1.0 - 1.0e-12),
    cut.ra * (1.0 + 1.0e-12),
  )
  guard cut.half_angle(larger(r, cut.base.rb)) is Some(half) else {
    raise Invalid(FilletMissesFlank)
  }
  half
}

///|
pub fn External::outline(
  self : External,
  tolerance : Double,
) -> Outline raise Failure {
  let tolerance = in_range("tolerance", tolerance, 0.0, MAX_LENGTH)
  let cut = self.cut()
  let within = curve_tolerance(tolerance)
  let upper_fillet = cut.upper_fillet()
  let upper_flank = cut.upper_flank()
  let fillet = sampled(
    phi => upper_fillet.point(phi),
    (phi, p) => upper_fillet.off(phi, p),
    (lo, hi) => upper_fillet.bend(lo, hi),
    upper_fillet.phi_root,
    upper_fillet.phi_join,
    within,
  )
  let flank = sampled(
    v => upper_flank.point(v),
    (v, p) => upper_flank.off(v, p),
    (lo, hi) => upper_flank.bend(lo, hi),
    upper_flank.from,
    upper_flank.to,
    within,
  )
  let centre = @values.vec2_zero
  let tooth : Array[Piece] = [
    Curve(points=fillet.map(mirror), role=Fillet),
    Curve(points=flank.map(mirror), role=Flank),
    Arc(
      centre~,
      radius=cut.ra,
      start=-cut.tip_half_angle,
      sweep=2.0 * cut.tip_half_angle,
      role=Tip,
    ),
    Curve(points=flank.rev(), role=Flank),
    Curve(points=fillet.rev(), role=Fillet),
  ]
  let root_sweep = TAU / cut.base.z - 2.0 * cut.phi_root
  if root_sweep > 1.0e-14 {
    tooth.push(
      Arc(
        centre~,
        radius=cut.rf,
        start=cut.phi_root,
        sweep=root_sweep,
        role=Root,
      ),
    )
  }
  Outline::new(self.teeth, tooth, tolerance)
}

///|
/// The spaces of a hub (mm, the angle in degrees).
#derive(Eq, Debug)
pub(all) struct Internal {
  modul : Double
  teeth : Int32
  pressure_angle : Double
  /// On the pitch circle.
  space_width : Double
  /// To the tips of the hub's teeth.
  minor_radius : Double
  major_radius : Double
  fillet_radius : Double
}

///|
priv struct Formed {
  base : Base
  half_at_base : Double
  minor : Double
  major : Double
  rho : Double
  half_at_minor : Double
  roll_minor : Double
  roll_round : Double
  /// The middle of the round at the root.
  centre_radius : Double
  centre_angle : Double
}

///|
/// The upper flank of the space on the x axis, by the length of line rolled off the base circle.
priv struct HubFlank {
  rb : Double
  half_at_base : Double
  from : Double
  to : Double
}

///|
fn HubFlank::point(self : HubFlank, roll : Double) -> Point {
  let rb = self.rb
  let angle = self.half_at_base - (roll / rb - @det.atan(roll / rb))
  on_circle(@values.vec2_zero, @det.hypot(rb, roll), angle)
}

///|
fn HubFlank::bend(self : HubFlank, lo : Double, hi : Double) -> Bend {
  let (rb, two) = (exact(self.rb), exact(2.0))
  let l = between(lo, hi)
  let rb2 = squared(rb)
  let rho2 = rb2 + squared(l)
  let rho = rho2.sqrt()
  let rho1 = l / rho
  let rho_second = rb2 / (rho2 * rho)
  let psi1 = opposite(squared(l) / (rb * rho2))
  let psi2 = opposite(two * l * rb / squared(rho2))
  let ratio = l / rb
  let psi = exact(self.half_at_base) - ratio + atan_over(ratio)
  let first = (rho1, rho * psi1)
  let second = (
    rho_second - rho * squared(psi1),
    two * rho1 * psi1 + rho * psi2,
  )
  {
    first: turned_box(psi, first),
    second: turned_box(psi, second),
    second_size: magnitude(second),
  }
}

///|
fn HubFlank::off(self : HubFlank, roll : Double, p : Point) -> Double {
  let (rb, l) = (exact(self.rb), exact(roll))
  let ratio = l / rb
  let psi = exact(self.half_at_base) - ratio + atan_over(ratio)
  let rho = (squared(rb) + squared(l)).sqrt()
  off(p, turned_box(psi, (rho, exact(0.0))))
}

///|
fn Formed::upper_flank(self : Formed) -> HubFlank {
  {
    rb: self.base.rb,
    half_at_base: self.half_at_base,
    from: self.roll_minor,
    to: self.roll_round,
  }
}

///|
/// Where the flanks end and the rounds at the roots begin.
fn Formed::form_radius(self : Formed) -> Double {
  @det.hypot(self.base.rb, self.roll_round)
}

///|
fn Internal::formed(self : Internal) -> Formed raise Failure {
  let b = Base::new(self.modul, self.teeth, self.pressure_angle)
  let space = in_range("space width", self.space_width, 0.0, MAX_LENGTH)
  let minor = in_range("minor radius", self.minor_radius, 0.0, MAX_LENGTH)
  let major = in_range("major radius", self.major_radius, 0.0, MAX_LENGTH)
  let rho = zero_up_to("fillet radius", self.fillet_radius, MAX_LENGTH)
  if !(space < b.pitch) {
    raise Invalid(SpacesAsWideAsPitch)
  }
  if minor < b.rb {
    raise Invalid(TipsBelowBase)
  }
  let centre_radius = major - rho
  if !(centre_radius > minor) {
    raise Invalid(RootsInsideRound)
  }
  let half_at_base = space / (2.0 * b.r) + b.inv
  let roll_of = (radius : Double) => {
    larger(radius * radius - b.rb * b.rb, 0.0).sqrt()
  }
  let roll_minor = roll_of(minor)
  let roll_centre = roll_of(centre_radius)
  let turned = (roll : Double) => roll / b.rb - @det.atan(roll / b.rb)
  let half_at_minor = half_at_base - turned(roll_minor)
  if !(half_at_minor < PI / b.z) {
    raise Invalid(SpacesMeetAtTips)
  }
  let centre_angle = half_at_base - rho / b.rb - turned(roll_centre)
  if !(centre_angle >= 0.0) {
    raise Invalid(RootRoundsOverlap)
  }
  {
    base: b,
    half_at_base,
    minor,
    major,
    rho,
    half_at_minor,
    roll_minor,
    roll_round: roll_centre + rho,
    centre_radius,
    centre_angle,
  }
}

///|
pub fn Internal::outline(
  self : Internal,
  tolerance : Double,
) -> Outline raise Failure {
  let tolerance = in_range("tolerance", tolerance, 0.0, MAX_LENGTH)
  let f = self.formed()
  let flank = f.upper_flank()
  let upper = sampled(
    roll => flank.point(roll),
    (roll, p) => flank.off(roll, p),
    (lo, hi) => flank.bend(lo, hi),
    flank.from,
    flank.to,
    curve_tolerance(tolerance),
  )
  let axis = @values.vec2_zero
  let centre = on_circle(axis, f.centre_radius, f.centre_angle)
  let round_sweep = HALF_PI - @det.atan((f.roll_round - f.rho) / f.base.rb)
  let tooth : Array[Piece] = [Curve(points=upper.map(mirror), role=Flank)]
  if f.rho > 0.0 {
    tooth.push(
      Arc(
        centre=mirror(centre),
        radius=f.rho,
        start=-f.centre_angle - round_sweep,
        sweep=round_sweep,
        role=Fillet,
      ),
    )
  }
  if f.centre_angle > 1.0e-14 {
    tooth.push(
      Arc(
        centre=axis,
        radius=f.major,
        start=-f.centre_angle,
        sweep=2.0 * f.centre_angle,
        role=Root,
      ),
    )
  }
  if f.rho > 0.0 {
    tooth.push(
      Arc(
        centre~,
        radius=f.rho,
        start=f.centre_angle,
        sweep=round_sweep,
        role=Fillet,
      ),
    )
  }
  tooth.push(Curve(points=upper.rev(), role=Flank))
  tooth.push(
    Arc(
      centre=axis,
      radius=f.minor,
      start=f.half_at_minor,
      sweep=TAU / f.base.z - 2.0 * f.half_at_minor,
      role=Tip,
    ),
  )
  Outline::new(self.teeth, tooth, tolerance)
}

///|
/// How a hub sits on a shaft (mm, the addendum in modules).
#derive(Eq, Debug)
pub(all) struct InvoluteFit {
  /// Both sides of a tooth together, on the pitch circle.
  side_clearance : Double
  hub_addendum : Double
  tip_clearance : Double
  hub_fillet_radius : Double
  form_clearance : Double
}

///|
/// The hub for a shaft.
pub fn External::hub(
  self : External,
  fit : InvoluteFit,
) -> Internal raise Failure {
  let cut = self.cut()
  let side = zero_up_to("side clearance", fit.side_clearance, MAX_LENGTH)
  let reach = in_range("hub addendum", fit.hub_addendum, 0.0, 5.0) * cut.base.m
  let tip = in_range("tip clearance", fit.tip_clearance, 0.0, MAX_LENGTH)
  let form = zero_up_to("form clearance", fit.form_clearance, MAX_LENGTH)
  let minor = cut.base.r - reach
  if !(minor >= cut.form_radius() + form) {
    raise Invalid(HubReachesFillet)
  }
  let hub : Internal = {
    modul: self.modul,
    teeth: self.teeth,
    pressure_angle: self.pressure_angle,
    space_width: cut.s + side,
    minor_radius: minor,
    major_radius: cut.ra + tip,
    fillet_radius: fit.hub_fillet_radius,
  }
  let f = hub.formed()
  if cut.ra > f.form_radius() && f.rho > 0.0 {
    let (ra, c) = (cut.ra, f.centre_radius)
    let reach_of_round = @det.acos(
      clamped((ra * ra + c * c - f.rho * f.rho) / (2.0 * ra * c), -1.0, 1.0),
    )
    let turned = side / (2.0 * cut.base.r)
    if !(cut.tip_half_angle + turned <=
      (f.centre_angle + reach_of_round) * (1.0 + 1.0e-12)) {
      raise Invalid(HubRoundsReachTips)
    }
  }
  hub
}
