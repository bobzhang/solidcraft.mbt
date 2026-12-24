// New in this port: a pipe along free-form curves in space, closed ones too. The original
// (crates/kernel-solidcore/src/point_path.rs over solidcore-ops' `curve_sweep`) skins the wall
// through sections; here the wall is the same pipe surface held to 1e-8 of its radius. The proof
// that the pipe is clear of itself follows solidcore-sweep/src/sweep/canal.rs.

///|
/// One polynomial span of the path: control points, and its width in the wall's parameter.
priv struct Bow {
  net : Array[@values.Vec3]
  width : Double
}

///|
fn bezier_at(net : Array[@values.Vec3], t : Double) -> @values.Vec3 {
  let row = net.copy()
  for n = row.length() - 1; n > 0; n = n - 1 {
    for i in 0..<n {
      row[i] = row[i].scale(1.0 - t) + row[i + 1].scale(t)
    }
  }
  match row {
    [p, ..] => p
    [] => v3(0.0, 0.0, 0.0)
  }
}

///|
/// The control points of the derivative.
fn hodograph(net : Array[@values.Vec3]) -> Array[@values.Vec3] {
  let n = net.length() - 1
  if n < 1 {
    return [v3(0.0, 0.0, 0.0)]
  }
  Array::makei(n, i => (net[i + 1] - net[i]).scale(n.to_double()))
}

///|
/// The control points of the two halves.
fn bezier_halves(
  net : Array[@values.Vec3],
) -> (Array[@values.Vec3], Array[@values.Vec3]) {
  let mut row = net
  let left = []
  let right = []
  while !row.is_empty() {
    left.push(row[0])
    right.push(row[row.length() - 1])
    let old = row
    row = Array::makei(old.length() - 1, i => (old[i] + old[i + 1]).scale(0.5))
  }
  (left, right.rev())
}

///|
/// The place, the first and the second derivative by the wall's parameter.
fn Bow::derivs(
  self : Bow,
  t : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) {
  let d = hodograph(self.net)
  let w = 1.0 / self.width
  (
    bezier_at(self.net, t),
    bezier_at(d, t).scale(w),
    bezier_at(hodograph(d), t).scale(w * w),
  )
}

///|
/// Whether the control points lie along one line.
fn runs_straight(net : Array[@values.Vec3]) -> Bool {
  let n = net.length() - 1
  guard n >= 1 && unit3(net[n] - net[0]) is Some(u) else { return false }
  net
  .iter()
  .all(p => {
    let v = p - net[0]
    (v - u.scale(v.dot(u))).len() <= 1.0e-7
  })
}

///|
/// The path as polynomial spans, one running into the next at an even speed, and whether it
/// closes.
fn bows_of(path : Array[@geom.PathSpan]) -> (Array[Bow], Bool) raise LoftError {
  let nets : Array[Array[@values.Vec3]] = []
  for s in path {
    guard s.space_bezier() is Some(b) else {
      raise Unsupported("a path of splines in space with lines or arcs")
    }
    guard b.weighted_points() is Some(points) && points.length() >= 2 else {
      raise Invalid("a path segment does not evaluate")
    }
    let w = points[0].1
    if points.iter().any(p => (p.1 - w).abs() > 1.0e-14 * w.abs()) {
      raise Unsupported("a path along a conic in space")
    }
    let net = points.map(p => p.0)
    if !net.iter().all(p => p.is_finite()) {
      raise Invalid("a path segment does not evaluate")
    }
    if runs_straight(net) {
      raise Unsupported("a path of splines in space with straight stretches")
    }
    nets.push(net)
  }
  let n = nets.length()
  let ends = (k : Int32) => {
    let d = hodograph(nets[k])
    (d[0], d[d.length() - 1])
  }
  // the turn from span i to span j
  let meet = (i : Int32, j : Int32) => {
    let gap = distance(nets[i][nets[i].length() - 1], nets[j][0])
    if gap > 1.0e-5 {
      raise Invalid("the path curves are not connected end to end")
    }
    guard unit3(ends(i).1) is Some(a) && unit3(ends(j).0) is Some(b) else {
      raise Unsupported("a path that stands still at the end of a curve")
    }
    if a.dot(b) < @det.cos(1.0e-3) {
      raise Unsupported("a path with a corner at the end of a spline")
    }
    if gap > 1.0e-7 || a.cross(b).len() > 1.414e-6 {
      raise Unsupported("a path whose curves only nearly run on smoothly")
    }
  }
  for i in 1..<n {
    meet(i - 1, i)
  }
  let gap = distance(nets[n - 1][nets[n - 1].length() - 1], nets[0][0])
  let closed = gap <= 1.0e-6
  if closed {
    meet(n - 1, 0)
  } else if gap <= 1.0e-4 {
    raise Unsupported("a path whose ends almost meet")
  }
  let out : Array[Bow] = []
  let mut width = 1.0
  for i, net in nets {
    if i > 0 {
      width = width * ends(i).0.len() / ends(i - 1).1.len()
    }
    guard width > 1.0e-9 && width < 1.0e9 else {
      raise Unsupported("a path whose speed changes too much")
    }
    // a gap within the tolerance is closed at the next one's start
    let net = net.copy()
    if i > 0 {
      let before = out[i - 1].net
      net[0] = before[before.length() - 1]
    }
    if closed && i == n - 1 {
      net[net.length() - 1] = out.get(0).map_or(net[0], b => b.net[0])
    }
    out.push({ net, width, })
  }
  (out, closed)
}

///|
/// A place on the path with the axes of its section and the rates they turn at. Where the path's
/// curvature jumps, as it does where the spans of a spline drawn in space meet, the rates up to
/// the place are others than those from it on (`dx_before`, `dy_before`).
priv struct Post {
  u : Double
  o : @values.Vec3
  x : @values.Vec3
  y : @values.Vec3
  d : @values.Vec3
  dx : @values.Vec3
  dy : @values.Vec3
  dx_before : @values.Vec3
  dy_before : @values.Vec3
  jumps : Bool
}

///|
/// The sections at every `1 / each`th of the spans, their axes led along without turning about
/// the path (Wang and others' double reflection), and round a closed path turned evenly so that
/// the last is the first.
fn posts_of(
  bows : Array[Bow],
  closed : Bool,
  each : Int32,
  x0 : @values.Vec3,
  radius : Double,
) -> Array[Post] raise LoftError {
  let steps = 8
  let first = at(bows, 0).derivs(0.0)
  let unit = (d : @values.Vec3) => {
    match unit3(d) {
      Some(u) => u
      None => raise Unsupported("a path that stands still on its way")
    }
  }
  let t0 = unit(first.1)
  let r0 = unit(x0 - t0.scale(x0.dot(t0)))
  // bare: parameter, place, tangent, x, the derivative, and the second one up to here and on
  let bare = [(0.0, first.0, t0, r0, first.1, first.2, first.2)]
  let mut from = 0.0
  let mut p = first.0
  let mut t = t0
  let mut r = r0
  for k_bow, b in bows {
    for i in 0..<each {
      let mut last = (p, first.1, first.2)
      for k in 1..<=steps {
        let s = (i * steps + k).to_double() / (each * steps).to_double()
        last = b.derivs(s)
        let q = last.0
        let next = unit(last.1)
        let v1 = q - p
        let c1 = v1.dot(v1)
        if !(c1 > 0.0) {
          raise Unsupported("a path that stands still on its way")
        }
        let rl = r - v1.scale(2.0 / c1 * v1.dot(r))
        let tl = t - v1.scale(2.0 / c1 * v1.dot(t))
        let v2 = next - tl
        let c2 = v2.dot(v2)
        let turned = if c2 > 0.0 {
          rl - v2.scale(2.0 / c2 * v2.dot(rl))
        } else {
          rl
        }
        r = unit(turned - next.scale(turned.dot(next)))
        p = q
        t = next
      }
      let u = from + b.width * ((i + 1).to_double() / each.to_double())
      let on = if i + 1 == each && bows.get(k_bow + 1) is Some(next) {
        next.derivs(0.0).2
      } else {
        last.2
      }
      bare.push((u, last.0, t, r, last.1, last.2, on))
    }
    from = from + b.width
  }
  let rate = if closed {
    let y0 = t0.cross(r0)
    -@det.atan2(r.dot(y0), r.dot(r0)) / from
  } else {
    0.0
  }
  let out : Array[Post] = []
  let n = bare.length()
  for i, b in bare {
    let (u, o, t, r, d, before, on) = b
    // one section where the path closes
    let t = if closed && (i == 0 || i == n - 1) { t0 } else { t }
    let (s, c) = (@det.sin(rate * u), @det.cos(rate * u))
    let y = t.cross(r)
    let (x, y) = if closed && i == n - 1 {
      (r0, t0.cross(r0))
    } else {
      (r.scale(c) + y.scale(s), y.scale(c) - r.scale(s))
    }
    let speed = d.len()
    let bend_of = (dd : @values.Vec3) => {
      (dd - t.scale(dd.dot(t))).scale(1.0 / speed)
    }
    let bend = bend_of(on)
    let jumps = (bend - bend_of(before)).len() * radius > 1.0e-9 * speed
    let arriving = if jumps { bend_of(before) } else { bend }
    out.push({
      u,
      o: if closed && i == n - 1 {
        bare[0].1
      } else {
        o
      },
      x,
      y,
      d,
      dx: y.scale(rate) - t.scale(x.dot(bend)),
      dy: -x.scale(rate) - t.scale(y.dot(bend)),
      dx_before: y.scale(rate) - t.scale(x.dot(arriving)),
      dy_before: -x.scale(rate) - t.scale(y.dot(arriving)),
      jumps,
    })
  }
  out
}

///|
/// The nine points of a circle about the origin, with their weights: against the clock with
/// `ahead`.
fn nine_points(
  radius : Double,
  ahead : Bool,
) -> Array[(Double, Double, Double)] {
  let h = 0.5.sqrt()
  let s = if ahead { 1.0 } else { -1.0 }
  let out = []
  for
    q in [
      (1.0, 0.0, 1.0),
      (1.0, 1.0, h),
      (0.0, 1.0, 1.0),
      (-1.0, 1.0, h),
      (-1.0, 0.0, 1.0),
      (-1.0, -1.0, h),
      (0.0, -1.0, 1.0),
      (1.0, -1.0, h),
      (1.0, 0.0, 1.0),
    ] {
    out.push((radius * q.0, s * radius * q.1, q.2))
  }
  out
}

///|
/// The wall of a circle carried through the sections, cubic along the path. It is tangent to
/// itself at every section, and at an even speed but where the path's curvature jumps.
fn tube_wall(
  posts : Array[Post],
  radius : Double,
  ahead : Bool,
) -> Skin raise LoftError {
  let circle = nine_points(radius, ahead)
  let n = posts.length()
  let row = (p : Post, by : Double) => {
    circle.map(q => {
      let at_ = p.o + p.x.scale(q.0) + p.y.scale(q.1)
      let (dx, dy) = if by < 0.0 {
        (p.dx_before, p.dy_before)
      } else {
        (p.dx, p.dy)
      }
      let d = p.d + dx.scale(q.0) + dy.scale(q.1)
      h_at(at_ + d.scale(by), q.2)
    })
  }
  let first = at(posts, 0)
  let last = at(posts, n - 1)
  let rows = [row(first, 0.0)]
  let u_knots = [first.u, first.u, first.u, first.u]
  for i in 0..<n {
    let p = posts[i]
    if i > 0 {
      rows.push(row(p, (posts[i - 1].u - p.u) / 3.0))
    }
    if p.jumps && i > 0 && i + 1 < n {
      rows.push(row(p, 0.0))
      u_knots.push(p.u)
    }
    if i + 1 < n {
      rows.push(row(p, (posts[i + 1].u - p.u) / 3.0))
    }
    if i > 0 && i + 1 < n {
      u_knots.push(p.u)
      u_knots.push(p.u)
    }
  }
  rows.push(row(last, 0.0))
  for _ in 0..<4 {
    u_knots.push(last.u)
  }
  {
    u_degree: 3,
    v_degree: 2,
    u_knots,
    v_knots: [0.0, 0.0, 0.0, 0.25, 0.25, 0.5, 0.5, 0.75, 0.75, 1.0, 1.0, 1.0],
    rows,
  }
}

///|
/// How far the wall strays from `radius` about the path, looked at between the sections.
fn tube_error(
  bows : Array[Bow],
  each : Int32,
  posts : Array[Post],
  radius : Double,
) -> Double {
  let mut worst = 0.0
  for k, b in bows {
    let d = hodograph(b.net)
    let dd = hodograph(d)
    for i in 0..<each {
      guard posts.get(k * each + i) is Some(p) &&
        posts.get(k * each + i + 1) is Some(q) else {
        return @double.infinity
      }
      let third = (q.u - p.u) / 3.0
      for s in [0.25, 0.5, 0.75] {
        let r = 1.0 - s
        for a in 0..<8 {
          let angle = a.to_double() * (PI / 4.0)
          let (x, y) = (radius * @det.cos(angle), radius * @det.sin(angle))
          let from = p.o + p.x.scale(x) + p.y.scale(y)
          let to = q.o + q.x.scale(x) + q.y.scale(y)
          let leaving = p.d + p.dx.scale(x) + p.dy.scale(y)
          let coming = q.d + q.dx_before.scale(x) + q.dy_before.scale(y)
          let place = from.scale(r * r * r) +
            (from + leaving.scale(third)).scale(3.0 * s * r * r) +
            (to - coming.scale(third)).scale(3.0 * s * s * r) +
            to.scale(s * s * s)
          // from the path's nearest place
          let mut t = (i.to_double() + s) / each.to_double()
          for _ in 0..<6 {
            let v = bezier_at(b.net, t) - place
            let way = bezier_at(d, t)
            let slope = way.dot(way) + v.dot(bezier_at(dd, t))
            if slope > 0.0 {
              t = t - v.dot(way) / slope
            }
          }
          let off = distance(place, bezier_at(b.net, t)) - radius
          worst = fmax(worst, off.abs())
        }
      }
    }
  }
  worst
}

///|
fn length_of(net : Array[@values.Vec3]) -> Double {
  let d = hodograph(net)
  integrate(t => bezier_at(d, t).len())
}

///|
/// At least the curvature anywhere on the span: infinite where its control points don't tell.
fn most_bend(net : Array[@values.Vec3]) -> Double {
  let d = hodograph(net)
  let dd = hodograph(d)
  guard unit3(net[net.length() - 1] - net[0]) is Some(way) else {
    return @double.infinity
  }
  let mut least = @double.infinity
  let mut most = 0.0
  for p in d {
    least = fmin(least, p.dot(way))
    for q in dd {
      most = fmax(most, p.cross(q).len())
    }
  }
  if least > 0.0 {
    most / (least * least * least)
  } else {
    @double.infinity
  }
}

///|
/// The curvature at `t`.
fn bend_at(net : Array[@values.Vec3], t : Double) -> Double {
  let d = hodograph(net)
  let v = bezier_at(d, t)
  let l = v.len()
  v.cross(bezier_at(hodograph(d), t)).len() / (l * l * l)
}

///|
/// A piece of the path between two of its lengths from the start.
priv struct Piece {
  net : Array[@values.Vec3]
  lo : Double
  hi : Double
  hull : Hull
}

///|
fn Piece::of(net : Array[@values.Vec3], lo : Double) -> Piece {
  { net, lo, hi: lo + length_of(net), hull: Hull::of(net), }
}

///|
fn Piece::halves(self : Piece) -> (Piece, Piece) {
  let (a, b) = bezier_halves(self.net)
  let a = Piece::of(a, self.lo)
  (a, Piece::of(b, a.hi))
}

///|
/// Refuses a path whose pipe of `radius` isn't proved to be clear of itself: it bends nowhere
/// as tight as that, places at most a quarter turn of its tightest bend apart along it have
/// discs that don't meet, and any others are more than the pipe's diameter apart.
fn refuse_tight(
  bows : Array[Bow],
  closed : Bool,
  radius : Double,
) -> Unit raise LoftError {
  let pieces : Array[Piece] = []
  let mut tightest = 0.0
  let mut from = 0.0
  for b in bows {
    // depth first, so the pieces come in order
    let left = [(Piece::of(b.net, 0.0), 0)]
    while left.pop() is Some((piece, depth)) {
      let bound = most_bend(piece.net)
      let seen = bend_at(piece.net, 0.5)
      if seen * radius >= 1.0 {
        raise Unsupported(
          "a pipe that reaches past the centre of a bend in its path",
        )
      }
      if bound * radius < 0.999999 &&
        (bound <= 1.1 * seen + 0.01 / radius || depth >= 6) {
        tightest = fmax(tightest, bound)
        pieces.push(Piece::of(piece.net, from))
        from = at(pieces, pieces.length() - 1).hi
        continue
      }
      if depth >= 16 {
        raise Unsupported("a pipe as wide as the tightest bend in its path")
      }
      let (x, y) = piece.halves()
      left.push((y, depth + 1))
      left.push((x, depth + 1))
    }
  }
  let near = if tightest > 0.0 {
    0.999 * PI / (2.0 * tightest)
  } else {
    @double.infinity
  }
  let length = from
  let margin = 2.0 * radius + 2.0 * BODY_TOL
  let mut count = 0
  let work = []
  for i in 0..<pieces.length() {
    for j in i..<pieces.length() {
      work.push((pieces[i], pieces[j]))
      while work.pop() is Some((a, b)) {
        count = count + 1
        if b.hi - a.lo <= near ||
          (closed && length - (b.lo - a.hi) <= near) ||
          a.hull.clear_of(b.hull, margin) {
          continue
        }
        if count > MOST_PAIRS ||
          fmax(a.hi - a.lo, b.hi - b.lo) <= 1.0e-3 * radius {
          raise Unsupported(
            "a pipe whose path comes back so near itself that its walls may cross",
          )
        }
        if a.lo == b.lo {
          let (x, y) = a.halves()
          work.push((x, x))
          work.push((x, y))
          work.push((y, y))
        } else if a.hi - a.lo >= b.hi - b.lo {
          let (x, y) = a.halves()
          work.push((x, b))
          work.push((y, b))
        } else {
          let (x, y) = b.halves()
          work.push((a, x))
          work.push((a, y))
        }
      }
    }
  }
}

///|
/// A wall that closes both ways, on one vertex.
fn ring_wall(
  skin : Skin,
  number : Int32,
) -> (@brep.Vertex, Array[@brep.Edge], @brep.Face) raise LoftError {
  let u : Span = {
    lo: at(skin.u_knots, 0),
    hi: at(skin.u_knots, skin.u_knots.length() - 1),
  }
  let v : Span = {
    lo: at(skin.v_knots, 0),
    hi: at(skin.v_knots, skin.v_knots.length() - 1),
  }
  let round = skin.iso_u(u.lo)
  let along = skin.transposed().iso_u(v.lo)
  let edge = (c : SectionCurve, s : Span) => {
    let e : @brep.Edge = {
      curve: Edge::Bent(c).record().0,
      nurbs: None,
      interval: (s.lo, s.hi),
      vertices: (number, number),
      tolerance: 2.0 * BODY_TOL,
      uses: [],
    }
    e
  }
  let (surface, domain) = FaceSurface::Skinned(skin).record()
  let use_ = (edge : Int32, forward : Bool, pcurve : @brep.Curve2) => {
    let e : @brep.OrientedEdge = { edge, forward, pcurve, }
    e
  }
  let e = 2 * number
  (
    { point: round.first(), tolerance: 2.0 * BODY_TOL, },
    [edge(round, v), edge(along, u)],
    {
      surface,
      nurbs: None,
      domain,
      loops: [
        Edges(edges=[
          use_(e, false, uv_line((u.lo, v.lo), (u.lo, v.hi), v)),
          use_(e + 1, true, uv_line((u.lo, v.lo), (u.hi, v.lo), u)),
          use_(e, true, uv_line((u.hi, v.lo), (u.hi, v.hi), v)),
          use_(e + 1, false, uv_line((u.lo, v.hi), (u.hi, v.hi), u)),
        ]),
      ],
    },
  )
}

///|
/// The most sections of one wall.
const MOST_POSTS : Int32 = 20000

///|
/// The pipe with circles of `radii` (the outside, then the bore) square to the path, its first
/// section's axis `x0`.
fn tube(
  path : Array[@geom.PathSpan],
  radii : Array[Double],
  x0 : @values.Vec3,
) -> Solid raise LoftError {
  let (bows, closed) = bows_of(path)
  let radius = at(radii, 0)
  refuse_tight(bows, closed, radius)
  let mut each = 1
  let mut posts = posts_of(bows, closed, each, x0, radius)
  while !(tube_error(bows, each, posts, radius) <= 1.0e-8 * radius) {
    each = 2 * each
    if each > 256 || each * bows.length() > MOST_POSTS {
      raise Unsupported("a path of splines too uneven to follow closely")
    }
    posts = posts_of(bows, closed, each, x0, radius)
  }
  let side = (l : Int32) => FaceOrigin::Side(loop_=l, segments=[[0]])
  // facing out of the body: the outside's circle runs against the clock seen from ahead, the
  // bore's with it
  let walls = []
  for l, r in radii {
    walls.push(tube_wall(posts, r, l > 0))
  }
  let solid = if closed {
    let vertices = []
    let edges = []
    let items = []
    for l, wall in walls {
      let (v, e, f) = ring_wall(wall, l)
      vertices.push(v)
      edges.append(e)
      items.push((f, true, side(l)))
    }
    numbered(vertices, edges, items)
  } else {
    let work = Work::new()
    let ends = [[], []]
    for l, wall in walls {
      work.add_wall(wall, side(l))
      let n = wall.u_knots.length()
      ends[0].push([Edge::Bent(wall.iso_u(at(wall.u_knots, 0)))])
      ends[1].push([Edge::Bent(wall.iso_u(at(wall.u_knots, n - 1)))])
    }
    let first = at(posts, 0)
    let last = at(posts, posts.length() - 1)
    work.add_flat(ends[0], -first.d, StartCap)
    work.add_flat(ends[1], last.d, EndCap)
    work.closed()
  }
  let m = @tess.measure(solid.brep) catch {
    e => raise Failed("the result can't be measured: \{e}")
  }
  let length = sum_of(bows.map(b => length_of(b.net)))
  let mut section = PI * radius * radius
  let mut round = TAU * radius
  if radii.get(1) is Some(bore) {
    section = section - PI * bore * bore
    round = round + TAU * bore
  }
  let due = section * length
  guard (m.volume - due).abs() <= 1.0e-7 * due else {
    raise Failed("a pipe of volume \{m.volume} where \{due} is due")
  }
  let due = round * length + (if closed { 0.0 } else { 2.0 * section })
  guard (m.area - due).abs() <= 1.0e-7 * due else {
    raise Failed("a pipe of area \{m.area} where \{due} is due")
  }
  solid
}
