// A proof that a rational patch folds nowhere, from bounds of the Bernstein coefficients of its
// normal; samples never decide. A normal that is exactly zero is allowed at the four corners of the
// patch only. Ported from `solidcore/crates/solidcore-kernel/src/geom/form_fill/regularity.rs` and
// the knot insertion of `eval/ray_spline.rs`.

///|
const MAX_WORK : Int32 = 20000000

///|
const MAX_DEPTH : Int32 = 24

///|
/// A normal next to zero at a corner may need so many halvings.
const MAX_CORNER_DEPTH : Int32 = 96

///|
/// The halvings left to a part cut off such a corner past `MAX_DEPTH`.
const BESIDE_CORNER : Int32 = 6

///|
const MAX_CONTROLS : Int32 = 16384

///|
/// By coordinate.
type Normal = Array[Poly]

///|
fn cross(a : Normal, b : Normal, work : Work) -> Normal raise CapError {
  let minor = (i : Int32, j : Int32) => {
    a[i].times(b[j], work).minus(a[j].times(b[i], work), work)
  }
  [minor(1, 2), minor(2, 0), minor(0, 1)]
}

///|
/// The normal of a tile, times a power of its weight, from its homogeneous coordinates.
fn reduced_normal(position : Array[Poly], work : Work) -> Normal raise CapError {
  let x = [position[0], position[1], position[2]]
  let w = position[3]
  let along = (axis : Int32) => x.map(p => p.derivative(axis, work))
  let xu = along(0)
  let xv = along(1)
  let times = (w : Poly, a : Normal) => a.map(p => w.times(p, work))
  let first = times(w, cross(xu, xv, work))
  let second = times(w.derivative(1, work), cross(xu, x, work))
  let third = times(w.derivative(0, work), cross(x, xv, work))
  first.mapi((i, p) => p.minus(second[i], work).minus(third[i], work))
}

///|
/// Whether a polynomial is positive all over, but for `corners` where it is exactly zero.
fn Poly::positive(self : Poly, corners : Array[Bool]) -> Bool raise CapError {
  if self.values.any(x => !x.is_finite() || x.lo < 0.0) ||
    !self.values.any(x => x.lo > 0.0) {
    return false
  }
  for i, c in self.corners() {
    let x = self.at(c.0, c.1)
    if !(x.lo > 0.0 || (corners[i] && x.lo == 0.0 && x.hi == 0.0)) {
      return false
    }
  }
  for axis in 0..<2 {
    for high in [false, true] {
      if !self.boundary(axis, high).values.any(x => x.lo > 0.0) {
        return false
      }
    }
  }
  true
}

///|
/// The parameter along which the coefficients change most.
fn split_axis(normal : Normal) -> Int32 {
  let mut along_u = 0.0
  let mut along_v = 0.0
  for poly in normal {
    let (p, q) = poly.degree
    for v in 0..<=q {
      for u in 0..<=p {
        let a = poly.at(u, v).midpoint()
        if u < p {
          along_u = @cmp.maximum(
            along_u,
            (a - poly.at(u + 1, v).midpoint()).abs(),
          )
        }
        if v < q {
          along_v = @cmp.maximum(
            along_v,
            (a - poly.at(u, v + 1).midpoint()).abs(),
          )
        }
      }
    }
  }
  if along_v > along_u {
    1
  } else {
    0
  }
}

///|
/// The unit vector, of a vector of any length but zero.
fn unit(v : @values.Vec3) -> @values.Vec3? {
  let most = @cmp.maximum(v.x.abs(), @cmp.maximum(v.y.abs(), v.z.abs()))
  if !(most > 0.0 && v.is_finite()) {
    return None
  }
  let v = @values.vec3(v.x / most, v.y / most, v.z / most)
  Some(v.scale(1.0 / v.dot(v).sqrt()))
}

///|
/// The way that makes equal angles with three others, on the side that all face.
fn equal_angles(ways : Array[@values.Vec3]) -> @values.Vec3? {
  guard unit(ways[0]) is Some(a) &&
    unit(ways[1]) is Some(b) &&
    unit(ways[2]) is Some(c) else {
    return None
  }
  let sum = a.cross(b) + b.cross(c) + c.cross(a)
  let side = a.dot(b.cross(c))
  if side > 0.0 {
    unit(sum)
  } else if side < 0.0 {
    unit(sum.scale(-1.0))
  } else {
    None
  }
}

///|
/// Whether the normal stays on the side that `way` points to.
fn separated_along(
  normal : Normal,
  way : @values.Vec3,
  corners : Array[Bool],
  work : Work,
) -> Bool raise CapError {
  let (x, y, z) = (normal[0], normal[1], normal[2])
  work.spend(x.values.length())
  Poly::new(
    x.degree,
    x.values.mapi((i, a) => {
      a.scale(way.x).add(y.values[i].scale(way.y)).add(z.values[i].scale(way.z))
    }),
  ).positive(corners)
}

///|
/// A part of a tile still to be proved.
priv struct Part {
  normal : Normal
  /// The corners where the normal may be exactly zero.
  zeros : Array[Bool]
  /// The corners that are corners of the patch.
  original : Array[Bool]
  /// How often it was halved along u and v, and what its limit is held against.
  halved : (Int32, Int32)
  depth : Int32
}

///|
/// Whether the normal of a part stays on one side of some plane.
fn separated(
  normal : Normal,
  corners : Array[Bool],
  work : Work,
) -> Bool? raise CapError {
  let center = normal.map(p => p.middle(work).midpoint())
  let toward = @values.vec3(center[0], center[1], center[2])
  if !toward.is_finite() || center.all(x => x == 0.0) {
    return None
  }
  if separated_along(normal, toward, corners, work) {
    return Some(true)
  }
  for p in normal {
    work.spend(3 * p.values.length())
    if p.positive(corners) ||
      Poly::new(p.degree, p.values.map(x => x.scale(-1.0))).positive(corners) {
      return Some(true)
    }
  }
  // Beside a corner with next to no normal, that turns from the corner inwards faster than halving
  // follows; a way at equal angles from three corners may still separate it.
  let ends = normal[0]
    .corners()
    .map(c => {
      let at = (i : Int32) => normal[i].at(c.0, c.1).midpoint()
      @values.vec3(at(0), at(1), at(2))
    })
  for t in [[0, 1, 2], [1, 2, 3], [0, 2, 3], [0, 1, 3]] {
    if equal_angles(t.map(i => ends[i])) is Some(way) &&
      separated_along(normal, way, corners, work) {
      return Some(true)
    }
  }
  Some(false)
}

///|
fn prove_normal(
  normal : Normal,
  zeros : Array[Bool],
  original : Array[Bool],
  work : Work,
) -> Bool raise CapError {
  let stack : Array[Part] = [
    { normal, zeros, original, halved: (0, 0), depth: 0, },
  ]
  while stack.pop() is Some(part) {
    work.spend(1)
    match separated(part.normal, part.zeros, work) {
      None => return false
      Some(true) => continue
      Some(false) => ()
    }
    let at_corner = part.original.contains(true)
    if part.depth >= (if at_corner { MAX_CORNER_DEPTH } else { MAX_DEPTH }) {
      return false
    }
    let (along_u, along_v) = part.halved
    // Past the usual depth a part at a corner shrinks onto it, not along a side.
    let axis = if at_corner && part.depth >= MAX_DEPTH && along_u != along_v {
      if along_v < along_u {
        1
      } else {
        0
      }
    } else {
      split_axis(part.normal)
    }
    let halved = if axis == 0 {
      (along_u + 1, along_v)
    } else {
      (along_u, along_v + 1)
    }
    let halves = part.normal.map(p => p.halves(axis, work))
    let of_half = (flags : Array[Bool], second : Bool) => {
      flags.mapi((i, on) => {
        on && ((if axis == 0 { i % 2 } else { i / 2 }) == 1) == second
      })
    }
    for second in [true, false] {
      let original = of_half(part.original, second)
      stack.push({
        normal: halves.map(h => if second { h.1 } else { h.0 }),
        zeros: of_half(part.zeros, second),
        original,
        halved,
        depth: if at_corner && !original.contains(true) {
          @cmp.minimum(part.depth + 1, MAX_DEPTH - BESIDE_CORNER)
        } else {
          part.depth + 1
        },
      })
    }
  }
  true
}

///|
/// Whether the normals of two tiles face the same way along the side between them.
fn prove_seam(
  a : Normal,
  b : Normal,
  axis : Int32,
  work : Work,
) -> Bool raise CapError {
  let terms = a.mapi((i, p) => {
    p.boundary(axis, true).times(b[i].boundary(axis, false), work)
  })
  let stack = [
    (
      Poly::new(
        terms[0].degree,
        terms[0].values.mapi((i, x) => {
          x.add(terms[1].values[i]).add(terms[2].values[i])
        }),
      ),
      0,
    ),
  ]
  while stack.pop() is Some((poly, depth)) {
    work.spend(1)
    if poly.values.all(x => x.is_finite() && x.lo > 0.0) {
      continue
    }
    if depth >= MAX_DEPTH {
      return false
    }
    let (x, y) = poly.halves(0, work)
    stack.push((x, depth + 1))
    stack.push((y, depth + 1))
  }
  true
}

///|
/// The four homogeneous coordinates of a point.
type Control = Array[@geom.Interval]

///|
/// Lines of points with every knot inside put in until each span has points of its own; how many
/// spans that makes.
fn spans(
  knots : ArrayView[Double],
  lines : Array[Array[Control]],
  degree : Int32,
  work : Work,
) -> Int32 raise CapError {
  let own = knots.to_owned()
  let (low, high) = (own[0], own[own.length() - 1])
  let inside = own.filter(k => k > low && k < high)
  inside.dedup()
  for knot in inside {
    let mut count = own.iter().filter(k => k == knot).count()
    while count < degree {
      let span = own.search_by(k => k > knot).unwrap_or(own.length()) - 1
      let first = span + 1 - degree
      if lines.length() * (lines[0].length() + 1) > MAX_CONTROLS {
        refuse("invalid regularity control grid")
      }
      work.spend(12 * lines.length() * (lines[0].length() + 1) + own.length())
      let shares = Array::makei(degree, i => {
        let (from, to) = (own[first + i], own[first + i + degree])
        if knot == from {
          @geom.interval_zero
        } else if knot == to {
          @geom.Interval::point(1.0)
        } else {
          let at = @geom.Interval::point(from)
          @geom.Interval::point(knot)
          .sub(at)
          .div(@geom.Interval::point(to).sub(at))
          .intersect(@geom.interval_unit)
          .unwrap_or(@geom.interval_unit)
        }
      })
      for l, line in lines {
        lines[l] = Array::makei(line.length() + 1, i => {
          if i + degree <= span {
            line[i]
          } else if i > span {
            line[i - 1]
          } else {
            let share = shares[i - first]
            let rest = @geom.Interval::point(1.0).sub(share)
            line[i - 1].mapi((k, before) => {
              let after = line[i][k]
              let hull = before.hull(after)
              before
              .mul(rest)
              .add(after.mul(share))
              .intersect(hull)
              .unwrap_or(hull)
            })
          }
        })
      }
      own.insert(span + 1, knot)
      count += 1
    }
  }
  inside.length() + 1
}

///|
/// Whether a rational patch is proved to fold nowhere. `false` also where the proof doesn't come to an
/// end within its limits.
fn certify(
  degree : (Int32, Int32),
  knots : (ArrayView[Double], ArrayView[Double]),
  size : (Int32, Int32),
  controls : ArrayView[@geom.HPoint],
) -> Bool raise CapError {
  let (nu, nv) = size
  if nu < 2 ||
    nv < 2 ||
    nu.to_int64() * nv.to_int64() != controls.length().to_int64() ||
    controls.length() > MAX_CONTROLS ||
    controls
    .iter()
    .any(p => {
      !(p.x.is_finite() && p.y.is_finite() && p.z.is_finite()) ||
      !p.w.is_finite() ||
      !(p.w > 0.0)
    }) {
    refuse("invalid regularity tensor")
  }
  for axis in [(knots.0, nu, degree.0), (knots.1, nv, degree.1)] {
    let (own, _) = @nurbs.clamped_validate(
      axis.0,
      axis.1,
      Ref(MAX_WORK.to_int64()),
    ) catch {
      _ => refuse("invalid regularity space")
    }
    if own != axis.2 {
      refuse("regularity tensor degree mismatch")
    }
  }
  let work = { left: MAX_WORK, }
  let (p, q) = degree
  let point = @geom.Interval::point
  // First along u, then along v.
  let rows = Array::makei(nv, j => {
    Array::makei(nu, i => {
      let h = controls[i + nu * j]
      [point(h.x), point(h.y), point(h.z), point(h.w)]
    })
  })
  let us = spans(knots.0, rows, p, work)
  let columns = Array::makei(rows[0].length(), i => rows.map(row => row[i]))
  let vs = spans(knots.1, columns, q, work)
  if us.to_int64() * vs.to_int64() > MAX_CONTROLS.to_int64() ||
    us.to_int64() * vs.to_int64() * (p * q).to_int64() > MAX_CONTROLS.to_int64() {
    refuse("regularity native grid tile limit")
  }
  let exact = [(false, false), (true, false), (false, true), (true, true)].map(c => {
    let (right, top) = c
    let i = if right { nu - 1 } else { 0 }
    let j = if top { nv - 1 } else { 0 }
    let beside = controls[(if right { i - 1 } else { i + 1 }) + nu * j]
    let above = controls[i + nu * (if top { j - 1 } else { j + 1 })]
    corner_normal(controls[i + nu * j], beside, above, degree, right != top)
  })
  let normals = []
  for j in 0..<vs {
    for i in 0..<us {
      let position = Array::makei(4, k => {
        Poly::new(
          degree,
          Array::makei((p + 1) * (q + 1), at => {
            columns[i * p + at % (p + 1)][j * q + at / (p + 1)][k]
          }),
        )
      })
      if position[3].values.any(w => w.lo <= 0.0) {
        return false
      }
      let normal = reduced_normal(position, work)
      let original = [
        i == 0 && j == 0,
        i + 1 == us && j == 0,
        i == 0 && j + 1 == vs,
        i + 1 == us && j + 1 == vs,
      ]
      let zeros = original.mapi((k, on) => on && exact[k] is Some((_, true)))
      for k, on in original {
        guard on && exact[k] is Some((bounds, _)) else { continue }
        for axis, poly in normal {
          let (u, v) = poly.corners()[k]
          let at = u + (poly.degree.0 + 1) * v
          guard poly.values[at].intersect(bounds[axis]) is Some(both) else {
            refuse("regularity exact corner bounds disagree")
          }
          poly.values[at] = both
        }
      }
      if !prove_normal(normal, zeros, original, work) {
        return false
      }
      normals.push(normal)
    }
  }
  for j in 0..<vs {
    for i in 0..<us {
      let own = normals[i + us * j]
      if i + 1 < us && !prove_seam(own, normals[i + 1 + us * j], 0, work) {
        return false
      }
      if j + 1 < vs && !prove_seam(own, normals[i + us * (j + 1)], 1, work) {
        return false
      }
    }
  }
  true
}
