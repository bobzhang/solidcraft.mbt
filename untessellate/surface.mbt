// Ported from untessellator-rs v0.4.0 (commit 5934bc11), surface.rs, as it is in SolidCraft's
// crates/feature-mesh-fit. MIT: see LICENSE-MIT and LICENSE-UNTESSELLATOR in this folder.
//
// The surfaces that are fitted, with a point's distance from them and their normal near it.

///|
/// The simplest first: that is the order in which they are preferred.
#derive(Eq, Hash)
priv enum Kind {
  Plane
  Cylinder
  Cone
  Sphere
  Torus
}

///|
fn Kind::rank(self : Kind) -> Int32 {
  match self {
    Plane => 0
    Cylinder => 1
    Cone => 2
    Sphere => 3
    Torus => 4
  }
}

///|
/// How many numbers it takes to place and size one.
fn Kind::freedoms(self : Kind) -> Int32 {
  match self {
    Plane => 3
    Cylinder => 5
    Cone => 6
    Sphere => 4
    Torus => 7
  }
}

///|
priv enum Surface {
  Plane(origin~ : Vec3, normal~ : Vec3)
  Cylinder(axis~ : Vec3, point~ : Vec3, radius~ : Double)
  Cone(axis~ : Vec3, apex~ : Vec3, half_angle~ : Double)
  Sphere(center~ : Vec3, radius~ : Double)
  Torus(axis~ : Vec3, center~ : Vec3, major~ : Double, minor~ : Double)
}

///|
fn Surface::kind(self : Surface) -> Kind {
  match self {
    Plane(..) => Plane
    Cylinder(..) => Cylinder
    Cone(..) => Cone
    Sphere(..) => Sphere
    Torus(..) => Torus
  }
}

///|
/// The axis, or a plane's normal; none for a sphere.
fn Surface::direction(self : Surface) -> Vec3? {
  match self {
    Plane(normal~, ..) => Some(normal)
    Cylinder(axis~, ..) | Cone(axis~, ..) | Torus(axis~, ..) => Some(axis)
    Sphere(..) => None
  }
}

///|
/// The distance of `q` from the surface, negative on its inner side.
fn Surface::distance(self : Surface, q : Vec3) -> Double {
  match self {
    Plane(origin~, normal~) => dot(q - origin, normal)
    Cylinder(axis~, point~, radius~) => norm(radial(q, point, axis)) - radius
    Cone(axis~, apex~, half_angle~) => {
      let d = q - apex
      let z = dot(d, axis)
      let r = d - axis.scale(z)
      let (sin, cos) = @det.sin_cos(half_angle)
      norm(r) * cos - z * sin
    }
    Sphere(center~, radius~) => norm(q - center) - radius
    Torus(axis~, center~, major~, minor~) =>
      norm(q - tube_centre(q, axis, center, major)) - minor
  }
}

///|
/// The unit normal at the point of the surface nearest `q`.
fn Surface::normal(self : Surface, q : Vec3) -> Vec3 {
  match self {
    Plane(normal~, ..) => normal
    Cylinder(axis~, point~, ..) => normalize(radial(q, point, axis))
    Cone(axis~, apex~, half_angle~) => {
      let d = q - apex
      let z = dot(d, axis)
      let r = d - axis.scale(z)
      let rn = norm(r)
      if rn < 1.0e-12 {
        return axis
      }
      let u = r.scale(1.0 / rn)
      let (sin, cos) = @det.sin_cos(half_angle)
      normalize(u.scale(cos) - axis.scale(sin))
    }
    Sphere(center~, ..) => normalize(q - center)
    Torus(axis~, center~, major~, ..) => {
      let v = q - tube_centre(q, axis, center, major)
      let vn = norm(v)
      if vn > 1.0e-12 {
        v.scale(1.0 / vn)
      } else {
        axis
      }
    }
  }
}

///|
/// The part across `axis` of the way from `point` to `q`.
fn radial(q : Vec3, point : Vec3, axis : Vec3) -> Vec3 {
  let d = q - point
  d - axis.scale(dot(d, axis))
}

///|
/// The point nearest `q` of the circle a torus's tube runs round.
fn tube_centre(q : Vec3, axis : Vec3, center : Vec3, major : Double) -> Vec3 {
  let r = radial(q, center, axis)
  let rn = norm(r)
  let u = if rn > 1.0e-12 { r.scale(1.0 / rn) } else { across(axis) }
  center + u.scale(major)
}

///|
/// A unit vector across `a`; where two coordinates are alike the last one counts, unlike `perp`.
fn across(a : Vec3) -> Vec3 {
  let (x, y, z) = (a.x.abs(), a.y.abs(), a.z.abs())
  let e = if x < y {
    if x < z {
      vec3_x
    } else {
      vec3_z
    }
  } else if y < z {
    vec3_y
  } else {
    vec3_z
  }
  normalize(cross(a, e))
}
