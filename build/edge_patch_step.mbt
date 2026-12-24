// A patch on a closed loop of a body's edges. Ported from the `Patch` arm of
// `crates/doc/src/eval_surface.rs` (its edges), `patch_pick_bodies` and `followed` there; the
// geometry is `surfaces`'s `patch_edges`.
//
// A loop running over several surfaces, and one patch step with both a sketch and a loop of
// edges, are `NotCovered`.

///|
fn continuity_order(json : Json?) -> Int32 raise Failure {
  match json {
    None | Some(Null) => 0
    Some(String("g0")) => 0
    Some(String("g1")) => 1
    Some(String("g2")) => 2
    Some(String("g3")) => 3
    Some(String("g4")) => 4
    Some(String(other)) =>
      raise Failure::NotCovered("a patch with continuity `\{other}`")
    _ => raise Failure::Invalid("damaged design: a continuity is no name")
  }
}

///|
/// Where the edge picked at `p` is now: `p` itself while it lies on the edge `name` means,
/// else that edge's middle; `p` where no edge has the name.
fn Run::pick_now(
  self : Run,
  f : Feature,
  tables : Array[EdgeTable],
  name : String,
  p : @values.Vec3,
) -> @values.Vec3 raise Failure {
  if name == "" {
    return p
  }
  for table in tables {
    match table.locate(name, p) {
      One(hit) => return hit.point
      Pieces(_) | Unsure =>
        raise Failure::NotCovered("finding the edge `\{elided(name)}` again")
      Gone => ()
    }
  }
  if self.unsure || needs_more(name) || self.suppressed_makers(f, name) {
    raise Failure::NotCovered("finding the edge `\{elided(name)}` again")
  }
  p
}

///|
/// The patch of `f`'s loop of edges, a new surface body.
fn Run::edge_patch_step(self : Run, f : Feature) -> Unit raise Failure {
  if field(f.fields, "sketch") is Some(_) {
    raise Failure::NotCovered(
      "a patch of a sketch and a loop of edges together",
    )
  }
  let picks = points_of(f, "edges")
  let continuity = match field(f.fields, "continuity") {
    None => Map([])
    Some(Object(saved)) => saved
    Some(_) =>
      raise Failure::Invalid("damaged design: `continuity` is no object")
  }
  let all = continuity_order(continuity.get("all"))
  let own = []
  for json in list_in(continuity, "edges") {
    guard json is Object(saved) else {
      raise Failure::Invalid(
        "damaged design: an edge's continuity is no object",
      )
    }
    own.push((vector_in(saved, "edge"), continuity_order(saved.get("g"))))
  }
  let points = points_of(f, "points")
  let crown = match field(f.fields, "crown") {
    None => 0.0
    Some(Number(x, ..)) => x
    Some(_) => raise Failure::Invalid("damaged design: `crown` is no number")
  }
  self.no_offsets()
  let index = match text_in(f.fields, "body") {
    Some(name) =>
      match self.find(name) {
        Some(i) => i
        None => raise Failure::Unknown("body `\{name}`")
      }
    None =>
      if self.bodies.length() == 1 {
        0
      } else {
        raise Failure::NotCovered("edges it can't tell the one body of")
      }
  }
  let body = self.bodies[index]
  // The bodies as the pick was made on them: from the feature's component's frame, or, in older
  // designs, as they are kept.
  let shown = is_on(f.fields, "shown_pick")
  let shape_of = (b : Body) => {
    if shown {
      b.shape.at(self.seen_from(f, b))
    } else {
      b.shape
    }
  }
  let source = shape_of(body)
  let tables = []
  let mut others = 0
  for i in 0..<(self.bodies.length() + 1) {
    // The named body, then the other surfaces.
    let b = if i == 0 { body } else { self.bodies[i - 1] }
    if i > 0 && (i - 1 == index || !b.is_surface()) {
      continue
    }
    guard EdgeTable::of(shape_of(b)) is Some(table) else {
      raise Failure::NotCovered("`\{b.name}`, which this step works on,")
    }
    if i > 0 {
      others += 1
    }
    tables.push(table)
  }
  let names = f.names("edge_names")
  let picks = picks.mapi((i, p) => {
    self.pick_now(f, tables, names.get(i).unwrap_or(""), p)
  })
  let own = own.mapi((i, e) => {
    let name = names.get(picks.length() + i).unwrap_or("")
    (self.pick_now(f, tables, name, e.0), e.1)
  })
  // A pick off the body may be on another surface, or on a piece parted from the body.
  if self.bodies.length() > 1 {
    let table = tables[0]
    let near = fmax(table.size * 1.0e-3, 1.0e-5)
    for p in picks {
      let mut on = false
      for i in 0..<table.brep.edges.length() {
        if table.distance(i, p) <= near {
          on = true
          break
        }
      }
      if !on {
        raise Failure::NotCovered(
          if others > 0 {
            "a patch of a loop whose edges may lie on several surfaces"
          } else {
            "a patch of a loop picked off its body's edges"
          },
        )
      }
    }
  }
  let written = (p : @values.Vec3) => "\{bits(p.x)},\{bits(p.y)},\{bits(p.z)}"
  let key = [
    "edge patch",
    f.id.to_string(),
    source.revision.to_string(),
    picks.map(written).join(";"),
    all.to_string(),
    own.map(e => "\{written(e.0)}:\{e.1}").join(";"),
    points.map(written).join(";"),
    bits(crown).to_string(),
  ].join("|")
  guard self.keep(key, () => {
      guard source.brep is Some(brep) else {
        raise Failure::NotCovered("`\{body.name}`, which this step works on,")
      }
      let made = @surfaces.patch_edges(brep, picks, {
        continuity: all,
        edges: own,
        points,
        crown,
      }) catch {
        e => raise sheet_failure(e, "a patch")
      }
      Tools([
        {
          brep: made.body,
          roles: made.faces.mapi((k, _) => ["face:\{k}"]),
          prism: None,
        },
      ])
    })
    is Tools(tools) else {
    return
  }
  let had = self.bodies.length()
  self.add_sheets(f, key, tools)
  let missing = body.missing()
  if !missing.is_empty() {
    for i in had..<self.bodies.length() {
      let b = self.bodies[i]
      self.bodies[i] = { ..b, not_final: [..missing, ..b.not_final], }
    }
  }
}
