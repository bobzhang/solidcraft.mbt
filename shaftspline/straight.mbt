// Straight-sided teeth and serrations with their hubs, and how far a hub can turn on its shaft.
// Ported from `crates/feature-shaft-spline/src/straight.rs`.

///|
/// How the corners at the tips of a shaft's teeth are taken off.
#derive(Eq, Debug)
pub(all) enum TipCorner {
  Plain
  /// Along the flank (mm).
  Chamfer(Double)
  Round(Double)
}

///|
fn TipCorner::checked(self : TipCorner) -> TipCorner raise Failure {
  match self {
    Plain => Plain
    Chamfer(size) =>
      if zero_up_to("chamfer size", size, MAX_LENGTH) == 0.0 {
        Plain
      } else {
        self
      }
    Round(radius) =>
      if zero_up_to("tip round radius", radius, MAX_LENGTH) == 0.0 {
        Plain
      } else {
        self
      }
  }
}

///|
fn round_corner(radius : Double) -> TipCorner {
  if radius > 0.0 {
    Round(radius)
  } else {
    Plain
  }
}

///|
/// The teeth or the spaces between two circles, each with two straight flanks.
priv struct Profile {
  teeth : Int32
  /// Square to the upper flank, and how far that is from the axis.
  normal : Point
  offset : Double
  outer : Double
  inner : Double
  outer_corner : TipCorner
  inner_round : Double
  hub : Bool
}

///|
priv enum OuterLaid {
  Plain
  Chamfer(on_flank~ : Point, on_circle~ : Point)
  Round(centre~ : Point, radius~ : Double)
}

///|
/// Where the parts of the upper half lie.
priv struct Laid {
  outer_apex : Point
  inner_apex : Point
  flank_outer : Point
  flank_inner : Point
  outer_half : Double
  inner_half : Double
  outer : OuterLaid
  inner_centre : Point?
}

///|
fn dot(a : Point, b : Point) -> Double {
  a.x * b.x + a.y * b.y
}

///|
fn cross(a : Point, b : Point) -> Double {
  a.x * b.y - a.y * b.x
}

///|
fn angle_of(p : Point) -> Double {
  @det.atan2(p.y, p.x)
}

///|
/// Down the flank, towards the axis.
fn Profile::inward(self : Profile) -> Point {
  pt(-self.normal.y, self.normal.x)
}

///|
/// Where the line `level` from the axis meets a circle, on the side of the teeth.
fn Profile::crossing(self : Profile, level : Double, radius : Double) -> Point? {
  if !(radius > level.abs()) {
    return None
  }
  let along = -(radius * radius - level * level).sqrt()
  Some(self.normal.scale(level) + self.inward().scale(along))
}

///|
fn Profile::laid(self : Profile) -> Laid raise Failure {
  let (c, n, w) = (self.offset, self.normal, self.inward())
  let pitch = TAU / self.teeth.to_double()
  guard self.crossing(c, self.outer) is Some(outer_apex) &&
    self.crossing(c, self.inner) is Some(inner_apex) else {
    raise Invalid(FlankMissesCircles)
  }
  let (flank_outer, outer_half, outer) : (Point, Double, OuterLaid) = match
    self.outer_corner {
    Plain => (outer_apex, angle_of(outer_apex), Plain)
    Chamfer(size) => {
      let on_flank = outer_apex + w.scale(size)
      if !(radius_of(on_flank) < self.outer) {
        raise Invalid(ChamferTooLarge)
      }
      let way = (pt(0.0, 0.0) - (w + n)).scale(0.7071067811865476)
      let b = dot(on_flank, way)
      let k = dot(on_flank, on_flank) - self.outer * self.outer
      let on_circle = on_flank + way.scale(-b + larger(b * b - k, 0.0).sqrt())
      (on_flank, angle_of(on_circle), Chamfer(on_flank~, on_circle~))
    }
    Round(radius) => {
      guard radius < self.outer &&
        self.crossing(c - radius, self.outer - radius) is Some(centre) else {
        raise Invalid(MajorRoundTooLarge)
      }
      (centre + n.scale(radius), angle_of(centre), Round(centre~, radius~))
    }
  }
  let (flank_inner, inner_half, inner_centre) = if self.inner_round > 0.0 {
    let rho = self.inner_round
    guard self.crossing(c + rho, self.inner + rho) is Some(centre) else {
      raise Invalid(MinorRoundTooLarge)
    }
    (centre - n.scale(rho), angle_of(centre), Some(centre))
  } else {
    (inner_apex, angle_of(inner_apex), None)
  }
  if !(outer_half >= -1.0e-12) {
    raise Invalid(if self.hub { HubRootRoundsMeet } else { TipCornersMeet })
  }
  if !(inner_half <= pitch / 2.0 + 1.0e-12 && outer_half < pitch / 2.0) {
    raise Invalid(if self.hub { HubTeethTooNarrow } else { TeethMeetAtRoot })
  }
  if !(dot(flank_inner, w) - dot(flank_outer, w) >= -1.0e-12 * self.outer) {
    raise Invalid(NoStraightFlank)
  }
  {
    outer_apex,
    inner_apex,
    flank_outer,
    flank_inner,
    outer_half: larger(outer_half, 0.0),
    inner_half: smaller(inner_half, pitch / 2.0),
    outer,
    inner_centre,
  }
}

///|
/// An angle brought into `(-pi, pi]`.
fn near_zero(angle : Double) -> Double {
  let a = wrapped(angle + PI) - PI
  if a <= -PI {
    a + TAU
  } else {
    a
  }
}

///|
fn Profile::pieces(self : Profile) -> Array[Piece] raise Failure {
  let laid = self.laid()
  let (outer_arc, outer_corner, inner_arc, inner_round) : (
    Role,
    Role,
    Role,
    Role,
  ) = if self.hub { (Root, Fillet, Tip, Tip) } else { (Tip, Tip, Root, Fillet) }
  let pitch = TAU / self.teeth.to_double()
  let tiny = 1.0e-12 * (1.0 + self.outer)
  let tooth : Array[Piece] = []
  let line = (from : Point, to : Point, role : Role) => {
    if radius_of(to - from) > tiny {
      tooth.push(Line(from~, to~, role~))
    }
  }
  let axis = @values.vec2_zero
  line(mirror(laid.flank_inner), mirror(laid.flank_outer), Flank)
  let up = angle_of(self.normal)
  let round_sweep = (centre : Point) => near_zero(up - angle_of(centre))
  match laid.outer {
    Plain => ()
    Chamfer(on_flank~, on_circle~) =>
      line(mirror(on_flank), mirror(on_circle), outer_corner)
    Round(centre~, radius~) =>
      tooth.push(
        Arc(
          centre=mirror(centre),
          radius~,
          start=-up,
          sweep=round_sweep(centre),
          role=outer_corner,
        ),
      )
  }
  if laid.outer_half > 1.0e-15 {
    tooth.push(
      Arc(
        centre=axis,
        radius=self.outer,
        start=-laid.outer_half,
        sweep=2.0 * laid.outer_half,
        role=outer_arc,
      ),
    )
  }
  match laid.outer {
    Plain => ()
    Chamfer(on_flank~, on_circle~) => line(on_circle, on_flank, outer_corner)
    Round(centre~, radius~) =>
      tooth.push(
        Arc(
          centre~,
          radius~,
          start=angle_of(centre),
          sweep=round_sweep(centre),
          role=outer_corner,
        ),
      )
  }
  line(laid.flank_outer, laid.flank_inner, Flank)
  let round = laid.inner_centre.map(centre => {
    let start = angle_of(self.normal.scale(-1.0))
    (centre, start, near_zero(angle_of(centre.scale(-1.0)) - start))
  })
  if round is Some((centre, start, sweep)) {
    tooth.push(
      Arc(centre~, radius=self.inner_round, start~, sweep~, role=inner_round),
    )
  }
  let inner_sweep = pitch - 2.0 * laid.inner_half
  if inner_sweep > 1.0e-15 {
    tooth.push(
      Arc(
        centre=axis,
        radius=self.inner,
        start=laid.inner_half,
        sweep=inner_sweep,
        role=inner_arc,
      ),
    )
  }
  if round is Some((centre, start, sweep)) {
    tooth.push(
      Arc(
        centre=rotated(mirror(centre), pitch),
        radius=self.inner_round,
        start=-start - sweep + pitch,
        sweep~,
        role=inner_round,
      ),
    )
  }
  tooth
}

///|
fn Profile::outline(
  self : Profile,
  tolerance : Double,
) -> Outline raise Failure {
  let tolerance = in_range("tolerance", tolerance, 0.0, MAX_LENGTH)
  Outline::new(self.teeth, self.pieces(), tolerance)
}

///|
/// Refuses a hub whose rounds come closer to the shaft's corners than `gap`.
fn check_corners(
  shaft : Profile,
  shaft_laid : Laid,
  hub : Profile,
  hub_laid : Laid,
  gap : Double,
) -> Unit raise Failure {
  let (n, w) = (shaft.normal, shaft.inward())
  let slack = 1.0e-9 * (1.0 + hub.outer)
  let circles = match shaft_laid.outer {
    Plain => [(shaft_laid.outer_apex, 0.0)]
    Chamfer(on_flank~, on_circle~) => [(on_flank, 0.0), (on_circle, 0.0)]
    Round(centre~, radius~) => [(centre, radius)]
  }
  for circle in circles {
    let (q, own) = circle
    let need = own + gap
    let mut fits = dot(q, n) <= hub.offset - need + slack &&
      radius_of(q) <= hub.outer - need + slack
    if hub_laid.outer is Round(centre~, radius~) && radius > need {
      let in_corner = dot(q - centre, w) <= 0.0 && cross(centre, q) >= 0.0
      fits = fits &&
        (!in_corner || radius_of(q - centre) <= radius - need + slack)
    }
    if !fits {
      raise Invalid(HubRootRoundsTooClose)
    }
  }
  let q = hub_laid.inner_centre.unwrap_or(hub_laid.inner_apex)
  let need = hub.inner_round + gap
  let mut fits = dot(q, n) >= shaft.offset + need - slack &&
    radius_of(q) >= shaft.inner + need - slack
  if shaft_laid.inner_centre is Some(centre) && shaft.inner_round > need {
    let in_corner = dot(q - centre, w) >= 0.0 && cross(centre, q) <= 0.0
    fits = fits &&
      (!in_corner || radius_of(q - centre) <= shaft.inner_round - need + slack)
  }
  if !fits {
    raise Invalid(HubTipsTooClose)
  }
}

///|
fn checked_radii(
  teeth : Int32,
  major_diameter : Double,
  minor_diameter : Double,
) -> (Double, Double) raise Failure {
  if teeth < 2 || teeth > MAX_TEETH {
    raise OutOfRange(
      what="teeth",
      value=teeth.to_double(),
      above=1.0,
      up_to=MAX_TEETH.to_double(),
    )
  }
  let major = in_range("major diameter", major_diameter, 0.0, MAX_LENGTH) / 2.0
  let minor = in_range("minor diameter", minor_diameter, 0.0, MAX_LENGTH) / 2.0
  if !(minor < major) {
    raise Invalid(MinorNotSmaller)
  }
  (major, minor)
}

///|
/// How a hub sits on straight teeth or serrations (mm).
#derive(Eq, Debug)
pub(all) struct StraightFit {
  /// On each side, square to the flanks.
  side_clearance : Double
  major_clearance : Double
  minor_clearance : Double
  hub_root_round : Double
  hub_tip_round : Double
}

///|
fn Profile::hub_for(self : Profile, fit : StraightFit) -> Profile raise Failure {
  let side = zero_up_to("side clearance", fit.side_clearance, MAX_LENGTH)
  let major = zero_up_to("major clearance", fit.major_clearance, MAX_LENGTH)
  let minor = zero_up_to("minor clearance", fit.minor_clearance, MAX_LENGTH)
  ignore(zero_up_to("hub root round", fit.hub_root_round, MAX_LENGTH))
  ignore(zero_up_to("hub tip round", fit.hub_tip_round, MAX_LENGTH))
  let hub : Profile = {
    teeth: self.teeth,
    normal: self.normal,
    offset: self.offset + side,
    outer: self.outer + major,
    inner: self.inner + minor,
    outer_corner: round_corner(fit.hub_root_round),
    inner_round: fit.hub_tip_round,
    hub: true,
  }
  if !(hub.inner < self.outer) {
    raise Invalid(MinorClearanceTooLarge)
  }
  let shaft_laid = self.laid()
  let hub_laid = hub.laid()
  check_corners(
    self,
    shaft_laid,
    hub,
    hub_laid,
    smaller(smaller(side, major), minor),
  )
  hub
}

///|
/// The teeth of a shaft with parallel flanks (mm).
#derive(Eq, Debug)
pub(all) struct StraightTeeth {
  teeth : Int32
  major_diameter : Double
  minor_diameter : Double
  tooth_width : Double
  root_round : Double
  tip : TipCorner
}

///|
fn StraightTeeth::profile(self : StraightTeeth) -> Profile raise Failure {
  let (outer, inner) = checked_radii(
    self.teeth,
    self.major_diameter,
    self.minor_diameter,
  )
  let width = in_range("tooth width", self.tooth_width, 0.0, MAX_LENGTH)
  let profile : Profile = {
    teeth: self.teeth,
    normal: pt(0.0, 1.0),
    offset: width / 2.0,
    outer,
    inner,
    outer_corner: self.tip.checked(),
    inner_round: zero_up_to("root round", self.root_round, MAX_LENGTH),
    hub: false,
  }
  ignore(profile.laid())
  profile
}

///|
pub fn StraightTeeth::outline(
  self : StraightTeeth,
  tolerance : Double,
) -> Outline raise Failure {
  self.profile().outline(tolerance)
}

///|
/// The teeth of a shaft with flanks at an angle (mm, degrees).
#derive(Eq, Debug)
pub(all) struct Serration {
  teeth : Int32
  major_diameter : Double
  minor_diameter : Double
  /// Between the two flanks of a tooth.
  flank_angle : Double
  tip : TipCorner
  root_round : Double
}

///|
fn Serration::profile(self : Serration) -> Profile raise Failure {
  let (outer, inner) = checked_radii(
    self.teeth,
    self.major_diameter,
    self.minor_diameter,
  )
  let half = radians(in_range("flank angle", self.flank_angle, 0.0, 170.0)) /
    2.0
  let normal = pt(@det.sin(half), @det.cos(half))
  let quarter = PI / (2.0 * self.teeth.to_double())
  let mean = (outer + inner) / 2.0
  let offset = dot(
    normal,
    pt(mean * @det.cos(quarter), mean * @det.sin(quarter)),
  )
  let profile : Profile = {
    teeth: self.teeth,
    normal,
    offset,
    outer,
    inner,
    outer_corner: self.tip.checked(),
    inner_round: zero_up_to("root round", self.root_round, MAX_LENGTH),
    hub: false,
  }
  ignore(profile.laid())
  profile
}

///|
pub fn Serration::outline(
  self : Serration,
  tolerance : Double,
) -> Outline raise Failure {
  self.profile().outline(tolerance)
}

///|
/// Where the flanks of a tooth would meet.
pub fn Serration::sharp_tip_radius(self : Serration) -> Double raise Failure {
  let p = self.profile()
  if !(p.normal.x > 0.0) {
    raise Invalid(FlanksParallel)
  }
  let radius = p.offset / p.normal.x
  if !(is_finite(radius) && radius <= MAX_LENGTH) {
    raise Invalid(FlanksNearlyParallel)
  }
  radius
}
