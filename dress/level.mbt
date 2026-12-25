// New in this port, not ported: the ends of blends on a flat face with walls square to it. Seen
// square to that face a blend is its edge moved into the face, further the less deep it is, so
// that its end on a wall, or against another such blend, is where two lines or circles cross at
// each depth. The original's engine (solidcore-ops/src/blend.rs over solidcore-blend) traces
// these curves with its surface intersector; here they are fitted to their closed form.

///|
/// How many cubic pieces a fitted end curve has.
const LEVEL_PIECES : Int32 = 64

///|
/// An edge or a wall seen square to the flat face, as it moves into it.
priv enum Plan {
  /// Through `p` along the unit `d`, moving by `rate` (0 for a wall that stays).
  Along(p~ : @values.Vec3, d~ : @values.Vec3, rate~ : @values.Vec3)
  /// A circle that grows by `rate` (1, -1 or 0).
  Round(center~ : @values.Vec3, radius~ : Double, rate~ : Double)
}

///|
/// The end of a strip that isn't square: its side on the flat face (0 or 2), and where its end
/// is, on that face, at each distance from the edge.
priv struct Level {
  flat : Int32
  track : (Double) -> @values.Vec3 raise DressError
  /// Where the end is under the flat face too, so far down the strip's other face, less that way
  /// down; nothing where it is the same at every depth.
  under : ((Double, Double) -> @values.Vec3 raise DressError)?
  /// Whether the edge runs on smoothly into the wall it ends on, so that the place of the end
  /// moves as the square root of the distance.
  grazes : Bool
  /// Where the edge has moved so far on its flat face that it only just touches the wall, or nearly
  /// so: there the place of the end moves as the square root of what is left. How far off that it
  /// is, 0 where it touches (`closeness`).
  close : Double?
}

///|
/// How far across the strip from the flat face to the wall the end is at the part `x` of its edge,
/// so that all of it runs evenly.
fn part_across(close : Double?, x : Double) -> Double {
  match close {
    Some(k) => x * (x + 2.0 * k) / (1.0 + 2.0 * k)
    None => x
  }
}

///|
fn Level::part(self : Level, x : Double) -> Double {
  part_across(self.close, x)
}

///|
/// Where the end is so far into the flat face, and so far down the strip's other face, less that
/// way down.
fn Level::place(
  self : Level,
  t : Double,
  h : Double,
) -> @values.Vec3 raise DressError {
  match self.under {
    Some(under) => under(t, h)
    None => (self.track)(t)
  }
}

///|
/// How far off the place where they touch, in mm, an edge may end that runs on smoothly into a round
/// wall: a sketch solved to its tolerance has them so, as how near they come there hardly tells.
const TOUCH_OFF : Double = 1.0e-4

///|
/// How far from its end, `past` the place nearest to a round wall's axis, a line goes until it meets
/// that wall, where the square of half its way through it is `square` more than `past`'s.
fn from_touch(past : Double, square : Double, radius : Double) -> Double {
  let far = (past * past + square).sqrt()
  if past >= 0.0 {
    return far - past
  }
  // it ends before that place, as near to the wall: from there on, and soon where it should be
  let y = 1.0 - square.sqrt() / (0.05 * radius)
  let left = if y > 0.0 { y * y * y } else { 0.0 }
  far - past * (1.0 - 2.0 * left)
}

///|
/// Where an edge moving into the flat face comes to a wall that it runs on into smoothly at
/// `vertex`: it leaves the part there, further out the deeper it is. `out`: along the edge out of
/// its end. None where they aren't tangent. The original's app ends such a blend so.
fn Plan::grazing(
  self : Plan,
  wall : Plan,
  n : @values.Vec3,
  vertex : @values.Vec3,
  out : @values.Vec3,
) -> ((Double) -> @values.Vec3 raise DressError)? raise DressError {
  let not_out = "a blend that ends where its edge runs on smoothly"
  match (self, wall) {
    (Along(d~, rate~, ..), Round(center~, radius~, rate=0.0)) => {
      let side = if out.dot(d) > 0.0 { 1.0 } else { -1.0 }
      let r = vertex - center
      let past = r.dot(d) * side
      guard past > -TOUCH_OFF && past < fmax(1.0e-3 * radius, TOUCH_OFF) else {
        return None
      }
      let turn = -2.0 * (r - d.scale(r.dot(d))).dot(rate)
      let fall = rate.dot(rate)
      guard turn > 1.0e-3 * radius else { raise NotCovered(not_out) }
      Some(t => {
        // r^2 less the square of how far off the centre the moved edge passes
        let h = turn - fall * t
        guard t >= 0.0 && h > 1.0e-6 * radius else { raise too_large() }
        vertex + rate.scale(t) + d.scale(side * from_touch(past, t * h, radius))
      })
    }
    (Round(center~, radius~, rate~), Along(d~, rate=still, ..)) => {
      guard still.len() == 0.0 else { return None }
      let side = if out.dot(d) > 0.0 { 1.0 } else { -1.0 }
      guard (vertex - center).dot(d).abs() < 1.0e-6 * radius else {
        return None
      }
      guard rate > 0.0 else { raise NotCovered(not_out) }
      Some(t => {
        guard t >= 0.0 else { raise too_large() }
        vertex + d.scale(side * (t * rate * (2.0 * radius + rate * t)).sqrt())
      })
    }
    (Round(center~, radius~, rate~), Round(center=o, radius=q, rate=0.0)) => {
      let far = (o - center).len()
      guard far > 1.0e-6 * (radius + q) else { return None }
      let x = (o - center).scale(1.0 / far)
      let y = n.cross(x)
      guard (vertex - center).dot(y).abs() < 1.0e-6 * fmin(radius, q) else {
        return None
      }
      let side = if out.dot(y) > 0.0 { 1.0 } else { -1.0 }
      // of (q^2 - (far - r)^2) ((far + r)^2 - q^2) the factor that is 0 at first, over t
      let (first, other) = if (far - radius - q).abs() < 1.0e-6 * far {
        (
          t => rate * (2.0 * q - rate * t),
          t => (far + radius + rate * t + q) * (far + radius + rate * t - q),
        )
      } else if radius > q {
        (
          t => -rate * (2.0 * q + rate * t),
          t => (far + radius + rate * t + q) * (far + radius + rate * t - q),
        )
      } else {
        (
          t => rate * (2.0 * q + rate * t),
          t => (q - far + radius + rate * t) * (q + far - radius - rate * t),
        )
      }
      guard first(0.0) > 0.0 else { raise NotCovered(not_out) }
      Some(t => {
        let r = radius + rate * t
        let a = (far * far + r * r - q * q) / (2.0 * far)
        let h = first(t) * other(t) / (4.0 * far * far)
        guard t >= 0.0 && h > 1.0e-8 * radius else { raise too_large() }
        center + x.scale(a) + y.scale(side * (t * h).sqrt())
      })
    }
    _ => None
  }
}

///|
/// How far an edge, moved into the flat face by `t`, still reaches into the round wall `wall` or
/// round it.
fn Plan::overlap(self : Plan, wall : Plan, t : Double) -> Double? {
  guard wall is Round(center~, radius~, rate=0.0) else { return None }
  match self {
    Along(p~, d~, rate~) => {
      let r = p + rate.scale(t) - center
      Some(radius - (r - d.scale(r.dot(d))).len())
    }
    Round(center=o, radius=r, rate~) => {
      let far = (o - center).len()
      let r = r + rate * t
      Some(fmin(r + radius - far, far - (r - radius).abs()))
    }
  }
}

///|
/// `Level::close` of an edge that has moved by `t` at the most.
fn Plan::closeness(self : Plan, wall : Plan, t : Double) -> Double? {
  if self is Round(center~, radius~, rate~) && wall is Along(p~, d~, ..) {
    // (one that touches the flat wall in the end isn't built)
    let r = p - center
    let far = (r - d.scale(r.dot(d))).len()
    return if radius + rate * t - far > 1.0e-10 * radius {
      closeness_of(radius - far, radius + rate * t - far)
    } else {
      None
    }
  }
  guard wall is Round(radius~, ..) &&
    self.overlap(wall, 0.0) is Some(first) &&
    self.overlap(wall, t) is Some(last) else {
    return None
  }
  if last.abs() <= 1.0e-10 * radius {
    return Some(0.0)
  }
  closeness_of(first, last)
}

///|
fn closeness_of(first : Double, last : Double) -> Double? {
  let share = last / first
  guard share > 0.0 && share < 0.05 else { return None }
  // the square of the place goes as share + 1.5 x, and that is to be a square
  let a = (share + 1.5).sqrt() - share.sqrt()
  Some(share.sqrt() / a)
}

///|
/// Where two plans cross as they move, from `vertex` on. `n`: the flat face's normal. `closes`:
/// they only touch at last.
fn Plan::crossing(
  self : Plan,
  other : Plan,
  n : @values.Vec3,
  vertex : @values.Vec3,
  closes~ : Bool = false,
) -> ((Double) -> @values.Vec3 raise DressError) raise DressError {
  let grazing = "blends whose edges only touch where they end"
  match (self, other) {
    (Along(p~, d~, rate~), Along(p=q, d=e, rate=other_rate)) => {
      let m = n.cross(e)
      let c = d.dot(m)
      guard c.abs() > 1.0e-3 else { raise NotCovered(grazing) }
      t => {
        let a = p + rate.scale(t)
        let b = q + other_rate.scale(t)
        a + d.scale((b - a).dot(m) / c)
      }
    }
    (Along(p~, d~, rate~), Round(center~, radius~, rate=grow)) => {
      let root = (t : Double) => {
        let a = p + rate.scale(t)
        let foot = a + d.scale((center - a).dot(d))
        let r = radius + grow * t
        (foot, r * r - (foot - center).dot(foot - center))
      }
      let (foot, h) = root(0.0)
      guard h > 1.0e-6 * radius * radius else { raise NotCovered(grazing) }
      let side = if (vertex - foot).dot(d) > 0.0 { 1.0 } else { -1.0 }
      t => {
        let (foot, h) = root(t)
        guard h > (if closes { -1.0e-9 } else { 1.0e-8 }) * radius * radius else {
          raise too_large()
        }
        foot + d.scale(side * fmax(h, 0.0).sqrt())
      }
    }
    (Round(..), Along(..)) => other.crossing(self, n, vertex, closes~)
    (Round(center~, radius~, rate~), Round(center=o, radius=q, rate=other_rate)) => {
      let far = (o - center).len()
      guard far > 1.0e-6 * (radius + q) else { raise NotCovered(grazing) }
      let x = (o - center).scale(1.0 / far)
      let y = n.cross(x)
      let root = (t : Double) => {
        let r = radius + rate * t
        let s = q + other_rate * t
        let a = (far * far + r * r - s * s) / (2.0 * far)
        (a, r * r - a * a)
      }
      let (_, h) = root(0.0)
      guard h > 1.0e-6 * radius * radius else { raise NotCovered(grazing) }
      let side = if (vertex - center).dot(y) > 0.0 { 1.0 } else { -1.0 }
      t => {
        let (a, h) = root(t)
        guard h > (if closes { -1.0e-9 } else { 1.0e-8 }) * radius * radius else {
          raise too_large()
        }
        center + x.scale(a) + y.scale(side * fmax(h, 0.0).sqrt())
      }
    }
  }
}

///|
/// The strip's edge as it moves into the flat face on `side`; refused unless the strip's other
/// face is square to it.
fn Strip::plan(self : Strip, side : Int32) -> Plan raise DressError {
  let (n, into, _) = self.side_values(side)
  let (wall, down, _) = self.side_values(2 - side)
  guard n.dot(wall).abs() < 1.0e-9 && into.dot(down).abs() < 1.0e-9 else {
    raise NotCovered("a blend beside a curved face")
  }
  match self.arc {
    None => Along(p=self.start, d=self.d, rate=into)
    Some(arc) => {
      guard arc.flat == side && !self.has_pole() else {
        raise NotCovered(
          "a sharp end of a blend as large as the arc it follows",
        )
      }
      Round(
        center=arc.center,
        radius=arc.radius,
        rate=if arc.flat_radius > arc.radius { 1.0 } else { -1.0 },
      )
    }
  }
}

///|
/// A wall square to the flat face with normal `n`, as it stands.
fn Draft::wall_plan(
  self : Draft,
  face : Int32,
  n : @values.Vec3,
  vertex : @values.Vec3,
) -> Plan raise DressError {
  match at(self.faces, face).surface {
    Plane(u_axis~, v_axis~, ..) => {
      let m = u_axis.cross(v_axis)
      guard m.dot(n).abs() < 1.0e-9 else {
        raise NotCovered("a blend along an arc that ends at a slanted face")
      }
      Along(p=vertex, d=unit_of(n.cross(m)), rate=v3(0.0, 0.0, 0.0))
    }
    Cylinder(frame~, radius~) => {
      let axis = frame.x_axis.cross(frame.y_axis)
      guard axis.cross(n).len() < 1.0e-9 else {
        raise NotCovered("a blend beside a curved face")
      }
      let off = vertex - frame.origin
      let center = frame.origin + axis.scale(off.dot(axis))
      Round(center~, radius~, rate=0.0)
    }
    _ => raise NotCovered("a blend beside a curved face")
  }
}

///|
/// The place on the strip's section at the part `x` of the way from the flat face to the wall:
/// how far into the flat face, and how far down the wall.
fn Strip::section_place(
  self : Strip,
  flat : Int32,
  x : Double,
  grazes~ : Bool = false,
) -> (Double, Double) {
  let (_, _, wide) = self.side_values(flat)
  let (_, _, deep) = self.side_values(2 - flat)
  if self.smooth is Some(smooth) {
    let (a, b) = smooth.parts(x)
    return (wide * a, deep * b)
  }
  match self.cut {
    Flat(_, _) => {
      // where it grazes a wall, so that the square root of the first runs evenly, as a round's
      let left = if grazes { (1.0 - x) * (1.0 - x) } else { 1.0 - x }
      (wide * left, deep * (if grazes { x * (2.0 - x) } else { x }))
    }
    Round(_) => {
      let a = (1.0 - x) * (1.0 - x)
      let c = x * x
      let w = a + 2.0 * self.weight * x * (1.0 - x) + c
      (wide * a / w, deep * c / w)
    }
  }
}

///|
/// The end's place in space at the part `x` from the flat face to the wall.
fn Strip::level_place(
  self : Strip,
  level : Level,
  x : Double,
) -> @values.Vec3 raise DressError {
  let (t, h) = self.section_place(level.flat, x, grazes=level.grazes)
  let (_, down, _) = self.side_values(2 - level.flat)
  level.place(t, h) + down.scale(h)
}

///|
/// A cubic through `f` over [0, 1] with `f`'s slopes; `breaks`: where inside (0, 1), in order,
/// `f` isn't smooth; `short`: these may be near each other.
fn fitted(
  f : (Double) -> @values.Vec3 raise DressError,
  breaks~ : Array[Double] = [],
  pieces~ : Int32 = LEVEL_PIECES,
  short~ : Bool = false,
) -> (Array[Double], Array[@values.Vec3]) raise DressError {
  let knots = [0.0, 0.0, 0.0, 0.0]
  let points : Array[@values.Vec3] = [f(0.0)]
  let ends = [0.0, ..breaks, 1.0]
  for k in 1..<ends.length() {
    let lo = at(ends, k - 1)
    let hi = at(ends, k)
    guard hi - lo > (if short { 1.0e-4 } else { 0.01 }) else {
      raise NotCovered("an arc in pieces too short to fit")
    }
    // (closer together in a short piece)
    let e = if hi - lo > 0.01 { 1.0e-3 } else { 0.1 * (hi - lo) }
    // the slope at `t` from places between `lo` and `hi` alone
    let slope = (t : Double) => {
      if t - 2.0 * e >= lo && t + 2.0 * e <= hi {
        ((f(t + e) - f(t - e)).scale(8.0) - (f(t + 2.0 * e) - f(t - 2.0 * e))).scale(
          1.0 / (12.0 * e),
        )
      } else {
        let e = if t + 4.0 * e <= hi { e } else { -e }
        (f(t).scale(-25.0) +
        f(t + e).scale(48.0) -
        f(t + 2.0 * e).scale(36.0) +
        f(t + 3.0 * e).scale(16.0) -
        f(t + 4.0 * e).scale(3.0)).scale(1.0 / (12.0 * e))
      }
    }
    let n = (pieces.to_double() * (hi - lo)).ceil().to_int()
    let step = (hi - lo) / n.to_double()
    for i in 0..<n {
      let a = if i == 0 { lo } else { lo + i.to_double() * step }
      let b = if i + 1 == n { hi } else { lo + (i + 1).to_double() * step }
      points.push(f(a) + slope(a).scale(step / 3.0))
      points.push(f(b) - slope(b).scale(step / 3.0))
      if b == 1.0 {
        points.push(f(b))
        for _ in 0..<4 {
          knots.push(b)
        }
      } else {
        // three times over at a break, where the slopes differ
        if i + 1 == n {
          points.push(f(b))
          knots.push(b)
        }
        knots.push(b)
        knots.push(b)
      }
    }
  }
  (knots, points)
}

///|
/// A smooth round's section takes more pieces to fit, and so does an arc that becomes much smaller
/// on its flat face, where it meets the wall ever more aslant.
fn Strip::level_pieces(self : Strip) -> Int32 {
  if self.smooth is Some(_) {
    4 * LEVEL_PIECES
  } else if self.arc is Some(arc) && arc.radius > 5.0 * arc.flat_radius {
    2 * LEVEL_PIECES
  } else {
    LEVEL_PIECES
  }
}

///|
/// The edge across a strip's end that isn't square, from side 0 to side 1 if `outward`.
fn Strip::level_edge(
  self : Strip,
  level : Level,
  outward : Bool,
  ends : (Int32, Int32),
  tolerance : Double,
) -> DEdge raise DressError {
  let from_flat = outward == (level.flat == 0)
  let (knots, points) = fitted(
    w => {
      self.level_place(level, level.part(if from_flat { w } else { 1.0 - w }))
    },
    pieces=self.level_pieces(),
  )
  {
    curve: Spline(knots~, points~),
    nurbs: None,
    interval: (0.0, 1.0),
    ends,
    tolerance,
  }
}

///|
/// The same edge in the strip's own parameters: u across it, v by `along` of a place on the
/// flat face.
fn Strip::level_pcurve(
  self : Strip,
  level : Level,
  outward : Bool,
  along : (@values.Vec3) -> Double raise DressError,
) -> @brep.Curve2 raise DressError {
  let (knots, points) = fitted(
    w => {
      let u = if outward { w } else { 1.0 - w }
      let x = level.part(if level.flat == 0 { u } else { 1.0 - u })
      let u = if level.flat == 0 { x } else { 1.0 - x }
      let (t, h) = self.section_place(level.flat, x, grazes=level.grazes)
      let u = if level.grazes && self.cut is Flat(_, _) {
        let x = x * (2.0 - x)
        if level.flat == 0 {
          x
        } else {
          1.0 - x
        }
      } else {
        u
      }
      v3(u, along(level.place(t, h)), 0.0)
    },
    pieces=self.level_pieces(),
  )
  Spline(knots~, points=points.map(p => v2(p.x, p.y)))
}

///|
/// The angle of a place round the arc from the strip's start: that nearest to the middle of the
/// arc.
fn Arc::angle_of(
  self : Arc,
  start : @values.Vec3,
  p : @values.Vec3,
) -> Double raise DressError {
  let x = unit_of(start - self.center)
  let y = self.axis.cross(x)
  let r = p - self.center
  let half = 0.5 * self.angle
  let a = @det.atan2(r.dot(y), r.dot(x)) - half
  let a = if a > PI { a - 2.0 * PI } else if a < -PI { a + 2.0 * PI } else { a }
  a + half
}

///|
/// The surface net of an arc piece whose ends aren't square: the edge's circle from the angle
/// `low` to `high`, in `pieces` equal pieces.
priv struct Wide {
  low : Double
  high : Double
  pieces : Int32
  knots : Array[Double]
  net : Array[@geom.HPoint]
}

///|
/// The net's parameter at an angle.
fn Wide::parameter(self : Wide, angle : Double) -> Double {
  let n = self.pieces.to_double()
  let step = (self.high - self.low) / n
  let mut i : Int32 = 0
  while i + 1 < self.pieces && angle > self.low + step * (i + 1).to_double() {
    i += 1
  }
  let middle = self.low + step * (i.to_double() + 0.5)
  let tan = (a : Double) => @det.sin(a) / @det.cos(a)
  let part = 0.5 * (1.0 + tan(0.5 * (angle - middle)) / tan(0.25 * step))
  (i.to_double() + part) / n
}

///|
/// The angles inside the net where its pieces meet.
fn Wide::joints(self : Wide) -> Array[Double] {
  let step = (self.high - self.low) / self.pieces.to_double()
  Array::makei(self.pieces - 1, i => self.low + step * (i + 1).to_double())
}

///|
/// The strip along an arc with the net its ends need, where one of them isn't square.
fn Strip::widened(self : Strip) -> Strip raise DressError {
  guard self.arc is Some(arc) && self.ends.iter().any(e => e.level is Some(_)) else {
    return self
  }
  let mut low = 0.0
  let mut high = arc.angle
  let wide = arc.radius + (arc.flat_radius - arc.radius).abs()
  for k, e in self.ends {
    if e.level is Some(level) {
      let mut last = 0.0
      for i in 0..<=32 {
        let (t, _) = self.section_place(
          level.flat,
          i.to_double() / 32.0,
          grazes=level.grazes,
        )
        let a = arc.angle_of(self.start, (level.track)(t))
        low = fmin(low, a)
        high = fmax(high, a)
        if i == 32 {
          last = a
        }
      }
      let corner = if k == 0 { 0.0 } else { arc.angle }
      guard (last - corner).abs() * wide < 1.0e-6 else {
        raise Broken("an end that misses its corner")
      }
    }
  }
  guard high - low < 2.0 * PI - 1.0e-3 else { raise too_large() }
  let x = unit_of(self.start - arc.center)
  let y = arc.axis.cross(x)
  let to = (a : Double) => x.scale(@det.cos(a)) + y.scale(@det.sin(a))
  let from = to(low)
  let half = 0.5 * (high - low)
  // in one piece where that isn't too flat a weight, so that nothing breaks inside
  let one_piece = half < 1.3
  let (knots, net) = if one_piece {
    let c = @det.cos(half)
    (
      [0.0, 0.0, 0.0, 1.0, 1.0, 1.0],
      [
        weighted(arc.center + from.scale(arc.radius), 1.0),
        weighted(arc.center + to(low + half).scale(arc.radius / c), c),
        weighted(arc.center + to(high).scale(arc.radius), 1.0),
      ],
    )
  } else {
    arc_net(arc.center, from, arc.axis.cross(from), arc.radius, high - low)
  }
  let pieces = (net.length() - 1) / 2
  let mut wide : Wide = { low, high, pieces, knots, net, }
  let runs : Array[(Double, Double)] = []
  for e in self.ends {
    if e.level is Some(level) {
      let (_, _, back) = self.side_values(level.flat)
      runs.push(
        (
          arc.angle_of(self.start, (level.track)(0.0)),
          arc.angle_of(self.start, (level.track)(back)),
        ),
      )
    }
  }
  // no end may run over a joint: in more pieces, shorter ones, they are elsewhere
  while wide
        .joints()
        .iter()
        .any(j => runs.iter().any(r => (r.0 < j) != (r.1 < j))) {
    guard !one_piece && wide.pieces < 8 else {
      raise NotCovered("an end that runs over a joint of its arc")
    }
    let (knots, net) = arc_net(
      arc.center,
      from,
      arc.axis.cross(from),
      arc.radius,
      high - low,
      least=wide.pieces + 1,
    )
    wide = { ..wide, pieces: (net.length() - 1) / 2, knots, net, }
  }
  { ..self, arc: Some({ ..arc, wide: Some(wide), }), }
}

///|
/// The angles between which the arc piece runs at the distance `t` into its flat face.
fn Strip::angles_at(
  self : Strip,
  arc : Arc,
  t : Double,
) -> (Double, Double) raise DressError {
  let one = (k : Int32, square : Double) => {
    match at(self.ends, k).level {
      Some(level) => arc.angle_of(self.start, (level.track)(t))
      None => square
    }
  }
  (one(0, 0.0), one(1, arc.angle))
}

///|
/// The volume between an edge and its blend where an end isn't square: at each distance into
/// the flat face, the moved edge's length times the depth there.
fn Strip::level_volume(self : Strip, flat : Int32) -> Double raise DressError {
  let mut sum = 0.0
  let length_at = (t : Double, h : Double) => {
    match self.arc {
      Some(arc) => {
        let (a, b) = self.angles_at(arc, t)
        let grow = if arc.flat_radius > arc.radius { t } else { -t }
        (arc.radius + grow) * (b - a)
      }
      None => {
        let (_, into, _) = self.side_values(flat)
        let (_, down, _) = self.side_values(2 - flat)
        // a flat end's plane is met half way down on average
        let p = self.start + into.scale(t) + down.scale(0.5 * h)
        let s = (e : StripEnd) => {
          match e.level {
            Some({ under: Some(under), .. }) => {
              let mut mean = 0.0
              gauss(0.0, 1.0, (x, w) => {
                mean += w * (under(t, x * h) - self.start).dot(self.d)
              })
              mean
            }
            Some(level) => ((level.track)(t) - self.start).dot(self.d)
            None => (e.point - p).dot(e.normal) / e.normal.dot(self.d)
          }
        }
        s(at(self.ends, 1)) - s(at(self.ends, 0))
      }
    }
  }
  let grazes = self.ends.iter().any(e => e.level is Some({ grazes: true, .. }))
  let mut close : Double? = None
  for e in self.ends {
    if e.level is Some({ close: Some(k), .. }) {
      close = Some(fmin(k, close.unwrap_or(k)))
    }
  }
  let part = (x : Double) => part_across(close, x)
  let e = 1.0e-3
  for i in 0..<8 {
    let a = i.to_double() / 8.0
    gauss(a, a + 0.125, (x, w) => {
      let (t, h) = self.section_place(flat, part(x), grazes~)
      let inset = (x : Double) => self.section_place(flat, part(x), grazes~).0
      let slope = (
          8.0 * (inset(x - e) - inset(x + e)) -
          (inset(x - 2.0 * e) - inset(x + 2.0 * e))
        ) /
        (12.0 * e)
      sum += w * h * slope * length_at(t, h)
    })
  }
  // (the faces may lean on each other)
  let (_, into, _) = self.side_values(flat)
  let (_, down, _) = self.side_values(2 - flat)
  sum * into.cross(down).len()
}

///|
/// A spline curve over a part of its interval alone, by inserting that part's ends as knots.
fn clipped(
  curve : @brep.Curve,
  t0 : Double,
  t1 : Double,
) -> @brep.Curve raise DressError {
  match curve {
    RationalSpline(knots~, homogeneous~) => {
      let (knots, net) = clipped_net(knots, homogeneous, t0, t1)
      RationalSpline(knots~, homogeneous=net)
    }
    Spline(knots~, points~) => {
      let (knots, net) = clipped_net(
        knots,
        points.map(p => weighted(p, 1.0)),
        t0,
        t1,
      )
      Spline(knots~, points=net.map(h => v3(h.x, h.y, h.z)))
    }
    _ => raise NotCovered("a blend that cuts a curved edge back")
  }
}

///|
fn clipped_net(
  knots : Array[Double],
  net : Array[@geom.HPoint],
  t0 : Double,
  t1 : Double,
) -> (Array[Double], Array[@geom.HPoint]) raise DressError {
  let degree = knots.length() - net.length() - 1
  // (an end that is off by the last digits is the end)
  let snapped = (t : Double, k : Double) => {
    if (t - k).abs() <= 1.0e-12 * (1.0 + k.abs()) {
      k
    } else {
      t
    }
  }
  let t0 = snapped(t0, at(knots, 0))
  let t1 = snapped(t1, at(knots, knots.length() - 1))
  guard degree >= 1 &&
    degree <= 25 &&
    at(knots, 0) <= t0 &&
    t0 < t1 &&
    t1 <= at(knots, knots.length() - 1) else {
    raise NotCovered("a trimmed edge of an odd kind")
  }
  let mut knots = knots
  let mut net = net
  for t in [t0, t1] {
    let known = knots.iter().filter(k => k == t).count()
    for _ in known..<degree {
      // Boehm's insertion of `t`
      let mut span = degree
      while span + 1 < net.length() && at(knots, span + 1) <= t {
        span += 1
      }
      let made : Array[@geom.HPoint] = []
      for i in 0..<=net.length() {
        if i <= span - degree {
          made.push(at(net, i))
        } else if i > span {
          made.push(at(net, i - 1))
        } else {
          let lo = at(knots, i)
          let hi = at(knots, i + degree)
          guard hi > lo else { raise Broken("a knot of no width") }
          let s = (t - lo) / (hi - lo)
          let a = at(net, i - 1)
          let b = at(net, i)
          let mixed = (x : Double, y : Double) => x + (y - x) * s
          let h : @geom.HPoint = {
            x: mixed(a.x, b.x),
            y: mixed(a.y, b.y),
            z: mixed(a.z, b.z),
            w: mixed(a.w, b.w),
          }
          made.push(h)
        }
      }
      knots = [..knots[:span + 1].to_owned(), t, ..knots[span + 1:].to_owned()]
      net = made
    }
  }
  // the points between: from the one at t0 to the one at t1
  let first_point = knots.iter().filter(k => k <= t0).count() - degree - 1
  let last_point = knots.iter().filter(k => k < t1).count() - 1
  let inner = knots.filter(k => k > t0 && k < t1)
  let out = [
    ..Array::make(degree + 1, t0),
    ..inner,
    ..Array::make(degree + 1, t1),
  ]
  let points : Array[@geom.HPoint] = []
  for i in first_point..<=last_point {
    points.push(at(net, i))
  }
  guard points.length() == out.length() - degree - 1 else {
    raise Broken("a trimmed curve of \{points.length()} points")
  }
  (out, points)
}

///|
/// A spline carried on past the end of its interval to `t1`, its last piece's own polynomial.
fn carried_on(
  knots : Array[Double],
  net : Array[@geom.HPoint],
  t1 : Double,
) -> (Array[Double], Array[@geom.HPoint]) raise DressError {
  let degree = knots.length() - net.length() - 1
  let lo = at(knots, 0)
  let hi = at(knots, knots.length() - 1)
  guard degree >= 1 && t1 > hi else { return (knots, net) }
  let mut a = lo
  for k in knots {
    if k < hi {
      a = k
    }
  }
  let (_, last) = clipped_net(knots, net, a, hi)
  let s = (t1 - a) / (hi - a)
  // de Casteljau at `s` past the piece: its first column is the longer piece
  let made : Array[@geom.HPoint] = []
  let mut row = last
  while row.get(0) is Some(p) {
    guard p.w > 1.0e-3 else { raise NotCovered("an arc carried on too far") }
    made.push(p)
    let next : Array[@geom.HPoint] = []
    for i in 1..<row.length() {
      let p = at(row, i - 1)
      let q = at(row, i)
      let mixed = (x : Double, y : Double) => x + (y - x) * s
      let h : @geom.HPoint = {
        x: mixed(p.x, q.x),
        y: mixed(p.y, q.y),
        z: mixed(p.z, q.z),
        w: mixed(p.w, q.w),
      }
      next.push(h)
    }
    row = next
  }
  if a == lo {
    return (
      [..Array::make(degree + 1, lo), ..Array::make(degree + 1, t1)],
      made,
    )
  }
  let (first_knots, first) = clipped_net(knots, net, lo, a)
  let out = first_knots.copy()
  ignore(out.pop())
  for _ in 0..<=degree {
    out.push(t1)
  }
  let points = first.copy()
  for i in 1..<made.length() {
    points.push(at(made, i))
  }
  (out, points)
}

///|
/// A spline over an interval that may reach past either of its ends.
fn over(
  knots : Array[Double],
  net : Array[@geom.HPoint],
  t0 : Double,
  t1 : Double,
) -> (Array[Double], Array[@geom.HPoint]) raise DressError {
  let (knots, net) = carried_on(knots, net, t1)
  if t0 >= at(knots, 0) {
    return clipped_net(knots, net, t0, t1)
  }
  let back = (knots : Array[Double]) => knots.rev().map(k => -k)
  let (k, n) = carried_on(back(knots), net.rev(), -t0)
  clipped_net(back(k), n.rev(), t0, t1)
}

///|
/// The parameter of the place `p` on an edge or on its curve carried on past one of its ends,
/// and that curve.
fn DEdge::parameter_of(
  self : DEdge,
  p : @values.Vec3,
) -> (Double, @brep.Curve) raise DressError {
  let whole = self.nurbs.unwrap_or(self.curve)
  let (t0, t1) = self.interval
  let nearest = (curve : @brep.Curve, t0 : Double, t1 : Double) => {
    let mut best = @double.infinity
    let mut t = t0
    for k in 0..<=64 {
      let s = t0 + (t1 - t0) * k.to_double() / 64.0
      let far = (curve_at(curve, s).0 - p).len()
      if far < best {
        best = far
        t = s
      }
    }
    for _ in 0..<20 {
      let (q, d) = curve_at(curve, t)
      guard d.dot(d) > 0.0 else { break }
      t = fmin(fmax(t + (p - q).dot(d) / d.dot(d), t0), t1)
    }
    (t, (curve_at(curve, t).0 - p).len())
  }
  let (t, far) = nearest(whole, t0, t1)
  if far < 1.0e-6 {
    return (t, whole)
  }
  let ends = if t - t0 < t1 - t { (true, t0) } else { (false, t1) }
  for part in [0.1, 0.4] {
    let more = part * (t1 - t0)
    let (a, b) = if ends.0 { (t0 - more, t1) } else { (t0, t1 + more) }
    let longer : @brep.Curve = match whole {
      RationalSpline(knots~, homogeneous~) => {
        let (knots, net) = over(knots, homogeneous, a, b)
        RationalSpline(knots~, homogeneous=net)
      }
      _ => raise too_large()
    }
    let (t, far) = nearest(longer, a, b)
    if far < 1.0e-6 {
      return (t, longer)
    }
  }
  raise too_large()
}

///|
/// The face with its domain, and where it has to its spline form, carried on to hold its loops.
fn DFace::reaching(self : DFace) -> DFace raise DressError {
  if self.loops.is_empty() {
    return self
  }
  let ((a0, a1), (b0, b1)) = around(self.loops)
  let ((u0, u1), (v0, v1)) = self.domain
  if u0 - 1.0e-12 <= a0 &&
    a1 <= u1 + 1.0e-12 &&
    v0 - 1.0e-12 <= b0 &&
    b1 <= v1 + 1.0e-12 {
    return self
  }
  self.over_domain((fmin(u0, a0), fmax(u1, a1)), (fmin(v0, b0), fmax(v1, b1)))
}

///|
/// The face over another domain, its spline form carried on where that ends sooner.
fn DFace::over_domain(
  self : DFace,
  u : (Double, Double),
  v : (Double, Double),
) -> DFace raise DressError {
  let nurbs = match self.nurbs {
    None => None
    Some(RationalSpline(u_knots~, v_knots~, homogeneous~)) => {
      let past = (knots : Array[Double], r : (Double, Double)) => {
        r.0 < at(knots, 0) || r.1 > at(knots, knots.length() - 1)
      }
      let mut u_knots = u_knots
      let mut v_knots = v_knots
      let mut net = homogeneous
      if past(v_knots, v) {
        let mut made = v_knots
        let rows : Array[Array[@geom.HPoint]] = []
        for row in net {
          let (k, n) = over(v_knots, row, v.0, v.1)
          made = k
          rows.push(n)
        }
        v_knots = made
        net = rows
      }
      if past(u_knots, u) {
        let mut made = u_knots
        let columns : Array[Array[@geom.HPoint]] = []
        for j in 0..<at(net, 0).length() {
          let column : Array[@geom.HPoint] = []
          for row in net {
            column.push(at(row, j))
          }
          let (k, n) = over(u_knots, column, u.0, u.1)
          made = k
          columns.push(n)
        }
        u_knots = made
        let rows : Array[Array[@geom.HPoint]] = []
        for i in 0..<at(columns, 0).length() {
          let row : Array[@geom.HPoint] = []
          for c in columns {
            row.push(at(c, i))
          }
          rows.push(row)
        }
        net = rows
      }
      Some(@brep.Surface::RationalSpline(u_knots~, v_knots~, homogeneous=net))
    }
    _ => raise NotCovered("a curved face that has to grow")
  }
  { ..self, nurbs, domain: (u, v), }
}

///|
/// Where, inside [0, 1], a curve in the face's parameters crosses one of its form's knots, as the
/// quarters of a cylinder's circle are, but for the places near those `known`.
fn DFace::knots_met(
  self : DFace,
  place : (Double) -> @values.Vec2 raise DressError,
  known : Array[Double],
) -> Array[Double] raise DressError {
  guard self.nurbs is Some(RationalSpline(u_knots~, v_knots~, ..)) else {
    return []
  }
  let steps = 32
  let on = Array::makei(steps + 1, i => place(i.to_double() / steps.to_double()))
  let out : Array[Double] = []
  for axis in 0..<2 {
    let read = (p : @values.Vec2) => if axis == 0 { p.x } else { p.y }
    for k in distinct(if axis == 0 { u_knots } else { v_knots }) {
      for i in 0..<steps {
        let below = read(at(on, i)) < k
        if below == (read(at(on, i + 1)) < k) {
          continue
        }
        let mut lo = i.to_double() / steps.to_double()
        let mut hi = (i + 1).to_double() / steps.to_double()
        for _ in 0..<40 {
          let m = 0.5 * (lo + hi)
          if (read(place(m)) < k) == below {
            lo = m
          } else {
            hi = m
          }
        }
        let t = 0.5 * (lo + hi)
        if t > 1.0e-4 &&
          t < 1.0 - 1.0e-4 &&
          known.iter().all(x => (x - t).abs() > 1.0e-4) &&
          out.iter().all(x => (x - t).abs() > 1.0e-4) {
          out.push(t)
        }
      }
    }
  }
  out
}

///|
/// An edge in a face's parameters: exact on a flat face, fitted on a curved one.
fn DFace::laid(
  self : DFace,
  edge : DEdge,
  breaks~ : Array[Double] = [],
) -> @brep.Curve2 raise DressError {
  if self.surface is Plane(..) {
    return plane_pcurve(self.surface, edge)
  }
  guard edge.interval == (0.0, 1.0) else {
    raise NotCovered("an edge laid on a curved face")
  }
  let curve = edge.nurbs.unwrap_or(edge.curve)
  // the wall may have to grow to the edge, on one of its sides
  let holds = (face : DFace) => {
    [0.0, 0.25, 0.5, 0.75, 1.0]
    .iter()
    .all(t => {
      let p = curve_at(curve, t).0 catch { _ => return false }
      let (_, far) = face.foot(p) catch { _ => return false }
      far < 1.0e-6
    })
  }
  let mut face = self
  if !holds(self) {
    let ((u0, u1), (v0, v1)) = self.domain
    for k in 0..<8 {
      let part = if k < 4 { 0.1 } else { 0.4 }
      let more = part * (u1 - u0)
      let up = part * (v1 - v0)
      let grown = match k % 4 {
        0 => self.over_domain((u0 - more, u1), (v0, v1))
        1 => self.over_domain((u0, u1 + more), (v0, v1))
        2 => self.over_domain((u0, u1), (v0 - up, v1))
        _ => self.over_domain((u0, u1), (v0, v1 + up))
      }
      if holds(grown) {
        face = grown
        break
      }
    }
  }
  let surface = face.nurbs.unwrap_or(face.surface)
  let place = (t : Double) => {
    let (p, d) = curve_at(curve, t)
    let (uv, far) = face.foot(p)
    guard far < 1.0e-6 else {
      raise Broken("an edge \{decimals(far, 9)} mm off the face it ends on")
    }
    let (_, su, sv) = surface_at(surface, uv.x, uv.y)
    let (a, b, c) = (su.dot(su), su.dot(sv), sv.dot(sv))
    let det = a * c - b * b
    guard det > 0.0 else { raise NotCovered("an edge laid over a pole") }
    let (x, y) = (su.dot(d), sv.dot(d))
    (uv, v2((c * x - b * y) / det, (a * y - b * x) / det))
  }
  if edge.curve is Line(..) && edge.nurbs is None {
    // a ruling of the wall
    let (a, m, b) = (place(0.0).0, place(0.5).0, place(1.0).0)
    if v2(m.x - 0.5 * (a.x + b.x), m.y - 0.5 * (a.y + b.y)) is { x, y, } &&
      x.abs() + y.abs() <
      1.0e-9 * (1.0 + a.x.abs() + a.y.abs() + b.x.abs() + b.y.abs()) {
      return straight2((0.0, 1.0), a, b)
    }
  }
  let knots = [0.0, 0.0, 0.0, 0.0]
  let points : Array[@values.Vec2] = []
  let shift = (p : @values.Vec2, d : @values.Vec2, k : Double) => {
    v2(p.x + d.x * k, p.y + d.y * k)
  }
  let breaks = [..breaks, ..face.knots_met(t => place(t).0, breaks)]
  // even pieces, parted where the edge or the wall bends anew
  let stops : Array[Double] = []
  for i in 1..<LEVEL_PIECES {
    let t = i.to_double() / LEVEL_PIECES.to_double()
    if breaks.iter().all(x => (x - t).abs() > 1.0e-4) {
      stops.push(t)
    }
  }
  for x in breaks {
    if x > 1.0e-4 && x < 1.0 - 1.0e-4 {
      stops.push(x)
    }
  }
  stops.sort()
  stops.push(1.0)
  let mut from = 0.0
  let mut last = place(0.0)
  points.push(last.0)
  for b in stops {
    let next = place(b)
    points.push(shift(last.0, last.1, (b - from) / 3.0))
    points.push(shift(next.0, next.1, -(b - from) / 3.0))
    if b == 1.0 {
      points.push(next.0)
      for _ in 0..<4 {
        knots.push(1.0)
      }
    } else {
      knots.push(b)
      knots.push(b)
    }
    from = b
    last = next
  }
  Spline(knots~, points~)
}
