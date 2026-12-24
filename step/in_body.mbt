// New in this port, not ported: a file's shells as a record. Each face's loops are followed
// round its surface; where the file leaves out the seams a record has (most do), they are put
// in, from a vertex to a vertex, splitting an edge where there is none; a face of several
// pieces of one surface becomes several faces. The original's own way of doing this is in
// solidcore/crates/solidcore-step/src/{topology,assembly}.rs and assembly/seams.rs.

///|
/// The tolerance (mm) of a file that states none, and the finest and coarsest taken.
const DEFAULT_TOLERANCE : Double = 1.0e-3

///|
const MIN_TOLERANCE : Double = 1.0e-7

///|
const MAX_TOLERANCE : Double = 1.0

///|
/// The most faces in one body, and edges in one face.
const MAX_FACES : Int32 = 100_000

///|
const MAX_LOOP : Int32 = 20_000

///|
/// A face being read.
priv struct Sheet {
  /// The file's face and surface.
  source : Int64
  surface : Int64
  mut locus : Locus
  /// Whether the body's side of the face is its surface's natural one.
  mut forward : Bool
  /// Its loops, counter-clockwise about the natural normal.
  mut loops : Array[Array[Use]]
  /// The vertices of its VERTEX_LOOPs.
  points : Array[Int32]
  /// The loops of each of the record's faces it becomes, the outer one first.
  mut plan : Array[Array[Array[Use]]]
}

///|
/// One solid or surface model being read.
priv struct Model {
  geo : Geo
  tolerance : Double
  vertices : Array[Vec3]
  /// How far off its edges and faces each vertex is.
  gaps : Array[Double]
  /// The vertex each one is the same as.
  same : Array[Int32]
  vertex_of : @hashmap.HashMap[Int64, Int32]
  rims : Array[Rim]
  /// Each EDGE_CURVE's edge and whether it runs with it; `None` for one of no length.
  rim_of : @hashmap.HashMap[Int64, Use?]
  /// The edges of polygons, by their two points, the lower number first.
  sides : @hashmap.HashMap[(Int64, Int64), Int32]
  /// Where edges are to be cut: the edge's parameter and the vertex there.
  cuts : @hashmap.HashMap[Int32, Array[(Double, Int32)]]
  /// What was put right on the way, for `Model::notes`.
  mut made_curves : Int32
  mut lines_between : Int32
  mut faces_turned : Int32
  mut seams : Int32
  mut outsides : Int32
  mut loops_turned : Int32
  /// How many vertices are far from their edges, and the farthest.
  mut far_vertices : Int32
  mut farthest : Double
  notes : Array[String]
  /// The faces of the edges without curves, once one is met.
  mut bare : @hashmap.HashMap[Int64, Array[(Int64, Array[Int64])]]?
}

///|
fn Model::new(geo : Geo, tolerance : Double) -> Model {
  {
    geo,
    tolerance,
    vertices: [],
    gaps: [],
    same: [],
    vertex_of: @hashmap.HashMap([]),
    rims: [],
    rim_of: @hashmap.HashMap([]),
    sides: @hashmap.HashMap([]),
    cuts: @hashmap.HashMap([]),
    made_curves: 0,
    lines_between: 0,
    faces_turned: 0,
    seams: 0,
    outsides: 0,
    loops_turned: 0,
    far_vertices: 0,
    farthest: 0.0,
    notes: [],
    bare: None,
  }
}

///|
fn Model::find(self : Model, v : Int32) -> Int32 {
  let mut v = v
  while self.same[v] != v {
    self.same[v] = self.same[self.same[v]]
    v = self.same[v]
  }
  v
}

///|
fn Model::add_vertex(self : Model, p : Vec3) -> Int32 {
  let v = self.vertices.length()
  self.vertices.push(p)
  self.gaps.push(0.0)
  self.same.push(v)
  v
}

///|
fn Model::vertex(self : Model, id : Int64) -> Int32 raise StepError {
  if self.vertex_of.get(id) is Some(v) {
    return self.find(v)
  }
  let e = self.geo.ex.entity(id)
  if e.name() != "VERTEX_POINT" {
    raise Refused("#\{id}: expected VERTEX_POINT, found \{e.name()}")
  }
  let v = self.add_vertex(self.geo.point(reference(e.at(1), "vertex point")))
  self.vertex_of.set(id, v)
  v
}

///|
/// Whether two vertices are one: made so where they are within the tolerance of each other.
fn Model::meet(self : Model, a : Int32, b : Int32) -> Bool {
  let (a, b) = (self.find(a), self.find(b))
  if a == b {
    return true
  }
  if self.vertices[a].dist(self.vertices[b]) > self.tolerance {
    return false
  }
  self.same[b] = a
  true
}

///|
fn Model::ends(self : Model, u : Use) -> (Int32, Int32) {
  let (a, z) = self.rims[u.rim].ends
  let (a, z) = if u.forward { (a, z) } else { (z, a) }
  (
    self.find(if u.start >= 0 { u.start } else { a }),
    self.find(if u.stop >= 0 { u.stop } else { z }),
  )
}

///|
/// The edge of an EDGE_CURVE, and whether it runs from the file's start to its end.
fn Model::edge_curve(self : Model, id : Int64) -> Use? raise StepError {
  if self.rim_of.get(id) is Some(u) {
    return u
  }
  let e = self.geo.ex.entity(id)
  if e.name() != "EDGE_CURVE" {
    raise NotCovered("not supported yet: edge \{e.name()}")
  }
  let a = self.vertex(reference(e.at(1), "edge start"))
  let z = self.vertex(reference(e.at(2), "edge end"))
  let along = truth(e.at(4), "edge sense")
  let (p, q) = (self.vertices[a], self.vertices[z])
  let together = a == z || p == q
  let (curve, along, given) = match e.at(3) {
    Ref(c) => (self.geo.curve(c), along, self.geo.pcurves(c))
    Null => {
      // Some exporters leave an edge between two faces without its curve.
      if together {
        raise Refused("edge #\{id} has no curve and closes on one vertex")
      }
      let (curve, along) = self.meeting(id, p, q)
      self.made_curves += 1
      (curve, along, [])
    }
    _ => raise Refused("edge geometry: expected a reference")
  }
  // A straight edge whose vertices are far off its line is the line between them: a direction
  // written wrong.
  let (curve, along) = if curve is Line(origin~, direction~, ..) &&
    !together &&
    [p, q]
    .iter()
    .any(v => {
      let d = v - origin
      (d - direction.scale(d.dot(direction))).len() > MAX_GAP
    }) &&
    unit_or(q - p) is Some(direction) {
    self.lines_between += 1
    (StepCurve::Line(origin=p, direction~, magnitude=1.0), true)
  } else {
    (curve, along)
  }
  let made = if curve is Line(..) && together {
    // No length: the loops go on without it.
    self.meet(a, z) |> ignore
    None
  } else {
    if together {
      self.meet(a, z) |> ignore
    }
    self.geo.work.spend(
      match curve {
        Spline(s) => 32 * s.points.length()
        Polyline(p) => 32 * p.length()
        _ => 32
      },
    )
    let (rim, forward) = rim_on(
      curve,
      (p, q),
      (a, z),
      together,
      along,
      self.tolerance,
      given,
    ) catch {
      Refused(m) => raise Refused("edge #\{id}: \{m}")
      NotCovered(m) => raise NotCovered("edge #\{id}: \{m}")
    }
    self.rims.push(rim)
    let (lo, hi) = rim.interval
    for at in [(rim.ends.0, lo), (rim.ends.1, hi)] {
      let gap = rim.point(at.1).dist(self.vertices[at.0])
      self.gaps[at.0] = fmax(self.gaps[at.0], gap)
      self.check_vertex(gap, "edge #\{id}")
    }
    Some(use_of(self.rims.length() - 1, forward))
  }
  self.rim_of.set(id, made)
  made
}

///|
/// The curve of an edge that has none, from `p` to `q` where the surfaces of the two faces that
/// use it meet: two planes, or a plane square to the axis of a round one (any plane, of a
/// sphere). The second value says whether it runs as the curve does.
fn Model::meeting(
  self : Model,
  id : Int64,
  p : Vec3,
  q : Vec3,
) -> (StepCurve, Bool) raise StepError {
  let bare = match self.bare {
    Some(b) => b
    None => {
      let b = self.geo.ex.bare_edges()
      self.bare = Some(b)
      b
    }
  }
  let faces = bare.get(id).unwrap_or([])
  guard faces is [f, g] else {
    raise Refused(
      "edge #\{id} has no curve, and \{faces.length()} faces to find it from",
    )
  }
  let surface = (f : (Int64, Array[Int64])) => {
    let e = self.geo.ex.entity(f.0)
    self.geo.surface(reference(e.at(2), "face surface"))
  }
  let (a, b) = (surface(f), surface(g))
  let circle = (origin : Vec3, axis : Vec3) => {
    let d = p - origin
    let d = d - axis.scale(d.dot(axis))
    guard unit_or(d) is Some(x) else {
      raise Refused(
        "edge #\{id} has no curve, and its faces don't meet along it",
      )
    }
    let at = { origin, axis, x, }
    let radius = d.len()
    // The shorter way round, unless another edge of the same loop is there.
    let r = q - origin
    let turn = @det.atan2(r.dot(at.y()), r.dot(x))
    let turn = if turn < 0.0 { turn + TAU } else { turn }
    let middle = (turn : Double) => {
      let (sin, cos) = @det.sin_cos(0.5 * turn)
      origin + x.scale(radius * cos) + at.y().scale(radius * sin)
    }
    let taken = (m : Vec3) => {
      [..f.1, ..g.1]
      .iter()
      .any(o => {
        if o == id {
          return false
        }
        guard self.geo.ex.get(o) is Some(e) && e.at(3) is Ref(_) else {
          return false
        }
        guard (self.edge_curve(o) catch { _ => None }) is Some(u) else {
          return false
        }
        let rim = self.rims[u.rim]
        nearest_on(rim.eval, rim.interval, rim.knots, m).1 <= 1.0e-3 * radius
      })
    }
    let up = turn <= PI
    let (short, long) = if up { (turn, turn - TAU) } else { (turn - TAU, turn) }
    let sweep = if taken(middle(short)) { long } else { short }
    if taken(middle(sweep)) {
      raise Refused("edge #\{id} has no curve, and no room between its faces")
    }
    (StepCurve::Circle(at~, radius~), sweep > 0.0)
  }
  let square = (n : Vec3, axis : Vec3) => n.cross(axis).len() <= 1.0e-9
  match (a, b) {
    (Plane(at=a), Plane(at=b)) => {
      guard a.axis.cross(b.axis).len() > 1.0e-9 &&
        unit_or(q - p) is Some(direction) else {
        raise Refused("edge #\{id} has no curve, and its faces don't meet")
      }
      (Line(origin=p, direction~, magnitude=1.0), true)
    }
    (Plane(at=plane), round) | (round, Plane(at=plane)) =>
      match round {
        Sphere(at~, ..) => {
          let h = (plane.origin - at.origin).dot(plane.axis)
          circle(at.origin + plane.axis.scale(h), plane.axis)
        }
        Cylinder(at~, ..) | Cone(at~, ..) | Torus(at~, ..) => {
          if !square(plane.axis, at.axis) {
            raise NotCovered(
              "not supported yet: an edge without a curve where a slanted plane cuts a round face (#\{id})",
            )
          }
          let h = (plane.origin - at.origin).dot(at.axis)
          circle(at.origin + at.axis.scale(h), at.axis)
        }
        _ =>
          raise NotCovered(
            "not supported yet: an edge without a curve on a free-form face (#\{id})",
          )
      }
    _ =>
      raise NotCovered(
        "not supported yet: an edge without a curve between two curved faces (#\{id})",
      )
  }
}

///|
/// The faces that use each EDGE_CURVE without a curve, each with all its edges.
fn Exchange::bare_edges(
  self : Exchange,
) -> @hashmap.HashMap[Int64, Array[(Int64, Array[Int64])]] {
  let out = @hashmap.HashMap([])
  for id in self.order {
    guard self.get(id) is Some(f) &&
      (f.name() == "ADVANCED_FACE" || f.name() == "FACE_SURFACE") &&
      f.at(1) is List(bounds) else {
      continue
    }
    let edges = []
    let bare = []
    for b in bounds {
      guard b is Ref(b) &&
        self.get(b) is Some(b) &&
        b.ref_at(1) is Some(l) &&
        self.get(l) is Some(l) &&
        l.name() == "EDGE_LOOP" &&
        l.at(1) is List(uses) else {
        continue
      }
      for u in uses {
        if u is Ref(u) &&
          self.get(u) is Some(u) &&
          u.ref_at(3) is Some(e) &&
          self.get(e) is Some(curve) {
          edges.push(e)
          if curve.name() == "EDGE_CURVE" &&
            curve.at(3) is Null &&
            !bare.contains(e) &&
            bare.length() < 100 {
            bare.push(e)
          }
        }
      }
    }
    for e in bare {
      add_to(out, e, (id, edges))
    }
  }
  out
}

///|
/// The farthest an edge may be from its faces, or a vertex from its edges, mm. The original
/// keeps a record's tolerances within 1 mm, and they are to cover the gap with some to spare.
const MAX_GAP : Double = 0.5

///|
/// Refuses a gap past the most a record's tolerance can cover.
fn check_gap(gap : Double, what : String, of : String) -> Unit raise StepError {
  if !(gap <= MAX_GAP) {
    raise Refused("\{what} lies \{gap} mm off \{of}")
  }
}

///|
/// Refuses a vertex too far from an edge, and counts one no rounding makes.
fn Model::check_vertex(
  self : Model,
  gap : Double,
  of : String,
) -> Unit raise StepError {
  check_gap(gap, "a vertex", "its \{of}")
  if gap > fmax(10.0 * self.tolerance, 0.01) {
    self.far_vertices += 1
    self.farthest = fmax(self.farthest, gap)
  }
}

///|
/// A length as Rust's `{:.3e}` has it.
fn in_powers(x : Double) -> String {
  if !(x > 1.0e-300 && x < 1.0e300) {
    return "\{x}"
  }
  let mut m = x
  let mut e = 0
  while m >= 10.0 {
    m /= 10.0
    e += 1
  }
  while m < 1.0 {
    m *= 10.0
    e -= 1
  }
  let mut n = (m * 1000.0 + 0.5).to_int()
  if n >= 10000 {
    n = 1000
    e += 1
  }
  "\{n / 1000}.\{(n % 1000).to_string().pad_start(3, '0')}e\{e}"
}

///|
/// A number below 1 as Rust's `{}` has it, without a power of ten.
fn in_digits(x : Double) -> String {
  let s = "\{x}"
  guard s.split("e-").to_array() is [m, e] else { return s }
  let e = @string.parse_int(e) catch { _ => return s }
  if e < 1 || e > 30 {
    return s
  }
  "0.\{"0".repeat(e - 1)}\{m.to_owned().replace_all(old=".", new="")}"
}

///|
/// What was put right in the body and what of the file is not as it should be, in the words of
/// `solidcore-step`'s `assembly.rs` where it has them.
fn Model::said(self : Model) -> Array[String] {
  let out = []
  if self.made_curves > 0 {
    out.push(
      "\{self.made_curves} edges with no curve rebuilt from their faces' intersection",
    )
  }
  if self.lines_between > 0 {
    out.push(
      "\{self.lines_between} line edges whose vertices lie off their LINE read as the segment between them",
    )
  }
  if self.far_vertices > 0 {
    out.push(
      "\{self.far_vertices} ends of edges lie off their vertices (up to \{in_powers(self.farthest)} mm)",
    )
  }
  if self.loops_turned > 0 {
    out.push(
      "\{self.loops_turned} inner loops written the way their outer loop runs turned round",
    )
  }
  if self.outsides > 0 {
    out.push(
      "\{self.outsides} faces on a sphere or torus that are the outside of their loops given the surface's seams",
    )
  }
  if self.seams > 0 {
    out.push(
      "\{self.seams} seam edges added to faces that wind around their surface",
    )
  }
  let mut off = 0
  let mut most = 0.0
  for r in self.rims {
    if r.tolerance > fmax(10.0 * self.tolerance, 0.001) {
      off += 1
      most = fmax(most, r.tolerance)
    }
  }
  if off > 0 {
    out.push(
      "\{off} edges lie off their faces' surfaces by more than \{in_digits(self.tolerance)} mm: their tolerances are the gaps they have (up to \{in_powers(most)} mm)",
    )
  }
  if self.faces_turned > 0 {
    out.push(
      "\{self.faces_turned} faces turned over: their loops disagree with their same_sense",
    )
  }
  out.append(self.notes)
  out
}

///|
fn Model::oriented_edge(
  self : Model,
  id : Int64,
  depth : Int32,
) -> Use? raise StepError {
  let e = self.geo.ex.entity(id)
  match e.name() {
    "ORIENTED_EDGE" => {
      if depth > 4 {
        raise Refused("oriented edge #\{id} of oriented edges")
      }
      let forward = truth(e.at(4), "oriented edge orientation")
      match self.oriented_edge(reference(e.at(3), "oriented edge"), depth + 1) {
        Some(u) => Some({ ..u, forward: u.forward == forward, })
        None => None
      }
    }
    _ => self.edge_curve(id)
  }
}

///|
/// The vertex at a corner of a polygon: one a CARTESIAN_POINT.
fn Model::corner(self : Model, id : Int64) -> Int32 raise StepError {
  if self.vertex_of.get(id) is Some(v) {
    return self.find(v)
  }
  let v = self.add_vertex(self.geo.point(id))
  self.vertex_of.set(id, v)
  v
}

///|
/// A POLY_LOOP: a line from each point to the next and from the last to the first, shared with
/// every other polygon that has the two points.
fn Model::polygon(
  self : Model,
  id : Int64,
  list : Array[Val],
) -> Array[Use] raise StepError {
  let points : Array[Int64] = []
  for v in list {
    let p = reference(v, "poly loop")
    if points.last() != Some(p) {
      points.push(p)
    }
  }
  if points.length() > 1 && points.last() == points.get(0) {
    points.pop() |> ignore
  }
  if points.length() < 3 {
    raise Refused("poly loop #\{id} with \{points.length()} points")
  }
  points.mapi((i, a) => {
    let b = points[(i + 1) % points.length()]
    let (from, to) = if a < b { (a, b) } else { (b, a) }
    let rim = match self.sides.get((from, to)) {
      Some(r) => r
      None => {
        let (v, w) = (self.corner(from), self.corner(to))
        let (p, q) = (self.vertices[v], self.vertices[w])
        guard p.dist(q) > self.tolerance && unit_or(q - p) is Some(direction) else {
          raise Refused("poly loop #\{id}: a side of no length")
        }
        let (rim, _) = rim_on(
          Line(origin=p, direction~, magnitude=1.0),
          (p, q),
          (v, w),
          false,
          true,
          self.tolerance,
          [],
        )
        self.rims.push(rim)
        self.sides.set((from, to), self.rims.length() - 1)
        self.rims.length() - 1
      }
    }
    use_of(rim, a < b)
  })
}

///|
/// The plane a FACE without a surface lies in: that of its largest loop, which runs about its
/// normal.
fn Model::plane_of(
  self : Model,
  loops : Array[Array[Use]],
) -> StepSurface raise StepError {
  let mut best = @values.vec3(0.0, 0.0, 0.0)
  let mut origin = best
  for l in loops {
    let points = []
    for u in l {
      let rim = self.rims[u.rim]
      let (lo, hi) = rim.interval
      for k in 0..<8 {
        let f = k.to_double() / 8.0
        points.push(
          rim.point(lo + (hi - lo) * (if u.forward { f } else { 1.0 - f })),
        )
      }
    }
    let first = points[0]
    let mut sum = @values.vec3(0.0, 0.0, 0.0)
    for i in 2..<points.length() {
      sum = sum + (points[i - 1] - first).cross(points[i] - first)
    }
    if sum.len() > best.len() {
      best = sum
      origin = first
    }
  }
  guard unit_or(best) is Some(axis) else {
    raise Refused("a face without a surface, whose loops lie in no plane")
  }
  let side = if axis.x.abs() < 0.6 {
    @values.vec3(1.0, 0.0, 0.0)
  } else {
    @values.vec3(0.0, 1.0, 0.0)
  }
  guard unit_or(side - axis.scale(side.dot(axis))) is Some(x) else {
    raise Refused("a face without a surface, whose loops lie in no plane")
  }
  Plane(at={ origin, axis, x, })
}

///|
/// A face of a shell, `None` where a caller leaves it out.
fn Model::sheet(self : Model, id : Int64) -> Sheet raise StepError {
  let mut id = id
  let mut turned = false
  for _ in 0..<5 {
    let e = self.geo.ex.entity(id)
    if e.name() != "ORIENTED_FACE" {
      break
    }
    if !truth(e.at(3), "oriented face orientation") {
      turned = !turned
    }
    id = reference(e.at(2), "oriented face")
  }
  let e = self.geo.ex.entity(id)
  // A plain FACE has no surface: it lies in the plane of its loops.
  let plain = e.name() == "FACE"
  if !plain && e.name() != "ADVANCED_FACE" && e.name() != "FACE_SURFACE" {
    raise NotCovered("not supported yet: face \{e.name()}")
  }
  guard e.at(1) is List(bounds) && bounds.length() <= MAX_LOOP else {
    raise Refused("face without bounds")
  }
  let same_sense = plain || truth(e.at(3), "face sense")
  let surface = if plain { 0L } else { reference(e.at(2), "face surface") }
  let loops : Array[Array[Use]] = []
  let points = []
  let mut count = 0
  for b in bounds {
    let b = self.geo.ex.entity(reference(b, "face bound"))
    if b.name() != "FACE_OUTER_BOUND" && b.name() != "FACE_BOUND" {
      raise NotCovered("not supported yet: face bound \{b.name()}")
    }
    let loop_id = reference(b.at(1), "face bound loop")
    let along = truth(b.at(2), "face bound orientation")
    let l = self.geo.ex.entity(loop_id)
    match l.name() {
      "VERTEX_LOOP" =>
        points.push(self.vertex(reference(l.at(1), "vertex loop")))
      "EDGE_LOOP" => {
        guard l.at(1) is List(ids) else {
          raise Refused("edge loop #\{loop_id} without edges")
        }
        count += ids.length()
        if ids.is_empty() || count > MAX_LOOP {
          raise Refused("edge loop #\{loop_id} with \{ids.length()} edges")
        }
        let uses = ids.filter_map(v => {
          self.oriented_edge(reference(v, "oriented edge"), 0)
        })
        if uses.is_empty() {
          continue
        }
        let mut last = self.ends(uses[uses.length() - 1]).1
        for u in uses {
          let (a, z) = self.ends(u)
          if !self.meet(last, a) {
            raise Refused("edge loop #\{loop_id} is not connected")
          }
          last = z
        }
        loops.push(if along { uses } else { reversed_uses(uses) })
      }
      "POLY_LOOP" => {
        guard l.at(1) is List(corners) else {
          raise Refused("poly loop #\{loop_id} without points")
        }
        count += corners.length()
        if count > MAX_LOOP {
          raise Refused("poly loop #\{loop_id} with \{corners.length()} points")
        }
        let uses = self.polygon(loop_id, corners)
        loops.push(if along { uses } else { reversed_uses(uses) })
      }
      n => raise NotCovered("not supported yet: loop \{n}")
    }
  }
  // Points of the face, to know how far it reaches.
  let near = points.map(v => self.vertices[v])
  for l in loops {
    for u in l {
      let rim = self.rims[u.rim]
      let breaks = rim.breaks()
      for i in 1..<breaks.length() {
        for k in 0..<4 {
          let t = breaks[i - 1] +
            (breaks[i] - breaks[i - 1]) * k.to_double() / 4.0
          near.push(rim.point(t))
        }
      }
      near.push(rim.point(rim.interval.1))
    }
  }
  let (locus, keeps) = locus_of(
    if plain {
      self.plane_of(loops)
    } else {
      self.geo.surface(surface)
    },
    near,
    self.tolerance,
    self.geo.work,
  )
  // The file's loops run about the face's normal: about the surface's where the two agree.
  let forward = same_sense == keeps
  {
    source: id,
    surface,
    locus,
    forward: forward != turned,
    loops: if forward {
      loops
    } else {
      loops.map(reversed_uses)
    },
    points,
    plan: [],
  }
}

///|
/// Turns a face the file gives the wrong sense: its loops run the other way about its
/// surface.
fn Model::turn_over(self : Model, s : Sheet, traces : Array[Trace]) -> Unit {
  s.forward = !s.forward
  s.loops = s.loops.map(reversed_uses)
  for i, t in traces {
    traces[i] = t.turned()
  }
  self.faces_turned += 1
}

///|
fn Trace::turned(self : Trace) -> Trace {
  {
    ..self,
    legs: self.legs
    .rev()
    .map(l => {
      ..l,
      use_: { ..l.use_, forward: !l.use_.forward, },
      marks: l.marks.rev(),
    }),
    winds: (-self.winds.0, -self.winds.1),
  }
}

///|
/// Decides the record's faces of a face, and makes the seams they need.
fn Model::plan(self : Model, s : Sheet) -> Unit raise StepError {
  let locus = s.locus
  let traces = s.loops.map(l => {
    let t = trace(self.geo.work, self.rims, locus, l)
    check_gap(t.off, "an edge", "the face's surface")
    t
  })
  let (pa, pb) = locus.period
  let round_a = traces.iter().any(t => t.winds.0 != 0)
  let round_b = traces.iter().any(t => t.winds.1 != 0)
  if round_a && round_b {
    raise NotCovered(
      "not supported yet: a face whose loops go round its surface both ways",
    )
  }
  if traces.iter().any(t => t.winds.0.abs() > 1 || t.winds.1.abs() > 1) {
    raise NotCovered(
      "not supported yet: a face whose loop goes round its surface more than once",
    )
  }
  let closed = (pa > 0.0 || locus.left_pole is Some(_)) &&
    (pb > 0.0 || (locus.low_pole is Some(_) && locus.high_pole is Some(_))) &&
    (pa > 0.0 || pb > 0.0)
  if traces.is_empty() {
    if !closed {
      raise Refused("a face without edges on an open surface")
    }
    s.plan = [[self.whole(s, [], [])]]
    return
  }
  // The holes a seam goes through, which are then part of the outer loop.
  let joined : Array[Int32] = []
  let bands = if round_a || round_b {
    self.bands(s, traces, round_b, joined)
  } else {
    []
  }
  // The other loops: how many of the others each is inside of.
  let rings = traces.map(t => t.polygon())
  let flat = []
  for i, t in traces {
    if t.winds == (0, 0) {
      flat.push(i)
    }
  }
  let area = rings.map(signed_area)
  let spot = (i : Int32) => {
    // (between two of its points, not at a vertex another loop may share)
    let l = traces[i].legs[0].marks
    let m = l[l.length() / 2]
    @values.vec2(m.a, m.b)
  }
  let boxes = rings.map(r => {
    let (c, _) = extent(r.map(p => @values.vec3(p.x, p.y, 0.0)))
    let mut w = 0.0
    let mut h = 0.0
    for p in r {
      w = fmax(w, (p.x - c.x).abs())
      h = fmax(h, (p.y - c.y).abs())
    }
    (c, w, h)
  })
  let around = (i : Int32, j : Int32) => {
    if area[j].abs() <= area[i].abs() {
      return false
    }
    let (c, w, h) = boxes[j]
    let p = spot(i)
    if (pa == 0.0 && (p.x - c.x).abs() > w) ||
      (pb == 0.0 && (p.y - c.y).abs() > h) {
      return false
    }
    self.geo.work.spend(rings[j].length())
    inside_after(rings[j], spot(i), locus.period) is Some(_)
  }
  let depth = Array::make(traces.length(), 0)
  for i in flat {
    for j in flat {
      if i != j && around(i, j) {
        depth[i] += 1
      }
    }
    if !(area[i].abs() > 0.0) {
      raise Refused("a loop that encloses nothing")
    }
  }
  let top = flat.filter(i => depth[i] == 0)
  let mut whole = false
  if bands.is_empty() {
    let negative = top.filter(i => area[i] < 0.0).length()
    if negative == top.length() {
      if closed {
        if locus.kind is (Sphere(_, _) | Torus(_, _, _)) {
          self.outsides += 1
        }
        if self.turn_ball(s, top.map(i => traces[i])) {
          self.plan(s)
          return
        }
        whole = true
      } else {
        // An outer bound that runs the wrong way about the surface.
        self.turn_over(s, traces)
        for i, a in area {
          area[i] = -a
          rings[i].rev_in_place()
        }
      }
    } else if negative > 0 && closed {
      raise NotCovered(
        "not supported yet: a face with loops on both sides of each other",
      )
    }
  }
  let base = if whole || !bands.is_empty() { 1 } else { 0 }
  let outers : Array[(Int32?, Array[Use], Array[Array[Use]])] = []
  let holes = []
  let all = if whole { Some(self.whole(s, traces, joined)) } else { None }
  for i in flat {
    let uses = traces[i].legs.map(l => l.use_)
    let hole = (depth[i] + base) % 2 == 1
    let uses = if hole != (area[i] < 0.0) {
      self.loops_turned += 1
      reversed_uses(uses)
    } else {
      uses
    }
    if joined.contains(i) {
      continue
    }
    if hole {
      holes.push((i, uses))
    } else {
      outers.push((Some(i), uses, []))
    }
  }
  if all is Some(uses) {
    outers.push((None, uses, []))
  }
  for b in bands {
    outers.push((None, b.uses, []))
  }
  for h in holes {
    let (i, uses) = h
    // The innermost of the loops round it, or else the band it is in.
    let mut best = -1
    for k, o in outers {
      match o.0 {
        Some(j) =>
          if around(i, j) &&
            (best < 0 || outers[best].0 is None || depth[j] == depth[i] - 1) {
            best = k
          }
        None => {
          if best >= 0 {
            continue
          }
          if whole || bands.length() == 1 {
            best = k
          } else {
            let y = if round_b { spot(i).x } else { spot(i).y }
            let b = bands[k - (outers.length() - bands.length())]
            if b.holds(y, if round_b { pa } else { pb }) {
              best = k
            }
          }
        }
      }
    }
    if best < 0 {
      raise Refused("a hole outside its face")
    }
    outers[best].2.push(uses)
  }
  s.plan = outers.map(o => [o.1, ..o.2])
}

///|
/// Turns the ball whose face is all of it but for `holes` so that its axis goes through one of
/// them, its x axis to where that one starts: that hole's edge then goes round the axis and the
/// face reaches from it to the other pole, as SolidCraft has it (`complete_sphere_outside` of
/// `solidcore-step`'s `assembly/seams.rs`). Whether there is a hole it can be done with, no
/// other being in the way.
fn Model::turn_ball(
  self : Model,
  s : Sheet,
  holes : Array[Trace],
) -> Bool raise StepError {
  guard s.locus.kind is Sphere(at, r) else { return false }
  for k, hole in holes {
    if k == 8 {
      break
    }
    let mut mean = @values.vec3(0.0, 0.0, 0.0)
    let mut count = 0
    for l in hole.legs {
      for i in 1..<l.marks.length() {
        if s.locus.point(l.marks[i].a, l.marks[i].b) is Some(p) {
          mean = mean + (p - at.origin)
          count += 1
        }
      }
    }
    let m = hole.legs[0].marks[0]
    guard mean.len() > self.tolerance * count.to_double() &&
      unit_or(mean) is Some(axis) &&
      s.locus.point(m.a, m.b) is Some(start) else {
      continue
    }
    let start = start - at.origin
    guard unit_or(start - axis.scale(start.dot(axis))) is Some(x) else {
      continue
    }
    let locus = Locus::of(
      Sphere({ origin: at.origin, axis, x, }, r),
      self.tolerance,
    )
    let turns = s.loops.map(l => {
      trace(self.geo.work, self.rims, locus, l).winds.0
    }) catch {
      Refused(_) => continue
      e => raise e
    }
    let own = turns.filter(w => w != 0)
    if own is [1 | -1] {
      s.locus = locus
      return true
    }
  }
  false
}

///|
/// A part of a face between two loops that go round its surface, or one and a pole.
priv struct BandPart {
  uses : Array[Use]
  low : Double
  high : Double
}

///|
fn BandPart::holds(self : BandPart, y : Double, period : Double) -> Bool {
  let y = if period > 0.0 && y < self.low {
    y + period * ((self.low - y) / period).ceil()
  } else {
    y
  }
  y >= self.low && y <= self.high
}

///|
/// A trace in the coordinates of its winding: x round, y across. Turned over (`swap`), for one
/// that goes round in b.
fn across_of(m : Mark, swap : Bool) -> (Double, Double) {
  if swap {
    (m.b, m.a)
  } else {
    (m.a, m.b)
  }
}

///|
/// The parts of a face whose loops go round the surface.
fn Model::bands(
  self : Model,
  s : Sheet,
  traces : Array[Trace],
  swap : Bool,
  joined : Array[Int32],
) -> Array[BandPart] raise StepError {
  let locus = s.locus
  let py = if swap { locus.period.0 } else { locus.period.1 }
  let (low_pole, high_pole) = if swap {
    (locus.left_pole, locus.right_pole)
  } else {
    (locus.low_pole, locus.high_pole)
  }
  // Those that go round, from the lowest up: +1 where the face is above.
  let round : Array[(Double, Int32, Int32)] = []
  for i, t in traces {
    let w = if swap { -t.winds.1 } else { t.winds.0 }
    if w != 0 {
      let mut sum = 0.0
      let mut n = 0.0
      for l in t.legs {
        for m in l.marks {
          sum += across_of(m, swap).1
          n += 1.0
        }
      }
      let y = sum / n
      let y = if py > 0.0 { y - py * (y / py).floor() } else { y }
      round.push((y, i, w))
    }
  }
  round.sort_by((a, b) => a.0.compare(b.0))
  let n = round.length()
  let fits = (sign : Int32) => {
    for k in 1..<n {
      if round[k].2 == round[k - 1].2 {
        return false
      }
    }
    if py > 0.0 {
      return n % 2 == 0
    }
    (round[0].2 * sign > 0 || low_pole is Some(_)) &&
    (round[n - 1].2 * sign < 0 || high_pole is Some(_))
  }
  if !fits(1) {
    if fits(-1) {
      self.turn_over(s, traces)
      for k, r in round {
        round[k] = (r.0, r.1, -r.2)
      }
    } else if n % 2 == 0 && py == 0.0 {
      // Two rims that go round the same way: the face is between them.
      for k, r in round {
        let w = if k % 2 == 0 { 1 } else { -1 }
        if r.2 != w {
          traces[r.1] = traces[r.1].turned()
          round[k] = (r.0, r.1, w)
          self.loops_turned += 1
        }
      }
    } else {
      raise Refused("a face whose loops round its surface don't bound it")
    }
  }
  // Each from a lower loop, or the low pole, up.
  let parts = []
  let mut k = 0
  if round[0].2 < 0 {
    if py > 0.0 {
      let last = round[n - 1]
      parts.push((Some(last), Some((round[0].0 + py, round[0].1, round[0].2))))
    } else {
      parts.push((None, Some(round[0])))
    }
    k = 1
  }
  while k < n {
    if k + 1 < n {
      parts.push((Some(round[k]), Some(round[k + 1])))
    } else if !(py > 0.0) {
      parts.push((Some(round[k]), None))
    }
    k += 2
  }
  parts.map(p => {
    let (lower, upper) = p
    let trace_of = (r : (Double, Int32, Int32)?) => {
      match r {
        Some(r) => Some(traces[r.1])
        None => None
      }
    }
    let others = []
    for i, t in traces {
      if !(lower is Some(r) && r.1 == i) && !(upper is Some(r) && r.1 == i) {
        others.push((i, t))
      }
    }
    self.seams += 1
    let uses = self.band(
      s,
      trace_of(lower),
      trace_of(upper),
      others,
      swap,
      joined,
    )
    {
      uses,
      low: match lower {
        Some(r) => r.0
        None => -inf
      },
      high: match upper {
        Some(r) => r.0
        None => inf
      },
    }
  })
}

///|
/// A point where a line across the band meets a loop: how far across, the edge's parameter
/// and the leg it is on.
priv struct Crossing {
  y : Double
  t : Double
  leg : Leg
  /// The mark it is between this one and the next.
  mark : Int32
}

///|
/// Where the line at `x` (by whole periods) meets a loop.
fn crossings(
  t : Trace,
  x : Double,
  period : Double,
  swap : Bool,
) -> Array[Crossing] {
  let out = []
  for leg in t.legs {
    let marks = leg.marks
    for i in 1..<marks.length() {
      let (x0, y0) = across_of(marks[i - 1], swap)
      let (x1, y1) = across_of(marks[i], swap)
      if x0 == x1 {
        continue
      }
      let (lo, hi) = (fmin(x0, x1), fmax(x0, x1))
      let mut at = x
      if period > 0.0 {
        at = x + period * ((lo - x) / period).ceil()
      }
      if at >= lo && at < hi {
        let f = (at - x0) / (x1 - x0)
        out.push({
          y: y0 + f * (y1 - y0),
          t: marks[i - 1].t + f * (marks[i].t - marks[i - 1].t),
          leg,
          mark: i - 1,
        })
      }
    }
  }
  out
}

///|
/// The vertex where the line at `x` meets the loop at `c`: an end of the edge when it is
/// there, else a new vertex the edge is to be cut at.
fn Model::vertex_at(
  self : Model,
  s : Sheet,
  c : Crossing,
  x : Double,
  period : Double,
  swap : Bool,
) -> Int32 raise StepError {
  let rim = self.rims[c.leg.use_.rim]
  // The parameter, closer than the straight line between two marks.
  let (m, n) = (c.leg.marks[c.mark], c.leg.marks[c.mark + 1])
  let mut p = m.t
  let mut q = n.t
  let x0 = across_of(m, swap).0
  let x1 = across_of(n, swap).0
  let x = towards(x, 0.5 * (x0 + x1), period)
  let mut hint = (m.a, m.b)
  for _ in 0..<60 {
    let t = 0.5 * (p + q)
    if !((p < t && t < q) || (q < t && t < p)) {
      break
    }
    guard s.locus.locate(rim.point(t), Some(hint)) is Some(at) else { break }
    hint = (at.a, at.b)
    let here = if swap { at.b } else { at.a }
    if (here - x) * (x1 - x0) < 0.0 {
      p = t
    } else {
      q = t
    }
  }
  let t = 0.5 * (p + q)
  let here = rim.point(t)
  let near = fmax(self.tolerance, 1.0e-9)
  let known = [
    (rim.interval.0, rim.ends.0),
    (rim.interval.1, rim.ends.1),
    ..self.cuts.get(c.leg.use_.rim).unwrap_or([]),
  ]
  for k in known {
    if self.vertices[k.1].dist(here) <= near ||
      (t - k.0).abs() <= 1.0e-9 * (rim.interval.1 - rim.interval.0) {
      return self.find(k.1)
    }
  }
  let v = self.add_vertex(here)
  match self.cuts.get(c.leg.use_.rim) {
    Some(list) => list.push((t, v))
    None => self.cuts.set(c.leg.use_.rim, [(t, v)])
  }
  v
}

///|
/// A loop the seam of a band goes through: where it comes to it and where it leaves.
priv struct Pass {
  index : Int32
  trace : Trace
  from : Crossing
  to : Crossing
}

///|
/// The loop of a band between a lower and an upper loop (or a pole), joined by a seam that is
/// run up and back. Where holes leave no way across, the seam goes through them, from one to
/// the next, and they become part of the loop (`joined` says which).
fn Model::band(
  self : Model,
  s : Sheet,
  lower : Trace?,
  upper : Trace?,
  others : Array[(Int32, Trace)],
  swap : Bool,
  joined : Array[Int32],
) -> Array[Use] raise StepError {
  let locus = s.locus
  let (px, py) = if swap {
    (locus.period.1, locus.period.0)
  } else {
    locus.period
  }
  // Candidates: at a vertex of either loop, then anywhere.
  let xs : Array[Double] = []
  for t in [lower, upper] {
    if t is Some(t) {
      let every = 1 + t.legs.length() / 64
      for i, l in t.legs {
        if i % every == 0 {
          xs.push(across_of(l.marks[0], swap).0)
        }
      }
    }
  }
  if lower is None && upper is None {
    // A net starts where it does, so as not to be cut.
    xs.push(
      match locus.kind {
        Net(net, _) => {
          let (u, v) = net.domain()
          if swap {
            v.0
          } else {
            u.0
          }
        }
        _ => 0.0
      },
    )
  }
  let vertices = xs.length()
  for k in 0..<64 {
    xs.push(px * (k.to_double() + 0.37) / 64.0)
  }
  // The lower loop's highest crossing, the upper one's lowest above it.
  let ends = (x : Double) => {
    let mut a : Crossing? = None
    if lower is Some(l) {
      for c in crossings(l, x, px, swap) {
        if a is None || (a is Some(b) && c.y > b.y) {
          a = Some(c)
        }
      }
    }
    let mut z : Crossing? = None
    let mut z_y = inf
    if upper is Some(u) {
      for c in crossings(u, x, px, swap) {
        let y = if a is Some(a) && py > 0.0 {
          c.y + py * ((a.y - c.y) / py + 1.0e-9).ceil()
        } else {
          c.y
        }
        if y < z_y {
          z = Some(c)
          z_y = y
        }
      }
    }
    (a, z, z_y)
  }
  let at_vertex = (c : Crossing?) => {
    match c {
      Some(c) => {
        let rim = self.rims[c.leg.use_.rim]
        let m = c.leg.marks
        let near = 1.0e-7 * (rim.interval.1 - rim.interval.0)
        (c.t - m[0].t).abs() <= near ||
        (c.t - m[m.length() - 1].t).abs() <= near
      }
      None => true
    }
  }
  // The holes the line at x goes through on its way, lowest first; none where it does not
  // go cleanly in and out of each.
  let through = (x : Double, a : Crossing?, z_y : Double) => {
    let found : Array[(Double, Double, Pass)] = []
    for o in others {
      let (index, trace) = o
      let on = crossings(trace, x, px, swap)
        .map(c => {
          let y = if a is Some(a) && py > 0.0 {
            c.y + py * ((a.y - c.y) / py).ceil()
          } else {
            c.y
          }
          (y, c)
        })
        .filter(c => !(a is Some(a) && c.0 < a.y) && c.0 <= z_y)
      if on.is_empty() {
        continue
      }
      guard on is [p, q] && p.0 != q.0 else { return None }
      let (p, q) = if p.0 < q.0 { (p, q) } else { (q, p) }
      found.push((p.0, q.0, { index, trace, from: p.1, to: q.1, }))
    }
    found.sort_by((a, b) => a.0.compare(b.0))
    for i in 1..<found.length() {
      if found[i].0 <= found[i - 1].1 {
        return None
      }
    }
    Some(found.map(f => f.2))
  }
  let mut chosen : (Double, Crossing?, Crossing?, Array[Pass])? = None
  let mut chosen_rank = 1_000_000
  for i, x in xs {
    if i >= vertices && chosen_rank < 3 {
      break
    }
    let (a, z, z_y) = ends(x)
    if (lower is Some(_) && a is None) || (upper is Some(_) && z is None) {
      continue
    }
    if a is Some(a) && z is Some(_) && !(z_y > a.y) {
      continue
    }
    guard through(x, a, z_y) is Some(passes) else { continue }
    let rank = 3 * passes.length() +
      (if at_vertex(a) { 0 } else { 1 }) +
      (if at_vertex(z) { 0 } else { 1 })
    if rank < chosen_rank {
      chosen = Some((x, a, z, passes))
      chosen_rank = rank
    }
  }
  guard chosen is Some((x, a, z, passes)) else {
    raise NotCovered(
      "not supported yet: a face that goes round, with no way across it for a seam",
    )
  }
  let vertex = (c : Crossing?, low : Bool) => {
    match c {
      Some(c) => self.vertex_at(s, c, x, px, swap)
      None => self.pole_vertex(s, x, low, swap)
    }
  }
  let uses = (t : Trace) => t.legs.map(l => l.use_)
  // Each loop starts where the seam meets it; the edges are cut there later.
  let from = vertex(a, true)
  let up = []
  let down = []
  if lower is Some(l) && a is Some(c) {
    up.append(self.starting_at(uses(l), from, c))
  }
  let mut at = from
  for p in passes {
    let bottom = vertex(Some(p.from), true)
    let top = vertex(Some(p.to), false)
    let rim = self.seam(s, x, at, bottom, swap)
    let round = self.starting_at(uses(p.trace), bottom, p.from)
    guard self.split_at(round, top, p.to) is Some((there, back)) else {
      raise NotCovered("not supported yet: a hole a seam can't go through")
    }
    up.push(use_of(rim, true))
    up.append(there)
    down.push([..back, use_of(rim, false)])
    joined.push(p.index)
    at = top
  }
  let to = vertex(z, false)
  let rim = self.seam(s, x, at, to, swap)
  let out = [..up, use_of(rim, true)]
  if upper is Some(u) && z is Some(c) {
    out.append(self.starting_at(uses(u), to, c))
  }
  out.push(use_of(rim, false))
  for d in down.rev() {
    out.append(d)
  }
  out
}

///|
/// The uses from the one that starts at vertex `v`, or from the one `v` is to cut, which is
/// then there twice: from `v` on, and at the end up to it.
fn Model::starting_at(
  self : Model,
  uses : Array[Use],
  v : Int32,
  c : Crossing,
) -> Array[Use] {
  let n = uses.length()
  let turned = (k : Int32) => Array::makei(n, i => uses[(k + i) % n])
  let mut found = -1
  for k, u in uses {
    if self.ends(u).0 == v && (found < 0 || u.rim == c.leg.use_.rim) {
      found = k
    }
  }
  if found >= 0 {
    return turned(found)
  }
  for k, u in uses {
    if u.rim == c.leg.use_.rim && u.forward == c.leg.use_.forward {
      let out = turned(k)
      out[0] = { ..u, start: v, }
      out.push({ ..u, stop: v, })
      return out
    }
  }
  uses
}

///|
/// A loop in two at vertex `v`, or at the edge `v` is to cut, whose parts are then in both.
fn Model::split_at(
  self : Model,
  uses : Array[Use],
  v : Int32,
  c : Crossing,
) -> (Array[Use], Array[Use])? {
  for k, u in uses {
    if k > 0 && self.ends(u).0 == v {
      return Some((uses[:k].to_owned(), uses[k:].to_owned()))
    }
  }
  let at = (rim : Int32, w : Int32) => {
    for cut in self.cuts.get(rim).unwrap_or([]) {
      if self.find(cut.1) == w {
        return Some(cut.0)
      }
    }
    None
  }
  for k, u in uses {
    if u.rim == c.leg.use_.rim && u.forward == c.leg.use_.forward {
      guard at(u.rim, v) is Some(t) else { continue }
      let past = (w : Int32) => {
        match at(u.rim, w) {
          Some(s) => if u.forward { t > s } else { t < s }
          None => true
        }
      }
      if (u.start < 0 || past(u.start)) && (u.stop < 0 || !past(u.stop)) {
        return Some(
          (
            [..uses[:k], { ..u, stop: v, }],
            [{ ..u, start: v, }, ..uses[k + 1:]],
          ),
        )
      }
    }
  }
  None
}

///|
/// The vertex at a pole of the face's surface.
fn Model::pole_vertex(
  self : Model,
  s : Sheet,
  x : Double,
  low : Bool,
  swap : Bool,
) -> Int32 raise StepError {
  let locus = s.locus
  let pole = match (swap, low) {
    (false, true) => locus.low_pole
    (false, false) => locus.high_pole
    (true, true) => locus.left_pole
    (true, false) => locus.right_pole
  }
  guard pole is Some(y) &&
    (if swap { locus.point(y, x) } else { locus.point(x, y) }) is Some(p) else {
    raise Refused("a face open where its surface has no pole")
  }
  for v in s.points {
    if self.vertices[v].dist(p) <= fmax(10.0 * self.tolerance, 0.01) {
      let v = self.find(v)
      self.gaps[v] = fmax(self.gaps[v], self.vertices[v].dist(p))
      return v
    }
  }
  let v = self.add_vertex(p)
  s.points.push(v)
  v
}

///|
/// A new edge along the surface at `x`, from one vertex across to another: a line of a
/// cylinder or cone, a circle of a sphere or torus, or a net's own line.
fn Model::seam(
  self : Model,
  s : Sheet,
  x : Double,
  from : Int32,
  to : Int32,
  swap : Bool,
) -> Int32 raise StepError {
  let locus = s.locus
  let (p, q) = (self.vertices[from], self.vertices[to])
  let (at_p, at_q) = {
    let hint = if swap { None } else { None }
    guard locus.locate(p, hint) is Some(a) && locus.locate(q, hint) is Some(b) else {
      raise Refused("a seam off its surface")
    }
    (
      across_of({ t: 0.0, a: a.a, b: a.b, }, swap),
      across_of({ t: 0.0, a: b.a, b: b.b, }, swap),
    )
  }
  let py = if swap { locus.period.0 } else { locus.period.1 }
  let y0 = at_p.1
  let y1 = if py > 0.0 {
    // Up from the lower one, all the way round where they are one.
    let up = at_q.1 + py * ((y0 - at_q.1) / py).ceil()
    if up <= y0 + 1.0e-9 * py {
      up + py
    } else {
      up
    }
  } else {
    at_q.1
  }
  let circle = (
    o : Vec3,
    x_axis : Vec3,
    y_axis : Vec3,
    r : Double,
    lo : Double,
    hi : Double,
  ) => {
    let (knots, points) = conic_arcs(
      o,
      x_axis.scale(r),
      y_axis.scale(r),
      lo,
      hi,
    )
    let form : @brep.Curve = RationalSpline(knots~, homogeneous=points)
    let curve : @brep.Curve = Circle(
      frame={ origin: o, x_axis, y_axis, },
      radius=r,
    )
    (curve, Some(form), (lo, hi), knots)
  }
  let half_plane = (at : Placement, a : Double) => {
    let (sin, cos) = @det.sin_cos(a)
    at.x.scale(cos) + at.y().scale(sin)
  }
  let (curve, nurbs, interval, knots) = match locus.kind {
    Cylinder(_, _) | Cone(_, _, _) => {
      let l = p.dist(q)
      guard unit_or(q - p) is Some(d) else {
        raise Refused("a face of no height")
      }
      let line : @brep.Curve = Line(start=p, end=p + d)
      (line, None, (0.0, l), [])
    }
    Sphere(at, r) => circle(at.origin, half_plane(at, x), at.axis, r, y0, y1)
    Torus(at, big, r) =>
      if swap {
        let (sin, cos) = @det.sin_cos(x)
        circle(
          at.origin + at.axis.scale(r * sin),
          at.x,
          at.y(),
          big + r * cos,
          y0,
          y1,
        )
      } else {
        let out = half_plane(at, x)
        circle(at.origin + out.scale(big), out, at.axis, r, y0, y1)
      }
    Net(net, _) => {
      let net = if swap { net.transposed() } else { net }
      let ((u0, u1), _) = net.domain()
      let (knots, points) = net.line(within(x, u0, u1, u1 - u0))
      let (knots, points) = if py > 0.0 && y1 > knots[knots.length() - 1] {
        // Through where the net closes.
        let turned = {
          u_knots: knots,
          v_knots: [0.0, 0.0, 1.0, 1.0],
          rows: points.map(p => [p, p]),
          degree: (net.degree.1, 1),
        }.unrolled((y0, y1))
        (turned.u_knots, turned.rows.map(r => r[0]))
      } else {
        (knots, points)
      }
      let (lo, hi) = (knots[0], knots[knots.length() - 1])
      let interval = (fmax(lo, y0), fmin(hi, y1))
      (record_curve(knots, points), None, interval, knots)
    }
    Flat(_) => raise Refused("a plane that closes on itself")
  }
  if !(interval.1 > interval.0) {
    raise Refused("a face of no height")
  }
  let form = nurbs.unwrap_or(curve)
  let rim = {
    curve,
    nurbs,
    interval,
    ends: (from, to),
    tolerance: self.tolerance,
    eval: CurveEval::of(form),
    knots,
    given: [],
  }
  for at in [(from, interval.0), (to, interval.1)] {
    let gap = rim.point(at.1).dist(self.vertices[at.0])
    self.gaps[at.0] = fmax(self.gaps[at.0], gap)
    check_gap(gap, "a seam's end", "its vertex")
  }
  self.rims.push(rim)
  self.rims.length() - 1
}

///|
/// The net's line at u.
fn Net::line(self : Net, u : Double) -> (Array[Double], Array[HPoint]) {
  let (p, _) = self.degree
  let n = self.rows.length()
  let span = @nurbs.span_of(self.u_knots, p, n, u)
  let values = match @nurbs.basis_ders(self.u_knots, span, p, u) {
    Some((v, _)) => v
    None => return (self.v_knots, self.rows[0])
  }
  let points = Array::makei(self.rows[0].length(), j => {
    let mut h = @geom.hpoint_zero
    for k in 0..<(p + 1) {
      h = h + self.rows[span + k - p][j].scale(values[k])
    }
    h
  })
  (self.v_knots, points)
}

///|
/// The outer loop of a face that is a whole closed surface but for the holes in it.
fn Model::whole(
  self : Model,
  s : Sheet,
  traces : Array[Trace],
  joined : Array[Int32],
) -> Array[Use] raise StepError {
  let locus = s.locus
  let (pa, pb) = locus.period
  if !(pa > 0.0 && pb > 0.0) {
    let others = traces.mapi((i, t) => (i, t))
    return self.band(s, None, None, others, pa == 0.0, joined)
  }
  // A line no hole crosses, or touches, from where the surface starts.
  let clear = (period : Double, swap : Bool) => {
    let start = match locus.kind {
      Net(net, _) => {
        let (u, v) = net.domain()
        if swap {
          v.0
        } else {
          u.0
        }
      }
      _ => 0.0
    }
    for k in 0..<256 {
      let x = start + period * (k.to_double() * 0.6180339887498949 % 1.0)
      if traces.iter().all(t => crossings(t, x, period, swap).is_empty()) {
        return x
      }
    }
    raise NotCovered("not supported yet: a closed face with holes all round it")
  }
  let a = clear(pa, false)
  let b = clear(pb, true)
  guard locus.point(a, b) is Some(p) else {
    raise Refused("a surface without a point somewhere")
  }
  let v = self.add_vertex(p)
  let round = self.seam(s, b, v, v, true)
  let tube = self.seam(s, a, v, v, false)
  [
    use_of(round, true),
    use_of(tube, true),
    use_of(round, false),
    use_of(tube, false),
  ]
}

///|
/// Cuts the edges where the seams need vertices, and names their parts in every loop.
fn Model::cut_edges(self : Model, sheets : Array[Sheet]) -> Unit {
  let parts : @hashmap.HashMap[Int32, Array[Int32]] = @hashmap.HashMap([])
  self.cuts.each((r, cuts) => {
    let rim = self.rims[r]
    let cuts = cuts.copy()
    cuts.sort_by((a, b) => a.0.compare(b.0))
    let list = []
    let mut from = (rim.interval.0, rim.ends.0)
    for to in [..cuts, (rim.interval.1, rim.ends.1)] {
      self.rims.push({ ..rim, interval: (from.0, to.0), ends: (from.1, to.1), })
      list.push(self.rims.length() - 1)
      from = to
    }
    parts.set(r, list)
  })
  for s in sheets {
    s.plan = s.plan.map(face => {
      face.map(uses => {
        let out : Array[Use] = []
        for u in uses {
          guard parts.get(u.rim) is Some(list) else {
            out.push(u)
            continue
          }
          let list = if u.forward { list } else { list.rev() }
          let run = list.map(rim => use_of(rim, u.forward))
          let mut from = 0
          let mut to = run.length()
          for k, part in run {
            let (a, z) = self.ends(part)
            if u.start >= 0 && a == self.find(u.start) {
              from = k
            }
            if u.stop >= 0 && z == self.find(u.stop) {
              to = k + 1
            }
          }
          for k in from..<to {
            out.push(run[k])
          }
        }
        out
      })
    })
  }
}
