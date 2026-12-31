// The press-in hardware whose mounting holes a sheet metal body has, and what the sheet lacks for
// it. Ported from crates/doc/src/sheet_hardware.rs, crates/doc/src/hardware_catalog.rs and
// `note_press_in_hardware` of crates/doc/src/eval.rs.

///|
/// A mounting hole of press-in hardware in the flat of a sheet metal body.
pub(all) struct PressedIn {
  /// The step that cut it, and its place among all that step cut, from 0.
  feature : UInt64
  copy : Int32
  /// "nut", "flush_nut", "stud" or "standoff".
  kind : String
  /// As written, `M5`.
  thread : String
  /// A stud's or standoff's, in millimetres.
  length : Double?
  /// The id of the part, `nut.m5`.
  part : String
  /// The hole's circle in the flat as a drawing shows it.
  at : @values.Vec2
  radius : Double
  /// A point of the hole's edge on each face of the folded sheet, in the body's own frame: `None`
  /// where the hole is in no flat panel or the body was moved off its sheet.
  edges : (@values.Vec3, @values.Vec3)?
}

///|
/// How far a hole may be from a circle to be the same circle.
const SAME : Double = 1.0e-6

///|
/// How far a mounting hole may be over its size.
const HOLE_TOLERANCE : Double = 0.08

///|
/// The sizes of a kind: the thread, the hole's diameter, the thinnest sheet and the least distance
/// from the hole's centre to an edge.
fn press_in_sizes(kind : String) -> Array[(String, Double, Double, Double)] {
  match kind {
    "nut" =>
      [
        ("M2.5", 4.25, 0.8, 4.8),
        ("M3", 4.25, 0.8, 4.8),
        ("M4", 5.4, 0.8, 6.9),
        ("M5", 6.4, 0.8, 7.1),
        ("M6", 8.75, 1.4, 8.6),
        ("M8", 10.5, 1.4, 9.7),
      ]
    "flush_nut" =>
      [
        ("M2.5", 4.4, 1.5, 6.0),
        ("M3", 4.4, 1.5, 6.0),
        ("M4", 7.4, 1.5, 7.2),
        ("M5", 7.92, 1.5, 8.8),
        ("M6", 8.75, 3.2, 8.8),
      ]
    "stud" =>
      [
        ("M3", 3.0, 1.0, 5.6),
        ("M4", 4.0, 1.0, 7.2),
        ("M5", 5.0, 1.0, 7.2),
        ("M6", 6.0, 1.6, 7.9),
        ("M8", 8.0, 2.4, 9.6),
      ]
    "standoff" =>
      [("M3", 4.2, 1.0, 6.0), ("M4", 7.2, 1.3, 8.0), ("M5", 7.2, 1.3, 8.0)]
    _ => []
  }
}

///|
/// Hardware as a hole keeps it.
#derive(Eq)
priv struct PressIn {
  kind : String
  thread : String
  length : Json?
  part : String
}

///|
fn PressIn::of(f : Feature) -> PressIn? raise Failure {
  let fields = match field(f.fields, "hardware") {
    None => return None
    Some(Object(fields)) => fields
    Some(_) => raise Invalid("damaged design: `hardware` is not a record")
  }
  let text = name => {
    match fields.get(name) {
      Some(String(s)) => s
      _ => raise Failure::Invalid("damaged design: `hardware` has no `\{name}`")
    }
  }
  let kind = text("kind")
  if press_in_sizes(kind).is_empty() {
    raise Invalid("damaged design: `\{kind}` is no press-in hardware")
  }
  Some({
    kind,
    thread: text("thread"),
    length: field(fields, "length"),
    part: text("part"),
  })
}

///|
fn PressIn::label(self : PressIn) -> String {
  if self.kind == "flush_nut" {
    "flush nut"
  } else {
    self.kind
  }
}

///|
/// Its row of the table.
fn PressIn::size(self : PressIn) -> (String, Double, Double, Double)? {
  guard (Some(@threads.read(self.thread)) catch { _ => None }) is Some(read) &&
    read.series is Coarse else {
    return None
  }
  press_in_sizes(self.kind).iter().find_first(s => s.0 == read.designation)
}

///|
/// Whose mounting holes a step cuts: of no hardware, of one, or of several or beside plain ones.
priv enum PressSource {
  Plain
  One(PressIn)
  Mixed
}

///|
fn Run::press_source(
  self : Run,
  f : Feature,
  depth : Int32,
) -> PressSource raise Failure {
  match f.kind {
    "hole" =>
      match PressIn::of(f) {
        Some(h) => One(h)
        None => Plain
      }
    "pattern" | "mirror" if list_in(f.fields, "bodies").is_empty() &&
      depth < MAX_NESTING => {
      let mut found : PressIn? = None
      let mut plain = false
      for id in (self.document.seeds(f) catch { _ => [] }) {
        guard self.document.feature(id) is Some(g) && !g.suppressed else {
          continue
        }
        match self.press_source(g, depth + 1) {
          Mixed => return Mixed
          Plain => plain = true
          One(h) =>
            match found {
              Some(other) if other != h => return Mixed
              _ => found = Some(h)
            }
        }
      }
      match found {
        Some(_) if plain => Mixed
        Some(h) => One(h)
        None => Plain
      }
    }
    _ => Plain
  }
}

///|
/// A length for a message: millimetres to two places.
fn mm2(v : Double) -> String {
  let text = @dxf.fixed(v, 2)
  let mut end = text.length()
  while text[end - 1] == '0' {
    end -= 1
  }
  if text[end - 1] == '.' {
    end -= 1
  }
  text[:end].to_owned()
}

///|
/// A whole circle among the holes of a sheet's flat.
priv struct FlatRound {
  region : @values.Region2
  /// Which of the region's holes it is.
  hole : Int32
  centre : @values.Vec2
  radius : Double
}

///|
/// The whole circles among the holes of `regions`, in the order the original's kernel gives them
/// (`canonical`): by x, then from the top down, as its flat's own y runs the other way.
fn flat_rounds(regions : Array[@values.Region2]) -> Array[FlatRound] {
  let out = []
  let placed = regions.map(r => {
    let mut first : @values.Vec2? = None
    for s in r.outer.segs {
      let p = @profile.Seg2Geom::start(s)
      if first is None || (first is Some(q) && by_place(p, q) < 0) {
        first = Some(p)
      }
    }
    (first.unwrap_or(@values.vec2(0.0, 0.0)), r)
  })
  stable_sort(placed, (a, b) => by_place(a.0, b.0))
  for one in placed {
    let own = []
    let region = one.1
    for hole, h in region.holes {
      if @sheetmetal.round_of(h) is Some((centre, radius)) {
        own.push({ region, hole, centre, radius, })
      }
    }
    stable_sort(own, (a, b) => by_place(a.centre, b.centre))
    out.append(own)
  }
  out
}

///|
/// The circle runs over where one of these bends starts or ends: the original has its flat in
/// parts there, and in none of them a whole circle.
fn FlatRound::over_bend(
  self : FlatRound,
  zones : Array[@values.Region2],
) -> Bool {
  zones.any(z => {
    z.outer.segs.any(s => {
      match s {
        Arc(center~, radius~, ..) => self.is_at(center, radius)
        Line(..) =>
          @profile.Seg2Geom::distance_to(s, self.centre) < self.radius - SAME
        _ => false
      }
    })
  })
}

///|
/// Which of two points of a flat comes first: coordinates that differ by rounding only are equal,
/// and the next decides.
fn by_place(a : @values.Vec2, b : @values.Vec2) -> Int32 {
  let cell = (v : Double) => (v / SAME).round()
  let x = cell(a.x).compare(cell(b.x))
  if x != 0 {
    return x
  }
  cell(-a.y).compare(cell(-b.y))
}

///|
fn FlatRound::is_at(
  self : FlatRound,
  centre : @values.Vec2,
  radius : Double,
) -> Bool {
  @geom.Vec2Geom::dist(self.centre, centre) <= SAME &&
  (self.radius - radius).abs() <= SAME
}

///|
/// The least distance from `p` to the lines and arcs of `loops`, and whether another edge was left.
fn nearest_edge(
  p : @values.Vec2,
  loops : Array[@values.Loop2],
) -> (Double, Bool) {
  let mut least = @double.infinity
  let mut skipped = false
  for l in loops {
    for s in l.segs {
      match s {
        Line(..) | Arc(..) => {
          let d = @profile.Seg2Geom::distance_to(s, p)
          if d < least {
            least = d
          }
        }
        _ => skipped = true
      }
    }
  }
  (least, skipped)
}

///|
/// Keeps the holes that step `f` cut for press-in hardware as the hardware's, in every sheet whose
/// flat it changed, and says what the sheet lacks for it.
fn Run::follow_press_ins(
  self : Run,
  f : Feature,
  before : Array[Body],
) -> Unit raise Failure {
  let source = self.press_source(f, 0)
  if source is Plain {
    return
  }
  let length : Double? = match source {
    One({ length: Some(String(e)), .. }) =>
      Some(self.document.val(e, Length)) catch {
        _ => None
      }
    One({ length: Some(Number(x, ..)), .. }) => Some(x)
    _ => None
  }
  let mut mixed = false
  for i, body in self.bodies {
    guard body.shape.metal is Some(metal) else { continue }
    let old = before.iter().find_first(b => b.name == body.name)
    if old is Some(o) && o.shape.revision == body.shape.revision {
      continue
    }
    let was = match old {
      Some({ shape: { metal: Some(m), .. }, .. }) => Some(m)
      _ => None
    }
    let told = try {
      let was = match was {
        Some(m) => parsed(() => m.sheet.flat_drawing()).regions
        None => []
      }
      (was, parsed(() => metal.sheet.flat_drawing()).regions)
    } catch {
      why => {
        // Its flat can't be told, so neither can what was cut into it.
        let why = why.message()
        self.bodies[i] = {
          ..body,
          shape: self.pressed_shape(f, body.shape, "\{why}", {
            ..metal,
            unpressed: Some(why),
          }),
        }
        continue
      }
    }
    let known = flat_rounds(told.0)
    let regions = told.1
    if was is Some(_) && told.0 == regions {
      continue
    }
    let hardware = match source {
      One(h) => h
      _ => {
        mixed = true
        continue
      }
    }
    let zones = parsed(() => metal.sheet.bend_zones())
    let fresh = flat_rounds(regions).filter(c => {
      !known.any(k => k.is_at(c.centre, c.radius)) && !c.over_bend(zones)
    })
    let fresh = match
      parsed(() => metal.sheet.panel_order(fresh.map(c => (c.centre, c.radius)))) {
      Some(order) => order.map(i => fresh[i])
      None => fresh
    }
    let notes = hardware.lacks(body.name, metal, fresh)
    for n in notes {
      self.notes.push(n)
    }
    let part = match hardware.size() {
      Some(size) =>
        "\{hardware.kind.replace(old="_", new="-")}.\{size.0.to_lower()}"
      None => hardware.part
    }
    let pressed = metal.pressed.copy()
    for k, c in fresh {
      pressed.push({
        feature: f.id,
        copy: k,
        kind: hardware.kind,
        thread: hardware.thread,
        length,
        part,
        at: c.centre,
        radius: c.radius,
        edges: None,
      })
    }
    self.bodies[i] = {
      ..body,
      shape: self.pressed_shape(
        f,
        body.shape,
        "\{hardware.kind}|\{hardware.thread}|\{part}|\{debug_length(length)}",
        { ..metal, pressed, },
      ),
    }
  }
  if mixed {
    self.notes.push(
      "\{f.name} copies holes for different press-in hardware, or a plain hole with it: the copies are not recorded as hardware (copy each kind in a pattern of its own)",
    )
  }
}

///|
fn debug_length(length : Double?) -> String {
  match length {
    Some(v) => v.to_string()
    None => "none"
  }
}

///|
/// The shape with the sheet `metal`, kept as one of its own: a later step is worked out anew when
/// only the hardware is another.
fn Run::pressed_shape(
  self : Run,
  f : Feature,
  shape : Shape,
  what : String,
  metal : Metal,
) -> Shape raise Failure {
  self.one("press-in|\{f.id}|\{shape.revision}|\{what}", () => {
    revisions.val += 1
    { ..shape, revision: revisions.val, metal: Some(metal), }
  })
}

///|
/// What the sheet lacks for this hardware in its new holes `fresh` (`findings`): warnings, since a
/// change of gauge or of a bend must not stop the design.
fn PressIn::lacks(
  self : PressIn,
  body : String,
  metal : Metal,
  fresh : Array[FlatRound],
) -> Array[String] raise Failure {
  guard self.size() is Some((_, hole, thinnest, clear)) else {
    return [
      "\{self.thread} \{self.label()} is not a size in the hardware table",
    ]
  }
  let what = "an \{self.thread} \{self.label()}"
  let out = []
  let thickness = metal.sheet.rule().thickness
  if thickness + 1.0e-9 < thinnest {
    out.push(
      "\{body} is \{mm2(thickness)} mm thick: \{what} is made for a sheet of at least \{mm2(thinnest)} mm",
    )
  }
  for c in fresh {
    let (low, high) = (hole, hole + HOLE_TOLERANCE)
    let d = 2.0 * c.radius
    if !(d >= low - SAME && d <= high + SAME) {
      out.push(
        "The hole at (\{mm2(c.centre.x)}, \{mm2(c.centre.y)}) is \{mm2(d)} mm across: \{what} takes a hole of \{mm2(low)} to \{mm2(high)} mm",
      )
    }
  }
  if fresh.is_empty() {
    return out
  }
  let zones = parsed(() => metal.sheet.bend_zones())
  let around = []
  for z in zones {
    around.push(z.outer)
    around.append(z.holes)
  }
  for c in fresh {
    let { region, hole: own, centre, .. } = c
    let at = "(\{mm2(centre.x)}, \{mm2(centre.y)})"
    let others = [region.outer]
    for k, h in region.holes {
      if k != own {
        others.push(h)
      }
    }
    let (edge, free) = nearest_edge(centre, others)
    let (bend, bend_free) = nearest_edge(centre, around)
    if edge + 1.0e-9 < clear {
      out.push(
        "The hole at \{at} is \{mm2(edge)} mm from the nearest edge, cut-out or other hole: \{what} needs \{mm2(clear)} mm",
      )
    }
    if zones.any(z => @profile.Loop2Geom::contains(z.outer, centre)) {
      out.push(
        "The hole at \{at} is in a bend: \{what} needs its centre \{mm2(clear)} mm from where a bend starts",
      )
    } else if bend + 1.0e-9 < clear {
      out.push(
        "The hole at \{at} is \{mm2(bend)} mm from a bend (to where the bend starts): \{what} needs \{mm2(clear)} mm",
      )
    }
    if free || bend_free {
      out.push(
        "The hole at \{at}: its distance to a free-form edge was not checked",
      )
    }
  }
  out
}

///|
/// The press-in hardware whose mounting hole the flat of the sheet metal body `name` still has, in
/// the order it was cut; or why it can't be told. A body that is no sheet has none.
pub fn Model::press_in_hardware(
  self : Model,
  name : String,
) -> Result[Array[PressedIn], String] {
  guard self.own_bodies().iter().find_first(b => b.name == name)
    is Some({ shape: { metal: Some(metal), .. }, .. }) else {
    return Ok([])
  }
  if metal.unpressed is Some(why) {
    return Err(why)
  }
  if metal.pressed.is_empty() {
    return Ok([])
  }
  Ok(metal.standing()) catch {
    e => Err(e.message())
  }
}

///|
fn Metal::standing(self : Metal) -> Array[PressedIn] raise Failure {
  if self.lost is Some(why) {
    raise NotCovered("the press-in hardware of a sheet: \{why}")
  }
  if self.pressed.is_empty() {
    return []
  }
  let zones = parsed(() => self.sheet.bend_zones())
  let rounds = flat_rounds(parsed(() => self.sheet.flat_drawing()).regions).filter(c => {
      !c.over_bend(zones)
    },
  )
  let left = self.pressed.filter(p => rounds.any(c => c.is_at(p.at, p.radius)))
  let t = self.sheet.rule().thickness
  let places = if self.moved {
    left.map(_ => None)
  } else {
    parsed(() => self.sheet.holes_in_panels(left.map(p => (p.at, p.radius))))
  }
  left.mapi((i, p) => {
    let edges = places[i].map(there => {
      let (chart, q) = there
      // A quarter turn round from where the two halves of a hole's edge meet.
      let on = (z : Double) => chart.point({ x: q.x, y: q.y + p.radius, z, })
      (on(0.0), on(t))
    })
    { ..p, edges, }
  })
}

///|
/// Whether a sheet of the model ever got hardware from this feature, also when no hole of it is left.
pub fn Model::has_pressed(self : Model, feature : UInt64) -> Bool {
  self
  .own_bodies()
  .iter()
  .any(b => {
    b.shape.metal is Some(metal) &&
    metal.pressed.iter().any(p => p.feature == feature)
  })
}
