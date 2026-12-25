// Ported from `Lookup::axis`, `arm`, `intersection`, `crossing`, `extreme` and `lone_corner` in
// crates/doc/src/drawing/dimension.rs and crates/feature-drawing/src/line_intersection.rs: the
// points and lines of a dimension that no corner or edge of a body is.

///|
/// The sine under which two lines are parallel, and one is seen end-on.
const PARALLEL_SIN : Double = 1.0e-6

///|
/// The direction in the design a length along `self` runs on the view; None for an aligned one.
fn Way::on_view(self : Way, basis : Plane) -> Vec3? raise DrawingError {
  if self is Aligned {
    return None
  }
  let on = self.axis(vec2(1.0, 0.0))
  Some(basis.x.scale(on.x) + basis.y.scale(on.y))
}

///|
/// A place of the design in the body's own frame.
fn Part::point_back(self : Part, p : Vec3) -> Vec3 {
  self.vector_back(p - self.place.point(vec3(0.0, 0.0, 0.0)))
}

///|
/// A cylinder or a cone, by its axis.
priv enum AxisFace {
  Tube(Barrel)
  Point(Spire)
}

///|
fn axis_of(face : @brep.Face) -> AxisFace? {
  match (barrel_of(face), spire_of(face)) {
    (Some(barrel), _) => Some(Tube(barrel))
    (_, Some(cone)) => Some(Point(cone))
    _ => None
  }
}

///|
fn AxisFace::same(self : AxisFace, other : AxisFace, tol : Double) -> Bool {
  match (self, other) {
    (Tube(a), Tube(b)) => a.same(b, tol)
    (Point(a), Point(b)) => a.same(b, tol)
    _ => false
  }
}

///|
/// The axis of the cylinder or cone a face lies on: a point on it and its unit direction.
fn Bodies::axis(
  self : Bodies,
  face : ModelEdge,
) -> (OnFaces, Vec3, Vec3) raise DrawingError {
  let (on, surface) = self.on_surface(face, "cylinder or cone", axis_of, (
    a,
    b,
    tol,
  ) => a.same(b, tol))
  let (origin, axis) = match surface {
    Tube(barrel) => (barrel.origin, barrel.axis)
    Point(cone) => (cone.apex, cone.axis)
  }
  guard on.part.place.vector(axis).normalized() is Some(axis) else {
    raise Invalid("its occurrence flattens it")
  }
  (on, on.part.place.point(origin), axis)
}

///|
/// The ends of an angle's line: an edge's, or an axis's as far as its faces run.
fn Bodies::arm(
  self : Bodies,
  line : ModelLine,
  basis : Plane,
) -> (Vec3, Vec3) raise DrawingError {
  match line {
    Edge(edge) => self.line(edge, basis)
    Axis(face) => {
      let (on, origin, axis) = self.axis(face)
      let cosine = axis.dot(basis.x.cross(basis.y)).abs()
      if !(1.0 - cosine > SEEN_EDGE_ON * SEEN_EDGE_ON / 2.0) {
        raise Invalid(
          "the view looks along face `\{face.name}`'s axis: it draws no line there",
        )
      }
      let at = (p : Vec3) => (p - origin).dot(axis)
      let (low, high) = match on.ends(self.named(on.part), axis) {
        Some((p, q)) if at(q) > at(p) => (at(p), at(q))
        _ => (0.0, 1.0)
      }
      (origin + axis.scale(low), origin + axis.scale(high))
    }
  }
}

///|
/// The endless line one of a virtual sharp's is: a point, a direction and the body's tolerance.
fn Bodies::endless(
  self : Bodies,
  line : ModelLine,
  basis : Plane,
) -> (Vec3, Vec3, Double) raise DrawingError {
  match line {
    Axis(face) => {
      let (on, origin, axis) = self.axis(face)
      (origin, axis, on.tol)
    }
    Edge(edge) => {
      let found = self.edges(edge)
      let tol = found.tolerance()
      let ends = []
      for i in found.pieces {
        if found.named.is_line(i) && found.named.ends(i) is Some((a, b)) {
          ends.push((found.part.place.point(a), found.part.place.point(b)))
        }
      }
      if ends.length() == found.pieces.length() && !ends.is_empty() {
        let mut best = ends[0]
        for one in ends {
          if one.0.dist(one.1) > best.0.dist(best.1) {
            best = one
          }
        }
        let origin = best.0
        guard (best.1 - origin).normalized() is Some(dir) else {
          raise Invalid("edge has zero length")
        }
        for one in ends {
          for p in [one.0, one.1] {
            let v = p - origin
            if !((v - dir.scale(v.dot(dir))).len() <=
              fmax(tol, point_tolerance(p))) {
              raise several(edge.name)
            }
          }
        }
        return (origin, dir, tol)
      }
      match found.edge_on(basis) {
        Some((a, b)) => (a, b - a, tol)
        None if found.whole || found.circle(SAME_WAY) is Some(_) =>
          raise Invalid("edge `\{edge.name}` isn't straight")
        None => raise several(edge.name)
      }
    }
  }
}

///|
/// Where two lines meet, in space or else on the view, and which of the two it is.
fn Bodies::sharp(
  self : Bodies,
  a : ModelLine,
  b : ModelLine,
  basis : Plane,
) -> (Vec3, Bool) raise DrawingError {
  let (oa, da, tol_a) = self.endless(a, basis)
  let (ob, db, tol_b) = self.endless(b, basis)
  meeting(oa, da, ob, db, basis, fmax(tol_a, tol_b))
}

///|
fn meeting(
  oa : Vec3,
  da : Vec3,
  ob : Vec3,
  db : Vec3,
  basis : Plane,
  tol : Double,
) -> (Vec3, Bool) raise DrawingError {
  guard da.normalized() is Some(ua) && db.normalized() is Some(ub) else {
    raise Invalid("line direction is zero")
  }
  let n = ua.cross(ub)
  let square = n.dot(n)
  if !(square.sqrt() > PARALLEL_SIN) {
    raise Invalid("the two lines are parallel")
  }
  let w = ob - oa
  let pa = oa + ua.scale(w.cross(ub).dot(n) / square)
  let pb = ob + ub.scale(w.cross(ua).dot(n) / square)
  let middle = pa.lerp(pb, 0.5)
  let gap = pa.dist(pb)
  if !finite(gap) {
    raise Invalid("the two lines do not meet within finite coordinates")
  }
  if gap <= fmax(tol, point_tolerance(middle)) {
    require(
      point_of_model(middle),
      "the intersection lies beyond the coordinate limit",
    )
    return (middle, true)
  }
  // Past each other in space: where the view shows them to cross.
  let (ua, ub) = (seen_on(basis, ua), seen_on(basis, ub))
  guard ua.len() > PARALLEL_SIN &&
    ub.len() > PARALLEL_SIN &&
    ua.normalized() is Some(ua) &&
    ub.normalized() is Some(ub) else {
    raise Invalid("one of the lines is seen end-on in this view")
  }
  let turn = cross2(ua, ub)
  if !(turn.abs() > PARALLEL_SIN) {
    raise Invalid("the two lines are parallel in this view")
  }
  let (a, b) = (to_local(basis, oa), to_local(basis, ob))
  let on = a + ua.scale(cross2(b - a, ub) / turn)
  let p = basis.origin + basis.x.scale(on.x) + basis.y.scale(on.y)
  require(
    point_of_model(p),
    "the intersection lies beyond the coordinate limit",
  )
  (p, false)
}

///|
/// Whether a point is one in space, not only where the view shows two lines to cross.
fn Bodies::in_space(
  self : Bodies,
  point : ModelPoint,
  basis : Plane,
) -> Bool raise DrawingError {
  match point.found {
    Some(Sharp(a, b)) => self.sharp(a, b, basis).1
    _ => true
  }
}

///|
fn Bodies::found_point(
  self : Bodies,
  point : ModelPoint,
  found : FoundPoint,
  along : Vec3?,
  view : ResolvedView?,
) -> Vec3 raise DrawingError {
  match found {
    Extreme(high~, picked) => self.extreme(point, high, picked, along)
    Sharp(a, b) => {
      guard view is Some(view) else {
        raise NotYet("a place where two lines meet, but for a dimension's")
      }
      self.sharp(a, b, view.basis).0
    }
    Crossing(edge, near) => {
      guard view is Some(view) else {
        raise NotYet(
          "a place where an edge crosses a cut, but for a dimension's",
        )
      }
      self.crossing(edge, near, view)
    }
  }
}

///|
/// Where an edge crosses the section's cut, nearest to `near`.
fn Bodies::crossing(
  self : Bodies,
  edge : ModelEdge,
  near : Vec3,
  view : ResolvedView,
) -> Vec3 raise DrawingError {
  guard view.cut is Some(cut) else {
    raise Invalid(
      "a crossing is read only on a section view or a detail of one",
    )
  }
  if !(cut.line.kind is Full) {
    raise Invalid(
      "this section cuts with more than one plane: only a full section's cut gives where an edge crosses it",
    )
  }
  let found = self.edges(edge)
  let on = found.part.point_back(cut.plane.origin)
  let normal = found.part.vector_back(cut.plane.x.cross(cut.plane.y))
  let mut best : Vec3? = None
  for i in found.pieces {
    for p in edge_crossings(found.named, i, on, normal, 1.0e-9) {
      let p = found.part.place.point(p)
      if !(best is Some(q) && q.dist(near) <= p.dist(near)) {
        best = Some(p)
      }
    }
  }
  match best {
    Some(p) => p
    None =>
      raise Invalid("edge `\{edge.name}` no longer crosses the section's cut")
  }
}

///|
/// The point of a circle or an arc that lies farthest along the dimension's direction, or least
/// far, on the side it was picked on.
fn Bodies::extreme(
  self : Bodies,
  point : ModelPoint,
  high : Bool,
  picked : Vec3?,
  along : Vec3?,
) -> Vec3 raise DrawingError {
  let name = point.edges[0]
  guard along is Some(along) else {
    raise Invalid(
      "edge `\{name}`'s outermost point is found along a dimension's direction, and this one has none",
    )
  }
  let found = self.edges(point.first())
  guard found.circle(1.0 - 5.0e-11) is Some(arcs) else {
    if found.whole {
      raise Invalid("edge `\{name}` isn't a circle or an arc")
    }
    raise several(name)
  }
  let circle = arcs[0]
  let farthest = (way : Vec3) => {
    let way = found.part.vector_back(if high { way } else { -way })
    guard way.normalized() is Some(way) &&
      circle.axis.dot(way).abs() <= SAME_WAY else {
      return None
    }
    (way - circle.axis.scale(way.dot(circle.axis)))
    .normalized()
    .map(out => out.scale(circle.radius))
  }
  guard farthest(along) is Some(out) else {
    raise Invalid(
      "edge `\{name}`'s circle is square to the direction measured: every point of it is as far along it",
    )
  }
  let out = match picked {
    None => out
    Some(picked) => {
      let same = match farthest(picked) {
        Some(p) => p.dot(out) / (circle.radius * circle.radius)
        None => 0.0
      }
      if same.abs() <= 1.0e-6 {
        raise Invalid(
          "edge `\{name}`'s outermost point was picked along a direction square to the one measured now: neither side of its circle is that point",
        )
      }
      if same < 0.0 {
        -out
      } else {
        out
      }
    }
  }
  let at = circle.center + out
  let tol = found.tolerance()
  let reached = arcs.any(arc => {
    let from = arc.start - arc.center
    let turn = rem_euclid(
      @det.atan2(arc.axis.dot(from.cross(out)), from.dot(out)),
      TAU,
    )
    turn <= arc.angle || at.dist(arc.start) <= tol || at.dist(arc.end) <= tol
  })
  if !reached {
    raise Invalid(
      "edge `\{name}` doesn't reach its circle's outermost point along the direction measured",
    )
  }
  found.part.place.point(at)
}

///|
/// The one end of an edge that no other edge of its body reaches.
fn Bodies::lone_corner(
  self : Bodies,
  point : ModelPoint,
) -> Vec3 raise DrawingError {
  let name = point.edges[0]
  let found = self.edges(point.first())
  guard found.part.own.shape.brep is Some(brep) else {
    raise NotYet("dimensions of a body without exact faces")
  }
  let reached : Map[Int32, Int32] = Map([])
  for edge in brep.edges {
    for v in [edge.vertices.0, edge.vertices.1] {
      reached[v] = reached.get(v).unwrap_or(0) + 1
    }
  }
  let lone = []
  for i in found.pieces {
    let (a, b) = brep.edges[i].vertices
    for v in [a, b] {
      if reached.get(v) == Some(1) && !lone.contains(v) {
        lone.push(v)
      }
    }
  }
  match lone {
    [v] => found.part.place.point(brep.vertices[v].point)
    [] =>
      raise Invalid(
        "edge `\{name}` no longer has an end that no other edge reaches",
      )
    _ =>
      raise Invalid(
        "no other edge reaches either end of edge `\{name}`: it names no one corner",
      )
  }
}
