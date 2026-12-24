// Extending a sheet past its edges: `extend` of crates/kernel-solidcore/src/surfaces.rs and
// `extend_meeting`, `picked_edges`, `up_to`, `up_to_body` of
// crates/kernel-solidcore/src/surface_extend.rs with their checks and messages. New in this port:
// the growing of flat faces and straight walls, which the original leaves to SMLib.

///|
/// How a face goes on past its edge.
#derive(Eq)
pub(all) enum ExtendMode {
  /// In its own surface.
  Natural
  /// Flat, straight on along its tangent.
  Tangent
  /// Keeping its curvature.
  Curvature
  /// A new strip off the edge at this angle, in radians.
  Law(Double)
}

///|
/// Where an extension stops.
pub(all) enum ExtendLimit {
  Distance(Double)
  /// The surface's own bounds.
  Bounds
  /// Two faces at one another.
  EachOther
  UpToPlane(@values.Plane)
  /// The surface of one face of a body, carried on.
  UpToFace(@brep.Brep, Int32)
  UpToBody(@brep.Brep)
}

///|
const MAX_DISTANCE : Double = 1.0e6

///|
const PICK_SAMPLES : Int32 = 32

///|
const RUNS_BACK : String = "the extension would run back through the face it extends: extend it a shorter distance, or in another mode"

///|
/// `body` extended past the boundary edges nearest the points `at`, as `mode` and `limit` say.
/// Its faces stay its own (operand 0), those that grew bounded differently.
///
/// Covered: a flat face past straight edges, a wall swept straight up past its ends or along its
/// rims, a cylinder's wall on round its axis, any wall flat past its ends (`Tangent`), a spline's
/// in its own surface or keeping its curvature, a turned spline's along its profile; up to a
/// plane, a flat face or a body that stops the whole extension on one flat face.
pub fn extend_sheet(
  body : @brep.Brep,
  at_points : Array[@values.Vec3],
  mode : ExtendMode,
  limit : ExtendLimit,
  neighbours~ : Bool = true,
) -> Made raise SurfacesError {
  if at_points.is_empty() {
    raise Refused("pick the edges to extend")
  }
  if at_points.length() > MAX_PICKS {
    raise Refused("too many edges picked")
  }
  if at_points.iter().any(p => !p.is_finite()) {
    raise Refused("an edge point is not finite")
  }
  match limit {
    Distance(d) => {
      if !(d.is_finite() && d > 0.0) {
        raise Refused("the extension distance must be positive")
      }
      if d > MAX_DISTANCE {
        raise Refused("the extension distance must be at most 1000000 mm")
      }
    }
    Bounds =>
      if mode != Natural {
        raise Refused(
          "only a natural extension goes back to the surface's bounds",
        )
      }
    UpToBody(_) =>
      if mode is (Tangent | Curvature) {
        raise Refused(
          "not supported yet: a tangent or curvature extension up to a whole body (pick a face of it)",
        )
      }
    EachOther =>
      if mode is Law(_) {
        raise Refused(
          "extending at each other continues each face in its own surface (natural, tangent or curvature): a law extension builds a new strip off the edges",
        )
      }
    _ => ()
  }
  if mode is Law(a) && !(a.is_finite() && a.abs() < PI / 2.0) {
    raise Refused("the law extension's angle must lie between -90° and 90°")
  }
  if limit is EachOther && at_points.length() != 2 {
    raise Refused(
      "extending at each other takes two edges: the end edge of each of two faces at the corner they share",
    )
  }
  if mode is Natural && limit is Distance(d) && neighbours {
    if flat_outline(body) {
      return pushed_out(body, at_points, d)
    }
  }
  let net = Net::of(body, 0)
  let picked = net.picked_edges(at_points)
  if mode is Law(_) {
    raise NotCovered("an extension at an angle")
  }
  match limit {
    Distance(d) => {
      net.grow(picked, d, mode)
      net.made()
    }
    Bounds => raise NotCovered("an extension back to the surface's bounds")
    EachOther => raise NotCovered("extending two faces at each other")
    UpToPlane(p) => {
      guard frame_ok(p) else {
        raise NotCovered("a cutting plane whose axes are not square units")
      }
      let tool : ToolFace = {
        support: Plane(p.origin, unit_of(p.normal())),
        chart: Flat(p.origin, p.x, p.y),
        bound: None,
      }
      net.up_to(picked, mode, tool, meeting_tol(body, body)).made()
    }
    UpToFace(b, i) =>
      net.up_to(picked, mode, face_tool(b, i), meeting_tol(body, b)).made()
    UpToBody(b) => net.up_to_body(picked, mode, b, meeting_tol(body, b)).made()
  }
}

///|
/// One flat face without holes, every side straight: `plain_planar`.
fn flat_outline(body : @brep.Brep) -> Bool {
  guard body.faces is [f] else { return false }
  guard f.surface is (Plane(..) | PlaneThrough(..)) else { return false }
  guard f.loops is [Edges(edges~)] else { return false }
  edges
  .iter()
  .all(u => {
    match body.edges.get(u.edge) {
      Some(e) => e.curve is Line(..)
      None => false
    }
  })
}

///|
fn say_point(p : @values.Vec3) -> String {
  "\{p}"
}

///|
/// The edge nearest `p` by points along each, and how far it is: `edge_near`, `nearest_edge`.
fn Net::nearest_edge(
  self : Net,
  p : @values.Vec3,
) -> (Double, Int32) raise SurfacesError {
  let mut best = (@double.infinity, -1)
  for i, e in self.edges {
    for s in e.samples(PICK_SAMPLES) {
      let d = s.1.dist(p)
      if d < best.0 {
        best = (d, i)
      }
    }
  }
  best
}

///|
/// The boundary edges picked, each once: `picked_edges`.
fn Net::picked_edges(
  self : Net,
  at_points : Array[@values.Vec3],
) -> Array[Int32] raise SurfacesError {
  let reach = self.size() * 0.05 + 1.0e-6
  let count = self.uses()
  let picked = []
  for p in at_points {
    let (d, e) = self.nearest_edge(p)
    if e < 0 || !(d <= reach) {
      raise Refused("no edge at \{say_point(p)}")
    }
    if at(count, e) != 1 {
      raise Refused(
        "an edge between two faces can't be extended: pick edges on the surface's boundary",
      )
    }
    for f in self.faces {
      for k, l in f.loops {
        if k > 0 && l.iter().any(u => u.edge == e) {
          raise Refused(
            "not supported yet: extending an edge of a hole (Untrim takes holes away)",
          )
        }
      }
    }
    if !picked.contains(e) {
      picked.push(e)
    }
  }
  picked
}

///|
/// A flat face with the sides chosen moved out by `distance`, their neighbours lengthened or cut
/// to meet them: `extend` of surfaces.rs.
fn pushed_out(
  body : @brep.Brep,
  at_points : Array[@values.Vec3],
  distance : Double,
) -> Made raise SurfacesError {
  let net = Net::of(body, 0)
  let f = at(net.faces, 0)
  guard f.chart() is Flat(o, x, y) else { raise Broken("a flat face") }
  let n = x.cross(y)
  let chosen = []
  for p in at_points {
    let (d, e) = net.nearest_edge(p)
    if !(d <= net.size() * 0.05 + 1.0e-6) {
      raise Refused("no edge at \{say_point(p)}")
    }
    chosen.push(e)
  }
  let rim = at(f.loops, 0)
  let lines = []
  for u in rim {
    let (a, z) = net.use_ends(u)
    let a = at(net.vertices, a).point
    let d = unit_of(at(net.vertices, z).point - a)
    let shift = if chosen.contains(u.edge) { distance } else { 0.0 }
    lines.push((a + d.cross(n).scale(shift), d))
  }
  let m = lines.length()
  let corners = []
  for i in 0..<m {
    let (p, d) = at(lines, (i + m - 1) % m)
    let (q, e) = at(lines, i)
    let c = d.cross(e)
    let cc = c.dot(c)
    corners.push(
      if cc >= 1.0e-24 {
        p + d.scale((q - p).cross(e).dot(c) / cc)
      } else {
        q
      },
    )
  }
  // a side that turned round, or an outline that crosses itself, is no face
  let flat = corners.map(c => v2((c - o).dot(x), (c - o).dot(y)))
  for i in 0..<m {
    let side = at(corners, (i + 1) % m) - at(corners, i)
    if !(side.dot(at(lines, i).1) > 0.0) {
      raise NotCovered("an extension that turns a side of the face round")
    }
  }
  if crosses_itself([flat]) {
    raise NotCovered("an extension that crosses the face's own outline")
  }
  let out = Net::new(net.tolerance)
  for c in corners {
    out.vertices.push({ point: c, tolerance: net.tolerance, })
  }
  let loop_ : Array[NUse] = []
  for i in 0..<m {
    let j = (i + 1) % m
    out.edges.push({
      curve: Line(start=at(corners, i), end=at(corners, j)),
      nurbs: None,
      interval: (0.0, 1.0),
      ends: (i, j),
      tolerance: net.tolerance,
    })
    loop_.push({
      edge: i,
      forward: true,
      pcurve: uv_line(at(flat, i), at(flat, j), (0.0, 1.0)),
    })
  }
  guard uv_box([loop_]) is Some(domain) else {
    raise Refused("the extended face has no area")
  }
  out.faces.push({
    surface: Plane(origin=o, u_axis=x, v_axis=y),
    nurbs: None,
    domain,
    loops: [loop_],
    forward: f.forward,
    from: same_face(0, 0, Modified),
  })
  out.made()
}

///|
/// Which way a picked edge goes out of its face.
priv enum Way {
  /// Every point by this vector for each millimetre.
  Along(@values.Vec3)
  /// Past the curve's end of a wall: past its last end when true.
  Past(Bool)
}

///|
/// The face and loop place of a boundary edge's one use.
fn Net::use_of(
  self : Net,
  edge : Int32,
) -> (Int32, Int32, Int32) raise SurfacesError {
  for i, f in self.faces {
    for l, uses in f.loops {
      for k, u in uses {
        if u.edge == edge {
          return (i, l, k)
        }
      }
    }
  }
  raise Broken("an edge no face uses")
}

///|
fn Net::way_out(self : Net, edge : Int32) -> Way raise SurfacesError {
  let (i, l, k) = self.use_of(edge)
  let f = at(self.faces, i)
  let u = at(at(f.loops, l), k)
  let ((p, d), (q, _)) = self.use_uv(u)
  let chart = f.chart()
  match chart {
    Flat(_, x, y) => {
      guard at(self.edges, edge).curve is Line(..) else {
        raise NotCovered("extending a flat face past a curved edge")
      }
      // right of the way it runs
      let l = @det.hypot(d.x, d.y)
      Along((x.scale(d.y) - y.scale(d.x)).scale(1.0 / l))
    }
    Wall(w) => {
      let (p, q) = (chart.own(p), chart.own(q))
      let (a, b) = w.ends()
      let tall = w.v1 - w.v0
      if (p.y - q.y).abs() <= 1.0e-9 * tall {
        // a rim: out is up when the face lies below it
        let up = f.wall_below(self, chart, p, q)
        let z = unit_of(w.rise)
        Along(if up { z } else { -z })
      } else if (p.x - q.x).abs() <= 1.0e-9 * (b - a) {
        let near = 1.0e-9 * (b - a)
        if (p.x - b).abs() <= near {
          Past(true)
        } else if (p.x - a).abs() <= near {
          Past(false)
        } else {
          raise NotCovered("extending a wall past an edge it was trimmed to")
        }
      } else {
        raise NotCovered("extending a wall past a slanted edge")
      }
    }
    Bent(_) => raise NotCovered("extending a spline surface")
  }
}

///|
/// Whether the wall lies below its rim from `p` to `q` (own order).
fn NFace::wall_below(
  self : NFace,
  net : Net,
  chart : Chart,
  p : @values.Vec2,
  q : @values.Vec2,
) -> Bool raise SurfacesError {
  guard chart is Wall(w) else { return false }
  let step = 1.0e-4 * (w.v1 - w.v0)
  let middle = v2((p.x + q.x) / 2.0, p.y - step)
  net.place(self.loops, chart.own(middle), chart.point(middle), 0.0) == In
}

///|
/// The faces grown past the picked edges by `d`.
fn Net::grow(
  self : Net,
  picked : Array[Int32],
  d : Double,
  mode : ExtendMode,
) -> Unit raise SurfacesError {
  if self.faces is [f] && f.on_net() && picked is [e] {
    let straight = try f.chart() catch {
      NotCovered(_) => false
      e => raise e
    } noraise {
      _ => true
    }
    if !straight {
      guard mode is Natural else {
        raise NotCovered("extending a turned wall out of its own surface")
      }
      return self.run_turned(e, d)
    }
  }
  let along = []
  let past = []
  for e in picked {
    match self.way_out(e) {
      Along(h) => along.push((e, h.scale(d)))
      Past(last) => past.push((e, last))
    }
  }
  for x in past {
    let (i, _, _) = self.use_of(x.0)
    if along.iter().any(y => self.use_of(y.0).0 == i) {
      raise NotCovered("extending a wall both along and across at once")
    }
  }
  let before = Net::new(self.tolerance)
  for v in self.vertices {
    before.vertices.push(v)
  }
  for e in self.edges {
    before.edges.push(e)
  }
  for f in self.faces {
    before.faces.push({ ..f, loops: f.loops, })
  }
  if !along.is_empty() {
    self.push_along(along)
  }
  for x in past {
    self.run_past(x.0, x.1, d, mode)
  }
  self.clear_of(before)
}

///|
/// Picked edges moved each by its own vector, the sides that end on them lengthened.
fn Net::push_along(
  self : Net,
  moves : Array[(Int32, @values.Vec3)],
) -> Unit raise SurfacesError {
  let shift : Map[Int32, @values.Vec3] = Map([])
  let by : Map[Int32, @values.Vec3] = Map([])
  for m in moves {
    let e = at(self.edges, m.0)
    by[m.0] = m.1
    for v in [e.ends.0, e.ends.1] {
      match shift.get(v) {
        Some(h) =>
          if h.dist(m.1) > 1.0e-9 * m.1.len() {
            raise NotCovered("extending past two sides that meet at a corner")
          }
        None => shift[v] = m.1
      }
    }
  }
  // the sides
  let changed : Map[Int32, Bool] = Map([])
  for i in 0..<self.edges.length() {
    let e = at(self.edges, i)
    if by.get(i) is Some(h) {
      put(self.edges, i, e.moved(h))
      changed[i] = true
      continue
    }
    let (a, b) = (shift.get(e.ends.0), shift.get(e.ends.1))
    if a is None && b is None {
      continue
    }
    guard e.curve is Line(..) else {
      raise NotCovered("a curved side to lengthen")
    }
    let p = at(self.vertices, e.ends.0).point
    let q = at(self.vertices, e.ends.1).point
    let way = unit_of(q - p)
    for h in [a, b] {
      if h is Some(h) && way.cross(h).len() > 1.0e-9 * h.len() {
        raise NotCovered(
          "extending past an edge whose sides aren't square to it",
        )
      }
    }
    let p1 = match a {
      Some(h) => p + h
      None => p
    }
    let q1 = match b {
      Some(h) => q + h
      None => q
    }
    if !((q1 - p1).dot(way) > (q - p).dot(way)) {
      raise NotCovered("extending past an edge into the face's own notch")
    }
    put(self.edges, i, {
      ..e,
      curve: Line(start=p1, end=q1),
      nurbs: None,
      interval: (0.0, 1.0),
    })
    changed[i] = true
  }
  for v, h in shift {
    let old = at(self.vertices, v)
    put(self.vertices, v, { ..old, point: old.point + h, })
  }
  // the faces
  for i in 0..<self.faces.length() {
    let f = at(self.faces, i)
    if !f.loops.iter().any(l => l.iter().any(u => changed.contains(u.edge))) {
      continue
    }
    // each side that grew must run beside an edge that moved, in every face it bounds
    for l in f.loops {
      let n = l.length()
      for k in 0..<n {
        let u = at(l, k)
        let next = at(l, (k + 1) % n)
        let v = self.use_ends(u).1
        if shift.contains(v) && !by.contains(u.edge) && !by.contains(next.edge) {
          raise NotCovered(
            "extending past an edge beside a face that isn't extended",
          )
        }
      }
    }
    let grown = self.fitted(f, changed)
    if crosses_itself(grown.loops.map(l => self.ring(l, 32))) {
      raise NotCovered("an extension that crosses the face's own outline")
    }
    put(self.faces, i, grown)
  }
}

///|
/// A face whose edges changed: its surface made to reach them and their trims drawn anew.
fn Net::fitted(
  self : Net,
  f : NFace,
  changed : Map[Int32, Bool],
) -> NFace raise SurfacesError {
  let from = if f.from.change is Split {
    f.from
  } else {
    { ..f.from, change: Modified, }
  }
  let chart = f.chart()
  match chart {
    Flat(o, x, y) => {
      let loops = f.loops.map(l => {
        l.map(u => {
          if changed.contains(u.edge) {
            { ..u, pcurve: at(self.edges, u.edge).form().on_plane(o, x, y), }
          } else {
            u
          }
        })
      })
      guard uv_box(loops) is Some(domain) else {
        raise Broken("a face with no size")
      }
      { ..f, loops, domain, from, }
    }
    Wall(w) => {
      let mut lo = w.v0
      let mut hi = w.v1
      let height = (p : @values.Vec3) => {
        w.v0 +
        (p - plain(at(w.form.points, 0))).dot(w.rise) /
        w.rise.dot(w.rise) *
        (w.v1 - w.v0)
      }
      let loops = f.loops.map(l => {
        l.map(u => {
          if !changed.contains(u.edge) {
            return u
          }
          let e = at(self.edges, u.edge)
          let (a, b) = e.interval
          let v = (t : Double) => height(curve_at(e.parameters(), t).0)
          let (va, vb) = (v(a), v(b))
          lo = fmin(lo, fmin(va, vb))
          hi = fmax(hi, fmax(va, vb))
          // the place along the curve stays as it was
          let ((p, _), (q, _)) = self.old_uv(u)
          let (p, q) = (chart.own(p), chart.own(q))
          let (p, q) = (v2(p.x, va), v2(q.x, vb))
          { ..u, pcurve: uv_line(chart.own(p), chart.own(q), e.interval), }
        })
      })
      let snap = 1.0e-12 * (w.v1 - w.v0)
      let lo = if w.v0 - lo <= snap { w.v0 } else { lo }
      let hi = if hi - w.v1 <= snap { w.v1 } else { hi }
      let share = (v : Double) => w.rise.scale((v - w.v0) / (w.v1 - w.v0))
      let form = w.form.moved(share(lo))
      let g = wall_net(form, share(hi) - share(lo), (lo, hi), w.crossed)
      let g_box = if w.crossed {
        ((lo, hi), w.ends())
      } else {
        (w.ends(), (lo, hi))
      }
      if w.round is Some(_) {
        { ..f, nurbs: Some(g), domain: g_box, loops, from, }
      } else {
        { ..f, surface: g, nurbs: None, domain: g_box, loops, from, }
      }
    }
    Bent(_) => raise NotCovered("extending a spline surface")
  }
}

///|
/// The trim's own two ends, whatever interval it was drawn over, lower end first.
fn Net::old_uv(
  _self : Net,
  u : NUse,
) -> ((@values.Vec2, @values.Vec2), (@values.Vec2, @values.Vec2)) raise SurfacesError {
  let f = form2(u.pcurve)
  let (a, b) = (at(f.knots, 0), at(f.knots, f.knots.length() - 1))
  (pcurve_at(u.pcurve, a), pcurve_at(u.pcurve, b))
}

///|
/// The surface of a wall: `form` carried by `rise` over the heights `span`.
fn wall_net(
  form : Form,
  rise : @values.Vec3,
  span : (Double, Double),
  crossed : Bool,
) -> @brep.Surface raise SurfacesError {
  let top = form.moved(rise)
  let v_knots = [span.0, span.0, span.1, span.1]
  let mut net = form.points.mapi((i, p) => [p, at(top.points, i)])
  let mut ku = form.knots
  let mut kv = v_knots
  if crossed {
    net = [form.points, top.points]
    ku = v_knots
    kv = form.knots
  }
  if form.is_plain() {
    Spline(u_knots=ku, v_knots=kv, points=net.map(r => r.map(plain)))
  } else {
    RationalSpline(u_knots=ku, v_knots=kv, homogeneous=net)
  }
}

///|
/// The form followed by `next`, which starts where it ends; its own parameters unchanged.
fn Form::then(self : Form, next : Form) -> Form raise SurfacesError {
  let p = self.degree()
  guard next.degree() == p else { raise Broken("curves of two degrees") }
  let end = at(self.knots, self.knots.length() - 1)
  let start = at(next.knots, 0)
  let w = at(self.points, self.points.length() - 1).w / at(next.points, 0).w
  let knots = []
  for i in 0..<(self.knots.length() - 1) {
    knots.push(at(self.knots, i))
  }
  for i in (p + 1)..<next.knots.length() {
    knots.push(end + (at(next.knots, i) - start))
  }
  let points = self.points.copy()
  for i in 1..<next.points.length() {
    let q = at(next.points, i)
    points.push({ x: q.x * w, y: q.y * w, z: q.z * w, w: q.w * w, })
  }
  { knots, points, }
}

///|
/// The straight run from `a` by `run` as a form of degree `p` over `[0, span]`.
fn straight_form(
  a : @values.Vec3,
  run : @values.Vec3,
  p : Int32,
  span : Double,
) -> Form {
  let knots = []
  let points = []
  for i in 0..<(2 * p + 2) {
    knots.push(if i <= p { 0.0 } else { span })
  }
  for i in 0..<=p {
    points.push(hp(a + run.scale(i.to_double() / p.to_double()), 1.0))
  }
  { knots, points, }
}

///|
/// A wall carried `d` on past an end of its curve: along its circle, or flat.
fn Net::run_past(
  self : Net,
  edge : Int32,
  last : Bool,
  d : Double,
  mode : ExtendMode,
) -> Unit raise SurfacesError {
  let (i, l, k) = self.use_of(edge)
  let f = at(self.faces, i)
  let chart = f.chart()
  guard chart is Wall(w) else { raise Broken("a wall") }
  let uses = at(f.loops, l)
  let n = uses.length()
  let before = at(uses, (k + n - 1) % n)
  let after = at(uses, (k + 1) % n)
  let count = self.uses()
  for u in [before, after] {
    if at(count, u.edge) != 1 {
      raise NotCovered(
        "extending past an edge beside a face that isn't extended",
      )
    }
    let ((p, _), (q, _)) = self.use_uv(u)
    if (chart.own(p).y - chart.own(q).y).abs() > 1.0e-9 * (w.v1 - w.v0) {
      raise NotCovered("extending a wall whose rims aren't level")
    }
  }
  if n < 4 {
    raise NotCovered("extending a wall that closes on itself")
  }
  // the curve, going out of the end
  let form = if last { w.form } else { w.form.back() }
  let c = form.curve()
  let (a, b) = w.ends()
  let (end, out) = curve_at(c, b)
  let speed = out.len()
  let p = form.degree()
  let flat = match mode {
    Tangent => true
    Natural | Curvature | Law(_) => p == 1
  }
  let more = if flat {
    self.run_back_check(f, w, unit_of(out), end, d)
    straight_form(end, unit_of(out).scale(d), p, d / speed)
  } else if w.round is None {
    let on = (e : Double) => {
      if mode is Natural {
        form.same_on(e)
      } else {
        form.bent_on(e)
      }
    }
    let more = on(form.length_on(d, on))
    runs_clear(form, more, w.rise)
    more
  } else {
    guard mode is Natural && w.round is Some((frame, r)) else {
      raise NotCovered("an extension that keeps the curvature")
    }
    let angle = d / r
    // how far round the wall goes already
    let mut turned = 0.0
    let mut was = 0.0
    for s in 1..<=64 {
      let q = curve_at(w.form.curve(), a + (b - a) * (s.to_double() / 64.0)).0 -
        frame.origin
      let t = @det.atan2(q.dot(frame.y_axis), q.dot(frame.x_axis))
      let mut step = t - was
      while step < -PI {
        step += 2.0 * PI
      }
      while step > PI {
        step -= 2.0 * PI
      }
      turned += step
      was = t
    }
    if turned.abs() + angle > 2.0 * PI - 1.0e-9 {
      raise NotCovered("a cylinder's wall extended past a full turn")
    }
    let x = (end - frame.origin).scale(1.0 / r)
    let y = unit_of(out)
    let arc = arc_form(
      { origin: frame.origin, x, y, },
      v2(0.0, 0.0),
      r,
      0.0,
      angle,
    )
    guard arc.degree() == p else {
      raise NotCovered("an arc of an unusual degree")
    }
    { ..arc, knots: arc.knots.map(t => t * (d / speed)), }
  }
  let long = form.then(more)
  // turned back, the old end keeps its parameter
  let long = if last {
    long
  } else {
    let g = long.back()
    let top = at(g.knots, g.knots.length() - 1)
    { ..g, knots: g.knots.map(t => t + (b - top)), }
  }
  let new_end = if last {
    at(long.knots, long.knots.length() - 1)
  } else {
    at(long.knots, 0)
  }
  let shift = plain(
      if last {
        at(long.points, long.points.length() - 1)
      } else {
        at(long.points, 0)
      },
    ) -
    end
  // the picked edge moved, its two rims drawn anew
  let e = at(self.edges, edge)
  put(self.edges, edge, e.moved(shift))
  for v in [e.ends.0, e.ends.1] {
    let old = at(self.vertices, v)
    put(self.vertices, v, { ..old, point: old.point + shift, })
  }
  let share = (v : Double) => w.rise.scale((v - w.v0) / (w.v1 - w.v0))
  let slide = (q : @values.Vec2) => {
    // this end of a rim is at the old end of the curve
    let old = if last { b } else { a }
    if (q.x - old).abs() <= 1.0e-9 * (b - a) {
      v2(new_end, q.y)
    } else {
      q
    }
  }
  let mut seen = 0
  let loops = f.loops.mapi((li, uses) => {
    uses.mapi((ui, u) => {
      let ((p, _), (q, _)) = self.old_uv(u)
      let (p, q) = (chart.own(p), chart.own(q))
      if li == l && ui == k {
        let t = at(self.edges, u.edge).interval
        let (p, q) = (v2(new_end, p.y), v2(new_end, q.y))
        return { ..u, pcurve: uv_line(chart.own(p), chart.own(q), t), }
      }
      if li != l || (ui != (k + n - 1) % n && ui != (k + 1) % n) {
        return u
      }
      seen += 1
      let (p, q) = (slide(p), slide(q))
      let e = at(self.edges, u.edge)
      let level = long.part(fmin(p.x, q.x), fmax(p.x, q.x)).moved(share(p.y))
      let ends = if p.x < q.x { e.ends } else { (e.ends.1, e.ends.0) }
      let fresh = edge_along(level, ends, e.tolerance)
      put(self.edges, u.edge, fresh)
      let (lo, hi) = if p.x < q.x { (p, q) } else { (q, p) }
      {
        edge: u.edge,
        forward: u.forward == (p.x < q.x),
        pcurve: uv_line(chart.own(lo), chart.own(hi), fresh.interval),
      }
    })
  })
  guard seen == 2 else { raise Broken("a wall's rims") }
  let g = wall_net(long, w.rise, (w.v0, w.v1), w.crossed)
  let us = (at(long.knots, 0), at(long.knots, long.knots.length() - 1))
  let domain = if w.crossed { ((w.v0, w.v1), us) } else { (us, (w.v0, w.v1)) }
  let from = if f.from.change is Split {
    f.from
  } else {
    { ..f.from, change: Modified, }
  }
  let round = w.round is Some(_) && !flat
  put(
    self.faces,
    i,
    if round {
      { ..f, nurbs: Some(g), domain, loops, from, }
    } else {
      { ..f, surface: g, nurbs: None, domain, loops, from, }
    },
  )
}

///|
/// Refuses a flat run-off that comes back through the wall it leaves: `crosses_the_face`.
fn Net::run_back_check(
  self : Net,
  f : NFace,
  w : Wall,
  way : @values.Vec3,
  end : @values.Vec3,
  d : Double,
) -> Unit raise SurfacesError {
  let side = way.cross(unit_of(w.rise))
  let wall : NEdge = {
    curve: w.form.curve(),
    nurbs: None,
    interval: w.ends(),
    ends: (0, 0),
    tolerance: self.tolerance,
  }
  let (ts, whole) = meetings(wall, Plane(end, side), self.tolerance)
  if whole {
    return
  }
  let near = 1.0e-3 * fmin(d, w.form_length())
  guard uv_box(f.loops) is Some((us, vs)) else {
    raise Broken("a face with no size")
  }
  // the wall as it is may stop short of its surface's far end
  let (from, to) = if w.crossed { vs } else { us }
  for t in ts {
    if t < from || t > to {
      continue
    }
    let s = (curve_at(wall.curve, t).0 - end).dot(way)
    if s > near && s <= d + self.tolerance {
      raise Refused(RUNS_BACK)
    }
  }
}

///|
fn Wall::form_length(self : Wall) -> Double raise SurfacesError {
  let (a, b) = self.ends()
  let c = self.form.curve()
  let mut sum = 0.0
  let mut p = curve_at(c, a).0
  for i in 1..<=64 {
    let q = curve_at(c, a + (b - a) * (i.to_double() / 64.0)).0
    sum += p.dist(q)
    p = q
  }
  sum
}

///|
fn Net::box_of(
  self : Net,
  f : NFace,
) -> (@values.Vec3, @values.Vec3) raise SurfacesError {
  let inf = @double.infinity
  let mut lo = v3(inf, inf, inf)
  let mut hi = -lo
  for l in f.loops {
    for u in l {
      for s in at(self.edges, u.edge).samples(32) {
        let p = s.1
        lo = v3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
        hi = v3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
      }
    }
  }
  (lo, hi)
}

///|
/// Raises unless the faces that grew stay clear of the sheet's other faces: whatever part of one
/// meets another now met it before.
fn Net::clear_of(self : Net, before : Net) -> Unit raise SurfacesError {
  let tol = fmax(self.tolerance, 1.0e-6)
  for i, f in self.faces {
    let old = at(before.faces, i)
    if physical_equal(f.loops, old.loops) {
      continue
    }
    for j, g in self.faces {
      if i == j {
        continue
      }
      let (a, b) = self.box_of(f)
      let (c, d) = self.box_of(g)
      let apart = a.x > d.x + tol ||
        c.x > b.x + tol ||
        a.y > d.y + tol ||
        c.y > b.y + tol ||
        a.z > d.z + tol ||
        c.z > b.z + tol
      if apart {
        continue
      }
      let own = f.chart()
      let other = g.chart()
      // the edges of each against the other's surface
      let clash = (x : NFace, y : ToolFace, xs : NFace) => {
        for l in x.loops {
          for u in l {
            if xs.loops.iter().any(l => l.iter().any(v => v.edge == u.edge)) {
              continue
            }
            let e = at(self.edges, u.edge)
            let (ts, whole) = meetings(e, y.support, tol)
            let ts = if whole {
              let (a, b) = e.interval
              [a, (a + b) / 2.0, b]
            } else {
              ts
            }
            for t in ts {
              let p = curve_at(e.parameters(), t).0
              if !y.reaches(p, tol) {
                continue
              }
              // where the two share a corner or an edge they may touch
              let mut shared = false
              for l in xs.loops {
                for v in l {
                  let s = at(self.edges, v.edge)
                  let mine = x.loops
                    .iter()
                    .any(l => l.iter().any(q => q.edge == v.edge))
                  if mine &&
                    nearest_on(s.parameters(), s.interval, p).1 <= 4.0 * tol {
                    shared = true
                  }
                }
              }
              if !shared {
                raise NotCovered(
                  "an extension that reaches another of its faces",
                )
              }
            }
          }
        }
      }
      clash(
        f,
        { support: other.support(), chart: other, bound: Some((self, j)), },
        g,
      )
      clash(
        g,
        { support: own.support(), chart: own, bound: Some((self, i)), },
        f,
      )
    }
  }
}

///|
/// How far the picked edges must go to pass a flat tool, all of them: the longest.
fn Net::reach_to(
  self : Net,
  picked : Array[Int32],
  mode : ExtendMode,
  tool : Support,
) -> Double raise SurfacesError {
  guard tool is Plane(o, n) else {
    raise NotCovered("an extension up to a curved surface")
  }
  let mut reach = 0.0
  for e in picked {
    let way = match self.way_out(e) {
      Along(h) => h
      Past(last) => {
        let f = at(self.faces, self.use_of(e).0)
        guard f.chart() is Wall(w) else { raise Broken("a wall") }
        guard mode is Tangent else {
          raise NotCovered("a curved extension up to a target")
        }
        let (a, b) = w.ends()
        let (_, d) = curve_at(w.form.curve(), if last { b } else { a })
        if last {
          unit_of(d)
        } else {
          -unit_of(d)
        }
      }
    }
    let rate = way.dot(n)
    for s in at(self.edges, e).samples(32) {
      let gap = (o - s.1).dot(n)
      if rate.abs() <= 1.0e-9 || !(gap / rate > 0.0) {
        raise NotCovered(
          "an extension that never reaches the face it extends up to all along the edge",
        )
      }
      reach = fmax(reach, gap / rate)
    }
  }
  reach
}

///|
/// The faces grown past the tool and cut back at it: `up_to`, `cut_back`.
fn Net::up_to(
  self : Net,
  picked : Array[Int32],
  mode : ExtendMode,
  tool : ToolFace,
  tol : Double,
) -> Net raise SurfacesError {
  let reach = self.reach_to(picked, mode, tool.support)
  // the sheet as it is must lie on one side
  let mut side = 0.0
  for f in self.faces {
    for l in f.loops {
      for u in l {
        for s in at(self.edges, u.edge).samples(16) {
          let d = tool.support.field(s.1)
          if d.abs() <= tol || d * side < 0.0 {
            raise NotCovered("extending a sheet up to what already cuts it")
          }
          side = d
        }
      }
    }
  }
  let grown = picked.map(e => self.use_of(e).0)
  self.grow(picked, reach * 1.25, mode)
  let parted = self.cut_by([tool], tol)
  let kept = self.faces.map(f => {
    tool.support.field(self.inner_point(f)) * side > 0.0
  })
  // only what grew may be cut
  for i, k in kept {
    if !k && !grown.contains(at(parted.source, i)) {
      raise NotCovered("extending a sheet up to what already cuts it")
    }
  }
  self.take(parted, kept)
  self
}

///|
/// The faces grown until a flat face of `target` stops the whole of them.
fn Net::up_to_body(
  self : Net,
  picked : Array[Int32],
  mode : ExtendMode,
  target : @brep.Brep,
  tol : Double,
) -> Net raise SurfacesError {
  let tools = sheet_tools(target)
  let again = () => {
    let n = Net::new(self.tolerance)
    for v in self.vertices {
      n.vertices.push(v)
    }
    for e in self.edges {
      n.edges.push(e)
    }
    for f in self.faces {
      n.faces.push({ ..f, loops: f.loops, })
    }
    n
  }
  let mut nearest : (Double, Net)? = None
  for tool in tools {
    guard tool.support is Plane(_, _) else { continue }
    let reach = self.reach_to(picked, mode, tool.support) catch {
      NotCovered(_) => continue
      e => raise e
    }
    if nearest is Some((r, _)) && r <= reach {
      continue
    }
    let out = again().up_to(picked, mode, { ..tool, bound: None, }, tol)
    // the new edges must lie on the face itself
    let count = out.uses()
    let mut on = true
    let mut some = false
    for i, e in out.edges {
      if at(count, i) != 1 {
        continue
      }
      let points = e.samples(16)
      if points.iter().all(s => tool.support.field(s.1).abs() <= tol) {
        some = true
        if !points.iter().all(s => tool.reaches(s.1, tol)) {
          on = false
        }
      }
    }
    if some && on {
      nearest = Some((reach, out))
    }
  }
  guard nearest is Some((_, out)) else {
    return again().up_to_faces(picked, mode, target, tools, tol)
  }
  // nothing of the body is met on the way
  let check = Net::new(out.tolerance)
  for v in out.vertices {
    check.vertices.push(v)
  }
  for e in out.edges {
    check.edges.push(e)
  }
  for f in out.faces {
    check.faces.push({ ..f, loops: f.loops, })
  }
  let parted = check.cut_by(tools, tol)
  if parted.cut > 0 {
    raise NotCovered("an extension that meets the body before it stops")
  }
  out
}

///|
/// Flat faces grown past the whole of `target` and cut by its faces as they are, keeping what is
/// joined to the sheet as it was: `stop_extension`.
fn Net::up_to_faces(
  self : Net,
  picked : Array[Int32],
  mode : ExtendMode,
  target : @brep.Brep,
  tools : Array[ToolFace],
  tol : Double,
) -> Net raise SurfacesError {
  // past both, by their boxes
  let mut lo = v3(@double.infinity, @double.infinity, @double.infinity)
  let mut hi = -lo
  let other = Net::of(target, 0)
  for x in [self, other] {
    for f in x.faces {
      let (a, b) = x.box_of(f)
      lo = v3(fmin(lo.x, a.x), fmin(lo.y, a.y), fmin(lo.z, a.z))
      hi = v3(fmax(hi.x, b.x), fmax(hi.y, b.y), fmax(hi.z, b.z))
    }
  }
  let far = 2.0 * (hi - lo).len()
  let from = []
  for e in picked {
    let edge = at(self.edges, e)
    guard at(self.faces, self.use_of(e).0).chart().support() is Plane(_, _) &&
      edge.parameters() is Line(..) else {
      raise NotCovered("an extension no one flat face of the body stops whole")
    }
    from.push((edge.parameters(), edge.interval))
  }
  let before = Net::new(self.tolerance)
  for v in self.vertices {
    before.vertices.push(v)
  }
  for e in self.edges {
    before.edges.push(e)
  }
  for f in self.faces {
    before.faces.push({ ..f, loops: f.loops, })
  }
  let inside = self.faces.map(f => self.inner_point(f))
  self.grow(picked, far, mode)
  let parted = self.cut_by(tools, tol)
  self.take(parted, self.kept(parted, None, Regions(inside)))
  // cut only where it grew, and all of its end by the body
  let count = self.uses()
  for i, e in self.edges {
    if at(count, i) != 1 {
      continue
    }
    let (a, b) = e.interval
    let middle = curve_at(e.parameters(), (a + b) / 2.0).0
    let mut gone = @double.infinity
    for c in from {
      gone = fmin(gone, nearest_on(c.0, c.1, middle).1)
    }
    if gone > 0.75 * far {
      raise NotCovered("an extension that runs on past a side of the body")
    }
    if parted.seams.contains(i) {
      for f in before.faces {
        if before.distance_to(f, middle) <= tol {
          raise NotCovered("extending a sheet up to what already cuts it")
        }
      }
    }
  }
  // nor does the body end inside what is kept
  for e in other.edges {
    for s in e.samples(16) {
      if self.faces.iter().all(f => self.distance_to(f, s.1) > tol) {
        continue
      }
      let mut rim = @double.infinity
      for k, own in self.edges {
        if at(count, k) == 1 {
          rim = fmin(rim, nearest_on(own.parameters(), own.interval, s.1).1)
        }
      }
      if rim > 2.0 * tol {
        raise NotCovered("an extension that meets the body before it stops")
      }
    }
  }
  self
}
