// One section of the bead, square to its root: the two legs, each followed along its part's own
// faces from the root to its toe (where a leg gauge's chord from the root touches), and the
// bead's face between the toes. A leg that crosses onto the next face of its part is in pieces,
// one to a face; at a sharp edge of its part it ends. Ported from
// `crates/weld-curved/src/section.rs`.

///|
/// The least sine of the angle between the two faces at the root for their sides to be told.
const SIDE = 0.02

///|
/// Two faces of a part whose normals are within this cosine (3 degrees) at their shared edge
/// carry a leg on from one to the other.
const SMOOTH = 0.99863

///|
/// The least sine of the angle at which the bead's face leaves its part at a toe: under that it is
/// a film on the part.
const TURN_OUT = 0.1

///|
/// A rim crossing this near (mm) a leg piece's start is the start itself: a root's end lies on
/// the edge between two of its seat's faces only to the model's own rounding.
const ON_RIM = 1.0e-4

///|
/// How far along its leg (mm) a seat leg that starts on its face's rim is asked for.
const PROBE = 0.02

///|
/// How near (mm) that point lies on the face to be on it.
const ON_FACE = 1.0e-4

///|
/// How near (mm) the next bead's seat must lie to this one's all along the root for the two to be
/// one surface there.
const FLUSH = 1.0e-7

///|
/// The sections (half a millimetre apart) either side over which a face that stands prouder than
/// asked is evened out along the root.
const EVEN = 3

///|
/// How much (a share of it) is added to what such a face stands prouder, for what lies between
/// two of those sections.
const SPARE = 0.02

///|
/// The most faces one leg crosses.
const MAX_PIECES = 6

///|
/// How far (mm) past a sharp edge of its face a leg is looked at for another part there...
const BEYOND = 0.05

///|
/// ...on its face's own surface carried on, and this far (mm) under it.
const INTO = 0.02

///|
/// How far (mm) along the bead's face from a toe the two points are that tell whether the bead
/// lies in another part there.
const NEAR_TOE = 0.05

///|
const OFF_TOE = 0.3

///|
/// Where the joint opens wider than this (radians, 135 degrees) the bead narrows, to nothing where
/// the two faces are flush: from there on a joint is a butt joint, not a fillet's.
const NARROWS : Double = 0.75 * PI

///|
/// A joint that opens wider than this (radians, 165 degrees) at a root's end has taken half the
/// bead's width away already: an end there is out to flush.
const ALL_BUT_FLUSH : Double = 165.0 / 180.0 * PI

///|
/// How many legs long a tapered end and a rounded one are.
const TAPER_LEGS = 4.5

///|
const ROUND_LEGS = 1.4

///|
/// How much higher a proud face stands at the tip of a rounded end than along the bead.
const DOME = 0.4

///|
/// How far a square end goes of the way out to flush: the flat rest is a butt joint's.
const SQUARE_OUT = 0.62

///|
/// The least leg (mm) at the tip of a tapered or rounded end.
const TIP = 0.3

///|
/// The least share of its legs that tip keeps.
const END_FLOOR = 0.05

///|
/// The least leg (mm) at the tip of an end that runs out to flush, and how far (mm) short of the
/// flat the tip is.
const FLUSH_TIP = 0.15

///|
const FLUSH_STOP = 0.5

///|
/// The shape of a bead's end: square, tapered (a long fade to a fine tip) or rounded (a round
/// nose, a little domed).
#derive(Eq, Debug)
pub(all) enum End {
  Square
  Taper
  Round
}

///|
/// The bead's face between its toes.
#derive(Eq, Debug)
pub(all) enum Finish {
  Flat
  /// Dipping so far towards the root at its middle.
  Concave(Double)
  /// Standing so far proud at its middle.
  Convex(Double)
}

///|
/// The share of its legs a bead keeps where the joint opens to `open` (radians): all of them up to
/// `NARROWS`, leaving that with no kink, and evenly down to none at flush.
fn open_share(open : Double) -> Double {
  let left = (PI - open) / (PI - NARROWS)
  @det.sin(left.max(0.0).min(1.0) * (0.5 * PI))
}

///|
/// The share of its legs a shaped end keeps at `u` of the way in from its tip (0 there, 1 where
/// the bead is whole), `floor` at the tip: a ramp that leaves the bead with no kink, or a quarter
/// of an ellipse.
fn end_share(end : End, u : Double, floor : Double) -> Double {
  let u = u.max(0.0).min(1.0)
  match end {
    Taper => floor + (1.0 - floor) * @det.sin(u * (0.5 * PI))
    Round => {
      // from where the ellipse is `floor` high
      let tip = 1.0 - (1.0 - floor * floor).sqrt()
      let v = tip + (1.0 - tip) * u
      (1.0 - (1.0 - v) * (1.0 - v)).sqrt()
    }
    Square => 1.0
  }
}

///|
/// How much prouder than asked the face is made at each of the sections read along a root, from
/// the least it needs at each (`need`): never less, and with no kink along the bead. At the root's
/// two ends it is the least itself, which the next bead there has too.
fn evened(need : Array[Double]) -> Array[Double] {
  let last = need.length() - 1
  Array::makei(need.length(), i => {
    let k = EVEN.min(i).min(last - i)
    let most = (j : Int32) => {
      let mut most = 0.0
      for m in (j - k).max(0)..<(j + k + 1).min(need.length()) {
        most = most.max(need[m])
      }
      most
    }
    let mut sum = 0.0
    for j in (i - k)..<(i + k + 1) {
      sum += most(j)
    }
    let mean = sum / (2 * k + 1).to_double()
    mean * (1.0 + SPARE * k.to_double() / EVEN.to_double())
  })
}

///|
/// The value at `x` (0 the first) of the smooth curve through `values`.
fn through(values : Array[Double], x : Double) -> Double {
  let last = (values.length() - 1).max(0)
  let i = x.max(0.0).to_int().min((last - 1).max(0))
  let at = (j : Int32) => values.get(j).unwrap_or(0.0)
  let rate = (j : Int32) => {
    let (lo, hi) = ((j - 1).max(0), (j + 1).min(last))
    (at(hi) - at(lo)) / (hi - lo).max(1).to_double()
  }
  let u = (x - i.to_double()).max(0.0).min(1.0)
  let v = 1.0 - u
  at(i) * (1.0 + 2.0 * u) * v * v +
  rate(i) * u * v * v +
  at(i + 1) * u * u * (3.0 - 2.0 * u) -
  rate(i + 1) * u * u * v
}

///|
/// One leg: its points from the root (`points[0]`) to the toe, the face each piece lies on, and the
/// rim edge each piece ends on (`None` for a toe reached at the leg's size).
priv struct Leg {
  points : Array[Vec3]
  faces : Array[Int32]
  exits : Array[Int32?]
}

///|
fn Leg::toe(self : Leg) -> Vec3 {
  self.points[self.points.length() - 1]
}

///|
/// Whether the leg ends at a sharp edge of its part, short of its size.
fn Leg::short(self : Leg) -> Bool {
  self.exits.last() is Some(Some(_))
}

///|
fn Leg::copy(self : Leg) -> Leg {
  { ..self, points: self.points.copy(), }
}

///|
/// One section of the bead at the root's parameter `t`.
priv struct Section {
  t : Double
  mut r : Vec3
  tan : Vec3
  wall : Leg
  seat : Leg
  /// The bead's face from the wall toe to the seat toe, one more point than strips.
  face : Array[Vec3]
  /// The angle the two faces open to at the root (radians).
  open : Double
  /// The shaped end the section is in (0 the root's start, 1 its end).
  shaped : Int32?
  /// The part the seat leg lies on (`Tracer::seat_of`).
  on : Int32
  /// How much (mm) prouder than asked the face stands to stay clear of the parts.
  prouder : Double
}

///|
/// The same section, its points its own to move.
fn Section::copy(self : Section) -> Section {
  {
    ..self,
    wall: self.wall.copy(),
    seat: self.seat.copy(),
    face: self.face.copy(),
  }
}

///|
/// Whether two sections have the same faces under their legs, in the same order, and lie in the
/// same shaped end: there is no kink between them.
fn Section::alike(self : Section, other : Section) -> Bool {
  self.wall.faces == other.wall.faces &&
  self.wall.exits == other.wall.exits &&
  self.seat.faces == other.seat.faces &&
  self.seat.exits == other.seat.exits &&
  self.shaped == other.shaped &&
  self.on == other.on
}

///|
/// Every point of the section a curve runs through along the bead, in one order for all sections
/// alike: the root, the wall leg's points after it, the seat leg's, then the face's points between
/// the toes.
fn Section::rails(self : Section) -> Array[Vec3] {
  let out = [self.r]
  for i in 1..<self.wall.points.length() {
    out.push(self.wall.points[i])
  }
  for i in 1..<self.seat.points.length() {
    out.push(self.seat.points[i])
  }
  for i in 1..<(self.face.length() - 1) {
    out.push(self.face[i])
  }
  out
}

///|
/// Points for telling whether the section lies in another part: the root, two points of the bead's
/// face a little way from each toe, the middle of the face, and a point inside the bead (a bead
/// whose every curve lies on another part's skin is still in that part). The toes themselves say
/// nothing of a part that stands on the same face as the bead: they lie on the face that part
/// stands on, on its skin.
fn Section::probes(self : Section) -> Array[Vec3] {
  let (wall, seat) = (self.wall.toe(), self.seat.toe())
  let n = self.face.length()
  let middle = if n > 2 { self.face[n / 2] } else { (wall + seat).scale(0.5) }
  let along = (toe : Vec3, next : Vec3, far : Double) => {
    let way = next - toe
    let long = way.len()
    if long > far {
      toe + way.scale(far / long)
    } else {
      next
    }
  }
  let after_wall = self.face.get(1).unwrap_or(seat)
  let before_seat = if n > 1 { self.face[n - 2] } else { wall }
  [
    self.r,
    along(wall, after_wall, NEAR_TOE),
    along(wall, after_wall, OFF_TOE),
    along(seat, before_seat, NEAR_TOE),
    along(seat, before_seat, OFF_TOE),
    middle,
    (self.r + middle).scale(0.5),
  ]
}

///|
/// What rail `rail` is, for a notice.
fn Section::rail_name(self : Section, rail : Int32) -> String {
  let (wall, seat) = (self.wall.faces.length(), self.seat.faces.length())
  if rail == 0 {
    "the root"
  } else if rail <= wall {
    "the wall leg's point \{rail} of \{wall}"
  } else if rail <= wall + seat {
    "the seat leg's point \{rail - wall} of \{seat}"
  } else {
    "the face's point \{rail - wall - seat} of \{self.face.length() - 1}"
  }
}

///|
/// The rail of the seat leg's point `k` (0 the root).
fn Section::seat_rail(self : Section, k : Int32) -> Int32 {
  if k == 0 {
    0
  } else {
    self.wall.faces.length() + k
  }
}

///|
/// The rail of the face's point `q` (0 the wall toe, the last the seat toe).
fn Section::face_rail(self : Section, q : Int32) -> Int32 {
  let (wall, seat) = (self.wall.faces.length(), self.seat.faces.length())
  if q == 0 {
    wall
  } else if q + 1 >= self.face.length() {
    wall + seat
  } else {
    wall + seat + q
  }
}

///|
/// The bead's face between the toes `w` and `s`, as `strips + 1` points: straight, or the arc of
/// a circle whose middle stands `sag` off the chord along `m` (the unit vector away from the root,
/// square to the chord): a convex face for a positive `sag`, a concave one for a negative.
fn profile(
  w : Vec3,
  s : Vec3,
  m : Vec3,
  sag : Double,
  strips : Int32,
) -> Array[Vec3] {
  let n = strips.max(1)
  let share = (k : Int32) => k.to_double() / n.to_double()
  let chord = s - w
  let long = chord.len()
  if sag.abs() < 1.0e-9 || long < 1.0e-9 {
    return Array::makei(n + 1, k => {
      if k == n {
        s
      } else {
        w + chord.scale(share(k))
      }
    })
  }
  let c = chord.scale(1.0 / long)
  let sign = if sag > 0.0 { 1.0 } else { -1.0 }
  let rho = (0.25 * long * long + sag * sag) / (2.0 * sag.abs())
  let apex = m.scale(sign)
  let centre = (w + s).scale(0.5) + m.scale(sag - sign * rho)
  let alpha = @det.asin((0.5 * long / rho).min(1.0))
  Array::makei(n + 1, k => {
    if k == 0 {
      w
    } else if k == n {
      s
    } else {
      let b = alpha * (2.0 * share(k) - 1.0)
      let (sin, cos) = @det.sin_cos(b)
      centre + (apex.scale(cos) + c.scale(sin)).scale(rho)
    }
  })
}

///|
/// How far (radians) the bead's face `face` (as `profile` gives it) turns from toe to toe. Its
/// strips turn evenly, so its first and last strips differ by one strip's share less.
fn turn_of(face : Array[Vec3]) -> Double {
  let n = face.length() - 1
  if n < 2 {
    return 0.0
  }
  let way = (k : Int32) => (face[k + 1] - face[k]).normalized()
  let between = match (way(0), way(n - 1)) {
    (Some(a), Some(b)) => @det.acos(clamp1(a.dot(b)))
    _ => 0.0
  }
  between * n.to_double() / (n - 1).to_double()
}

///|
/// The way out of a joint that the bead's face stands along: `out` (the two faces' normals at the
/// root, added) less its part along the root's direction `tan` and its part along the line
/// between the toes `c`, so that it lies in the section's own plane.
fn way_out(out : Vec3, tan : Vec3, c : Vec3) -> Vec3? {
  let in_plane = out - tan.scale(out.dot(tan))
  (in_plane - c.scale(in_plane.dot(c))).normalized()
}

///|
/// The point of both surfaces in the plane through `r` square to `tan`, nearest `r`: where the
/// root is to the last digit, whatever the model's edge is off by.
fn meet(a : Surf, b : Surf, r : Vec3, tan : Vec3) -> Vec3? {
  let mut x = r
  for _ in 0..<6 {
    let (f0, f1, f2) = (a.off(x), b.off(x), (x - r).dot(tan))
    if f0.abs() < 1.0e-13 && f1.abs() < 1.0e-13 && f2.abs() < 1.0e-13 {
      break
    }
    guard (a.normal(x), b.normal(x)) is (Some(na), Some(nb)) else {
      return None
    }
    let det = na.dot(nb.cross(tan))
    if det.abs() < 1.0e-9 {
      return None
    }
    x = x -
      (nb.cross(tan).scale(f0) +
      tan.cross(na).scale(f1) +
      na.cross(nb).scale(f2)).scale(1.0 / det)
  }
  if x.is_finite() {
    Some(x)
  } else {
    None
  }
}

///|
/// The normals of the two faces at `r`, and the ways the two legs run from there: each along its
/// own face square to the root's direction `tan`, away from the other face.
fn sides(
  wall : Surf,
  seat : Surf,
  r : Vec3,
  tan : Vec3,
) -> (Vec3, Vec3, Vec3, Vec3)? {
  guard (wall.normal(r), seat.normal(r)) is (Some(nw), Some(ns)) else {
    return None
  }
  let away = (n : Vec3, other : Vec3) => {
    n.cross(tan).normalized().map(d => if d.dot(other) < 0.0 { -d } else { d })
  }
  guard (away(nw, ns), away(ns, nw)) is (Some(dw), Some(ds)) else {
    return None
  }
  Some((nw, ns, dw, ds))
}

///|
/// A part the next bead at an end of the root lies on, its seat flush with this bead's.
priv struct Over {
  part : Part
  face : Int32
  /// Where along the root the root lies on that face.
  on : Array[(Double, Double)]
}

///|
/// A tapered or rounded end of a bead.
priv struct EndShape {
  end : End
  /// The root's point at the tip, and its parameter where the shape is done.
  tip : Vec3
  until : Double
  /// How far (mm) that is from the tip, measured in space.
  reach : Double
  /// The share of its legs the bead keeps at the tip.
  floor : Double
}

///|
/// What reads the sections of one root.
priv struct Tracer {
  wall : Part
  seat : Part
  curve : EdgeCurve
  edge : Int32
  wall_face : Int32
  seat_face : Int32
  /// The wall leg's size and the seat leg's.
  legs : (Double, Double)
  finish : Finish
  /// Strips across the bead's face.
  mut strips : Int32
  /// Whether a face had to stand prouder than asked, or would have with more than one strip.
  mut bulged : Bool
  /// What was met along the way that the bead's notices should say.
  notes : Array[String]
  /// The other parts at the joint: a leg carries on past a sharp edge of its face that has one
  /// of them beyond it.
  others : Array[Cover]
  /// The root's parameter at its two ends.
  span : (Double, Double)
  /// The shapes of the bead's two ends; `None` for a square one.
  shapes : Array[EndShape?]
  /// For a root that runs out to flush: the sine of half the angle the joint opens to where the
  /// bead is last whole. From there on it keeps its width (`Tracer::whole_share`).
  mut widest : Double?
  /// The other parts the seat leg may lie on (`Tracer::lie_over`), and where along the root
  /// the root lies on the seat's own face.
  over : Array[Over]
  mut on_seat : Array[(Double, Double)]
  /// How much prouder than asked the face is made along the root: the root's parameter at the
  /// first and last of the values, and the values, evenly apart (`evened`).
  mut prouder : (Double, Double, Array[Double])?
}

///|
/// Takes in the seats (a part among the joint's others, its face) the next beads at the root's
/// ends lie on, where they are flush with this one's all along the root. Where the two parts
/// meet, a leg then lies on whichever of them is the higher under its toe, so at the change
/// from one seat to the other both beads end in the same section.
fn Tracer::lie_over(self : Tracer, seats : Array[(Int32, Int32)]) -> Unit {
  guard self.seat.face(self.seat_face).surf is Some(own) else { return }
  let (a, b) = self.span
  let along = self.curve.points(a, b, 8).map(p => own.onto(p))
  for one in seats {
    let (k, face) = one
    guard self.others.get(k) is Some(cover) else { continue }
    let part = Part::new(cover.body)
    guard part.face(face).surf is Some(surf) else { continue }
    if along.all(p => {
        surf.off(p).abs() <= FLUSH &&
        (own.normal(p), surf.normal(p)) is (Some(m), Some(n)) &&
        m.dot(n) >= SMOOTH
      }) {
      self.over.push({ part, face, on: self.lies_on(part, face), })
    }
  }
  if !self.over.is_empty() {
    self.on_seat = self.lies_on(self.seat, self.seat_face)
  }
}

///|
/// The stretches of the root (its parameter) that lie on `face` itself, not only on its surface:
/// read once, so that no section asks it.
fn Tracer::lies_on(
  self : Tracer,
  part : Part,
  face : Int32,
) -> Array[(Double, Double)] {
  let steps = 32
  let (a, b) = self.span
  let holds = (t : Double) => {
    match self.curve.point(t) {
      Some(p) => part.body.lies_on(face, p, ON_FACE)
      None => false
    }
  }
  let out = []
  let mut before = a
  let mut was = holds(a)
  let mut from = a
  for k in 1..<=steps {
    let t = if k == steps {
      b
    } else {
      a + (b - a) * k.to_double() / steps.to_double()
    }
    let is_on = holds(t)
    if is_on != was {
      let mut lo = before
      let mut hi = t
      for _ in 0..<20 {
        let mid = 0.5 * (lo + hi)
        if holds(mid) == was {
          lo = mid
        } else {
          hi = mid
        }
      }
      if was {
        out.push((from, lo))
      }
      from = hi
    }
    before = t
    was = is_on
  }
  if was {
    out.push((from, b))
  }
  out
}

///|
/// The part a section's seat leg lies on: the seat (0), or one of the parts it may lie over.
fn Tracer::seat_of(self : Tracer, on : Int32) -> Part {
  if on == 0 {
    self.seat
  } else {
    self.over[on - 1].part
  }
}

///|
/// The seat leg from the root `r` along `toward`, and the part it lies on: the higher of the
/// seat and the parts it may lie over, at its toe.
fn Tracer::seat_leg(
  self : Tracer,
  t : Double,
  r : Vec3,
  tan : Vec3,
  toward : Vec3,
  z : Double,
) -> Result[(Int32, Leg), Flaw] {
  let mut best : (Int32, Leg, Surf)? = None
  if !self.over.is_empty() {
    let seats = [(self.seat, self.seat_face, self.on_seat)]
    for over in self.over {
      seats.push((over.part, over.face, over.on))
    }
    for k, seat in seats {
      let (part, face, on) = seat
      let lies = on.any(s => t >= s.0 && t <= s.1)
      guard self.leg_from_beside(part, face, lies, r, tan, toward, z)
        is Some(leg) else {
        continue
      }
      // (over another part only where the leg is whole there)
      guard (k == 0 || !leg.short()) &&
        leg.faces.last() is Some(f) &&
        part.face(f).surf is Some(surf) else {
        continue
      }
      match best {
        Some((_, _, held)) if !(held.off(leg.toe()) > 0.0) => ()
        _ => best = Some((k, leg, surf))
      }
    }
  }
  match best {
    Some((k, leg, _)) => Ok((k, leg))
    None =>
      self
      .leg(self.seat, self.seat_face, None, "seat", r, tan, toward, z)
      .map(leg => (0, leg))
  }
}

///|
/// The seat leg over `face` of `part` from a root point that may lie beside the face, on
/// another part flush with it: from where the leg comes onto the face. `None` where it does not.
fn Tracer::leg_from_beside(
  self : Tracer,
  part : Part,
  face : Int32,
  lies : Bool,
  r : Vec3,
  tan : Vec3,
  toward : Vec3,
  z : Double,
) -> Leg? {
  let data = part.face(face)
  guard data.surf is Some(surf) && surf.cut(r, r, tan, toward) is Some(cut) else {
    return None
  }
  let tiny = cut.step(ON_RIM)
  let mut first : (Double, Rim)? = None
  for rim in data.rims {
    if rim.far(r, 1.01 * z + 0.01) {
      continue
    }
    let hits = []
    rim.crossings(r, tan, hits)
    for x in hits {
      if cut.travel_to(x) is Some(s) &&
        s >= -tiny &&
        s <= cut.reach() &&
        !(first is Some((best, _)) && best <= s) {
        first = Some((s, rim))
      }
    }
  }
  let entry = match first {
    Some((s, rim)) if leads_onto(part, data, face, rim, cut.at(s), cut.rate(s)) =>
      Some(rim.edge)
    _ => None
  }
  if entry is None && !lies {
    return None
  }
  match self.leg(part, face, entry, "seat", r, tan, toward, z) {
    Ok(leg) => Some(leg)
    Err(_) => None
  }
}

///|
/// Whether a leg that crosses `rim` of `face` at `p` the way `heading` comes onto the face there.
fn leads_onto(
  part : Part,
  data : Face,
  face : Int32,
  rim : Rim,
  p : Vec3,
  heading : Vec3,
) -> Bool {
  let left = (p : Vec3) => {
    match (data.surf, rim.along(p)) {
      (Some(surf), Some(along)) =>
        match surf.normal(p) {
          Some(n) => n.cross(along).normalized()
          None => None
        }
      _ => None
    }
  }
  guard left(p) is Some(way) else { return false }
  let side = heading.dot(way) / heading.len().max(1.0e-12)
  if !(side.abs() > 1.0e-3) {
    return false
  }
  let lies_left = match data.left.get(rim.edge) {
    Some(known) => known
    None => {
      let m = rim.middle()
      let lies = left(m) is Some(way) &&
        part.body.lies_on(face, m + way.scale(PROBE), ON_FACE)
      data.left[rim.edge] = lies
      lies
    }
  }
  (side > 0.0) == lies_left
}

///|
/// Ends the bead as `ends` say, and gives the stretch of the root it then runs along.
///
/// Where the joint runs out to flush, a bead with whole legs swells as the joint opens and is
/// a film at its end. A welder's bead keeps its width to the stop: so does this one, from
/// where the weld's other beads end on this root, or else from the root's other end.
fn Tracer::end_as(self : Tracer, ends : Ends) -> (Double, Double) {
  let (a, b) = self.span
  let ways = [(a, b), (b, a)]
  let flush = ways.map(w => {
    self.opening(w.0 + (w.1 - w.0) * 0.01) is Some(open) && open > ALL_BUT_FLUSH
  })
  let half = self.halfway()
  let met = ends.meets.map(p => self.nearest(p))
  let shapes = [ends.shapes.0, ends.shapes.1]
  let shared = shapes.all(s => s is Some(Taper | Round))
  // How far in each end may reach.
  let limits = if shared { [half, half] } else { [b, a] }
  for which in 0..<2 {
    if flush[which] {
      let near = (t : Double) => if which == 0 { t - a } else { b - t }
      let other = if (flush[0] && flush[1]) || shared {
        half
      } else if which == 0 {
        b
      } else {
        a
      }
      let mut limit = other
      for t in met {
        if near(t) < near(limit) {
          limit = t
        }
      }
      limits[which] = limit
    }
  }
  // (a bead that goes on from a flush end, or a joint all but flat the whole way, narrows as
  // it opens)
  let opens = []
  for which in 0..<2 {
    if flush[which] {
      opens.push(
        if shapes[which] is Some(_) {
          self.opening(limits[which])
        } else {
          None
        },
      )
    }
  }
  if !opens.is_empty() &&
    opens.all(open => open is Some(open) && open <= NARROWS) {
    let mut widest = 0.5 * PI
    for open in opens {
      widest = widest.max(open.unwrap_or(0.0))
    }
    self.widest = Some(@det.sin(0.5 * widest))
  }
  let stretch = [a, b]
  for which in 0..<2 {
    guard shapes[which] is Some(end) else { continue }
    let out = flush[which]
    let limit = limits[which]
    if out && self.widest is None {
      continue
    }
    if end is Square {
      if out && self.stop(which, limit) is Some(stop) {
        stretch[which] = stop
      }
      continue
    }
    let root_end = if which == 0 { a } else { b }
    let tip = if out {
      self.short_of(root_end, limit, FLUSH_STOP)
    } else {
      root_end
    }
    let shape = self.end_shape(tip, end, limit, out)
    if shape is Some(_) {
      stretch[which] = tip
    }
    self.shapes[which] = shape
  }
  (stretch[0], stretch[1])
}

///|
/// The share of its legs the bead keeps where the joint opens to `open`, its ends aside.
fn Tracer::whole_share(self : Tracer, open : Double) -> Double {
  match self.widest {
    None => open_share(open)
    Some(widest) => (widest / @det.sin(0.5 * open).max(1.0e-9)).min(1.0)
  }
}

///|
/// The root's parameter halfway along its length.
fn Tracer::halfway(self : Tracer) -> Double {
  let (a, b) = self.span
  let points = self.curve.points(a, b, 64)
  let whole = run_length(points)
  let mut gone = 0.0
  for k in 1..<points.length() {
    gone += (points[k] - points[k - 1]).len()
    if gone >= 0.5 * whole {
      return a + (b - a) * k.to_double() / 64.0
    }
  }
  0.5 * (a + b)
}

///|
/// The root's parameter nearest the point `p`.
fn Tracer::nearest(self : Tracer, p : Vec3) -> Double {
  let (a, b) = self.span
  let off = (t : Double) => {
    match self.curve.point(t) {
      Some(q) => (q - p).len()
      None => @double.infinity
    }
  }
  let step = (b - a) / 256.0
  let mut at = a
  let mut least = @double.infinity
  for k in 0..<=256 {
    let t = a + step * k.to_double()
    let d = off(t)
    if d < least {
      least = d
      at = t
    }
  }
  let mut lo = (at - step).max(a)
  let mut hi = (at + step).min(b)
  for _ in 0..<60 {
    let third = (hi - lo) / 3.0
    if off(lo + third) < off(hi - third) {
      hi -= third
    } else {
      lo += third
    }
  }
  0.5 * (lo + hi)
}

///|
/// Between the parameters `from` and `to`, the first place `done` holds (it holds from there
/// on); `to` where it never does.
fn first_place(from : Double, to : Double, done : (Double) -> Bool) -> Double {
  let at = (k : Double) => from + (to - from) * k
  for k in 1..<=64 {
    if done(at(k.to_double() / 64.0)) {
      let mut lo = (k - 1).to_double() / 64.0
      let mut hi = k.to_double() / 64.0
      for _ in 0..<40 {
        let mid = 0.5 * (lo + hi)
        if done(at(mid)) {
          hi = mid
        } else {
          lo = mid
        }
      }
      return at(hi)
    }
  }
  to
}

///|
/// Where a square end stops on the way out from `whole` to the flush end `which`.
fn Tracer::stop(self : Tracer, which : Int32, whole : Double) -> Double? {
  let end = if which == 0 { self.span.0 } else { self.span.1 }
  guard (self.curve.point(whole), self.curve.point(end))
    is (Some(start), Some(q)) else {
    return None
  }
  let far = (q - start).len()
  Some(
    first_place(whole, end, t => {
      self.curve.point(t) is Some(p) && (p - start).len() >= SQUARE_OUT * far
    }),
  )
}

///|
/// The root's parameter `by` mm in from its end at `from`, towards `limit`.
fn Tracer::short_of(
  self : Tracer,
  from : Double,
  limit : Double,
  by : Double,
) -> Double {
  guard self.curve.point(from) is Some(start) else { return from }
  first_place(from, limit, t => {
    self.curve.point(t) is Some(p) && (p - start).len() >= by
  })
}

///|
/// The end with its tip at the parameter `from` tapered or rounded, no further in than `limit`.
fn Tracer::end_shape(
  self : Tracer,
  from : Double,
  end : End,
  limit : Double,
  flush : Bool,
) -> EndShape? {
  let legs = if end is Taper { TAPER_LEGS } else { ROUND_LEGS }
  let long = legs * self.legs.0.max(self.legs.1)
  guard self.curve.point(from) is Some(tip) else { return None }
  let until = first_place(from, limit, t => {
    self.curve.point(t) is Some(p) && (p - tip).len() >= long
  })
  guard self.curve.point(until) is Some(p) else { return None }
  let reach = (p - tip).len()
  if !(reach > THIN) {
    return None
  }
  // (a hair in: right at a flush end the two sides cannot be told)
  guard self.opening(from + (limit - from) * 0.01) is Some(open) else {
    return None
  }
  // The tip's throat stays over THIN, however wide the joint opens; at a flush end, where it
  // has none, the face stands proud.
  let least = if flush {
    FLUSH_TIP
  } else {
    TIP.max(1.2 * THIN / @det.cos(0.5 * open))
  }
  let leg = self.legs.0.min(self.legs.1) * self.whole_share(open)
  let floor = (least / leg).max(if flush { 0.0 } else { END_FLOOR }).min(1.0)
  Some({ end, tip, until, reach, floor, })
}

///|
/// The angle (radians) the two faces open to at the root's parameter `t`.
fn Tracer::opening(self : Tracer, t : Double) -> Double? {
  guard self.guide(t) is Some((r, tan)) &&
    self.wall.face(self.wall_face).surf is Some(wall) &&
    self.seat.face(self.seat_face).surf is Some(seat) &&
    sides(wall, seat, r, tan) is Some((_, _, dw, ds)) else {
    return None
  }
  Some(@det.acos(clamp1(dw.dot(ds))))
}

///|
/// The root's parameters at `n` steps from `t0` to `t1`, a stretch in the shaped end `shaped` or
/// in none: even steps, but round a rounded end's ellipse even steps of its angle (nearly all of
/// that ellipse's turn is in its first hundredth of a millimetre).
fn Tracer::stations(
  self : Tracer,
  shaped : Int32?,
  t0 : Double,
  t1 : Double,
  n : Int32,
) -> Array[Double] {
  let round = match shaped {
    Some(which) =>
      match self.shapes[which] {
        Some({ end: Round, .. } as shape) => Some(shape)
        _ => None
      }
    None => None
  }
  let angle = (t : Double) => {
    match (round, self.curve.point(t)) {
      (Some(shape), Some(p)) => {
        let nose = 1.0 - (1.0 - shape.floor * shape.floor).max(0.0).sqrt()
        let u = ((p - shape.tip).len() / shape.reach).min(1.0)
        Some(@det.acos(clamp1(1.0 - nose - (1.0 - nose) * u)))
      }
      _ => None
    }
  }
  let turn = match (angle(t0), angle(t1)) {
    (Some(from), Some(to)) if from != to => Some((from, to))
    _ => None
  }
  Array::makei(n + 1, j => {
    let k = j.to_double() / n.to_double()
    let even = t0 + (t1 - t0) * k
    guard turn is Some((from, to)) && j > 0 && j < n else { return even }
    let want = from + (to - from) * k
    let mut lo = t0
    let mut hi = t1
    for _ in 0..<50 {
      let mid = 0.5 * (lo + hi)
      if angle(mid) is Some(a) && (a < want) == (from < to) {
        lo = mid
      } else {
        hi = mid
      }
    }
    0.5 * (lo + hi)
  })
}

///|
/// The share of its legs the bead keeps at the root's parameter `t`, where its point is `at`
/// and the joint opens to `open`; how many times as proud its face stands there; and the
/// shaped end `t` is in.
fn Tracer::share(
  self : Tracer,
  t : Double,
  at : Vec3,
  open : Double,
) -> (Double, Double, Int32?) {
  let whole = self.whole_share(open)
  for which, shape in self.shapes {
    guard shape is Some(shape) else { continue }
    let within = if which == 0 { t <= shape.until } else { t >= shape.until }
    if within {
      let u = ((at - shape.tip).len() / shape.reach).min(1.0)
      let dome = if shape.end is Round {
        let c = @det.cos(u * (0.5 * PI))
        1.0 + DOME * (c * c)
      } else {
        1.0
      }
      return (whole * end_share(shape.end, u, shape.floor), dome, Some(which))
    }
  }
  (whole, 1.0, None)
}

///|
/// The root's point and direction at the parameter `t`.
fn Tracer::guide(self : Tracer, t : Double) -> (Vec3, Vec3)? {
  match (self.curve.point(t), self.curve.tangent(t)) {
    (Some(p), Some(tan)) => Some((p, tan))
    _ => None
  }
}

///|
/// The section at the root's parameter `t`.
fn Tracer::section(self : Tracer, t : Double) -> Result[Section, Flaw] {
  guard self.guide(t) is Some((at, tan)) else { return Err(NoPoint) }
  guard self.wall.face(self.wall_face).surf is Some(wall_surf) else {
    return Err(Surface("wall"))
  }
  guard self.seat.face(self.seat_face).surf is Some(seat_surf) else {
    return Err(Surface("seat"))
  }
  let gap = seat_surf.off(at).abs()
  if gap > OFF_SEAT {
    return Err(OffSeat(gap))
  }
  guard sides(wall_surf, seat_surf, at, tan) is Some((nw, ns, dw, ds)) else {
    return Err(NoPoint)
  }
  let open = @det.acos(clamp1(dw.dot(ds)))
  let flat = Flaw::Flat(open * 180.0 / PI)
  if dw.dot(ns) < SIDE || ds.dot(nw) < SIDE {
    return Err(flat)
  }
  guard meet(wall_surf, seat_surf, at, tan) is Some(r) else { return Err(flat) }
  guard sides(wall_surf, seat_surf, r, tan) is Some((_, _, dw, ds)) else {
    return Err(NoPoint)
  }
  let (share, dome, shaped) = self.share(t, at, open)
  let on_wall = self.legs.0 * share
  let on_seat = self.legs.1 * share
  if on_wall.min(on_seat) < THIN {
    return Err(flat)
  }
  let wall = match
    self.leg(
      self.wall,
      self.wall_face,
      Some(self.edge),
      "wall",
      r,
      tan,
      dw,
      on_wall,
    ) {
    Ok(leg) => leg
    Err(flaw) => return Err(flaw)
  }
  let (on, seat) = match self.seat_leg(t, r, tan, ds, on_seat) {
    Ok(found) => found
    Err(flaw) => return Err(flaw)
  }
  let more = match self.prouder {
    Some((from, to, values)) =>
      through(
        values,
        (t - from) / (to - from) * (values.length() - 1).to_double(),
      )
    None => 0.0
  }
  match
    self.face(r, tan, wall, self.seat_of(on), seat, share, share * dome, more) {
    Ok((face, prouder)) =>
      Ok({ t, r, tan, wall, seat, face, open, shaped, on, prouder, })
    Err(flaw) => Err(flaw)
  }
}

///|
/// One leg from the root `r` along `toward`, of size `z`, on the faces of `part` from `first`.
/// `root_edge` is the root's own edge on the wall's part (it is no rim to cross); the seat's
/// leg has none, and may start on its face's rim.
fn Tracer::leg(
  self : Tracer,
  part : Part,
  first : Int32,
  root_edge : Int32?,
  which : String,
  r : Vec3,
  tan : Vec3,
  toward : Vec3,
  z : Double,
) -> Result[Leg, Flaw] {
  let points = [r]
  let faces : Array[Int32] = []
  let exits : Array[Int32?] = []
  let mut face = first
  let mut from = r
  let mut heading = toward
  let mut skip = root_edge
  for piece in 0..<MAX_PIECES {
    let data = part.face(face)
    guard data.surf is Some(surf) else { return Err(Surface(which)) }
    guard surf.cut(from, r, tan, heading) is Some(cut) else {
      return Err(NoLeg(which))
    }
    let tiny = cut.step(ON_RIM)
    // The first rim the leg crosses on this face, and whether it starts on one.
    let mut exit : (Double, Rim, Vec3)? = None
    let mut on_rim : Rim? = None
    for rim in data.rims {
      if skip == Some(rim.edge) || rim.far(r, 1.01 * z + 0.01) {
        continue
      }
      let hits = []
      rim.crossings(r, tan, hits)
      for x in hits {
        guard cut.travel_to(x) is Some(s) else { continue }
        if s.abs() <= tiny {
          on_rim = Some(rim)
        } else if s > tiny &&
          s <= cut.reach() &&
          !(exit is Some((best, _, _)) && best <= s) {
          exit = Some((s, rim, x))
        }
      }
    }
    // A leg that starts on its face's rim may leave the face at once: a seat leg at the
    // end of a root that runs on to the seat's next face, a wall leg where the next edge
    // of the wall's own cope cuts the wall off. A point a little way on says which, once to a
    // rim edge; after that the side of the rim the leg sets off to says it.
    if piece == 0 && on_rim is Some(rim) {
      let set_off = cut.rate(0.0)
      let side = match (surf.normal(from), rim.along(from)) {
        (Some(n), Some(along)) => {
          let side = set_off.dot(n.cross(along)) / set_off.len().max(1.0e-12)
          if side.abs() > 1.0e-3 {
            Some(side > 0.0)
          } else {
            None
          }
        }
        _ => None
      }
      let stays = match (side, data.starts.get(rim.edge)) {
        (Some(side), Some((was, stayed))) => (side == was) == stayed
        _ => {
          let stays = part.body.lies_on(face, cut.at(cut.step(PROBE)), ON_FACE)
          if side is Some(side) {
            data.starts[rim.edge] = (side, stays)
          }
          stays
        }
      }
      if !stays {
        exit = Some((0.0, rim, from))
      }
    }
    let limit = match exit {
      Some((s, _, _)) => s
      None => @double.infinity
    }
    if cut.chord(r, z, limit) is Some(s) {
      points.push(cut.at(s))
      faces.push(face)
      exits.push(None)
      return Ok({ points, faces, exits, })
    }
    guard exit is Some((s, rim, x)) else { return Err(NoLeg(which)) }
    // Across the rim the leg goes on where the next face carries on smoothly; at a sharp
    // edge of the part (or a face that is no plane or cylinder) it ends there.
    let x = surf.onto(x)
    let mut next : (Int32, Surf)? = None
    if rim.other is Some(f) &&
      part.face(f).surf is Some(beyond) &&
      (surf.normal(x), beyond.normal(x)) is (Some(m), Some(n)) &&
      m.dot(n) >= SMOOTH {
      next = Some((f, beyond))
    }
    // A sharp edge with another part beyond it does not end the leg: the next cope of a
    // tube that sits on two parts, or a seat that ends flush against the next rail. The
    // leg carries on over its face's own surface to its size. What then lies in the
    // other part is cut off at that part's skin; on a flush part the leg lies on it.
    if next is None &&
      cut.chord(r, z, @double.infinity) is Some(toe) &&
      surf.normal(x) is Some(n) {
      let on = cut.at(s + cut.step(BEYOND))
      if self.lies_beyond(data, rim.edge, on, on - n.scale(INTO)) {
        points.push(cut.at(toe))
        faces.push(face)
        exits.push(None)
        return Ok({ points, faces, exits, })
      }
    }
    faces.push(face)
    exits.push(Some(rim.edge))
    guard next is Some((f, beyond)) else {
      points.push(x)
      return Ok({ points, faces, exits, })
    }
    let x = beyond.onto(x)
    points.push(x)
    face = f
    from = x
    heading = cut.rate(s)
    skip = Some(rim.edge)
  }
  Err(NoLeg(which))
}

///|
/// Whether another part lies just past the sharp edge `edge` of `face`: at `on`, or at
/// `into`, a hair under the face's own surface. Where one was found past this edge before, its
/// place by formula is enough while the points stay under every face the whole of it lies under.
fn Tracer::lies_beyond(
  self : Tracer,
  face : Face,
  edge : Int32,
  on : Vec3,
  into : Vec3,
) -> Bool {
  if face.beyond.get(edge) is Some(k) &&
    (self.others[k].near(on) || self.others[k].near(into)) {
    return true
  }
  for k, other in self.others {
    if other.holds(on) || other.holds(into) {
      face.beyond[edge] = k
      return true
    }
  }
  false
}

///|
/// The bead's face between the two toes, in the section through `r` square to `tan`: as
/// asked and `more` (mm) prouder, or as near it as stays out of the parts; and how much
/// prouder than asked that is. `dips`, `stands`: what the face keeps here of the depth it dips by
/// or the height it stands proud.
fn Tracer::face(
  self : Tracer,
  r : Vec3,
  tan : Vec3,
  wall : Leg,
  seat_part : Part,
  seat : Leg,
  dips : Double,
  stands : Double,
  more : Double,
) -> Result[(Array[Vec3], Double), Flaw] {
  let (w, s) = (wall.toe(), seat.toe())
  for one in [(wall, "wall", w), (seat, "seat", s)] {
    let (leg, which, toe) = one
    let long = (toe - r).len()
    if long < THIN {
      return Err(if leg.short() { Cut(which, long) } else { NoLeg(which) })
    }
  }
  let chord = s - w
  let long = chord.len()
  if long < THIN {
    return Err(Thin(long))
  }
  let c = chord.scale(1.0 / long)
  let surfs = (part : Part, leg : Leg) => {
    leg.faces.filter_map(f => part.face(f).surf)
  }
  let wall_surfs = surfs(self.wall, wall)
  let seat_surfs = surfs(seat_part, seat)
  if wall_surfs.length() != wall.faces.length() ||
    seat_surfs.length() != seat.faces.length() ||
    wall_surfs.is_empty() ||
    seat_surfs.is_empty() {
    return Err(NoPoint)
  }
  let v = (w + s).scale(0.5) - r
  let rise = v - c.scale(v.dot(c))
  // The way out of the joint, square to the line between the toes: between the two faces'
  // own ways out at the root. Not the way from the root to that line: where a leg runs
  // round a corner its toe drops behind the root, the line between the toes passes under
  // the root, and that way points into the parts.
  let out = match (wall_surfs[0].normal(r), seat_surfs[0].normal(r)) {
    (Some(a), Some(b)) => way_out(a + b, tan, c)
    _ => None
  }
  let out = if out is None { rise.normalized() } else { out }
  guard out is Some(m) else { return Err(Thin(0.0)) }
  // How far the line between the toes stands out of the root: nothing, or less, where
  // the toes have dropped behind it. There no flat or concave face is to be had, and the
  // face stands proud, as it does over any round that comes through it.
  let throat = rise.dot(m)
  let low = throat < THIN
  let asked = match self.finish {
    Flat => 0.0
    // A concave face stays the weld tolerance above the root, a convex one under half
    // a turn.
    Concave(depth) =>
      -(depth * dips)
      .max(0.0)
      .min(0.9 * throat.max(0.0))
      .min((throat - THIN).max(0.0))
      .min(0.45 * long)
    Convex(height) => (height * stands).max(0.0).min(0.45 * long)
  }
  guard (
      wall_surfs[wall_surfs.length() - 1].normal(w),
      seat_surfs[seat_surfs.length() - 1].normal(s),
    )
    is (Some(nw), Some(ns)) else {
    return Err(NoPoint)
  }
  // Whether `p` lies in a leg's part, or less than `need` over it: by the surface of the
  // leg's piece nearest it.
  let under = (leg : Leg, surfs : Array[Surf], p : Vec3, need : Double) => {
    let mut nearest = 0
    let mut least = @double.infinity
    for k in 0..<surfs.length() {
      let d = off_stretch(p, leg.points[k], leg.points[k + 1])
      if d < least {
        least = d
        nearest = k
      }
    }
    surfs[nearest].off(p) < need
  }
  // The face must leave each part at its toe, and stand the weld tolerance off both parts
  // two millimetres and more from its toes, tapering to them: a face that only just
  // clears a part is a film on it there.
  let clear = (sag : Double) => {
    let points = profile(w, s, m, sag, self.strips)
    let n = points.length()
    let (from_w, from_s) = (points[1] - w, points[n - 2] - s)
    if from_w.dot(nw) < TURN_OUT * from_w.len() ||
      from_s.dot(ns) < TURN_OUT * from_s.len() {
      return None
    }
    for i in 1..<(n - 1) {
      let p = points[i]
      let need = THIN * (0.5 * (p - w).len().min((p - s).len())).min(1.0)
      if under(wall, wall_surfs, p, need) || under(seat, seat_surfs, p, need) {
        return None
      }
    }
    Some(points)
  }
  let want = (asked + more.max(0.0)).min(0.45 * long)
  if (!low || more > 0.0) && clear(want) is Some(points) {
    return Ok((points, want - asked))
  }
  // The face as asked would cut into a part: a concave face dipping below the base
  // material, or any face across a round that bulges through it. The weld still builds: the face
  // stands as little prouder as stays clear. Only where the proudest face cuts in too is there no
  // bead.
  self.bulged = true
  if self.strips < 2 {
    // One strip is flat whatever is asked: the root is read again in more strips.
    return Err(FaceInStock)
  }
  let most = 0.45 * long
  guard clear(most) is Some(first) else { return Err(FaceInStock) }
  let mut best = first
  let mut cuts = want
  let mut stays = most
  for _ in 0..<24 {
    let mid = 0.5 * (cuts + stays)
    match clear(mid) {
      Some(points) => {
        best = points
        stays = mid
      }
      None => cuts = mid
    }
  }
  Ok((best, stays - asked))
}
