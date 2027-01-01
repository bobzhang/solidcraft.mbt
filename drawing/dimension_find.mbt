// Ported from `Lookup` in crates/doc/src/drawing/dimension.rs: what a dimension measures, found
// again by name on the bodies as they are now, and measured on its view.

///|
/// How near to square to a view a circle's axis is when the circle is seen edge-on.
const SEEN_EDGE_ON : Double = 1.0e-6

///|
const SAME_WAY : Double = 1.0 - 1.0e-9

///|
const SAME_ANGLE : Double = 1.0e-9

///|
/// How many pieces a curve is cut into where its points are looked at.
const SAMPLES : Int32 = 24

///|
/// What a dimension measures, in the model.
priv struct Measured {
  /// In millimetres or radians; of a set, from its first point to its last or farthest.
  value : Double
  /// Of a chain or a baseline set, each distance.
  members : Array[Double]
  /// What its lines are drawn from.
  points : Array[Vec3]
  /// The straight edges at a linear dimension's two ends, which its extension lines clear.
  reach : (Array[(Vec3, Vec3)], Array[(Vec3, Vec3)])
  /// What goes before its number, where its kind alone doesn't say.
  sign : String?
  /// Its edges were told from others of like names by the value saved.
  by_size : Bool
  /// A place of a flat pattern was told by nothing but where it lay when it was saved.
  by_place : Bool
}

///|
/// The edges a name means: one, or the pieces it is in now.
priv struct Edges {
  part : Part
  named : @build.NamedEdges
  pieces : Array[Int32]
  whole : Bool
}

///|
/// A body as dimensions look it up.
priv struct Part {
  name : String
  feature : UInt64
  path : Array[UInt64]
  own : @build.Body
  shape : Shape
  place : @build.Placement
  reference : Bool
}

///|
fn Part::vector_back(self : Part, v : Vec3) -> Vec3 {
  vec3(
    self.place.vector(vec3(1.0, 0.0, 0.0)).dot(v),
    self.place.vector(vec3(0.0, 1.0, 0.0)).dot(v),
    self.place.vector(vec3(0.0, 0.0, 1.0)).dot(v),
  )
}

///|
/// The body a reference names, by its name, the feature that made it and where it is placed.
fn Bodies::part(
  self : Bodies,
  body : String,
  feature : UInt64,
  path : Array[UInt64],
) -> Part raise DrawingError {
  if self.unfolded {
    raise Invalid(NO_MODEL_EDGES)
  }
  guard self.parts
    .iter()
    .find_first(p => p.name == body && p.feature == feature)
    is Some(own) else {
    raise Invalid(
      if self.parts.iter().any(p => p.name == body) {
        "body `\{body}` is made by another feature now"
      } else {
        "body `\{body}` no longer exists"
      },
    )
  }
  if own.path == path {
    return own
  }
  match
    self.parts
    .iter()
    .find_first(p => {
      p.name == body &&
      p.feature == feature &&
      (
        p.path == path ||
        (path.is_empty() && p.path.iter().all(id => self.firsts.contains(id)))
      )
    }) {
    Some(part) => part
    None =>
      raise Invalid(
        "the occurrence its body is placed through no longer exists",
      )
  }
}

///|
fn Bodies::named(
  self : Bodies,
  part : Part,
) -> @build.NamedEdges raise DrawingError {
  if self.names.get(part.name) is Some(named) {
    return named
  }
  guard part.own.named_edges() is Some(named) else {
    raise NotYet("dimensions of a body without exact faces")
  }
  self.names[part.name] = named
  named
}

///|
fn Bodies::matching(
  self : Bodies,
  part : Part,
  name : String,
) -> Edges raise DrawingError {
  let named = self.named(part)
  let key = "\{part.name}\n\{name}"
  if self.chosen.get(key) is Some(i) {
    return { part, named, pieces: [i], whole: true, }
  }
  if self.until_21 && named.number_until_21(name) {
    let maybe = named.maybe_until_21(name)
    guard maybe is [first, ..] else {
      raise Invalid("edge `\{name}` no longer exists")
    }
    self.doubtful[key] = maybe
    return { part, named, pieces: [first], whole: true, }
  }
  match named.find(name) {
    One(i, ..) => {
      let alike = named.alike(name)
      if alike.length() > 1 {
        self.doubtful[key] = alike
      }
      { part, named, pieces: [i], whole: true, }
    }
    Pieces(pieces) => { part, named, pieces, whole: pieces.length() == 1, }
    Gone => raise Invalid("edge `\{name}` no longer exists")
    Unsure =>
      raise NotYet("finding the edge `\{name}`, which has another name now,")
  }
}

///|
fn Bodies::edges(self : Bodies, edge : ModelEdge) -> Edges raise DrawingError {
  self.matching(self.part(edge.body, edge.feature, edge.path), edge.name)
}

///|
fn several(name : String) -> DrawingError {
  Invalid("edge `\{name}` is in several pieces now")
}

///|
/// The points along a piece where the design has it.
fn Edges::points(self : Edges, piece : Int32) -> Array[Vec3] {
  self.named.points(piece, SAMPLES).map(p => self.part.place.point(p))
}

///|
fn Edges::tolerance(self : Edges) -> Double {
  fmax(self.named.size() * 1.0e-7, 1.0e-9) * 10.0
}

///|
/// The two ends of a line of points that is straight.
fn straight(line : Array[Vec3]) -> (Vec3, Vec3)? {
  guard line is [a, .., b] && (b - a).normalized() is Some(_) else {
    return None
  }
  let len = (b - a).len()
  if line.all(p => p.dist_to_segment(a, b) <= len * 1.0e-6 + 1.0e-9) {
    Some((a, b))
  } else {
    None
  }
}

///|
/// The circle all the pieces lie on, in the body's own frame.
fn Edges::circle(self : Edges, axis_near : Double) -> Array[@build.EdgeRound]? {
  let circles = []
  for i in self.pieces {
    guard self.named.round(i) is Some(circle) else { return None }
    circles.push(circle)
  }
  guard circles is [first, .. rest] else { return None }
  let tol = self.tolerance()
  for piece in rest {
    if !(piece.center.dist(first.center) <= tol &&
      (piece.radius - first.radius).abs() <= tol &&
      piece.axis.dot(first.axis).abs() > axis_near) {
      return None
    }
  }
  Some(circles)
}

///|
/// The segment a circle or its arcs seen edge-on make on a view.
fn Edges::edge_on(self : Edges, basis : Plane) -> (Vec3, Vec3)? {
  guard self.circle(SAME_WAY) is Some(circles) &&
    self.part.vector_back(basis.x.cross(basis.y)).normalized() is Some(view) else {
    return None
  }
  let circle = circles[0]
  if circle.axis.dot(view).abs() > SEEN_EDGE_ON {
    return None
  }
  // The line runs square to both the view and the circle's axis.
  guard view.cross(circle.axis).normalized() is Some(along) else { return None }
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for c in circles {
    let from = c.start - c.center
    let whole = c.angle >= TAU - SAME_ANGLE
    let ends = [c.start, c.end]
    for side in [along, -along] {
      let u = side.scale(c.radius)
      if whole ||
        rem_euclid(@det.atan2(c.axis.dot(from.cross(u)), from.dot(u)), TAU) <=
        c.angle + SAME_ANGLE {
        ends.push(c.center + u)
      }
    }
    for p in ends {
      let t = (p - circle.center).dot(along)
      lo = fmin(lo, t)
      hi = fmax(hi, t)
    }
  }
  if !finite(lo) || !finite(hi) {
    return None
  }
  let end = (t : Double) => {
    self.part.place.point(circle.center + along.scale(t))
  }
  Some((end(lo), end(hi)))
}

///|
/// The ends of the straight line an edge is, or shows as on the view.
fn Bodies::line(
  self : Bodies,
  edge : ModelEdge,
  basis : Plane,
) -> (Vec3, Vec3) raise DrawingError {
  let found = self.edges(edge)
  let first = found.points(found.pieces[0])
  if straight(first) is Some((a, b)) && (b - a).normalized() is Some(along) {
    let points = found.pieces
      .iter()
      .flat_map(i => found.points(i).iter())
      .collect()
    let order = Array::makei(points.length(), i => i)
    order.sort_by((i, j) => {
      let by = points[i].dot(along).compare(points[j].dot(along))
      if by != 0 {
        by
      } else {
        i.compare(j)
      }
    })
    if straight(order.map(i => points[i])) is Some(ends) {
      return ends
    }
  }
  match found.edge_on(basis) {
    Some(ends) => ends
    None if found.whole || found.circle(SAME_WAY) is Some(_) =>
      raise Invalid("edge `\{edge.name}` isn't straight")
    None => raise several(edge.name)
  }
}

///|
/// The radius of an edge that is a circle seen face-on, and its centre, start, middle and end.
fn Bodies::whole_arc(
  self : Bodies,
  edge : ModelEdge,
  basis : Plane,
) -> (Double, Array[Vec3]) raise DrawingError {
  let found = self.edges(edge)
  if !found.whole && found.circle(SAME_WAY) is None {
    raise several(edge.name)
  }
  let length = (i : Int32) => {
    let points = found.points(i)
    let mut sum = 0.0
    for k in 1..<points.length() {
      sum += points[k].dist(points[k - 1])
    }
    sum
  }
  let mut longest = found.pieces[0]
  let mut most = length(longest)
  for i in found.pieces {
    let here = length(i)
    if here >= most {
      longest = i
      most = here
    }
  }
  let normal = basis.x.cross(basis.y)
  let points = found.points(longest)
  let flat = fmax(found.named.size() * 1.0e-7, 1.0e-9)
  if points.any(p => (p - points[0]).dot(normal).abs() > flat) {
    raise Invalid(
      "edge `\{edge.name}` isn't a circle in this view (it isn't parallel to it)",
    )
  }
  guard !found.named.is_line(longest) && found.named.round(longest) is Some(arc) else {
    raise Invalid("edge `\{edge.name}` isn't a circle or an arc")
  }
  if !found.named.is_circle(longest) &&
    found.named
    .points(longest, SAMPLES)
    .any(p => (p.dist(arc.center) - arc.radius).abs() > arc.radius * 1.0e-9) {
    // The original reads the circle its end directions give, which this port has no part for.
    raise NotYet("the radius of an edge that is only nearly round")
  }
  let from = arc.start - arc.center
  let side = arc.axis.cross(from)
  let (sin, cos) = @det.sin_cos(arc.angle * 0.5)
  let middle = arc.center + from.scale(cos) + side.scale(sin)
  (
    arc.radius,
    [arc.center, arc.start, middle, arc.end].map(p => found.part.place.point(p)),
  )
}

///|
fn point_tolerance(p : Vec3) -> Double {
  1.0e-6 * (1.0 + p.len())
}

///|
/// The points that are among the ends of every edge.
fn shared_ends(ends : Array[Array[Vec3]]) -> Array[Vec3] {
  guard ends is [first, .. rest] else { return [] }
  let shared : Array[Vec3] = []
  for p in first {
    let near = (q : Vec3) => q.dist(p) <= point_tolerance(p)
    if p.x.is_finite() &&
      p.y.is_finite() &&
      p.z.is_finite() &&
      rest.iter().all(e => e.iter().any(near)) &&
      !shared.iter().any(near) {
      shared.push(p)
    }
  }
  shared
}

///|
fn ModelPoint::first(self : ModelPoint) -> ModelEdge {
  {
    body: self.body,
    feature: self.feature,
    name: self.edges[0],
    path: self.path,
  }
}

///|
/// Where a point of a dimension is now.
fn Bodies::point(
  self : Bodies,
  point : ModelPoint,
  along? : Vec3,
  view? : ResolvedView,
) -> Vec3 raise DrawingError {
  if point.found is Some(found) {
    return self.found_point(point, found, along, view)
  }
  let name = point.edges[0]
  if point.centre {
    let found = self.edges(point.first())
    return match found.circle(1.0 - 5.0e-11) {
      Some(circles) => found.part.place.point(circles[0].center)
      None if found.whole =>
        raise Invalid("edge `\{name}` isn't a circle or an arc")
      None => raise several(name)
    }
  }
  match point.end {
    Some(Alone) => return self.lone_corner(point)
    Some(Midpoint) => {
      let found = self.edges(point.first())
      if !found.whole {
        raise several(name)
      }
      guard found.named.is_line(found.pieces[0]) &&
        found.named.ends(found.pieces[0]) is Some((a, b)) else {
        raise Invalid(
          "edge `\{name}` isn't straight: a midpoint is of a straight edge",
        )
      }
      let at = @geom.polyline_point_at(
        [found.part.place.point(a), found.part.place.point(b)],
        0.5,
      )
      guard at is Some(at) else {
        raise Invalid("edge `\{name}` has no length")
      }
      return at
    }
    _ => ()
  }
  let part = self.part(point.body, point.feature, point.path)
  let ends : Array[Array[Vec3]] = []
  for name in point.edges {
    let found = self.matching(part, name)
    let here = []
    for i in found.pieces {
      if found.named.ends(i) is Some((a, b)) {
        here.push(a)
        here.push(b)
      }
    }
    ends.push(here)
  }
  match shared_ends(ends) {
    [] => raise Invalid("edges `\{point.edges.join("`, `")}` no longer meet")
    [p] => part.place.point(p)
    _ if point.end is Some(_) =>
      // Which end it is goes by the original's direction of the edge.
      raise NotYet("dimensions to one of the two corners that two edges share")
    _ => raise Invalid("edges `\{point.edges.join("`, `")}` meet twice")
  }
}

///|
/// The straight edges at a point of a dimension, as the view shows them.
fn Bodies::point_reach(
  self : Bodies,
  point : ModelPoint,
  basis : Plane,
) -> Array[(Vec3, Vec3)] {
  let out = []
  for name in point.edges {
    let found = self.edges({ ..point.first(), name, }) catch { _ => continue }
    if point.centre {
      if found.edge_on(basis) is Some(ends) {
        out.push(ends)
      }
      break
    }
    if !found.whole {
      continue
    }
    let ends = match straight(found.points(found.pieces[0])) {
      Some(ends) => Some(ends)
      None => found.edge_on(basis)
    }
    if ends is Some(ends) {
      out.push(ends)
    }
  }
  out
}

///|
/// The most ways to read edges of like names that are tried.
const MAX_READINGS : Int32 = 2000

///|
/// What `d` measures on `view`. Where its edges have names that differ from others' in a number
/// alone, the ones that measure what the dimension did when it was saved are meant; when none or
/// several differing ones do, that is said.
fn Bodies::measured(
  self : Bodies,
  d : Dimension,
  view : ResolvedView,
) -> Measured raise DrawingError {
  let unsure = NotYet(
    "telling which of several edges with like names a dimension measures",
  )
  let (read, doubted) = self.readings(
    () => self.measured_as_named(d, view),
    unsure,
  )
  if !doubted && read is [only] {
    return only
  }
  guard d.last_good is Some(saved) else { raise unsure }
  let meant = read.filter(one => {
    (one.value - saved).abs() <= 1.0e-6 * fmax(1.0, saved.abs())
  })
  guard meant is [first, .. rest] && rest.iter().all(one => one.same(first)) else {
    raise unsure
  }
  { ..first, by_size: true, }
}

///|
/// All that `read` finds when the edges whose names differ in a kernel's number alone are taken in
/// each way for one another, and whether there are any. A way that can't be read isn't what was
/// meant; without such edges its error is raised, and `unsure` when there are too many ways.
fn[T] Bodies::readings(
  self : Bodies,
  read : () -> T raise DrawingError,
  unsure : DrawingError,
) -> (Array[T], Bool) raise DrawingError {
  let out = []
  let mut doubted = false
  let mut left = MAX_READINGS
  // The ways still to try, each with the edges it takes for the names met so far.
  let ways : Array[Array[(String, Int32)]] = [[]]
  while ways.pop() is Some(way) {
    self.chosen.clear()
    self.doubtful.clear()
    left -= 1
    if left < 0 {
      raise unsure
    }
    for one in way {
      self.chosen[one.0] = one.1
    }
    let result : Result[T, DrawingError] = Ok(read()) catch { e => Err(e) }
    self.chosen.clear()
    if self.doubtful.iter().next() is Some((key, alike)) {
      doubted = true
      let body = key.split("\n").head()
      for i in alike {
        // Two names are never of one edge.
        if !way.any(one => one.1 == i && one.0.split("\n").head() == body) {
          ways.push([..way, (key, i)])
        }
      }
      continue
    }
    match result {
      Ok(found) => out.push(found)
      Err(e) => if !doubted { raise e }
    }
  }
  (out, doubted)
}

///|
/// Whether two readings place a dimension alike.
fn Measured::same(self : Measured, other : Measured) -> Bool {
  let near = (p : Vec3, q : Vec3) => p.dist(q) <= point_tolerance(p) * 10.0
  let reach = (a : Array[(Vec3, Vec3)], b : Array[(Vec3, Vec3)]) => {
    a.length() == b.length() &&
    Array::makei(a.length(), i => (a[i], b[i])).all(pair => {
      let ((p0, p1), (q0, q1)) = pair
      (near(p0, q0) && near(p1, q1)) || (near(p0, q1) && near(p1, q0))
    })
  }
  self.points.length() == other.points.length() &&
  Array::makei(self.points.length(), i => i).all(i => {
    near(self.points[i], other.points[i])
  }) &&
  reach(self.reach.0, other.reach.0) &&
  reach(self.reach.1, other.reach.1)
}

///|
/// Whether two readings measure between the same places of a view, at whatever depth.
fn Measured::same_on(self : Measured, other : Measured, basis : Plane) -> Bool {
  self.points.length() == other.points.length() &&
  Array::makei(self.points.length(), i => i).all(i => {
    let p = self.points[i]
    (to_local(basis, p) - to_local(basis, other.points[i])).len() <=
    point_tolerance(p) * 10.0
  })
}

///|
fn Bodies::measured_as_named(
  self : Bodies,
  d : Dimension,
  view : ResolvedView,
) -> Measured raise DrawingError {
  let basis = view.basis
  let of = (value : Double, points : Array[Vec3]) => {
    value,
    members: [],
    points,
    reach: ([], []),
    sign: None,
    by_size: false,
    by_place: false,
  }
  match d.kind {
    Linear(a, b, way, as_model~) => {
      let along = way.on_view(basis)
      let (p, q) = (self.point(a, along?, view~), self.point(b, along?, view~))
      if view.detail is Some((region, _)) &&
        ![p, q].all(p => region.holds(to_local(basis, p))) {
        raise Invalid(
          "a linear dimension point lies outside the detail view. Enlarge the detail or dimension the parent view",
        )
      }
      if as_model && !(self.in_space(a, basis) && self.in_space(b, basis)) {
        raise Invalid(
          "a true length needs 3D points: an intersection of skew lines only meets in this view's projection",
        )
      }
      {
        ..of(measure_linear(basis, p, q, way, as_model), [p, q]),
        reach: (self.point_reach(a, basis), self.point_reach(b, basis)),
      }
    }
    Length(edge, way, as_model~) => {
      let found = self.edges(edge)
      if !found.whole {
        raise several(edge.name)
      }
      let ends = match straight(found.points(found.pieces[0])) {
        Some(ends) => Some(ends)
        None => found.edge_on(basis)
      }
      guard ends is Some((a, b)) else {
        raise Invalid("edge `\{edge.name}` isn't straight")
      }
      of(measure_linear(basis, a, b, way, as_model), [a, b])
    }
    Angle(a, b, as_model~, other_side~) => {
      let (a, b) = (self.arm(a, basis), self.arm(b, basis))
      let between = measure_angle(basis, a, b, as_model)
      let smaller = fmin(between, PI - between)
      of(if other_side { PI - smaller } else { smaller }, [a.0, a.1, b.0, b.1])
    }
    Radial(edge, diameter~) => {
      let (radius, points) = self.whole_arc(edge, basis)
      of(if diameter { 2.0 * radius } else { radius }, points)
    }
    Chain(points, way) => {
      let along = way.on_view(basis)
      let points = points.map(p => self.point(p, along?, view~))
      let (members, value) = measure_chain(basis, points, way)
      { ..of(value, points), members, }
    }
    Baseline(origin, targets, way) => {
      let along = way.on_view(basis)
      let points = [origin, ..targets].map(p => self.point(p, along?, view~))
      let (members, value) = measure_baseline(basis, points, way)
      { ..of(value, points), members, }
    }
    Cylinder(face) => {
      let (value, points) = self.barrel_width(face, basis)
      of(value, points)
    }
    Outlines(a, b, way) => {
      let (value, points) = self.between_outlines(a, b, way, basis)
      of(value, points)
    }
    Faces(a, b, way) => {
      let (value, points) = self.between_faces(a, b, way, basis)
      of(value, points)
    }
    Sphere(face) => {
      let (value, points, sign) = self.ball_size(face, basis)
      { ..of(value, points), sign: Some(sign), }
    }
    Cone(face) => {
      let (value, points) = self.cone_angle(face, basis)
      of(value, points)
    }
    Torus(face) => {
      let (value, points) = self.tube_radius(face, basis)
      of(value, points)
    }
    FlatDistance(body, a, b, way) => {
      let flat = self.flat_of_view(body, view)
      let (a, b) = (flat.find(a), flat.find(b))
      let (p, q) = flat_span(a, b)
      let (p, q) = (vec3(p.x, p.y, 0.0), vec3(q.x, q.y, 0.0))
      {
        ..of(measure_linear(basis, p, q, way, false), [p, q]),
        by_place: a.by_place || b.by_place,
      }
    }
    FlatLength(body, line, way) => {
      let found = self.flat_of_view(body, view).find(line)
      guard found.line is Some((p, q)) else {
        raise Invalid(
          "a flat pattern length is a straight edge's or a bend line's",
        )
      }
      let (p, q) = (vec3(p.x, p.y, 0.0), vec3(q.x, q.y, 0.0))
      {
        ..of(measure_linear(basis, p, q, way, false), [p, q]),
        by_place: found.by_place,
      }
    }
    FlatRadial(body, hole, diameter~) => {
      let (centre, radius, by_place) = self.flat_of_view(body, view).hole(hole)
      let circle = Seg2::Arc(center=centre, radius~, start=0.0, sweep=2.0 * PI)
      let points = [centre, circle.start(), circle.mid(), circle.end()].map(p => {
        vec3(p.x, p.y, 0.0)
      })
      { ..of(if diameter { 2.0 * radius } else { radius }, points), by_place, }
    }
    Ordinate(origin, targets, way) => {
      let along = way.on_view(basis)
      let points = [origin, ..targets].map(p => self.point(p, along?, view~))
      let (members, value) = measure_ordinate(basis, points, way)
      { ..of(value, points), members, }
    }
  }
}
