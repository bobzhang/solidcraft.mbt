// The teeth of a splined shaft, cut into a picked shaft or bore, or on a new part. Ported from
// `crates/doc/src/eval_shaft_spline.rs` and `crates/feature-shaft-spline/src/ops/round_face.rs`.
// The outlines and sections are those of the package `shaftspline`.

///|
/// The most spaces that end in the cutter's curve.
const MOST_ROUNDED_SPACES : Int32 = 250

///|
fn spline_failure(e : @shaftspline.Failure) -> Failure {
  Invalid(e.words())
}

///|
/// The round face the teeth are cut into, and the end of it they start from.
priv struct SplineSeat {
  body : Int32
  face : Int32
  radius : Double
  at : @shaftspline.Seat
}

///|
/// The round faces of a body.
priv struct RoundFaces {
  brep : @brep.Brep
  facing : BoneBody
}

///|
fn RoundFaces::of(brep : @brep.Brep) -> RoundFaces {
  { brep, facing: BoneBody::of(brep), }
}

///|
/// The face as a round one, and whether it is the inside of a hole (`exact_cylinder`).
fn RoundFaces::get(
  self : RoundFaces,
  face : Int32,
) -> (@shaftspline.RoundFace, Bool)? raise Failure {
  guard self.brep.faces.get(face) is Some(own) &&
    own.surface is Cylinder(frame~, radius~) &&
    @geom.directed_unit(frame.x_axis.cross(frame.y_axis)) is Some(axis) &&
    self.facing.forward[face] is Some(out) else {
    return None
  }
  let axis = if axis.x + axis.y * 1.0e-3 + axis.z * 1.0e-6 < 0.0 {
    -axis
  } else {
    axis
  }
  let (start, end) = face_extent(self.brep, face, frame.origin, axis) catch {
    NotCovered(_) => raise NotCovered("a spline on a face like this")
    e => raise e
  }
  Some(({ axis_point: frame.origin, axis, radius, start, end, }, !out))
}

///|
/// How far a point is from a round face: off its cylinder, and past its ends.
fn off_round_face(face : @shaftspline.RoundFace, p : @values.Vec3) -> Double {
  let along = (p - face.axis_point).dot(face.axis)
  face.off(p) + fmax(fmax(face.start - along, along - face.end), 0.0)
}

///|
/// How large the body is, for how far off a pick may lie (`Body::size`).
fn Shape::span(self : Shape) -> Double {
  EdgeTable::of(self).map_or(0.0, table => table.span())
}

///|
/// The round face of a body at a point (`cylinder_face_at`): the nearest, where the nearest is a
/// round one.
fn round_face_at(
  shape : Shape,
  p : @values.Vec3,
) -> (Int32, @shaftspline.RoundFace, Bool)? raise Failure {
  guard shape.brep is Some(brep) else { return None }
  let size = shape.span()
  let tol = fmax(size * 1.0e-3, 1.0e-3)
  let far = face_distances(brep, p)
  let nearest = far.iter().fold(init=@double.infinity, (m, d) => fmin(m, d))
  if !(nearest <= size * 0.05) {
    return None
  }
  let faces = RoundFaces::of(brep)
  let eps = fmax(size * 1.0e-12, 1.0e-12)
  let mut best : (Double, (Int32, @shaftspline.RoundFace, Bool)?)? = None
  for k, d in far {
    if !(d <= nearest + tol) {
      continue
    }
    let round = faces.get(k).map(r => (k, r.0, r.1))
    let off = match round {
      Some(r) => fmin(d, off_round_face(r.1, p))
      None => d
    }
    let better = match best {
      None => true
      Some((least, was)) =>
        off < least - eps ||
        ((off - least).abs() <= eps && was is None && round is Some(_))
    }
    if better {
      best = Some((off, round))
    }
  }
  best.bind(b => b.1)
}

///|
/// The round face a pick without a name means (`round_face_at`).
fn Run::spline_face(
  self : Run,
  f : Feature,
  p : @values.Vec3,
  bore : Bool,
) -> (Int32, Int32, @shaftspline.RoundFace, Bool)? raise Failure {
  let found = []
  for i, body in self.bodies {
    guard body.shape.brep is Some(_) else {
      raise NotCovered("`\{body.name}`, which this step works on,")
    }
    if round_face_at(body.shape, p) is Some((face, round, inside)) {
      found.push((i, face, round, inside))
    }
  }
  let asked = found.filter(r => r.3 == bore)
  let found = if asked.is_empty() { found } else { asked }
  let own = found.filter(r => self.bodies[r.0].component == f.component)
  let found = if own.is_empty() { found } else { own }
  let mut best : (Double, (Int32, Int32, @shaftspline.RoundFace, Bool))? = None
  for r in found {
    let off = r.2.off(p)
    if !(best is Some((least, _)) && !(off < least)) {
      best = Some((off, r))
    }
  }
  best.map(b => b.1)
}

///|
/// Where the teeth of a picked shaft or bore are cut (`seat_at`).
fn Run::spline_seat(
  self : Run,
  f : Feature,
  key : String,
  names : Array[String],
  bore : Bool,
) -> SplineSeat? raise Failure {
  guard field(f.fields, key) is Some(stored) else { return None }
  guard points_in(Some([stored])) is Some([p]) else {
    raise Invalid("damaged design: `\{key}` is not a point")
  }
  let what = if bore { "bore" } else { "shaft" }
  // The names are in the order of the points that are there.
  let given = ["shaft", "shaft_start", "bore", "bore_start"].filter(k => {
    field(f.fields, k) is Some(_)
  })
  let name_of = (key : String) => {
    given
    .search(key)
    .bind(k => names.get(k))
    .bind(name => if name == "" { None } else { Some(name) })
  }
  let mut p = p
  let found = if name_of(key) is Some(name) {
    let picked = self.picked_faces(f, "Shaft Spline", None, [p], [name])
    guard self.bodies[picked.body].shape.brep is Some(brep) else {
      raise NotCovered(
        "`\{self.bodies[picked.body].name}`, which this step works on,",
      )
    }
    let face = picked.faces[0]
    match RoundFaces::of(brep).get(face) {
      Some((round, inside)) => {
        // A point that is off its face now goes with it.
        let along = (p - round.axis_point).dot(round.axis)
        let past = fmin(fmax(along, round.start), round.end) - along
        p = p + round.axis.scale(past)
        Some((picked.body, face, round, inside))
      }
      None => None
    }
  } else {
    if self.unsure {
      raise NotCovered("what it needs from an earlier step")
    }
    self.spline_face(f, p, bore)
  }
  guard found is Some((body, face, round, inside)) else {
    raise Invalid(
      "no round face where the \{what} was picked: pick the \{if bore { "inside of a round bore" } else { "outside of a round shaft" }}",
    )
  }
  if inside != bore {
    raise Invalid(
      if bore {
        "the face picked as the bore is the outside of a shaft: pick the inside of a bore"
      } else {
        "the face picked as the shaft is the inside of a bore: pick the outside of a shaft"
      },
    )
  }
  let start_key = "\{key}_start"
  let start = match field(f.fields, start_key) {
    None => None
    Some(stored) =>
      match points_in(Some([stored])) {
        Some([at]) =>
          Some(self.spline_start(f, name_of(start_key), at, round.axis))
        _ => raise Invalid("damaged design: `\{start_key}` is not a point")
      }
  }
  match round.seat(p, start) {
    Ok(at) => Some({ body, face, radius: round.radius, at, })
    Err(NoDirection) => raise Invalid("the \{what}'s axis has no direction")
    Err(NoPlane) => raise Invalid("no plane square to the \{what}'s axis")
    Err(NoSize) => raise Invalid("the \{what}'s round face has no size")
  }
}

///|
/// The point that marks the end the teeth start from, on the face it was picked on where that is
/// now. Where the face is gone the point says the end as well.
fn Run::spline_start(
  self : Run,
  f : Feature,
  name : String?,
  p : @values.Vec3,
  axis : @values.Vec3,
) -> @values.Vec3 raise Failure {
  guard name is Some(name) else { return p }
  let finder = FaceFinder::new(self, f)
  match finder.locate(None, face_written_now(name), p) {
    At(b, i) => {
      if !finder.on(b, finder.halves(b, i), p, saved_reach).is_empty() {
        return p
      }
      match flat_side(finder.table(b).brep.faces[i].surface) {
        Some((q, n)) if n.cross(axis).len() <= 1.0e-9 * n.len() =>
          p + axis.scale((q - p).dot(axis))
        _ => raise NotCovered("finding the face `\{elided(name)}` again")
      }
    }
    _ => p
  }
}

///|
/// What a Shaft Spline asks for, its expressions worked out.
fn Run::spline_numbers(
  self : Run,
  f : Feature,
  shaft : Bool,
  bore : Bool,
  key : StringBuilder,
) -> @shaftspline.Numbers raise Failure {
  let value = (name : String, kind : @expr.Kind) => {
    let x = self.value_of(f.fields, name, kind)
    key.write_string("|\{name}=\{bits(x)}")
    x
  }
  let teeth = value("teeth", Unitless)
  if !(@values.is_finite(teeth) &&
    teeth.trunc() == teeth &&
    teeth >= 0.0 &&
    teeth <= 4294967295.0) {
    raise Invalid("`teeth` must be a whole number")
  }
  let some = (name : String, kind : @expr.Kind) => {
    if field(f.fields, name) is Some(_) {
      Some(value(name, kind))
    } else {
      None
    }
  }
  let long = key => some(key, Length)
  let plain = key => some(key, Unitless)
  let angle = key => some(key, Angle).map(a => a * (180.0 / HALF_TURN))
  let word = (name : String, other : String, words : Array[String]) => {
    let word = f.text(name, other)
    guard words.contains(word) else {
      raise Failure::Invalid("damaged design: `\{name}` is `\{word}`")
    }
    key.write_string("|\{word}")
    word
  }
  let kind : @shaftspline.Kind = match
    word("form", "", ["involute", "straight", "serration"]) {
    "involute" => Involute
    "straight" => Straight
    _ => Serration
  }
  let make : @shaftspline.Make = match
    word("make", "both", ["shaft", "hub", "both"]) {
    "shaft" => Shaft
    "hub" => Hub
    _ => Both
  }
  let picked = shaft || bore
  let on_shaft = shaft || (!picked && !(make is Hub))
  let on_hub = bore || (!picked && !(make is Shaft))
  let only = (here : Bool, x : Double?) => if here { x } else { None }
  {
    kind,
    make: if picked {
      Shaft
    } else {
      make
    },
    // More than any spline has: refused with the others that are too many.
    teeth: fmin(teeth, 1.0e9).to_int(),
    length: value("length", Length),
    modul: long("module"),
    pressure_angle: angle("pressure_angle"),
    addendum: plain("addendum"),
    dedendum: plain("dedendum"),
    root_fillet: plain("root_fillet"),
    profile_shift: plain("profile_shift"),
    thinning: long("thinning"),
    hub_addendum: plain("hub_addendum"),
    tip_clearance: long("tip_clearance"),
    form_clearance: long("form_clearance"),
    major_diameter: long("major_diameter"),
    minor_diameter: long("minor_diameter"),
    tooth_width: long("tooth_width"),
    flank_angle: angle("flank_angle"),
    root_round: long("root_round"),
    tip_corner: match
      word("tip_corner", "plain", ["plain", "chamfered", "rounded"]) {
      "plain" => Plain
      "chamfered" => Chamfered
      _ => Rounded
    },
    tip_size: long("tip_size"),
    major_clearance: long("major_clearance"),
    minor_clearance: long("minor_clearance"),
    hub_tip_round: long("hub_tip_round"),
    side_clearance: Some(value("side_clearance", Length)),
    hub_root_round: long("hub_root_round"),
    hub_diameter: only(!picked, long("hub_diameter")),
    master: match word("master", "none", ["none", "tooth_out", "wide_tooth"]) {
      "none" => None
      "tooth_out" => Some(ToothLeftOut)
      _ => Some(WideTooth)
    },
    master_angle: angle("master_angle"),
    cutter_diameter: only(shaft, long("cutter_diameter")),
    end_chamfer: only(on_shaft, long("end_chamfer")),
    entry_chamfer: only(on_hub, long("entry_chamfer")),
    end_chamfer_distance2: only(on_shaft, long("end_chamfer_distance2")),
    end_chamfer_angle: only(on_shaft, angle("end_chamfer_angle")),
    entry_chamfer_distance2: only(on_hub, long("entry_chamfer_distance2")),
    entry_chamfer_angle: only(on_hub, angle("entry_chamfer_angle")),
  }
}

///|
fn Run::shaft_spline_step(self : Run, f : Feature) -> Unit raise Failure {
  let names = f.names("face_names")
  let shaft = self.spline_seat(f, "shaft", names, false)
  let bore = self.spline_seat(f, "bore", names, true)
  let key = StringBuilder()
  key.write_string("spline|\{f.id}")
  let asked = self.spline_numbers(f, shaft is Some(_), bore is Some(_), key)
  let asked = match shaft {
    Some(seat) => {
      key.write_string("|\{bits(seat.radius)}")
      asked.fit_to_shaft(seat.radius)
    }
    None => asked
  }
  let plan = asked.plan() catch { e => raise spline_failure(e) }
  let work : SplineWork = { run: self, f, asked, plan, key: key.to_string(), }
  if shaft is None && bore is None {
    work.new_parts()
    return
  }
  if shaft is Some(seat) {
    work.cut_shaft(seat)
  }
  if bore is Some(seat) {
    work.cut_bore(seat)
  }
}

///|
priv struct SplineWork {
  run : Run
  f : Feature
  asked : @shaftspline.Numbers
  plan : @shaftspline.Plan
  /// Tells it from any other.
  key : String
}

///|
/// The angle tooth 0 is at.
fn SplineWork::zero(self : SplineWork) -> Double {
  match self.plan.master {
    Some(m) => m.placement.turn
    None => 0.0
  }
}

///|
/// A tool of the step ready for a boolean, its faces called `role` of their segments, and its
/// ends `caps`.
fn SplineWork::tool(
  self : SplineWork,
  brep : @brep.Brep,
  roles : Array[Array[String]],
  key : String,
) -> Operand {
  {
    brep,
    names: made_names(roles, self.f.id),
    key: "\{self.key}|\{key}",
    trace: None,
  }
}

///|
/// The prism over a region whose segments' faces have these names, loop by loop.
fn SplineWork::prism(
  self : SplineWork,
  plane : @values.Plane,
  region : @values.Region2,
  names : Array[Array[String]],
  span : (Double, Double),
  caps : (String, String),
  key : String,
  joints~ : Array[@values.Vec2] = [],
) -> Operand raise Failure {
  let (whole, pieces) = whole_arcs(region)
  let made = @extrude.extrude_region(
    plane,
    whole,
    span.0,
    span.1,
    one_curve=@shaftspline.one_curve(joints),
  ) catch {
    e => raise extrude_failure(e)
  }
  let roles = made.origins.map(origin => {
    match origin {
      StartCap => [caps.0]
      EndCap => [caps.1]
      Side(loop_~, segments~) => segment_roles(names, pieces, loop_, segments)
    }
  })
  self.tool(
    made.brep,
    roles,
    "\{key}|\{plane_key(plane)}|\{bits(span.0)}|\{bits(span.1)}",
  )
}

///|
/// The names of the segments a face was swept from, in order: the first is what it is called.
fn segment_roles(
  names : Array[Array[String]],
  pieces : Array[Array[Array[Int32]]],
  loop_ : Int32,
  segments : Array[Int32],
) -> Array[String] {
  let roles = []
  for s in segments {
    guard pieces.get(loop_) is Some(row) && row.get(s) is Some(drawn) else {
      return []
    }
    for k in drawn {
      guard names.get(loop_) is Some(own) && own.get(k) is Some(name) else {
        return []
      }
      if !roles.contains(name) {
        roles.push(name)
      }
    }
  }
  roles.sort()
  roles
}

///|
fn circle_loop(radius : Double) -> @values.Loop2 {
  @values.Loop2::circle(@values.vec2_zero, radius)
}

///|
/// A round prism, or a ring where there is a hole.
fn SplineWork::ring(
  self : SplineWork,
  plane : @values.Plane,
  outer : (Double, String),
  hole : (Double, String)?,
  span : (Double, Double),
) -> Operand raise Failure {
  let region : @values.Region2 = {
    outer: circle_loop(outer.0),
    holes: match hole {
      Some((r, _)) => [circle_loop(r)]
      None => []
    },
  }
  let inner = match hole {
    Some((_, name)) => [[name]]
    None => []
  }
  let inside = match hole {
    Some((r, _)) => bits(r)
    None => ""
  }
  let key = "ring|\{outer.1}|\{bits(outer.0)}|\{inside}"
  self.prism(plane, region, [[outer.1], ..inner], span, ("start", "end"), key)
}

///|
fn SplineWork::outline(
  self : SplineWork,
  hub~ : Bool,
) -> (@shaftspline.OutlineLoop, Array[String]) raise Failure {
  let outline = if hub { self.plan.pair.hub } else { self.plan.pair.shaft }
  let made = outline.as_loop(0.0) catch { e => raise spline_failure(e) }
  let between = if hub { "tooth" } else { "space" }
  (made, made.names(between, self.plan.made.teeth, self.zero()))
}

///|
/// What a boolean leaves of a body.
fn SplineWork::after(
  self : SplineWork,
  name : String,
  shape : Shape,
  tool : Operand,
  kind : BooleanKind,
  what : String,
) -> Shape raise Failure {
  let made = self.run.after_boolean(self.f, name, shape, tool, kind)
  if made.brep is None {
    raise Invalid(what)
  }
  made
}

///|
/// The parameters a refusal about one of the spline's own chamfers names.
priv struct ChamferKeys {
  size : String
  /// What sets how far it goes across the end, and whether that is an angle.
  across : String
  by_angle : Bool
}

///|
fn ChamferKeys::of(n : @shaftspline.Numbers, end~ : Bool) -> ChamferKeys {
  let (size, distance2, angle) = if end {
    ("end_chamfer", n.end_chamfer_distance2, n.end_chamfer_angle)
  } else {
    ("entry_chamfer", n.entry_chamfer_distance2, n.entry_chamfer_angle)
  }
  let (across, by_angle) = match (distance2, angle) {
    (Some(_), _) => ("\{size}_distance2", false)
    (None, Some(_)) => ("\{size}_angle", true)
    _ => (size, false)
  }
  { size, across, by_angle, }
}

///|
fn ChamferKeys::reaches_axis(
  self : ChamferKeys,
  size : @shaftspline.Chamfer,
  most : Double,
) -> Failure {
  if self.by_angle {
    Invalid(
      "`\{self.across}` takes the chamfer \{show_mm(size.radial)} mm in from the major diameter, and it must be less than \{show_mm(most)} mm: the chamfer would reach the axis; make the angle smaller",
    )
  } else {
    Invalid(
      "`\{self.across}` must be less than \{show_mm(most)} mm: the chamfer would reach the axis",
    )
  }
}

///|
fn ChamferKeys::not_in_bore(self : ChamferKeys, radius : Double) -> Failure {
  Invalid(
    "`\{self.across}` cannot be cut in a bore of \{show_mm(2.0 * radius)} mm",
  )
}

///|
/// The tool of a chamfer at a seat's end: its section turned once about the axis from `seam`.
/// Its slope is called `name`.
fn SplineWork::chamfer_tool(
  self : SplineWork,
  at : @shaftspline.Seat,
  section : @shaftspline.ChamferSection,
  seam : Double,
  name : String,
) -> Operand raise Failure {
  let through = at.chamfer_plane(seam)
  let region : @values.Region2 = {
    outer: @values.Loop2::polygon(section.points),
    holes: [],
  }
  let made = @primitives.revolve_region(
    through,
    region,
    @values.vec2_zero,
    @values.vec2(0.0, 1.0),
    TAU,
  ) catch {
    e => raise primitive_failure(e)
  }
  let roles = made.origins.map(from => {
    match from {
      StartCap => ["chamfer:tool:start"]
      EndCap => ["chamfer:tool:end"]
      Segment(segments~, ..) => {
        let roles = segments.map(k => {
          if k == section.slope {
            name
          } else {
            "\{name}:tool:\{k}"
          }
        })
        roles.sort()
        roles
      }
      Named(_) => []
    }
  })
  let points = section.points.map(p => "\{bits(p.x)},\{bits(p.y)}")
  self.tool(
    made.brep,
    roles,
    "\{name}|\{plane_key(through)}|\{points.join(",")}|\{bits(at.inward)}",
  )
}

///|
/// The new shaft and hub at the origin, along z.
fn SplineWork::new_parts(self : SplineWork) -> Unit raise Failure {
  let { run, f, asked: n, plan, .. } = self
  let xy : @values.Plane = {
    origin: @values.vec3_zero,
    x: @values.vec3_x,
    y: @values.vec3_y,
  }
  let mut made = 0
  let add = (tool : Operand, chamfer : (@shaftspline.Chamfer, Bool)?, base) => {
    let base = match f.body_names.get(made) {
      Some(name) if !name.trim().is_empty() => name
      _ => base
    }
    let name = run.unique_name(base)
    let mut part = run.one("spline|\{tool.key}\{run.naming_key(name)}", () => {
      let names = derived_names(
        tool.names.mapi((i, _) => [(0, i)]),
        [tool.names],
        adjacent_faces(tool.brep),
        () => face_middles(tool.brep),
        run.document.format >= 29,
        f.id,
      )
      Shape::new(Some(tool.brep), run.names_in(name, names))
    })
    if chamfer is Some((size, hub)) {
      part = self.chamfer_ends(name, part, size, hub~)
    }
    run.add(f, name, part)
    made += 1
  }
  let span = (0.0, n.length)
  if !(n.make is Hub) {
    let (outline, names) = self.outline(hub=false)
    let part = self.prism(
      xy,
      { outer: { segs: outline.segs, }, holes: [], },
      [names],
      span,
      ("bottom", "top"),
      "shaft",
      joints=outline.joints,
    )
    add(part, plan.end_chamfer.map(c => (c, false)), "Spline Shaft")
  }
  if !(n.make is Shaft) {
    guard n.hub_diameter is Some(across) else {
      raise Invalid(
        "`hub_diameter` is required to make the hub (mm, its outside diameter)",
      )
    }
    let (outline, names) = self.outline(hub=true)
    let part = self.prism(
      xy,
      { outer: circle_loop(across / 2.0), holes: [{ segs: outline.segs, }], },
      [["side"], names],
      span,
      ("bottom", "top"),
      "hub",
      joints=outline.joints,
    )
    add(part, plan.entry_chamfer.map(c => (c, true)), "Spline Hub")
  }
}

///|
/// A new part with the spline's own chamfer on both ends.
fn SplineWork::chamfer_ends(
  self : SplineWork,
  name : String,
  part : Shape,
  size : @shaftspline.Chamfer,
  hub~ : Bool,
) -> Shape raise Failure {
  let { plan, asked: n, .. } = self
  let (least, most) = if hub {
    plan.pair.hub.radii
  } else {
    plan.pair.shaft.radii
  }
  let margin = @shaftspline.tool_margin(most - least)
  let radius = if hub { least } else { most }
  let seam = if hub { plan.hub_seam } else { plan.shaft_seam }
  let keys = ChamferKeys::of(n, end=!hub)
  let chamfer : @shaftspline.EndChamfer = {
    radius,
    radial: size.radial,
    axial: size.axial,
    past: 0.0,
    flush: None,
  }
  guard chamfer.section(margin, outside=!hub) is Some(section) else {
    raise if hub {
      keys.not_in_bore(radius)
    } else {
      keys.reaches_axis(size, radius - margin)
    }
  }
  let seat : @shaftspline.Seat = {
    plane: { origin: @values.vec3_zero, x: @values.vec3_x, y: @values.vec3_y, },
    inward: 1.0,
    room: n.length,
    at: @values.vec3(radius, 0.0, 0.0),
  }
  let mut part = part
  for end in [(seat, "chamfer"), (seat.far_end(), "chamfer:far")] {
    part = self.after(
      name,
      part,
      self.chamfer_tool(end.0, section, seam, end.1),
      Cut,
      "`\{keys.size}`: the chamfer removed everything",
    )
  }
  part
}

///|
/// The round face a splined shaft or hub is picked by, in the frame of its component.
pub struct SplinePick {
  radius : Double
  /// A point on the end the teeth start from: beside the rim, or on the axis.
  start : @values.Vec3?
}

///|
/// The round face at `p`, None where there is none of the asked kind (`shaft_radius_at`,
/// `spline_start_at`).
pub fn Model::spline_pick(
  self : Model,
  p : @values.Vec3,
  bore~ : Bool,
) -> SplinePick? {
  let mut best : (Double, @brep.Brep, @shaftspline.RoundFace)? = None
  for body in self.own_bodies() {
    guard body.shape.brep is Some(brep) else { continue }
    let found = round_face_at(body.shape, p) catch { _ => None }
    guard found is Some((_, round, inside)) && inside == bore else { continue }
    let off = off_round_face(round, p)
    if !(best is Some((least, _, _)) && !(off < least)) {
      best = Some((off, brep, round))
    }
  }
  guard best is Some((_, brep, round)) else { return None }
  let starts = round.starts(p, bore~)
  let on = 1.0e-9 * (1.0 + round.radius)
  let mut start = None
  for k, at in starts {
    let near = k == starts.length() - 1 ||
      (face_distances(brep, at) catch { _ => [] }).any(d => d <= on)
    if near {
      start = Some(at)
      break
    }
  }
  Some({ radius: round.radius, start, })
}

///|
/// The names of the faces at some points, as a step that picks them saves them: "" where no body
/// has one (`face_names_at`).
pub fn Model::names_at(
  self : Model,
  points : Array[@values.Vec3],
) -> Array[String] {
  points.map(p => {
    let mut best : (Double, String)? = None
    for body in self.own_bodies() {
      guard body.shape.brep is Some(brep) else { continue }
      let far = face_distances(brep, p) catch { _ => continue }
      let size = body.shape.span()
      let tol = fmax(size * 1.0e-3, 1.0e-3)
      let mut nearest : (Double, Int32)? = None
      for k, d in far {
        if d <= tol && !(nearest is Some((least, _)) && !(d < least - 1.0e-9)) {
          nearest = Some((d, k))
        }
      }
      guard nearest is Some((d, k)) else { continue }
      if !(best is Some((least, _)) && !(d < least - 1.0e-9)) {
        best = Some((d, body.shape.faces[k].name))
      }
      if d <= 1.0e-9 {
        break
      }
    }
    match best {
      Some((_, name)) => name
      None => ""
    }
  })
}

///|
/// Names no body has yet, one for each of `bases`: the base itself, or `base (2)` and on.
pub fn Model::free_body_names(
  self : Model,
  bases : Array[String],
) -> Array[String] {
  let taken = Set::from_iter(self.own_bodies().iter().map(b => b.name))
  bases.map(base => {
    let name = unique_among(taken, base)
    taken.insert(name) |> ignore
    name
  })
}
