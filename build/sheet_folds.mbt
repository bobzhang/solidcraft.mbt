// The Fold and the Jog of a sheet in the timeline: `surface_fold_sheet`, `SheetFold` and
// `SheetJog` of
// `crates/doc/src/eval_more.rs`, and `fold_cap_pieces` of `crates/doc/src/history_names.rs`. The
// folding is `sheetmetal`'s.

///|
/// The line a fold or a jog is drawn along: its sketch line, else its two points. `None` where the
/// sketch, or the line, is gone, or is no line; the step then says why.
fn Run::fold_line(
  self : Run,
  f : Feature,
  what : String,
) -> (@values.Vec3, @values.Vec3) raise Failure {
  if field(f.fields, "curve") is Some(String(id)) &&
    whole(f.fields.get("sketch")) is Some(sketch) {
    let ss = self.sketch_for(f, sketch)
    guard ss.sketch.curve_index(id) is Some(i) else {
      raise Unknown("curve `\{id}`")
    }
    guard drawn_pieces(ss.sketch, i) is [Line(a~, b~)] else {
      raise Invalid("the \{what} line must be a sketch line")
    }
    return (ss.plane.to_world(a), ss.plane.to_world(b))
  }
  let ends = [field(f.fields, "a"), field(f.fields, "b")].map(p => {
    p.unwrap_or(Json::null())
  })
  guard points_in(Some(Json::array(ends))) is Some([a, b]) else {
    raise Invalid("damaged design: `a` and `b` are not points")
  }
  (a, b)
}

///|
/// The body whose sheet a fold's line lies on: the named one, else the first with a flat panel
/// under it.
fn Run::sheet_under(
  self : Run,
  f : Feature,
  a : @values.Vec3,
  b : @values.Vec3,
) -> Int32? raise Failure {
  let body = body_field(f)
  let i = if body is Some(_) {
    guard self.sheet_for(body, _ => true) is Some(i) else { return None }
    i
  } else {
    let all = self.sheets()
    if all.any(s => self.bodies[s.0].component != f.component) {
      raise NotCovered("finding a sheet among several components'")
    }
    if all.any(s => s.1.lost is Some(_)) {
      if all is [(i, _)] {
        ignore(self.workable(i))
      }
      raise NotCovered("finding a sheet beside one that was changed")
    }
    let mut found = None
    for s in all {
      if found is None && parsed(() => s.1.sheet.takes_fold(a, b)) {
        found = Some(s.0)
      }
    }
    guard found is Some(i) else { return None }
    i
  }
  if self.bodies[i].component != f.component {
    raise NotCovered("sheet metal work on a body of another component")
  }
  Some(i)
}

///|
const BORED : String = "a hole drilled along the panel"

///|
/// The outline of a bore's tool seen square to the panel it lies in.
fn bore_sides(tool : @brep.Brep) -> Array[@values.Seg2] {
  for face in tool.faces {
    guard face.surface is Cylinder(frame~, radius~) else { continue }
    let axis = frame.x_axis.cross(frame.y_axis)
    let along = tool.vertices.map(v => (v.point - frame.origin).dot(axis))
    let lo = along.iter().fold(init=@double.infinity, (m, s) => fmin(m, s))
    let hi = along.iter().fold(init=@double.neg_infinity, (m, s) => fmax(m, s))
    let at = (s : Double, side : Double) => {
      @values.vec2(
        frame.origin.x + axis.x * s - axis.y * side,
        frame.origin.y + axis.y * s + axis.x * side,
      )
    }
    let corners = [
      at(lo, -radius),
      at(hi, -radius),
      at(hi, radius),
      at(lo, radius),
    ]
    return Array::makei(4, i => {
      @values.Seg2::Line(a=corners[i], b=corners[(i + 1) % 4])
    })
  }
  []
}

///|
/// How far each pocket of a sheet reaches in its panel's chart.
fn Metal::footprints(
  self : Metal,
  body : @brep.Brep,
) -> Array[@sheetmetal.Footprint] raise Failure {
  self.pockets.map(p => {
    if p.turn is Along {
      return { panel: p.panel, edges: bore_sides(p.tool.brep), what: BORED, }
    }
    let chart = self.chart(p.panel)
    let tool = p.tool.at(chart)
    guard chart.inverse() is Some(back) &&
      boolean_brep(body, tool.brep, Intersect) is Some((chip, _)) else {
      raise Failure::NotCovered("a fold of a sheet with a pocket out of it")
    }
    let edges : Array[@values.Seg2] = []
    let flat = (p : @values.Vec3) => {
      let q = back.point(p)
      @values.vec2(q.x, q.y)
    }
    for e in chip.edges {
      match e.curve {
        Line(..) => {
          guard chip.vertices.get(e.vertices.0) is Some(a) &&
            chip.vertices.get(e.vertices.1) is Some(b) else {
            continue
          }
          edges.push(Line(a=flat(a.point), b=flat(b.point)))
        }
        Circle(frame~, radius~) =>
          edges.push(
            Arc(
              center=flat(frame.origin),
              radius~,
              start=0.0,
              sweep=@values.TAU,
            ),
          )
        _ =>
          raise Failure::NotCovered(
            "a fold of a sheet with a pocket of free curves",
          )
      }
    }
    let sunk = chip.faces.any(f => f.surface is Cone(..))
    (
      {
        panel: p.panel,
        edges,
        what: if sunk {
          "a countersink"
        } else {
          "a pocket"
        },
      } : @sheetmetal.Footprint)
  })
}

///|
/// The side a fold or a jog keeps where it is, as the design has it.
fn stays_field(f : Feature) -> @sheetmetal.FoldSide? raise Failure {
  match field(f.fields, "stays") {
    None => None
    Some(String("left")) => Some(Left)
    Some(String("right")) => Some(Right)
    _ => raise Invalid("damaged design: `stays` is no side")
  }
}

///|
/// Which side of its line stays where it is for a fold or a jog about to be added to the design as
/// it is now, "left" or "right", to be saved in its `stays` in place of `fixed` (`settle_side` of
/// crates/engine/src/cmd/sheet.rs). `kind` and `fields` are the step's, `component` the one it is
/// added to. None where it can't be told: the step decides as it is evaluated, or fails. `Err`:
/// the fixed point is not on the sheet, and the command refuses it.
pub fn Model::side_that_stays(
  self : Model,
  kind : String,
  fields : Map[String, Json],
  component~ : UInt64 = 0,
) -> Result[String?, String] {
  guard kind is ("sheet_fold" | "sheet_jog") && !fields.contains("stays") else {
    return Ok(None)
  }
  let f : Feature = {
    id: 0xffffffffffffffffUL,
    name: "",
    kind,
    component,
    suppressed: false,
    body_names: [],
    fields,
  }
  let fixed = fixed_field(f) catch { _ => return Ok(None) }
  let found = self.run.fold_ground(f) catch { _ => None }
  guard found is Some((metal, (a, b), pockets)) else { return Ok(None) }
  if fixed is Some(p) {
    let near = fmax(metal.sheet.rule().thickness * 1.0e-3, 1.0e-6)
    let on = metal.sheet.touches(p, near) catch { _ => true }
    if !on {
      return Err(
        "the fixed point (\{fixed3(p.x)}, \{fixed3(p.y)}, \{fixed3(p.z)}) is not on the sheet: pick a point on the face of the side that stays",
      )
    }
  }
  let side = self.run.kept_side(f, metal, (a, b), fixed, pockets) catch {
    _ => return Ok(None)
  }
  Ok(
    Some(
      match side {
        Left => "left"
        Right => "right"
      },
    ),
  )
}

///|
/// The sheet a fold or a jog lies on, its line, and what is cut into the panels.
fn Run::fold_ground(
  self : Run,
  f : Feature,
) -> (Metal, (@values.Vec3, @values.Vec3), Array[@sheetmetal.Footprint])? raise Failure {
  let line = self.fold_line(f, "fold")
  guard self.sheet_under(f, line.0, line.1) is Some(i) else { return None }
  let metal = self.workable(i)
  if metal.sheet.is_unfolded() {
    return None
  }
  let pockets = if metal.pockets.is_empty() {
    []
  } else {
    metal.footprints(parsed(() => metal.sheet.body(feature="F\{f.id}")).body)
  }
  Some((metal, line, pockets))
}

///|
fn Run::kept_side(
  self : Run,
  f : Feature,
  metal : Metal,
  line : (@values.Vec3, @values.Vec3),
  fixed : @values.Vec3?,
  pockets : Array[@sheetmetal.Footprint],
) -> @sheetmetal.FoldSide raise Failure {
  let angle = self.value_of(f.fields, "angle", Angle)
  let radius = self.fold_radius(f, metal)
  let position = if f.kind == "sheet_jog" {
    "start"
  } else {
    f.text("position", "centerline")
  }
  parsed(() => {
    metal.sheet.side_kept(
      line.0,
      line.1,
      angle~,
      radius~,
      position~,
      flip=is_on(f.fields, "flip"),
      fixed?,
      as_before=is_on(f.fields, "side_as_before"),
      pockets~,
    )
  })
}

///|
/// Where a fold or a jog was asked to stay put.
fn fixed_field(f : Feature) -> @values.Vec3? raise Failure {
  match field(f.fields, "fixed") {
    None => None
    Some(json) => {
      guard points_in(Some(Json::array([json]))) is Some([p]) else {
        raise Invalid("damaged design: `fixed` is not a point")
      }
      Some(p)
    }
  }
}

///|
fn Run::sheet_fold_step(self : Run, f : Feature) -> Unit raise Failure {
  f.only("a fold", [
    "sketch", "curve", "a", "b", "angle", "radius", "position", "flip", "fixed",
    "stays", "side_as_before", "body",
  ])
  let body = body_field(f)
  if self.sheets().is_empty() {
    ignore(self.fold_line(f, "fold"))
    raise no_sheet(body)
  }
  let (a, b) = self.fold_line(f, "fold")
  guard self.sheet_under(f, a, b) is Some(i) else {
    raise match body {
      None => Invalid("the fold line must lie on a flat face of the sheet")
      Some(_) => no_sheet(body)
    }
  }
  let metal = self.workable(i)
  if metal.sheet.is_unfolded() {
    raise Invalid("refold the sheet before folding it")
  }
  let angle = self.value_of(f.fields, "angle", Angle)
  let radius = self.fold_radius(f, metal)
  let position = f.text("position", "centerline")
  let flip = is_on(f.fields, "flip")
  let as_before = is_on(f.fields, "side_as_before")
  let stays = stays_field(f)
  let fixed = fixed_field(f)
  let key = "\{bits(angle)}|\{bits(radius)}|\{position}|\{flip}\{as_before}"
  self.fold_sheet(f, i, metal, (a, b), fixed, stays, key, pockets => {
    metal.sheet.fold(
      a,
      b,
      angle~,
      radius~,
      position~,
      flip~,
      fixed?,
      stays?,
      as_before~,
      pockets~,
      feature="F\{f.id}",
    )
  })
}

///|
fn Run::sheet_jog_step(self : Run, f : Feature) -> Unit raise Failure {
  f.only("a jog", [
    "sketch", "curve", "a", "b", "offset", "measure", "angle", "radius", "position",
    "flip", "fixed", "stays", "body",
  ])
  let (a, b) = self.fold_line(f, "jog")
  guard self.sheet_under(f, a, b) is Some(i) else {
    raise Invalid("the jog line must lie on a flat face of a sheet metal body")
  }
  let metal = self.workable(i)
  if metal.sheet.is_unfolded() {
    raise Invalid("refold the sheet before jogging it")
  }
  let offset = self.value_of(f.fields, "offset", Length)
  let angle = self.value_of(f.fields, "angle", Angle)
  let radius = self.fold_radius(f, metal)
  let measure = f.text("measure", "outside")
  let position = f.text("position", "start")
  let flip = is_on(f.fields, "flip")
  let stays = stays_field(f)
  let fixed = fixed_field(f)
  let key = "\{bits(offset)}|\{measure}|\{bits(angle)}|\{bits(radius)}|\{position}|\{flip}"
  self.fold_sheet(f, i, metal, (a, b), fixed, stays, key, pockets => {
    metal.sheet.jog(
      a,
      b,
      offset~,
      measure~,
      angle~,
      radius~,
      position~,
      flip~,
      fixed?,
      stays?,
      pockets~,
      feature="F\{f.id}",
    )
  })
}

///|
fn Run::fold_radius(
  self : Run,
  f : Feature,
  metal : Metal,
) -> Double raise Failure {
  match self.length_if(f, "radius") {
    Some(r) => r
    None => self.rule_at(metal).bend_radius
  }
}

///|
/// Body `i`'s sheet as `make` folds it, its pockets on the panels they went with. `key` tells the
/// fold from others along the line `ends`.
fn Run::fold_sheet(
  self : Run,
  f : Feature,
  i : Int32,
  metal : Metal,
  ends : (@values.Vec3, @values.Vec3),
  fixed : @values.Vec3?,
  stays : @sheetmetal.FoldSide?,
  key : String,
  make : (Array[@sheetmetal.Footprint]) -> (@sheetmetal.Made, Array[Int32]) raise @sheetmetal.SheetError,
) -> Unit raise Failure {
  let shape = self.bodies[i].shape
  let footprints = if metal.pockets.is_empty() {
    []
  } else {
    metal.footprints(parsed(() => metal.sheet.body(feature="F\{f.id}")).body)
  }
  let key = [
    points_key([ends.0, ends.1, ..fixed.map_or([], p => [p])]),
    key,
    match stays {
      Some(Left) => "l"
      Some(Right) => "r"
      None => ""
    },
  ].join("|")
  let mut on : Array[Int32] = []
  let made = self.sheet_kept(
    f,
    "\{shape.revision}|\{key}",
    self.bodies[i].name,
    s => {
      ..metal.next(s),
      pockets: metal.pockets.mapi((k, p) => {
        ..p,
        panel: on.get(k).unwrap_or(p.panel),
      }),
    },
    () => {
      let (made, panels) = make(footprints) catch {
        Refused(why) if why.contains(BORED) =>
          raise @sheetmetal.SheetError::NotCovered("a fold across \{BORED}")
        e => raise e
      }
      on = panels
      made
    },
  )
  let name = self.bodies[i].name
  // SolidCraft's bore stays with the part it was in, and so misses the one that folds.
  let made = match made.metal {
    Some(now) if now.pockets
      .iter()
      .zip(metal.pockets.iter())
      .any(p => p.0.turn is Along && p.0.panel != p.1.panel) => {
      let said = "`\{name}`: \{BORED} goes with the side that folds; SolidCraft loses it there"
      self.notes.push(said)
      { ..made, metal: Some({ ..now, remark: Some(said), }), }
    }
    _ => made
  }
  self.change(i, made)
  if made.said.contains(@sheetmetal.ALIKE_SIDES) {
    self.leave(
      i,
      "It may stand the other way round: \{f.name}'s line halves the sheet to within rounding.",
    )
  }
  self.note_dropped(name, metal)
}

///|
/// `names`, with the pieces of a panel's face that folds parted and nothing around them told apart
/// called by what the folds made of each (`F2:bottom#[F30:fold:stay]`). `own` are the faces' names
/// before they were told apart.
fn fold_names(
  names : Array[FaceName],
  own : Array[FaceName],
  roles : Array[Array[String]],
) -> Array[FaceName] {
  let renamed : Array[(Int32, String)] = []
  for i, by in roles {
    guard !by.is_empty() &&
      names.get(i) is Some(now) &&
      own.get(i) is Some(parent) &&
      split_piece(now.name).2 is Some(_) &&
      split_piece(parent.name) is (stem, inherited, None) else {
      continue
    }
    renamed.push((i, piece_name(stem, set_of([..inherited, ..by]), None)))
  }
  let out = names.copy()
  for r in renamed {
    let (i, name) = r
    if renamed.filter(x => x.1 == name).length() == 1 &&
      !names.any(n => n.name == name) {
      let now = names[i]
      out[i] = {
        ..now,
        name,
        synonyms: [..now.synonyms, now.name],
        verified: own[i].verified,
      }
    }
  }
  out
}
