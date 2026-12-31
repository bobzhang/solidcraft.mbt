// New in this port, not ported: the curves where a tool's surface crosses a face that no line,
// circle or curve of either describes, followed over the face's own parameters. The original
// has them from SMLib's intersector.

///|
/// One stretch of such a curve over the face's parameters (own order), as points close
/// together on both surfaces.
priv struct Trail {
  points : Array[@values.Vec2]
  /// It ends where it starts.
  closed : Bool
}

///|
/// How far a fitted piece of the curve may lie from either surface, in millimetres.
const TRAIL_FIT : Double = 2.0e-8

///|
/// The point at `q` and the surface's derivatives there.
fn Chart::frame(
  self : Chart,
  q : @values.Vec2,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) raise SurfacesError {
  match self {
    Flat(o, x, y) => (o + x.scale(q.x) + y.scale(q.y), x, y)
    Wall(w) => {
      let (p, d) = curve_at(w.form.curve(), q.x)
      let up = w.rise.scale(1.0 / (w.v1 - w.v0))
      (p + up.scale(q.y - w.v0), d, up)
    }
    Bent(f) => f.run_on(q)
  }
}

///|
/// A tool's surface, and for a swept one places along its curve: its distance is asked for at
/// thousands of points.
priv struct Reach {
  support : Support
  places : Array[(Double, @values.Vec3)]
}

///|
fn Reach::of(support : Support) -> Reach raise SurfacesError {
  let places = []
  if support is Swept(form, (a, b), _) {
    let c = form.curve()
    let marks = Array::makei(129, i => a + (b - a) * (i.to_double() / 128.0))
    let inner = distinct(form.knots).filter(k => k > a && k < b)
    if inner.length() <= 1000 {
      for k in inner {
        marks.push(k)
      }
      let ends = [a, ..inner, b]
      for i in 1..<ends.length() {
        for s in [0.25, 0.5, 0.75] {
          marks.push(at(ends, i - 1) + s * (at(ends, i) - at(ends, i - 1)))
        }
      }
    }
    marks.sort()
    marks.dedup()
    for t in marks {
      places.push((t, curve_at(c, t).0))
    }
  }
  { support, places, }
}

///|
/// The parameter of the swept curve's point nearest `p`: from the nearest place, between its
/// neighbours.
fn Reach::foot(
  self : Reach,
  c : @brep.Curve,
  p : @values.Vec3,
) -> Double raise SurfacesError {
  let mut best = 0
  let mut least = @double.infinity
  for i, x in self.places {
    let d = x.1 - p
    let far = d.dot(d)
    if far < least {
      least = far
      best = i
    }
  }
  let mut lo = at(self.places, if best > 0 { best - 1 } else { 0 }).0
  let mut hi = at(
      self.places,
      if best + 1 < self.places.length() {
        best + 1
      } else {
        best
      },
    ).0
  let mut t = at(self.places, best).0
  // whether the slope is known at the two ends
  let mut below = false
  let mut above = false
  for _ in 0..<100 {
    let (q, d) = curve_at(c, t)
    let slope = (q - p).dot(d)
    if slope == 0.0 {
      break
    }
    if slope < 0.0 {
      lo = t
      below = true
    } else {
      hi = t
      above = true
    }
    let next = t - slope / fmax(d.dot(d), 1.0e-300)
    let next = if next > lo && next < hi {
      next
    } else if slope < 0.0 && !above {
      hi
    } else if slope > 0.0 && !below {
      lo
    } else {
      (lo + hi) / 2.0
    }
    if (next - t).abs() <= 1.0e-15 * (1.0 + t.abs()) {
      break
    }
    t = next
  }
  t
}

///|
/// `field` with the surface running straight on past its edges, so that a trail ends at a mark
/// on them and not somewhere before.
fn Reach::field(self : Reach, p : @values.Vec3) -> Double raise SurfacesError {
  match self.support {
    Swept(form, _, z) => {
      let foot = p - z.scale((p - plain(at(form.points, 0))).dot(z))
      let c = form.curve()
      let (q, d) = curve_at(c, self.foot(c, foot))
      (foot - q).dot(unit_of(d.cross(z)))
    }
    Bent(f) => {
      let q = f.at_nearest(p)
      let (s, su, sv) = surface_at(f.surface, q.x, q.y)
      (p - s).dot(unit_of(su.cross(sv)))
    }
    s => s.field(p)
  }
}

///|
/// The way the distance to the surface grows at `p`, a point near it.
fn Reach::normal(
  self : Reach,
  p : @values.Vec3,
) -> @values.Vec3 raise SurfacesError {
  match self.support {
    Plane(_, n) => n
    Round(o, z, _) => {
      let d = p - o
      unit_of(d - z.scale(d.dot(z)))
    }
    Swept(form, _, z) => {
      let foot = p - z.scale((p - plain(at(form.points, 0))).dot(z))
      let c = form.curve()
      unit_of(curve_at(c, self.foot(c, foot)).1.cross(z))
    }
    Bent(f) => {
      let q = f.at_nearest(p)
      let (_, su, sv) = surface_at(f.surface, q.x, q.y)
      unit_of(su.cross(sv))
    }
  }
}

///|
/// The box a trail is looked for in, and how finely.
fn Chart::cells(
  self : Chart,
  box : ((Double, Double), (Double, Double)),
  tool : Reach,
) -> (Array[Double], Array[Double]) raise SurfacesError {
  let ((a, b), (c, d)) = box
  let mut most = 64
  if tool.support is Round(_, _, r) {
    // a small cylinder may stand inside a cell
    let mut size = 0.0
    let corner = self.frame(v2(a, c)).0
    for q in [v2(b, c), v2(a, d), v2(b, d), v2((a + b) / 2.0, (c + d) / 2.0)] {
      size = fmax(size, self.frame(q).0.dist(corner))
    }
    let n = (6.0 * size / r).ceil()
    most = if n > 400.0 { 400 } else if n > 64.0 { n.to_int() } else { 64 }
  }
  let marks = (lo : Double, hi : Double, inner : Array[Double]) => {
    let out = Array::makei(most + 1, i => {
      lo + (hi - lo) * (i.to_double() / most.to_double())
    })
    for k in inner {
      if k > lo && k < hi {
        out.push(k)
      }
    }
    out.sort()
    out.dedup()
    out
  }
  match self {
    Bent(f) =>
      match f.surface {
        Spline(u_knots~, v_knots~, ..)
        | RationalSpline(u_knots~, v_knots~, ..) =>
          (marks(a, b, distinct(u_knots)), marks(c, d, distinct(v_knots)))
        _ => (marks(a, b, []), marks(c, d, []))
      }
    Wall(w) => (marks(a, b, distinct(w.form.knots)), marks(c, d, []))
    Flat(_, _, _) => (marks(a, b, []), marks(c, d, []))
  }
}

///|
/// The trails of `tool` over the box: the zeros of its distance on the lines of a grid, joined
/// through its cells.
fn trails(
  chart : Chart,
  tool : Reach,
  box : ((Double, Double), (Double, Double)),
  tol : Double,
) -> Array[Trail] raise SurfacesError {
  let (us, vs) = chart.cells(box, tool)
  let (n, m) = (us.length(), vs.length())
  let h = (q : @values.Vec2) => tool.field(chart.point(q))
  let grid = []
  for u in us {
    let row = []
    for v in vs {
      row.push(h(v2(u, v)))
    }
    grid.push(row)
  }
  // the crossing on each line between two neighbours: along u, then along v
  let found : Array[@values.Vec2] = []
  let crossing = (p : @values.Vec2, q : @values.Vec2, x : Double, y : Double) => {
    if (x >= 0.0) == (y >= 0.0) {
      return -1
    }
    let mut lo = 0.0
    let mut hi = 1.0
    let mut flo = x
    let mut fhi = y
    let along = (s : Double) => p + (q - p).scale(s)
    for i in 0..<100 {
      let s = lo + (hi - lo) * (flo / (flo - fhi))
      let s = if i % 3 == 2 || !(s > lo && s < hi) {
        (lo + hi) / 2.0
      } else {
        s
      }
      if s == lo || s == hi {
        break
      }
      let f = h(along(s))
      if (f >= 0.0) == (flo >= 0.0) {
        lo = s
        flo = f
      } else {
        hi = s
        fhi = f
      }
      if fmin(flo.abs(), fhi.abs()) <= 1.0e-13 || hi - lo <= 1.0e-15 {
        break
      }
    }
    let (s, f) = if flo.abs() <= fhi.abs() { (lo, flo) } else { (hi, fhi) }
    // the sign also changes past the ends of a swept curve, without a zero there
    if f.abs() > tol {
      return -1
    }
    found.push(along(s))
    found.length() - 1
  }
  let across = Array::makei(n, _ => Array::make(m, -1))
  let up = Array::makei(n, _ => Array::make(m, -1))
  for i in 0..<n {
    for j in 0..<m {
      let here = v2(at(us, i), at(vs, j))
      let x = at(at(grid, i), j)
      if i + 1 < n {
        put(
          at(across, i),
          j,
          crossing(here, v2(at(us, i + 1), here.y), x, at(at(grid, i + 1), j)),
        )
      }
      if j + 1 < m {
        put(
          at(up, i),
          j,
          crossing(here, v2(here.x, at(vs, j + 1)), x, at(at(grid, i), j + 1)),
        )
      }
    }
  }
  // joined through the cells
  let links : Array[Array[Int32]] = found.map(_ => [])
  let join = (a : Int32, b : Int32) => {
    at(links, a).push(b)
    at(links, b).push(a)
  }
  for i in 0..<(n - 1) {
    for j in 0..<(m - 1) {
      // round the cell from its lower side
      let sides = [
        at(at(across, i), j),
        at(at(up, i + 1), j),
        at(at(across, i), j + 1),
        at(at(up, i), j),
      ].filter(k => k >= 0)
      match sides {
        [a, b] => join(a, b)
        [a, b, c, d] => {
          let middle = h(
            v2(
              (at(us, i) + at(us, i + 1)) / 2.0,
              (at(vs, j) + at(vs, j + 1)) / 2.0,
            ),
          )
          if (middle >= 0.0) == (at(at(grid, i), j) >= 0.0) {
            // the corners at the start and across from it are joined
            join(a, b)
            join(c, d)
          } else {
            join(d, a)
            join(b, c)
          }
        }
        _ => ()
      }
    }
  }
  let used = found.map(_ => false)
  let out = []
  let follow = (start : Int32) => {
    let line = [at(found, start)]
    put(used, start, true)
    let mut here = start
    for ;; {
      let mut next = -1
      for k in at(links, here) {
        if !at(used, k) {
          next = k
          break
        }
      }
      if next < 0 {
        break
      }
      put(used, next, true)
      line.push(at(found, next))
      here = next
    }
    (line, here)
  }
  for k in 0..<found.length() {
    if !at(used, k) && at(links, k).length() == 1 {
      let (points, _) = follow(k)
      out.push({ points, closed: false, })
    }
  }
  for k in 0..<found.length() {
    if !at(used, k) && at(links, k).length() == 2 {
      let (points, last) = follow(k)
      guard at(links, last).contains(k) else {
        raise Broken("a cut that doesn't close")
      }
      points.push(at(found, k))
      out.push({ points, closed: true, })
    }
  }
  out
}

///|
/// How far along the trail its place nearest `q` is: the number of the piece and the share of
/// it. And how far that is from `q`. Told over the parameters, measured as at `q`: a seam's two
/// sides are one place in space.
fn Trail::mark(
  self : Trail,
  chart : Chart,
  q : @values.Vec2,
) -> (Double, Double) raise SurfacesError {
  let (_, su, sv) = chart.frame(q)
  let (lu, lv) = (su.len(), sv.len())
  let flat = (p : @values.Vec2) => v2((p.x - q.x) * lu, (p.y - q.y) * lv)
  let mut best = (0.0, @double.infinity)
  let mut a = flat(at(self.points, 0))
  for i in 1..<self.points.length() {
    let b = flat(at(self.points, i))
    let d = b - a
    let l = d.x * d.x + d.y * d.y
    let s = if l > 0.0 {
      fmin(fmax(-(a.x * d.x + a.y * d.y) / l, 0.0), 1.0)
    } else {
      0.0
    }
    let near = a + d.scale(s)
    let far = @det.hypot(near.x, near.y)
    if far < best.1 {
      best = ((i - 1).to_double() + s, far)
    }
    a = b
  }
  best
}

///|
/// The trail's place at `s`, brought onto both surfaces.
fn Trail::at(
  self : Trail,
  chart : Chart,
  tool : Reach,
  s : Double,
) -> @values.Vec2 raise SurfacesError {
  let count = self.points.length() - 1
  let s = if self.closed && s > count.to_double() {
    s - count.to_double()
  } else {
    s
  }
  let i = fmin(s.floor(), (count - 1).to_double()).to_int()
  let p = at(self.points, i)
  let q = at(self.points, i + 1)
  settled(chart, tool, p + (q - p).scale(s - i.to_double()))
}

///|
/// The parameters near `q` where the face meets the tool: the least step there.
fn settled(
  chart : Chart,
  tool : Reach,
  q : @values.Vec2,
) -> @values.Vec2 raise SurfacesError {
  let mut q = q
  let mut last = @double.infinity
  for _ in 0..<30 {
    let (p, su, sv) = chart.frame(q)
    let f = tool.field(p)
    if f.abs() <= 1.0e-13 || !(f.abs() < last) {
      break
    }
    last = f.abs()
    // the step in space, along the face, square to the curve
    let n = tool.normal(p)
    let face = unit_of(su.cross(sv))
    let way = n - face.scale(n.dot(face))
    let rate = way.dot(way)
    if !(rate > 1.0e-12) {
      raise NotCovered("a cut where the tool only touches the surface")
    }
    let step = in_axes(su, sv, way.scale(-f / rate))
    q = q + step
  }
  q
}

///|
/// The parameters of the tangent vector `d`.
fn in_axes(
  su : @values.Vec3,
  sv : @values.Vec3,
  d : @values.Vec3,
) -> @values.Vec2 raise SurfacesError {
  let (e, f, g) = (su.dot(su), su.dot(sv), sv.dot(sv))
  let det = e * g - f * f
  if !(det > 1.0e-18 * e * g) {
    raise NotCovered("a cut through a point where the surface closes")
  }
  let (x, y) = (su.dot(d), sv.dot(d))
  v2((x * g - y * f) / det, (y * e - x * f) / det)
}

///|
/// A place on the curve: its parameters, its point, and the curve's unit direction in both.
priv struct Pace {
  uv : @values.Vec2
  point : @values.Vec3
  way : @values.Vec3
  uv_way : @values.Vec2
}

///|
fn pace(
  chart : Chart,
  tool : Reach,
  q : @values.Vec2,
  along : @values.Vec3,
) -> Pace raise SurfacesError {
  let (p, su, sv) = chart.frame(q)
  let c = unit_of(su.cross(sv)).cross(tool.normal(p))
  if !(c.len() > 1.0e-6) {
    raise NotCovered("a cut where the tool only touches the surface")
  }
  let way = unit_of(if c.dot(along) < 0.0 { -c } else { c })
  { uv: q, point: p, way, uv_way: in_axes(su, sv, way), }
}

///|
/// The curve between the places `s0` and `s1` of a trail as cubic splines, in space and over
/// the parameters (own order), running evenly over the same interval; its ends exactly at the
/// parameters given.
fn Trail::fitted(
  self : Trail,
  chart : Chart,
  tool : Reach,
  span : (Double, Double),
  ends : (@values.Vec2, @values.Vec2),
) -> (Form, Form) raise SurfacesError {
  // a curve through a corner of the face may have that point several times over
  let stands = (s : Double, q : @values.Vec2) => {
    chart.point(self.at(chart, tool, s)).dist(chart.point(q)) <= 1.0e-9
  }
  let mut s0 = span.0
  let mut s1 = span.1
  while s0.floor() + 1.0 < s1 && stands(s0.floor() + 1.0, ends.0) {
    s0 = s0.floor() + 1.0
  }
  while s1.ceil() - 1.0 > s0 && stands(s1.ceil() - 1.0, ends.1) {
    s1 = s1.ceil() - 1.0
  }
  let paces : Array[(Double, Pace)] = []
  let count = fmin(fmax((s1 - s0).ceil(), 2.0), 24.0).to_int()
  let places = Array::makei(count + 1, i => {
    s0 + (s1 - s0) * (i.to_double() / count.to_double())
  })
  let spots = []
  for i, s in places {
    let q = if i == 0 {
      ends.0
    } else if i == count {
      ends.1
    } else {
      self.at(chart, tool, s)
    }
    spots.push((s, q, chart.point(q)))
  }
  for i, x in spots {
    let before = at(spots, if i == 0 { 0 } else { i - 1 }).2
    let after = at(spots, if i == count { count } else { i + 1 }).2
    // at a corner the face's parameters may run at another pace on its other side: read just inside
    let inside = if i == 0 && s0 != span.0 {
      Some(at(spots, 1).1)
    } else if i == count && s1 != span.1 {
      Some(at(spots, count - 1).1)
    } else {
      None
    }
    let on = match inside {
      Some(q) => {
        let read = pace(
          chart,
          tool,
          x.1 + (q - x.1).scale(1.0e-9),
          after - before,
        )
        { ..read, uv: x.1, point: x.2, }
      }
      None => pace(chart, tool, x.1, after - before)
    }
    paces.push((x.0, on))
  }
  // each stretch halved until its middle and quarters lie on both surfaces
  let out = [at(paces, 0)]
  let lengths = []
  let todo = []
  for i in 0..<count {
    todo.push((at(paces, count - 1 - i), at(paces, count - i), 0))
  }
  let hermite = (
    p : @values.Vec3,
    d : @values.Vec3,
    q : @values.Vec3,
    e : @values.Vec3,
    l : Double,
    s : Double,
  ) => {
    let r = 1.0 - s
    p.scale(r * r * (1.0 + 2.0 * s)) +
    q.scale(s * s * (3.0 - 2.0 * s)) +
    d.scale(l * s * r * r) -
    e.scale(l * s * s * r)
  }
  while todo.pop() is Some((a, b, depth)) {
    let (x, y) = (a.1, b.1)
    let chord = x.point.dist(y.point)
    // the length of the arc through both, by its turn
    let turn = @det.acos(fmax(-1.0, fmin(1.0, x.way.dot(y.way))))
    let l = if turn > 1.0e-6 && turn < 2.0 {
      chord * (turn / 2.0) / @det.sin(turn / 2.0)
    } else {
      chord
    }
    let mut good = turn < 1.0
    if good {
      for s in [0.25, 0.5, 0.75] {
        let p = hermite(x.point, x.way, y.point, y.way, l, s)
        let q = hermite(
          v3(x.uv.x, x.uv.y, 0.0),
          v3(x.uv_way.x, x.uv_way.y, 0.0),
          v3(y.uv.x, y.uv.y, 0.0),
          v3(y.uv_way.x, y.uv_way.y, 0.0),
          l,
          s,
        )
        let on = chart.point(v2(q.x, q.y))
        if on.dist(p) > TRAIL_FIT || tool.field(p).abs() > TRAIL_FIT {
          good = false
          break
        }
      }
    }
    if good {
      out.push(b)
      lengths.push(l)
      continue
    }
    if depth >= 16 {
      raise NotCovered("a cut that can't be followed over the surface")
    }
    let s = (a.0 + b.0) / 2.0
    let middle = self.at(chart, tool, s)
    let m = (s, pace(chart, tool, middle, y.point - x.point))
    todo.push((m, b, depth + 1))
    todo.push((a, m, depth + 1))
  }
  // cubic pieces of even speed
  let knots = [0.0, 0.0, 0.0, 0.0]
  let first = at(out, 0).1
  let space = [hp(first.point, 1.0)]
  let flat = [hp(v3(first.uv.x, first.uv.y, 0.0), 1.0)]
  let mut t = 0.0
  for i, l in lengths {
    let x = at(out, i).1
    let y = at(out, i + 1).1
    t += l
    space.push(hp(x.point + x.way.scale(l / 3.0), 1.0))
    space.push(hp(y.point - y.way.scale(l / 3.0), 1.0))
    let up = (q : @values.Vec2) => hp(v3(q.x, q.y, 0.0), 1.0)
    flat.push(up(x.uv + x.uv_way.scale(l / 3.0)))
    flat.push(up(y.uv - y.uv_way.scale(l / 3.0)))
    knots.push(t)
    knots.push(t)
  }
  let last = at(out, out.length() - 1).1
  space.push(hp(last.point, 1.0))
  flat.push(hp(v3(last.uv.x, last.uv.y, 0.0), 1.0))
  knots.push(t)
  knots.push(t)
  ({ knots, points: space, }, { knots, points: flat, })
}
