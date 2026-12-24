// Ported from crates/geom/src/drawing_view.rs: which way a view looks, its scale, and the map
// from the model's millimetres to the paper's.

///|
/// The smallest and the largest scale: 1:100000 and 1000:1.
const MIN_SCALE : Double = 1.0e-5

///|
const MAX_SCALE : Double = 1000.0

///|
/// The smallest and largest number either side of a scale may be.
const MIN_PART : Double = 1.0e-6

///|
const MAX_PART : Double = 1.0e6

///|
/// Two directions closer to parallel than this (the sine of their angle) give no view.
const PARALLEL : Double = 1.0e-9

///|
/// The largest number of a plane or a view's centre (`section::MAX_NUMBER`).
const MAX_NUMBER : Double = 1.0e12

///|
/// How far from orthonormal a plane's axes may be.
const FRAME_TOLERANCE : Double = 1.0e-8

///|
/// The longest a sheet's side may be, in millimetres.
pub const MAX_SIDE_MM : Double = 5000.0

///|
fn view_error(why : String) -> DrawingError {
  Invalid("drawing view: \{why}")
}

///|
fn view_require(holds : Bool, why : String) -> Unit raise DrawingError {
  if !holds {
    raise view_error(why)
  }
}

///|
/// Whether a plane's numbers are finite and its axes orthonormal within 1e-8.
fn plane_is_valid(plane : Plane) -> Bool {
  let within = (v : Vec3) => {
    v.x.abs() <= MAX_NUMBER &&
    v.y.abs() <= MAX_NUMBER &&
    v.z.abs() <= MAX_NUMBER
  }
  within(plane.origin) &&
  within(plane.x) &&
  within(plane.y) &&
  (plane.x.len() - 1.0).abs() <= FRAME_TOLERANCE &&
  (plane.y.len() - 1.0).abs() <= FRAME_TOLERANCE &&
  plane.x.dot(plane.y).abs() <= FRAME_TOLERANCE
}

///|
/// A view with a name: the six principal views and the isometric views from the four upper
/// corners. Each looks at the model from where its name says.
#derive(Eq, @debug.Debug)
pub(all) enum NamedView {
  Front
  Back
  Top
  Bottom
  Left
  Right
  IsoFrontRight
  IsoFrontLeft
  IsoBackRight
  IsoBackLeft
}

///|
/// Every named view, in the original's order.
pub let named_views : ReadOnlyArray[NamedView] = [
  Front,
  Back,
  Top,
  Bottom,
  Left,
  Right,
  IsoFrontRight,
  IsoFrontLeft,
  IsoBackRight,
  IsoBackLeft,
]

///|
/// The name a design stores it by.
pub fn NamedView::name(self : NamedView) -> String {
  match self {
    Front => "front"
    Back => "back"
    Top => "top"
    Bottom => "bottom"
    Left => "left"
    Right => "right"
    IsoFrontRight => "iso_front_right"
    IsoFrontLeft => "iso_front_left"
    IsoBackRight => "iso_back_right"
    IsoBackLeft => "iso_back_left"
  }
}

///|
/// The view of a name; `iso` is the front-right one.
pub fn NamedView::of_name(name : String) -> NamedView? {
  if name == "iso" {
    return Some(IsoFrontRight)
  }
  named_views.iter().find_first(view => view.name() == name)
}

///|
/// The view's basis, through the world origin: paper x and paper y, their cross product toward
/// the viewer.
pub fn NamedView::basis(self : NamedView) -> Plane {
  let (x, y) = match self {
    Front => (vec3(1.0, 0.0, 0.0), vec3(0.0, 0.0, 1.0))
    Back => (vec3(-1.0, 0.0, 0.0), vec3(0.0, 0.0, 1.0))
    Top => (vec3(1.0, 0.0, 0.0), vec3(0.0, 1.0, 0.0))
    Bottom => (vec3(1.0, 0.0, 0.0), vec3(0.0, -1.0, 0.0))
    Left => (vec3(0.0, -1.0, 0.0), vec3(0.0, 0.0, 1.0))
    Right => (vec3(0.0, 1.0, 0.0), vec3(0.0, 0.0, 1.0))
    IsoFrontRight => iso(1.0, -1.0)
    IsoFrontLeft => iso(-1.0, -1.0)
    IsoBackRight => iso(1.0, 1.0)
    IsoBackLeft => iso(-1.0, 1.0)
  }
  { origin: vec3_zero, x, y, }
}

///|
/// Paper x and y for an isometric view from the upper corner `(cx, cy, 1)`.
fn iso(cx : Double, cy : Double) -> (Vec3, Vec3) {
  let toward = vec3(-cx, -cy, -1.0).scale(1.0 / 3.0.sqrt())
  let x = vec3(-cy, cx, 0.0).scale(1.0 / 2.0.sqrt())
  (x, x.cross(toward))
}

///|
/// The view through `origin` looking along `direction`, with `up` toward the top of the paper.
pub fn basis_looking(
  direction : Vec3,
  up : Vec3,
  origin : Vec3,
) -> Plane raise DrawingError {
  guard direction.normalized() is Some(d) else {
    raise view_error("the view direction is zero or not finite")
  }
  guard up.normalized() is Some(up) else {
    raise view_error("`up` is zero or not finite")
  }
  let across = d.cross(up)
  view_require(
    across.len() >= PARALLEL,
    "`up` lies along the view direction: give another up",
  )
  view_require(
    [origin.x, origin.y, origin.z].iter().all(v => v.abs() <= MAX_NUMBER),
    "a view's origin is finite and within 1e12 mm of the world's",
  )
  // Square to the direction again: near the threshold the cross product's rounding is a
  // large share of its length.
  let across = across - d.scale(across.dot(d))
  let x = across.scale(1.0 / across.len())
  let basis : Plane = { origin, x, y: x.cross(d), }
  view_require(
    plane_is_valid(basis),
    "a view's basis is finite and orthonormal",
  )
  basis
}

///|
/// The side of its parent a projected view sits on.
#derive(Eq, @debug.Debug)
pub(all) enum ProjectedSide {
  Left
  Right
  Above
  Below
}

///|
pub fn ProjectedSide::name(self : ProjectedSide) -> String {
  match self {
    Left => "left"
    Right => "right"
    Above => "above"
    Below => "below"
  }
}

///|
pub fn ProjectedSide::of_name(name : String) -> ProjectedSide? {
  match name {
    "left" => Some(Left)
    "right" => Some(Right)
    "above" => Some(Above)
    "below" => Some(Below)
    _ => None
  }
}

///|
/// `point`'s coordinate on this side's free axis, the one a view lined up with its parent keeps
/// its own place along.
pub fn ProjectedSide::along(self : ProjectedSide, point : Vec2) -> Double {
  match self {
    Left | Right => point.x
    Above | Below => point.y
  }
}

///|
/// `point` with its coordinate on this side's free axis set to `along`.
pub fn ProjectedSide::on_free_axis(
  self : ProjectedSide,
  point : Vec2,
  along : Double,
) -> Vec2 {
  match self {
    Left | Right => vec2(along, point.y)
    Above | Below => vec2(point.x, along)
  }
}

///|
/// How projected views are laid out (ISO 5456-2): in third angle a view shows the side of the
/// model it sits on, in first angle the side away from it.
#derive(Eq, @debug.Debug)
pub(all) enum Projection {
  First
  Third
}

///|
pub fn Projection::name(self : Projection) -> String {
  match self {
    First => "first"
    Third => "third"
  }
}

///|
pub fn Projection::of_name(name : String) -> Projection? {
  match name {
    "first" => Some(First)
    "third" => Some(Third)
    _ => None
  }
}

///|
/// The basis of the view projected from `parent` onto `side` of it.
pub fn projected_basis(
  parent : Plane,
  side : ProjectedSide,
  projection : Projection,
) -> Plane raise DrawingError {
  view_require(
    plane_is_valid(parent),
    "a view's basis is finite and orthonormal",
  )
  // 1 when the view looks from the side it sits on, -1 when from the side away from it.
  let from = match projection {
    Third => 1.0
    First => -1.0
  }
  // The normal, toward the parent's viewer, becomes the paper axis the turn doesn't keep.
  let normal = parent.x.cross(parent.y)
  let (x, y) = match side {
    Right => (normal.scale(-from), parent.y)
    Left => (normal.scale(from), parent.y)
    Above => (parent.x, normal.scale(-from))
    Below => (parent.x, normal.scale(from))
  }
  { origin: parent.origin, x: positive_zeros(x), y: positive_zeros(y), }
}

///|
/// `v` with any -0 made 0.
fn positive_zeros(v : Vec3) -> Vec3 {
  let positive = (c : Double) => if c == 0.0 { 0.0 } else { c }
  vec3(positive(v.x), positive(v.y), positive(v.z))
}

///|
/// A drawing scale, paper : model, as two positive numbers so `1:3` stays what was written.
#derive(Eq, @debug.Debug)
pub struct Scale {
  paper : Double
  model : Double
}

///|
/// The preset scales, largest first.
pub let preset_scales : ReadOnlyArray[Scale] = [
  { paper: 50.0, model: 1.0, },
  { paper: 20.0, model: 1.0, },
  { paper: 10.0, model: 1.0, },
  { paper: 5.0, model: 1.0, },
  { paper: 2.0, model: 1.0, },
  { paper: 1.5, model: 1.0, },
  { paper: 1.0, model: 1.0, },
  { paper: 1.0, model: 2.0, },
  { paper: 1.0, model: 3.0, },
  { paper: 1.0, model: 4.0, },
  { paper: 1.0, model: 5.0, },
  { paper: 1.0, model: 6.0, },
  { paper: 1.0, model: 8.0, },
  { paper: 1.0, model: 10.0, },
  { paper: 1.0, model: 20.0, },
  { paper: 1.0, model: 50.0, },
  { paper: 1.0, model: 100.0, },
  { paper: 1.0, model: 200.0, },
  { paper: 1.0, model: 500.0, },
  { paper: 1.0, model: 1000.0, },
  { paper: 1.0, model: 2000.0, },
  { paper: 1.0, model: 5000.0, },
  { paper: 1.0, model: 10000.0, },
]

///|
/// `paper : model`, each from 0.000001 to 1000000, their ratio from 1:100000 to 1000:1.
pub fn Scale::new(paper : Double, model : Double) -> Scale raise DrawingError {
  let part = (v : Double) => v >= MIN_PART && v <= MAX_PART
  let ratio = paper / model
  view_require(
    part(paper) && part(model) && ratio >= MIN_SCALE && ratio <= MAX_SCALE,
    "a scale is two numbers from 0.000001 to 1000000, from 1:100000 to 1000:1",
  )
  { paper, model, }
}

///|
/// Paper millimetres per model millimetre.
pub fn Scale::factor(self : Scale) -> Double {
  self.paper / self.model
}

///|
/// Twice this scale, a detail view's default.
pub fn Scale::doubled(self : Scale) -> Scale raise DrawingError {
  let (paper, model) = (self.paper * 2.0, self.model)
  let factor = paper / model
  let by_factor = () => Scale::new(fmax(factor, 1.0), fmax(1.0 / factor, 1.0))
  if self.paper == 1.0 || self.model == 1.0 {
    return by_factor()
  }
  let whole = (v : Double) => v == v.floor() && v <= 1.0e15
  let mut divisor = 1.0
  if whole(paper) && whole(model) {
    let mut a = paper
    let mut b = model
    while b != 0.0 {
      let r = a % b
      a = b
      b = r
    }
    divisor = a
  }
  Scale::new(paper / divisor, model / divisor) catch {
    _ => by_factor()
  }
}

///|
/// The largest preset at which a view `size` wide and high (in model millimetres) fits within
/// `room` on paper, if any does.
pub fn Scale::fit(size : Vec2, room : Vec2) -> Scale? {
  for v in [size.x, size.y, room.x, room.y] {
    if !(finite(v) && v >= 0.0) {
      return None
    }
  }
  preset_scales
  .iter()
  .find_first(s => {
    size.x * s.paper <= room.x * s.model && size.y * s.paper <= room.y * s.model
  })
}

///|
/// As it is written: `1:2`.
pub impl Show for Scale with fn output(self, logger) {
  logger.write_string("\{plain(self.paper)}:\{plain(self.model)}")
}

///|
/// A number from 0.000001 to 1000000 with the fewest digits that read back as it, without an
/// exponent.
fn plain(v : Double) -> String {
  let text = v.to_string()
  if !text.contains("e") && !text.contains("E") {
    return text.strip_suffix(".0").map(t => t.to_owned()).unwrap_or(text)
  }
  // Only numbers below 0.0001 are written with an exponent by some of the targets.
  let at = text.find("e").unwrap_or(0)
  let digits = text[:at].to_owned().replace_all(old=".", new="")
  let zeros = text[at + 1:]
    .to_owned()
    .replace_all(old="-", new="")
    .iter()
    .fold(init=0, (n, c) => n * 10 + (c.to_int() - '0'.to_int()))
  "0." + "0".repeat(zeros - 1) + digits
}

///|
/// Plain decimal digits, then at most one point with digits after it.
fn decimal(text : StringView) -> Double? {
  let digits = (s : StringView) => {
    s.length() > 0 && s.iter().all(c => c is ('0'..<='9'))
  }
  let parts = text.split(".").to_array()
  let good = match parts {
    [whole] => digits(whole)
    [whole, fraction] => digits(whole) && digits(fraction)
    _ => false
  }
  if good {
    match (Some(@json.parse(leading_zeros_off(text))) catch { _ => None }) {
      Some(Number(v, ..)) => Some(v)
      _ => None
    }
  } else {
    None
  }
}

///|
/// `007.5` as `7.5`: JSON's numbers have no leading zeros.
fn leading_zeros_off(text : StringView) -> String {
  let mut rest = text
  while rest.length() > 1 &&
        rest.get_char(0) is Some('0') &&
        rest.get_char(1) is Some('0'..<='9') {
    rest = rest[1:]
  }
  rest.to_owned()
}

///|
/// A plain decimal number as an exact fraction over a power of ten, or `None` when it isn't one
/// or has more digits than 64 bits hold.
fn decimal_fraction(text : StringView) -> (UInt64, UInt64)? {
  guard decimal(text) is Some(_) else { return None }
  let mut over = 0UL
  let mut under = 1UL
  let mut after = false
  for c in text {
    if c == '.' {
      after = true
      continue
    }
    let digit = (c.to_int() - '0'.to_int()).to_uint64()
    if over > (0xffffffffffffffffUL - digit) / 10UL {
      return None
    }
    over = over * 10UL + digit
    if after {
      if under > 0xffffffffffffffffUL / 10UL {
        return None
      }
      under = under * 10UL
    }
  }
  Some((over, under))
}

///|
/// A scale from its text: `1:2`, a fraction read as paper/model (`1/4` is 1:4), or one number
/// (`3` is 3:1, `0.1` is 1:10).
pub fn Scale::parse(text : String) -> Scale raise DrawingError {
  let form = view_error(
    "a scale is written paper:model, such as 1:2, as one number (3 is 3:1, 0.1 is 1:10) or as a fraction (1/4)",
  )
  let text = text.trim()
  let at = match text.find(":") {
    Some(at) => Some(at)
    None => text.find("/")
  }
  if at is Some(at) {
    guard (decimal(text[:at].trim()), decimal(text[at + 1:].trim()))
      is (Some(paper), Some(model)) else {
      raise form
    }
    return Scale::new(paper, model)
  }
  guard decimal_fraction(text) is Some((over, under)) else { raise form }
  let mut a = over
  let mut b = under
  while b != 0UL {
    let r = a % b
    a = b
    b = r
  }
  let common = if a == 0UL { 1UL } else { a }
  Scale::new((over / common).to_double(), (under / common).to_double())
}

///|
/// Whether `v` can place a view on paper.
fn is_paper_coordinate(v : Double) -> Bool {
  finite(v) && v.abs() <= MAX_SIDE_MM
}

///|
/// A view placed on paper: its basis, its scale, and where it sits.
pub struct ViewFrame {
  basis : Plane
  scale : Scale
  priv map : Similarity2
}

///|
/// The view through `basis` at `scale`, with the point `centre` of the view's plane at
/// `position` on paper.
pub fn ViewFrame::new(
  basis : Plane,
  scale : Scale,
  centre : Vec2,
  position : Vec2,
) -> ViewFrame raise DrawingError {
  view_require(
    plane_is_valid(basis),
    "a view's basis is finite and orthonormal",
  )
  view_require(
    centre.x.abs() <= MAX_NUMBER && centre.y.abs() <= MAX_NUMBER,
    "a view's centre is finite",
  )
  view_require(
    is_paper_coordinate(position.x) && is_paper_coordinate(position.y),
    "a view's position is finite and at most 5000 mm from the sheet's origin",
  )
  let factor = scale.factor()
  guard Similarity2::new(factor, 0.0, position - centre.scale(factor))
    is Some(map) else {
    raise view_error("a view's position is finite")
  }
  { basis, scale, map, }
}

///|
/// A point of the plane in its own coordinates.
fn to_local(plane : Plane, p : Vec3) -> Vec2 {
  let d = p - plane.origin
  vec2(d.dot(plane.x), d.dot(plane.y))
}

///|
/// Where a model point appears on paper.
pub fn ViewFrame::to_paper(self : ViewFrame, p : Vec3) -> Vec2 {
  self.map.apply(to_local(self.basis, p))
}

///|
/// A box of the view's plane on paper.
pub fn ViewFrame::boundary(
  self : ViewFrame,
  model : Aabb2,
) -> Aabb2 raise DrawingError {
  let corners = [
    model.min,
    vec2(model.max.x, model.min.y),
    model.max,
    vec2(model.min.x, model.max.y),
  ].map(c => self.map.apply(c))
  view_require(
    !model.is_empty() && corners.iter().all(c => c.is_finite()),
    "a view's box is not inside out and is finite on paper",
  )
  Aabb2::from_iter(corners.iter())
}

///|
/// A curve of the view's plane, on paper.
pub fn ViewFrame::seg_to_paper(self : ViewFrame, seg : Seg2) -> Seg2 {
  seg.similar(self.map)
}
