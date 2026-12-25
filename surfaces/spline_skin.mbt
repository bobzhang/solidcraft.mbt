// Sheets of faces on spline surfaces, offset and thickened. The nets of the offsets are ported
// from solidcore-kernel/src/offset/construction/sheets.rs (`offset_net` as `sampled_offset` has
// it judged, `offset_knots`, `interpolate`, `close_seam`, `sampled_patch_bound`), so that they
// lie from the true offset as the original's do. New in this port: the walls, the checks that a
// sheet runs smoothly on and doesn't meet itself, and what is refused.

///|
/// Degree of the offset nets.
const DEGREE : Int32 = 3

///|
/// How near a net is brought to the true offset at most: the original fits it to its sheet's own
/// tolerance (`replace_implicit_offsets`), which is this for extruded, lofted and blended ones and
/// finer for turned ones. Measured on the released app: at these its volumes come out.
const FIT_TOLERANCE : Double = 1.0e-5

///|
const MAX_ROUNDS : Int32 = 14

///|
/// The most knots put in each way: past it the original starts again at a coarser tolerance
/// (`RELAX_AFTER_MIN`), which isn't done here.
const MAX_SPANS : Int32 = 256

///|
/// The most patches a net is refined to here.
const MAX_PATCHES : Int32 = 12000

///|
/// What a sampled distance is multiplied by for a bound.
const SAMPLED_BOUND_FACTOR : Double = 2.0

///|
/// Samples each way of a patch.
const PATCH_SAMPLES : Int32 = 7

///|
/// How far apart, as offsets of one point, two faces may put it that still run smoothly on.
const SKIN_SMOOTH : Double = 1.0e-6

///|
fn NFace::on_net(self : NFace) -> Bool {
  self.surface is (Spline(..) | RationalSpline(..))
}

///|
/// One way of a net: its degree, the distinct knots of its domain and how often each inner one
/// is there (`breakpoints`).
priv struct Breaks {
  degree : Int32
  at : Array[Double]
  times : Array[Int32]
}

///|
fn Breaks::of(knots : Array[Double], count : Int32) -> Breaks {
  let at = []
  let times = []
  for k in distinct(knots) {
    let mut n = 0
    for x in knots {
      if x == k {
        n += 1
      }
    }
    at.push(k)
    times.push(n)
  }
  { degree: knots.length() - count - 1, at, times, }
}

///|
/// The knots of the offset's net: `offset_knots`. `smooth` says of the inner breaks where the
/// base is only continuous in its parameter whether its normal is continuous there.
fn Breaks::offset_knots(
  self : Breaks,
  smooth : (Double) -> Bool raise SurfacesError,
  extra : Array[Double],
) -> Array[Double] raise SurfacesError {
  let inner = extra.map(x => (x, 1))
  let last = self.at.length() - 1
  for i in 1..<last {
    let (x, m) = (at(self.at, i), at(self.times, i))
    let cont = self.degree - m - 1
    if cont < 0 && !(m == self.degree && smooth(x)) {
      raise NotCovered("the offset of a spline surface with a crease")
    }
    inner.push((x, DEGREE - cont.clamp(min=0, max=DEGREE - 1)))
  }
  inner.sort_by((a, b) => a.0.compare(b.0))
  let out = Array::make(DEGREE + 1, at(self.at, 0))
  for k in inner {
    for _ in 0..<k.1 {
      out.push(k.0)
    }
  }
  out.append(Array::make(DEGREE + 1, at(self.at, last)))
  out
}

///|
/// `greville_of`.
fn greville(knots : Array[Double], degree : Int32) -> Array[Double] {
  let scale = 1.0 / degree.to_double()
  Array::makei(knots.length() - degree - 1, i => {
    let mut sum = 0.0
    for k in 1..<(degree + 1) {
      sum += knots[i + k]
    }
    sum * scale
  })
}

///|
fn interpolant(
  degree : Int32,
  knots : Array[Double],
  nodes : Array[Double],
) -> @nurbs.Interpolant raise SurfacesError {
  let (lo, hi) = (at(knots, 0), at(knots, knots.length() - 1))
  @nurbs.Interpolant::new(
    @nurbs.Space::new(degree, knots),
    nodes.map(t => @nurbs.Cond::{ t: fmin(fmax(t, lo), hi), der: 0, }),
  ) catch {
    _ => raise NotCovered("the offset of a spline surface with uneven knots")
  }
}

///|
/// The two ends of the curve through `line` made one point with one tangent: `close_seam`.
fn close_seam(
  line : Array[@geom.HPoint],
  k : Array[Double],
) -> Unit raise SurfacesError {
  let n = line.length()
  let l = k.length() - 1
  if n < DEGREE + 1 {
    raise Broken("a seam's curve")
  }
  let c0 = (at(k, DEGREE + 1) - at(k, 1)) / DEGREE.to_double()
  let c1 = (at(k, l - 1) - at(k, l - DEGREE - 1)) / DEGREE.to_double()
  let read = (i : Int32) => v3(line[i].x, line[i].y, line[i].z)
  let (p0, p1, q1, q0) = (read(0), read(1), read(n - 2), read(n - 1))
  let mid = (p0 + q0).scale(0.5)
  let tangent = ((p1 - p0).scale(1.0 / c0) + (q0 - q1).scale(1.0 / c1)).scale(
    0.5,
  )
  line[0] = hp(mid, 1.0)
  line[1] = hp(mid + tangent.scale(c0), 1.0)
  line[n - 2] = hp(mid - tangent.scale(c1), 1.0)
  line[n - 1] = hp(mid, 1.0)
}

///|
/// A spline face to be moved: its surface, the side it faces and its parameters.
priv struct Skin {
  surface : @brep.Surface
  sign : Double
  u : (Double, Double)
  v : (Double, Double)
}

///|
/// The point at `(u, v)`, the way the face faces there and the size of its patch.
fn Skin::at(
  self : Skin,
  u : Double,
  v : Double,
) -> (@values.Vec3, @values.Vec3, Double) raise SurfacesError {
  let (p, a, b) = surface_at(self.surface, u, v)
  let n = a.cross(b)
  let size = n.len()
  if !(size > 1.0e-9 * a.len() * b.len() && size > 1.0e-12) {
    raise NotCovered("the offset of a spline surface that comes to a point")
  }
  (p, n.scale(self.sign / size), size)
}

///|
/// The breaks of both ways.
fn Skin::breaks(self : Skin) -> (Breaks, Breaks) raise SurfacesError {
  let (a, b) = match self.surface {
    Spline(u_knots~, v_knots~, points~) =>
      (
        Breaks::of(u_knots, points.length()),
        Breaks::of(v_knots, at(points, 0).length()),
      )
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (
        Breaks::of(u_knots, homogeneous.length()),
        Breaks::of(v_knots, at(homogeneous, 0).length()),
      )
    s => raise NotCovered("offsetting a face on \{kind_of(s)}")
  }
  for x in [(a, self.u), (b, self.v)] {
    let (breaks, (lo, hi)) = x
    let last = breaks.at.length() - 1
    let clamped = at(breaks.times, 0) == breaks.degree + 1 &&
      at(breaks.times, last) == breaks.degree + 1
    if !clamped || at(breaks.at, 0) != lo || at(breaks.at, last) != hi {
      raise NotCovered("the offset of part of a spline surface")
    }
  }
  (a, b)
}

///|
/// Whether offsets by `d` of the two sides of the parameter `k` (of u, or of v), or of the
/// domain's two ends where `k` is None, meet within half of `tol`: `joint_meets` and
/// `seam_meets`, at samples.
fn Skin::meets(
  self : Skin,
  k : Double?,
  of_u : Bool,
  d : Double,
  tol : Double,
) -> Bool raise SurfacesError {
  let (along, whole) = if of_u { (self.v, self.u) } else { (self.u, self.v) }
  let hair = 1.0e-11 * (whole.1 - whole.0)
  let (a, b) = match k {
    Some(k) => (k - hair, k)
    None => (whole.1, whole.0)
  }
  for i in 0..<17 {
    let t = along.0 + (along.1 - along.0) * i.to_double() / 16.0
    let (p, q) = if of_u {
      (self.at(a, t), self.at(b, t))
    } else {
      (self.at(t, a), self.at(t, b))
    }
    if k is None && p.0.dist(q.0) > 0.5 * tol {
      return false
    }
    if p.1.dist(q.1) * d.abs() > 0.5 * tol {
      return false
    }
  }
  true
}

///|
/// The surface moved by `d`, to within `tol`: `offset_net`.
fn Skin::moved(
  self : Skin,
  d : Double,
  tol : Double,
) -> @brep.Surface raise SurfacesError {
  let (bu, bv) = self.breaks()
  if self.turned() is Some(rev) {
    return self.moved_turned(rev, d, tol)
  }
  let seams = (self.meets(None, true, d, tol), self.meets(None, false, d, tol))
  let extra_u = []
  let extra_v = []
  for _ in 0..<MAX_ROUNDS {
    let ku = bu.offset_knots(x => self.meets(Some(x), true, d, tol), extra_u)
    let kv = bv.offset_knots(x => self.meets(Some(x), false, d, tol), extra_v)
    let (gu, gv) = (greville(ku, DEGREE), greville(kv, DEGREE))
    let grid = gu.map(u => {
      gv.map(v => {
        let (p, n, _) = self.at(
          fmin(fmax(u, self.u.0), self.u.1),
          fmin(fmax(v, self.v.0), self.v.1),
        )
        hp(p + n.scale(d), 1.0)
      })
    })
    let along_u = interpolant(DEGREE, ku, gu)
    let along_v = interpolant(DEGREE, kv, gv)
    let fit = (way : @nurbs.Interpolant, values : Array[@geom.HPoint]) => {
      way.fit(values) catch {
        _ =>
          raise NotCovered("the offset of a spline surface with uneven knots")
      }
    }
    let cols = Array::makei(gv.length(), j => {
      let col = fit(along_u, grid.map(r => r[j]))
      if seams.0 {
        close_seam(col, ku)
      }
      col
    })
    let points = Array::makei(gu.length(), i => {
      let row = fit(along_v, cols.map(c => c[i]))
      if seams.1 {
        close_seam(row, kv)
      }
      row.map(h => v3(h.x, h.y, h.z))
    })
    let made : @brep.Surface = Spline(u_knots=ku, v_knots=kv, points~)
    let (us, vs) = (distinct(ku), distinct(kv))
    let split_u : Array[Double] = []
    let split_v : Array[Double] = []
    let mut worst = 0.0
    for i in 1..<us.length() {
      for j in 1..<vs.length() {
        let box = ((us[i - 1], us[i]), (vs[j - 1], vs[j]))
        let (bound, bends_u) = self.patch_bound(made, d, box)
        worst = fmax(worst, bound)
        if bound > tol {
          if bends_u {
            split_u.push(0.5 * (us[i - 1] + us[i]))
          } else {
            split_v.push(0.5 * (vs[j - 1] + vs[j]))
          }
        }
      }
    }
    if worst <= tol {
      self.unfolded(made, us, vs)
      return made
    }
    split_u.sort()
    split_v.sort()
    let split_u = distinct(split_u)
    let split_v = distinct(split_v)
    extra_u.append(split_u)
    extra_v.append(split_v)
    if extra_u.length() > MAX_SPANS ||
      extra_v.length() > MAX_SPANS ||
      (us.length() + split_u.length()) * (vs.length() + split_v.length()) >
      MAX_PATCHES {
      break
    }
  }
  raise NotCovered("the offset of a spline surface that needs too fine a net")
}

///|
/// How far the net lies from the true offset over a patch, and whether that bends more along u
/// than along v: `sampled_patch_bound`.
fn Skin::patch_bound(
  self : Skin,
  made : @brep.Surface,
  d : Double,
  box : ((Double, Double), (Double, Double)),
) -> (Double, Bool) raise SurfacesError {
  let ((a, b), (c, e)) = box
  let place = (i : Int32) => (i.to_double() + 0.5) / PATCH_SAMPLES.to_double()
  let mut worst = 0.0
  let exact = Array::makei(PATCH_SAMPLES, i => {
    let u = a + (b - a) * place(i)
    Array::makei(PATCH_SAMPLES, j => {
      let v = c + (e - c) * place(j)
      let (p, n, _) = self.at(u, v)
      let there = p + n.scale(d)
      worst = fmax(worst, there.dist(surface_at(made, u, v).0))
      there
    })
  })
  let half = PATCH_SAMPLES / 2
  let last = PATCH_SAMPLES - 1
  let sag = (a : @values.Vec3, m : @values.Vec3, b : @values.Vec3) => {
    (a + b - m.scale(2.0)).len()
  }
  let mut bend_u = 0.0
  let mut bend_v = 0.0
  for k in 0..<PATCH_SAMPLES {
    bend_u = fmax(bend_u, sag(exact[0][k], exact[half][k], exact[last][k]))
    bend_v = fmax(bend_v, sag(exact[k][0], exact[k][half], exact[k][last]))
  }
  (SAMPLED_BOUND_FACTOR * worst, bend_u >= bend_v)
}

///|
/// Raises where the moved surface turns over, or nearly: the face curves more than the distance.
fn Skin::unfolded(
  self : Skin,
  made : @brep.Surface,
  us : Array[Double],
  vs : Array[Double],
) -> Unit raise SurfacesError {
  let fine = (x : Array[Double]) => {
    let out = [x[0]]
    let parts = if x.length() < 6 { 8 } else { 3 }
    for i in 1..<x.length() {
      for j in 1..<(parts + 1) {
        out.push(
          x[i - 1] + (x[i] - x[i - 1]) * j.to_double() / parts.to_double(),
        )
      }
    }
    out
  }
  for u in fine(us) {
    for v in fine(vs) {
      let (_, n, size) = self.at(u, v)
      let (_, a, b) = surface_at(made, u, v)
      if !(a.cross(b).dot(n) * self.sign >= 0.02 * size) {
        raise NotCovered("offsetting a spline surface by more than it curves")
      }
    }
  }
}

///|
/// Points over the face and the way it faces at each, and how far neighbours lie apart.
fn Skin::spread(
  self : Skin,
  n : Int32,
) -> (Array[(@values.Vec3, @values.Vec3)], Double) raise SurfacesError {
  let out : Array[(@values.Vec3, @values.Vec3)] = []
  let mut step = 0.0
  for i in 0..<n {
    for j in 0..<n {
      let s = i.to_double() / (n - 1).to_double()
      let t = j.to_double() / (n - 1).to_double()
      let (p, d, _) = self.at(
        self.u.0 + (self.u.1 - self.u.0) * s,
        self.v.0 + (self.v.1 - self.v.0) * t,
      )
      if j > 0 {
        step = fmax(step, p.dist(at(out, out.length() - 1).0))
      }
      if i > 0 {
        step = fmax(step, p.dist(at(out, out.length() - n).0))
      }
      out.push((p, d))
    }
  }
  (out, step)
}

///|
/// Raises where a point moved by one of `ds` comes nearer to another part of the sheet than to
/// the part it left: there the moved sheet, or the wall between, would run into itself.
fn Net::none_meet(self : Net, ds : Array[Double]) -> Unit raise SurfacesError {
  let skins = self.skins()
  let count = skins.length()
  let n = if count <= 2 {
    33
  } else if count <= 8 {
    17
  } else if count <= 32 {
    9
  } else {
    raise NotCovered("offsetting a sheet of so many spline surfaces")
  }
  let squared = (v : @values.Vec3) => v.dot(v)
  let points = []
  let mut step = 0.0
  for s in skins {
    let (p, h) = s.spread(n)
    points.append(p)
    step = fmax(step, h)
  }
  for d in ds {
    let reach = d * d + 0.5 * step * step
    for a in points {
      let q = a.0 + a.1.scale(d)
      for b in points {
        if squared(q - b.0) < reach && squared(a.0 - b.0) > 9.0 * step * step {
          raise NotCovered("an offset of a spline surface that may meet itself")
        }
      }
    }
  }
}

///|
/// The ends of a use that runs along a whole side of its face's box.
fn NUse::side(
  self : NUse,
  f : NFace,
) -> (@values.Vec2, @values.Vec2) raise SurfacesError {
  guard self.pcurve is Spline(points=[a, b], ..) else {
    raise NotCovered("the offset of a trimmed spline surface")
  }
  let ((u0, u1), (v0, v1)) = f.domain
  let level = (x : Double, y : Double, lo : Double, hi : Double) => {
    let hair = 1.0e-9 * (hi - lo)
    (x - y).abs() <= hair && ((x - lo).abs() <= hair || (x - hi).abs() <= hair)
  }
  let whole = (x : Double, y : Double, lo : Double, hi : Double) => {
    let hair = 1.0e-9 * (hi - lo)
    (fmin(x, y) - lo).abs() <= hair && (fmax(x, y) - hi).abs() <= hair
  }
  guard (level(a.x, b.x, u0, u1) && whole(a.y, b.y, v0, v1)) ||
    (level(a.y, b.y, v0, v1) && whole(a.x, b.x, u0, u1)) else {
    raise NotCovered("the offset of a trimmed spline surface")
  }
  (a, b)
}

///|
/// A curve along a side of a net: its degree goes by its knots.
priv struct Row {
  knots : Array[Double]
  points : Array[@geom.HPoint]
}

///|
fn Row::curve(self : Row) -> @brep.Curve {
  if self.points.iter().all(p => p.w == 1.0) {
    Spline(
      knots=self.knots.copy(),
      points=self.points.map(p => v3(p.x, p.y, p.z)),
    )
  } else {
    RationalSpline(knots=self.knots.copy(), homogeneous=self.points.copy())
  }
}

///|
/// The side of the net `s` from `a` to `b`, over `interval`.
fn side_row(
  s : @brep.Surface,
  domain : ((Double, Double), (Double, Double)),
  a : @values.Vec2,
  b : @values.Vec2,
  interval : (Double, Double),
) -> Row raise SurfacesError {
  let (u_knots, v_knots, points) = match s {
    Spline(u_knots~, v_knots~, points~) =>
      (u_knots, v_knots, points.map(r => r.map(p => hp(p, 1.0))))
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (u_knots, v_knots, homogeneous)
    _ => raise Broken("a skin that isn't a net")
  }
  let ((u0, u1), (v0, v1)) = domain
  let along_v = (a.x - b.x).abs() * (v1 - v0) < (a.y - b.y).abs() * (u1 - u0)
  let (knots, row, from, to) = if along_v {
    let i = if a.x - u0 < u1 - a.x { 0 } else { points.length() - 1 }
    (v_knots, at(points, i).copy(), a.y, b.y)
  } else {
    let j = if a.y - v0 < v1 - a.y { 0 } else { at(points, 0).length() - 1 }
    (u_knots, points.map(r => at(r, j)), a.x, b.x)
  }
  let (t0, t1) = if to > from { interval } else { (interval.1, interval.0) }
  let (lo, hi) = (at(knots, 0), at(knots, knots.length() - 1))
  let mapped = knots.map(k => {
    if k == lo {
      t0
    } else if k == hi {
      t1
    } else {
      t0 + (t1 - t0) * (k - lo) / (hi - lo)
    }
  })
  if !(to > from) {
    mapped.rev_in_place()
    row.rev_in_place()
  }
  { knots: mapped, points: row, }
}

///|
/// Two rows on one set of knots, neither changed.
fn alike(a : Row, b : Row) -> (Row, Row) raise SurfacesError {
  if a.knots == b.knots {
    return (a, b)
  }
  let (ba, bb) = (
    Breaks::of(a.knots, a.points.length()),
    Breaks::of(b.knots, b.points.length()),
  )
  let degree = if ba.degree > bb.degree { ba.degree } else { bb.degree }
  // the breaks of both, each as often as the less smooth of the two needs it
  let need : Array[(Double, Int32)] = []
  let last = ba.at.length() - 1
  let hair = 1.0e-12 * (at(ba.at, last) - at(ba.at, 0))
  for breaks in [ba, bb] {
    for i in 1..<(breaks.at.length() - 1) {
      let x = at(breaks.at, i)
      let n = degree - breaks.degree + at(breaks.times, i)
      match need.search_by(k => (k.0 - x).abs() <= hair) {
        Some(j) => if n > need[j].1 { need[j] = (need[j].0, n) }
        None => need.push((x, n))
      }
    }
  }
  need.sort_by((a, b) => a.0.compare(b.0))
  let knots = Array::make(degree + 1, at(ba.at, 0))
  for k in need {
    for _ in 0..<k.1 {
      knots.push(k.0)
    }
  }
  knots.append(Array::make(degree + 1, at(ba.at, last)))
  let nodes = greville(knots, degree)
  let way = interpolant(degree, knots, nodes)
  let again = (r : Row, breaks : Breaks) => {
    let own = @nurbs.Space::new(breaks.degree, r.knots) catch {
      _ => raise NotCovered("the offset of a spline surface with uneven knots")
    }
    let points = way.fit(way.conds().map(c => own.eval(r.points, c.t, 0))) catch {
      _ => raise NotCovered("the offset of a spline surface with uneven knots")
    }
    let plain = r.points.iter().all(p => p.w == 1.0)
    let row : Row = {
      knots,
      points: if plain {
        points.map(p => { ..p, w: 1.0, })
      } else {
        points
      },
    }
    row
  }
  (again(a, ba), again(b, bb))
}

///|
fn Net::skins(self : Net) -> Array[Skin] raise SurfacesError {
  self.faces.map(f => {
    let surface = f.parameters()
    guard surface is (Spline(..) | RationalSpline(..)) else {
      raise NotCovered("offsetting a face on \{kind_of(surface)}")
    }
    let skin : Skin = {
      surface,
      sign: if f.forward {
        1.0
      } else {
        -1.0
      },
      u: f.domain.0,
      v: f.domain.1,
    }
    skin
  })
}

///|
/// The sides of the faces' nets by the number of the edge they run along.
fn Net::rows(self : Net) -> Map[Int32, Row] raise SurfacesError {
  let out : Map[Int32, Row] = Map([])
  for f in self.faces {
    for l in f.loops {
      for u in l {
        if !out.contains(u.edge) {
          out[u.edge] = u.row_on(
            f,
            f.parameters(),
            at(self.edges, u.edge).interval,
          )
        }
      }
    }
  }
  out
}

///|
/// The loop of a face that covers the whole of its net.
fn NFace::whole_loop(self : NFace) -> Array[NUse]? raise SurfacesError {
  guard self.loops is [l] && l.length() == 4 else { return None }
  for u in l {
    if !u.is_side(self) {
      return None
    }
  }
  Some(l)
}

///|
/// The sheet moved by `d`, and the sides of its nets by the number of the edge they run along.
/// Every vertex, edge and face keeps its number.
fn Net::moved_skins(
  self : Net,
  d : Double,
) -> (Net, Map[Int32, Row]) raise SurfacesError {
  let skins = self.skins()
  let net = Net::new(self.tolerance)
  let vertices : Array[@brep.Vertex?] = self.vertices.map(_ => None)
  let edges : Array[NEdge?] = self.edges.map(_ => None)
  let rows : Map[Int32, Row] = Map([])
  for i, f in self.faces {
    let skin = at(skins, i)
    let surface = skin.moved(d, fmin(self.tolerance, FIT_TOLERANCE))
    for u in f.loops.flatten() {
      let e = at(self.edges, u.edge)
      let (a, b) = (
        pcurve_at(u.pcurve, e.interval.0).0,
        pcurve_at(u.pcurve, e.interval.1).0,
      )
      for end in [(e.ends.0, a), (e.ends.1, b)] {
        let (p, n, _) = skin.at(end.1.x, end.1.y)
        let point = p + n.scale(d)
        let old = at(self.vertices, end.0)
        if old.point.dist(p) > 2.0 * FIT_TOLERANCE {
          raise NotCovered("the offset of a spline surface off its corners")
        }
        match at(vertices, end.0) {
          None => put(vertices, end.0, Some({ ..old, point, }))
          Some(was) =>
            if was.point.dist(point) > SKIN_SMOOTH {
              raise NotCovered("offsetting a sheet with a sharp edge")
            }
        }
      }
      let row = u.row_on(f, surface, e.interval)
      let curve = row.curve()
      match at(edges, u.edge) {
        None => {
          rows[u.edge] = row
          put(edges, u.edge, Some({ ..e, curve, nurbs: None, }))
        }
        Some(was) =>
          if apart(was.curve, curve, e.interval) > 2.0 * FIT_TOLERANCE {
            raise NotCovered("offsetting a sheet with a sharp edge")
          }
      }
    }
    net.faces.push({ ..f, surface, nurbs: None, })
  }
  for i, v in vertices {
    net.vertices.push(v.unwrap_or(at(self.vertices, i)))
  }
  for i, e in edges {
    net.edges.push(e.unwrap_or(at(self.edges, i)))
  }
  (net, rows)
}

///|
/// How far two curves lie apart at worst, parameter by parameter.
fn apart(
  a : @brep.Curve,
  b : @brep.Curve,
  interval : (Double, Double),
) -> Double raise SurfacesError {
  let mut worst = 0.0
  for i in 0..<33 {
    let t = interval.0 + (interval.1 - interval.0) * i.to_double() / 32.0
    worst = fmax(worst, curve_at(a, t).0.dist(curve_at(b, t).0))
  }
  worst
}

///|
/// Face `k` alone, moved by `d` the way it faces.
fn Net::moved_skin(
  self : Net,
  k : Int32,
  d : Double,
) -> Net raise SurfacesError {
  let part = Net::new(self.tolerance)
  let vertex : Map[Int32, Int32] = Map([])
  let edge : Map[Int32, Int32] = Map([])
  let vertex_of = (v : Int32) => {
    match vertex.get(v) {
      Some(n) => n
      None => {
        let n = part.vertices.length()
        part.vertices.push(at(self.vertices, v))
        vertex[v] = n
        n
      }
    }
  }
  let f = at(self.faces, k)
  let loops = f.loops.map(l => {
    l.map(u => {
      let n = match edge.get(u.edge) {
        Some(n) => n
        None => {
          let e = at(self.edges, u.edge)
          let ends = (vertex_of(e.ends.0), vertex_of(e.ends.1))
          let n = part.edges.length()
          part.edges.push({ ..e, ends, })
          edge[u.edge] = n
          n
        }
      }
      { ..u, edge: n, }
    })
  })
  part.faces.push({ ..f, loops, })
  let part = part.shrunk()
  part.none_meet([d])
  part.moved_skins(d).0
}

///|
/// Whether two edges, not one, run through the same places, either way round: a slit.
fn Net::slit_between(
  self : Net,
  a : Int32,
  b : Int32,
) -> Bool raise SurfacesError {
  if a == b {
    return false
  }
  let points = (i : Int32) => {
    let e = at(self.edges, i)
    let (t0, t1) = e.interval
    [0.0, 0.25, 0.5, 0.75, 1.0].map(k => {
      curve_at(e.parameters(), t0 + (t1 - t0) * k).0
    })
  }
  let p = points(a)
  let q = points(b)
  let near = (k : (Int32) -> Int32) => {
    Array::makei(5, i => p[i].dist(q[k(i)]) <= 2.0 * FIT_TOLERANCE).all(x => x)
  }
  near(i => i) || near(i => 4 - i)
}

///|
/// The least thicknesses of a spline sheet built here. The offset is fitted, by the original
/// from a body that has been trimmed and shrunk before, which can't be followed: over some 300
/// designs its volume per area differs from ours by up to 7.1e-7 mm where the sheet is moved
/// both ways, 6.5e-7 where a turned one is moved one way and 2.7e-7 for others. A thinner body
/// could differ by more than a millionth. (Turned sheets of several walls, as saved before `faced`:
/// up to 7.4e-7 and once 1.6e-6, over the 75 of fuzz pack 484000.)
const THIN_BOTH : Double = 1.0

///|
const THIN_TURNED : Double = 0.65

///|
const THIN : Double = 0.3

///|
/// `thicken` for a sheet of spline faces that run smoothly on from one another.
fn thicken_skins(
  net : Net,
  numbers : Array[Int32?],
  thickness : Double,
  symmetric : Bool,
) -> Made raise SurfacesError {
  let count = net.uses()
  let number = net.edges.length()
  let d = if symmetric { thickness.abs() } else { thickness }
  for f in net.faces {
    guard f.whole_loop() is Some(l) else { continue }
    if net.slit_between(l[0].edge, l[2].edge) ||
      net.slit_between(l[1].edge, l[3].edge) {
      // a blend between closed rims: the original's thickening fails on all of these, and does
      // build those whose seam is one edge, as a loft's
      raise NotCovered("thickening a spline surface with a slit along its seam")
    }
  }
  let least = if net
    .skins()
    .iter()
    .all(s => s.turned() is Some({ round: Some(_), .. })) {
    // turned arcs are moved exactly
    0.0
  } else if symmetric {
    THIN_BOTH
  } else if net.skins().iter().any(s => s.turned() is Some(_)) {
    THIN_TURNED
  } else {
    THIN
  }
  if d.abs() < least {
    raise NotCovered("thickening a spline surface by less than \{least} mm")
  }
  // the original fits such a ring's offset to a few millionths of a millimetre once other walls hold it,
  // and leaves another edge at some of them
  if least > 0.0 &&
    net.faces.length() > 1 &&
    net.skins().iter().any(s => s.nearly_ring()) {
    raise NotCovered("thickening a bend a rounding off its profile's plane")
  }
  let sheet = net
  let net = net.shrunk()
  let (near, far) = if symmetric {
    net.none_meet([-d / 2.0, d / 2.0])
    (net.moved_skins(-d / 2.0), net.moved_skins(d / 2.0))
  } else {
    let made = net.moved_skins(d)
    net.none_meet([0.0, d])
    // The sheet's own faces stay as they were: pieces of one surface still share it.
    ((sheet, net.rows()), made)
  }
  let base = near.0
  let out = Net::new(net.tolerance)
  out.vertices.append(base.vertices)
  out.vertices.append(far.0.vertices)
  let corners = base.vertices.length()
  out.edges.append(base.edges)
  for e in far.0.edges {
    out.edges.push({ ..e, ends: (e.ends.0 + corners, e.ends.1 + corners), })
  }
  let post : Map[Int32, Int32] = Map([])
  let post_at = (v : Int32) => {
    match post.get(v) {
      Some(n) => n
      None => {
        let n = out.edges.length()
        out.edges.push({
          curve: Line(
            start=at(out.vertices, v).point,
            end=at(out.vertices, v + corners).point,
          ),
          nurbs: None,
          interval: (0.0, 1.0),
          ends: (v, v + corners),
          tolerance: net.tolerance,
        })
        post[v] = n
        n
      }
    }
  }
  let old_of : Map[Int32, Int32] = Map([])
  for k, n in numbers {
    if n is Some(n) {
      old_of[n] = k
    }
  }
  let line = (a : @values.Vec2, b : @values.Vec2, s0 : Double, s1 : Double) => {
    let c : @brep.Curve2 = Spline(knots=[s0, s0, s1, s1], points=[a, b])
    c
  }
  let ahead = d > 0.0
  for i, f in base.faces {
    for u in f.loops.flatten() {
      if at(count, u.edge) != 1 {
        continue
      }
      let e = at(out.edges, u.edge)
      let (t0, t1) = e.interval
      guard near.1.get(u.edge) is Some(low) && far.1.get(u.edge) is Some(high) else {
        raise Broken("a wall without its sides")
      }
      if apart(e.parameters(), low.curve(), e.interval) > SKIN_SMOOTH {
        raise NotCovered("thickening a spline surface off its edges")
      }
      let from : @brep.FaceHistory = {
        origins: [Edge(operand=0, edge=found(old_of, u.edge))],
        change: Generated,
      }
      let sense = (u.forward == f.forward) == ahead
      if out.flat_wall(u.edge, u.edge + number, post_at, sense, from) {
        continue
      }
      let (low, high) = alike(low, high)
      let plain = low.points.iter().all(p => p.w == 1.0) &&
        high.points.iter().all(p => p.w == 1.0)
      let across = [0.0, 0.0, 1.0, 1.0]
      let surface : @brep.Surface = if plain {
        Spline(
          u_knots=low.knots.copy(),
          v_knots=across,
          points=Array::makei(low.points.length(), i => {
            [low.points[i], high.points[i]].map(p => v3(p.x, p.y, p.z))
          }),
        )
      } else {
        RationalSpline(
          u_knots=low.knots.copy(),
          v_knots=across,
          homogeneous=Array::makei(low.points.length(), i => {
            [low.points[i], high.points[i]]
          }),
        )
      }
      let first = post_at(e.ends.0)
      let last = post_at(e.ends.1)
      out.faces.push({
        surface,
        nurbs: None,
        domain: ((t0, t1), (0.0, 1.0)),
        loops: [
          [
            {
              edge: u.edge,
              forward: true,
              pcurve: line(v2(t0, 0.0), v2(t1, 0.0), t0, t1),
            },
            {
              edge: last,
              forward: true,
              pcurve: line(v2(t1, 0.0), v2(t1, 1.0), 0.0, 1.0),
            },
            {
              edge: u.edge + number,
              forward: false,
              pcurve: line(v2(t0, 1.0), v2(t1, 1.0), t0, t1),
            },
            {
              edge: first,
              forward: false,
              pcurve: line(v2(t0, 0.0), v2(t0, 1.0), 0.0, 1.0),
            },
          ],
        ],
        forward: sense,
        from,
      })
    }
    let skin = at(far.0.faces, i)
    out.faces.push({
      ..skin,
      loops: skin.loops.map(l => l.map(u => { ..u, edge: u.edge + number, })),
      forward: f.forward == ahead,
      from: { origins: [Offset(operand=0, face=i)], change: Generated, },
    })
    out.faces.push({ ..f, forward: f.forward != ahead, })
  }
  out.made()
}

///|
/// The wall ruled from the edge `low` to `high`, on the plane it lies in; `false`, with nothing
/// made, where it lies in none (`replace_planar_chart` in
/// solidcore-offset/src/offset/offset_executive/p2.rs, with its measure of flat and its axes).
/// `forward`: it faces as low's direction times the way across does.
fn Net::flat_wall(
  self : Net,
  low : Int32,
  high : Int32,
  post_at : (Int32) -> Int32 raise SurfacesError,
  forward : Bool,
  from : @brep.FaceHistory,
) -> Bool raise SurfacesError {
  let a = at(self.edges, low)
  let b = at(self.edges, high)
  let (fa, fb) = (a.form(), b.form())
  let points = [..fa.points, ..fb.points].map(plain)
  let o = at(points, 0)
  let mut far = @values.vec3(0.0, 0.0, 0.0)
  for p in points {
    if (p - o).len() > far.len() {
      far = p - o
    }
  }
  let mut n = @values.vec3(0.0, 0.0, 0.0)
  for p in points {
    let m = far.cross(p - o)
    if m.len() > n.len() {
      n = m
    }
  }
  if n.len() <= 1.0e-12 * (1.0 + far.len()) {
    return false
  }
  let n = unit_of(n)
  let mut least = 0.0
  let mut most = 0.0
  for p in points {
    let h = (p - o).dot(n)
    least = fmin(least, h)
    most = fmax(most, h)
  }
  guard (most - least) / 2.0 < 1.0e-12 * (1.0 + far.len()) else { return false }
  let middle = (e : NEdge) => {
    curve_at(e.parameters(), (e.interval.0 + e.interval.1) / 2.0)
  }
  let (p, way) = middle(a)
  let n = if way.cross(middle(b).0 - p).dot(n) < 0.0 { -n } else { n }
  let along = if n.y.abs() < n.x.abs() && n.y.abs() <= n.z.abs() {
    v3(0.0, 1.0, 0.0)
  } else if n.z.abs() < n.x.abs() {
    v3(0.0, 0.0, 1.0)
  } else {
    v3(1.0, 0.0, 0.0)
  }
  let x = unit_of(along - n.scale(along.dot(n)))
  let y = n.cross(x)
  let use_ = (edge, forward) => {
    let form = at(self.edges, edge).form()
    ({ edge, forward, pcurve: form.on_plane(o, x, y), } : NUse)
  }
  let loops = if a.ends.0 == a.ends.1 {
    // round and back: no seam is left on the plane
    let inner = uv_box([[use_(low, true)]])
    let outer = uv_box([[use_(high, true)]])
    guard (inner, outer) is (Some(i), Some(j)) else { return false }
    if i.0.1 - i.0.0 > j.0.1 - j.0.0 {
      [[use_(low, true)], [use_(high, false)]]
    } else {
      [[use_(high, false)], [use_(low, true)]]
    }
  } else {
    let first = post_at(a.ends.0)
    let last = post_at(a.ends.1)
    [[use_(low, true), use_(last, true), use_(high, false), use_(first, false)]]
  }
  guard uv_box(loops) is Some(domain) else {
    raise Broken("a wall with no size")
  }
  self.faces.push({
    surface: Plane(origin=o, u_axis=x, v_axis=y),
    nurbs: None,
    domain,
    loops,
    forward,
    from,
  })
  true
}
