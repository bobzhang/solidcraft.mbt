// New in this port, not ported: the volume and area of a face that covers the whole rectangle
// of its parameters, as the walls of sweeps and coils do: the same integrals as `measure.mbt`
// takes along the loop, with the spline's basis worked out once for each row of points.

///|
let gauss_2 : ReadOnlyArray[(Double, Double)] = [(0.57735026918962573, 1.0)]

///|
let gauss_4 : ReadOnlyArray[(Double, Double)] = [
  (0.33998104358485626, 0.65214515486254609),
  (0.86113631159405257, 0.34785484513745385),
]

///|
let gauss_6 : ReadOnlyArray[(Double, Double)] = [
  (0.23861918608319693, 0.46791393457269104),
  (0.66120938646626448, 0.36076157304813861),
  (0.93246951420315205, 0.17132449237917036),
]

///|
/// The rectangle a loop runs round, and whether it does so counter-clockwise: `None` when it
/// is anything else. Every pcurve must keep to one side.
fn whole_rectangle(
  uses : Array[DUse],
  draft : Draft,
) -> ((Double, Double), (Double, Double), Bool)? raise DressError {
  let ends : Array[(@values.Vec2, @values.Vec2)] = []
  for q in uses {
    guard q.pcurve is Spline(points~, knots~) &&
      points.length() == 2 &&
      knots.length() == 4 else {
      return None
    }
    let (t0, t1) = at(draft.edges, q.edge).interval
    let (p, _) = pcurve_at(q.pcurve, t0)
    let (r, _) = pcurve_at(q.pcurve, t1)
    ends.push(if q.forward { (p, r) } else { (r, p) })
  }
  guard ends.length() >= 3 else { return None }
  let first = at(ends, 0).0
  let mut u0 = first.x
  let mut u1 = first.x
  let mut v0 = first.y
  let mut v1 = first.y
  let mut twice = 0.0
  for i, e in ends {
    for p in [e.0, e.1] {
      u0 = fmin(u0, p.x)
      u1 = fmax(u1, p.x)
      v0 = fmin(v0, p.y)
      v1 = fmax(v1, p.y)
    }
    let next = at(ends, (i + 1) % ends.length()).0
    twice += e.0.x * e.1.y - e.1.x * e.0.y
    twice += e.1.x * next.y - next.x * e.1.y
  }
  let area = (u1 - u0) * (v1 - v0)
  guard area > 0.0 && (twice.abs() - 2.0 * area).abs() <= 1.0e-9 * area else {
    return None
  }
  let near_u = 1.0e-9 * (u1 - u0)
  let near_v = 1.0e-9 * (v1 - v0)
  for e in ends {
    let on = (a : Double, b : Double, side : Double, near : Double) => {
      (a - side).abs() <= near && (b - side).abs() <= near
    }
    guard on(e.0.x, e.1.x, u0, near_u) ||
      on(e.0.x, e.1.x, u1, near_u) ||
      on(e.0.y, e.1.y, v0, near_v) ||
      on(e.0.y, e.1.y, v1, near_v) else {
      return None
    }
  }
  Some(((u0, u1), (v0, v1), twice > 0.0))
}

///|
/// A row of points in one parameter, with the basis at each.
priv struct Nodes {
  weights : Array[Double]
  first : Array[Int32]
  values : Array[Array[Double]]
  slopes : Array[Array[Double]]
}

///|
/// The Gauss points of every knot span in [a, b]: fewer to a span where there are many.
fn nodes_of(
  knots : Array[Double],
  count : Int32,
  breaks : Array[Double],
  a : Double,
  b : Double,
  coarse : Bool,
) -> Nodes raise DressError {
  let cuts = cut_at(a, b, breaks)
  let spans = cuts.length() - 1
  let rule = if coarse {
    if spans > 128 {
      gauss_2
    } else if spans > 32 {
      gauss_4
    } else {
      gauss_6
    }
  } else if spans > 128 {
    gauss_4
  } else {
    gauss_16
  }
  let out : Nodes = { weights: [], first: [], values: [], slopes: [], }
  for i in 1..<cuts.length() {
    let mid = 0.5 * (at(cuts, i - 1) + at(cuts, i))
    let half = 0.5 * (at(cuts, i) - at(cuts, i - 1))
    for node in rule {
      for side in [-1.0, 1.0] {
        let (first, values, slopes) = basis(
          knots,
          count,
          mid + side * half * node.0,
        )
        guard first >= 0 &&
          first + values.length() <= count &&
          slopes.length() == values.length() else {
          raise Broken("a spline whose knots don't fit its points")
        }
        out.weights.push(half * node.1)
        out.first.push(first)
        out.values.push(values)
        out.slopes.push(slopes)
      }
    }
  }
  out
}

///|
/// Three times the volume about `about` under a whole spline surface, and its area; the normal
/// is that of u before v.
fn tensor_measure(
  u_knots : Array[Double],
  v_knots : Array[Double],
  net : Array[Array[@geom.HPoint]],
  breaks : (Array[Double], Array[Double]),
  box : ((Double, Double), (Double, Double)),
  about : @values.Vec3,
  coarse : Bool,
) -> (Double, Double) raise DressError {
  let rows = net.length()
  let columns = at(net, 0).length()
  // the net as plain numbers about `about`: x, y, z, w
  let flat = FixedArray::make(rows * columns * 4, 0.0)
  for i, row in net {
    guard row.length() == columns else {
      raise Broken("a spline net with rows of unlike length")
    }
    for j, h in row {
      let k = (i * columns + j) * 4
      flat[k] = h.x - about.x * h.w
      flat[k + 1] = h.y - about.y * h.w
      flat[k + 2] = h.z - about.z * h.w
      flat[k + 3] = h.w
    }
  }
  let us = nodes_of(u_knots, rows, breaks.0, box.0.0, box.0.1, coarse)
  let vs = nodes_of(v_knots, columns, breaks.1, box.1.0, box.1.1, coarse)
  let line = FixedArray::make(columns * 4, 0.0)
  let slope = FixedArray::make(columns * 4, 0.0)
  let mut volume = 0.0
  let mut area = 0.0
  for a, wa in us.weights {
    line.fill(0.0)
    slope.fill(0.0)
    let first = us.first[a]
    let du = us.slopes[a]
    for i, n in us.values[a] {
      let d = du[i]
      let from = (first + i) * columns * 4
      for k in 0..<(columns * 4) {
        let x = flat[from + k]
        line[k] = line[k] + n * x
        slope[k] = slope[k] + d * x
      }
    }
    for b, wb in vs.weights {
      let mut x = 0.0
      let mut y = 0.0
      let mut z = 0.0
      let mut w = 0.0
      let mut xu = 0.0
      let mut yu = 0.0
      let mut zu = 0.0
      let mut wu = 0.0
      let mut xv = 0.0
      let mut yv = 0.0
      let mut zv = 0.0
      let mut wv = 0.0
      let from = vs.first[b]
      let dv = vs.slopes[b]
      for j, n in vs.values[b] {
        let d = dv[j]
        let k = (from + j) * 4
        let (px, py, pz, pw) = (line[k], line[k + 1], line[k + 2], line[k + 3])
        x += n * px
        y += n * py
        z += n * pz
        w += n * pw
        xv += d * px
        yv += d * py
        zv += d * pz
        wv += d * pw
        xu += n * slope[k]
        yu += n * slope[k + 1]
        zu += n * slope[k + 2]
        wu += n * slope[k + 3]
      }
      // the point, and the derivatives of x / w
      let r = 1.0 / w
      x = x * r
      y = y * r
      z = z * r
      xu = (xu - x * wu) * r
      yu = (yu - y * wu) * r
      zu = (zu - z * wu) * r
      xv = (xv - x * wv) * r
      yv = (yv - y * wv) * r
      zv = (zv - z * wv) * r
      let nx = yu * zv - zu * yv
      let ny = zu * xv - xu * zv
      let nz = xu * yv - yu * xv
      let weight = wa * wb
      volume += weight * (x * nx + y * ny + z * nz)
      area += weight * (nx * nx + ny * ny + nz * nz).sqrt()
    }
  }
  (volume, area)
}
