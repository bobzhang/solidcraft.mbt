// Ported from solidcore-sweep sweep/loft_rails/warp.rs (`warp_station`, `tangent_anchors`,
// `solve`, `refine_column`): the warp of a loft's station guided by three or more rails.
//
// One affine move across the station's plane fits the rails best (exact for three), and what is
// left is taken up by a smooth field of inverse multiquadrics about the guided points, solved
// through the curves, not their control points.

///|
/// Spans each curve of a loft along three or more rails is given before its stations are warped.
const WARP_SPANS : Int32 = 8

///|
/// The curve with its control points at `points`, its weights as they are.
fn with_points(
  c : @nurbs.CurveN,
  points : Array[@values.Vec3],
) -> @nurbs.CurveN {
  {
    ..c,
    ctrl: c.ctrl.mapi((i, h) => {
      let p = points[i]
      [p.x * h[3], p.y * h[3], p.z * h[3], h[3]]
    }),
  }
}

///|
/// The points of a station at the places `gs`.
fn at_places(
  station : Array[@nurbs.CurveN],
  gs : Array[Double],
) -> Array[@values.Vec3] raise LoftError {
  let out : Array[@values.Vec3] = []
  for g in gs {
    out.push(place_point(station, g))
  }
  out
}

///|
/// `station` moved so that its points guided by three or more rails (`pairs`: each guided point,
/// at the place `gs`, with its rail's point) land on the rails. `normal` is the station's plane's
/// unit normal and `size` the loft's size. `leaning` counts each guided point's part along the
/// normal twice, as lofts saved before that was mended keep it.
fn warp_station(
  station : Array[@nurbs.CurveN],
  gs : Array[Double],
  pairs : Array[(@values.Vec3, @values.Vec3)],
  normal : @values.Vec3,
  size : Double,
  leaning : Bool,
) -> Array[@nurbs.CurveN] raise LoftError {
  let n = pairs.length().to_double()
  let zero = v3(0.0, 0.0, 0.0)
  let mut a_sum = zero
  let mut q_sum = zero
  for x in pairs {
    a_sum = a_sum + x.0
    q_sum = q_sum + x.1
  }
  let a_mid = a_sum.scale(1.0 / n)
  let q_mid = q_sum.scale(1.0 / n)
  // two directions across the station's plane
  let seed = if normal.x.abs() < 0.9 {
    v3(1.0, 0.0, 0.0)
  } else {
    v3(0.0, 1.0, 0.0)
  }
  guard @geom.vector_unit(seed - normal.scale(seed.dot(normal))) is Some(e1) else {
    raise Failed("loft rails: a station's plane")
  }
  let e2 = normal.cross(e1)
  // Least squares for the images of e1 and e2.
  let mut ss = 0.0
  let mut st = 0.0
  let mut tt = 0.0
  let mut bs = zero
  let mut bt = zero
  for x in pairs {
    let (p, q) = x
    let d = p - a_mid
    let (s, t) = (d.dot(e1), d.dot(e2))
    ss = ss + s * s
    st = st + s * t
    tt = tt + t * t
    let across = if leaning {
      q - q_mid
    } else {
      q - q_mid - normal.scale(d.dot(normal))
    }
    bs = bs + across.scale(s)
    bt = bt + across.scale(t)
  }
  let det = ss * tt - st * st
  if !(det > 1.0e-10 * fmax((ss + tt) * (ss + tt), 1.0e-300)) {
    raise Invalid(
      "the guide rails meet the loft along one line: three or more rails have to surround it",
    )
  }
  let u = (bs.scale(tt) - bt.scale(st)).scale(1.0 / det)
  let v = (bt.scale(ss) - bs.scale(st)).scale(1.0 / det)
  let moved = station.map(c => {
    c.ctrl.map(h => {
      let d = space_point(h) - a_mid
      q_mid +
      u.scale(d.dot(e1)) +
      v.scale(d.dot(e2)) +
      normal.scale(d.dot(normal))
    })
  })
  let shaped = station.mapi((k, c) => with_points(c, moved[k]))
  // What the affine move leaves: each guided point's way still to its rail.
  let places = at_places(shaped, gs)
  let rest = pairs.mapi((i, x) => x.1 - places[i])
  let tiny = 1.0e-9 * fmax(size, 1.0e-9)
  if rest.iter().all(r => r.len() <= tiny) {
    return shaped
  }
  // The field's width: the mean distance from each guided point to its nearest other.
  let mut width = 0.0
  for i, p in places {
    let mut least = @double.infinity
    for j, q in places {
      if j != i {
        least = fmin(least, distance(p, q))
      }
    }
    width = width + least
  }
  let width = fmax(width / n, tiny)
  let c2 = width * width
  // A point beside a smooth joint takes the field's first-order part about the joint, so the
  // joint's three points stay in line and the station stays tangent there.
  let anchors = tangent_anchors(station, moved, tiny)
  let phi = (x : @values.Vec3, centre : @values.Vec3, anchor : @values.Vec3?) => {
    match anchor {
      None => {
        let d = distance(x, centre)
        1.0 / (d * d + c2).sqrt()
      }
      Some(a) => {
        let d = distance(a, centre)
        let r2 = d * d + c2
        (1.0 - (a - centre).dot(x - a) / r2) / r2.sqrt()
      }
    }
  }
  // Column k: how far each guided point moves for a unit weight on centre k.
  let rows : Array[Array[Double]] = places.map(_ => [])
  for centre in places {
    let field = station.mapi((k, c) => {
      with_points(
        c,
        moved[k].mapi((i, p) => v3(phi(p, centre, anchors[k][i]), 0.0, 0.0)),
      )
    })
    for i, p in at_places(field, gs) {
      rows[i].push(p.x)
    }
  }
  guard solved_rows(rows, rest) is Some(weights) else {
    raise Invalid("the guide rails are too close together to follow")
  }
  station.mapi((k, c) => {
    with_points(
      c,
      moved[k].mapi((i, p) => {
        let mut d = zero
        for j, centre in places {
          d = d + weights[j].scale(phi(p, centre, anchors[k][i]))
        }
        p + d
      }),
    )
  })
}

///|
/// For each control point the smooth joint it stands beside, if any: a point where the curves
/// are tangent but the parametrization is not smooth, either a knot of multiplicity equal to
/// the degree inside a curve or the shared end of two curves. A point beside two joints, or
/// itself a joint or a curve's end, has none.
fn tangent_anchors(
  station : Array[@nurbs.CurveN],
  points : Array[Array[@values.Vec3]],
  tiny : Double,
) -> Array[Array[@values.Vec3?]] {
  let anchors : Array[Array[@values.Vec3?]] = points.map(p => p.map(_ => None))
  let fixed = points.map(p => p.mapi((i, _) => i == 0 || i + 1 == p.length()))
  let used = points.map(p => p.map(_ => 0))
  // (curve, index) of a joint's point and of the points either side of it
  let joints : Array[((Int32, Int32), (Int32, Int32), (Int32, Int32))] = []
  for c, curve in station {
    let len = points[c].length()
    let p = curve.degree
    let mut j = p + 1
    while j < curve.knots.length() - (p + 1) {
      let u = curve.knots[j]
      let mut m = 0
      while j + m < curve.knots.length() && curve.knots[j + m] == u {
        m = m + 1
      }
      if m == p && j >= 2 && j < len {
        joints.push(((c, j - 2), (c, j - 1), (c, j)))
      }
      j = j + (if m > 1 { m } else { 1 })
    }
  }
  let n = points.length()
  for c in 0..<n {
    let next = (c + 1) % n
    let (a, b) = (points[c], points[next])
    if a.length() < 3 || b.length() < 3 {
      continue
    }
    if distance(a[a.length() - 1], b[0]) <= tiny {
      joints.push(((c, a.length() - 2), (c, a.length() - 1), (next, 1)))
    }
  }
  let smooth = joints.filter(j => {
    let l = points[j.0.0][j.0.1]
    let m = points[j.1.0][j.1.1]
    let r = points[j.2.0][j.2.1]
    let (u, v) = (m - l, r - m)
    let (lu, lv) = (u.len(), v.len())
    !(lu <= tiny ||
    lv <= tiny ||
    u.dot(v) <= 0.0 ||
    u.cross(v).len() > 1.0e-6 * lu * lv)
  })
  for j in smooth {
    fixed[j.1.0][j.1.1] = true
    for side in [j.0, j.2] {
      used[side.0][side.1] = used[side.0][side.1] + 1
    }
  }
  for j in smooth {
    for side in [j.0, j.2] {
      let (c, i) = side
      if used[c][i] == 1 && !fixed[c][i] {
        anchors[c][i] = Some(points[j.1.0][j.1.1])
      }
    }
  }
  anchors
}

///|
/// `m x = b` (each `b` a vector) by elimination with partial pivoting; `None` when `m` is
/// singular or not square.
fn solved_rows(
  m : Array[Array[Double]],
  b : Array[@values.Vec3],
) -> Array[@values.Vec3]? {
  let n = b.length()
  if m.length() != n || !m.iter().all(row => row.length() == n) {
    return None
  }
  let rows = m.map(r => r.copy())
  let rhs = b.copy()
  let mut scale = 0.0
  for row in rows {
    for x in row {
      scale = fmax(scale, x.abs())
    }
  }
  for c in 0..<n {
    let mut p = c
    for i in c..<n {
      if total_cmp(rows[i][c].abs(), rows[p][c].abs()) >= 0 {
        p = i
      }
    }
    rows.swap(c, p)
    rhs.swap(c, p)
    let pivot = rows[c][c]
    if !(pivot.abs() > 1.0e-12 * scale) {
      return None
    }
    for i in (c + 1)..<n {
      let f = rows[i][c] / pivot
      if f != 0.0 {
        for j in c..<n {
          rows[i][j] = rows[i][j] - f * rows[c][j]
        }
        rhs[i] = rhs[i] - rhs[c].scale(f)
      }
    }
  }
  let out = rhs.copy()
  for back in 0..<n {
    let r = n - 1 - back
    let mut acc = rhs[r]
    for k in 0..<back {
      acc = acc - out[n - 1 - k].scale(rows[r][n - 1 - k])
    }
    out[r] = acc.scale(1.0 / rows[r][r])
  }
  Some(out)
}

///|
/// A column's curves with more control points for a warp to move, refined together: the first
/// curve decides for all of them whether a straight line becomes a cubic and which knots are
/// inserted to give `spans` even spans. The points and parameters are unchanged.
fn refine_column(
  column : Array[@nurbs.CurveN],
  spans : Int32,
) -> Array[@nurbs.CurveN] raise LoftError {
  guard column.get(0) is Some(first) else { return [] }
  let raise_ = first.degree == 1 &&
    first.ctrl.length() == 2 &&
    first.ctrl.iter().all(h => (h[3] - 1.0).abs() < 1.0e-12)
  let curves : Array[@nurbs.CurveN] = []
  for c in column {
    curves.push(
      if raise_ && c.degree == 1 && c.ctrl.length() == 2 {
        let (t0, t1) = curve_range(c)
        let (a, b) = (space_point(c.ctrl[0]), space_point(c.ctrl[1]))
        {
          degree: 3,
          knots: [t0, t0, t0, t0, t1, t1, t1, t1],
          ctrl: Array::makei(4, i => {
            let p = a + (b - a).scale(i.to_double() / 3.0)
            [p.x, p.y, p.z, 1.0]
          }),
        }
      } else {
        c
      },
    )
  }
  let lead = curves[0]
  let (t0, t1) = curve_range(lead)
  let added : Array[Double] = []
  for i in 1..<spans {
    let u = t0 + (t1 - t0) * i.to_double() / spans.to_double()
    if !lead.knots.iter().any(k => (k - u).abs() <= 1.0e-12 * (1.0 + u.abs())) {
      added.push(u)
    }
  }
  let out : Array[@nurbs.CurveN] = []
  for c in curves {
    let mut made = of_curve_n(c)
    for u in added {
      let (knots, points) = insert_once(made.degree, made.knots, made.points, u)
      made = { ..made, knots, points, }
    }
    out.push(to_curve_n(made))
  }
  out
}
