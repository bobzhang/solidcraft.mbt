// The volume two closed meshes share, summed over pairs of their triangles. It needs no
// intersection curves, so it holds for parts that only just go into each other.

///|
/// A corner of the shadow of a triangle.
priv struct Spot {
  x : Double
  y : Double
}

///|
/// A triangle seen from above: its shadow, counterclockwise, its height `p * x + q * y + r`, and
/// whether its body is under it.
priv struct Roof {
  corners : Array[Spot]
  p : Double
  q : Double
  r : Double
  top : Bool
  least : Spot
  most : Spot
}

///|
fn Triangle::roof(self : Triangle, origin : @values.Vec3) -> Roof? {
  let (a, b, c) = (self.a - origin, self.b - origin, self.c - origin)
  let n = (b - a).cross(c - a)
  // Upright triangles have no shadow. Nor has one whose shadow is lost in rounding.
  if n.z.abs() <= 1.0e-12 * n.len() || !(n.len() > 0.0) {
    return None
  }
  let spot = (v : @values.Vec3) => Spot::{ x: v.x, y: v.y, }
  let (p, q) = (-n.x / n.z, -n.y / n.z)
  Some({
    corners: if n.z > 0.0 {
      [spot(a), spot(b), spot(c)]
    } else {
      [spot(a), spot(c), spot(b)]
    },
    p,
    q,
    r: a.z - p * a.x - q * a.y,
    top: n.z > 0.0,
    least: { x: fmin(a.x, fmin(b.x, c.x)), y: fmin(a.y, fmin(b.y, c.y)), },
    most: { x: fmax(a.x, fmax(b.x, c.x)), y: fmax(a.y, fmax(b.y, c.y)), },
  })
}

///|
/// The box round its shadow, flat on the ground.
fn Roof::box(self : Roof) -> @geom.Aabb3 {
  @geom.Aabb3::from_iter(
    [
      @values.vec3(self.least.x, self.least.y, 0.0),
      @values.vec3(self.most.x, self.most.y, 0.0),
    ].iter(),
  )
}

///|
/// The part of a convex polygon where `side` is not below 0. With `strict`, nothing of a polygon
/// where it is nowhere above 0, so that the two sides of a line never both have all of it.
fn clipped(
  polygon : Array[Spot],
  side : (Spot) -> Double,
  strict~ : Bool = false,
) -> Array[Spot] {
  if strict && !polygon.iter().any(s => side(s) > 0.0) {
    return []
  }
  let out : Array[Spot] = []
  for i, to in polygon {
    let from = polygon[if i == 0 { polygon.length() - 1 } else { i - 1 }]
    let (d, e) = (side(from), side(to))
    if (d < 0.0 && e > 0.0) || (d > 0.0 && e < 0.0) {
      let t = d / (d - e)
      out.push({
        x: from.x + (to.x - from.x) * t,
        y: from.y + (to.y - from.y) * t,
      })
    }
    if e >= 0.0 {
      out.push(to)
    }
  }
  if out.length() < 3 {
    []
  } else {
    out
  }
}

///|
/// The integral of `p * x + q * y + r` over a convex polygon.
fn under(polygon : Array[Spot], p : Double, q : Double, r : Double) -> Double {
  let mut sum = 0.0
  for i in 1..<(polygon.length() - 1) {
    let (a, b, c) = (polygon[0], polygon[i], polygon[i + 1])
    let area = ((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)) / 2.0
    let (x, y) = ((a.x + b.x + c.x) / 3.0, (a.y + b.y + c.y) / 3.0)
    sum += area * (p * x + q * y + r)
  }
  sum
}

///|
/// The integral over a convex polygon of the height, held between 0 and `top`.
fn between(
  polygon : Array[Spot],
  p : Double,
  q : Double,
  r : Double,
  top : Double,
) -> Double {
  let height = (s : Spot) => p * s.x + q * s.y + r
  let above = clipped(polygon, height)
  let full = clipped(above, s => height(s) - top)
  let rest = clipped(above, s => top - height(s), strict=true)
  under(full, 0.0, 0.0, top) + under(rest, p, q, r)
}

///|
/// The volume two closed meshes share, and how far that may be off by rounding and by faces that
/// are flush but for rounding.
fn shared_volume(a : PlacedMesh, b : PlacedMesh) -> (Double, Double) {
  let (p, q) = (a.bounds, b.bounds)
  let lo = @values.vec3(
    fmax(p.min.x, q.min.x),
    fmax(p.min.y, q.min.y),
    fmax(p.min.z, q.min.z),
  )
  let hi = @values.vec3(
    fmin(p.max.x, q.max.x),
    fmin(p.max.y, q.max.y),
    fmin(p.max.z, q.max.z),
  )
  let size = hi - lo
  if !(size.x > 0.0 && size.y > 0.0 && size.z > 0.0) {
    return (0.0, 0.0)
  }
  // Only what stands in or over the box both meshes are in counts, from the box's floor.
  let roofs = (mesh : PlacedMesh) => {
    mesh.triangles.filter_map(t => {
      guard t.roof(lo) is Some(roof) else { return None }
      if roof.most.x <= 0.0 ||
        roof.most.y <= 0.0 ||
        roof.least.x >= size.x ||
        roof.least.y >= size.y {
        return None
      }
      let mut corners = roof.corners
      for
        side in [
          (s : Spot) => s.x,
          s => size.x - s.x,
          s => s.y,
          s => size.y - s.y,
        ] {
        corners = clipped(corners, side)
      }
      if corners.is_empty() {
        None
      } else {
        Some({ ..roof, corners, })
      }
    })
  }
  let (over, others) = (roofs(a), roofs(b))
  let mut volume = 0.0
  let mut added = 0.0
  let tree = Tree::new(others.map(t => t.box()))
  for s in over {
    let box = s.box()
    tree.visit(node => node.meets(box), j => {
      let t = others[j]
      if s.most.x <= t.least.x ||
        t.most.x <= s.least.x ||
        s.most.y <= t.least.y ||
        t.most.y <= s.least.y {
        return
      }
      let mut shadow = s.corners
      for i, to in t.corners {
        let from = t.corners[if i == 0 {
            t.corners.length() - 1
          } else {
            i - 1
          }]
        shadow = clipped(shadow, p => {
          (to.x - from.x) * (p.y - from.y) - (to.y - from.y) * (p.x - from.x)
        })
        if shadow.is_empty() {
          break
        }
      }
      if shadow.is_empty() {
        return
      }
      // Under both: up to the lower of the two.
      let apart = (p : Spot) => {
        (s.p - t.p) * p.x + (s.q - t.q) * p.y + s.r - t.r
      }
      let v = between(clipped(shadow, p => -apart(p)), s.p, s.q, s.r, size.z) +
        between(clipped(shadow, apart, strict=true), t.p, t.q, t.r, size.z)
      volume += if s.top == t.top { v } else { -v }
      added += v
    })
  }
  let sides = size.x * size.y + size.y * size.z + size.z * size.x
  (volume, 1.0e-13 * added + 2.0e-9 * sides)
}

///|
fn PlacedMesh::area(self : PlacedMesh) -> Double {
  let mut twice = 0.0
  for t in self.triangles {
    twice += (t.b - t.a).cross(t.c - t.a).len()
  }
  twice / 2.0
}
