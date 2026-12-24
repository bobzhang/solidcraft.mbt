// Bodies split in two. Ported from the Split arm of `eval_feature_kind`, `half_traced`,
// `split_by_plane_traced`, `split_body_by_plane`, `split_side_lumps`,
// `put_named_split_piece_first`, `finish_split` and `sketch_line_plane` of
// `crates/doc/src/eval.rs`, `half_space` of `crates/kernel-solidcore/src/ops.rs` and
// `axis_squared_axes` of `solidcore/crates/cad-geom/src/affine.rs`.
//
// A body is split by a plane, by a straight line of a sketch or by a flat face of a solid. Curved
// faces, chains of curves and surface bodies as tools are `NotCovered`.

///|
/// `plane` with the parts of its axes below rounding along a world axis dropped.
fn square_to_axes(plane : @values.Plane) -> @values.Plane {
  let clean = (v : @values.Vec3) => {
    let c = (a : Double) => if a.abs() < 1.0e-12 { 0.0 } else { a }
    @geom.vector_unit(@values.vec3(c(v.x), c(v.y), c(v.z)))
  }
  if plane.x.is_finite() &&
    plane.y.is_finite() &&
    clean(plane.x) is Some(x) &&
    clean(plane.y) is Some(y) &&
    @geom.vector_unit(x.cross(y)) is Some(_) {
    { origin: plane.origin, x, y, }
  } else {
    plane
  }
}

///|
/// The part of a body on one side of `plane`, nothing when none is there. `section` names the
/// face it gets in the plane.
fn Run::half(
  self : Run,
  f : Feature,
  body : Body,
  plane : @values.Plane,
  positive : Bool,
  section : Array[String],
) -> Shape raise Failure {
  let shape = body.shape
  guard shape.brep is Some(brep) else {
    raise NotCovered("`\{body.name}`, which this step works on,")
  }
  let box = outer_box(brep)
  guard box.lo.is_finite() && box.hi.is_finite() else {
    raise NotCovered("splitting a body of such surfaces")
  }
  // The heights of the box's corners tell a body wholly on one side.
  let mut low = @double.infinity
  let mut high = @double.neg_infinity
  for x in [box.lo.x, box.hi.x] {
    for y in [box.lo.y, box.hi.y] {
      for z in [box.lo.z, box.hi.z] {
        let level = plane.height(@values.vec3(x, y, z))
        low = fmin(low, level)
        high = fmax(high, level)
      }
    }
  }
  let size = box.size()
  let tol = 1.0e-9 * (1.0 + size)
  match (low >= -tol, high <= tol) {
    (true, false) => return if positive { shape } else { nothing }
    (false, true) => return if positive { nothing } else { shape }
    _ => ()
  }
  let center = (box.lo + box.hi).scale(0.5)
  let reach = (size + (plane.origin - center).len()) * 2.0 + size
  let c = plane.to_local(center)
  let square : @values.Region2 = {
    outer: @values.Loop2::polygon([
      @values.vec2(c.x - reach, c.y - reach),
      @values.vec2(c.x + reach, c.y - reach),
      @values.vec2(c.x + reach, c.y + reach),
      @values.vec2(c.x - reach, c.y + reach),
    ]),
    holes: [],
  }
  let (lo, hi) = if positive { (0.0, reach) } else { (-reach, 0.0) }
  let made = @extrude.extrude_region(plane, square, lo, hi) catch {
    e => raise extrude_failure(e)
  }
  // The box's cap in the plane: its start cap on the positive side, its end cap on the other.
  let roles = made.origins.map(origin => {
    match origin {
      StartCap if positive => section
      EndCap if !positive => section
      _ => []
    }
  })
  let tool : Operand = {
    brep: made.brep,
    names: made_names(roles, f.id),
    key: "half|\{plane_key(plane)}|\{positive}|\{bits(reach)}|\{vec_key(center)}|\{section.length()}",
  }
  self.after_boolean(f, body.name, shape, tool, Intersect)
}

///|
/// The plane through a straight line of a sketch, along the sketch's normal.
fn Run::sketch_line_plane(
  self : Run,
  f : Feature,
  sketch : UInt64,
  id : String,
) -> @values.Plane raise Failure {
  let ss = self.sketch_for(f, sketch)
  guard ss.sketch.curve_index(id) is Some(i) &&
    ss.sketch.curves.get(i) is Some(curve) else {
    raise Unknown("curve `\{id}`")
  }
  guard curve.kind is Line(..) &&
    @sketch.line_or_arc_seg(ss.sketch, i) is Some(Line(a~, b~)) else {
    raise NotCovered("splitting along curves")
  }
  let (a, b) = (ss.plane.to_world(a), ss.plane.to_world(b))
  guard (b - a).normalized() is Some(x) else {
    raise Invalid("`\{id}` has no length")
  }
  { origin: a, x, y: ss.plane.normal(), }
}

///|
/// The flat face of a body a split's tool picks, as a plane that faces out of the body.
fn Run::split_face(
  self : Run,
  f : Feature,
  tool : Map[String, Json],
) -> @values.Plane raise Failure {
  let fields : Map[String, Json] = {
    "at": tool.get("point").unwrap_or(Json::null()),
  }
  if text_in(tool, "body") is Some(body) {
    if self.find(body) is None {
      raise Unknown("body `\{body}`")
    }
    fields["body"] = Json::string(body)
  }
  guard f.names("face_names").get(0) is Some(name) && name != "" else {
    raise NotCovered("splitting by a face picked without a name")
  }
  fields["name"] = Json::string(name)
  let hit = self.found_face(f, fields)
  guard flat_side(hit.face.surface) is Some((point, normal)) else {
    raise NotCovered("splitting by a curved face")
  }
  let q = hit.at - normal.scale((hit.at - point).dot(normal))
  // Which way is out, told at the pick where it still lies on the face. A sheet has no inside:
  // its face looks the way its shell has it.
  let out = if hit.body.is_surface() {
    match hit.brep.shells[:] {
      [Faces(faces=[one], ..)] => if one.forward { normal } else { -normal }
      _ => raise NotCovered("splitting by one face of a surface of several")
    }
  } else if enters(hit.brep, q, -normal) {
    normal
  } else if enters(hit.brep, q, normal) {
    -normal
  } else {
    raise NotCovered("splitting by a face its pick has left")
  }
  guard @geom.directed_unit(hit.by.vector(out)) is Some(n) &&
    plane_from_normal(hit.by.point(q), n) is Some(plane) else {
    raise Invalid("degenerate face")
  }
  plane
}

///|
fn Run::split_step(self : Run, f : Feature) -> Unit raise Failure {
  let name = f.text("body", "")
  guard self.find(name) is Some(at) else { raise Unknown("body `\{name}`") }
  for
    other in [
      "plane_trim", "tool_faces", "tool_bodies", "tool_body_features", "curves",
    ] {
    match field(f.fields, other) {
      None | Some(Array([])) => ()
      _ => raise NotCovered("a split with `\{other}`")
    }
  }
  let body = self.bodies[at]
  if self.world(body) != self.document.component_transform(f.component) {
    raise NotCovered("splitting a body of another component")
  }
  if self.document.root.get("body_offsets") is Some(Object(offsets)) &&
    !offsets.is_empty() {
    raise NotCovered("splitting `\{name}`")
  }
  // A face's surface puts the side behind it first and leaves the cut without a name of its
  // own; a plane puts the side its normal points to first.
  let mut by_face = false
  let (plane, tool) = match
    (
      field(f.fields, "sketch"),
      field(f.fields, "line"),
      field(f.fields, "tool"),
    ) {
    (Some(sketch), Some(String(line)), _) => {
      if f.fields.get("extend") is Some(False) {
        raise NotCovered("a split along a line that ends in the body")
      }
      guard whole(Some(sketch)) is Some(sketch) else {
        raise Invalid("damaged design: `sketch` is not a sketch")
      }
      (
        self.sketch_line_plane(f, sketch, line),
        "the plane through the sketch line",
      )
    }
    (Some(_), _, _) =>
      raise Invalid("a sketch tool needs its line or its curves")
    (None, Some(_), _) => raise Invalid("a sketch curve tool needs its sketch")
    (None, None, Some(Object(tool))) => {
      if f.text("tool_sheet", "extended") != "extended" {
        raise NotCovered("a split by faces as they are")
      }
      by_face = !is_on(f.fields, "tool_plane")
      (self.split_face(f, tool), "the plane of the tool face")
    }
    (None, None, Some(_)) =>
      raise Invalid("damaged design: `tool` is not a face")
    (None, None, None) => {
      let seat = self.plane(f, f.fields.get("plane"), 0)
      if seat.left {
        raise NotCovered("splitting by the plane of a face that has moved")
      }
      (seat.plane, "the splitting plane")
    }
  }
  let plane = if by_face { plane } else { square_to_axes(plane) }
  let sides = [true, false].map(positive => {
    self.half(
      f,
      body,
      plane,
      positive != by_face,
      if by_face {
        []
      } else {
        ["section"]
      },
    )
  })
  guard sides is [first, second] &&
    first.brep is Some(_) &&
    second.brep is Some(_) else {
    raise Invalid(
      if by_face {
        "the tool does not split the body"
      } else {
        "\{tool} does not cut `\{name}`: the whole body is on one side of it, so there is nothing to split off"
      },
    )
  }
  // A side in more pieces than the body had is one body for each.
  let had = {
    let n = before_regions(body.shape)
    if n > 1 {
      n
    } else {
      1
    }
  }
  let parts = []
  let further = []
  for which, side in sides {
    guard side.brep is Some(brep) else { continue }
    if material_regions(brep) <= had {
      parts.push({ shape: side, side: which, made: None, })
      continue
    }
    if by_face {
      raise NotCovered("a split by a face that leaves more than two pieces")
    }
    let lumps = @boolean.lumps(brep) catch {
      _ => raise NotCovered("a split that leaves a side in pieces")
    }
    let pieces = lumps.mapi((k, lump) => {
      let shape = self.one("split|\{side.revision}|\{k}", () => {
        let faces = []
        for at in lump.faces {
          guard side.faces.get(at) is Some(name) else {
            raise Failure::NotCovered("a split that leaves a side in pieces")
          }
          faces.push(name)
        }
        Shape::new(Some(lump.brep), faces)
      })
      ({ shape, side: which, made: Some(self.made_between(shape, f)), } : Part)
    })
    in_order(pieces)
    parts.push(pieces[0])
    further.append(pieces[1:].to_owned())
  }
  parts.append(further)
  // Without `keep_name_at` the pieces of a side are named by their faces (`order_pieces`); older
  // designs have them as the kernel lists them.
  let older = is_on(f.fields, "shell_piece_order")
  let mut unknown = parts.map(p => {
    older &&
    parts.any(q => p.side == q.side && !physical_equal(p.shape, q.shape))
  })
  if field(f.fields, "keep_name_at") is Some(_) {
    let point = vector_in(f.fields, "keep_name_at")
    let mut held = None
    for k, part in parts {
      guard part.shape.brep is Some(brep) else { continue }
      // On the skin, either side of it may be read; then the pieces can't be told apart.
      let step = skin_step(brep)
      let around = [point]
      for d in [@values.vec3_x, @values.vec3_y, @values.vec3_z] {
        around.push(point + d.scale(step))
        around.push(point - d.scale(step))
      }
      let inside = @boolean.contains(brep, around[:]) catch {
        e =>
          raise NotCovered(
            "telling which piece of a split keeps its name (\{e.message()})",
          )
      }
      if inside.all(x => x) {
        held = Some(k)
      } else if inside.any(x => x) {
        raise NotCovered("telling which piece of a split keeps its name")
      }
    }
    guard held is Some(k) else {
      raise Invalid(
        "keep_name_at is outside every split piece; choose a point on the piece that should keep the name",
      )
    }
    unknown = unknown_names(parts, k)
    let first = parts.remove(k)
    parts.insert(0, first)
  }
  self.finish_split(
    f,
    at,
    parts.map(p => p.shape),
    parts.map(p => p.side),
    unknown,
  )
}

///|
/// A piece of a split body.
priv struct Part {
  shape : Shape
  side : Int32
  /// For one of several pieces of a side: the places in the timeline of the first and the last
  /// feature with a face on it.
  made : (Int32, Int32)?
}

///|
/// The first and the last feature, by their places, with a face on a piece step `f` cut off.
/// Where a face doesn't say what made it, all of them may have.
fn Run::made_between(self : Run, shape : Shape, f : Feature) -> (Int32, Int32) {
  let mut first = self.at
  let mut last = -1
  for face in shape.faces {
    for name in [face.name, ..face.synonyms, ..face.aliases] {
      match maker_of(name) {
        Some(id) if id == f.id => ()
        Some(id) if self.document.index.get(id) is Some(at) => {
          first = if at < first { at } else { first }
          last = if at > last { at } else { last }
        }
        _ => return (0, self.at)
      }
    }
  }
  if last < 0 {
    (0, self.at)
  } else {
    (first, last)
  }
}

///|
/// The feature a face's name starts with.
fn maker_of(name : String) -> UInt64? {
  guard name.has_prefix("F") && name.find(":") is Some(end) else { return None }
  try @string.parse_uint64(name[1:end]) catch {
    _ => None
  } noraise {
    id => Some(id)
  }
}

///|
/// Puts the pieces of one side in SolidCraft's order. It takes them as its kernel lists them,
/// which follows the kernel's lists of faces and edges; those grow with each step. So a piece
/// all of whose faces are older than another's comes first. Where two pieces were made over the
/// same time the order isn't known (`Part::vies`).
fn in_order(pieces : Array[Part]) -> Unit {
  let sorted = pieces.mapi((k, p) => (p.made.unwrap_or((0, 0)), k, p))
  sorted.sort_by((a, b) => {
    let c = a.0.0.compare(b.0.0)
    if c != 0 {
      return c
    }
    let c = a.0.1.compare(b.0.1)
    if c != 0 {
      c
    } else {
      a.1.compare(b.1)
    }
  })
  for k, one in sorted {
    pieces[k] = one.2
  }
}

///|
/// Whether two pieces of one side were made over the same time, so that either may come first.
fn Part::vies(self : Part, other : Part) -> Bool {
  guard self.made is Some((a, b)) && other.made is Some((c, d)) else {
    return false
  }
  self.side == other.side &&
  !physical_equal(self.shape, other.shape) &&
  a <= d &&
  c <= b
}

///|
/// Which pieces have names that hang on an order not known, when piece `held` is put first.
/// The answer is in the new order.
fn unknown_names(parts : Array[Part], held : Int32) -> Array[Bool] {
  let one = parts[held]
  let rest = parts.mapi((k, p) => (k, p)).filter(p => p.0 != held).map(p => p.1)
  // Whether the piece held was the first of its side: the first of the other side comes right
  // after the first of this one.
  let first = parts.search_by(p => p.side == one.side)
  let loose = parts.any(p => {
    one.vies(p) &&
    (first == Some(held) || (first is Some(k) && parts[k].vies(one)))
  })
  let shifts = loose &&
    (one.side == 0 || parts.filter(p => p.side == 0).length() > 1)
  [false, ..rest.map(p => shifts || rest.any(q => p.vies(q)))]
}

///|
/// Body `at` as its first part, and a new body for each other part. `sides` are those of the
/// tool the parts are on, `unknown` tells the parts that may have each other's names.
fn Run::finish_split(
  self : Run,
  f : Feature,
  at : Int32,
  parts : Array[Shape],
  sides : Array[Int32],
  unknown : Array[Bool],
) -> Unit {
  let whole = self.bodies[at]
  let taken = self.names()
  let first = parts[0]
  let why = "\{f.name} left a side of `\{whole.name}` in pieces, and which of them SolidCraft gives this name can't be told yet."
  self.change(at, first)
  if unknown.get(0) == Some(true) {
    self.bodies[at] = { ..self.bodies[at], name_note: Some(why), }
  }
  for k in 1..<parts.length() {
    let mut name = match f.body_names.get(k - 1) {
      Some(n) if !n.trim().is_empty() && !taken.contains(n) => n
      _ => "\{whole.name} (\{k})"
    }
    while taken.contains(name) {
      name = name + "'"
    }
    taken.insert(name)
    self.add(
      f,
      name,
      parts[k],
      component=whole.component,
      not_final=whole.missing(),
      name_note=if unknown.get(k) == Some(true) { Some(why) } else { None },
    )
  }
  // The pieces of one side are a family, whose names `order_pieces` hands out.
  if field(f.fields, "keep_name_at") is None {
    let base = self.bodies.length() - parts.length()
    for side in [0, 1] {
      let members = []
      for k, own in sides {
        if own == side {
          let b = self.bodies[if k == 0 { at } else { base + k }]
          members.push((b.name, b.shape.revision))
        }
      }
      if members.length() > 1 {
        self.families.push({ members, cut: false, })
      }
    }
  }
}
