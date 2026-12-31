// Where a spline sits on a round face of a body, and what the body has past the ends of that face.
// Ported from `crates/feature-shaft-spline/src/{seat, round_face}.rs`.

///|
extend @values.Vec3 with @geom.Vec3Geom::{cross, dot, length}

///|
/// A round face about an axis.
#derive(Eq, Debug)
pub(all) struct RoundFace {
  axis_point : @values.Vec3
  axis : @values.Vec3
  radius : Double
  /// Where it runs along the axis.
  start : Double
  end : Double
}

///|
/// The end of a round face the teeth start from: a plane across it with angle 0 along x, 1 or -1
/// as the face runs along the plane's normal or against it, its length, and a point on it.
#derive(Eq, Debug)
pub(all) struct Seat {
  plane : @values.Plane
  inward : Double
  room : Double
  at : @values.Vec3
}

///|
#derive(Eq, Debug)
pub(all) enum SeatRefusal {
  NoDirection
  NoPlane
  NoSize
}

///|
fn plane_normal(plane : @values.Plane) -> @values.Vec3 {
  plane.x.cross(plane.y)
}

///|
/// The direction of angle 0 about an axis, and the axis as the world's axes orient it.
pub fn angle_zero(axis : @values.Vec3) -> (@values.Vec3, @values.Vec3)? {
  let (ax, ay, az) = (axis.x.abs(), axis.y.abs(), axis.z.abs())
  let unit = (x : Double, y : Double, z : Double) => @values.Vec3::{ x, y, z, }
  let (world, reference) = if az >= ax && az >= ay {
    (unit(0.0, 0.0, 1.0), unit(1.0, 0.0, 0.0))
  } else if ax >= ay {
    (unit(1.0, 0.0, 0.0), unit(0.0, 1.0, 0.0))
  } else {
    (unit(0.0, 1.0, 0.0), unit(0.0, 0.0, 1.0))
  }
  let axis = if axis.dot(world) < 0.0 { axis.scale(-1.0) } else { axis }
  let d = reference - axis.scale(reference.dot(axis))
  let long = d.length()
  if long > 1.0e-9 && is_finite(long) {
    Some((d.over(long), axis))
  } else {
    None
  }
}

///|
/// How far a point is from the face's cylinder.
pub fn RoundFace::off(self : RoundFace, p : @values.Vec3) -> Double {
  let d = p - self.axis_point
  let across = d - self.axis.scale(d.dot(self.axis))
  (across.length() - self.radius).abs()
}

///|
fn RoundFace::nearer_start(self : RoundFace, p : @values.Vec3) -> Bool {
  let along = (p - self.axis_point).dot(self.axis)
  (along - self.start).abs() <= (self.end - along).abs()
}

///|
/// The seat at the end nearest `start`, or nearest the pick.
pub fn RoundFace::seat(
  self : RoundFace,
  pick : @values.Vec3,
  start : @values.Vec3?,
) -> Result[Seat, SeatRefusal] {
  let k = self.axis
  let at_start = self.nearer_start(start.unwrap_or(pick))
  let end = self.axis_point +
    k.scale(if at_start { self.start } else { self.end })
  let into = if at_start { k } else { k.scale(-1.0) }
  guard angle_zero(k) is Some((x, normal)) else { return Err(NoDirection) }
  let y = normal.cross(x)
  let area = x.cross(y)
  guard end.is_finite() &&
    x.is_finite() &&
    y.is_finite() &&
    area.length() > 1.0e-9 &&
    @geom.proper_frame(x, y) is Some((x, y, _)) &&
    x.is_finite() &&
    y.is_finite() else {
    return Err(NoPlane)
  }
  let plane : @values.Plane = { origin: end, x, y, }
  let inward = if into.dot(plane_normal(plane)) > 0.0 { 1.0 } else { -1.0 }
  let room = self.end - self.start
  if !(is_finite(room) &&
    room > 0.0 &&
    is_finite(self.radius) &&
    self.radius > 0.0) {
    return Err(NoSize)
  }
  let off = pick - self.axis_point
  let across = off - k.scale(off.dot(k))
  let far = across.length()
  let at = if far > 0.0 {
    pick + across.scale(self.radius / far - 1.0)
  } else {
    pick
  }
  Ok({ plane, inward, room, at, })
}

///|
/// Where the end nearest a pick may be marked: beside the rim, then on the axis.
pub fn RoundFace::starts(
  self : RoundFace,
  pick : @values.Vec3,
  bore~ : Bool,
) -> Array[@values.Vec3] {
  let along = if self.nearer_start(pick) { self.start } else { self.end }
  let end = self.axis_point + self.axis.scale(along)
  guard angle_zero(self.axis) is Some((x, _)) else { return [] }
  let beside = (share : Double) => {
    end + x.scale(self.radius * (if bore { 1.0 + share } else { 1.0 - share }))
  }
  [beside(0.5), beside(0.25), beside(0.1), end]
}

///|
/// The seat seen from the other end.
pub fn Seat::far_end(self : Seat) -> Seat {
  let plane = self.plane
  let origin = plane.origin + plane_normal(plane).scale(self.inward * self.room)
  { ..self, plane: { ..plane, origin, }, inward: -self.inward, }
}

///|
/// Along the plane's normal, a stretch measured into the face from its end.
pub fn Seat::span(self : Seat, from : Double, to : Double) -> (Double, Double) {
  if self.inward > 0.0 {
    (from, to)
  } else {
    (-to, -from)
  }
}

///|
/// The seat with its face moved out from the axis.
pub fn Seat::moved_out(self : Seat, by : Double) -> Seat {
  let off = self.at - self.plane.origin
  let k = plane_normal(self.plane)
  let across = off - k.scale(off.dot(k))
  let far = across.length()
  if far > 0.0 {
    { ..self, at: self.at + across.scale(by / far), }
  } else {
    self
  }
}

///|
/// The plane of a chamfer's section: across the shaft at an angle, and along it into the face.
pub fn Seat::chamfer_plane(self : Seat, seam : Double) -> @values.Plane {
  let (s, c) = @det.sin_cos(seam)
  let plane = self.plane
  {
    origin: plane.origin,
    x: plane.x.scale(c) + plane.y.scale(s),
    y: plane_normal(plane).scale(self.inward),
  }
}

///|
/// What a body has past an end of a round face.
#derive(Eq, Debug)
pub struct End {
  /// The body ends there.
  free : Bool
  /// Nothing stands in the way of the face.
  open : Bool
  /// A cut runs out, `through` past the end.
  out : Bool
  through : Double
  /// A smaller neck, or a counterbore of a bore.
  step : Bool
  neck : Double
  /// How far past the face a chamfer or a round ends the body, at `rim`; `cone` for a chamfer.
  end : Double
  rim : Double
  cone : Bool
}

///|
pub fn End::shut(radius : Double) -> End {
  {
    free: false,
    open: false,
    out: false,
    through: 0.0,
    step: false,
    neck: radius,
    end: 0.0,
    rim: radius,
    cone: false,
  }
}

///|
/// How far a cut runs on to come out.
pub fn End::run_out(self : End) -> Double {
  if self.out {
    larger(self.through, self.end)
  } else {
    0.0
  }
}

///|
/// How far a tool over the whole face runs on.
pub fn End::run_past(self : End, margin : Double) -> Double {
  if self.end > 0.0 {
    self.end + margin
  } else if self.free {
    margin
  } else {
    0.0
  }
}

///|
/// How far a chamfer reaches into the face once the face has moved from one radius to another
/// along the chamfer's cone.
pub fn End::carried(self : End, from : Double, to : Double) -> Double {
  if !(self.cone && self.end > 0.0) {
    return 0.0
  }
  let reach = self.end * (to - from) / (from - self.rim)
  if is_finite(reach) {
    reach
  } else {
    0.0
  }
}

///|
/// How far a body reaches in a seat: along the way into the face, and across.
#derive(Eq, Debug)
pub struct Extent {
  low : Double
  high : Double
  across : Double
}

///|
/// From a box in the frame of the seat's plane.
pub fn Seat::extent(
  self : Seat,
  low : @values.Vec3,
  high : @values.Vec3,
) -> Extent? {
  let (a, b) = (low.z * self.inward, high.z * self.inward)
  let across = larger(
    larger(larger(low.x.abs(), high.x.abs()), low.y.abs()),
    high.y.abs(),
  )
  if is_finite(a) && is_finite(b) && is_finite(across) {
    Some({ low: smaller(a, b), high: larger(a, b), across, })
  } else {
    None
  }
}

///|
/// A round tool about the seat's axis, along the normal of its plane, that is met with the body.
#derive(Eq, Debug)
pub struct Probe {
  inner : Double?
  outer : Double
  from : Double
  to : Double
}

///|
/// What a body has in a probe: nothing, a part this far across, or what can't be read.
#derive(Eq, Debug)
pub(all) enum Met {
  Nothing
  Part(Extent)
  Unread
}

///|
priv struct Reader {
  seat : Seat
  probe : (Probe) -> Met
  mut asked : Int32
}

///|
/// The most probes one reading takes.
const MOST_PROBES : Int32 = 7

///|
fn clear_of(radius : Double) -> Double {
  1.0e-6 * (1.0 + radius)
}

///|
fn Reader::met(
  self : Reader,
  inner : Double,
  outer : Double,
  from : Double,
  to : Double,
) -> Met {
  let (a, b) = self.seat.span(from, to)
  let inner = if inner > 0.0 { Some(inner) } else { None }
  let ring = is_finite(outer) &&
    outer > 0.0 &&
    !(inner is Some(r) && !(is_finite(r) && r < outer)) &&
    is_finite(a) &&
    is_finite(b) &&
    a < b
  if !ring || self.asked >= MOST_PROBES {
    return Unread
  }
  self.asked += 1
  (self.probe)({ inner, outer, from: a, to: b, })
}

///|
/// How far past the end the body reaches within a radius.
fn Reader::reaches(
  self : Reader,
  rho : Double,
  zone : Double,
  clear : Double,
) -> Double? {
  match self.met(0.0, rho, -(zone + clear), -clear) {
    Part(e) => Some(smaller(larger(-e.low, 0.0), zone))
    Nothing => Some(0.0)
    Unread => None
  }
}

///|
/// The radius of the body in a stretch past the end.
fn Reader::radius_in(
  self : Reader,
  far : Double,
  from : Double,
  to : Double,
) -> Double? {
  match self.met(0.0, far, from, to) {
    Part(e) => Some(e.across)
    Nothing => Some(0.0)
    Unread => None
  }
}

///|
fn a_radius(radius : Double) -> Bool {
  is_finite(radius) && radius > 0.0
}

///|
/// What the body has past the seat's end; `reach` is the radius the cuts reach to.
pub fn Seat::past_end(
  self : Seat,
  radius : Double,
  reach : Double,
  body : Extent?,
  probe : (Probe) -> Met,
  bore~ : Bool,
) -> End {
  let shut = End::shut(radius)
  guard body is Some(body) && a_radius(radius) else { return shut }
  let zone = -body.low
  let same = same_size(radius)
  if !is_finite(zone) {
    return shut
  }
  if zone <= same {
    return { ..shut, free: true, open: true, out: true, }
  }
  let reader : Reader = { seat: self, probe, asked: 0, }
  let clear = clear_of(radius)
  let far = radius + body.across + 1.0
  let blocked = if bore {
    reader.met(0.0, radius - clear, -(zone + clear), -clear)
  } else {
    reader.met(radius + clear, far, -(zone + clear), -clear)
  }
  if blocked != Nothing {
    return shut
  }
  let cut = if bore {
    reader.met(0.0, reach + clear, -(zone + clear), -clear)
  } else {
    reader.met(larger(reach - clear, clear), far, -(zone + clear), -clear)
  }
  let stands = match cut {
    Part(e) => Some(-e.low)
    Nothing => Some(0.0)
    Unread => None
  }
  let (out, through) = match stands {
    Some(stands) if is_finite(stands) && stands <= radius =>
      (true, smaller(larger(stands, 0.0), zone))
    _ => (false, 0.0)
  }
  let open = { ..shut, open: true, out, through, }
  let near = (a : Double, b : Double) => {
    (a - b).abs() <= 1.0e-3 * zone + 10.0 * clear
  }
  if bore {
    let wider = zone / 16.0
    guard reader.reaches(radius + wider, zone, clear) is Some(first) else {
      return open
    }
    if first <= 10.0 * clear {
      return { ..open, step: true, }
    }
    if zone > radius || first >= zone - 10.0 * clear {
      return open
    }
    let across = wider * zone / first
    if across > 2.0 * zone + same {
      return open
    }
    let cone = [0.5, 0.9]
      .iter()
      .all(k => {
        reader.reaches(radius + k * across, zone, clear) is Some(at) &&
        near(at, k * zone)
      })
    return {
      ..open,
      end: zone,
      rim: if cone {
        radius + across
      } else {
        radius
      },
      cone,
    }
  }
  let thin = larger(smaller(0.05 * zone, 1.0e3 * clear), clear)
  guard reader.radius_in(far, -(thin + clear), -clear) is Some(beside) else {
    return open
  }
  if beside < radius - 10.0 * clear {
    return { ..open, step: true, neck: beside, }
  }
  if zone > radius {
    return open
  }
  guard reader.radius_in(far, -(zone + clear), -zone + thin) is Some(last) else {
    return open
  }
  let across = (radius - last) * zone / (zone - thin)
  if !(across >= -same && across <= 2.0 * zone + same) {
    return open
  }
  let cone = across > 10.0 * clear &&
    [0.5, 0.1]
    .iter()
    .all(k => {
      reader.radius_in(far, -(k * zone + thin), -k * zone) is Some(at) &&
      near(at, radius - k * across)
    })
  { ..open, end: zone, rim: if cone { radius - across } else { last }, cone, }
}

///|
/// The largest radius the body reaches in a stretch along the face outside `above`; `None` where
/// it can't be read.
pub fn Seat::stands_over(
  self : Seat,
  radius : Double,
  body : Extent,
  above : Double,
  from : Double,
  to : Double,
  probe : (Probe) -> Met,
) -> Double? {
  if !(a_radius(radius) && is_finite(above)) {
    return None
  }
  let clear = clear_of(radius)
  if !(to > from) || body.across <= above + clear {
    return Some(above)
  }
  let reader : Reader = { seat: self, probe, asked: 0, }
  match reader.met(above + clear, body.across + 1.0, from, to) {
    Part(e) => Some(larger(e.across, above))
    Nothing => Some(above)
    Unread => None
  }
}

///|
/// Whether the body leaves the stretch just past the end empty within a radius.
pub fn Seat::beside_clear(
  self : Seat,
  radius : Double,
  within : Double,
  probe : (Probe) -> Met,
) -> Bool {
  if !(a_radius(radius) && a_radius(within)) {
    return false
  }
  let clear = clear_of(radius)
  let reader : Reader = { seat: self, probe, asked: 0, }
  reader.met(0.0, within, -(1.0e3 * clear + clear), -clear) == Nothing
}

///|
/// The round block, its radius and its stretch along the normal, that takes the stretch a face
/// runs along out of a body, for the face to be grown by `by` there: from `before` past the seat's
/// end to `after` past the other.
pub fn Seat::grow_block(
  self : Seat,
  radius : Double,
  body : Extent,
  by : Double,
  before : Double,
  after : Double,
) -> (Double, Double, Double)? {
  let slab = body.across + radius + by.abs() + 1.0
  let (from, to) = self.span(-before, self.room + after)
  if a_radius(radius) &&
    is_finite(slab) &&
    slab > 0.0 &&
    from < to &&
    is_finite(from) &&
    is_finite(to) {
    Some((slab, from, to))
  } else {
    None
  }
}
