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
  changed : Bool,
) -> Solved? {
  guard solved.trouble is None && f.fields.get("sketch") is Some(Object(saved)) else {
    return None
  }
  // `Run::plane` has it on its face as that is now, or doesn't know where within the face's plane
  // it is: in a design that hasn't changed since, where it was saved.
  guard !at.stored || (!changed && !at.left && self.rests(f, solved.plane)) else {
    return None
  }
  let plane = solved.plane
  if self.without_lost_curves(f, saved, solved) is Some(next) {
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
/// Whether a sketch's face still lies in the plane it was saved in.
fn Run::rests(self : Run, f : Feature, saved : @values.Plane) -> Bool {
  guard f.fields.get("plane") is Some(Object(fields)) &&
    text_in(fields, "type") is Some("face") &&
    !is_on(fields, "centred") &&
    held_target(fields) is Some(target) else {
    return false
  }
  let lineage = target.get("certificate") is Some(Object(certificate)) &&
    text_in(certificate, "kind") is Some("lineage")
  let n = saved.normal()
  let found = self.held_faces(f, fields, saved)
  !found.is_empty() &&
  found.all(hit => {
    // (a sheet's panel is measured in its flat pattern)
    !(lineage && hit.body.shape.metal is Some(_)) &&
    flat_face(hit.face.surface) is Some((p, m)) &&
    m.cross(n).len() <= 1.0e-9 &&
    (p - saved.origin).dot(n).abs() <= OUTLINE_FIT
  })
}

///|
/// The middle of the area of the pieces of a face.
fn face_middle(found : Array[FoundFace]) -> @values.Vec3? {
  let mut area = 0.0
  let mut centre = @values.vec3_zero
  for hit in found {
    guard hit.brep.faces.search_by(g => physical_equal(g, hit.face)) is Some(i) else {
      return None
    }
    let (size, c) = @tess.face_centre(hit.brep, i) catch { _ => return None }
    area += size
    centre = centre + c.scale(size)
  }
  if area.is_finite() && area > 1.0e-10 {
    Some(centre.scale(1.0 / area))
  } else {
    None
  }
}

///|
/// Which way a flat face looks out of its body.
fn flat_facing(hit : FoundFace) -> @values.Vec3? {
  guard flat_face(hit.face.surface) is Some((_, m)) &&
    looks_out(hit.brep, hit.face) is Some(forward) else {
    return None
  }
  Some(if forward { m } else { -m })
}

///|
/// The saved plane of a pick on a face, as the face is now: measured in the frame the pick was
/// measured in, that of what made the face, which may shift within the face's plane as well.
/// None where that frame isn't known.
fn Run::plane_now(
  self : Run,
  f : Feature,
  fields : Map[String, Json],
  saved : @values.Plane,
) -> @values.Plane? {
  guard fields.get("anchor") is Some(Object(anchor)) &&
    anchor.get("target") is Some(Object(target)) else {
    return None
  }
  let kind = match target.get("certificate") {
    Some(Object(certificate)) => text_in(certificate, "kind")
    _ => None
  }
  let lineage = kind is Some("lineage")
  let before = saved.normal()
  let mut found = self.held_faces(f, fields, saved)
  let mut n = before
  if !found.is_empty() &&
    found.all(hit => {
      !(flat_facing(hit) is Some(m) &&
      m.dot(before) > 0.0 &&
      m.cross(before).len() <= 1.0e-9)
    }) {
    // It has tilted, or turned over: known by its whole name alone.
    guard kind is Some("lineage" | "box" | "extrude_side") &&
      text_in(target, "name") is Some(whole) else {
      return None
    }
    found = self.faces_named(f, whole, text_in(target, "body"))
    guard found is [first, ..] && flat_facing(first) is Some(m) else {
      return None
    }
    n = m
  }
  let tilted = n.dot(before) <= 0.0 || n.cross(before).len() > 1.0e-9
  guard found is [first, ..] && flat_face(first.face.surface) is Some((at, out)) else {
    return None
  }
  for hit in found {
    guard hit.body.name == first.body.name &&
      flat_face(hit.face.surface) is Some((p, m)) &&
      m.cross(out).len() <= 1.0e-9 &&
      (p - at).dot(out).abs() <= SAME_POINT &&
      looks_out(hit.brep, hit.face) is Some(forward) &&
      (if forward { m } else { -m }).dot(n) > 0.0 else {
      return None
    }
  }
  guard out.cross(n).len() <= 1.0e-9 else { return None }
  let off = (at - saved.origin).dot(n)
  guard anchor.get("coordinates") is Some(Array([Number(u, ..), Number(v, ..)])) &&
    anchor.get("x_axis") is Some(Array([Number(a, ..), Number(b, ..)])) else {
    return None
  }
  let centred = is_on(fields, "centred")
  // The middle of the face as it is now, on the face's plane.
  let seated = (plane : @values.Plane) => {
    if !centred {
      return Some(plane)
    }
    guard face_middle(found) is Some(centre) else { return None }
    let origin = centre - n.scale((centre - plane.origin).dot(n))
    if !tilted && (origin - saved.origin).len() <= OUTLINE_FIT {
      Some(saved)
    } else {
      Some({ ..plane, origin, })
    }
  }
  let measured = (o : @values.Vec3, x : @values.Vec3, y : @values.Vec3) => {
    (o + (x.scale(u) + y.scale(v)), x.scale(a) + y.scale(b))
  }
  let plain = !is_on(anchor, "old_kernel_frame") &&
    field(anchor, "placement") is None
  let metal = first.body.shape.metal
  if metal is Some(metal) && lineage {
    // A sheet's panel is measured as its flat pattern is, which moves within the panel too.
    guard metal.lost is None &&
      metal.altered is None &&
      !metal.moved &&
      field(anchor, "placement") is None else {
      return None
    }
    match cap_frame(metal.sheet, text_in(target, "name").unwrap_or(""), at, n) {
      Cap(frame) => {
        let (origin, x) = measured(frame.origin, frame.x, frame.y)
        return seated({ origin, x, y: n.cross(x), })
      }
      Side => ()
      Unsure => return None
    }
  }
  if lineage || kind is Some("imported") {
    // The frame is from the plane alone, or the surface's own: it can only go along the normal,
    // but where the body's own moves are in it.
    guard (lineage && !is_on(anchor, "moved_frame")) || self.stands(f, target) else {
      return None
    }
    if !tilted && off.abs() <= OUTLINE_FIT {
      // The anchor counts where the saved plane says otherwise.
      if plain &&
        lineage &&
        !is_on(anchor, "moved_frame") &&
        lineage_frame(at, n) is Some(frame) {
        let (origin, x) = measured(frame.origin, frame.x, frame.y)
        if (!centred && (origin - saved.origin).len() > OUTLINE_FIT) ||
          (x - saved.x).len() > 1.0e-9 {
          return seated({ origin, x, y: n.cross(x), })
        }
      }
      return seated(saved)
    }
    guard plain && lineage && lineage_frame(saved.origin, before) is Some(frame) else {
      return None
    }
    // It gives the plane that was saved, where the face was then.
    let (was, x) = measured(frame.origin, frame.x, frame.y)
    guard (centred || (was - saved.origin).len() <= OUTLINE_FIT) &&
      (x - saved.x).len() <= 1.0e-9 else {
      return None
    }
    if tilted {
      guard !is_on(anchor, "moved_frame") && lineage_frame(at, n) is Some(frame) else {
        return None
      }
      let (origin, x) = measured(frame.origin, frame.x, frame.y)
      return seated({ origin, x, y: n.cross(x), })
    }
    return seated({ ..saved, origin: saved.origin + n.scale(off), })
  }
  guard plain &&
    metal is None &&
    !is_on(anchor, "moved_frame") &&
    self.source_frame(f, target, at, n) is Some(frame) else {
    return None
  }
  let (origin, x) = measured(frame.origin, frame.x, frame.y)
  if tilted || (x - saved.x).len() > 1.0e-9 {
    return seated({ origin, x, y: n.cross(x), })
  }
  // As it was saved, but for what it moved by.
  let by = origin - saved.origin
  if by.len() <= OUTLINE_FIT {
    seated(saved)
  } else if (by - n.scale(off)).len() <= OUTLINE_FIT {
    seated({ ..saved, origin: saved.origin + n.scale(off), })
  } else {
    seated({ ..saved, origin, })
  }
}

///|
/// Whether the saved plane of a pick held by what made its face lies elsewhere than that puts it
/// now, in a design where it isn't certain (`plane_now`): it may have been saved after a change,
/// with the place from before.
fn Run::may_have_shifted(
  self : Run,
  f : Feature,
  fields : Map[String, Json],
  saved : @values.Plane,
) -> Bool {
  guard fields.get("anchor") is Some(Object(anchor)) &&
    anchor.get("target") is Some(Object(target)) &&
    target.get("certificate") is Some(Object(certificate)) &&
    text_in(certificate, "kind") is Some(kind) &&
    self.held_faces(f, fields, saved) is ([first, ..] as found) &&
    flat_face(first.face.surface) is Some((at, _)) &&
    anchor.get("coordinates") is Some(Array([Number(u, ..), Number(v, ..)])) else {
    return false
  }
  let n = saved.normal()
  let away = (o : @values.Vec3) => {
    let off = o - saved.origin
    (off - n.scale(off.dot(n))).len() > OUTLINE_FIT
  }
  let measured = (frame : @values.Plane) => {
    away(frame.origin + (frame.x.scale(u) + frame.y.scale(v)))
  }
  if is_on(fields, "centred") {
    return face_middle(found) is Some(centre) && away(centre)
  }
  match kind {
    "box" | "cylinder_cap" | "extrude_cap" | "extrude_side" | "shell_planar" =>
      match self.source_frame(f, target, at, n, unmoved=true) {
        Some(frame) => measured(frame)
        None => false
      }
    // A sheet's panel, whose flat pattern may no longer be what it was measured in.
    "lineage" if first.body.shape.metal is Some(metal) =>
      match
        cap_frame(metal.sheet, text_in(target, "name").unwrap_or(""), at, n) {
        Cap(frame) => measured(frame)
        Side => lineage_frame(at, n) is Some(frame) && measured(frame)
        Unsure => false
      }
    // From the plane alone, and with the body's own moves in it (`resolve_face_anchor_saved`).
    "lineage" if is_on(anchor, "moved_frame") =>
      !(lineage_frame(at, n) is Some(frame) && !measured(frame)) &&
      !(self.carried(f, target) is Some(by) &&
      by.inverse() is Some(back) &&
      back.vector(n).normalized() is Some(m) &&
      lineage_frame(back.point(at), m) is Some(frame) &&
      by.plane(frame) is Some(frame) &&
      !measured(frame))
    _ => false
  }
}

///|
/// What has moved the body `target` names between the step that made its face and `f`; None
/// where that isn't known, or a step may have lost what made the face.
fn Run::carried(
  self : Run,
  f : Feature,
  target : Map[String, Json],
) -> Placement? {
  let steps = self.document.features
  let place = (id : UInt64) => steps.search_by(g => g.id == id)
  guard text_in(target, "body") is Some(name) &&
    place(f.id) is Some(end) &&
    whole(target.get("origin_feature")) is Some(maker) &&
    place(maker) is Some(start) else {
    return None
  }
  let mine = Set([name])
  let mut any = false
  let mut all = Placement::identity()
  for i in end>..(start + 1) {
    let g = steps[i]
    let touched = self.feature_bodies.get(g.id).unwrap_or([])
    if g.suppressed || !(any || touched.any(b => mine.contains(b))) {
      continue
    }
    if g.kind is ("move" | "align" | "scale") {
      guard !any &&
        mine.length() == 1 &&
        g.component == f.component &&
        self.carries.iter().find_first(m => m.0 == i && m.1 == name)
        is Some((_, _, motion)) else {
        return None
      }
      all = all.times(motion)
      continue
    }
    guard g.kind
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
      | "shell"
      | "sweep"
      | "loft"
      | "combine"
      | "sphere"
      | "cone"
      | "torus"
      | "wedge"
      | "solid_sweep"
      | "pipe"
      | "coil"
      | "rib"
      | "emboss"
      | "thread"
      | "draft"
      | "split_face"
      | "offset_face"
      | "delete_face"
      | "dome"
      | "lip"
      | "tab_slot") else {
      return None
    }
    // What it took in may have come from anywhere.
    any = any || g.kind == "combine" || touched.length() > 1
    for
      b in touched +
      list_in(g.fields, "targets").filter_map(b => {
        if b is String(b) {
          Some(b)
        } else {
          None
        }
      }) {
      mine.insert(b)
    }
  }
  Some(all)
}

///|
/// Whether nothing has moved the body `target` names since what made its face.
fn Run::stands(self : Run, f : Feature, target : Map[String, Json]) -> Bool {
  self.carried(f, target) is Some(by) && by.is_identity()
}

///|
/// The frame of a face through `on` held by what made it, facing along `n`: a box's face, a
/// cylinder's cap, an extrude's cap or flat side, or one of those a shell kept or made inside
/// (`box_face_source`, `cylinder_plan`, `extrude_sources`, `map_planar_sources` of
/// `kernel-solidcore`), gone along with what moved, turned or scaled its body since. None for
/// others, and after steps that may move the body otherwise or lose what made the face; with
/// `unmoved` it is taken that those did nothing.
fn Run::source_frame(
  self : Run,
  f : Feature,
  target : Map[String, Json],
  on : @values.Vec3,
  n : @values.Vec3,
  unmoved~ : Bool = false,
) -> @values.Plane? {
  guard target.get("certificate") is Some(Object(certificate)) &&
    text_in(certificate, "kind") is Some(kind) else {
    return None
  }
  if kind == "shell_planar" {
    guard certificate.get("source") is Some(source) &&
      certificate.get("source_producer") is Some(maker) &&
      certificate.get("inner") is Some(inner) else {
      return None
    }
    let target = target.copy()
    target["certificate"] = source
    target["origin_feature"] = maker
    // Turned round about its x axis inside.
    let own = if inner is True { -n } else { n }
    guard !(source is Object({ "kind": String("shell_planar"), .. })) &&
      self.source_frame(f, target, on, own, unmoved~) is Some(frame) else {
      return None
    }
    return Some({ ..frame, y: n.cross(frame.x), })
  }
  let carried = self.carried(f, target)
  guard carried is Some(_) || unmoved else { return None }
  let by = carried.unwrap_or(Placement::identity())
  let out = n
  // A normal goes the way of its plane, also where the body is stretched.
  let across = @values.vec3(
    by.axis(0).dot(n),
    by.axis(1).dot(n),
    by.axis(2).dot(n),
  )
  guard by.inverse() is Some(back) && across.normalized() is Some(n) else {
    return None
  }
  let on = back.point(on)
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
    "cylinder_cap" => {
      guard whole(target.get("origin_feature")) is Some(id) &&
        self.document.feature(id) is Some({ kind: "cylinder", .. } as made) &&
        (Some((self.point(made.fields.get("base")), self.axis(made))) catch {
          _ => None
        })
        is Some((base, axis)) &&
        plane_from_normal(base, axis) is Some(plane) else {
        return None
      }
      (plane.origin, plane.x)
    }
    _ => return None
  }
  guard x.dot(n).abs() <= 1.0e-9 else { return None }
  let frame : @values.Plane = {
    origin: origin + n.scale((on - origin).dot(n)),
    x,
    y: n.cross(x),
  }
  if by.is_identity() {
    return Some(frame)
  }
  guard by.vector(frame.x).normalized() is Some(x) else { return None }
  Some({ origin: by.point(frame.origin), x, y: out.cross(x), })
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
/// How a flat face of a sheet's body is measured.
priv enum PanelFrame {
  /// As the flat pattern is, on a panel's face.
  Cap(@values.Plane)
  /// From its plane alone: the sheet's edge, or a bend laid flat.
  Side
  Unsure
}

///|
/// The frame of the flat face `name` of a sheet's body through `on`, facing along `n`: on a panel the
/// flat pattern's, where that panel is (`cap_frame` of
/// `crates/doc/src/sheet_surface_convert.rs`).
fn cap_frame(
  sheet : @sheetmetal.Sheet,
  name : String,
  on : @values.Vec3,
  n : @values.Vec3,
) -> PanelFrame {
  // A bend laid flat is no panel.
  guard !name.contains(":bend.") else { return Side }
  let t = sheet.rule().thickness
  let folded = sheet.charts() catch { _ => return Unsure }
  let made = if sheet.is_unfolded() {
    sheet
  } else {
    (sheet.unfold(feature="F0") catch { _ => return Unsure }).sheet
  }
  let flat = made.charts() catch { _ => return Unsure }
  let base = made.flat_origin() catch { _ => return Unsure }
  guard flat.length() == folded.length() else { return Unsure }
  let mut found : @values.Plane? = None
  for i, chart in folded {
    let deep = (on - chart.shift).dot(chart.z)
    let surface = deep.abs() <= OUTLINE_FIT && chart.z.dot(n) < -1.0 + 1.0e-9
    let far = (deep - t).abs() <= OUTLINE_FIT && chart.z.dot(n) > 1.0 - 1.0e-9
    if !(surface || far) {
      continue
    }
    // From the flat to the panel's own chart.
    let to = flat[i].inverse()
    let point = (x, y) => to.point(base.point(@values.vec3(x, y, 0.0)))
    let o = point(0.0, 0.0)
    let x = point(1.0, 0.0) - o
    let y = point(0.0, if surface { -1.0 } else { 1.0 }) - o
    let z = chart.z.scale(if surface { 0.0 } else { t })
    let lift = (p : @values.Vec3) => chart.x.scale(p.x) + chart.y.scale(p.y)
    let frame : @values.Plane = {
      origin: chart.shift + (lift(o) + z),
      x: lift(x),
      y: lift(y),
    }
    // Panels in one plane agree where the sheet lies flat.
    if found is Some(other) {
      guard other.origin.dist(frame.origin) <= OUTLINE_FIT &&
        other.x.dist(frame.x) <= 1.0e-9 &&
        other.y.dist(frame.y) <= 1.0e-9 else {
        return Unsure
      }
    } else {
      found = Some(frame)
    }
  }
  match found {
    Some(frame) => Cap(frame)
    None => Side
  }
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
    return self.follow_corner(plane, sketch, link, source, placed)
  }
  if link.get("source") is Some(Object(source)) &&
    text_in(source, "type") is Some("sketch_curve" | "sketch_point") {
    return self.follow_drawn(plane, sketch, link, source, placed)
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
  let by_name = (placed : Map[Int32, @values.Vec2]) => {
    self.edges_by_name(f, plane, sketch, curves, names, all, at, placed)
  }
  if !self.renamed_in_sheets(names) {
    return by_name(placed)
  }
  // Up to version 21 other edges had these names: where each curve was tells.
  let (named, lain) = (placed.copy(), placed.copy())
  let on = by_name(named)
  let took = if edges_by_place(plane, sketch, curves, all, lain) is Some(_) {
    if !(on is Some(_)) ||
      lain
      .iter()
      .any(x => !(named.get(x.0) is Some(q) && (q - x.1).len() <= SAME_POINT)) {
      say_of_pick("edge", names[0])
    }
    lain
  } else {
    guard on is Some(_) else { return None }
    say_of_pick("edge", names[0])
    named
  }
  for i, p in took {
    placed[i] = p
  }
  Some(())
}

///|
/// Whether a face of sheet metal here may have had another name up to version 21, which is in one
/// of `names`, of faces or edges.
fn Run::renamed_in_sheets(self : Run, names : Array[String]) -> Bool {
  let makers = self.makers()
  let sides = []
  for name in names {
    for way in ways_to_split(strip_edge_number(name)) {
      sides.push(way.0)
      sides.push(way.1)
    }
    if !name.contains("|") {
      sides.push(name)
    }
  }
  self.bodies.any(body => {
    body.shape.metal is Some(_) &&
    body.shape.faces.any(face => {
      sides.any(side => side != "" && makers.may_have_been(face, side))
    })
  })
}

///|
/// `follow_link` for an outline saved with the names of its edges.
fn Run::edges_by_name(
  self : Run,
  f : Feature,
  plane : @values.Plane,
  sketch : @sketch.Sketch,
  curves : Array[Int32],
  names : Array[String],
  all : Array[@brep.Edge],
  at : @values.Vec3,
  placed : Map[Int32, @values.Vec2],
) -> Unit? {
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
/// Put a point a sketch holds of a body's corner where that corner is now.
fn Run::follow_corner(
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
    corner_meant(body.shape, brep, text_in(link, "vertex_name"), at)
    is Some(corner) else {
    return None
  }
  if text_in(link, "vertex_name") is None &&
    (corner - at).len() > fmax(exact_size(brep) * 2.0e-3, 1.0e-3) {
    self.notes.push(
      "projected vertex of \{name} was re-found on the nearest geometry",
    )
  }
  let spot = plane.to_local(corner)
  for i, p in sketch.points {
    if p.link == Some(id) {
      if placed.get(i) is Some(q) && !((q - spot).len() <= SAME_POINT) {
        return None
      }
      placed[i] = spot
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
