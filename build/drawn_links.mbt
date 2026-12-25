// Curves and points a sketch takes from another sketch, and corners it takes from a body:
// `LinkSource::SketchCurve`, `SketchPoint` and `Vertex` of `refresh_links` and
// `project_sketch_curve` (`crates/doc/src/project.rs`).

///|
/// The sketch that `source` is of, as it is now, where that is known.
fn Run::drawn_source(self : Run, source : Map[String, Json]) -> Solved? {
  guard whole(source.get("sketch")) is Some(id) &&
    self.sketches.get(id) is Some(Ok(from)) &&
    from.trouble is None &&
    !self.stale.contains(id) else {
    return None
  }
  Some(from)
}

///|
/// What a sketch holds of another sketch's curve or point, beside what that is now.
fn Run::drawn_now(
  self : Run,
  solved : Solved,
  link : Map[String, Json],
  source : Map[String, Json],
  id : String,
) -> Outline {
  guard field(link, "placement") is None else { return AsSaved }
  guard whole(source.get("sketch")) is Some(feature) &&
    self.sketches.get(feature) is Some(Ok(from)) else {
    return AsSaved
  }
  if self.stale.contains(feature) {
    return Changed
  }
  guard from.trouble is None else { return AsSaved }
  if text_in(link, "kind") is Some("project" | "include") {
    if text_in(source, "type") is Some("sketch_point") {
      guard text_in(source, "point").bind(p => from.sketch.resolve_point(p))
        is Some(i) &&
        from.sketch.point(i) is Some(p) else {
        return AsSaved
      }
      let spot = solved.plane.to_local(from.plane.to_world(p))
      let own = solved.sketch.points.filter(p => p.link == Some(id))
      return if own.all(p => (p.pos - spot).len() <= OUTLINE_FIT) {
        AsSaved
      } else {
        Changed
      }
    }
    if text_in(source, "curve").bind(c => from.sketch.curve_index(c)) is Some(i) &&
      !solved.sketch.wires.any(w => w.link == Some(id)) {
      let seen = drawn_lines(from.sketch, i).map(line => {
        line.map(p => solved.plane.to_local(from.plane.to_world(p)))
      })
      let own = []
      for k, curve in solved.sketch.curves {
        if curve.link == Some(id) {
          own.append(drawn_lines(solved.sketch, k))
        }
      }
      if seen.is_empty() || own.is_empty() {
        return AsSaved
      }
      let covers = (
        lines : Array[Array[@values.Vec2]],
        by : Array[Array[@values.Vec2]],
      ) => {
        lines.all(line => {
          [0, 32, 64, 96, 128].all(k => by.any(l => on_trace(line[k], l)))
        })
      }
      return if covers(seen, own) && covers(own, seen) {
        AsSaved
      } else {
        Changed
      }
    }
  }
  AsSaved
}

///|
/// 129 points along each piece of a curve.
fn drawn_lines(
  sketch : @sketch.Sketch,
  i : Int32,
) -> Array[Array[@values.Vec2]] {
  drawn_pieces(sketch, i).map(seg => {
    Array::makei(129, k => @geom.seg_point_at(seg, k.to_double() / 128.0))
  })
}

///|
/// What a sketch holds of a body's corner, beside where the body has one now.
fn Run::corner_now(
  self : Run,
  solved : Solved,
  link : Map[String, Json],
  source : Map[String, Json],
  id : String,
) -> Outline {
  guard text_in(link, "kind") is Some("project" | "include") &&
    field(link, "placement") is None &&
    text_in(source, "body") is Some(name) &&
    self.bodies.iter().find_first(b => b.name == name) is Some(body) else {
    return AsSaved
  }
  guard !body.differs() && body.shape.brep is Some(brep) else { return Untold }
  let at = vector_in(source, "at") catch { _ => return AsSaved }
  let own = solved.sketch.points.filter(p => p.link == Some(id))
  let same = (v : @values.Vec3) => {
    let spot = solved.plane.to_local(v)
    own.all(p => (p.pos - spot).len() <= OUTLINE_FIT)
  }
  match corner_meant(body.shape, brep, text_in(link, "vertex_name"), at) {
    Some(v) => if same(v) { AsSaved } else { Changed }
    None =>
      if brep.vertices.any(v => same(v.point)) {
        AsSaved
      } else {
        Changed
      }
  }
}

///|
/// The corner a link holds: the one with its name, or for a design that has no names of corners
/// the nearest to where it was, within a quarter of the body's size. None where two may be meant.
fn corner_meant(
  shape : Shape,
  brep : @brep.Brep,
  name : String?,
  at : @values.Vec3,
) -> @values.Vec3? {
  if name is Some(name) {
    let around : Array[Array[String]] = brep.vertices.map(_ => [])
    for edge in brep.edges {
      for i in used_faces(edge) {
        guard shape.faces.get(i) is Some(own) else { return None }
        for v in [edge.vertices.0, edge.vertices.1] {
          if around.get(v) is Some(names) && !names.contains(own.name) {
            names.push(own.name)
          }
        }
      }
    }
    let found = []
    for v, names in around {
      if sorted(names).join("|") == name && brep.vertices.get(v) is Some(v) {
        found.push(v.point)
      }
    }
    return if found is [one] { Some(one) } else { None }
  }
  let size = exact_size(brep)
  let ranked = brep.vertices.map(v => ((v.point - at).len(), v.point))
  stable_sort(ranked, (a, b) => total_cmp(a.0, b.0))
  match ranked {
    [(d, first), .. rest] if d <= size * 0.24 &&
      (rest is [] || (rest is [(e, _), ..] && e > d + 1.0e-3 * size)) =>
      Some(first)
    _ => None
  }
}

///|
/// Put the points of a link to another sketch's curve or point where that is now: of a line, and in
/// a plane parallel to that sketch's of an arc, a circle, an ellipse or a spline through points.
fn Run::follow_drawn(
  self : Run,
  plane : @values.Plane,
  sketch : @sketch.Sketch,
  link : Map[String, Json],
  source : Map[String, Json],
  placed : Map[Int32, @values.Vec2],
) -> Unit? {
  guard text_in(link, "id") is Some(id) &&
    text_in(link, "kind") is Some("project" | "include") &&
    !is_on(link, "lost") &&
    field(link, "placement") is None &&
    list_in(link, "omit_edges").is_empty() &&
    list_in(link, "sketch_placements").is_empty() &&
    self.drawn_source(source) is Some(from) else {
    return None
  }
  let seen = (i : Int32) => {
    from.sketch.point(i).map(p => plane.to_local(from.plane.to_world(p)))
  }
  let put = (i : Int32, p : @values.Vec2) => {
    if placed.get(i) is Some(q) && !((p - q).len() <= SAME_POINT) {
      return false
    }
    placed[i] = p
    true
  }
  if text_in(source, "type") is Some("sketch_point") {
    guard text_in(source, "point").bind(p => from.sketch.resolve_point(p))
      is Some(i) &&
      seen(i) is Some(at) else {
      return None
    }
    for k, p in sketch.points {
      if p.link == Some(id) && !put(k, at) {
        return None
      }
    }
    return Some(())
  }
  guard text_in(source, "curve").bind(c => from.sketch.curve_index(c))
    is Some(i) &&
    from.sketch.curves.get(i) is Some(was) &&
    sketch.curves.filter(c => c.link == Some(id)) is [curve] else {
    return None
  }
  let turned = from.plane.normal().dot(plane.normal())
  let level = turned.abs() > 1.0 - 1.0e-12
  let pairs = match (curve.kind, was.kind) {
    (Line(a=p, b=q), Line(a~, b~)) => {
      guard seen(a) is Some(a) &&
        seen(b) is Some(b) &&
        sketch.point(p) is Some(old_p) &&
        sketch.point(q) is Some(old_q) else {
        return None
      }
      // The same way round as it was.
      let along = b - a
      guard along.len() > 1.0e-6 && (old_q - old_p).dot(along) > 0.0 else {
        return None
      }
      [(p, a), (q, b)]
    }
    (Circle(c=o, ..), Circle(c~, r~)) if level => {
      guard seen(c) is Some(c) else { return None }
      curve.kind = Circle(c=o, r~)
      [(o, c)]
    }
    (Arc(c=o, a=p, b=q), Arc(c~, a~, b~)) if level => {
      guard seen(c) is Some(c) && seen(a) is Some(a) && seen(b) is Some(b) else {
        return None
      }
      if turned > 0.0 {
        [(o, c), (p, a), (q, b)]
      } else {
        [(o, c), (p, b), (q, a)]
      }
    }
    (Ellipse(c=o, m=n, ..), Ellipse(c~, m~, r~)) if level => {
      guard seen(c) is Some(c) && seen(m) is Some(m) else { return None }
      curve.kind = Ellipse(c=o, m=n, r~)
      [(o, c), (n, m)]
    }
    (
      Spline(pts=own, control=false, handles=[], nurbs=None, ..) as kind,
      Spline(pts~, control=false, handles=[], nurbs=None, ..) as other,
    ) if level => {
      guard own.length() == pts.length() &&
        kind.map_points(_ => 0) == other.map_points(_ => 0) else {
        return None
      }
      let pairs = []
      for k, i in own {
        guard pts.get(k) is Some(j) && seen(j) is Some(p) else { return None }
        pairs.push((i, p))
      }
      pairs
    }
    _ => return None
  }
  for pair in pairs {
    guard put(pair.0, pair.1) else { return None }
  }
  Some(())
}
