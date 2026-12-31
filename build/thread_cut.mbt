// The groove of a modelled thread (`cut_with_flanks`, `sized_face`, `thread_grooves` of
// `crates/doc/src/eval_thread.rs`; `cylinder_start_at` of
// `crates/kernel-solidcore/src/topo.rs`). The chamfered ends are cut first whether the flanks
// are joined or not: the two cuts change places without changing the part. The groove itself is
// `@dress.cut_groove`.

///|
fn Run::cut_thread(
  self : Run,
  f : Feature,
  on : ThreadOn,
  ask : ThreadAsk,
) -> Unit raise Failure {
  let body = self.bodies[on.body]
  guard body.shape.brep is Some(brep) else {
    raise NotCovered("`\{body.name}`, which this step works on,")
  }
  let joined = is_on(f.fields, "continuous_flanks")
  let across = self.thread_start(f, on, body.shape, brep)
  on.check_depth()
  let mut shape = if ask.as_drawn {
    self.narrowed_bore(f, on, body.name, body.shape, brep)
  } else {
    self.sized_wall(f, on, body.name, body.shape, brep)
  }
  // The air the groove is cut from is free of the part, and its wall whole.
  let plain = !on.rises && self.wall_is_whole(on, shape)
  let mut kept = None
  if ask.tip != "none" {
    let (rings, note) = on.end_rings(brep, ask, on.cut_r)
    kept = note
    for k, ring in rings {
      shape = self.after_boolean(
        f,
        body.name,
        shape,
        {
          brep: ring,
          names: made_names(ring.faces.map(_ => []), f.id),
          key: "tip|\{f.id}|\{k}|\{ask.cone_tip}|\{on.key()}|\{ask.tip}|\{ask.angle.map_or("", bits)}|\{ask.depth.map_or("", bits)}",
          trace: None,
        },
        Cut,
      )
      if shape.brep is None {
        raise Invalid("the chamfer removed everything")
      }
    }
  }
  let spec = on.groove_spec(across, joined)
  let before = shape
  guard before.brep is Some(input) else {
    raise NotCovered("`\{body.name}`, which this step works on,")
  }
  let direct = if plain {
    let made = self.one(
      "groove|\{f.id}|\{before.revision}|\{on.key()}|\{vec_key(spec.across)}|\{vec_key(spec.axis)}|\{bits(spec.from)}|\{bits(spec.to)}|\{joined}|\{ask.to_bottom}\{self.naming_key(body.name)}",
      () => {
        let wall = on.wall_face(input) catch {
          NotCovered(_) => return nothing
          e => raise e
        }
        let made = @dress.cut_groove(input, wall, spec) catch {
          NotCovered(_) | Broken(_) => return nothing
          Refused(why) => raise Failure::Invalid(why)
        }
        let origins = made.faces.map(from => {
          match from {
            Operand(i) => [(0, i)]
            _ => []
          }
        })
        let names = derived_names(
          origins,
          [before.faces],
          adjacent_faces(made.body),
          () => face_middles(made.body),
          self.document.format >= 29,
          f.id,
        )
        Shape::new(Some(made.body), self.names_in(body.name, names))
      },
    )
    if made.brep is Some(_) {
      Some(made)
    } else {
      None
    }
  } else {
    None
  }
  let made = match direct {
    Some(made) => made
    None => {
      let mut made = before
      for start in 0..<on.starts {
        let key = "groove tool|\{f.id}|\{start}|\{on.key()}|\{vec_key(spec.across)}|\{vec_key(spec.axis)}|\{bits(spec.from)}|\{bits(spec.to)}|\{ask.to_bottom}"
        let tool = self.one(key, () => {
          let tool = on.groove_tool(spec, start)
          Shape::new(Some(tool), made_names(tool.faces.map(_ => []), f.id))
        })
        guard tool.brep is Some(brep) else {
          raise NotCovered("a modelled thread here")
        }
        made = self.after_boolean(
          f,
          body.name,
          made,
          { brep, names: tool.faces, key, trace: None, },
          Cut,
        )
      }
      made
    }
  }
  if kept is Some(note) {
    self.notes.push(note)
  }
  self.change(on.body, made)
}

///|
/// Which way from the axis the groove starts, and whether it is built from the wall's other end
/// (`cylinder_start_at`, `face_seam`).
fn Run::thread_start(
  self : Run,
  f : Feature,
  on : ThreadOn,
  shape : Shape,
  brep : @brep.Brep,
) -> (@values.Vec3, Bool) raise Failure {
  let k = on.wall.axis
  let world = k.cross(
    if k.x.abs() < 0.9 {
      @values.vec3(1.0, 0.0, 0.0)
    } else {
      @values.vec3(0.0, 1.0, 0.0)
    },
  )
  if !is_on(f.fields, "start_on_face") {
    return (square_to(world, k), false)
  }
  // Of a wall in several pieces the one picked counts; they agree unless made apart.
  let mut found : (@values.Vec3, Bool)? = None
  for i in on.wall.faces {
    guard brep.faces[i].surface is Cylinder(frame~, ..) else { continue }
    let here = match self.face_seam(shape.faces[i].name) {
      Some(seam) =>
        (
          frame.x_axis.scale(@det.sin(seam)) +
          frame.y_axis.scale(@det.cos(seam)),
          frame.x_axis.cross(frame.y_axis).dot(k) < 0.0,
        )
      None => (world, false)
    }
    if found is Some(first) &&
      ((first.0 - here.0).len() > 1.0e-9 || first.1 != here.1) {
      raise NotCovered("a modelled thread on a wall made in pieces")
    }
    found = Some(here)
  }
  let (across, back) = found.unwrap_or((world, false))
  (square_to(across, k), back)
}

///|
/// The angle the circle a round face was made from starts at, from its plane's x axis: known for
/// a Cylinder's side and a sketch circle's extrusion.
fn Run::face_seam(self : Run, name : String) -> Double? {
  guard name.strip_prefix("F") is Some(rest) &&
    rest.split_once(":") is Some((id, role)) &&
    all_digits(id) &&
    self.document.features.search_by(g => g.id.to_string() == id.to_owned())
    is Some(place) else {
    return None
  }
  let maker = self.document.features[place]
  match maker.kind {
    "cylinder" if role == "side" => Some(@primitives.SEAM_ANGLE)
    "extrude" if field(maker.fields, "thin") is None &&
      role.strip_prefix("side:") is Some(curve) &&
      self.is_sketch_circle(maker, curve.to_owned()) => Some(0.0)
    _ => None
  }
}

///|
/// Whether a curve of the sketch a feature extrudes is a circle.
fn Run::is_sketch_circle(self : Run, maker : Feature, curve : String) -> Bool {
  guard whole(field(maker.fields, "sketch")) is Some(id) &&
    self.document.feature(id) is Some(sketch) &&
    field(sketch.fields, "sketch") is Some(Object(drawn)) &&
    drawn.get("curves") is Some(Array(curves)) else {
    return false
  }
  curves
  .iter()
  .any(c => {
    c is Object(c) &&
    c.get("id") is Some(String(id)) &&
    id == curve &&
    c.get("type") is Some(String("circle"))
  })
}

///|
/// The body with the thread's wall set to the thread's own size (`sized_face`).
fn Run::sized_wall(
  self : Run,
  f : Feature,
  on : ThreadOn,
  name : String,
  shape : Shape,
  brep : @brep.Brep,
) -> Shape raise Failure {
  let by = on.groove.crest_r - on.wall.radius
  if by.abs() <= 1.0e-6 {
    return shape
  }
  let distance = if on.wall.internal { -by } else { by }
  self.one(
    "thread size|\{f.id}|\{shape.revision}|\{on.key()}\{self.naming_key(name)}",
    () => {
      let made = @faces.offset_faces(
        brep,
        on.wall.faces,
        distance,
        apart=divided_faces(shape.faces),
      ) catch {
        _ =>
          raise Failure::NotCovered(
            "setting a wall like this to the size of its modelled thread",
          )
      }
      let names = edited_names(
        shape,
        made.body,
        made.faces,
        self.document.format >= 29,
        f.id,
      )
      Shape::new(Some(made.body), self.names_in(name, names))
    },
  )
}

///|
/// Refuses a groove that would cut next to nothing, or whose turns would meet
/// (`thread_grooves`).
fn ThreadOn::check_depth(self : ThreadOn) -> Unit raise Failure {
  let g = self.groove
  let r = self.cut_r
  let internal = self.wall.internal
  let m = self.thread.designation
  let shown = show_mm(2.0 * r)
  let place = if internal { "hole" } else { "shaft" }
  let deep = if internal { g.root_r - r } else { r - g.root_r }
  let shallow = !(deep >= g.basic_depth / 4.0)
  if !shallow && g.width(self.air_r()) < g.pitch {
    return
  }
  let other = @threads.fit(
    self.thread.series,
    2.0 * r,
    internal~,
    by_drill=false,
  ) catch {
    e => raise thread_failure(e)
  }
  let alt = match other {
    Some(t) if t.designation != m =>
      ", or thread this \{place} \{t.designation}"
    _ => ""
  }
  if internal {
    raise NotCovered("a modelled thread in a hole not of the thread's size")
  }
  let major = show_mm(2.0 * g.crest_r)
  raise Invalid(
    if shallow {
      "this \{shown} mm shaft is too thin for a modelled \{m} thread: it would cut \{fixed(fmax(deep, 0.0), 2)} mm of the thread's \{fixed(g.basic_depth, 2)} mm depth; make the shaft \{major} mm for \{m}\{alt}"
    } else {
      "this \{shown} mm shaft is too thick for a modelled \{m} thread; make the shaft \{major} mm for \{m}\{alt}"
    },
  )
}

///|
/// How far the groove's section goes into the air (`Groove::section`).
fn ThreadOn::air_r(self : ThreadOn) -> Double {
  let g = self.groove
  if self.wall.internal {
    let inner = fmin(self.cut_r, g.crest_r)
    fmax(inner - g.reach(), inner / 2.0)
  } else {
    fmax(self.cut_r, g.crest_r) + g.reach()
  }
}

///|
/// The body with a hole wider than an older design's thread needs filled in to its size along
/// the thread (`narrowed_bore`).
fn Run::narrowed_bore(
  self : Run,
  f : Feature,
  on : ThreadOn,
  name : String,
  shape : Shape,
  brep : @brep.Brep,
) -> Shape raise Failure {
  if (on.cut_r - on.wall.radius).abs() <= 1.0e-9 {
    return shape
  }
  let (lo, hi) = (fmax(on.start, on.wall.lo), fmin(on.end, on.wall.hi))
  let (r, p) = (on.wall.radius, on.groove.pitch)
  let k = on.wall.axis
  let u = square_to(
    k.cross(
      if k.x.abs() < 0.9 {
        @values.vec3(1.0, 0.0, 0.0)
      } else {
        @values.vec3(0.0, 1.0, 0.0)
      },
    ),
    k,
  )
  let ring = (inner : Double, outer : Double, from : Double, to : Double) => {
    turned_ring(plastic_plane("thread", on.wall.origin + k.scale(lo), u, k), [
      @values.vec2(inner, from),
      @values.vec2(outer, from),
      @values.vec2(outer, to),
      @values.vec2(inner, to),
    ])
  }
  let e = 1.0e-3 * p
  let skin = ring(r + e, r + 0.1 * p - e, e, hi - lo - e)
  if boolean_brep(skin, brep, Cut) is Some(_) {
    raise NotCovered(
      "a modelled thread of an older design in a wide hole with openings",
    )
  }
  let sleeve = ring(on.cut_r, r + 0.1 * p, 0.0, hi - lo)
  self.after_boolean(
    f,
    name,
    shape,
    {
      brep: sleeve,
      names: made_names(sleeve.faces.map(_ => []), f.id),
      key: "narrowed|\{f.id}|\{on.key()}",
      trace: None,
    },
    Join,
  )
}

///|
/// Whether the part is whole as deep as the groove goes, all along the wall.
fn Run::wall_is_whole(
  self : Run,
  on : ThreadOn,
  shape : Shape,
) -> Bool raise Failure {
  guard shape.brep is Some(brep) else { return false }
  let g = on.groove
  let e = 1.0e-3 * g.pitch
  let (r_in, r_out) = if on.wall.internal {
    (on.cut_r + e, g.root_r + e)
  } else {
    (g.root_r - e, on.cut_r - e)
  }
  let (from, to) = (on.wall.lo + e, on.wall.hi - e)
  guard r_in > 0.0 && to > from else {
    raise NotCovered("a modelled thread on a wall this short")
  }
  let whole = @values.TAU / 2.0 * (r_out * r_out - r_in * r_in) * (to - from)
  let ring = self.ring_of(shape, brep, on.wall, (r_in, r_out), (from, to))
  let volume = match ring {
    Some(ring) =>
      @dress.measure(ring).0 catch {
        _ => raise NotCovered("a modelled thread on a wall with openings")
      }
    None => 0.0
  }
  (volume - whole).abs() <= 1.0e-6 * whole
}

///|
/// The wall's face on a body the thread has already changed.
fn ThreadOn::wall_face(
  self : ThreadOn,
  brep : @brep.Brep,
) -> Int32 raise Failure {
  let axis = self.wall.axis
  let mut found = None
  for i, face in brep.faces {
    guard face.surface is Cylinder(frame~, radius~) &&
      (radius - self.cut_r).abs() <= 1.0e-5 &&
      frame.x_axis.cross(frame.y_axis).cross(axis).len() <= 1.0e-9 else {
      continue
    }
    let off = frame.origin - self.wall.origin
    if (off - axis.scale(off.dot(axis))).len() > 1.0e-5 {
      continue
    }
    let (lo, hi) = face_extent(brep, i, self.wall.origin, axis)
    if hi < self.start + 1.0e-6 || lo > self.end - 1.0e-6 {
      continue
    }
    if found is Some(_) {
      raise NotCovered("a modelled thread on a wall in pieces")
    }
    found = Some(i)
  }
  guard found is Some(i) else {
    raise NotCovered("a modelled thread on a wall like this")
  }
  i
}

///|
/// One start's groove as a body of its own, cut off at the shoulders' planes (`groove_tool`,
/// `trim_at_shoulders`), for the walls `@dress.cut_groove` doesn't cut.
fn ThreadOn::groove_tool(
  self : ThreadOn,
  spec : @dress.GrooveSpec,
  start : Int32,
) -> @brep.Brep raise Failure {
  let g = self.groove
  let air = self.air_r()
  let (a, b) = (0.5 * g.width(g.root_r), 0.5 * g.width(air))
  let base = spec.origin + spec.axis.scale(spec.from)
  let section = @values.Loop2::polygon([
    @values.vec2(g.root_r, -a),
    @values.vec2(air, -b),
    @values.vec2(air, b),
    @values.vec2(g.root_r, a),
  ])
  let (axis, pitch) = if spec.left {
    (-spec.axis, -spec.lead)
  } else {
    (spec.axis, spec.lead)
  }
  let around = @values.TAU * start.to_double() / self.starts.to_double()
  let across = spec.across.scale(@det.cos(around)) +
    spec.axis.cross(spec.across).scale(@det.sin(around))
  let made = @dress.helix(
    { origin: base, x: across, y: spec.axis, },
    section,
    base,
    axis,
    pitch,
    (spec.to - spec.from) / spec.lead,
  ) catch {
    e => raise dress_failure(e, "a modelled thread")
  }
  let mut tool = made.body
  let k = self.wall.axis
  let (inner, outer) = (0.5 * fmin(g.root_r, air), 1.5 * fmax(g.root_r, air))
  for end in [(self.ends.0, self.wall.lo, -k), (self.ends.1, self.wall.hi, k)] {
    let (kind, at, out) = end
    guard kind == ShoulderEnd else { continue }
    let far = 4.0 * g.pitch
    let past = turned_ring(
      plastic_plane(
        "thread",
        self.wall.origin + k.scale(at),
        square_to(spec.across, k),
        out,
      ),
      [
        @values.vec2(inner, 0.0),
        @values.vec2(outer, 0.0),
        @values.vec2(outer, far),
        @values.vec2(inner, far),
      ],
    )
    guard boolean_brep(tool, past, Cut) is Some((kept, _)) else {
      raise Failure::NotCovered("a modelled thread that misses its wall")
    }
    tool = kept
  }
  tool
}

///|
/// Where the groove's sweep runs and what it cuts (`thread_grooves`).
fn ThreadOn::groove_spec(
  self : ThreadOn,
  start : (@values.Vec3, Bool),
  joined : Bool,
) -> @dress.GrooveSpec raise Failure {
  let (across, back) = start
  let g = self.groove
  let p = g.pitch
  let lead = p * self.starts.to_double()
  let long = self.end - self.start
  if !(p > 1.0e-3 && long > 1.0e-6) {
    raise Invalid("thread too short")
  }
  if long / lead > 190.0 {
    raise Invalid(
      "a modelled thread is limited to 190 turns (\{fixed(190.0 * lead, 0)} mm at this lead); use a cosmetic one",
    )
  }
  // how far the section goes along the axis, past the crest in the air
  let reach = 0.5 * g.width(self.air_r())
  let from = match self.ends.0 {
    FreeEnd => self.start - p
    ClosedEnd => fmax(self.start, self.wall.lo + reach)
    ShoulderEnd => self.wall.lo - reach - 0.1 * p
    InsideEnd => self.start
  }
  let to = match self.ends.1 {
    FreeEnd => self.end + p
    ClosedEnd => fmin(self.end, self.wall.hi - reach)
    ShoulderEnd => self.wall.hi + reach + 0.1 * p
    InsideEnd => self.end
  }
  if !(to - from > p * 1.0e-3) {
    raise Invalid(
      "the thread is too short to model between the shoulders: its groove needs \{show_mm(reach)} mm clear of each",
    )
  }
  let end = (kind : ThreadEnd) => {
    match kind {
      FreeEnd => @dress.GrooveEnd::Through(p + reach)
      ShoulderEnd => Through(0.0)
      InsideEnd | ClosedEnd => Stops
    }
  }
  let (a, b) = (end(self.ends.0), end(self.ends.1))
  {
    origin: self.wall.origin,
    axis: if back {
      -self.wall.axis
    } else {
      self.wall.axis
    },
    across,
    left: self.left,
    lead,
    starts: self.starts,
    from: if back {
      -to
    } else {
      from
    },
    to: if back {
      -from
    } else {
      to
    },
    crest: self.cut_r,
    crest_half: 0.5 * g.width(self.cut_r),
    root: g.root_r,
    root_half: 0.5 * g.width(g.root_r),
    internal: self.wall.internal,
    ends: if back {
      (b, a)
    } else {
      (a, b)
    },
    joined,
  }
}
