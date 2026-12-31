// Surfaces: patches, extruded and revolved sheets, and what thickens, moves, trims, extends and
// sews them. Ported from `crates/doc/src/eval_surface.rs` (the arms of these features,
// `sheet_chains`, `curve_chains`, `mutual_trim`, `shown_from`), `ChainRoles` of
// `crates/doc/src/lineage.rs` and the rules for surface bodies of `apply_traced_with` of
// `crates/doc/src/eval.rs`; the geometry is `surfaces`'s.
//
// Patches of a loop of edges, sheets extruded to an object or with a taper, trims by curves or
// between more than two sheets, and extensions that grow the body they reach are `NotCovered`.

///|
/// What `surfaces` refuses, as this package says it.
fn sheet_failure(e : @surfaces.SurfacesError, doing : String) -> Failure {
  match e {
    Refused(why) => refused(why)
    Unfit(why) => Invalid(why)
    NotCovered(why) | Broken(why) => NotCovered("\{doing}: \{why}")
  }
}

///|
/// Whether the body is a surface: its record holds no material, or it stays a surface though
/// it closes.
pub fn Body::is_surface(self : Body) -> Bool {
  self.shape.brep is Some(brep) && (self.sheet || material_regions(brep) == 0)
}

///|
fn keyed(numbers : Array[Int32]) -> String {
  numbers.map(n => n.to_string()).join(",")
}

///|
/// The unqualified names of faces made from those of `sources`.
fn history_names(
  faces : Array[@brep.FaceHistory],
  sources : Array[Shape],
  feature : UInt64,
) -> Array[FaceName] {
  let edges = sources.map(s => {
    match s.brep {
      Some(brep) => {
        let former = former_edge_names(brep, s.faces)
        edge_names(brep, s.faces).mapi((e, name) => (name, former[e]))
      }
      None => []
    }
  })
  faces.mapi((i, from) => {
    let names : Array[FaceName] = []
    for origin in from.origins {
      let name = match origin {
        Face(operand~, face~) =>
          sources.get(operand).bind(s => s.faces.get(face))
        Offset(operand~, face~) =>
          match sources.get(operand).bind(s => s.faces.get(face)) {
            Some(n) =>
              Some(
                made_from(n.name, n.before(), n.verified, n => {
                  "F\{feature}:inner(\{n})"
                }),
              )
            None => None
          }
        Edge(operand~, edge~) =>
          match edges.get(operand).bind(e => e.get(edge)) {
            Some((n, former)) =>
              Some(made_from(n, former, true, n => "F\{feature}:blend(\{n})"))
            None => None
          }
        _ => None
      }
      if name is Some(name) && !names.any(m => m.name == name.name) {
        names.push(name)
      }
    }
    merged(names).unwrap_or(FaceName::unverified("F\{feature}:face:\{i}"))
  })
}

///|
/// The shape of the body `body` made from `sources`, its faces' names told apart.
fn Run::remade(
  self : Run,
  f : Feature,
  body : String,
  made : @surfaces.Made,
  sources : Array[Shape],
) -> Shape {
  let names = history_names(made.faces, sources, f.id)
  let named = derived_names(
    names.mapi((i, _) => [(0, i)]),
    [names],
    adjacent_faces(made.body),
    () => face_middles(made.body),
    self.document.format >= 29,
    f.id,
  )
  Shape::new(
    Some(made.body),
    self.names_in(body, named),
    said=made.notes.join("; "),
  )
}

///|
/// The curves `ids` of a sketch, chained end to end (`curve_chains`).
fn curve_chains(
  ss : Solved,
  ids : Array[String],
) -> Array[Array[@values.Seg2]] raise Failure {
  if ids.length() > 1000 {
    raise Failure::Invalid("at most 1000 curves")
  }
  let pieces = []
  for id in ids {
    guard ss.sketch.curve_index(id) is Some(i) else {
      if ss.sketch.wires.any(w => w.id == id) {
        raise Failure::NotCovered("a sheet from a 3D curve")
      }
      raise Failure::Unknown("curve `\{id}`")
    }
    let segs = drawn_pieces(ss.sketch, i)
    if !segs.is_empty() {
      pieces.push(segs)
    }
  }
  let near = (p : @values.Vec2, q : @values.Vec2) => p.dist(q) <= 1.0e-6
  let ends = (chain : Array[@values.Seg2]) => {
    match chain {
      [first, .., last] => Some((first.start(), last.end()))
      [only] => Some((only.start(), only.end()))
      [] => None
    }
  }
  let chains = []
  while !pieces.is_empty() {
    let mut chain = pieces.remove(0)
    while ends(chain) is Some((head, tail)) && !near(head, tail) {
      let next = pieces.search_by(p => {
        ends(p) is Some((s, e)) &&
        (near(s, tail) || near(e, tail) || near(s, head) || near(e, head))
      })
      guard next is Some(i) else { break }
      let p = pieces.remove(i)
      guard ends(p) is Some((s, e)) else { continue }
      let back = p.rev().map(seg => seg.reversed())
      chain = if near(s, tail) {
        [..chain, ..p]
      } else if near(e, tail) {
        [..chain, ..back]
      } else if near(e, head) {
        [..p, ..chain]
      } else {
        [..back, ..chain]
      }
    }
    chains.push(chain)
  }
  chains
}

///|
/// What a surface feature sweeps: the outlines of its profiles, then its curves
/// (`sheet_chains`).
fn Run::sheet_chains(
  self : Run,
  f : Feature,
  ss : Solved,
) -> Array[Array[@values.Seg2]] raise Failure {
  let chains = []
  if field(f.fields, "profiles") is Some(json) {
    let notes = []
    let picks = select_profiles(ss, Pick::read(Some(json), 0), notes)
    self.notes.append(notes)
    for region in @regions.merge_regions(picks) {
      for l in loops_of(region) {
        chains.push(l.segs)
      }
    }
  }
  chains.append(curve_chains(ss, f.names("curves")))
  if chains.is_empty() {
    raise Failure::Invalid("pick the profiles or curves")
  }
  chains
}

///|
/// A sheet from chains of a sketch's segments: each wall is named after the curves its
/// segments lie on.
fn chain_tool(
  ss : Solved,
  chains : Array[Array[@values.Seg2]],
  made : @surfaces.Made,
) -> Tool {
  let segments = chains.flatten()
  let roles = made.faces.map(from => {
    let roles = []
    for origin in from.origins {
      // One unknown piece leaves the face unknown.
      guard origin is Profile(segment~) &&
        segments.get(segment) is Some(seg) &&
        ss.curves.find_along(seg) is Some(id) else {
        return []
      }
      let role = "side:\{id}"
      if !roles.contains(role) {
        roles.push(role)
      }
    }
    roles
  })
  { brep: made.body, roles, prism: None, }
}

///|
/// Which pieces of a profile are of one free-form curve.
fn one_curve_of(ss : Solved) -> (@values.Seg2, @values.Seg2) -> Bool {
  (a, b) => {
    ss.curves.find_free_form(a) is Some(x) &&
    ss.curves.find_free_form(b) is Some(y) &&
    x == y
  }
}

///|
/// Adds the new surface bodies `tools`.
fn Run::add_sheets(
  self : Run,
  f : Feature,
  key : String,
  tools : Array[Tool],
) -> Unit raise Failure {
  let had = self.bodies.length()
  let operands = tools.mapi((k, t) => {
    brep: t.brep,
    names: made_names(t.roles, f.id),
    key: "\{key}|\{k}",
    trace: None,
  })
  self.apply_operands(f, operands, "new_body", [], k => self.new_name(f, k))
  |> ignore
  if is_on(f.fields, "stays_surface") {
    for i in had..<self.bodies.length() {
      self.bodies[i] = { ..self.bodies[i], sheet: true, }
    }
  }
  if f.kind == "surface_loft" {
    let made = self.bodies[had:].to_owned().map(b => b.name)
    self.sources[f.id] = Sheets(
      operands,
      made,
      is_on(f.fields, "stays_surface"),
    )
  }
}

///|
fn Run::patch_step(self : Run, f : Feature) -> Unit raise Failure {
  if !list_in(f.fields, "edges").is_empty() {
    self.edge_patch_step(f)
    return
  }
  guard whole(f.fields.get("sketch")) is Some(id) else {
    raise Failure::Invalid(
      "a patch needs a sketch region, a 3D sketch loop, or a loop of edges",
    )
  }
  let ss = self.sketch_for(f, id, own=true)
  let picked = match field(f.fields, "profiles") {
    Some(json) => json
    None => { "type": "all" }
  }
  let loops = list_in(f.fields, "profiles_3d").map(json => {
    match whole_number(Some(json)) {
      Some(i) => i
      None =>
        raise Failure::Invalid("damaged design: a 3D profile is no number")
    }
  })
  let only_loops = picked
    is Object({ "type": String("indices"), "indices": Array([]), .. })
  let regions = if only_loops {
    []
  } else {
    let notes = []
    let picks = select_profiles(ss, Pick::read(Some(picked), 0), notes)
    self.notes.append(notes)
    @regions.merge_regions(picks).map(region => (ss.plane, region))
  }
  let key = "patch|\{f.id}|\{ss.revision}|\{plane_key(ss.plane)}|\{picked.stringify()}|\{keyed(loops)}"
  guard self.keep(key, () => {
      let regions = regions.copy()
      if !loops.is_empty() {
        let flat = space_profiles(ss.sketch, ss.plane)
        for i in loops {
          guard flat.get(i) is Some(p) else {
            raise Failure::Invalid("sketch F\{id} has no 3D profile \{i}")
          }
          regions.push((p.plane, p.region))
        }
      }
      Tools(
        regions.map(entry => {
          let made = @surfaces.patch(entry.0, entry.1) catch {
            e => raise sheet_failure(e, "a patch")
          }
          {
            brep: made.body,
            roles: made.faces.mapi((k, _) => ["face:\{k}"]),
            prism: None,
          }
        }),
      )
    })
    is Tools(tools) else {
    return
  }
  if tools.is_empty() {
    raise Failure::Invalid(
      "a patch needs a sketch region, a 3D sketch loop, or a loop of edges",
    )
  }
  self.add_sheets(f, key, tools)
  self.note_old_patch(f, ss, loops)
}

///|
fn Run::surface_extrude_step(self : Run, f : Feature) -> Unit raise Failure {
  let ss = self.profile_sketch(f)
  guard field(f.fields, "extent") is Some(Object(saved)) else {
    raise Failure::Invalid(
      "damaged design: `extent` is not an extrude's extent",
    )
  }
  if is_on(saved, "through_all") ||
    is_on(saved, "through_all2") ||
    field(saved, "to2") is Some(_) ||
    field(saved, "from") is Some(_) ||
    is_on(saved, "symmetric_offset") {
    raise Failure::Invalid(
      "not supported yet: a surface extrude through all, from an object, or with symmetric offset",
    )
  }
  if is_on(saved, "to_next") {
    raise Failure::Invalid(
      "a surface extrude saves To Next as `to_next` on the feature, not in its extent",
    )
  }
  if field(saved, "taper2") is Some(_) {
    raise Failure::Invalid(
      "not supported yet: a second taper (`taper2`) on a surface extrude",
    )
  }
  if is_on(f.fields, "to_next") || field(saved, "to") is Some(_) {
    raise Failure::NotCovered("a surface extrude to an object")
  }
  let extent = Extent::read(Some(Json::object(saved)), self.document.format)
  if extent.beyond is Some(what) {
    raise Failure::NotCovered(what)
  }
  let off = match extent.start_offset {
    Some(e) => self.document.val(e, Length)
    None => 0.0
  }
  if extent.taper is Some(e) && self.document.val(e, Angle) != 0.0 {
    raise Failure::NotCovered("a surface extrude with a taper")
  }
  let chains = self.sheet_chains(f, ss)
  let d = self.document.val(extent.distance, Length)
  let (a, b) = self.document.sides(extent, d, extent.direction, None)
  let (a, b) = (a + off, b + off)
  let whole = is_on(f.fields, "whole_curves")
  let key = "sheet|\{f.id}|\{ss.revision}|\{plane_key(ss.plane)}|\{picks_key(f)}|\{bits(a)}|\{bits(b)}|\{whole}"
  guard self.keep(key, () => {
      let made = try {
        if whole {
          @surfaces.extrude_sheet(
            ss.plane,
            chains,
            a,
            b,
            one_curve=one_curve_of(ss),
          )
        } else {
          @surfaces.extrude_sheet(ss.plane, chains, a, b)
        }
      } catch {
        e => raise sheet_failure(e, "a surface extrude")
      }
      Tools([chain_tool(ss, chains, made)])
    })
    is Tools(tools) else {
    return
  }
  self.add_sheets(f, key, tools)
}

///|
/// The profiles and curves a surface feature is made from, to tell them from others.
fn picks_key(f : Feature) -> String {
  let of = (name : String) => {
    match f.fields.get(name) {
      Some(json) => json.stringify()
      None => ""
    }
  }
  "\{of("profiles")}|\{of("curves")}"
}

///|
fn Run::surface_revolve_step(self : Run, f : Feature) -> Unit raise Failure {
  let ss = self.profile_sketch(f)
  guard field(f.fields, "axis") is Some(Object(axis)) else {
    raise Failure::Invalid("damaged design: `axis` is not a revolve's axis")
  }
  let (o, d) = self.revolve_axis(f, ss, axis)
  let angle = self.value_of(f.fields, "angle", Angle)
  let (start, sweep) = if field(f.fields, "angle2") is Some(_) {
    let other = self.value_of(f.fields, "angle2", Angle)
    (-other, angle + other)
  } else if is_on(f.fields, "symmetric") {
    (-angle / 2.0, angle)
  } else {
    (0.0, angle)
  }
  let chains = self.sheet_chains(f, ss)
  // A design saved before `faced` keeps each face along its surface's own normal, a wall for
  // every span.
  let faced = is_on(f.fields, "faced")
  let whole = faced && is_on(f.fields, "whole_curves")
  let key = "turned|\{f.id}|\{ss.revision}|\{plane_key(ss.plane)}|\{picks_key(f)}|\{bits(o.x)}|\{bits(o.y)}|\{bits(d.x)}|\{bits(d.y)}|\{bits(start)}|\{bits(sweep)}|\{whole}|\{faced}"
  guard self.keep(key, () => {
      let made = try {
        if whole {
          @surfaces.revolve_sheet(
            ss.plane,
            chains,
            o,
            d,
            start,
            sweep,
            one_curve=one_curve_of(ss),
          )
        } else {
          @surfaces.revolve_sheet(
            ss.plane,
            chains,
            o,
            d,
            start,
            sweep,
            own_sides=!faced,
          )
        }
      } catch {
        e => raise sheet_failure(e, "a surface revolve")
      }
      let tool = chain_tool(ss, chains, made)
      Tools([
        if sweep.abs() < @values.TAU - 1.0e-9 {
          tool
        } else {
          // A wall is known by its edge along the curve it is turned from (`swept_from`),
          // which a flat disc or ring turned all the way round doesn't have.
          {
            ..tool,
            roles: tool.roles.mapi((i, own) => {
              match made.body.faces.get(i) {
                Some({ surface: Plane(..) | PlaneThrough(..), .. }) => []
                _ => own
              }
            }),
          }
        },
      ])
    })
    is Tools(tools) else {
    return
  }
  self.add_sheets(f, key, tools)
}

///|
/// The body `name`, which this step works on, and its record.
fn Run::sheet_named(
  self : Run,
  name : String,
) -> (Int32, Body, @brep.Brep) raise Failure {
  guard self.find(name) is Some(i) else {
    raise Failure::Unknown("body `\{name}`")
  }
  let body = self.bodies[i]
  guard body.shape.brep is Some(brep) else {
    raise Failure::NotCovered("`\{name}`, which this step works on,")
  }
  (i, body, brep)
}

///|
/// Bodies moved within their component are not placed here.
fn Run::no_offsets(self : Run) -> Unit raise Failure {
  if self.document.root.get("body_offsets") is Some(Object(offsets)) &&
    !offsets.is_empty() {
    raise Failure::NotCovered("surfaces beside bodies moved on their own")
  }
}

///|
/// Where `body` is seen from the frame of `first` (`shown_from`).
fn Run::seen_beside(
  self : Run,
  first : Body,
  body : Body,
) -> Placement raise Failure {
  let here = self.world(first)
  let world = self.world(body)
  if here == world {
    return Placement::identity()
  }
  guard here.inverse() is Some(back) else {
    raise Failure::Invalid(
      "component \{first.component}'s frame cannot be inverted",
    )
  }
  back.times(world)
}

///|
fn Run::stitch_step(self : Run, f : Feature) -> Unit raise Failure {
  if field(f.fields, "form_seam") is Some(_) {
    raise Failure::NotCovered("a stitch of two forms")
  }
  let tolerance = self.length_of(f, "tolerance")
  let named = self.inputs(f, "bodies", "body_features")
  let at = named.map(n => {
    match self.find(n) {
      Some(i) => i
      None => raise Failure::Unknown("body `\{n}`")
    }
  })
  guard at is [first, ..] else {
    raise Failure::Invalid("pick the surfaces to stitch")
  }
  self.no_offsets()
  let body = self.bodies[first]
  let sources = at.map(i => {
    let other = self.bodies[i]
    if other.shape.brep is None {
      raise Failure::NotCovered("`\{other.name}`, which this step works on,")
    }
    if i == first {
      other.shape
    } else {
      other.shape.at(self.seen_beside(body, other))
    }
  })
  let gone = named.filter(n => n != body.name)
  let taken = Set::from_iter(
    self.bodies.iter().map(b => b.name).filter(n => !named.contains(n)),
  )
  let mut name = body.name
  let mut maker = body.feature
  if f.body_names.get(0) is Some(wanted) && !wanted.trim().is_empty() {
    let wanted = wanted.trim().to_owned()
    name = first_free(taken, wanted, wanted, 2)
    maker = f.id
    if counted_name(name) is Some(number) && number > self.counter {
      self.counter = number
    }
  }
  let key = "stitch|\{f.id}|\{keyed(sources.map(s => s.revision))}|\{bits(tolerance)}\{self.naming_key(name)}"
  let shape = self.one(key, () => {
    let made = @surfaces.stitch(sources.filter_map(s => s.brep), tolerance) catch {
      e => raise sheet_failure(e, "stitching")
    }
    let shape = self.remade(f, name, made, sources)
    let open = @surfaces.boundary_edges(made.body)
    if open > 0 {
      { ..shape, said: "open:\{open}", }
    } else {
      shape
    }
  })
  if shape.said.strip_prefix("open:") is Some(open) &&
    !is_on(f.fields, "allow_open") {
    self.notes.push(
      "Stitch result `\{name}` remains open (boundary edges: \{open}).",
    )
  }
  // What is missing from any of them is missing from the whole.
  let missing = body.missing()
  for i in at {
    for why in self.bodies[i].missing() {
      if !missing.contains(why) {
        missing.push(why)
      }
    }
  }
  self.sources[f.id] = Sewn({
    first: body.name,
    others: sources[1:].to_owned(),
    tolerance,
    named: maker == f.id,
    into: name,
    missing,
  })
  self.change(first, shape)
  self.touched = self.touched.filter(n => n != body.name)
  self.bodies[first] = {
    ..self.bodies[first],
    name,
    feature: maker,
    sheet: false,
    not_final: missing,
  }
  self.touch(name)
  self.bodies = self.bodies.filter(b => !gone.contains(b.name) || b.name == name)
}

///|
fn Run::thicken_step(self : Run, f : Feature) -> Unit raise Failure {
  let thickness = self.length_of(f, "thickness")
  let symmetric = is_on(f.fields, "symmetric")
  for name in ["form_half_walls", "form_planar_walls"] {
    if list_in(f.fields, name).any(json => json is True) {
      raise Failure::NotCovered("thickening a form")
    }
  }
  let named = self.inputs(f, "bodies", "body_features")
  let operation = f.text("operation", "new_body")
  let targets = if operation == "new_body" {
    []
  } else {
    self.inputs(f, "targets", "target_features")
  }
  self.no_offsets()
  let missing = []
  let operands = named.map(name => {
    let (_, body, _) = self.sheet_named(name)
    if !body.is_surface() {
      raise Failure::Invalid(
        "`\{name}` is a solid, not a surface body: use Shell for a hollow solid, or Unstitch it into surfaces first",
      )
    }
    for why in body.missing() {
      if !missing.contains(why) {
        missing.push(why)
      }
    }
    let source = body.shape.at(self.seen_from(f, body))
    let key = "thicken|\{f.id}|\{source.revision}|\{bits(thickness)}|\{symmetric}"
    let made = self.one(key, () => {
      guard source.brep is Some(brep) else { return nothing }
      let made = @surfaces.thicken(brep, thickness, symmetric) catch {
        e => raise sheet_failure(e, "thickening")
      }
      Shape::new(
        Some(made.body),
        history_names(made.faces, [source], f.id),
        said=made.notes.join("; "),
      )
    })
    if made.said != "" {
      self.notes.push(made.said)
    }
    guard made.brep is Some(brep) else {
      raise Failure::NotCovered("`\{name}`, which this step works on,")
    }
    let operand : Operand = {
      brep,
      names: made.faces,
      key: "slab|\{made.revision}",
      trace: None,
    }
    operand
  })
  if operands.is_empty() {
    raise Failure::Invalid("pick the surfaces to thicken")
  }
  self.apply_ready(f, operands, operation, targets, [])
  for name in self.touched.copy() {
    if self.find(name) is Some(i) {
      for why in missing {
        self.leave(i, why)
      }
    }
  }
}

///|
/// The face of `shape` at `p`, which is known by its name when it was picked with one. Only
/// a face that is sure to be the nearest is given. `nowhere` is what the step says of a pick
/// that no face is near.
fn face_at(
  shape : Shape,
  p : @values.Vec3,
  name : String,
  nowhere? : String,
) -> Int32 raise Failure {
  guard shape.brep is Some(brep) else {
    raise Failure::NotCovered("a face of a body not rebuilt")
  }
  if name != "" && EdgeTable::of(shape) is Some(table) {
    let name = face_written_now(name)
    let found = []
    for i in 0..<brep.faces.length() {
      if table.level(i, name) is Some(level) && level.exactly() {
        found.push(i)
      }
    }
    if table.may_swap(name) {
      return table.form_piece(name, p)
    }
    // Of several faces a step numbered, the one the pick lies on.
    let maker = numbered_maker(name)
    let alike = shape.faces.filter(face => {
      maker is Some(_) && !face.verified && numbered_maker(face.name) == maker
    })
    if alike.length() > 1 {
      let one = nearest_face(brep, p)
      if shape.faces.get(one) is Some(face) &&
        numbered_maker(face.name) == maker {
        return one
      }
    } else if found is [one] {
      return one
    } else if found.filter(i => shape.faces[i].name == name) is [one] {
      return one
    }
    raise Failure::NotCovered("finding the face `\{elided(name)}` again")
  }
  // SolidCraft asks how far the display mesh is, which lies a little off the face: within that
  // of the limit neither answer is sure.
  let far = face_distances(brep, p).fold(init=@double.infinity, (a, b) => {
    if b < a {
      b
    } else {
      a
    }
  })
  let reach = exact_size(brep) * 0.05 + 1.0e-6
  if far > reach * 1.05 && nowhere is Some(say) {
    raise Failure::Invalid(say)
  }
  if brep.faces.length() == 1 && far <= reach * 0.95 {
    return 0
  }
  if far > reach * 0.95 {
    raise Failure::NotCovered("a face picked away from its body")
  }
  nearest_face(brep, p)
}

///|
/// The piece of a Form's patch that `name` means where numbers may be swapped: of those alike in all
/// but their numbers the one `p` lies on, with a word when it is not the one of the name.
fn EdgeTable::form_piece(
  self : EdgeTable,
  name : String,
  p : @values.Vec3,
) -> Int32 raise Failure {
  let far = face_distances(self.brep, p)
  let wanted = ties_out(name)
  let mut own = -1
  let like = []
  for k, face in self.faces {
    if face.name == name {
      own = k
    } else if ties_out(face.name) == wanted {
      like.push((k, far.get(k).unwrap_or(@double.infinity)))
    }
  }
  guard own >= 0 else {
    raise Failure::NotCovered("finding the face `\{elided(name)}` again")
  }
  let named = far.get(own).unwrap_or(@double.infinity)
  match picked_instead(named, like, on_reach(self.size), self.size) {
    Some([one]) => {
      say_of_pick("face", name)
      one
    }
    Some(_) =>
      raise Failure::NotCovered("finding the face `\{elided(name)}` again")
    None => {
      if named > on_reach(self.size) {
        say_of_pick("face", name)
      }
      own
    }
  }
}

///|
/// The face nearest `p`, within a twentieth of the body's size (`face_index_at`). SolidCraft
/// asks its display mesh, so where another comes about as near neither is given.
fn nearest_face(brep : @brep.Brep, p : @values.Vec3) -> Int32 raise Failure {
  let far = face_distances(brep, p)
  let size = exact_size(brep)
  let mut best = @double.infinity
  let mut next = @double.infinity
  let mut face = -1
  for i, d in far {
    if d < best {
      next = best
      best = d
      face = i
    } else if d < next {
      next = d
    }
  }
  guard face >= 0 && best <= size * 0.05 && next - best > size * 1.0e-3 else {
    raise Failure::NotCovered("a face picked without a name")
  }
  face
}

///|
/// The body whose faces a step picks: the one it names, else the one the picks lie on.
fn Run::picked_body(
  self : Run,
  f : Feature,
  names : Array[String],
) -> Int32 raise Failure {
  if text_in(f.fields, "body") is Some(name) {
    guard self.find(name) is Some(i) else {
      raise Failure::Unknown("body `\{name}`")
    }
    return i
  }
  if self.only_solid() is Some(only) {
    return only
  }
  guard names.get(0) is Some(name) && name != "" else {
    raise Failure::NotCovered("faces it can't tell the one body of")
  }
  let name = face_written_now(name)
  let on = []
  for i, body in self.bodies {
    if body.shape.faces.any(n => n.name == name || n.synonyms.contains(name)) {
      on.push(i)
    }
  }
  guard on is [one] else {
    raise Failure::NotCovered("faces it can't tell the one body of")
  }
  one
}

///|
fn Run::surface_offset_step(self : Run, f : Feature) -> Unit raise Failure {
  let distance = self.length_of(f, "distance")
  let tolerance = match field(f.fields, "tolerance") {
    Some(_) => self.length_of(f, "tolerance")
    None => 0.01
  }
  if is_on(f.fields, "chain") {
    raise Failure::NotCovered("moving a chain of faces")
  }
  let corners = match f.fields.get("corners") {
    Some(String("extended")) => @surfaces.OffsetCorners::Extended
    None | Some(Null) | Some(String("apart")) => Apart
    _ => raise Failure::NotCovered("corners of this kind")
  }
  guard points_in(f.fields.get("faces")) is Some(points) else {
    raise Failure::Invalid("damaged design: `faces` is not a list of points")
  }
  if points.is_empty() {
    raise Failure::Invalid("no faces selected")
  }
  self.no_offsets()
  let names = f.names("face_names")
  let body = self.bodies[self.picked_body(f, names)]
  let source = if is_on(f.fields, "shown_pick") {
    body.shape.at(self.seen_from(f, body))
  } else {
    body.shape
  }
  if source.brep is None {
    raise Failure::NotCovered("`\{body.name}`, which this step works on,")
  }
  let finder = FaceFinder::new(self, f)
  for k, p in points {
    let stored = names.get(k).unwrap_or("")
    if stored == "" {
      continue
    }
    let name = face_written_now(stored)
    if finder.locate(self.find(body.name), name, p) is Gone &&
      !self.suppressed_makers(f, name) &&
      !finder.unsure(name) {
      raise reselect(f, stored)
    }
  }
  let picked = []
  for k, p in points {
    let i = face_at(
      source,
      p,
      names.get(k).unwrap_or(""),
      nowhere="Offset: no face of \{body.name} at [\{p.x}, \{p.y}, \{p.z}]",
    )
    if !picked.contains(i) {
      picked.push(i)
    }
  }
  let name = self.new_name(f, 0)
  let key = "offset|\{f.id}|\{source.revision}|\{keyed(picked)}|\{bits(distance)}|\{bits(tolerance)}|\{corners == Extended}\{self.naming_key(name)}"
  let shape = self.one(key, () => {
    guard source.brep is Some(brep) else {
      raise Failure::NotCovered("`\{body.name}`, which this step works on,")
    }
    let made = @surfaces.offset_surface(
      brep,
      picked,
      distance,
      tolerance~,
      corners~,
    ) catch {
      e => raise sheet_failure(e, "moving faces")
    }
    self.remade(
      f,
      name,
      { ..made, notes: made.notes.map(n => "Offset: \{n}"), },
      [source],
    )
  })
  if shape.said != "" {
    self.notes.push(shape.said)
  }
  self.add(
    f,
    name,
    shape,
    not_final=body.missing(),
    sheet=is_on(f.fields, "stays_surface"),
  )
}

///|
fn keep_of(points : Array[@values.Vec3]) -> @surfaces.Keep {
  match points {
    [one] => Side(one)
    _ => Regions(points)
  }
}

///|
/// The points of a list of a feature.
fn points_of(f : Feature, name : String) -> Array[@values.Vec3] raise Failure {
  match field(f.fields, name) {
    None => []
    json =>
      match points_in(json) {
        Some(points) => points
        None =>
          raise Failure::Invalid(
            "damaged design: `\{name}` is not a list of points",
          )
      }
  }
}

///|
/// The sketch curves a trim cuts with, all but the construction ones when it names none, and
/// what tells them from others.
fn Run::trim_curves(
  self : Run,
  f : Feature,
  c : Map[String, Json],
) -> (@surfaces.TrimTool, String) raise Failure {
  let ss = self.sketch_for(f, whole(c.get("sketch")).unwrap_or(0), live=true)
  let named = []
  for json in list_in(c, "curves") {
    guard json is String(id) else {
      raise Failure::Invalid("damaged design: `curves` is not a list of names")
    }
    named.push(id)
  }
  let ids = if named.is_empty() {
    ss.sketch.curves.filter(k => !k.construction).map(k => k.id)
  } else {
    named
  }
  let chains = curve_chains(ss, ids)
  if chains.is_empty() {
    raise Failure::Invalid("sketch `\{ss.name}` has no curves to trim with")
  }
  if field(c, "face_normal") is Some(True) {
    raise Failure::NotCovered(
      "a trim by curves dropped square onto the surface",
    )
  }
  let along = if field(c, "direction") is Some(_) {
    Some(vector_in(c, "direction"))
  } else {
    None
  }
  let way = match along {
    Some(d) => vec_key(d)
    None => ""
  }
  (
    Curves(ss.plane, chains, along),
    "curves \{ss.revision} \{ids.join(",")} \{plane_key(ss.plane)} \{way}",
  )
}

///|
fn Run::surface_trim_step(self : Run, f : Feature) -> Unit raise Failure {
  let name = f.text("body", "")
  let (i, body, brep) = self.sheet_named(name)
  let picks = [vector_in(f.fields, "keep"), ..points_of(f, "keep_more")]
  self.no_offsets()
  if text_in(f.fields, "with") is Some(other) {
    if !f.names("with_more").is_empty() {
      raise Failure::NotCovered("a trim between more than two surfaces")
    }
    self.mutual_trim(f, i, other, picks)
    return
  }
  let by_body = text_in(f.fields, "tool_body")
  let by_face = field(f.fields, "tool")
  if field(f.fields, "curves") is Some(_) {
    if by_body is Some(_) {
      raise Failure::Invalid(
        "give a cutting sheet, a tool face or curves, not several tools",
      )
    }
  }
  // A tool is met where it is seen from the feature's component; a plane is in the sheet's
  // own frame.
  let by_curves = match field(f.fields, "curves") {
    None => None
    Some(Object(c)) => Some(c)
    Some(_) =>
      raise Failure::Invalid("damaged design: `curves` is not an object")
  }
  let placed = if by_body is Some(_) ||
    by_face is Some(_) ||
    by_curves is Some(_) {
    self.seen_from(f, body)
  } else {
    Placement::identity()
  }
  let (tool, tool_key, tool_body) = match (by_body, by_face) {
    (Some(_), Some(_)) =>
      raise Failure::Invalid(
        "give a cutting sheet, a tool face or curves, not several tools",
      )
    (Some(cutter), None) => {
      if cutter == name {
        raise Failure::Invalid("the cutting sheet must be another body")
      }
      let (_, other, _) = self.sheet_named(cutter)
      let shape = other.shape.at(self.seen_from(f, other))
      guard shape.brep is Some(with_) else {
        raise Failure::NotCovered("`\{cutter}`, which this step works on,")
      }
      (@surfaces.TrimTool::Sheet(with_), "sheet \{shape.revision}", Some(other))
    }
    (None, Some(Object(tool))) => {
      guard text_in(tool, "body") is Some(cutter) else {
        raise Failure::Invalid("damaged design: `tool` is not a face")
      }
      let (_, other, _) = self.sheet_named(cutter)
      let shape = other.shape.at(self.seen_from(f, other))
      guard shape.brep is Some(with_) else {
        raise Failure::NotCovered("`\{cutter}`, which this step works on,")
      }
      let face = face_at(
        shape,
        vector_in(tool, "point"),
        text_in(tool, "name").unwrap_or(""),
      )
      (Face(with_, face), "face \{shape.revision} \{face}", Some(other))
    }
    (None, Some(_)) =>
      raise Failure::Invalid("damaged design: `tool` is not a face")
    (None, None) if by_curves is Some(c) => {
      let (tool, key) = self.trim_curves(f, c)
      (tool, key, None)
    }
    (None, None) => {
      let seat = self.plane(f, f.fields.get("plane"), 0)
      if seat.left {
        raise Failure::NotCovered(
          "trimming by the plane of a face that has moved",
        )
      }
      (Plane(seat.plane), "plane \{plane_key(seat.plane)}", None)
    }
  }
  let source = body.shape.at(placed)
  let picks = picks.map(p => placed.point(p))
  let key = "trim|\{f.id}|\{source.revision}|\{tool_key}|\{picks.map(vec_key).join(" ")}\{self.naming_key(name)}"
  let shape = self.one(key, () => {
    let made = @surfaces.trim(source.brep.unwrap_or(brep), tool, keep_of(picks)) catch {
      e => raise sheet_failure(e, "trimming")
    }
    let shape = self.remade(f, name, made, [source])
    if placed.is_identity() {
      return shape
    }
    guard placed.inverse() is Some(back) else {
      raise Failure::Invalid("body `\{name}`'s placement cannot be inverted")
    }
    shape.carried(back, shape.faces)
  })
  if shape.said != "" {
    self.notes.push(shape.said)
  }
  self.change(i, shape)
  if tool_body is Some(other) {
    for why in other.missing() {
      self.leave(i, why)
    }
  }
}

///|
/// Two surfaces each cut by the other.
fn Run::mutual_trim(
  self : Run,
  f : Feature,
  i : Int32,
  other : String,
  picks : Array[@values.Vec3],
) -> Unit raise Failure {
  let a = self.bodies[i]
  let (j, b, _) = self.sheet_named(other)
  if i == j {
    raise Failure::Invalid("a surface can't trim itself: pick another surface")
  }
  let with_ = points_of(f, "keep_with")
  if with_.is_empty() {
    raise Failure::Invalid("pick the side of `\{other}` to keep")
  }
  let run_on = is_on(f.fields, "extend")
  let placed = self.seen_beside(a, b)
  let there = b.shape.at(placed)
  let key = "mutual|\{f.id}|\{a.shape.revision}|\{there.revision}|\{picks.map(vec_key).join(" ")}|\{with_.map(vec_key).join(" ")}|\{run_on}"
  let cut = Ref(None)
  let both = () => {
    match cut.val {
      Some(both) => both
      None => {
        guard a.shape.brep is Some(one) && there.brep is Some(two) else {
          raise Failure::NotCovered("surfaces not rebuilt")
        }
        let both = @surfaces.mutual_trim(
          one,
          two,
          keep_of(picks),
          keep_of(with_),
          run_on,
        ) catch {
          e => raise sheet_failure(e, "trimming two surfaces")
        }
        cut.val = Some(both)
        both
      }
    }
  }
  let first = self.one("\{key}|1\{self.naming_key(a.name)}", () => {
    self.remade(f, a.name, both().0, [a.shape])
  })
  let second = self.one("\{key}|2\{self.naming_key(b.name)}", () => {
    self.remade(f, b.name, both().1, [there])
  })
  for shape in [first, second] {
    if shape.said != "" {
      self.notes.push(shape.said)
    }
  }
  let missing = [..a.missing(), ..b.missing()]
  if is_on(f.fields, "stitch") {
    let sewn = self.one("\{key}|sewn\{self.naming_key(a.name)}", () => {
      guard first.brep is Some(one) && second.brep is Some(two) else {
        raise Failure::NotCovered("surfaces not rebuilt")
      }
      let made = @surfaces.stitch([one, two], 0.0) catch {
        e => raise sheet_failure(e, "stitching")
      }
      // Sewn is an edge between a face of one and a face of the other.
      let from = (face : Int32, operand : Int32) => {
        made.faces.get(face) is Some(h) &&
        h.origins.any(o => o is Face(operand=k, ..) && k == operand)
      }
      if !made.body.edges.any(e => {
          e.uses.any(u => from(u.face, 0)) && e.uses.any(u => from(u.face, 1))
        }) {
        raise Failure::Invalid(
          "the trimmed surfaces don't meet along an edge: they can't be stitched",
        )
      }
      self.remade(f, a.name, made, [first, second])
    })
    self.change(i, sewn)
    self.bodies[i] = { ..self.bodies[i], sheet: false, }
    for why in missing {
      self.leave(i, why)
    }
    self.bodies = self.bodies.filter(x => x.name != other)
  } else {
    let back = if placed.is_identity() {
      second
    } else {
      guard placed.inverse() is Some(back) else {
        raise Failure::Invalid("body `\{other}`'s placement cannot be inverted")
      }
      self.one("\{key}|back|\{second.revision}", () => {
        second.carried(back, second.faces)
      })
    }
    self.change(i, first)
    self.change(j, back)
    for k in [i, j] {
      self.bodies[k] = { ..self.bodies[k], sheet: false, }
      for why in missing {
        self.leave(k, why)
      }
    }
  }
}

///|
/// Whether a plane is found again in its feature's component; one given by its place is not.
fn found_in_component(json : Json?) -> Bool {
  guard json is Some(Object(fields)) else { return true }
  match fields.get("type") {
    Some(String("custom" | "placed" | "face")) => false
    Some(String("offset" | "flipped")) => found_in_component(fields.get("base"))
    Some(String("at_angle")) if field(fields, "line") is None &&
      field(fields, "pivot") is None => found_in_component(fields.get("base"))
    _ => true
  }
}

///|
fn Run::surface_extend_step(self : Run, f : Feature) -> Unit raise Failure {
  let name = f.text("body", "")
  let (i, body, brep) = self.sheet_named(name)
  let angle = match field(f.fields, "angle") {
    Some(_) => self.value_of(f.fields, "angle", Angle)
    None => 0.0
  }
  let mode = match f.text("mode", "natural") {
    "natural" => @surfaces.ExtendMode::Natural
    "tangent" => Tangent
    "curvature" => Curvature
    "law" => Law(angle)
    other => raise Failure::NotCovered("extending a surface by `\{other}`")
  }
  let up_to = field(f.fields, "up_to")
  if is_on(f.fields, "extend_target") {
    if !(up_to is Some(Object({ "body": _, .. }))) {
      raise Failure::Invalid(
        "only an extension up to a whole body grows the body it extends up to",
      )
    }
    raise Failure::NotCovered("an extension that grows the body it reaches")
  }
  self.no_offsets()
  // Older designs keep every point in the frame of the feature's component.
  let on_bodies = is_on(f.fields, "picks_on_bodies")
  let from_feature = (b : Body) => {
    let placed = self.seen_from(f, b)
    if placed.is_identity() {
      return placed
    }
    match placed.inverse() {
      Some(back) => back
      None =>
        raise Failure::Invalid(
          "body `\{b.name}`'s placement cannot be inverted",
        )
    }
  }
  let saved_in = (b : Body) => {
    if on_bodies {
      Placement::identity()
    } else {
      from_feature(b)
    }
  }
  let into_sheet = saved_in(body)
  let edges = points_of(f, "edges").map(p => into_sheet.point(p))
  let target = (name : String) => {
    let (_, own, _) = self.sheet_named(name)
    let placed = self.seen_beside(body, own)
    let there = own.shape.at(placed)
    guard there.brep is Some(brep) else {
      raise Failure::NotCovered("`\{name}`, which this step works on,")
    }
    (own, there, brep, placed)
  }
  let mut reached = None
  let (limit, limit_key) = match up_to {
    None => {
      let d = self.length_of(f, "distance")
      (@surfaces.ExtendLimit::Distance(d), "by \{bits(d)}")
    }
    Some(String("bounds")) => (Bounds, "bounds")
    Some(String("each_other")) => (EachOther, "each other")
    Some(Object({ "plane": plane, .. })) => {
      let into = if found_in_component(Some(plane)) {
        from_feature(body)
      } else {
        into_sheet
      }
      let seat = self.plane(f, Some(plane), 0)
      if seat.left {
        raise Failure::NotCovered(
          "extending to the plane of a face that has moved",
        )
      }
      guard into.plane(seat.plane) is Some(plane) else {
        raise Failure::Invalid(
          "the plane cannot be taken into the sheet's frame",
        )
      }
      (UpToPlane(plane), "plane \{plane_key(plane)}")
    }
    Some(Object({ "body": String(other), .. })) => {
      if other == name {
        raise Failure::Invalid("a surface can't extend up to itself")
      }
      let (own, there, brep, _) = target(other)
      reached = Some(own)
      (UpToBody(brep), "body \{there.revision}")
    }
    Some(Object({ "face": Object(at), .. })) => {
      let (own, there, brep, placed) = target(text_in(at, "body").unwrap_or(""))
      reached = Some(own)
      let point = placed.point(saved_in(own).point(vector_in(at, "point")))
      let face = face_at(there, point, text_in(at, "name").unwrap_or(""))
      (UpToFace(brep, face), "face \{there.revision} \{face}")
    }
    _ => raise Failure::NotCovered("extending a surface up to this")
  }
  let neighbours = is_on(f.fields, "neighbours")
  let key = "extend|\{f.id}|\{body.shape.revision}|\{edges.map(vec_key).join(" ")}|\{f.text("mode", "natural")}|\{bits(angle)}|\{limit_key}|\{neighbours}\{self.naming_key(name)}"
  let shape = self.one(key, () => {
    let made = @surfaces.extend_sheet(brep, edges, mode, limit, neighbours~) catch {
      e => raise sheet_failure(e, "extending a surface")
    }
    self.remade(f, name, made, [body.shape])
  })
  if shape.said != "" {
    self.notes.push(shape.said)
  }
  self.change(i, shape)
  self.bodies[i] = {
    ..self.bodies[i],
    sheet: body.sheet || is_on(f.fields, "stays_surface"),
  }
  if reached is Some(own) {
    for why in own.missing() {
      self.leave(i, why)
    }
  }
}
