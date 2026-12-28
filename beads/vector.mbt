///|
using @values {type Vec2, type Vec3, type Seg2, type Region2, type Plane, vec3}

///|
fn dot(a : Vec3, b : Vec3) -> Double {
  a.x * b.x + a.y * b.y + a.z * b.z
}

///|
fn cross(a : Vec3, b : Vec3) -> Vec3 {
  vec3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
}

///|
fn length(a : Vec3) -> Double {
  dot(a, a).sqrt()
}

///|
fn unit(a : Vec3) -> Vec3? {
  let l = length(a)
  if l > 1.0e-9 {
    Some(a.scale(1.0 / l))
  } else {
    None
  }
}

///|
/// `a` without its part along the unit `n`, as a direction.
fn across(a : Vec3, n : Vec3) -> Vec3? {
  unit(a - n.scale(dot(n, a)))
}

///|
/// The point of the line from `a` to `b` nearest `q`.
fn on_segment(q : Vec3, a : Vec3, b : Vec3) -> Vec3 {
  let d = b - a
  let l = dot(d, d)
  let t = if l > 0.0 {
    (dot(q - a, d) / l).clamp(min=0.0, max=1.0)
  } else {
    0.0
  }
  a + d.scale(t)
}

///|
/// The point of the chain `points` nearest `q`, and how far it is.
fn on_chain(q : Vec3, points : Array[Vec3]) -> (Double, Vec3)? {
  let mut best : (Double, Vec3)? = None
  for i in 0..<(points.length() - 1) {
    let p = on_segment(q, points[i], points[i + 1])
    let d = length(p - q)
    if best is None || (best is Some(b) && d < b.0) {
      best = Some((d, p))
    }
  }
  best
}
