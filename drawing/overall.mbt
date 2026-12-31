// Ported from `overall_kind`, `overall_to_rounds`, `overall_to_corners` and `overall_round` of
// crates/doc/src/drawing/dimension.rs and crates/feature-drawing/src/arc_span.rs: a body's whole
// width or height on a view, as a dimension between what bounds it there.

///|
/// How nearly the normal of a flat face runs along a direction, by the length of their cross product.
const SQUARE_TO : Double = 1.0e-9

///|
/// How far from square, by the cosine, still counts as square.
const SQUARE_ON : Double = 1.0e-6

///|
/// The value, or none where the drawing couldn't have such a dimension. What this port can't tell
/// stays an error.
fn[T] if_valid(make : () -> T raise DrawingError) -> T? raise DrawingError {
  Some(make()) catch {
    Invalid(_) => None
    e => raise e
  }
}

///|
/// The drawing with the whole width of body `body` on `view`, or its whole height, rounded corners
/// included, and the new dimension's id: between the flat faces or the tangents that bound it, the
/// diameter of the one round that does, or its two outermost corners. Refused where nothing of the
/// kind bounds it. `path` leads to a body in a part, by the ids of its occurrences.
pub fn Drawing::add_overall(
  self : Drawing,
  view : UInt64,
  body : String,
  height~ : Bool,
  path~ : Array[UInt64] = [],
  how : NewDimension,
  bodies : Bodies,
  ids : IdSource,
  lettering? : Lettering,
) -> (Drawing, UInt64) raise DrawingError {
  let resolved = self.resolve(view)
  let kind = self
    .source_bodies(resolved, () => Ok(bodies))
    .overall_kind(body, path, resolved.basis, height)
  self.add_measures(view, kind, how, bodies, ids, lettering?, overall=true)
}

///|
fn Bodies::overall_kind(
  self : Bodies,
  body : String,
  path : Array[UInt64],
  basis : Plane,
  height : Bool,
) -> Measures raise DrawingError {
  if self.unfolded {
    raise Invalid(NO_MODEL_EDGES)
  }
  guard self.parts.iter().find_first(p => p.name == body && p.path == path)
    is Some(part) else {
    if self.parts.iter().any(p => p.name == body) {
      raise Invalid("body `\{body}` isn't placed there in the design")
    }
    let names = self.parts
      .filter(p => p.own.shape.brep is Some(_))
      .map(p => "`\{p.name}`")
    names.dedup()
    let more = names.length() - 8
    let there = if names.is_empty() {
      "the design has no exact body"
    } else {
      "the bodies are \{names.iter().take(8).to_array().join(", ")}" +
      (if more > 0 { " and \{more} more" } else { "" })
    }
    raise Invalid("no body `\{body}`: \{there}")
  }
  let on = self.on_all_faces(part)
  let along = if height { basis.y } else { basis.x }
  let way = if height { "height" } else { "width" }
  let (from, to) = self.reach_of(on, along)
  let whole : Whole = {
    on,
    along,
    height,
    basis,
    extent: to - from,
    square: on.square_to(along),
  }
  let refusal = try whole.between_flats(body, way) catch {
    Invalid(why) => why
    e => raise e
  } noraise {
    (low, high) => return Faces(whole.face(low), whole.face(high), Aligned)
  }
  if self.overall_to_rounds(whole) is Some(kind) {
    return kind
  }
  if self.overall_round(whole) is Some(kind) {
    return kind
  }
  if self.overall_to_corners(whole) is Some(kind) {
    return kind
  }
  raise Invalid(refusal)
}

///|
/// All the faces of a body, to be measured on.
fn Bodies::on_all_faces(
  self : Bodies,
  part : Part,
) -> OnFaces raise DrawingError {
  guard part.own.shape.brep is Some(brep) else {
    raise Invalid(
      "body `\{part.name}` is a mesh body, which has no exact faces to measure",
    )
  }
  {
    part,
    brep,
    caster: self.caster(part, brep),
    faces: Array::makei(brep.faces.length(), i => i),
    tol: surface_tolerance(self.named(part).size()),
    named: self.named(part),
    known: Map([]),
  }
}

///|
/// A body whose whole size along one way is looked for.
priv struct Whole {
  on : OnFaces
  along : Vec3
  height : Bool
  basis : Plane
  /// How far it reaches along the way.
  extent : Double
  /// Its flat faces square to the way, and where along it each lies.
  square : Array[(Int32, Double)]
}

///|
fn Whole::face(self : Whole, i : Int32) -> ModelEdge {
  let part = self.on.part
  {
    body: part.name,
    feature: part.feature,
    name: part.own.shape.faces[i].name,
    path: part.path,
  }
}

///|
fn Whole::way(self : Whole) -> Way {
  if self.height {
    Vertical
  } else {
    Horizontal
  }
}

///|
fn Whole::fits(self : Whole, value : Double) -> Bool {
  (value - self.extent).abs() <= self.on.tol * 10.0
}

///|
fn OnFaces::square_to(self : OnFaces, along : Vec3) -> Array[(Int32, Double)] {
  let out = []
  for i in 0..<self.brep.faces.length() {
    guard level_of(self.brep, i) is Some((origin, normal)) &&
      self.part.place.vector(normal).normalized() is Some(normal) else {
      continue
    }
    if normal.cross(along).len() <= SQUARE_TO {
      out.push((i, self.part.place.point(origin).dot(along)))
    }
  }
  out
}

///|
/// The first of the least and the last of the greatest.
fn outermost(
  flats : Array[(Int32, Double)],
) -> ((Int32, Double), (Int32, Double))? {
  guard flats is [first, .. rest] else { return None }
  let mut low = first
  let mut high = first
  for one in rest {
    if one.1 < low.1 {
      low = one
    }
    if one.1 >= high.1 {
      high = one
    }
  }
  Some((low, high))
}

///|
/// The two flat faces that bound the body.
fn Whole::between_flats(
  self : Whole,
  body : String,
  way : String,
) -> (Int32, Int32) raise DrawingError {
  let extent = fixed(self.extent, 3)
  guard outermost(self.square) is Some((low, high)) else {
    raise Invalid(
      "body `\{body}` has no flat face square to the view's \{way}, and no supported round bounds its overall \{way} (\{extent} mm): dimension what bounds it there (silhouettes)",
    )
  }
  require(
    self.square.length() > 1,
    "body `\{body}` has only one flat face square to the view's \{way}, and no supported round bounds its overall \{way} (\{extent} mm) on the other side: dimension what bounds it there (silhouettes)",
  )
  let gap = high.1 - low.1
  require(
    gap > self.on.tol,
    "body `\{body}`'s flat faces square to the view's \{way} lie on one side only, and no supported round bounds its overall \{way} (\{extent} mm) on the other: dimension what bounds it there (silhouettes)",
  )
  require(
    self.fits(gap),
    "body `\{body}` reaches \{fixed((self.extent - gap).abs(), 3)} mm past its two flat faces along the view's \{way}: dimension what bounds it there (silhouettes), or turn the view square to the part",
  )
  (low.0, high.0)
}

///|
/// How far the body reaches along the unit `along`, back and ahead, from the design's origin.
fn Bodies::reach_of(
  self : Bodies,
  on : OnFaces,
  along : Vec3,
) -> (Double, Double) raise DrawingError {
  let mut low = @double.infinity
  let mut high = -@double.infinity
  let take = (p : Vec3) => {
    let at = on.part.place.point(p).dot(along)
    low = fmin(low, at)
    high = fmax(high, at)
  }
  for vertex in on.brep.vertices {
    take(vertex.point)
  }
  let named = self.named(on.part)
  if on.ends(named, along) is Some((a, b)) {
    low = fmin(low, a.dot(along))
    high = fmax(high, b.dot(along))
  }
  let back = on.part.vector_back(along)
  let later = []
  for i, face in on.brep.faces {
    let one = { ..on, faces: [i], }
    if ball_of(face) is Some((center, radius)) {
      for p in [center + back.scale(radius), center - back.scale(radius)] {
        if one.holds(p, on.tol) {
          take(p)
        }
      }
      continue
    }
    if ring_of(face) is Some(ring) {
      let across = back - ring.axis.scale(back.dot(ring.axis))
      let middles = match across.normalized() {
        Some(u) if across.len() > SQUARE_ON =>
          [ring.center + u.scale(ring.major), ring.center - u.scale(ring.major)]
        _ => ring.around(64)
      }
      for middle in middles {
        for
          p in [
            middle + back.scale(ring.minor),
            middle - back.scale(ring.minor),
          ] {
          if one.holds(p, on.tol) {
            take(p)
          }
        }
      }
      continue
    }
    if !is_plain(face) {
      later.push(i)
    }
  }
  // Last, as most of what these reach is known by then.
  for i in later {
    let one = { ..on, faces: [i], }
    guard patches_of(on.brep.faces[i]) is Some(patches) else {
      raise NotYet(FREE_REACH)
    }
    let rim = one.rim().map(e => named.points(e, RIM_STEPS))
    let (from, to) = one.free_reach(
      patches,
      rim,
      p => on.part.place.point(p).dot(along),
      (low, high),
    )
    low = from
    high = to
  }
  (low, high)
}

///|
/// Points of the middle circle of the tube.
fn Ring::around(self : Ring, count : Int32) -> Array[Vec3] {
  let aside = if self.axis.x.abs() < 0.9 {
    vec3(1.0, 0.0, 0.0)
  } else {
    vec3(0.0, 1.0, 0.0)
  }
  let u = self.axis.cross(aside).normalized().unwrap_or(aside)
  let v = self.axis.cross(u)
  Array::makei(count, i => {
    let turn = TAU * i.to_double() / count.to_double()
    self.center +
    u.scale(self.major * @det.cos(turn)) +
    v.scale(self.major * @det.sin(turn))
  })
}

///|
/// The outside of a round on a body: a cylinder, a ball or a torus, with every face on it.
priv enum RoundSide {
  Rod(Barrel)
  Globe(Vec3, Double)
  Tyre(Ring)
}

///|
/// The outside rounds of the body, the tori last: a rounded rim meets the cylinder below it at that
/// cylinder's tangent, and the cylinder keeps it.
fn Bodies::rounds_of(
  self : Bodies,
  whole : Whole,
) -> Array[(OnFaces, RoundSide)] raise DrawingError {
  let on = whole.on
  let named = self.named(on.part)
  let ways = face_ways(on.brep)
  let out : Array[(OnFaces, RoundSide)] = []
  let rings : Array[(OnFaces, RoundSide)] = []
  let add = (
    into : Array[(OnFaces, RoundSide)],
    i : Int32,
    side : RoundSide,
    same : (RoundSide) -> Bool,
  ) => {
    match into.iter().find_first(r => same(r.1)) {
      Some((known, _)) => known.faces.push(i)
      None => into.push(({ ..on, faces: [i], }, side))
    }
  }
  for i, face in on.brep.faces {
    let one = { ..on, faces: [i], }
    if barrel_of(face) is Some(own) {
      if ways[i] == Some(true) {
        add(out, i, Rod(own), r => r is Rod(other) && other.same(own, on.tol))
      }
    } else if ball_of(face) is Some((center, radius)) {
      if one.face_out(named, _ => center) {
        add(out, i, Globe(center, radius), r => {
          r is Globe(c, r) && same_ball((c, r), (center, radius), on.tol)
        })
      }
    } else if ring_of(face) is Some(ring) &&
      one.face_out(named, p => ring.middle(p)) {
      add(rings, i, Tyre(ring), r => {
        r is Tyre(other) && other.same(ring, on.tol)
      })
    }
  }
  [..out, ..rings]
}

///|
/// Between two faces of which one at least bounds the body at a tangent. None where one round
/// bounds it on both sides, unless that is a torus, which has no size of its own.
fn Bodies::overall_to_rounds(
  self : Bodies,
  whole : Whole,
) -> Measures? raise DrawingError {
  let (on, along) = (whole.on, whole.along)
  let named = self.named(on.part)
  let flats = outermost(whole.square)
  let mut low : (Int32, Double, Int32?)? = flats.map(f => (f.0.0, f.0.1, None))
  let mut high : (Int32, Double, Int32?)? = flats.map(f => (f.1.0, f.1.1, None))
  let rounds = self.rounds_of(whole)
  let offer = (
    i : Int32,
    face : Int32,
    from : () -> Double? raise DrawingError,
    to : () -> Double? raise DrawingError,
  ) => {
    if from() is Some(at) &&
      !(low is Some((_, known, _)) && at >= known - on.tol) {
      low = Some((face, at, Some(i)))
    }
    if to() is Some(at) &&
      !(high is Some((_, known, _)) && at <= known + on.tol) {
      high = Some((face, at, Some(i)))
    }
  }
  for i, round in rounds {
    let (own, side) = round
    let face = own.faces[0]
    match side {
      Rod(barrel) => {
        guard on.part.place.vector(barrel.axis).normalized() is Some(axis) &&
          axis.dot(along).abs() <= SQUARE_TO else {
          continue
        }
        let placed = {
          ..barrel,
          origin: on.part.place.point(barrel.origin),
          axis,
        }
        let centre = placed.origin.dot(along)
        let at = (way : Vec3, at : Double) => {
          if own.sees(named, placed, way) {
            Some(at)
          } else {
            None
          }
        }
        offer(i, face, () => at(-along, centre - barrel.radius), () => {
          at(along, centre + barrel.radius)
        })
      }
      Globe(center, radius) => {
        let at = (way : Vec3) => {
          own.ball_tangent(center, radius, way).map(p => p.dot(along))
        }
        offer(i, face, () => at(-along), () => at(along))
      }
      Tyre(ring) => {
        // Only along a way square to its axis.
        let at = (way : Vec3) => {
          match if_valid(() => own.ring_tangent(ring, way)) {
            Some(Some(p)) => Some(p.dot(along))
            _ => None
          }
        }
        offer(i, face, () => at(-along), () => at(along))
      }
    }
  }
  guard (low, high) is (Some((low, _, low_round)), Some((high, _, high_round))) else {
    return None
  }
  let sized = match low_round {
    Some(i) => !(rounds[i].1 is Tyre(_))
    None => true
  }
  if low_round == high_round && sized {
    return None
  }
  let kind = Faces(whole.face(low), whole.face(high), whole.way())
  // Read as the dimension will be.
  let found = if_valid(() => {
    self.between_faces(
      whole.face(low),
      whole.face(high),
      whole.way(),
      whole.basis,
    ).0
  })
  if found is Some(value) && whole.fits(value) {
    Some(kind)
  } else {
    None
  }
}

///|
/// The diameter of a cylinder seen from its side whose outlines are the body's ends, or of a circle
/// seen face-on whose arcs reach both.
fn Bodies::overall_round(
  self : Bodies,
  whole : Whole,
) -> Measures? raise DrawingError {
  let on = whole.on
  let sight = whole.basis.x.cross(whole.basis.y)
  for i, face in on.brep.faces {
    guard barrel_of(face) is Some(barrel) &&
      whole.fits(2.0 * barrel.radius) &&
      on.part.place.vector(barrel.axis).normalized() is Some(axis) &&
      axis.dot(whole.along).abs() <= SQUARE_ON &&
      axis.dot(sight).abs() <= SAME_WAY else {
      continue
    }
    let own = whole.face(i)
    if if_valid(() => self.barrel_width(own, whole.basis)) is Some(_) {
      return Some(Cylinder(own))
    }
  }
  let named = self.named(on.part)
  let circles : Array[(Int32, RimArc)] = []
  for e in 0..<named.count() {
    if named.is_circle(e) &&
      named.round(e) is Some(arc) &&
      whole.fits(2.0 * arc.radius) &&
      on.part.place.vector(arc.axis).normalized() is Some(axis) &&
      axis.dot(sight).abs() > SAME_WAY {
      let { center, axis, radius, start, angle, .. } = arc
      circles.push((e, { center, axis, radius, start, angle, }))
    }
  }
  let way = on.part.vector_back(whole.along)
  // Another circle of the same size does as well where the edges of one can't be told apart.
  let mut unsure : DrawingError? = None
  for circle in circles {
    let (e, _) = circle
    if !arcs_span_across(circles.map(c => c.1), circle.1, way, on.tol) {
      continue
    }
    let edge = { ..whole.face(0), name: named.name(e), }
    let arc = if_valid(() => self.whole_arc(edge, whole.basis)) catch {
      e => {
        unsure = Some(e)
        None
      }
    }
    if arc is Some(_) {
      return Some(Radial(edge, diameter=true))
    }
  }
  if unsure is Some(e) {
    raise e
  }
  None
}

///|
/// An arc from `start`, `angle` round its axis.
priv struct RimArc {
  center : Vec3
  axis : Vec3
  radius : Double
  start : Vec3
  angle : Double
}

///|
/// Whether the arcs on one circle with `of` reach both of its points farthest along `way`.
fn arcs_span_across(
  arcs : Array[RimArc],
  of : RimArc,
  way : Vec3,
  tol : Double,
) -> Bool {
  guard of.axis.normalized() is Some(axis) &&
    (way - axis.scale(way.dot(axis))).normalized() is Some(way) else {
    return false
  }
  [way, -way].all(way => {
    let farthest = of.center + way.scale(of.radius)
    arcs.any(a => {
      a.center.dist(of.center) <= tol &&
      (a.radius - of.radius).abs() <= tol &&
      arc_spans(a, farthest)
    })
  })
}

///|
/// Whether a point on an arc's circle is on the arc; its start is.
fn arc_spans(arc : RimArc, p : Vec3) -> Bool {
  if arc.angle >= TAU - 1.0e-9 {
    return true
  }
  let (from, to) = (arc.start - arc.center, p - arc.center)
  if to.dist(from) <= 1.0e-9 * fmax(arc.radius, 1.0) {
    return true
  }
  guard arc.axis.normalized() is Some(axis) else { return false }
  rem_euclid(@det.atan2(axis.dot(from.cross(to)), from.dot(to)), TAU) <=
  arc.angle + 1.0e-9
}

///|
/// Between two corners that are the body's ends, of several those nearest one depth.
fn Bodies::overall_to_corners(
  self : Bodies,
  whole : Whole,
) -> Measures? raise DrawingError {
  let on = whole.on
  let part = on.part
  let at = (p : Vec3) => part.place.point(p).dot(whole.along)
  let mut low = @double.infinity
  let mut high = -@double.infinity
  for vertex in on.brep.vertices {
    low = fmin(low, at(vertex.point))
    high = fmax(high, at(vertex.point))
  }
  if !whole.fits(high - low) {
    return None
  }
  let named = self.named(part)
  let corners = corners_of(named)
  let sight = whole.basis.x.cross(whole.basis.y)
  let ends = (level : Double) => {
    let out : Array[(ModelPoint, Vec3, Double)] = []
    for corner in corners {
      let (p, edges) = corner
      if (at(p) - level).abs() <= on.tol &&
        part.corner_of(named, edges) is Some(point) {
        let placed = part.place.point(p)
        out.push((point, placed, placed.dot(sight)))
      }
    }
    out
  }
  let highs = ends(high)
  let pairs = []
  for a in ends(low) {
    for b in highs {
      pairs.push(((a.2 - b.2).abs(), pairs.length(), a.0, b.0))
    }
  }
  pairs.sort_by((p, q) => {
    match p.0.compare(q.0) {
      0 => p.1.compare(q.1)
      order => order
    }
  })
  // The next pair does as well where a corner can't be told from others of like names.
  let mut unsure : DrawingError? = None
  for pair in pairs {
    let (_, _, a, b) = pair
    // Read where the dimension will find them.
    let found = if_valid(() => (self.point(b) - self.point(a)).dot(whole.along)) catch {
      e => {
        unsure = Some(e)
        continue
      }
    }
    return if found is Some(value) && whole.fits(value.abs()) {
      Some(Linear(a, b, whole.way(), as_model=false))
    } else {
      None
    }
  }
  if unsure is Some(e) {
    raise e
  }
  None
}
