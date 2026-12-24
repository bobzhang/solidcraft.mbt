// The loop of a patch as the three or four sides of one tensor patch, and the bilinearly blended
// Coons patch on them. Ported from crates/geom/src/fill_iso.rs (`IsoEdge`, `loop_sides`,
// `side_curve`, `compatible`, `corner_scales`, `Quilt::new`) and `coons` of
// solidcore/crates/solidcore-nurbs/src/form_fill.rs. Left out: loops with fewer than three
// corners (the original's ring of five patches) and with more than four (its patches about a
// centre).

///|
/// Breaks closer than this, on `[0, 1]`, are one break.
const BREAK_TOL : Double = 1.0e-12

///|
/// How far, relative to one, the corners' weights may disagree once the edges are scaled.
const WEIGHT_TOL : Double = 1.0e-9

///|
/// A curve on `[0, 1]`.
priv struct FillCurve {
  space : @nurbs.Space
  points : Array[@geom.HPoint]
}

///|
/// A stretch of a side: edge `edge` whole, over its parameters `range`, on the fraction `at` of
/// the side.
priv struct SidePiece {
  edge : Int32
  range : (Double, Double)
  at : (Double, Double)
}

///|
fn[T] in_space(
  run : () -> T raise @nurbs.SpaceRefusal,
) -> T raise SurfacesError {
  run() catch {
    _ => raise NotCovered("the space of a patch's curves")
  }
}

///|
fn scaled_point(h : @geom.HPoint, k : Double) -> @geom.HPoint {
  { x: h.x * k, y: h.y * k, z: h.z * k, w: h.w * k, }
}

///|
/// The unit tangent of an edge at `t`, `None` where it stops.
fn Form::tangent(self : Form, t : Double) -> @values.Vec3? raise SurfacesError {
  let (_, d) = curve_at(self.curve(), t)
  let l = d.len()
  if l > 1.0e-12 && l.is_finite() {
    Some(d.scale(1.0 / l))
  } else {
    None
  }
}

///|
fn Form::domain(self : Form) -> (Double, Double) raise SurfacesError {
  let p = self.degree()
  (at(self.knots, p), at(self.knots, self.points.length()))
}

///|
/// The curve of degree `p` on its interval carried onto `[0, 1]`, run backwards when `reverse`.
fn on_unit(
  p : Int32,
  knots : Array[Double],
  points : Array[@geom.HPoint],
  range : (Double, Double),
  reverse : Bool,
) -> FillCurve raise SurfacesError {
  let (a, b) = range
  let knots = knots.map(k => {
    if reverse {
      (b - k) / (b - a)
    } else {
      (k - a) / (b - a)
    }
  })
  let points = points.copy()
  if reverse {
    knots.rev_in_place()
    points.rev_in_place()
  }
  let n = knots.length()
  for i in 0..<=p.min(n - 1) {
    knots[i] = 0.0
    knots[n - 1 - i] = 1.0
  }
  { space: in_space(() => @nurbs.Space::new(p, knots)), points, }
}

///|
/// The distinct knots of a space.
fn breaks_of(s : @nurbs.Space) -> Array[Double] {
  distinct(s.knots().to_owned())
}

///|
/// The distinct knots inside a space's domain and how often each is repeated.
fn interior_knots(s : @nurbs.Space) -> Array[(Double, Int32)] {
  let (a, b) = s.domain()
  let out : Array[(Double, Int32)] = []
  for k in s.knots() {
    if k > a && k < b {
      match out.last() {
        Some((x, m)) if x == k => out[out.length() - 1] = (x, m + 1)
        _ => out.push((k, 1))
      }
    }
  }
  out
}

///|
/// The parameters at which a space's splines reproduce a linear function.
fn greville_of(s : @nurbs.Space) -> Array[Double] {
  let p = s.degree()
  let k = s.knots()
  Array::makei(s.count(), i => {
    let mut sum = 0.0
    for r in 1..<=p {
      sum += k[i + r]
    }
    sum / p.to_double()
  })
}

///|
/// The control points in `to` of a curve of `from`, which `to` contains.
fn carried_into(
  from : @nurbs.Space,
  points : Array[@geom.HPoint],
  to : @nurbs.Space,
) -> Array[@geom.HPoint] raise SurfacesError {
  let conds : Array[@nurbs.Cond] = greville_of(to).map(t => { t, der: 0, })
  let out = in_space(() => {
    let data = conds.map(c => from.eval(points, c.t, 0))
    @nurbs.Interpolant::new(to, conds).fit(data)
  })
  if out.length() > 0 {
    out[0] = at(points, 0)
    out[out.length() - 1] = at(points, points.length() - 1)
  }
  out
}

///|
/// One space holding every curve, of degree `degree` (at least each curve's), and each curve's
/// control points there. Each break of a curve keeps that curve's continuity there; the breaks
/// `extra` adds are simple knots.
fn compatible(
  curves : Array[FillCurve],
  extra : Array[Double],
  degree : Int32,
) -> (@nurbs.Space, Array[Array[@geom.HPoint]]) raise SurfacesError {
  let mut q = degree
  for c in curves {
    q = q.max(c.space.degree())
  }
  let need : Array[(Double, Int32)] = []
  for c in curves {
    let p = c.space.degree()
    for item in interior_knots(c.space) {
      let (x, m) = item
      let k = (m + q - p).min(q)
      match need.search_by(y => (y.0 - x).abs() <= BREAK_TOL) {
        Some(i) => need[i] = (need[i].0, need[i].1.max(k))
        None => need.push((x, k))
      }
    }
  }
  for i, item in need {
    for b in extra {
      if (b - item.0).abs() <= BREAK_TOL {
        need[i] = (b, item.1)
        break
      }
    }
  }
  need.sort_by((a, b) => a.0.compare(b.0))
  let kept : Array[(Double, Int32)] = []
  for item in need {
    match kept.last() {
      Some((x, m)) if x == item.0 =>
        kept[kept.length() - 1] = (x, m.max(item.1))
      _ => kept.push(item)
    }
  }
  let knots = Array::make(q + 1, 0.0)
  for item in kept {
    for _ in 0..<item.1 {
      knots.push(item.0)
    }
  }
  for _ in 0..<=q {
    knots.push(1.0)
  }
  let target = in_space(() => @nurbs.Space::new(q, knots).refined(extra))
  let rows = curves.map(c => {
    // Its knots within the tolerance of the space's moved onto them.
    let knots = c.space
      .knots()
      .to_owned()
      .map(k => {
        for item in kept {
          if (item.0 - k).abs() <= BREAK_TOL {
            return item.0
          }
        }
        k
      })
    let from = in_space(() => @nurbs.Space::new(c.space.degree(), knots))
    carried_into(from, c.points, target)
  })
  (target, rows)
}

///|
/// The region's sides: the chains of edges between the loop's corners (where it turns by more
/// than `corner_turn`), the first starting at a corner. `None` with fewer than three corners.
fn loop_sides(
  edges : Array[Form],
  corner_turn : Double,
) -> Array[Array[SidePiece]]? raise SurfacesError {
  let n = edges.length()
  let corners = []
  for k in 0..<n {
    let a = at(edges, (k + n - 1) % n)
    let b = at(edges, k)
    let corner = match (a.tangent(a.domain().1), b.tangent(b.domain().0)) {
      (Some(x), Some(y)) => x.dot(y) < @det.cos(corner_turn)
      _ => true
    }
    if corner {
      corners.push(k)
    }
  }
  if corners.length() < 3 {
    return None
  }
  // Each edge's share of its side: the length of its control polygon.
  let length = (k : Int32) => {
    let e = at(edges, k)
    let mut sum = 0.0
    for i in 1..<e.points.length() {
      sum += plain(e.points[i - 1]).dist(plain(e.points[i]))
    }
    fmax(sum, 2.2250738585072014e-308)
  }
  let sides = []
  for c, first in corners {
    let next = at(corners, (c + 1) % corners.length())
    let count = (next + n - first - 1) % n + 1
    let mut total = 0.0
    for i in 0..<count {
      total += length((first + i) % n)
    }
    let mut from = 0.0
    let side = []
    for i in 0..<count {
      let edge = (first + i) % n
      let to = if i + 1 == count { 1.0 } else { from + length(edge) / total }
      side.push({ edge, range: at(edges, edge).domain(), at: (from, to), })
      from = to
    }
    sides.push(side)
  }
  Some(sides)
}

///|
/// The constants each edge's homogeneous points are scaled by so that the weights at every corner
/// of the loop agree.
fn corner_scales(edges : Array[Form]) -> Array[Double] raise SurfacesError {
  let first = (e : Form) => at(e.points, 0).w
  let last = (e : Form) => at(e.points, e.points.length() - 1).w
  let scales = []
  let mut c = 1.0 / first(at(edges, 0))
  for k, e in edges {
    if k > 0 {
      c *= last(edges[k - 1]) / first(e)
    }
    scales.push(c)
  }
  let closing = last(at(edges, edges.length() - 1)) *
    at(scales, scales.length() - 1)
  guard closing.is_finite() && (closing - 1.0).abs() <= WEIGHT_TOL else {
    raise Refused(
      "not supported yet: a patch on rational edges whose weights at the loop's corners cannot be made to agree (their end-to-start ratios round the loop multiply to more or less than one)",
    )
  }
  scales
}

///|
/// A side as one curve on `[0, 1]`: its edges carried into the side's degree and laid on their
/// stretches, joined at knots of full multiplicity.
fn side_curve(
  edges : Array[Form],
  scales : Array[Double],
  side : Array[SidePiece],
) -> FillCurve raise SurfacesError {
  let parts = []
  let mut q = 1
  for sp in side {
    let e = at(edges, sp.edge)
    let k = at(scales, sp.edge)
    let part = on_unit(
      e.degree(),
      e.knots,
      e.points.map(h => scaled_point(h, k)),
      sp.range,
      false,
    )
    q = q.max(part.space.degree())
    parts.push(part)
  }
  let knots = Array::make(q + 1, 0.0)
  let points = []
  for i, part in parts {
    let (space, rows) = compatible([part], [], q)
    let (a, b) = at(side, i).at
    let own = space.knots()
    for j in (q + 1)..<space.count() {
      knots.push(a + (b - a) * own[j])
    }
    for j, p in at(rows, 0) {
      // The joint's point is the piece before's last.
      if i == 0 || j > 0 {
        points.push(p)
      }
    }
    for _ in 0..<(if i + 1 == side.length() { q + 1 } else { q }) {
      knots.push(b)
    }
  }
  { space: in_space(() => @nurbs.Space::new(q, knots)), points, }
}

///|
/// The tensor patch of the fill, control point `(i, j)` (i along u) at `i + cu j`.
priv struct FillPatch {
  u : @nurbs.Space
  v : @nurbs.Space
  basis : FillBasis
  net : Array[@values.Vec3]
  /// The patch collapses along `u = 0` (a loop of three sides).
  pole : Bool
}

///|
fn FillPatch::space(self : FillPatch, d : Int32) -> @nurbs.Space {
  if d == 0 {
    self.u
  } else {
    self.v
  }
}

///|
/// The Coons patch of the loop's three or four sides, at degree `degree` (at least) in spaces
/// refined by the breaks `extra`.
fn start_patch(
  edges : Array[Form],
  sides : Array[Array[SidePiece]],
  extra : (Array[Double], Array[Double]),
  degree : Int32,
) -> FillPatch raise SurfacesError {
  let n = sides.length()
  let scales = corner_scales(edges)
  // Sides 2 and 3 run back along their rows.
  let curves = sides.mapi((k, side) => {
    let c = side_curve(edges, scales, side)
    if k >= 2 {
      on_unit(
        c.space.degree(),
        c.space.knots().to_owned(),
        c.points,
        (0.0, 1.0),
        true,
      )
    } else {
      c
    }
  })
  let pole = n == 3
  if pole {
    let p = at(at(curves, 0).points, 0)
    curves.push({
      space: in_space(() => @nurbs.Space::polynomial(1, 0.0, 1.0)),
      points: [p, p],
    })
  }
  let (u, across) = compatible([at(curves, 0), at(curves, 2)], extra.0, degree)
  let (v, up) = compatible([at(curves, 3), at(curves, 1)], extra.1, degree)
  let (bottom, top) = (at(across, 0), at(across, 1))
  let (left, right) = (at(up, 0), at(up, 1))
  let gu = greville_of(u)
  let gv = greville_of(v)
  let (cu, cv) = (gu.length(), gv.length())
  let (p00, p10) = (at(bottom, 0), at(bottom, cu - 1))
  let (p01, p11) = (at(top, 0), at(top, cu - 1))
  for
    pair in [
      (p00, at(left, 0)),
      (p10, at(right, 0)),
      (p01, at(left, cv - 1)),
      (p11, at(right, cv - 1)),
    ] {
    let (a, b) = pair
    guard plain(a).dist(plain(b)) <= 1.0e-9 &&
      (a.w - b.w).abs() <= 256.0 * 2.220446049250313e-16 * fmax(a.w, b.w) else {
      raise NotCovered("a loop whose edges don't meet at its corners")
    }
  }
  let blend = (a : @geom.HPoint, b : @geom.HPoint, t : Double) => {
    let s = 1.0 - t
    (
      {
        x: a.x * s + b.x * t,
        y: a.y * s + b.y * t,
        z: a.z * s + b.z * t,
        w: a.w * s + b.w * t,
      } : @geom.HPoint)
  }
  let net = []
  let weights = []
  for j, y in gv {
    for i, x in gu {
      let h : @geom.HPoint = if j == 0 {
        at(bottom, i)
      } else if j + 1 == cv {
        at(top, i)
      } else if i == 0 {
        at(left, j)
      } else if i + 1 == cu {
        at(right, j)
      } else {
        let a = blend(at(bottom, i), at(top, i), y)
        let b = blend(at(left, j), at(right, j), x)
        let c = blend(blend(p00, p10, x), blend(p01, p11, x), y)
        {
          x: a.x + b.x - c.x,
          y: a.y + b.y - c.y,
          z: a.z + b.z - c.z,
          w: a.w + b.w - c.w,
        }
      }
      guard h.w > 2.2250738585072014e-308 &&
        h.w.is_finite() &&
        plain(h).is_finite() else {
        raise Refused(
          "not supported yet: a rational Coons patch needs positive finite weights",
        )
      }
      net.push(plain(h))
      weights.push(h.w)
    }
  }
  let basis = FillBasis::new(
    FillAxis::new(u.degree(), u.knots().to_owned()),
    FillAxis::new(v.degree(), v.knots().to_owned()),
    weights,
  )
  { u, v, basis, net, pole, }
}

///|
fn FillPatch::counts(self : FillPatch) -> (Int32, Int32) {
  (self.basis.u.count, self.basis.v.count)
}

///|
fn FillPatch::eval(
  self : FillPatch,
  uv : @values.Vec2,
  du : Int32,
  dv : Int32,
) -> @values.Vec3 raise SurfacesError {
  self.basis.apply(self.net, self.basis.row(uv, (du, dv)))
}

///|
fn FillPatch::normal(
  self : FillPatch,
  uv : @values.Vec2,
) -> @values.Vec3? raise SurfacesError {
  self.basis.normal(self.net, uv)
}

///|
fn FillPatch::surface(self : FillPatch) -> @brep.Surface {
  let (cu, cv) = self.counts()
  let u_knots = self.basis.u.knots
  let v_knots = self.basis.v.knots
  if self.basis.rational {
    RationalSpline(
      u_knots~,
      v_knots~,
      homogeneous=Array::makei(cu, i => {
        Array::makei(cv, j => {
          hp(self.net[i + cu * j], self.basis.weights[i + cu * j])
        })
      }),
    )
  } else {
    Spline(
      u_knots~,
      v_knots~,
      points=Array::makei(cu, i => Array::makei(cv, j => self.net[i + cu * j])),
    )
  }
}
