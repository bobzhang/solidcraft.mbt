// A part's surface (a plane or a cylinder, with the side its material is on) and the curve a
// section plane cuts on it: a straight line, or on a cylinder a piece of an ellipse read by its
// angle about the axis. Ported from `crates/weld-curved/src/surf.rs`.

///|
/// Below this cosine between a cylinder's axis and a section plane's normal the plane runs along
/// the axis: its cut is a ruling, a straight line.
const ALONG_AXIS = 1.0e-7

///|
/// How far (mm) a point may lie off a straight cut and still be on it.
const ON_LINE = 1.0e-4

///|
/// The most a leg may turn round a cylinder (radians of its section's angle).
const REACH = 2.0

///|
/// The surface of a part's face.
priv enum Surf {
  /// `normal` points out of the material.
  Plane(point~ : Vec3, normal~ : Vec3)
  /// `out` is 1 where the material is inside the cylinder (a tube's outside), -1 for a bore.
  Cylinder(origin~ : Vec3, axis~ : Vec3, radius~ : Double, out~ : Double)
}

///|
/// The unit normal out of the material at `p` (a point of the surface, or near it).
fn Surf::normal(self : Surf, p : Vec3) -> Vec3? {
  match self {
    Plane(normal~, ..) => Some(normal)
    Cylinder(origin~, axis~, out~, ..) => {
      let v = p - origin
      (v - axis.scale(v.dot(axis))).normalized().map(n => n.scale(out))
    }
  }
}

///|
/// How far `p` lies off the surface, positive on the side away from the material.
fn Surf::off(self : Surf, p : Vec3) -> Double {
  match self {
    Plane(point~, normal~) => (p - point).dot(normal)
    Cylinder(origin~, axis~, radius~, out~) => {
      let v = p - origin
      ((v - axis.scale(v.dot(axis))).len() - radius) * out
    }
  }
}

///|
/// The point of the surface nearest `p`.
fn Surf::onto(self : Surf, p : Vec3) -> Vec3 {
  match self {
    Plane(point~, normal~) => p - normal.scale((p - point).dot(normal))
    Cylinder(origin~, axis~, radius~, ..) => {
      let v = p - origin
      let h = v.dot(axis)
      match (v - axis.scale(h)).normalized() {
        Some(u) => origin + axis.scale(h) + u.scale(radius)
        None => p
      }
    }
  }
}

///|
/// The curve the plane through `on` square to `t` (a unit vector) cuts on the surface, from
/// `start` (a point of both) the way `toward` points.
fn Surf::cut(
  self : Surf,
  start : Vec3,
  on : Vec3,
  t : Vec3,
  toward : Vec3,
) -> Cut? {
  match self {
    Plane(normal~, ..) =>
      normal
      .cross(t)
      .normalized()
      .map(dir => {
        Straight(from=start, dir=if dir.dot(toward) < 0.0 { -dir } else { dir })
      })
    Cylinder(origin~, axis~, radius~, ..) => {
      let c = axis.dot(t)
      if c.abs() < ALONG_AXIS {
        let dir = if axis.dot(toward) < 0.0 { -axis } else { axis }
        return Some(Straight(from=start, dir~))
      }
      let v = start - origin
      guard (v - axis.scale(v.dot(axis))).normalized() is Some(e1) else {
        return None
      }
      let e2 = axis.cross(e1)
      let turn = (sign : Double) => {
        Cut::Turn({
          origin,
          axis,
          e1,
          e2,
          radius,
          k0: (origin - on).dot(t),
          a1: e1.dot(t),
          a2: e2.dot(t),
          c,
          sign,
        })
      }
      let forward = turn(1.0)
      Some(
        if forward.rate(0.0).dot(toward) < 0.0 {
          turn(-1.0)
        } else {
          forward
        },
      )
    }
  }
}

///|
/// The point at angle `sign * s` from `e1` about `axis`, at the height the plane gives it:
/// `h = -(k0 + radius (a1 cos + a2 sin)) / c`.
priv struct Turn {
  origin : Vec3
  axis : Vec3
  e1 : Vec3
  e2 : Vec3
  radius : Double
  k0 : Double
  a1 : Double
  a2 : Double
  c : Double
  sign : Double
}

///|
/// The curve a section plane cuts on a surface, from a point of it, by its travel `s`: millimetres
/// along a straight cut, radians about the axis on a cylinder.
priv enum Cut {
  Straight(from~ : Vec3, dir~ : Vec3)
  Turn(Turn)
}

///|
/// The point at travel `s`.
fn Cut::at(self : Cut, s : Double) -> Vec3 {
  match self {
    Straight(from~, dir~) => from + dir.scale(s)
    Turn(t) => {
      let (sin, cos) = @det.sin_cos(t.sign * s)
      let h = -(t.k0 + t.radius * (t.a1 * cos + t.a2 * sin)) / t.c
      t.origin +
      t.axis.scale(h) +
      (t.e1.scale(cos) + t.e2.scale(sin)).scale(t.radius)
    }
  }
}

///|
/// How fast the point moves with the travel, at `s`.
fn Cut::rate(self : Cut, s : Double) -> Vec3 {
  match self {
    Straight(dir~, ..) => dir
    Turn(t) => {
      let (sin, cos) = @det.sin_cos(t.sign * s)
      let dh = t.radius * (t.a1 * sin - t.a2 * cos) / t.c
      (t.axis.scale(dh) + (t.e2.scale(cos) - t.e1.scale(sin)).scale(t.radius)).scale(
        t.sign,
      )
    }
  }
}

///|
/// The travel to `x`, a point of the same plane and surface: negative behind the start. `None` for
/// a point that is not on a straight cut (a cylinder's other ruling).
fn Cut::travel_to(self : Cut, x : Vec3) -> Double? {
  match self {
    Straight(from~, dir~) => {
      let v = x - from
      let s = v.dot(dir)
      if (v - dir.scale(s)).len() <= ON_LINE {
        Some(s)
      } else {
        None
      }
    }
    Turn(t) => {
      let v = x - t.origin
      Some(@det.atan2(v.dot(t.e2), v.dot(t.e1)) * t.sign)
    }
  }
}

///|
/// The travel that is `mm` long at the start.
fn Cut::step(self : Cut, mm : Double) -> Double {
  mm / self.rate(0.0).len().max(1.0e-12)
}

///|
/// The most travel a leg is followed for.
fn Cut::reach(self : Cut) -> Double {
  if self is Straight(..) {
    @double.infinity
  } else {
    REACH
  }
}

///|
/// The first travel, not past `limit`, at which the cut is the chord `z` from `root`: where a leg
/// gauge of that size set on the root touches the surface. `None` when the cut does not get that
/// far within the limit.
fn Cut::chord(self : Cut, root : Vec3, z : Double, limit : Double) -> Double? {
  let past = (s : Double) => (self.at(s) - root).len() - z
  if past(0.0) >= 0.0 {
    return Some(0.0)
  }
  if self is Straight(from~, dir~) {
    let w = from - root
    let b = w.dot(dir)
    let s = -b + (b * b - (w.dot(w) - z * z)).max(0.0).sqrt()
    return if s <= limit { Some(s) } else { None }
  }
  let limit = limit.min(REACH)
  let stride = self.step(0.25 * z).min(0.05)
  let mut hi = 0.0
  while hi < limit {
    let mut lo = hi
    hi = (hi + stride).min(limit)
    if past(hi) >= 0.0 {
      for _ in 0..<80 {
        let mid = 0.5 * (lo + hi)
        if mid <= lo || mid >= hi {
          break
        }
        if past(mid) >= 0.0 {
          hi = mid
        } else {
          lo = mid
        }
      }
      return Some(hi)
    }
  }
  None
}
