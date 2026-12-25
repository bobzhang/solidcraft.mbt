// The corner of ridge_valley.mbt between rounds: a patch with three sides, the two rounds' own cross
// sections and the third edge's line, tangent to what lies beyond each. After `corner_blend_4`,
// `create_coons_srf`, `refine_to_spans` and `project_coons_side_rows` of solidcore-kernel
// (nurbs/b_spline_surface_n_lib/p2.rs, p1.rs) and the tangent field of curve/tangent_field.rs, as
// `create_corner_patch_3x2` of solidcore-blend uses them. The original fits its sides and fields to
// a tolerance and refines the patch until its sides are tangent, up to 64 spans each way; here it is
// interpolated on 64 spans at once.

///|
const PATCH_SPANS : Int32 = 64

///|
/// A side of the patch: a point and the derivative there, over 0..1.
priv struct PatchSide {
  at : (Double) -> (@values.Vec3, @values.Vec3) raise DressError
  /// A unit normal of the surface beyond it.
  normal : (Double) -> @values.Vec3 raise DressError
}

///|
/// Cubic Hermite functions: of the value at 0 and at 1, of the derivative at 0 and at 1.
fn hermite(t : Double) -> (Double, Double, Double, Double) {
  let s = 1.0 - t
  (s * s * (1.0 + 2.0 * t), t * t * (3.0 - 2.0 * t), t * s * s, -t * t * s)
}

///|
/// The derivative across a side: from `first` to `last` along a cosine, laid into the surface
/// beyond the side.
fn PatchSide::field(
  self : PatchSide,
  first : @values.Vec3,
  last : @values.Vec3,
  s : Double,
) -> @values.Vec3 raise DressError {
  if s <= 1.0e-8 {
    return first
  }
  if s >= 1.0 - 1.0e-8 {
    return last
  }
  let k = 0.5 * @det.cos(PI * s) + 0.5
  let v = first.scale(k) + last.scale(1.0 - k)
  let n = (self.normal)(s)
  v - n.scale(n.dot(v))
}

///|
/// The slopes of such a field at its two ends, by differences as in the original.
fn PatchSide::field_slopes(
  self : PatchSide,
  first : @values.Vec3,
  last : @values.Vec3,
) -> (@values.Vec3, @values.Vec3) raise DressError {
  let h = 1.0e-6
  (
    (self.field(first, last, h) - first).scale(1.0 / h),
    (last - self.field(first, last, 1.0 - h)).scale(1.0 / h),
  )
}

///|
/// The knots of a cubic of `PATCH_SPANS` even spans over 0..1.
fn patch_knots() -> Array[Double] {
  let inner = Array::makei(PATCH_SPANS - 1, i => {
    (i + 1).to_double() / PATCH_SPANS.to_double()
  })
  [0.0, 0.0, 0.0, 0.0, ..inner, 1.0, 1.0, 1.0, 1.0]
}

///|
/// The control points of the cubic on those knots through `values` at them, with these slopes at
/// the ends.
fn patch_line(
  values : Array[@values.Vec3],
  first : @values.Vec3,
  last : @values.Vec3,
) -> Array[@values.Vec3] raise DressError {
  let n = PATCH_SPANS
  let third = 1.0 / (3.0 * n.to_double())
  let start = at(values, 0) + first.scale(third)
  let end = at(values, n) - last.scale(third)
  // a control point for every inner knot, by elimination: next to the ends the end knots change
  // the weights
  let ups : Array[Double] = []
  let rows : Array[@values.Vec3] = []
  for k in 1..<n {
    let below = if k == 1 { 0.25 } else { 1.0 / 6.0 }
    let above = if k == n - 1 { 0.25 } else { 1.0 / 6.0 }
    let middle = 1.0 - below - above
    let mut row = at(values, k)
    let mut pivot = middle
    if k == 1 {
      row = row - start.scale(below)
    } else {
      pivot -= below * at(ups, k - 2)
      row = row - at(rows, k - 2).scale(below)
    }
    if k == n - 1 {
      row = row - end.scale(above)
    }
    ups.push(above / pivot)
    rows.push(row.scale(1.0 / pivot))
  }
  let inner = Array::make(n - 1, start)
  let mut next = at(rows, n - 2)
  inner[n - 2] = next
  for k = n - 3; k >= 0; k = k - 1 {
    next = at(rows, k) - next.scale(at(ups, k))
    inner[k] = next
  }
  [at(values, 0), start, ..inner, end, at(values, n)]
}

///|
/// The patch's control points, `points[i][j]`, i along u: `left` at u = 0, `right` at u = 1 and
/// `bottom` at v = 0, all from where they meet towards v = 1 or u = 1; at v = 1 left and right end in
/// one point.
fn patch_net(
  left : PatchSide,
  right : PatchSide,
  bottom : PatchSide,
) -> Array[Array[@values.Vec3]] raise DressError {
  let zero = v3(0.0, 0.0, 0.0)
  let n = PATCH_SPANS
  let nodes = Array::makei(n + 1, k => k.to_double() / n.to_double())
  let (l0, l1) = ((left.at)(0.0), (left.at)(1.0))
  let (r0, r1) = ((right.at)(0.0), (right.at)(1.0))
  let (b0, b1) = ((bottom.at)(0.0), (bottom.at)(1.0))
  let apex = l1.0
  // across each side: to where the sides beside it go. The top is a point: 0 from there
  let left_slopes = left.field_slopes(b0.1, zero)
  let right_slopes = right.field_slopes(b1.1, zero)
  let bottom_slopes = bottom.field_slopes(l0.1, r0.1)
  let mean = (a : @values.Vec3, b : @values.Vec3) => (a + b).scale(0.5)
  let t00 = mean(left_slopes.0, bottom_slopes.0)
  let t10 = mean(bottom_slopes.1, right_slopes.0)
  // (across the top the derivative runs from one side's to the other's without a slope at the ends)
  let t11 = right_slopes.1.scale(0.5)
  let t01 = left_slopes.1.scale(0.5)
  let across_left = (v : Double) => left.field(b0.1, zero, v)
  let across_right = (v : Double) => right.field(b1.1, zero, v)
  let across_bottom = (u : Double) => bottom.field(l0.1, r0.1, u)
  let across_top = (u : Double) => {
    let (h0, h1, _, _) = hermite(u)
    l1.1.scale(h0) + r1.1.scale(h1)
  }
  let four = (
    h : (Double, Double, Double, Double),
    a : @values.Vec3,
    b : @values.Vec3,
    c : @values.Vec3,
    d : @values.Vec3,
  ) => a.scale(h.0) + b.scale(h.1) + c.scale(h.2) + d.scale(h.3)
  // the sum of both blends less what they share, at the nodes
  let sides = nodes.map(v => {
    ((left.at)(v).0, (right.at)(v).0, across_left(v), across_right(v))
  })
  let lines : Array[Array[@values.Vec3]] = []
  for u in nodes {
    let h = hermite(u)
    let b = (bottom.at)(u).0
    let db = across_bottom(u)
    let dt = across_top(u)
    let v0 = four(h, l0.0, r0.0, b0.1, b1.1)
    let v1 = four(h, apex, apex, zero, zero)
    let d0 = four(h, l0.1, r0.1, t00, t10)
    let d1 = four(h, l1.1, r1.1, t01, t11)
    let values : Array[@values.Vec3] = []
    for k, v in nodes {
      let (l, r, dl, dr) = at(sides, k)
      values.push(
        four(h, l, r, dl, dr) +
        four(hermite(v), b - v0, apex - v1, db - d0, dt - d1),
      )
    }
    // the slopes at v = 0 and 1, with each corner's twist the mean of the two sides'
    let low = db +
      four(h, zero, zero, left_slopes.0 - t00, right_slopes.0 - t10)
    let high = dt +
      four(h, zero, zero, left_slopes.1 - t01, right_slopes.1 - t11)
    lines.push(patch_line(values, low, high))
  }
  // the derivatives along u at u = 0 and u = 1
  let edge = (
    along : Array[@values.Vec3],
    low : @values.Vec3,
    high : @values.Vec3,
    t0 : @values.Vec3,
    t1 : @values.Vec3,
  ) => {
    let values : Array[@values.Vec3] = []
    for k, v in nodes {
      values.push(
        at(along, k) + four(hermite(v), zero, zero, low - t0, high - t1),
      )
    }
    patch_line(values, t0, t1)
  }
  let first = edge(sides.map(s => s.2), bottom_slopes.0, zero, t00, t01)
  let last = edge(sides.map(s => s.3), bottom_slopes.1, zero, t10, t11)
  let across : Array[Array[@values.Vec3]] = []
  for j in 0..<(n + 3) {
    let column = lines.map(l => at(l, j))
    across.push(patch_line(column, at(first, j), at(last, j)))
  }
  let net = Array::makei(n + 3, i => across.map(c => c[i]))
  laid_beside(net, left, right, bottom)
}

///|
/// The control points next to a side moved into the tangent plane of the surface beyond it, those
/// next to two into the mean of both.
fn laid_beside(
  net : Array[Array[@values.Vec3]],
  left : PatchSide,
  right : PatchSide,
  bottom : PatchSide,
) -> Array[Array[@values.Vec3]] raise DressError {
  let last = net.length() - 1
  let knots = patch_knots()
  let station = (i : Int32) => {
    (at(knots, i + 1) + at(knots, i + 2) + at(knots, i + 3)) / 3.0
  }
  let out = net.map(row => row.copy())
  let lay = (i : Int32, j : Int32) => {
    let p = at(at(net, i), j)
    let planes : Array[(@values.Vec3, Double)] = []
    let beside = (side : PatchSide, k : Int32, anchor : @values.Vec3) => {
      let n = (side.normal)(station(k))
      planes.push((n, n.dot(p - anchor)))
    }
    if i == 1 {
      beside(left, j, at(at(net, 0), j))
    }
    if i == last - 1 {
      beside(right, j, at(at(net, last), j))
    }
    if j == 1 {
      beside(bottom, i, at(at(net, i), 0))
    }
    at(out, i)[j] = match planes {
      [(n, d)] => p - n.scale(d)
      [(n0, d0), (n1, d1)] => {
        let mean = unit_of(if n0.dot(n1) < 0.0 { n0 - n1 } else { n0 + n1 })
        let a0 = p - n0.scale(d0)
        let a1 = p - n1.scale(d1)
        p - mean.scale(0.5 * (mean.dot(p - a0) + mean.dot(p - a1)))
      }
      _ => p
    }
  }
  for k in 1..<last {
    lay(1, k)
    lay(last - 1, k)
    if k > 1 && k < last - 1 {
      lay(k, 1)
    }
  }
  out
}

///|
/// The integral of `(p - from) . dA` over the patch, by its u and v directions' cross product.
fn patch_flux(
  net : Array[Array[@values.Vec3]],
  from : @values.Vec3,
) -> Double raise DressError {
  let knots = patch_knots()
  // four Gauss points a span
  let nodes : Array[(Int32, Array[Double], Array[Double], Double)] = []
  let h = 1.0 / PATCH_SPANS.to_double()
  for k in 0..<PATCH_SPANS {
    for
      g in [
        (0.8611363115940526, 0.3478548451374538),
        (0.3399810435848563, 0.6521451548625461),
      ] {
      for s in [-1.0, 1.0] {
        let t = (k.to_double() + 0.5 + 0.5 * s * g.0) * h
        let (w, d) = cubic_weights(knots, k + 3, t)
        nodes.push((k, w, d, 0.5 * h * g.1))
      }
    }
  }
  let sum = (
    points : (Int32) -> @values.Vec3 raise DressError,
    w : Array[Double],
  ) => {
    points(0).scale(at(w, 0)) +
    points(1).scale(at(w, 1)) +
    points(2).scale(at(w, 2)) +
    points(3).scale(at(w, 3))
  }
  let mut total = 0.0
  for u in nodes {
    let (i, w, d, weight) = u
    let place : Array[@values.Vec3] = []
    let along : Array[@values.Vec3] = []
    for j in 0..<net.length() {
      let point = (k : Int32) => at(at(net, i + k), j)
      place.push(sum(point, w))
      along.push(sum(point, d))
    }
    for v in nodes {
      let (j, w, d, more) = v
      let p = sum(k => at(place, j + k), w)
      let pu = sum(k => at(along, j + k), w)
      let pv = sum(k => at(place, j + k), d)
      total += weight * more * (p - from).dot(pu.cross(pv))
    }
  }
  total
}

///|
/// The four cubic B-splines over the knots' span `k` at `t`, and their derivatives.
fn cubic_weights(
  knots : Array[Double],
  k : Int32,
  t : Double,
) -> (Array[Double], Array[Double]) raise DressError {
  let mut lower = [1.0]
  let mut before = [1.0]
  for degree in 1..<=3 {
    let next = Array::make(degree + 1, 0.0)
    for r in 0..<degree {
      let a = at(knots, k - degree + 1 + r)
      let b = at(knots, k + 1 + r)
      let share = at(lower, r) / (b - a)
      next[r] = next[r] + (b - t) * share
      next[r + 1] = next[r + 1] + (t - a) * share
    }
    before = lower
    lower = next
  }
  let slopes = Array::make(4, 0.0)
  for r in 0..<3 {
    let rate = 3.0 *
      at(before, r) /
      (at(knots, k + 1 + r) - at(knots, k - 2 + r))
    slopes[r] = slopes[r] - rate
    slopes[r + 1] = slopes[r + 1] + rate
  }
  (lower, slopes)
}

///|
/// The cross section of a round at its end, as a side of the patch: from the contact on side
/// `side` on.
fn Strip::section_side(self : Strip, end : StripEnd, side : Int32) -> PatchSide {
  let a = self.point(0, end.reach.0)
  let m = self.point(1, end.reach.1)
  let b = self.point(2, end.reach.2)
  let (from, to) = if side == 0 { (a, b) } else { (b, a) }
  let w = self.weight
  let place_at = (t : Double) => {
    let s = 1.0 - t
    let (p, q, r) = (s * s, 2.0 * t * s * w, t * t)
    let k = 1.0 / (p + q + r)
    let place = (from.scale(p) + m.scale(q) + to.scale(r)).scale(k)
    let (dp, dq, dr) = (-2.0 * s, (2.0 - 4.0 * t) * w, 2.0 * t)
    let along = from.scale(dp) + m.scale(dq) + to.scale(dr)
    (place, (along - place.scale(dp + dq + dr)).scale(k))
  }
  let axis = self.start + self.center
  let normal = t => {
    let r = place_at(t).0 - axis
    unit_of(r - self.d.scale(r.dot(self.d)))
  }
  { at: t => place_at(t), normal: t => normal(t), }
}

///|
/// The patch between two rounds, and the change of the body's volume there: what the strips' own
/// volumes, each up to its section, leave out.
fn Closing::patch(
  self : Closing,
  draft : Draft,
  strips : Array[Strip],
) -> (DFace, Double) raise DressError {
  let ((k, i), (l, j)) = self.strips
  let (s, t) = (at(strips, k), at(strips, l))
  let (e, f) = (at(s.ends, i), at(t.ends, j))
  let corner = at(draft.vertices, self.vertex).point
  let place = (x : Int32) => at(draft.vertices, x).point
  let start = at(draft.edges, self.rest).ends.0
  let end = at(draft.edges, self.on).ends.0
  let first = at(draft.edges, e.edge)
  let second = at(draft.edges, f.edge)
  let inner = if first.ends.0 == start { first.ends.1 } else { first.ends.0 }
  guard second.ends == (inner, end) || second.ends == (end, inner) else {
    raise Broken("a corner that doesn't close")
  }
  let between = shared(s.faces, t.faces)
  let left = s.section_side(e, s.side_of(between))
  let bottom = t.section_side(f, t.side_of(between))
  let line = place(start) - place(end)
  let (_, normal) = draft.flat_face(self.face)
  let right : PatchSide = {
    at: v => (place(end) + line.scale(v), line),
    normal: _ => normal,
  }
  let net = patch_net(left, right, bottom)
  let middle = (corner - place(end)).len() / line.len()
  let knots = patch_knots()
  let surface : @brep.Surface = Spline(
    u_knots=knots,
    v_knots=knots.copy(),
    points=net,
  )
  let one = (0.0, 1.0)
  let bottom_on = second.ends.0 == inner
  let left_on = first.ends.0 == inner
  let use_of = (edge : Int32, forward : Bool, from : @values.Vec2, to) => {
    let u : DUse = {
      edge,
      forward,
      pcurve: if forward {
        straight2(one, from, to)
      } else {
        straight2(one, to, from)
      },
    }
    u
  }
  let loop_ = [
    use_of(f.edge, bottom_on, v2(0.0, 0.0), v2(1.0, 0.0)),
    use_of(self.on, true, v2(1.0, 0.0), v2(1.0, middle)),
    use_of(self.rest, false, v2(1.0, middle), v2(1.0, 1.0)),
    use_of(e.edge, !left_on, v2(0.0, 1.0), v2(0.0, 0.0)),
  ]
  // out of the material: where the ridge's round looks, at the point both start from
  let (ridge, at_start) = if s.concave { (bottom, l) } else { (left, k) }
  let away = (ridge.at)(0.0).0
  let round = at(strips, at_start)
  let axis = round.start + round.center
  let out = away - axis
  let out = out - round.d.scale(out.dot(round.d))
  let forward = (bottom.at)(0.0).1.cross((left.at)(0.0).1).dot(out) > 0.0
  // by the flux out of the body, seen from the corner: nothing through the faces that meet there
  let flux = patch_flux(net, corner)
  let mut more = if forward { flux } else { -flux }
  for item in [(s, e, i), (t, f, j)] {
    let (s, e, end) = item
    let edge = (corner - s.start).dot(s.d)
    // how far past the corner the section's plane crosses the edge
    let past = if end == 1 { e.reach.1 - edge } else { edge - e.reach.1 }
    let through = s.section_area() * past
    more += if s.concave { -through } else { through }
  }
  (
    {
      surface,
      nurbs: None,
      domain: (one, one),
      loops: [loop_],
      forward,
      from: Corner(self.vertex),
    },
    more / 3.0,
  )
}

///|
/// The area between the edge and a round, square to the edge.
fn Strip::section_area(self : Strip) -> Double raise DressError {
  guard self.cut is Round(r) else {
    raise Broken("a round's section without its radius")
  }
  self.back.0 * r - 0.5 * self.turn * r * r
}

///|
/// The plane a round's section lies in at such a corner: through both its contacts' ends, square
/// to the plane that halves its sides' angle.
fn Strip::section_plane(
  self : Strip,
  inner : @values.Vec3,
  far : @values.Vec3,
) -> @values.Vec3 raise DressError {
  let run = (p : @values.Vec3) => (p - self.start).dot(self.d)
  let middle = self.point(1, 0.5 * (run(inner) + run(far)))
  let normal = unit_of((far - inner).cross(middle - inner))
  if normal.dot(self.d) < 0.0 {
    -normal
  } else {
    normal
  }
}
