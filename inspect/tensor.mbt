// Ported from crates/geom/src/inertia.rs: tensors of inertia about another point, and their
// principal moments and axes.

///|
/// A symmetric 3 × 3 tensor, row by row.
pub type Tensor = Array[Array[Double]]

///|
fn tensor(f : (Int32, Int32) -> Double) -> Tensor {
  Array::makei(3, r => Array::makei(3, c => f(r, c)))
}

///|
fn times(a : Tensor, b : Tensor) -> Tensor {
  tensor((r, c) => a[r][0] * b[0][c] + a[r][1] * b[1][c] + a[r][2] * b[2][c])
}

///|
fn transposed(a : Tensor) -> Tensor {
  tensor((r, c) => a[c][r])
}

///|
fn finite(t : Tensor) -> Bool {
  t.iter().all(row => row.iter().all(x => x.is_finite()))
}

///|
/// How a body's volume lies about its middle, ∫ x xᵀ dV / V, from its inertia at unit density:
/// it goes along with any linear map, as the inertia with turns only.
fn gyration(inertia : Tensor, volume : Double) -> Tensor {
  let half = (inertia[0][0] + inertia[1][1] + inertia[2][2]) / 2.0
  tensor((r, c) => ((if r == c { half } else { 0.0 }) - inertia[r][c]) / volume)
}

///|
/// The inertia of a mass that lies as `gyration` about its middle.
fn from_gyration(gyration : Tensor, mass : Double) -> Tensor {
  let trace = gyration[0][0] + gyration[1][1] + gyration[2][2]
  tensor((r, c) => mass * ((if r == c { trace } else { 0.0 }) - gyration[r][c]))
}

///|
/// The inertia of a mass about its middle, taken about the point `d` away from it.
fn shifted(inertia : Tensor, mass : Double, d : @values.Vec3) -> Tensor {
  let v = [d.x, d.y, d.z]
  let square = d.dot(d)
  tensor((r, c) => {
    inertia[r][c] + mass * ((if r == c { square } else { 0.0 }) - v[r] * v[c])
  })
}

///|
/// Moments nearer each other than this part of the largest are taken as equal.
const EQUAL_MOMENTS : Double = 1.0e-3

///|
/// The moments of an inertia about the axes it has no products about, the least first, and those
/// axes. The first two run the way of the world axis they are nearest, the third is right-handed
/// to them. Where moments are equal the axes can be any in their plane: the nearest to the
/// world's are taken.
fn principal(inertia : Tensor) -> (Array[Double], Array[@values.Vec3])? {
  guard finite(inertia) else { return None }
  let mut a = tensor((r, c) => 0.5 * (inertia[r][c] + inertia[c][r]))
  let mut scale = 0.0
  for row in a {
    for x in row {
      scale = scale.fmax(x.abs())
    }
  }
  let unit = () => tensor((r, c) => if r == c { 1.0 } else { 0.0 })
  let mut v = unit()
  for _ in 0..<50 {
    if a[0][1].abs() + a[0][2].abs() + a[1][2].abs() <= scale * 1.0e-15 {
      break
    }
    for pair in [(0, 1), (0, 2), (1, 2)] {
      let (p, q) = pair
      if a[p][q] == 0.0 {
        continue
      }
      let theta = (a[q][q] - a[p][p]) / (2.0 * a[p][q])
      let way = if theta < 0.0 || 1.0 / theta < 0.0 { -1.0 } else { 1.0 }
      let t = way / (theta.abs() + (theta * theta + 1.0).sqrt())
      let c = 1.0 / (t * t + 1.0).sqrt()
      let turn = unit()
      turn[p][p] = c
      turn[q][q] = c
      turn[p][q] = t * c
      turn[q][p] = -t * c
      a = times(times(transposed(turn), a), turn)
      v = times(v, turn)
    }
  }
  let order = [0, 1, 2]
  order.sort_by((x, y) => {
    let by = a[x][x].compare(a[y][y])
    if by == 0 {
      x - y
    } else {
      by
    }
  })
  let moments = order.map(k => a[k][k])
  let along = (k : Int32) => @values.vec3(v[0][k], v[1][k], v[2][k])
  let (e0, e1) = (along(order[0]), along(order[1]))
  let largest = moments.fold(init=0.0, (m, x) => m.fmax(x.abs()))
  let same = (x : Double, y : Double) => {
    (y - x).abs() <= EQUAL_MOMENTS * largest
  }
  let (first, second) = match
    (same(moments[0], moments[1]), same(moments[1], moments[2])) {
    (true, true) => (@values.vec3(1.0, 0.0, 0.0), @values.vec3(0.0, 1.0, 0.0))
    (true, false) => {
      guard e0.cross(e1).normalized() is Some(normal) &&
        nearest_in_plane(normal) is Some(first) &&
        normal.cross(first).normalized() is Some(second) else {
        return None
      }
      (first, second)
    }
    (false, true) => {
      guard nearest_in_plane(e0) is Some(second) else { return None }
      (e0, second)
    }
    _ => (e0, e1)
  }
  let (first, second) = (forward(first), forward(second))
  Some((moments, [first, second, first.cross(second)]))
}

///|
fn forward(e : @values.Vec3) -> @values.Vec3 {
  let mut lead = 0.0
  for x in [e.x, e.y, e.z] {
    if x.abs() > lead.abs() {
      lead = x
    }
  }
  if lead < 0.0 {
    e.scale(-1.0)
  } else {
    e
  }
}

///|
/// The direction in the plane square to `normal` that is nearest a world axis.
fn nearest_in_plane(normal : @values.Vec3) -> @values.Vec3? {
  let mut best = @values.vec3_zero
  for
    w in [
      @values.vec3(1.0, 0.0, 0.0),
      @values.vec3(0.0, 1.0, 0.0),
      @values.vec3(0.0, 0.0, 1.0),
    ] {
    let p = w - normal.scale(normal.dot(w))
    if p.dot(p) > best.dot(best) * (1.0 + 1.0e-9) {
      best = p
    }
  }
  best.normalized()
}
