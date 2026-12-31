// Ported from solidcore-blend/src/blend/chamfer_section.rs of SolidCraft: a chamfer's distance and
// angle on faces that bend in the section, for the edges round a ball or a torus and those along a
// cylinder. What it makes of distances alone, chords and knife edges is left out; so is the measure
// on the straight section that the original falls back on (`Section::NoChamfer`), which is refused
// here.

///|
/// The arc length of the place `p` on the face, where it isn't behind the edge.
fn Support::arc_of(self : Support, p : @values.Vec2) -> Double? {
  let k = self.kappa
  let (x, y) = (flat_dot(p, self.t), flat_dot(p, self.m))
  let s = if k.abs() < STRAIGHT_BEND {
    x
  } else {
    @det.atan2(k * x, 1.0 - k * y) / k
  }
  if s.is_finite() && s > 0.0 {
    Some(s)
  } else {
    None
  }
}

///|
fn flat_cross(a : @values.Vec2, b : @values.Vec2) -> Double {
  a.x * b.y - a.y * b.x
}

///|
/// The arc length where the ray from `from` along the unit `dir` meets the face first.
fn Support::met_by(
  self : Support,
  from : @values.Vec2,
  dir : @values.Vec2,
) -> Double? {
  let k = self.kappa
  let along = (l : Double) => v2(from.x + dir.x * l, from.y + dir.y * l)
  if k.abs() < STRAIGHT_BEND {
    let denom = flat_cross(dir, self.t)
    guard denom.abs() >= 1.0e-14 else { return None }
    let l = -flat_cross(from, self.t) / denom
    return if l > 0.0 { self.arc_of(along(l)) } else { None }
  }
  let radius = 1.0 / k.abs()
  let w = v2(from.x - self.m.x / k, from.y - self.m.y / k)
  let half = flat_dot(dir, w)
  let disc = half * half - (flat_dot(w, w) - radius * radius)
  guard disc >= 0.0 else { return None }
  let root = disc.sqrt()
  for l in [-half - root, -half + root] {
    if l > 1.0e-14 && self.arc_of(along(l)) is Some(s) {
      return Some(s)
    }
  }
  None
}

///|
/// The straight distance on the second face of a chamfer that starts `distance` along the first and
/// leaves it at `angle`, faces that bend by `bends` and open at `wedge`; None where there is no such
/// chamfer on their curves.
fn second_on_curves(
  wedge : Double,
  bends : (Double, Double),
  distance : Double,
  angle : Double,
) -> Double? {
  let (s, c) = (@det.sin(wedge), @det.cos(wedge))
  let a : Support = { t: v2(1.0, 0.0), m: v2(0.0, 1.0), kappa: bends.0, }
  let b : Support = { t: v2(c, s), m: v2(s, -c), kappa: bends.1, }
  guard a.arc_at(distance) is Some(fa) else { return None }
  let (turn, back) = (@det.sin(angle), -@det.cos(angle))
  let (ka, kb) = (@det.cos(a.kappa * fa), @det.sin(a.kappa * fa))
  let tangent = v2(a.t.x * ka + a.m.x * kb, a.t.y * ka + a.m.y * kb)
  let inward = a.inward(fa)
  let dir = v2(
    tangent.x * back + inward.x * turn,
    tangent.y * back + inward.y * turn,
  )
  guard b.met_by(a.point(fa), dir) is Some(fb) else { return None }
  // the offsets of the place that stands off both faces at the feet
  let (ma, mb) = (inward, b.inward(fb))
  let (pa, pb) = (a.point(fa), b.point(fb))
  let apart = v2(pb.x - pa.x, pb.y - pa.y)
  let away = v2(-mb.x, -mb.y)
  let det = flat_cross(ma, away)
  guard det.is_finite() && det.abs() > 1.0e-12 else { return None }
  let ra = flat_cross(apart, away) / det
  let rb = flat_cross(ma, apart) / det
  let stands = (f : Support, r : Double) => {
    r > 0.0 || (r < 0.0 && 1.0 - f.kappa * r > 0.0)
  }
  guard ra.is_finite() &&
    rb.is_finite() &&
    stands(a, ra) &&
    stands(b, rb) &&
    (rb + ra * c) / s > 0.0 &&
    (ra + rb * c) / s > 0.0 else {
    return None
  }
  Some(flat_length(pb))
}

///|
/// The second distance of a chamfer by its angle on the circle `edge` beside a ball or a torus,
/// its first along the face `first`; None beside other faces, whose sections there are straight.
fn Draft::second_beside_a_ball(
  self : Draft,
  edge : Int32,
  first : Int32,
  other : Int32,
  distance : Double,
  angle : Double,
) -> Double? raise DressError {
  let round = (f : Int32) => {
    self.faces.get(f) is Some({ surface: Sphere(..) | Torus(..), .. })
  }
  if at(self.edges, edge).curve is Line(..) {
    return self.second_along_a_wall(edge, first, other, distance, angle)
  }
  guard round(first) || round(other) else { return None }
  let no = NotCovered("a chamfer by its angle beside a ball or a torus")
  guard at(self.edges, edge).curve is Circle(frame~, radius~) &&
    self.convex(edge) is Some(ridge) else {
    raise no
  }
  let z = unit_of(frame.x_axis.cross(frame.y_axis))
  let p = at(self.edges, edge).middle()
  let (n, m) = (self.normal_of(first, edge), self.normal_of(other, edge))
  let q = n.dot(m)
  // into each face, square to the edge
  let into = (a : @values.Vec3, b : @values.Vec3) => {
    unit_of((b - a.scale(q)).scale(if ridge { -1.0 } else { 1.0 }))
  }
  guard n.cross(m).len() > 1.0e-3 else { raise no }
  let (ta, tb) = (into(n, m), into(m, n))
  let slack = 1.0e-7 * (1.0 + radius)
  let on_axis = (c : @values.Vec3) => {
    let d = c - frame.origin
    (d - z.scale(d.dot(z))).len() < slack
  }
  let bend = (f : Int32, own : @values.Vec3, their : @values.Vec3) => {
    let (c, r) = match at(self.faces, f).surface {
      Plane(origin=_, u_axis~, v_axis~) => {
        guard u_axis.cross(v_axis).cross(z).len() < 1.0e-9 else { raise no }
        return 0.0
      }
      Cylinder(frame=g, ..) => {
        guard g.x_axis.cross(g.y_axis).cross(z).len() < 1.0e-9 &&
          on_axis(g.origin) else {
          raise no
        }
        return 0.0
      }
      Sphere(frame=g, radius=r) => {
        guard on_axis(g.origin) else { raise no }
        (g.origin, r)
      }
      Torus(frame=g, major_radius~, minor_radius~, ..) => {
        guard g.x_axis.cross(g.y_axis).cross(z).len() < 1.0e-9 &&
          on_axis(g.origin) &&
          major_radius.abs() > minor_radius else {
          raise no
        }
        let out = p - g.origin
        let level = unit_of(out - z.scale(out.dot(z)))
        (g.origin + level.scale(major_radius.abs()), minor_radius)
      }
      _ => raise no
    }
    guard ((p - c).len() - r).abs() < slack else { raise no }
    let toward = their - own.scale(their.dot(own))
    if toward.dot(c - p) > 0.0 {
      1.0 / r
    } else {
      -1.0 / r
    }
  }
  let bends = (bend(first, ta, tb), bend(other, tb, ta))
  guard second_on_curves(
      @det.atan2(ta.cross(tb).len(), ta.dot(tb)),
      bends,
      distance,
      angle,
    )
    is Some(d) else {
    raise no
  }
  Some(d)
}

///|
/// The second distance of a chamfer by its angle along the straight edge of an upright round wall.
fn Draft::second_along_a_wall(
  self : Draft,
  edge : Int32,
  first : Int32,
  other : Int32,
  distance : Double,
  angle : Double,
) -> Double? raise DressError {
  let round = (f : Int32) => at(self.faces, f).surface is Cylinder(..)
  guard round(first) || round(other) else { return None }
  let no = NotCovered("a chamfer by its angle beside a curved face")
  guard at(self.edges, edge).curve is Line(start~, end~) &&
    self.convex(edge) is Some(ridge) else {
    raise no
  }
  let z = unit_of(end - start)
  let p = at(self.edges, edge).middle()
  let (n, m) = (self.normal_of(first, edge), self.normal_of(other, edge))
  let q = n.dot(m)
  let into = (a : @values.Vec3, b : @values.Vec3) => {
    unit_of((b - a.scale(q)).scale(if ridge { -1.0 } else { 1.0 }))
  }
  guard n.cross(m).len() > 1.0e-3 else { raise no }
  let (ta, tb) = (into(n, m), into(m, n))
  let bend = (f : Int32, own : @values.Vec3, their : @values.Vec3) => {
    match at(self.faces, f).surface {
      Plane(..) => 0.0
      Cylinder(frame=g, radius~) => {
        guard g.x_axis.cross(g.y_axis).cross(z).len() < 1.0e-9 else { raise no }
        let out = g.origin - p
        let out = out - z.scale(out.dot(z))
        guard (out.len() - radius).abs() < 1.0e-7 * (1.0 + radius) else {
          raise no
        }
        let toward = their - own.scale(their.dot(own))
        if toward.dot(out) > 0.0 {
          1.0 / radius
        } else {
          -1.0 / radius
        }
      }
      _ => raise no
    }
  }
  let bends = (bend(first, ta, tb), bend(other, tb, ta))
  guard second_on_curves(
      @det.atan2(ta.cross(tb).len(), ta.dot(tb)),
      bends,
      distance,
      angle,
    )
    is Some(d) else {
    raise no
  }
  Some(d)
}
