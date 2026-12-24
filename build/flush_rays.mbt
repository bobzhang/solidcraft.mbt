// Rays that run in a face of a body, for a rib built against it: `raycast` and `contains` of
// `crates/geom/src/mesh.rs`, `RayFrame` of `solidcore/crates/cad-geom/src/ray_frame.rs` and
// `ray_entry` of `crates/doc/src/eval_more.rs`, operation for operation. Whether such a ray is
// in the material is only a matter of these tests' ties, and the wall's shape hangs on it.

///|
priv struct RayFrame {
  o : @values.Vec3
  kx : Int32
  ky : Int32
  kz : Int32
  s : (Double, Double, Double)
}

///|
fn component(v : @values.Vec3, k : Int32) -> Double {
  match k {
    0 => v.x
    1 => v.y
    _ => v.z
  }
}

///|
fn RayFrame::new(o : @values.Vec3, dir : @values.Vec3) -> RayFrame? {
  let (a, b, c) = (dir.x.abs(), dir.y.abs(), dir.z.abs())
  let kz : Int32 = if a >= b && a >= c { 0 } else if b >= c { 1 } else { 2 }
  let dz = component(dir, kz)
  if dz.is_nan() || dz.is_inf() || dz == 0.0 {
    return None
  }
  let (kx, ky) = if dz < 0.0 {
    ((kz + 2) % 3, (kz + 1) % 3)
  } else {
    ((kz + 1) % 3, (kz + 2) % 3)
  }
  Some({
    o,
    kx,
    ky,
    kz,
    s: (component(dir, kx) / dz, component(dir, ky) / dz, 1.0 / dz),
  })
}

///|
fn RayFrame::seen(
  self : RayFrame,
  p : @values.Vec3,
) -> (Double, Double, Double) {
  let q = p - self.o
  let z = component(q, self.kz)
  (
    component(q, self.kx) - self.s.0 * z,
    component(q, self.ky) - self.s.1 * z,
    self.s.2 * z,
  )
}

///|
/// The distance along the ray to the triangle, its sides included.
fn RayFrame::hit(
  self : RayFrame,
  t : (@values.Vec3, @values.Vec3, @values.Vec3),
) -> Double? {
  let (ax, ay, az) = self.seen(t.0)
  let (bx, by, bz) = self.seen(t.1)
  let (cx, cy, cz) = self.seen(t.2)
  let u = cx * by - cy * bx
  let v = ax * cy - ay * cx
  let w = bx * ay - by * ax
  if (u < 0.0 || v < 0.0 || w < 0.0) && (u > 0.0 || v > 0.0 || w > 0.0) {
    return None
  }
  let det = u + v + w
  if det == 0.0 {
    return None
  }
  let d = (u * az + v * bz + w * cz) / det
  if !d.is_nan() && !d.is_inf() && d > 1.0e-9 {
    Some(d)
  } else {
    None
  }
}

///|
/// Whether the ray crosses the triangle, one of two that share a side it passes through.
fn ray_crosses(
  t : (@values.Vec3, @values.Vec3, @values.Vec3),
  o : @values.Vec3,
  dir : @values.Vec3,
) -> Bool {
  let (a, b, c) = t
  if !@geom.ray_meets_triangle_bounds(t, o, dir) {
    return false
  }
  let side = (p : @values.Vec3, q : @values.Vec3) => {
    let v = dir.dot((p - o).cross(q - o))
    if v != 0.0 {
      return v > 0.0
    }
    p.x < q.x || (p.x == q.x && (p.y < q.y || (p.y == q.y && p.z < q.z)))
  }
  let normal = (b - a).cross(c - a)
  let along = dir.dot(normal)
  if along == 0.0 || along.is_nan() || along.is_inf() {
    return false
  }
  let s = side(a, b)
  side(b, c) == s && side(c, a) == s && (a - o).dot(normal) / along > 0.0
}

///|
/// Whether the point is in one of the meshes: two of three slanted rays say so.
fn in_meshes(
  meshes : Array[Array[(@values.Vec3, @values.Vec3, @values.Vec3)]],
  p : @values.Vec3,
) -> Bool {
  let dirs = [
    @values.vec3(0.5773, 0.5774, 0.5776),
    @values.vec3(-0.6123, 0.3141, 0.7254),
    @values.vec3(0.2718, -0.8414, 0.4673),
  ]
  meshes.any(mesh => {
    let mut odd = 0
    for dir in dirs {
      let mut inside = false
      for t in mesh {
        if ray_crosses(t, p, dir) {
          inside = !inside
        }
      }
      if inside {
        odd += 1
      }
    }
    odd >= 2
  })
}

///|
/// Where the material begins ahead of `q` along `dir`, up to `limit`, and where it ends.
fn mesh_entry(
  meshes : Array[Array[(@values.Vec3, @values.Vec3, @values.Vec3)]],
  q : @values.Vec3,
  dir : @values.Vec3,
  limit : Double,
  tol : Double,
) -> (Double, Double)? {
  let cuts : Array[Double] = []
  for mesh in meshes {
    let mut from = 0.0
    while cuts.length() < 4096 {
      guard RayFrame::new(q + dir.scale(from), dir) is Some(frame) else {
        break
      }
      let mut near = None
      for t in mesh {
        if frame.hit(t) is Some(d) && !(near is Some(n) && n <= d) {
          near = Some(d)
        }
      }
      guard near is Some(s) else { break }
      from += s
      cuts.push(from)
      if !(from <= limit) {
        break
      }
      from += tol
    }
  }
  cuts.sort()
  let mut start = 0.0
  let mut last = None
  for c in cuts {
    if last is Some(before) && c - before <= tol {
      continue
    }
    last = Some(c)
    if c - start > tol && in_meshes(meshes, q + dir.scale(0.5 * (start + c))) {
      return if start <= limit { Some((start, c)) } else { None }
    }
    start = c
  }
  None
}
