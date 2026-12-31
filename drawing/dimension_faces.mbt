// Ported from `Lookup::on_surface`, `cylinder`, `silhouettes` and `faces` in
// crates/doc/src/drawing/dimension.rs, `silhouette_side`, `between_silhouettes` and
// `between_faces` of measure.rs, and crates/feature-drawing/src/round_reach.rs: dimensions between
// the outlines of round faces and between flat ones.

///|
/// Which of a cylinder's two outlines on a view: the one nearer to the other cylinder's axis, or
/// the one farther from it.
priv struct Outline {
  face : ModelEdge
  far : Bool
}

///|
/// A cylinder as the design has it, its axis a unit vector.
priv struct Barrel {
  origin : Vec3
  axis : Vec3
  radius : Double
}

///|
/// The faces of a body on the surface that a named face lies on.
priv struct OnFaces {
  part : Part
  brep : @brep.Brep
  caster : @boolean.Caster
  faces : Array[Int32]
  tol : Double
  named : @build.NamedEdges
  /// Whether the caster knows a face, for those that were asked after.
  known : Map[Int32, Bool]
}

///|
priv enum Bound {
  /// A point on it and its normal.
  Level(OnFaces, Vec3, Vec3)
  Barrel(OnFaces, Barrel)
  /// Its centre and its radius, in the body's own frame.
  Ball(OnFaces, Vec3, Double)
  Ring(OnFaces, Ring)
}

///|
fn kernel_said(e : @boolean.BooleanError) -> DrawingError {
  NotYet("telling where a face's outline runs (\{e.message()})")
}

///|
/// The faces `face` names, all of them when it is in pieces.
fn Bodies::faces_of(
  self : Bodies,
  face : ModelEdge,
) -> (Part, @brep.Brep, Array[Int32]) raise DrawingError {
  let part = self.part(face.body, face.feature, face.path)
  let named = self.named(part)
  guard part.own.shape.brep is Some(brep) else {
    raise NotYet("dimensions of a body without exact faces")
  }
  let key = "\{part.name}\n\{face.name}"
  if self.chosen.get(key) is Some(i) {
    return (part, brep, [i])
  }
  if self.until_21 && named.number_until_21(face.name) {
    self.doubtful[key] = Array::makei(brep.faces.length(), i => i)
    return (part, brep, [0])
  }
  match named.find_face(face.name) {
    One(i, ..) => {
      let alike = named.faces_alike(face.name)
      if alike.length() > 1 {
        self.doubtful[key] = alike
      }
      (part, brep, [i])
    }
    Pieces(pieces) => (part, brep, pieces)
    Gone => raise Invalid("face `\{face.name}` no longer exists")
    Unsure =>
      raise NotYet(
        "finding the face `\{face.name}`, which has another name now,",
      )
  }
}

///|
/// What tells whether a point is on a face of the body.
fn Bodies::caster(
  self : Bodies,
  part : Part,
  brep : @brep.Brep,
) -> @boolean.Caster raise DrawingError {
  if self.casters.get(part.name) is Some(caster) {
    return caster
  }
  let caster = @boolean.Caster::new(brep) catch { e => raise kernel_said(e) }
  self.casters[part.name] = caster
  caster
}

///|
/// The cylinder a face lies on, in its body's own frame.
fn barrel_of(face : @brep.Face) -> Barrel? {
  guard face.surface is Cylinder(frame~, radius~) &&
    frame_axis(frame) is Some((origin, axis)) else {
    return None
  }
  Some({ origin, axis, radius, })
}

///|
fn Barrel::same(self : Barrel, other : Barrel, tol : Double) -> Bool {
  let off = other.origin - self.origin
  self.axis.dot(other.axis).abs() > SAME_WAY &&
  (off - self.axis.scale(off.dot(self.axis))).len() < tol &&
  (self.radius - other.radius).abs() < tol
}

///|
/// How near two surfaces of a body must be to be one.
fn surface_tolerance(size : Double) -> Double {
  fmax(size * 1.0e-7, 1.0e-9) * 10.0
}

///|
/// The point and the outward normal of a flat face, in its body's own frame.
fn level_of(brep : @brep.Brep, i : Int32) -> (Vec3, Vec3)? {
  let (origin, normal) = match brep.faces[i].surface {
    Plane(origin~, u_axis~, v_axis~) => (origin, u_axis.cross(v_axis))
    PlaneThrough(origin~, u_point~, v_point~) =>
      (origin, (u_point - origin).cross(v_point - origin))
    _ => return None
  }
  guard normal.normalized() is Some(normal) &&
    face_ways(brep)[i] is Some(forward) else {
    return None
  }
  Some((origin, if forward { normal } else { -normal }))
}

///|
/// Whether a face's surface is held in a form whose kind is known.
fn is_plain(face : @brep.Face) -> Bool {
  face.surface
  is (Plane(..)
  | PlaneThrough(..)
  | Cylinder(..)
  | Cone(..)
  | Sphere(..)
  | BallPatch(..)
  | Torus(..))
}

///|
/// The cylinder `face` lies on where the design has it, with every face of the body on it.
fn Bodies::on_barrel(
  self : Bodies,
  face : ModelEdge,
) -> (OnFaces, Barrel) raise DrawingError {
  let (part, brep, found) = self.faces_of(face)
  let tol = surface_tolerance(self.named(part).size())
  let barrels = brep.faces.map(barrel_of)
  guard barrels[found[0]] is Some(first) else {
    if !is_plain(brep.faces[found[0]]) {
      raise NotYet("a dimension on a face that is held as a spline")
    }
    raise Invalid("face `\{face.name}` isn't a cylinder")
  }
  let on = (i : Int32) => barrels[i] is Some(b) && first.same(b, tol)
  if !found.all(on) {
    raise Invalid("face `\{face.name}` is in several pieces now")
  }
  let faces = Array::makei(barrels.length(), i => i).filter(on)
  let caster = self.caster(part, brep)
  guard part.place.vector(first.axis).normalized() is Some(axis) else {
    raise Invalid("its occurrence flattens it")
  }
  (
    { part, brep, caster, faces, tol, named: self.named(part), known: Map([]), },
    { origin: part.place.point(first.origin), axis, radius: first.radius, },
  )
}

///|
/// The edges of the faces, each once.
fn OnFaces::edges(self : OnFaces) -> Array[Int32] {
  let seen = Set([])
  for f in self.faces {
    for use_ in edge_uses(self.brep.faces[f]) {
      seen.insert(use_.0)
    }
  }
  seen.to_array()
}

///|
/// How finely a curve that is no line or circle is looked at.
const FINE : Int32 = 256

///|
/// Points along an edge where the design has it, close enough for straight steps between them.
fn OnFaces::along_edge(
  self : OnFaces,
  named : @build.NamedEdges,
  e : Int32,
) -> Array[Vec3] {
  named.points(e, FINE).map(p => self.part.place.point(p))
}

///|
/// Whether the outline of `barrel` on the side `way` of its axis lies on the faces, for some of
/// its length (`cylinder_generator_meets_faces`).
fn OnFaces::sees(
  self : OnFaces,
  named : @build.NamedEdges,
  barrel : Barrel,
  way : Vec3,
) -> Bool raise DrawingError {
  let through = barrel.origin + way.scale(barrel.radius)
  let normal = barrel.axis.cross(way)
  let near = fmax(self.tol, 1.0e-6 * (1.0 + barrel.radius))
  let cuts = []
  let cut = (p : Vec3) => {
    // The plane meets the cylinder on its other side too.
    if (p - barrel.origin).dot(way) > 0.0 {
      cuts.push((p - through).dot(barrel.axis))
    }
  }
  for e in self.edges() {
    let points = self.along_edge(named, e)
    let height = (p : Vec3) => (p - through).dot(normal)
    for k in 0..<points.length() {
      let p = points[k]
      if height(p).abs() <= near {
        cut(p)
      }
      if k > 0 {
        let q = points[k - 1]
        let (a, b) = (height(q), height(p))
        if a * b < 0.0 {
          cut(q + (p - q).scale(a / (a - b)))
        }
      }
    }
  }
  cuts.sort()
  let back = (t : Double) => {
    let p = through + barrel.axis.scale(t)
    let from = self.part.place.point(vec3(0.0, 0.0, 0.0))
    self.part.vector_back(p - from)
  }
  let on = (t : Double) => {
    let p = back(t)
    self.faces.any(f => self.caster.on_face(f, p, self.tol)) catch {
      e => raise kernel_said(e)
    }
  }
  for k in 1..<cuts.length() {
    if cuts[k] - cuts[k - 1] > self.tol && on((cuts[k] + cuts[k - 1]) * 0.5) {
      return true
    }
  }
  for t in cuts {
    if on(t) {
      return true
    }
  }
  false
}

///|
/// The two points of the faces' edges that reach farthest along the unit `way`.
fn OnFaces::ends(
  self : OnFaces,
  named : @build.NamedEdges,
  way : Vec3,
) -> (Vec3, Vec3)? {
  let mut span : (Vec3, Vec3)? = None
  let take = (p : Vec3) => {
    span = match span {
      None => Some((p, p))
      Some((lo, hi)) =>
        Some(
          (
            if (p - lo).dot(way) < 0.0 {
              p
            } else {
              lo
            },
            if (p - hi).dot(way) > 0.0 {
              p
            } else {
              hi
            },
          ),
        )
    }
  }
  for e in self.edges() {
    if named.is_circle(e) && named.round(e) is Some(arc) {
      let place = p => self.part.place.point(p)
      take(place(arc.start))
      take(place(arc.end))
      let back = self.part.vector_back(way)
      if (back - arc.axis.scale(back.dot(arc.axis))).normalized() is Some(side) {
        let from = arc.start - arc.center
        for u in [side.scale(arc.radius), side.scale(-arc.radius)] {
          let at = rem_euclid(
            @det.atan2(arc.axis.dot(from.cross(u)), from.dot(u)),
            TAU,
          )
          if at <= arc.angle + SAME_ANGLE {
            take(place(arc.center + u))
          }
        }
      }
      continue
    }
    let points = self.along_edge(named, e)
    for p in points {
      take(p)
    }
    // Between the steps, by the parabola through three of them.
    for k in 2..<points.length() {
      let (p, q, r) = (points[k - 2], points[k - 1], points[k])
      let (a, b, c) = (p.dot(way), q.dot(way), r.dot(way))
      if (b - a) * (c - b) < 0.0 {
        let t = 0.5 * (a - c) / (a - 2.0 * b + c)
        take(
          q + (r - p).scale(0.5 * t) + (p - q.scale(2.0) + r).scale(0.5 * t * t),
        )
      }
    }
  }
  span
}

///|
/// The ends of the outline `way` from the barrel's axis, as far as its faces run.
fn OnFaces::outline(
  self : OnFaces,
  named : @build.NamedEdges,
  barrel : Barrel,
  way : Vec3,
) -> (Vec3, Vec3) raise DrawingError {
  guard self.ends(named, barrel.axis) is Some((lo, hi)) else {
    raise Invalid("the cylinder's faces have no boundary curves")
  }
  let at = (p : Vec3) => {
    barrel.origin +
    barrel.axis.scale((p - barrel.origin).dot(barrel.axis)) +
    way.scale(barrel.radius)
  }
  (at(lo), at(hi))
}

///|
/// The way from a cylinder's axis to its outline on one side.
fn outline_side(basis : Plane, axis : Vec3) -> Vec3 raise DrawingError {
  let cross = basis.x.cross(basis.y).cross(axis)
  guard cross.len() > PARALLEL && cross.normalized() is Some(side) else {
    raise Invalid(
      "the cylinder is seen end-on in this view: its rim is a circle",
    )
  }
  side
}

///|
/// Of the way `side` and its opposite the one that leads toward `to`; on one axis `side` itself.
fn toward_axis(side : Vec3, from : Vec3, to : Vec3) -> Vec3 {
  if (to - from).dot(side) < -EPS {
    -side
  } else {
    side
  }
}

///|
/// The outlines of a body's cylinders on a view: each cylinder by one of its faces, the way to the
/// outline, its ends, and whether its faces reach it.
fn Bodies::outlines(
  self : Bodies,
  part : Part,
  basis : Plane,
) -> Array[(OutlinePick, (Vec3, Vec3), () -> Bool)] {
  let out = []
  guard part.own.shape.brep is Some(brep) else { return out }
  let done = Set([])
  for i, face in brep.faces {
    if done.contains(i) || barrel_of(face) is None {
      continue
    }
    let ref_ : ModelEdge = {
      body: part.name,
      feature: part.feature,
      name: part.own.shape.faces[i].name,
      path: part.path,
    }
    try {
      let (on, barrel) = self.on_barrel(ref_)
      for f in on.faces {
        done.insert(f)
      }
      let named = self.named(on.part)
      let side = outline_side(basis, barrel.axis)
      for way in [side, -side] {
        let ends = on.outline(named, barrel, way)
        out.push(
          (
            { face: ref_, barrel, side, way, },
            ends,
            () => on.sees(named, barrel, way) catch { _ => false },
          ),
        )
      }
    } catch {
      _ => ()
    }
  }
  out
}

///|
/// An outline picked on a view.
priv struct OutlinePick {
  face : ModelEdge
  barrel : Barrel
  /// The way that names near and far where two cylinders share an axis.
  side : Vec3
  way : Vec3
}

///|
/// What a dimension of these outlines measures: one, or both of one cylinder, its diameter; of two
/// cylinders the distance between them.
fn OutlinePick::measures(
  self : OutlinePick,
  other : OutlinePick?,
  way : Way,
) -> Measures {
  guard other is Some(other) else { return Cylinder(self.face) }
  let (a, b) = (self.barrel, other.barrel)
  if self.face.body == other.face.body &&
    self.face.path == other.face.path &&
    a.same(b, surface_tolerance(a.radius)) {
    return Cylinder(self.face)
  }
  let toward = toward_axis(self.side, a.origin, b.origin)
  Outlines(
    { face: self.face, far: self.way.dot(toward) < 0.0, },
    { face: other.face, far: other.way.dot(toward) > 0.0, },
    way,
  )
}

///|
/// How far a line along `way` runs between two parallel lines `across` apart along `toward`.
fn crossing_length(
  basis : Plane,
  toward : Vec3,
  across : Double,
  way : Way,
  along : String,
) -> Double raise DrawingError {
  if way is Aligned {
    return across.abs()
  }
  let slant = seen_on(basis, toward).dot(way.axis(vec2(1.0, 0.0)))
  require(slant.abs() > PARALLEL, along)
  (across / slant).abs()
}

///|
/// The diameter of the whole cylinder `face` lies on, and its two outlines' ends.
fn Bodies::barrel_width(
  self : Bodies,
  face : ModelEdge,
  basis : Plane,
) -> (Double, Array[Vec3]) raise DrawingError {
  let (on, barrel) = self.on_barrel(face)
  let named = self.named(on.part)
  let side = outline_side(basis, barrel.axis)
  if !(on.sees(named, barrel, side) && on.sees(named, barrel, -side)) {
    raise Invalid(
      "face `\{face.name}` isn't a whole cylinder in this view: one of its silhouettes isn't on it (give an arc's radius)",
    )
  }
  let (a, b) = on.outline(named, barrel, side)
  let (c, d) = on.outline(named, barrel, -side)
  (2.0 * barrel.radius, [a, b, c, d])
}

///|
/// The distance between two cylinders' outlines, and their ends.
fn Bodies::between_outlines(
  self : Bodies,
  a : Outline,
  b : Outline,
  way : Way,
  basis : Plane,
) -> (Double, Array[Vec3]) raise DrawingError {
  let (on_a, one) = self.on_barrel(a.face)
  let (on_b, two) = self.on_barrel(b.face)
  let (wa, wb) = (outline_side(basis, one.axis), outline_side(basis, two.axis))
  require(
    wa.cross(wb).len() <= PARALLEL,
    "the cylinders' silhouettes aren't parallel in this view",
  )
  let toward = toward_axis(wa, one.origin, two.origin)
  let a_way = if a.far { -toward } else { toward }
  let b_way = if b.far { toward } else { -toward }
  let pa = one.origin + a_way.scale(one.radius)
  let pb = two.origin + b_way.scale(two.radius)
  let value = crossing_length(
    basis,
    toward,
    (pb - pa).dot(toward),
    way,
    "the silhouettes run along the direction to measure: it never crosses from one to the other",
  )
  require(
    value > EPS,
    "the dimension would read 0: the silhouettes are one line in this view",
  )
  let points = []
  for one in [(on_a, one, a_way, a), (on_b, two, b_way, b)] {
    let (on, barrel, way, outline) = one
    let named = self.named(on.part)
    if !on.sees(named, barrel, way) {
      let side = if outline.far { "far" } else { "near" }
      raise Invalid(
        "face `\{outline.face.name}`'s \{side} silhouette in this view isn't on it",
      )
    }
    let (p, q) = on.outline(named, barrel, way)
    points.push(p)
    points.push(q)
  }
  (value, points)
}

///|
/// The flat face `face` names, or the cylinder it is the outside of.
fn Bodies::bound(self : Bodies, face : ModelEdge) -> Bound raise DrawingError {
  let (part, brep, found) = self.faces_of(face)
  let isnt = "face `\{face.name}` isn't flat or on the outside of a cylinder, sphere or torus"
  if level_of(brep, found[0]) is Some((origin, normal)) {
    let tol = surface_tolerance(self.named(part).size())
    if !found.all(i => {
        level_of(brep, i) is Some((p, n)) &&
        n.dot(normal) > SAME_WAY &&
        (p - origin).dot(normal).abs() < tol
      }) {
      raise Invalid("face `\{face.name}` is in several pieces now")
    }
    let caster = self.caster(part, brep)
    guard part.place.vector(normal).normalized() is Some(normal) else {
      raise Invalid("its occurrence flattens it")
    }
    return Level(
      {
        part,
        brep,
        caster,
        faces: found,
        tol,
        named: self.named(part),
        known: Map([]),
      },
      part.place.point(origin),
      normal,
    )
  }
  match brep.faces[found[0]].surface {
    Cylinder(..) => ()
    Sphere(..) | BallPatch(..) => {
      let (on, (center, radius)) = self.on_surface(
        face, "sphere", ball_of, same_ball,
      )
      if !on.face_out(self.named(part), _ => center) {
        raise Invalid(isnt)
      }
      return Ball(on, center, radius)
    }
    Torus(..) => {
      let (on, ring) = self.on_surface(face, "torus", ring_of, (a, b, tol) => {
        a.same(b, tol)
      })
      if !on.face_out(self.named(part), p => ring.middle(p)) {
        raise Invalid(isnt)
      }
      return Ring(on, ring)
    }
    _ =>
      if is_plain(brep.faces[found[0]]) {
        raise Invalid(isnt)
      } else {
        raise NotYet("a dimension on a face that is held as a spline")
      }
  }
  let (on, barrel) = self.on_barrel(face)
  let ways = face_ways(brep)
  // A cylinder's own normal looks away from its axis.
  if !on.faces.all(f => ways[f] == Some(true)) {
    raise Invalid(isnt)
  }
  Barrel(on, barrel)
}

///|
fn Bound::origin(self : Bound) -> Vec3 {
  match self {
    Level(_, origin, _) => origin
    Barrel(_, barrel) => barrel.origin
    Ball(on, center, _) => on.part.place.point(center)
    Ring(on, ring) => on.part.place.point(ring.center)
  }
}

///|
/// Which of a round's two tangents it bounds a dimension from `other` with.
fn Bound::away(
  self : Bound,
  other : Bound,
  along : Vec3,
  first : Bool,
  on : OnFaces,
  low : (Vec3, Vec3)?,
  high : (Vec3, Vec3)?,
) -> (Vec3, Vec3)? {
  let off = other.origin() - self.origin()
  let gap = off.dot(along)
  let same = gap.abs() <= on.tol && off.len() <= on.tol
  away_from(gap, same, on.tol, first, low, high)
}

///|
/// Where this face bounds a dimension along the unit `along` from `other`: a point and a normal
/// there, and its two ends on the view.
fn Bodies::bound_side(
  self : Bodies,
  bound : Bound,
  other : Bound,
  along : Vec3,
  first : Bool,
  face : ModelEdge,
  basis : Plane,
) -> ((Vec3, Vec3), (Vec3, Vec3)) raise DrawingError {
  match bound {
    Level(on, origin, normal) => {
      guard basis.x.cross(basis.y).cross(normal).normalized() is Some(across) else {
        raise Invalid("a face isn't edge-on in this view")
      }
      guard on.ends(self.named(on.part), across) is Some(ends) else {
        raise Invalid("face `\{face.name}` has no boundary curves")
      }
      ((origin, normal), ends)
    }
    Barrel(on, barrel) => {
      require(
        barrel.axis.dot(along).abs() <= 1.0e-9,
        "the cylinder's axis isn't square to the direction to measure: it has no tangent square to it",
      )
      let gap = (other.origin() - barrel.origin).dot(along)
      require(
        gap.abs() > on.tol,
        "the other end is level with the cylinder's axis: neither of its tangents is away from it",
      )
      let way = if gap > 0.0 { -along } else { along }
      let named = self.named(on.part)
      if !on.sees(named, barrel, way) {
        raise Invalid(
          "face `\{face.name}`'s tangent square to the direction in this view isn't on it",
        )
      }
      (
        (barrel.origin + way.scale(barrel.radius), way),
        on.outline(named, barrel, way),
      )
    }
    Ball(on, center, radius) => {
      let tangent = way => {
        on.ball_tangent(center, radius, way).map(p => (p, way))
      }
      guard bound.away(other, along, first, on, tangent(-along), tangent(along))
        is Some(side) else {
        raise Invalid(
          "face `\{face.name}` has no unique spherical tangent square to the direction in this view",
        )
      }
      (side, (side.0, side.0))
    }
    Ring(on, ring) => {
      let tangent = way => on.ring_tangent(ring, way).map(p => (p, way))
      guard bound.away(other, along, first, on, tangent(-along), tangent(along))
        is Some(side) else {
        raise Invalid(
          "face `\{face.name}` has no tangent square to the direction in this view on it",
        )
      }
      (side, (side.0, side.0))
    }
  }
}

///|
/// The distance between two faces the view sees edge-on, and their ends.
fn Bodies::between_faces(
  self : Bodies,
  a : ModelEdge,
  b : ModelEdge,
  way : Way,
  basis : Plane,
) -> (Double, Array[Vec3]) raise DrawingError {
  let (one, two) = (self.bound(a), self.bound(b))
  let along = match (way, one, two) {
    (Aligned, Level(_, _, normal), _) | (Aligned, _, Level(_, _, normal)) =>
      normal
    (Aligned, _, _) => {
      let faces = if one is Barrel(_, _) && two is Barrel(_, _) {
        "cylinders"
      } else {
        "curved"
      }
      raise Invalid(
        "both faces are \{faces}: give the direction to measure their tangents along",
      )
    }
    _ => {
      let on = way.axis(vec2(1.0, 0.0))
      basis.x.scale(on.x) + basis.y.scale(on.y)
    }
  }
  let ((pa, na), a_ends) = self.bound_side(one, two, along, true, a, basis)
  let ((pb, nb), b_ends) = self.bound_side(two, one, along, false, b, basis)
  let normal = basis.x.cross(basis.y)
  require(
    na.dot(normal).abs() <= PARALLEL && nb.dot(normal).abs() <= PARALLEL,
    "a face isn't edge-on in this view",
  )
  require(na.cross(nb).len() <= PARALLEL, "the faces aren't parallel")
  let gap = (pb - pa).dot(na)
  let value = crossing_length(
    basis,
    if gap < 0.0 {
      -na
    } else {
      na
    },
    gap.abs(),
    way,
    "the faces run along the direction to measure: it never crosses from one to the other",
  )
  require(value > EPS, "the dimension would read 0: the faces are one plane")
  (value, [a_ends.0, a_ends.1, b_ends.0, b_ends.1])
}

///|
/// Between which ends of two lines across `way` a dimension's line on `side` of them runs.
fn across_ends(
  on : Array[Vec2],
  way : Way,
  side : Double,
) -> (Vec2, Vec2, LineCoords)? {
  guard on is [a0, a1, b0, b1] else { return None }
  let square = match (a1 - a0).normalized() {
    Some(u) => u.perp()
    None =>
      match (b1 - b0).normalized() {
        Some(u) => u.perp()
        None => b0 - a0
      }
  }
  guard LineCoords::forward(way, square) is Some(coords) else { return None }
  let end = (p : Vec2, q : Vec2) => {
    if (coords.across(p) >= coords.across(q)) == (side > 0.0) {
      p
    } else {
      q
    }
  }
  Some((end(a0, a1), end(b0, b1), coords))
}

///|
/// The edges that only part a round face from itself, or from another piece of its cylinder: no
/// view draws them.
fn within_barrels(brep : @brep.Brep) -> Set[Int32] {
  let sides : Map[Int32, Array[Int32]] = Map([])
  for i, face in brep.faces {
    for use_ in edge_uses(face) {
      let of = sides.get_or_init(use_.0, () => [])
      for _ in 0..<use_.1 {
        of.push(i)
      }
    }
  }
  let out = Set([])
  for edge, faces in sides {
    if faces is [a, b] &&
      barrel_of(brep.faces[a]) is Some(one) &&
      barrel_of(brep.faces[b]) is Some(two) &&
      one.same(two, 1.0e-6 * (1.0 + one.radius)) {
      out.insert(edge)
    }
  }
  out
}
