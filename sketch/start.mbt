// Where the iteration starts, moved off the places its slopes are blind at.
// Ported from `nudge_line_angles` and `lift_arc_centres` in
// `crates/sketch/src/solver.rs`.

///|
/// The unknowns' values where the sketch is now.
fn initial_x(sk : Sketch, lay : Layout) -> Array[Double] {
  let x = Array::make(lay.n, 0.0)
  for i, p in sk.points {
    let v = lay.var_of(i)
    if v >= 0 {
      x[v] = p.pos.x
      x[v + 1] = p.pos.y
    }
  }
  for i, c in sk.curves {
    let v = lay.radius_var(i)
    if v >= 0 && c.kind is (Circle(r~, ..) | Ellipse(r~, ..)) {
      x[v] = r
    }
  }
  x
}

///|
/// Turn a line that points straight away from the angle asked for a little
/// towards it.
fn State::nudge_line_angles(self : State) -> Unit {
  for constraint in self.sk.constraints {
    guard constraint is { driven: false, kind: LineAngle(l~, value~), .. } else {
      continue
    }
    guard self.sk.curves.get(l) is Some({ kind: Line(a~, b~), .. }) else {
      continue
    }
    let (pa, pb) = (self.p(a), self.p(b))
    let delta = wrap_angle((pb - pa).angle() - value)
    if delta.abs() < PI - 1.0e-5 || !@values.is_finite(delta) {
      continue
    }
    let turn = if delta < 0.0 { -0.01 } else { 0.01 }
    let d = @geom.from_angle((pb - pa).angle() - turn).scale(pa.dist(pb))
    if self.lay.var_of(b) >= 0 {
      self.set_point(self.lay.var_of(b), pa + d)
    } else {
      self.set_point(self.lay.var_of(a), pb - d)
    }
  }
}

///|
/// How near its chord, by its radius, an arc's centre lies on it.
const CHORD_TOL : Double = 1.0e-9

///|
/// How far off the chord the centre is lifted, by the radius.
const ARC_LIFT : Double = 1.0e-3

///|
/// The share of each lift that must leave every chord.
const LIFT_MIN : Double = 1.0e-2

///|
/// An arc with a radius dimension whose centre lies on its chord: a half
/// circle, where moving the centre off the chord changes the radius only to the
/// second order.
priv struct ChordArc {
  arc : Int32
  centre : Int32
  at : @values.Vec2
  radius : Double
  /// The unit direction off the chord, away from the arc.
  off : @values.Vec2
}

///|
fn ChordArc::wants_another_radius(self : ChordArc, sk : Sketch) -> Bool {
  sk.constraints.any(k => {
    let want = match k {
      { driven: false, kind: Radius(c~, value~), .. } if c == self.arc => value
      { driven: false, kind: Diameter(c~, value~), .. } if c == self.arc =>
        value / 2.0
      _ => return false
    }
    (want - self.radius).abs() > 1.0e-6 * fmax(self.radius, 1.0)
  })
}

///|
fn State::chord_arcs(self : State) -> Array[ChordArc] {
  let sized = []
  for k in self.sk.constraints {
    if k is { driven: false, kind: Radius(c~, ..) | Diameter(c~, ..), .. } {
      sized.push(c)
    }
  }
  sized.sort()
  sized.dedup()
  let out = []
  for arc in sized {
    guard self.sk.curves.get(arc) is Some({ kind: Arc(c~, a~, b~), .. }) else {
      continue
    }
    let (centre, radius) = self.round(arc)
    let (pa, pb) = (self.p(a), self.p(b))
    guard (pb - pa).normalized() is Some(chord) else { continue }
    let along = (centre - pa).dot(chord)
    if !(along > 0.0 && along < (pb - pa).len()) ||
      (centre - pa).cross(chord).abs() > radius * CHORD_TOL {
      continue
    }
    let from = (pa - centre).angle()
    let sweep = rem_euclid((pb - centre).angle() - from, @values.TAU)
    let middle = centre + @geom.from_angle(from + sweep / 2.0).scale(radius)
    let off = if chord.cross(middle - pa) >= 0.0 {
      -chord.perp()
    } else {
      chord.perp()
    }
    out.push({ arc, centre: c, at: centre, radius, off, })
  }
  out
}

///|
/// How far `d` leaves the chord it leaves least, as a share of that arc's lift.
fn leaves(arcs : Array[(@values.Vec2, Double)], d : @values.Vec2) -> Double {
  let mut least = @double.infinity
  for a in arcs {
    least = fmin(least, d.dot(a.0).abs() / fmax(a.1, @double.min_positive))
  }
  least
}

///|
/// The unit direction that leaves every chord best.
fn best_direction(arcs : Array[(@values.Vec2, Double)]) -> @values.Vec2 {
  let mut best = @values.vec2_zero
  let mut best_dist = -1.0
  fn consider(u : @values.Vec2) {
    if u.normalized() is Some(u) {
      let dist = leaves(arcs, u)
      if dist > best_dist {
        best = u
        best_dist = dist
      }
    }
  }

  for a in arcs {
    consider(a.0)
  }
  for i in 0..<arcs.length() {
    let a = arcs[i].0.over(arcs[i].1)
    for k in (i + 1)..<arcs.length() {
      let b = arcs[k].0.over(arcs[k].1)
      consider((a - b).perp())
      consider((a + b).perp())
    }
  }
  if best.dot(arcs[0].0) < 0.0 {
    -best
  } else {
    best
  }
}

///|
/// Where to lift a centre shared by these arcs, each its direction off the
/// chord and the size of its lift: off every one of their chords.
fn shared_lift(arcs : Array[(@values.Vec2, Double)]) -> @values.Vec2 {
  let mut sum = @values.vec2_zero
  for a in arcs {
    sum = sum + a.0.scale(a.1)
  }
  if arcs.length() == 1 || leaves(arcs, sum) >= LIFT_MIN {
    return sum
  }
  let mut best = @values.vec2_zero
  let mut best_dist = -1.0
  let mut most = 0.0
  for a in arcs {
    let d = a.0.scale(a.1)
    let dist = leaves(arcs, d)
    if dist > best_dist {
      best = d
      best_dist = dist
    }
    most = fmax(most, a.1)
  }
  if best_dist >= LIFT_MIN {
    best
  } else {
    best_direction(arcs).scale(most)
  }
}

///|
fn State::lift_arc_centres(self : State, arcs : Array[ChordArc]) -> Unit {
  let lifts : Map[Int32, (@values.Vec2, Array[(@values.Vec2, Double)])] = Map([])
  for a in arcs {
    let v = self.lay.var_of(a.centre)
    if v < 0 {
      continue
    }
    let lift = (a.off, a.radius * ARC_LIFT)
    match lifts.get(v) {
      Some((_, shared)) => shared.push(lift)
      None => lifts[v] = (a.at, [lift])
    }
  }
  for v, c in lifts {
    self.set_point(v, c.0 + shared_lift(c.1))
  }
}

///|
/// The pose with the centre of each half circle a radius dimension reads lifted
/// off its chord, where the dimension's slope shows; `None` when there is none.
fn State::lifted(self : State) -> State? {
  let arcs = self.chord_arcs()
  if arcs.is_empty() {
    return None
  }
  let there = self.at(self.x.copy())
  there.lift_arc_centres(arcs)
  Some(there)
}

///|
/// Lift the centres of the half circles whose dimension asks for another radius.
fn State::nudge_arc_centres(self : State) -> Unit {
  let arcs = self.chord_arcs().filter(a => a.wants_another_radius(self.sk))
  self.lift_arc_centres(arcs)
}
