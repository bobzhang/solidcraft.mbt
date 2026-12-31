// The box round a finished Form, as its dimensions are measured. The original asks the kernel for
// the body's; new in this port: the patches are cut until their nets reach no further than a point
// that is on them.

///|
/// How close to the surface the box comes.
const BOX_ERROR : Double = 1.0e-9

///|
/// The lowest and the highest corner of the box round a Form's body in its own axes, with patches
/// within `tolerance` of the surface.
pub fn bounds(
  definition : @forms.Definition,
  tolerance : Double,
) -> (@values.Vec3, @values.Vec3) raise @forms.FormError {
  let patches = definition.cage.fit_patches(tolerance).patches
  let along = (axis : (Double, Double, Double)) => {
    farthest(patches, p => p.x * axis.0 + p.y * axis.1 + p.z * axis.2)
  }
  (
    @values.vec3(-along((-1, 0, 0)), -along((0, -1, 0)), -along((0, 0, -1))),
    @values.vec3(along((1, 0, 0)), along((0, 1, 0)), along((0, 0, 1))),
  )
}

///|
/// How far the patches reach.
fn farthest(
  patches : Array[@nurbs.NurbsSurface],
  reach : (@values.Vec3) -> Double,
) -> Double raise @forms.FormError {
  let mut best = @double.neg_infinity
  for patch in patches {
    let (nu, nv) = patch.count()
    for i in [0, nu - 1] {
      for j in [0, nv - 1] {
        best = @cmp.maximum(best, reach(patch.point(i, j).xyz()))
      }
    }
  }
  for patch in patches {
    if !plain(patch.homogeneous()) {
      no("a Form's patch with weights has no box here")
    }
    if hull(patch.homogeneous(), reach) <= best + BOX_ERROR {
      continue
    }
    let (p, q) = patch.degree()
    let (u, v) = patch.knots()
    let u = breaks(u, patch.domain().0)
    let v = breaks(v, patch.domain().1)
    for i in 1..<u.length() {
      for j in 1..<v.length() {
        if net_reach(patch, (u[i - 1], u[i]), (v[j - 1], v[j]), reach) <=
          best + BOX_ERROR {
          continue
        }
        let cell = patch.restricted_chart(
          (
            (u[i - 1], v[j - 1]),
            (u[i], v[j - 1]),
            (u[i], v[j]),
            (u[i - 1], v[j]),
          ),
        ) catch {
          e => no("a Form's box: \{e}")
        }
        best = in_cell(
          cell.homogeneous().iter().map(h => reach(h.xyz())).collect(),
          (p + 1, q + 1),
          best,
        )
      }
    }
  }
  best
}

///|
fn hull(
  points : ArrayView[@geom.HPoint],
  reach : (@values.Vec3) -> Double,
) -> Double {
  let mut most = @double.neg_infinity
  for h in points {
    most = @cmp.maximum(most, reach(h.xyz()))
  }
  most
}

///|
/// How far the part of the net reaches that a span in each direction depends on.
fn net_reach(
  patch : @nurbs.NurbsSurface,
  u : (Double, Double),
  v : (Double, Double),
  reach : (@values.Vec3) -> Double,
) -> Double {
  let (p, q) = patch.degree()
  let (ku, kv) = patch.knots()
  let (nu, nv) = patch.count()
  let mut most = @double.neg_infinity
  for i in 0..<nu {
    if ku[i] < u.1 && ku[i + p + 1] > u.0 {
      for j in 0..<nv {
        if kv[j] < v.1 && kv[j + q + 1] > v.0 {
          most = @cmp.maximum(most, reach(patch.point(i, j).xyz()))
        }
      }
    }
  }
  most
}

///|
/// The largest value of a Bézier patch of numbers, `size` of them along u, which is first, and along
/// v, or `best` when it is larger.
fn in_cell(
  values : Array[Double],
  size : (Int32, Int32),
  best : Double,
) -> Double {
  let (nu, nv) = size
  let mut best = best
  let todo = [(values, 0)]
  // The nets close on the patch with every cut, so a few hundred are plenty; the count is a stop for
  // a patch that is all but flat along the box.
  for _ in 0..<20000 {
    guard todo.pop() is Some((net, depth)) else { break }
    let mut most = @double.neg_infinity
    for x in net {
      most = @cmp.maximum(most, x)
    }
    for k in [0, nu - 1, nu * (nv - 1), nu * nv - 1] {
      best = @cmp.maximum(best, net[k])
    }
    if most <= best + BOX_ERROR || depth > 80 {
      continue
    }
    let along_u = depth % 2 == 0
    let (count, lines, step, line) = if along_u {
      (nu, nv, 1, nu)
    } else {
      (nv, nu, nu, 1)
    }
    let left = net.copy()
    let right = net.copy()
    for l in 0..<lines {
      let at = l * line
      for k in 1..<count {
        for i = count - 1; i >= k; i = i - 1 {
          left[at + i * step] = (
              left[at + (i - 1) * step] + left[at + i * step]
            ) *
            0.5
        }
        for i in 0..<(count - k) {
          right[at + i * step] = (
              right[at + i * step] + right[at + (i + 1) * step]
            ) *
            0.5
        }
      }
    }
    todo.push((left, depth + 1))
    todo.push((right, depth + 1))
  }
  best
}
