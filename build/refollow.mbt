// A sketch drawn again on the face and along the outlines it follows, as the bodies are now:
// the plain part of `resolve_face_anchor_noted` and `lineage_frame`
// (`crates/doc/src/face_anchor.rs`, `config_certificates.rs`) and of `refresh_sketch_links`
// (`crates/doc/src/project.rs`): outlines of straight edges, arcs and circles, each edge found
// again by its own name, on the same curves as before. Anything else is left to `links.mbt`,
// which tells when a sketch is no longer as it was saved.

///|
/// How far apart two outlines may give one point of a sketch.
const SAME_POINT : Double = 1.0e-7

///|
/// The sketch as it follows the bodies, or `None` where that can't be told for all it follows.
fn Run::follow(
  self : Run,
  f : Feature,
  at : SketchPlane,
  solved : Solved,
) -> Solved? {
  guard solved.trouble is None && f.fields.get("sketch") is Some(Object(saved)) else {
    return None
  }
  let plane = if at.stored {
    guard self.plane_now(f, solved.plane) is Some(plane) else { return None }
    plane
  } else {
    solved.plane
  }
  if plane == solved.plane &&
    self.without_lost_curves(f, saved, solved) is Some(next) {
    return Some(next)
  }
  let from = solved.sketch
  let now = from.copy()
  let placed : Map[Int32, @values.Vec2] = Map([])
  for link in list_in(saved, "links") {
    guard link is Object(link) else { return None }
    if is_on(link, "frozen") {
      continue
    }
    guard self.follow_link(f, plane, now, link, placed) is Some(_) else {
      return None
    }
  }
  // Nothing linked is left where it was.
  for i, p in now.points {
    if p.link is Some(id) &&
      !placed.contains(i) &&
      !saved_link_is_frozen(saved, id) {
      return None
    }
  }
  let mut moved = false
  for i, p in placed {
    guard now.points.get(i) is Some(point) else { return None }
    if point.pos != p {
      moved = true
      point.pos = p
    }
  }
  if !moved && now == from {
    return Some({ ..solved, plane, })
  }
  let stored = from.driving_values()
  let positions = from.points.map(p => p.pos)
  let mut report = now.solve_after_value_edit(stored, reference=positions)
  if !report.keeps_orientation() || !now.flips_from_stored(from).is_empty() {
    guard now.solve_after_link_move(from, stored) is Some(walked) else {
      return None
    }
    report = walked
  }
  // Where the constraints leave it free, how it got there matters, and that isn't known here.
  guard report.ok() &&
    report.keeps_orientation() &&
    (report.fully_constrained() || self.as_saved(f, from)) else {
    return None
  }
  let next = Solved::new(solved.name, plane, now, None, solved.links)
  if next.trouble is None {
    Some(next)
  } else {
    None
  }
}

///|
/// The sketch without the curves of a face's outline whose edges the face no longer has, as
/// `refresh_links` leaves them out; everything else of the outline is where it was. None where
/// more has changed, or anything holds to that outline's curves: made again, they are others.
fn Run::without_lost_curves(
  self : Run,
  f : Feature,
  saved : Map[String, Json],
  solved : Solved,
) -> Solved? {
  guard list_in(saved, "links") is [Object(link)] &&
    text_in(link, "id") is Some(id) &&
    !is_on(link, "frozen") &&
    field(link, "placement") is None &&
    list_in(link, "omit_edges").is_empty() &&
    list_in(link, "sketch_placements").is_empty() &&
    link.get("source") is Some(Object(source)) &&
    text_in(source, "type") is Some("face") &&
    self.followed(f, link) is Some([_, ..] as edges) else {
    return None
  }
  let traces = edge_traces(edges, solved.plane)
  let from = solved.sketch
  let lost = []
  let kept = []
  let outline = []
  for i, curve in from.curves {
    guard curve.link == Some(id) else { continue }
    outline.push(curve.id)
    let line = []
    for seg in drawn_pieces(from, i) {
      line.push(
        Array::makei(129, k => @geom.seg_point_at(seg, k.to_double() / 128.0)),
      )
    }
    let at = (l : Array[@values.Vec2]) => {
      [0, 32, 64, 96, 128].all(k => traces.any(t => on_trace(l[k], t)))
    }
    if line.all(at) {
      kept.push(line)
    } else if line.any(l => l.any(p => traces.any(t => on_trace(p, t)))) {
      return None
    } else {
      lost.push(i)
    }
  }
  guard !lost.is_empty() &&
    traces.all(t => {
      [0, 8, 16, 24, 32].all(k => {
        kept.any(line => line.any(l => on_trace(t[k], l)))
      })
    }) else {
    return None
  }
  // what the profiles of later steps name
  for other in self.document.features {
    if other.fields.get("sketch") is Some(Number(n, ..)) &&
      n == f.id.to_double() &&
      other.fields.get("profiles") is Some(profiles) {
      let text = profiles.stringify()
      guard !outline.any(name => text.contains("\"\{name}\"")) else {
        return None
      }
    }
  }
  let now = from.copy()
  now.remove_curves(lost)
  guard now.constraints == from.constraints else { return None }
  let next = Solved::new(solved.name, solved.plane, now, None, solved.links)
  if next.trouble is None {
    Some(next)
  } else {
    None
  }
}

///|
fn saved_link_is_frozen(sketch : Map[String, Json], id : String) -> Bool {
  list_in(sketch, "links").any(link => {
    link is Object(link) &&
    text_in(link, "id") is Some(found) &&
    found == id &&
    is_on(link, "frozen")
  })
}

///|
/// Whether the free points of a sketch are where the design was saved with them.
fn Run::as_saved(self : Run, f : Feature, sketch : @sketch.Sketch) -> Bool {
  ignore(self)
  guard f.fields.get("sketch") is Some(Object(saved)) else { return false }
  let points = list_in(saved, "points")
  points.length() == sketch.points.length() &&
  ({
    let mut same = true
    for i, p in sketch.points {
      if !(points.get(i)
        is Some(Object({ "pos": Array([Number(x, ..), Number(y, ..)]), .. })) &&
        (@values.Vec2::{ x, y, } - p.pos).len() <= OUTLINE_FIT) {
        same = false
      }
    }
    same
  })
}

///|
/// The plane of a sketch on a face, as the face is now.
fn Run::plane_now(
  self : Run,
  f : Feature,
  saved : @values.Plane,
) -> @values.Plane? {
  guard f.fields.get("plane") is Some(Object(fields)) &&
    text_in(fields, "type") is Some("face") &&
    !is_on(fields, "centred") &&
    fields.get("anchor") is Some(Object(anchor)) &&
    anchor.get("target") is Some(Object(target)) else {
    return None
  }
  let kind = match target.get("certificate") {
    Some(Object(certificate)) => text_in(certificate, "kind")
    _ => None
  }
  let lineage = kind is Some("lineage")
  let found = self.held_faces(f, fields, saved)
  guard found is [first, ..] && flat_side(first.face.surface) is Some((at, out)) else {
    return None
  }
  let n = saved.normal()
  for hit in found {
    guard hit.body.name == first.body.name &&
      flat_side(hit.face.surface) is Some((p, m)) &&
      m.cross(out).len() <= 1.0e-9 &&
      (p - at).dot(out).abs() <= SAME_POINT else {
      return None
    }
  }
  guard out.cross(n).len() <= 1.0e-9 else { return None }
  let off = (at - saved.origin).dot(n)
  guard anchor.get("coordinates") is Some(Array([Number(u, ..), Number(v, ..)])) &&
    anchor.get("x_axis") is Some(Array([Number(a, ..), Number(b, ..)])) else {
    return None
  }
  let measured = (o : @values.Vec3, x : @values.Vec3, y : @values.Vec3) => {
    (o + (x.scale(u) + y.scale(v)), x.scale(a) + y.scale(b))
  }
  if first.body.shape.metal is Some(metal) && lineage {
    // A sheet's panel is measured as its flat pattern is, which moves within the panel too.
    guard metal.lost is None &&
      metal.altered is None &&
      !metal.moved &&
      field(anchor, "placement") is None &&
      cap_frame(metal.sheet, at, n) is Some(frame) else {
      return None
    }
    let (origin, x) = measured(frame.origin, frame.x, frame.y)
    return Some({ origin, x, y: n.cross(x), })
  }
  if off.abs() <= OUTLINE_FIT {
    return Some(saved)
  }
  // It moved along its normal. Its frame has to give the plane that was saved, where the face
  // was then.
  guard !is_on(anchor, "moved_frame") &&
    !is_on(anchor, "old_kernel_frame") &&
    field(anchor, "placement") is None else {
    return None
  }
  let frame = if lineage {
    lineage_frame(saved.origin, n)
  } else {
    self.source_frame(f, target, saved.origin, n)
  }
  guard frame is Some(frame) else { return None }
  let (was, x) = measured(frame.origin, frame.x, frame.y)
  guard (was - saved.origin).len() <= OUTLINE_FIT &&
    (x - saved.x).len() <= 1.0e-9 else {
    return None
  }
  Some({ ..saved, origin: saved.origin + n.scale(off), })
}

///|
/// The frame of a face through `on` held by what made it, facing along `n`: a box's face, or an
/// extrude's cap or flat side (`box_face_source`, `extrude_sources` of `kernel-solidcore`). None
/// for others, and after steps that move bodies or may lose what made a face.
fn Run::source_frame(
  self : Run,
  f : Feature,
  target : Map[String, Json],
  on : @values.Vec3,
  n : @values.Vec3,
) -> @values.Plane? {
  for g in self.document.features {
    if g.id == f.id {
      break
    }
    if !g.suppressed &&
      !(g.kind
      is ("sketch"
      | "construction_plane"
      | "construction_axis"
      | "construction_point"
      | "box"
      | "cylinder"
      | "extrude"
      | "revolve"
      | "hole"
      | "fillet"
      | "chamfer"
      | "combine")) {
      return None
    }
  }
  guard target.get("certificate") is Some(Object(certificate)) &&
    text_in(certificate, "kind") is Some(kind) else {
    return None
  }
  let sketch = () => {
    match certificate.get("sketch") {
      Some(Number(id, ..)) =>
        match self.sketches.get(id.to_uint64()) {
          Some(Ok(solved)) => Some(solved.plane)
          _ => None
        }
      _ => None
    }
  }
  let (origin, x) = match kind {
    "box" => {
      let x = match certificate.get("axis") {
        Some(Number(0.0, ..)) => @values.vec3(0.0, 1.0, 0.0)
        _ => @values.vec3(1.0, 0.0, 0.0)
      }
      (@values.vec3(0.0, 0.0, 0.0), x)
    }
    "extrude_cap" => {
      guard sketch() is Some(plane) && self.outline_kept(certificate) else {
        return None
      }
      (plane.origin, plane.x)
    }
    "extrude_side" => {
      guard sketch() is Some(plane) else { return None }
      (plane.origin, plane.normal().cross(n))
    }
    _ => return None
  }
  guard x.dot(n).abs() <= 1.0e-9 else { return None }
  Some({ origin: origin + n.scale((on - origin).dot(n)), x, y: n.cross(x), })
}

///|
/// Whether a cap's sketch still has every curve around it, and no other that meets one of them.
fn Run::outline_kept(self : Run, certificate : Map[String, Json]) -> Bool {
  guard certificate.get("sketch") is Some(Number(id, ..)) &&
    self.sketches.get(id.to_uint64()) is Some(Ok(solved)) else {
    return false
  }
  let around : Set[String] = Set([])
  let mut lists = list_in(certificate, "outer")
  for hole in list_in(certificate, "holes") {
    guard hole is Array(ids) else { return false }
    lists = lists + ids
  }
  for id in lists {
    guard id is String(id) else { return false }
    around.insert(id)
  }
  let mut found = 0
  let ends : Set[Int32] = Set([])
  let others : Array[Int32] = []
  for c in solved.sketch.curves {
    if around.contains(c.id) {
      found += 1
      if c.kind.ends() is Some((a, b)) {
        ends.insert(a)
        ends.insert(b)
      }
    } else if !c.construction {
      if c.kind.ends() is Some((a, b)) {
        others.append([a, b])
      }
    }
  }
  found == around.length() && !others.any(p => ends.contains(p))
}

///|
/// The frame of a plane through `on`, from the plane alone, for a body that was never moved.
fn lineage_frame(on : @values.Vec3, n : @values.Vec3) -> @values.Plane? {
  let axes = [
    @values.vec3(1.0, 0.0, 0.0),
    @values.vec3(0.0, 1.0, 0.0),
    @values.vec3(0.0, 0.0, 1.0),
  ]
  for axis in axes {
    if axis.dot(n).abs() < 0.6 {
      let flat = axis - n.scale(axis.dot(n))
      let x = flat.scale(1.0 / flat.len())
      return Some({ origin: n.scale(on.dot(n)), x, y: n.cross(x), })
    }
  }
  None
}

///|
/// The frame of the flat face of a sheet's panel through `on`, facing along `n`: the flat
/// pattern's, where that panel is (`cap_frame` of `crates/doc/src/sheet_surface_convert.rs`).
/// `None` when no panel or several are there.
fn cap_frame(
  sheet : @sheetmetal.Sheet,
  on : @values.Vec3,
  n : @values.Vec3,
) -> @values.Plane? {
  let t = sheet.rule().thickness
  let folded = sheet.charts() catch { _ => return None }
  // The first panel's chart is the flat pattern's own.
  let flat = if sheet.is_unfolded() {
    return None
  } else {
    let made = sheet.unfold(feature="F0") catch { _ => return None }
    made.sheet.charts() catch {
      _ => return None
    }
  }
  guard flat.length() == folded.length() && flat.get(0) is Some(base) else {
    return None
  }
  let mut found : @values.Plane? = None
  for i, chart in folded {
    let deep = (on - chart.shift).dot(chart.z)
    let surface = deep.abs() <= OUTLINE_FIT && chart.z.dot(n) < -1.0 + 1.0e-9
    let far = (deep - t).abs() <= OUTLINE_FIT && chart.z.dot(n) > 1.0 - 1.0e-9
    if !(surface || far) {
      continue
    }
    guard found is None else { return None }
    // From the flat to the panel's own chart.
    let to = flat[i].inverse()
    let point = (x, y) => to.point(base.point(@values.vec3(x, y, 0.0)))
    let o = point(0.0, 0.0)
    let x = point(1.0, 0.0) - o
    let y = point(0.0, if surface { -1.0 } else { 1.0 }) - o
    let z = chart.z.scale(if surface { 0.0 } else { t })
    let lift = (p : @values.Vec3) => chart.x.scale(p.x) + chart.y.scale(p.y)
    found = Some({
      origin: chart.shift + (lift(o) + z),
      x: lift(x),
      y: lift(y),
    })
  }
  found
}

///|
/// Put the points of a link's curves, by their places in the sketch, where its edges are now.
fn Run::follow_link(
  self : Run,
  f : Feature,
  plane : @values.Plane,
  sketch : @sketch.Sketch,
  link : Map[String, Json],
  placed : Map[Int32, @values.Vec2],
) -> Unit? {
  if text_in(link, "kind") is Some("intersect") {
    return self.follow_cut(f, plane, sketch, link, placed)
  }
  if link.get("source") is Some(Object(source)) &&
    text_in(source, "type") is Some("vertex") {
    return self.vertex_stays(plane, sketch, link, source, placed)
  }
  guard text_in(link, "id") is Some(id) &&
    field(link, "placement") is None &&
    list_in(link, "omit_edges").is_empty() &&
    list_in(link, "sketch_placements").is_empty() &&
    link.get("source") is Some(Object(source)) &&
    self.followed(f, link) is Some(all) else {
    return None
  }
  let at = vector_in(source, "at") catch { _ => return None }
  let names = match text_in(source, "type") {
    Some("edge") =>
      match text_in(link, "edge_name") {
        Some(name) => [name]
        None => return None
      }
    _ => texts(link.get("curve_edges").unwrap_or(Json::array([]))).unwrap_or([])
  }
  let curves = []
  for i, curve in sketch.curves {
    if curve.link == Some(id) {
      curves.push(i)
    }
  }
  if names.is_empty() {
    // saved without its edges' names
    return edges_by_place(plane, sketch, curves, all, placed)
  }
  guard !curves.is_empty() &&
    curves.length() == names.length() &&
    all.length() == names.length() &&
    Set::from_array(names).length() == names.length() else {
    return None
  }
  for k, name in names {
    let (_, _, edge, by) = self.found_edge(f, name, at) catch {
      _ => return None
    }
    guard by.is_identity() &&
      all.any(one => physical_equal(one, edge)) &&
      sketch.curves.get(curves[k]) is Some(curve) &&
      linked_points(plane, edge, curve, sketch) is Some(points) else {
      return None
    }
    for entry in points {
      let (i, p) = entry
      match placed.get(i) {
        Some(q) => if !((p - q).len() <= SAME_POINT) { return None }
        None => placed[i] = p
      }
    }
  }
  Some(())
}

///|
/// `follow_link` for an outline saved without the names of its edges: as many edges as curves,
/// each curve's own by far the nearest to it.
fn edges_by_place(
  plane : @values.Plane,
  sketch : @sketch.Sketch,
  curves : Array[Int32],
  edges : Array[@brep.Edge],
  placed : Map[Int32, @values.Vec2],
) -> Unit? {
  guard !curves.is_empty() && curves.length() == edges.length() else {
    return None
  }
  let taken : Set[Int32] = Set([])
  for c in curves {
    guard sketch.curves.get(c) is Some(curve) else { return None }
    // a circle's size is not known to be the same one's
    guard !(curve.kind is Circle(..)) else { return None }
    // how far each edge would take the curve's points
    let mut best : (Double, Int32, Array[(Int32, @values.Vec2)])? = None
    let mut next = @double.infinity
    for k, edge in edges {
      guard linked_points(plane, edge, curve, sketch) is Some(points) else {
        continue
      }
      let mut far = 0.0
      for entry in points {
        guard sketch.points.get(entry.0) is Some(p) else { return None }
        far = fmax(far, (p.pos - entry.1).len())
      }
      match best {
        Some((d, _, _)) if d <= far => next = fmin(next, far)
        _ => {
          if best is Some((d, _, _)) {
            next = d
          }
          best = Some((far, k, points))
        }
      }
    }
    guard best is Some((d, k, points)) && 10.0 * d < next && !taken.contains(k) else {
      return None
    }
    taken.insert(k)
    for entry in points {
      let (i, p) = entry
      match placed.get(i) {
        Some(q) => if !((p - q).len() <= SAME_POINT) { return None }
        None => placed[i] = p
      }
    }
  }
  Some(())
}

///|
/// A corner a sketch holds that its body still has where it was.
fn Run::vertex_stays(
  self : Run,
  plane : @values.Plane,
  sketch : @sketch.Sketch,
  link : Map[String, Json],
  source : Map[String, Json],
  placed : Map[Int32, @values.Vec2],
) -> Unit? {
  let at = vector_in(source, "at") catch { _ => return None }
  guard text_in(link, "id") is Some(id) &&
    text_in(link, "kind") is Some("project") &&
    !is_on(link, "lost") &&
    field(link, "placement") is None &&
    text_in(source, "body") is Some(name) &&
    self.bodies.iter().find_first(b => b.name == name) is Some(body) &&
    !body.differs() &&
    body.shape.brep is Some(brep) &&
    brep.vertices.iter().any(v => (v.point - at).len() <= SAME_POINT) else {
    return None
  }
  let spot = plane.to_local(at)
  for i, p in sketch.points {
    if p.link == Some(id) {
      guard (p.pos - spot).len() <= OUTLINE_FIT else { return None }
      placed[i] = p.pos
    }
  }
  Some(())
}

///|
/// Where the points of `curve` are when it is the outline of `edge`, which has to be of the
/// same kind; a circle gets its size.
fn linked_points(
  plane : @values.Plane,
  edge : @brep.Edge,
  curve : @sketch.Curve,
  sketch : @sketch.Sketch,
) -> Array[(Int32, @values.Vec2)]? {
  let (from, to) = edge.interval
  let a = plane.to_local(curve_point(edge, from))
  let b = plane.to_local(curve_point(edge, to))
  match (curve.kind, edge.curve) {
    (Line(a=p, b=q), Line(..)) => {
      guard sketch.points.get(p) is Some(old_p) &&
        sketch.points.get(q) is Some(old_q) else {
        return None
      }
      // The same way round as it was.
      let was = old_q.pos - old_p.pos
      let along = b - a
      let turn = was.dot(along)
      guard turn.abs() > 0.9 * was.len() * along.len() && along.len() > 1.0e-6 else {
        return None
      }
      Some(if turn > 0.0 { [(p, a), (q, b)] } else { [(p, b), (q, a)] })
    }
    (Circle(c~, ..), Circle(frame~, radius~)) => {
      guard frame.x_axis.cross(frame.y_axis).cross(plane.normal()).len() <=
        1.0e-9 &&
        edge.vertices.0 == edge.vertices.1 else {
        return None
      }
      curve.kind = Circle(c~, r=radius)
      Some([(c, plane.to_local(frame.origin))])
    }
    (Arc(c~, a=p, b=q), Circle(frame~, ..)) => {
      guard frame.x_axis.cross(frame.y_axis).cross(plane.normal()).len() <=
        1.0e-9 &&
        edge.vertices.0 != edge.vertices.1 else {
        return None
      }
      let middle = plane.to_local(curve_point(edge, (from + to) / 2.0))
      let ccw = (middle - a).cross(b - middle) > 0.0
      let centre = (c, plane.to_local(frame.origin))
      Some(
        if ccw {
          [centre, (p, a), (q, b)]
        } else {
          [centre, (p, b), (q, a)]
        },
      )
    }
    _ => None
  }
}
