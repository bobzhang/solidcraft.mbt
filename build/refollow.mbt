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
    text_in(fields, "name") is Some(name) &&
    fields.get("anchor") is Some(Object(anchor)) &&
    anchor.get("target") is Some(Object(target)) else {
    return None
  }
  let found = self.faces_named(f, name, text_in(target, "body"))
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
  let lineage = target.get("certificate")
    is Some(Object({ "kind": String("lineage"), .. }))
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
  // It moved along its normal. A face held by its name has its frame from its plane alone.
  guard lineage &&
    !is_on(anchor, "moved_frame") &&
    !is_on(anchor, "old_kernel_frame") &&
    field(anchor, "placement") is None else {
    return None
  }
  // It has to give the plane that was saved, where the face was then.
  guard lineage_frame(saved.origin, n) is Some(frame) else { return None }
  let (was, x) = measured(frame.origin, frame.x, frame.y)
  guard (was - saved.origin).len() <= OUTLINE_FIT &&
    (x - saved.x).len() <= 1.0e-9 else {
    return None
  }
  Some({ ..saved, origin: saved.origin + n.scale(off), })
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
