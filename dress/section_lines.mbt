// Ported from solidcore-blend/src/blend/chamfer_section.rs of SolidCraft (`Support`, `cuts`,
// `blocked_by` for two distances): a chamfer whose straight line would run through the face it
// ends on, one that bends away from the other face. The original finds that when nothing of its
// size can be traced; here it is asked before.

///|
/// One face in the section across the edge, the edge at the origin: `t` into the face, `m` towards
/// the other face, `kappa` how far the face bends towards `m`.
priv struct Support {
  t : @values.Vec2
  m : @values.Vec2
  kappa : Double
}

///|
/// The bend below which a face counts as straight.
const STRAIGHT_BEND : Double = 1.0e-12

///|
/// The place at the arc length `s` from the edge.
fn Support::point(self : Support, s : Double) -> @values.Vec2 {
  let k = self.kappa
  let (along, towards) = if k.abs() < STRAIGHT_BEND {
    (s, 0.5 * k * s * s)
  } else {
    let half = @det.sin(0.5 * k * s)
    (@det.sin(k * s) / k, 2.0 * half * half / k)
  }
  v2(
    self.t.x * along + self.m.x * towards,
    self.t.y * along + self.m.y * towards,
  )
}

///|
/// The unit normal towards the centre of the bend (towards `m` on a straight face) at `s`.
fn Support::inward(self : Support, s : Double) -> @values.Vec2 {
  let (a, b) = (@det.cos(self.kappa * s), @det.sin(self.kappa * s))
  v2(self.m.x * a - self.t.x * b, self.m.y * a - self.t.y * b)
}

///|
/// The arc length to the place the straight distance `d` from the edge.
fn Support::arc_at(self : Support, d : Double) -> Double? {
  let k = self.kappa
  if k.abs() < STRAIGHT_BEND {
    return Some(d)
  }
  let half = 0.5 * k * d
  if half.abs() <= 1.0 {
    Some(2.0 * @det.asin(half) / k)
  } else {
    None
  }
}

///|
/// Whether the line from `p`, on the other face, to the foot the straight distance `d` from the edge
/// runs through this face, where that bends away from the other.
fn Support::cuts(self : Support, p : @values.Vec2, d : Double) -> Bool {
  guard self.kappa < -STRAIGHT_BEND else { return false }
  guard self.arc_at(d) is Some(s) else { return true }
  let foot = self.point(s)
  flat_dot(v2(p.x - foot.x, p.y - foot.y), self.inward(s)) < 0.0
}

///|
/// How far face `f` bends towards `their`, the way into the other face, in the section across `edge`
/// at `p`; `own`: the way into `f`. 0 where the section is straight or no circle.
fn Draft::bend_across(
  self : Draft,
  f : Int32,
  edge : Int32,
  p : @values.Vec3,
  own : @values.Vec3,
  their : @values.Vec3,
) -> Double raise DressError {
  let (c, r) = match at(self.faces, f).surface {
    Sphere(frame=g, radius~) => (g.origin, radius)
    Cylinder(frame=g, radius~) if at(self.edges, edge).curve is Line(..) => {
      let z = unit_of(g.x_axis.cross(g.y_axis))
      (g.origin + z.scale((p - g.origin).dot(z)), radius)
    }
    Torus(frame=g, major_radius~, minor_radius~, ..) => {
      let z = unit_of(g.x_axis.cross(g.y_axis))
      let out = p - g.origin
      let level = unit_of(out - z.scale(out.dot(z)))
      let near = g.origin + level.scale(major_radius.abs())
      let far = g.origin - level.scale(major_radius.abs())
      let off = (c : @values.Vec3) => ((p - c).len() - minor_radius).abs()
      (if off(near) <= off(far) { near } else { far }, minor_radius)
    }
    _ => return 0.0
  }
  let toward = their - own.scale(their.dot(own))
  if toward.dot(c - p) > 0.0 {
    1.0 / r
  } else {
    -1.0 / r
  }
}

///|
/// Refuses a chamfer of the distances `da` along face `first` and `db` along `other` whose line
/// would run through one of the two.
fn Draft::line_runs_clear(
  self : Draft,
  edge : Int32,
  first : Int32,
  other : Int32,
  da : Double,
  db : Double,
) -> Unit raise DressError {
  let bends = (f : Int32) => {
    self.faces.get(f)
    is Some({ surface: Sphere(..) | Torus(..) | Cylinder(..), .. })
  }
  guard bends(first) || bends(other) else { return }
  guard self.convex(edge) is Some(ridge) else { return }
  let p = at(self.edges, edge).middle()
  let (n, m) = (self.normal_of(first, edge), self.normal_of(other, edge))
  guard n.cross(m).len() > 1.0e-3 else { return }
  let q = n.dot(m)
  let into = (a : @values.Vec3, b : @values.Vec3) => {
    unit_of((b - a.scale(q)).scale(if ridge { -1.0 } else { 1.0 }))
  }
  let (ta, tb) = (into(n, m), into(m, n))
  let wedge = @det.atan2(ta.cross(tb).len(), ta.dot(tb))
  let (s, c) = (@det.sin(wedge), @det.cos(wedge))
  let a : Support = {
    t: v2(1.0, 0.0),
    m: v2(0.0, 1.0),
    kappa: self.bend_across(first, edge, p, ta, tb),
  }
  let b : Support = {
    t: v2(c, s),
    m: v2(s, -c),
    kappa: self.bend_across(other, edge, p, tb, ta),
  }
  // (no foot on a face that bends away is farther than across it)
  let foot = (f : Support, d : Double) => {
    f.point(
      match f.arc_at(d) {
        Some(s) => s
        None => PI / f.kappa.abs()
      },
    )
  }
  guard !a.cuts(foot(b, db), da) && !b.cuts(foot(a, da), db) else {
    raise too_large()
  }
}

///|
fn flat_dot(a : @values.Vec2, b : @values.Vec2) -> Double {
  a.x * b.x + a.y * b.y
}
