// Domes on flat faces. Ported from solidcore-kernel/src/topology/brep/dome.rs,
// solidcore-ops/src/dome.rs, cad-refusals/src/dome.rs and the `Dome` step of crates/doc/src/eval.rs.
//
// The cap is one face per smooth run of the outline, each on its own rational tensor product:
// with `C` the face's middle, `n` its way out, `B(t)` the outline and a meridian of three weighted
// points `(x_j, y_j, w_j)`,
//
//   S(t, s) = C + x(s) (B(t) - C) + y(s) n
//
// so at `s = 0` it is the outline itself and at `s = 1` every row meets the apex `C + h n`. The
// original sews the cap onto the edges the face leaves open; here it takes the face's place in
// the record.

///|
/// How many times a Bezier span whose sign is not yet proved is split in two, at most.
const MAX_DOME_SPLITS : Int32 = 8

///|
/// Relative slack on a circle's radius and middle, for rounding only.
const DOME_RADIUS_SLACK : Double = 1.0e-9

///|
/// The cosine of half a degree (`ANG_TOL_DEG`): curves that turn less where they meet run on
/// smoothly.
const SMOOTH_JOINT_COS : Double = 0.9999619230641713

///|
/// A piece of the outline over 0..1, turned to run on from the one before: a clamped spline, its
/// points times their weights.
priv struct DomePiece {
  degree : Int32
  knots : Array[Double]
  points : Array[@geom.HPoint]
  /// The edge it is, and whether it runs the edge's own way.
  item : @brep.OrientedEdge
}

///|
fn dome_refused(why : String) -> Failure {
  Invalid(why)
}

///|
fn h_position(h : @geom.HPoint) -> @values.Vec3 {
  @values.vec3(h.x / h.w, h.y / h.w, h.z / h.w)
}

///|
fn h_between(a : @geom.HPoint, b : @geom.HPoint, t : Double) -> @geom.HPoint {
  let s = 1.0 - t
  {
    x: s * a.x + t * b.x,
    y: s * a.y + t * b.y,
    z: s * a.z + t * b.z,
    w: s * a.w + t * b.w,
  }
}

///|
/// An edge of the outline as a piece over 0..1.
fn dome_piece(
  brep : @brep.Brep,
  item : @brep.OrientedEdge,
) -> DomePiece raise Failure {
  guard brep.edges.get(item.edge) is Some(edge) else {
    raise NotCovered("a dome on a damaged body")
  }
  let (a, b) = edge.interval
  let whole = (p : @values.Vec3) => {
    ({ x: p.x, y: p.y, z: p.z, w: 1.0, } : @geom.HPoint)
  }
  let (degree, knots, points) = match edge.parameters() {
    Line(..) =>
      (
        1,
        [a, a, b, b],
        [whole(curve_point(edge, a)), whole(curve_point(edge, b))],
      )
    Spline(knots~, points~) => dome_segment(knots, points.map(whole), a, b)
    RationalSpline(knots~, homogeneous~) =>
      dome_segment(knots, homogeneous, a, b)
    _ => raise NotCovered("a dome over an edge like this")
  }
  let width = b - a
  if !(width > 0.0) {
    raise NotCovered("a dome over an edge without length")
  }
  let knots = knots.map(k => if k == b { 1.0 } else { (k - a) / width })
  if item.forward {
    { degree, knots, points, item, }
  } else {
    {
      degree,
      knots: knots.rev().map(k => 1.0 - k),
      points: points.rev(),
      item,
    }
  }
}

///|
/// The part of a spline from `a` to `b`.
fn dome_segment(
  knots : Array[Double],
  points : Array[@geom.HPoint],
  a : Double,
  b : Double,
) -> (Int32, Array[Double], Array[@geom.HPoint]) raise Failure {
  let degree = knots.length() - points.length() - 1
  let refused = Failure::NotCovered("a dome over an edge like this")
  guard degree >= 1 && points.length() > degree && points.all(h => h.w > 0.0) else {
    raise refused
  }
  // An end that rounding put past the curve's own.
  let (first, last) = (knots[degree], knots[points.length()])
  let slack = 1.0e-12 * (last - first)
  let near = (t : Double) => {
    if (t - first).abs() <= slack {
      first
    } else if (t - last).abs() <= slack {
      last
    } else {
      t
    }
  }
  let (from, to) = (near(a), near(b))
  let (knots, points) = @nurbs.segment_data(degree, knots, points, from, to) catch {
    _ => raise refused
  }
  (
    degree,
    knots.map(k => if k == from { a } else if k == to { b } else { k }),
    points,
  )
}

///|
/// The piece with every inner knot as often as its degree: Bezier spans end to end.
fn DomePiece::spans(self : DomePiece) -> DomePiece raise Failure {
  let inner = self.knots.filter(k => k > 0.0 && k < 1.0)
  inner.dedup()
  if inner.is_empty() {
    return self
  }
  let (knots, points) = @nurbs.insert_to_multiplicity(
    self.degree,
    self.knots,
    self.points,
    inner,
    self.degree,
  ) catch {
    _ => raise NotCovered("a dome over an edge like this")
  }
  { ..self, knots, points, }
}

///|
/// The same curve one degree up at a time, until its degree is `degree`.
fn DomePiece::raised(
  self : DomePiece,
  degree : Int32,
) -> DomePiece raise Failure {
  if self.degree >= degree {
    return self
  }
  let mut piece = self.spans()
  while piece.degree < degree {
    let p = piece.degree
    let up = (p + 1).to_double()
    let points = [piece.points[0]]
    for start = 0; start + p < piece.points.length(); start = start + p {
      for i in 1..<=p {
        points.push(
          h_between(
            piece.points[start + i],
            piece.points[start + i - 1],
            i.to_double() / up,
          ),
        )
      }
      points.push(piece.points[start + p])
    }
    let knots = []
    for i, k in piece.knots {
      if i == 0 || k != piece.knots[i - 1] {
        knots.push(k)
      }
      knots.push(k)
    }
    piece = { ..piece, degree: p + 1, knots, points, }
  }
  piece
}

///|
fn DomePiece::start(self : DomePiece) -> @values.Vec3 {
  h_position(self.points[0])
}

///|
fn DomePiece::end(self : DomePiece) -> @values.Vec3 {
  h_position(self.points[self.points.length() - 1])
}

///|
/// The way it sets out and the way it arrives.
fn DomePiece::ways(self : DomePiece) -> (@values.Vec3?, @values.Vec3?) {
  let spots = self.points.map(h_position)
  let n = spots.length()
  (
    (spots[1] - spots[0]).normalized(),
    (spots[n - 1] - spots[n - 2]).normalized(),
  )
}

///|
/// Whether it goes round `centre` the way of `normal` all along (`true`), the other way, or
/// neither surely (`bezier_turn`).
fn DomePiece::turn(
  self : DomePiece,
  centre : @values.Vec3,
  normal : @values.Vec3,
) -> Bool? raise Failure {
  let whole = self.spans()
  let mut sign = None
  let p = whole.degree
  for start = 0; start + p < whole.points.length(); start = start + p {
    let span = whole.points[start:start + p + 1].to_owned()
    match (span_turn(span, centre, normal, 0), sign) {
      (Some(turn), None) => sign = Some(turn)
      (Some(turn), Some(before)) if turn == before => ()
      _ => return None
    }
  }
  sign
}

///|
/// The sign of `((B - C) x B') . n` on a Bezier piece, from the Bernstein coefficients of its
/// numerator, of degree `3p - 1` (`piece_turn`).
fn span_turn(
  pts : Array[@geom.HPoint],
  centre : @values.Vec3,
  normal : @values.Vec3,
  depth : Int32,
) -> Bool? {
  let p = pts.length() - 1
  if p < 1 || pts.any(h => !(h.w > 0.0)) {
    return None
  }
  let total = 3 * p - 1
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for k in 0..<=total {
    let mut sum = 0.0
    for i in 0..<=p {
      for j in 0..<p {
        if k < i + j || k - i - j > p {
          continue
        }
        let m = k - i - j
        let coeff = @nurbs.binomial(p, i) *
          @nurbs.binomial(p - 1, j) *
          @nurbs.binomial(p, m) /
          @nurbs.binomial(total, k)
        let (a, b, c, d) = (pts[i], pts[j], pts[j + 1], pts[m])
        let dw = c.w - b.w
        let rel = @values.vec3(
          a.x - centre.x * a.w,
          a.y - centre.y * a.w,
          a.z - centre.z * a.w,
        )
        let diff = @values.vec3(
          (c.x - b.x) * d.w - d.x * dw,
          (c.y - b.y) * d.w - d.y * dw,
          (c.z - b.z) * d.w - d.z * dw,
        )
        sum += coeff * rel.cross(diff).dot(normal)
      }
    }
    let value = p.to_double() * sum
    lo = fmin(lo, value)
    hi = fmax(hi, value)
  }
  if lo > 0.0 {
    return Some(true)
  }
  if hi < 0.0 {
    return Some(false)
  }
  if depth >= MAX_DOME_SPLITS {
    return None
  }
  let (left, right) = @geom.bezier_split(pts, 0.5)
  match
    (
      span_turn(left, centre, normal, depth + 1),
      span_turn(right, centre, normal, depth + 1),
    ) {
    (Some(a), Some(b)) if a == b => Some(a)
    _ => None
  }
}

///|
/// The quarter ellipse from the rim to the apex, as control points `(x, y, w)`: `x` scales the
/// outline about its middle, `y` is the height.
fn elliptical_meridian(height : Double) -> Array[(Double, Double, Double)] {
  [(1.0, 0.0, 1.0), (1.0, height, 0.7071067811865476), (0.0, height, 1.0)]
}

///|
/// The arc of the sphere through a circle of radius `radius` and the apex over its middle.
fn spherical_meridian(
  radius : Double,
  height : Double,
) -> Array[(Double, Double, Double)] {
  let big = (radius * radius + height * height) / (2.0 * height)
  let cy = height - big
  let (ax, ay) = (radius, -cy)
  let (bx, by) = (0.0, big)
  let cos_span = ((ax * bx + ay * by) / (big * big)).clamp(min=-1.0, max=1.0)
  let half = (0.5 * (1.0 + cos_span)).sqrt()
  let (mx, my) = (ax / big + bx / big, ay / big + by / big)
  let length = (mx * mx + my * my).sqrt()
  [
    (1.0, 0.0, 1.0),
    (big * mx / length / half / radius, cy + big * my / length / half, half),
    (0.0, height, 1.0),
  ]
}

///|
/// The point of the cap for a point of the outline and one of the meridian.
fn cap_control(
  h : @geom.HPoint,
  centre : @values.Vec3,
  normal : @values.Vec3,
  meridian : (Double, Double, Double),
) -> @geom.HPoint {
  let (x, y, mw) = meridian
  let w = h.w
  let lane = (h : Double, c : Double, n : Double) => {
    mw * (w * c + x * (h - w * c) + y * w * n)
  }
  {
    x: lane(h.x, centre.x, normal.x),
    y: lane(h.y, centre.y, normal.y),
    z: lane(h.z, centre.z, normal.z),
    w: mw * w,
  }
}

///|
/// The outline in runs that end where it turns a corner; one with corners starts at one
/// (`smooth_runs`).
fn smooth_runs(pieces : Array[DomePiece]) -> Array[Array[DomePiece]] {
  let n = pieces.length()
  let corner_after = Array::makei(n, i => {
    match (pieces[i].ways().1, pieces[(i + 1) % n].ways().0) {
      (Some(a), Some(b)) => a.dot(b) < SMOOTH_JOINT_COS
      _ => true
    }
  })
  let mut start = 0
  for i, corner in corner_after {
    if corner {
      start = (i + 1) % n
    }
  }
  let runs = []
  let mut run = []
  for k in 0..<n {
    let i = (start + k) % n
    run.push(pieces[i])
    if corner_after[i] {
      runs.push(run)
      run = []
    }
  }
  if !run.is_empty() {
    runs.push(run)
  }
  // Not in the sources ported here, the app does so: a face doesn't meet itself along a kink, so
  // of an outline with one corner the last piece has a face of its own.
  if runs is [one] && corner_after.contains(true) && one.length() > 1 {
    return [
      one[:one.length() - 1].to_owned(),
      one[one.length() - 1:].to_owned(),
    ]
  }
  runs
}

///|
/// The radius of the outline where it is one whole circle about its middle (`circle_about`).
fn dome_circle(
  brep : @brep.Brep,
  items : Array[@brep.OrientedEdge],
  centre : @values.Vec3,
) -> Double? {
  guard items is [item] && brep.edges.get(item.edge) is Some(edge) else {
    return None
  }
  let (origin, rx, ry) = match edge.curve {
    Circle(frame~, radius~) => (frame.origin, radius, radius)
    Ellipse(frame~, radii~) => (frame.origin, radii.0, radii.1)
    _ => return None
  }
  if (ry - rx).abs() <= rx * DOME_RADIUS_SLACK &&
    (origin - centre).len() <= rx * DOME_RADIUS_SLACK {
    Some(rx)
  } else {
    None
  }
}

///|
/// The body with a dome of `height` in place of its flat face `face`, which looks along `normal`.
fn domed(
  brep : @brep.Brep,
  face : Int32,
  normal : @values.Vec3,
  height : Double,
  spherical : Bool,
) -> @faces.Edited raise Failure {
  guard brep.faces.get(face) is Some(old) else {
    raise NotCovered("a dome on a damaged body")
  }
  if old.loops.length() != 1 {
    raise dome_refused("the face has holes, and a dome takes one outline")
  }
  guard old.loops is [Edges(edges=items)] && !items.is_empty() else {
    raise dome_refused(
      "the face's outline does not close, or an edge has no curve the kernel can read",
    )
  }
  for item in items {
    guard brep.edges.get(item.edge) is Some(edge) &&
      used_faces(edge) is [a, b] &&
      a != b else {
      raise NotCovered("a dome on a sheet, or on a face with a slit")
    }
  }
  let centre = flat_middle(brep, [face])
  let pieces = items.map(item => dome_piece(brep, item))
  let n = pieces.length()
  let mut near = brep.tolerance
  for item in items {
    near = fmax(near, brep.edges[item.edge].tolerance)
  }
  for i, piece in pieces {
    if (piece.end() - pieces[(i + 1) % n].start()).len() > 10.0 * near {
      raise dome_refused(
        "the face's outline does not close, or an edge has no curve the kernel can read",
      )
    }
  }
  let turns = pieces.map(p => p.turn(centre, normal))
  if turns[0] is None || turns.any(t => t != turns[0]) {
    raise dome_refused(
      "the face's outline is not star-shaped about its centre, so the dome would fold over",
    )
  }
  let meridian = if !spherical {
    elliptical_meridian(height)
  } else {
    match dome_circle(brep, items, centre) {
      Some(radius) => spherical_meridian(radius, height)
      None => raise dome_refused("a spherical dome needs a circular face")
    }
  }
  let runs = smooth_runs(pieces)
  let count = runs.length()
  let faces = brep.faces.copy()
  let edges = brep.edges.map(e => {
    ..e,
    uses: e.uses.filter(u => u.face != face),
  })
  let vertices = brep.vertices.copy()
  let apex = vertices.length()
  vertices.push({ point: centre + normal.scale(height), tolerance: near, })
  // The face of each run, and the edge up from where each run starts.
  let number = Array::makei(count, r => {
    if r == 0 {
      face
    } else {
      faces.length() + r - 1
    }
  })
  let up = Array::makei(count, r => edges.length() + r)
  let knots = [0.0, 0.0, 0.0, 1.0, 1.0, 1.0]
  let flat_line = (
    a : (Double, Double),
    b : (Double, Double),
    from : Double,
    to : Double,
  ) => {
    @brep.Curve2::Spline(knots=[from, from, to, to], points=[
      @values.vec2(a.0, a.1),
      @values.vec2(b.0, b.1),
    ])
  }
  for run in runs {
    let first = run[0]
    let item = first.item
    let ends = brep.edges[item.edge].vertices
    let rim : @geom.HPoint = {
      x: first.start().x,
      y: first.start().y,
      z: first.start().z,
      w: 1.0,
    }
    edges.push({
      curve: RationalSpline(
        knots~,
        homogeneous=meridian.map(m => cap_control(rim, centre, normal, m)),
      ),
      nurbs: None,
      interval: (0.0, 1.0),
      vertices: (if item.forward { ends.0 } else { ends.1 }, apex),
      tolerance: near,
      uses: [],
    })
  }
  for r, run in runs {
    let mut degree = 0
    for piece in run {
      if piece.degree > degree {
        degree = piece.degree
      }
    }
    let u_knots = []
    let points : Array[@geom.HPoint] = []
    let uses : Array[@brep.OrientedEdge] = []
    let count_here = run.length()
    for i, piece in run {
      let part = piece.raised(degree)
      let at = i.to_double()
      let last = part.knots.length() - (if i + 1 == count_here { 0 } else { 1 })
      for k in (if i == 0 { 0 } else { degree + 1 })..<last {
        u_knots.push(part.knots[k] + at)
      }
      // A piece starts with the weight the one before ended with.
      let by = if points.is_empty() {
        1.0
      } else {
        points[points.length() - 1].w / part.points[0].w
      }
      for k in (if i == 0 { 0 } else { 1 })..<part.points.length() {
        let h = part.points[k]
        points.push({ x: h.x * by, y: h.y * by, z: h.z * by, w: h.w * by, })
      }
      let (a, b) = brep.edges[piece.item.edge].interval
      let (from, to) = if piece.item.forward {
        (at, at + 1.0)
      } else {
        (at + 1.0, at)
      }
      uses.push({
        ..piece.item,
        pcurve: flat_line((from, 0.0), (to, 0.0), a, b),
      })
    }
    let top = count_here.to_double()
    uses.push({
      edge: up[(r + 1) % count],
      forward: true,
      pcurve: flat_line((top, 0.0), (top, 1.0), 0.0, 1.0),
    })
    uses.push({
      edge: up[r],
      forward: false,
      pcurve: flat_line((0.0, 0.0), (0.0, 1.0), 0.0, 1.0),
    })
    for position, u in uses {
      edges[u.edge].uses.push({
        face: number[r],
        loop_: 0,
        position,
        upper: !u.forward,
      })
    }
    let cap : @brep.Face = {
      surface: RationalSpline(
        u_knots~,
        v_knots=knots,
        homogeneous=points.map(h => {
          meridian.map(m => cap_control(h, centre, normal, m))
        }),
      ),
      nurbs: None,
      domain: ((0.0, top), (0.0, 1.0)),
      loops: [Edges(edges=uses)],
    }
    if r == 0 {
      faces[face] = cap
    } else {
      faces.push(cap)
    }
  }
  let shells = brep.shells.map(shell => {
    match shell {
      Faces(faces=sides, wires~) => {
        let out = []
        for side in sides {
          out.push(side)
          if side.face == face {
            for r in 1..<count {
              out.push({ ..side, face: number[r], })
            }
          }
        }
        @brep.Shell::Faces(faces=out, wires~)
      }
      other => other
    }
  })
  let regions = []
  for i, region in brep.regions {
    if i > 0 && !region.void_ {
      regions.push(i)
    }
  }
  let lump = @boolean.part({ ..brep, shells, faces, edges, vertices, }, regions) catch {
    e => raise NotCovered("a dome on this body (\{e.message()})")
  }
  let from = []
  let added = []
  for i, old in lump.faces {
    if number.contains(old) {
      added.push(i)
      from.push([])
    } else {
      from.push([old])
    }
  }
  { body: lump.brep, faces: from, added, }
}

///|
fn Run::dome_step(self : Run, f : Feature) -> Unit raise Failure {
  let height = self.length_of(f, "height")
  let p = vector_in(f.fields, "face")
  let owner = self.body_under(f, [p])
  let name = self.bodies[owner].name
  let finder = FaceFinder::new(self, f)
  let face = finder.face_under(owner, "Dome", p) catch {
    Invalid(_) => raise Invalid("the dome's face is not on the body")
    e => raise e
  }
  let spherical = match f.text("shape", "elliptical") {
    "elliptical" => false
    "spherical" => true
    _ => raise NotCovered("a dome of this shape")
  }
  if is_on(f.fields, "reverse") {
    raise dome_refused("a dome cut into the body is not supported yet")
  }
  if height.is_nan() || height.is_inf() {
    raise dome_refused("the height is not a finite number")
  }
  if height <= 0.0 {
    raise dome_refused("the height must be positive")
  }
  let edit : FaceEdit = {
    owner: Some(name),
    points: () => [p],
    again: (brep, faces, _, _) => {
      guard faces is [face] else { raise Failure::NotCovered("a dome again") }
      guard brep.faces.get(face) is Some(flat) &&
        flat_side(flat.surface) is Some((_, normal)) else {
        raise dome_refused("the face is not planar")
      }
      let out = domed(
        brep,
        face,
        way_out(brep, face, normal),
        height,
        spherical,
      )
      out.body.validate_built() catch {
        e => raise Failure::NotCovered("this dome (\{e.to_string()})")
      }
      out
    },
    key: "dome|\{vec_key(p)}|\{bits(height)}|\{spherical}",
  }
  self.edit_faces(f, { body: owner, faces: [face], at: [p], which: [0], }, edit)
}
