// A mesh somewhere else, and one made of another's points. Ported from `mesh_transformed` and
// `reduce_mesh_with_cleanup` of `crates/kernel-solidcore/src/meshbody.rs`.

///|
/// The body mapped by the axes `x`, `y` and `z` and then `shift`. A reflection turns its triangles
/// round, so that they go on facing outward.
pub fn Body::moved(
  self : Body,
  x : @values.Vec3,
  y : @values.Vec3,
  z : @values.Vec3,
  shift : @values.Vec3,
) -> Body {
  let det = x.x * (y.y * z.z - z.y * y.z) -
    y.x * (x.y * z.z - z.y * x.z) +
    z.x * (x.y * y.z - y.y * x.z)
  let turned = det < 0
  // The way normals go has the length of areas: only its direction counts.
  let (yz, zx, xy) = (cross(y, z), cross(z, x), cross(x, y))
  let normal = (n : @values.Vec3) => {
    let to = yz.scale(n.x) + zx.scale(n.y) + xy.scale(n.z)
    let to = if turned { to.scale(-1) } else { to }
    let size = Double::max(to.x.abs(), Double::max(to.y.abs(), to.z.abs()))
    if size > 0 && size < @double.infinity {
      let to = to.scale(1.0 / size)
      to.scale(1.0 / (to.x * to.x + to.y * to.y + to.z * to.z).sqrt())
    } else {
      to
    }
  }
  {
    ..self,
    points: self.points.map(p => {
      @values.vec3(
        x.x * p.x + y.x * p.y + z.x * p.z + shift.x,
        x.y * p.x + y.y * p.y + z.y * p.z + shift.y,
        x.z * p.x + y.z * p.y + z.z * p.z + shift.z,
      )
    }),
    triangles: if turned {
      self.triangles.map(t => (t.0, t.2, t.1))
    } else {
      self.triangles
    },
    shades: self.shades.map(s => {
      if turned {
        (normal(s.0), normal(s.2), normal(s.1))
      } else {
        (normal(s.0), normal(s.1), normal(s.2))
      }
    }),
  }
}

///|
/// The body with other points and triangles, which are as a body has them, and without the sides
/// inside faces.
pub fn Body::remade(
  _ : Body,
  points : Array[@values.Vec3],
  triangles : Array[Tri],
  shades~ : Array[Shade],
  closed~ : Bool,
) -> Body {
  { points, triangles, shades, diagonals: [], closed, }
}

///|
/// The volume inside, its middle, and how it lies about that, ∫ x xᵀ dV / V, row by row; none for
/// a mesh with an open side, or one that encloses nothing.
pub fn Body::moments(
  self : Body,
) -> (Double, @values.Vec3, Array[Array[Double]])? {
  guard self.closed else { return None }
  let o = self.points[0]
  let mut six = 0.0
  let mut first = @values.vec3_zero
  let second = Array::makei(3, _ => [0.0, 0.0, 0.0])
  for t in self.triangles {
    let a = self.points[t.0] - o
    let b = self.points[t.1] - o
    let c = self.points[t.2] - o
    let n = cross(b, c)
    // Six times the volume of the corner that the triangle and `o` span, with its sign.
    let v = a.x * n.x + a.y * n.y + a.z * n.z
    let sum = a + b + c
    six += v
    first = first + sum.scale(v)
    let (s, a, b, c) = (
      [sum.x, sum.y, sum.z],
      [a.x, a.y, a.z],
      [b.x, b.y, b.z],
      [c.x, c.y, c.z],
    )
    for i in 0..<3 {
      for j in 0..<3 {
        second[i][j] += v *
          (s[i] * s[j] + a[i] * a[j] + b[i] * b[j] + c[i] * c[j])
      }
    }
  }
  guard six != 0 && six.abs() < @double.infinity else { return None }
  let d = first.scale(1.0 / (4 * six))
  let at = [d.x, d.y, d.z]
  let spread = Array::makei(3, i => {
    Array::makei(3, j => second[i][j] / (20 * six) - at[i] * at[j])
  })
  Some((six / 6, o + d, spread))
}
