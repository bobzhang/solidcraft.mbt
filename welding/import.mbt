// `weld.import_points`: a resistance spot weld for each point of a CSV file, placed on the design's
// parts and built once before anything is saved. Ported from `crates/doc/src/weld_import_place.rs`
// and `crates/engine/src/cmd/weld_import.rs`.

///|
/// How near two spots on the same sheets are one spot twice, unless the import says otherwise.
const DUPLICATE_DISTANCE = 0.05

///|
const MOST_DUPLICATE_DISTANCE = 1000.0

///|
/// The most faults a refusal lists.
const MOST_LISTED = 100

///|
/// A point imported: its row, and the weld it is now.
#derive(Eq, Debug)
pub(all) struct PointLaid {
  row : Int32
  external_id : String?
  id : UInt64
  number : UInt32
}

///|
/// A spot where it is on the parts: its place, its top sheet and the sheets below.
priv struct SpotOn {
  at : @values.Vec3
  top : Int32
  below : Array[Int32]
}

///|
/// A spot weld for each point of `file`. One row that doesn't fit refuses them all, unless
/// `partial` asks for those that do; the others are told, then.
pub fn import_points(
  model : @build.Model,
  file : Bytes,
  duplicate_distance~ : Double = DUPLICATE_DISTANCE,
  partial~ : Bool = false,
  system? : String,
) -> (Array[PointLaid], Array[RowFault]) raise @timeline.Refused {
  let root = root_of(model)
  let welds = records_in(root)
  let world = World::of(model)
  let (placed, failed) = try {
    let rows = read_points(file)
    world.place_points(rows, welds, duplicate_distance, system)
  } catch {
    Faulty(faults) => refuse(all_faults(faults))
    e => refuse(@timeline.said(e))
  }
  if placed.is_empty() || (!failed.is_empty() && !partial) {
    refuse(all_faults(failed))
  }
  let laid = []
  for one in placed {
    let (row, settings) = one
    let symbol = Some(settings.symbol()) catch { _ => None }
    let (id, number) = next_weld(root, welds)
    welds.push({
      id,
      number,
      label: None,
      settings,
      symbol,
      symbol_place: None,
      suppressed: false,
      symbol_deleted: false,
    })
    put_welds(root, welds)
    root["next_id"] = of_id(id + 1)
    laid.push({ row: row.row, external_id: row.external_id, id, number, })
  }
  take(model, root)
  (laid, failed)
}

///|
fn all_faults(faults : Array[RowFault]) -> String {
  let count = faults.length()
  let lines = faults.iter().take(MOST_LISTED).map(f => f.shown()).collect()
  if count > MOST_LISTED {
    lines.push("and \{count - MOST_LISTED} more")
  }
  let problems = if count == 1 { "1 problem" } else { "\{count} problems" }
  "nothing was imported, \{problems}:\n\{lines.join("\n")}"
}

///|
/// Where each row goes, and the weld it becomes; the rows that go nowhere.
fn World::place_points(
  self : World,
  rows : Array[PointRow],
  welds : Array[@weld.Record],
  near : Double,
  system : String?,
) -> (Array[(PointRow, @weld.Settings)], Array[RowFault]) raise {
  if !(near.is_finite() && near >= 0.0 && near <= MOST_DUPLICATE_DISTANCE) {
    faulty(
      0,
      "`duplicate_distance` must be between 0 and \{MOST_DUPLICATE_DISTANCE.to_int()} mm",
    )
  }
  if system is Some(_) {
    let source : @weld.Source = { id: "x", system, }
    {
      ..no_pick,
      point: Some(@values.vec3(0.0, 0.0, 0.0)),
      source: Some(source),
    }.check() catch {
      e => faulty(0, "`system`: \{e.message()}")
    }
  }
  if welds.length() + rows.length() > @weld.MOST_WELDS {
    faulty(
      0,
      "the file has \{rows.length()} points and the design \{welds.length()} welds; a design holds at most \{@weld.MOST_WELDS} welds",
    )
  }
  let there = self.spots_there(welds)
  let ids : Map[String, Int32] = Map([])
  let earlier : Array[(Int32, SpotOn)] = []
  let placed = []
  let failed = []
  for row in rows {
    try {
      if row.external_id is Some(id) {
        if ids.get(id) is Some(first) {
          faulty(
            row.row,
            field="external_id",
            "the id is also row \{first}'s: an id is in a file once",
          )
        }
        ids[id] = row.row
      }
      let (spot, settings) = self.place_point(
        row, welds, near, system, there, earlier,
      )
      earlier.push((row.row, spot))
      placed.push((row, settings))
    } catch {
      Faulty(faults) => failed.append(faults)
      e => raise e
    }
  }
  (placed, failed)
}

///|
/// What a part can't answer is a fault of the row.
fn[T] World::ask(
  self : World,
  row : Int32,
  part : Int32,
  f : (@beads.Part) -> T raise @beads.Refusal,
) -> T raise Faulty {
  f(self.parts[part]) catch {
    e => faulty(row, "`\{self.parts[part].name}`: \{e.message()}")
  }
}

///|
fn World::place_point(
  self : World,
  row : PointRow,
  welds : Array[@weld.Record],
  near : Double,
  system : String?,
  there : Array[(UInt32, SpotOn)],
  earlier : Array[(Int32, SpotOn)],
) -> (SpotOn, @weld.Settings) raise {
  let at = row.point
  let (top, face) = self.top_sheet(row)
  let below = self.sheets_below(row, top, face)
  let spot : SpotOn = { at, top, below: below.map(b => b.0), }
  let settings = spot_at(at, row.diameter)
  let on = (part : Int32, face : Int32, at : @values.Vec3) => {
    ..no_pick,
    face: Some(at),
    body: Some(self.parts[part].name),
    index: Some(face.to_uint64()),
  }
  let source : @weld.Source? = row.external_id.map(id => { id, system, })
  settings.picks["point"] = [
    on(top, face, at),
    { ..no_pick, point: Some(at), source, },
  ]
  if !below.is_empty() {
    settings.picks["area"] = below.map(b => on(b.0, b.1, b.2))
  }
  settings.check() catch {
    e => faulty(row.row, e.message())
  }
  if @weld.source_taken(welds, settings) is Some((weld, source)) {
    faulty(
      row.row,
      field="external_id",
      "the id \{source.shown()} is already on a point of weld W\{weld.number}",
    )
  }
  let same = (other : SpotOn) => {
    let d = at - other.at
    other.top == top &&
    other.below == spot.below &&
    (d.x * d.x + d.y * d.y + d.z * d.z).sqrt() <= near
  }
  for one in there {
    if same(one.1) {
      faulty(
        row.row,
        "weld W\{one.0} already has a spot at this place, on the same sheets",
      )
    }
  }
  for one in earlier {
    if same(one.1) {
      faulty(
        row.row,
        "row \{one.0} has a spot at this place, on the same sheets",
      )
    }
  }
  for part in [top, ..spot.below] {
    if self.shown[part].not_final is Some(_) {
      faulty(
        row.row,
        "This port can't do that yet: a weld on `\{self.parts[part].name}`, which isn't rebuilt as SolidCraft makes it",
      )
    }
  }
  match self.stand(settings, []) {
    (Built, _, now) => (spot, now)
    (status, _, _) => faulty(row.row, status.told().1.unwrap_or(""))
  }
}

///|
fn World::part_named(
  self : World,
  row : Int32,
  field : String,
  name : String,
) -> Int32 raise Faulty {
  let found = []
  for i, part in self.parts {
    if part.name == name {
      found.push(i)
    }
  }
  match found {
    [one] => one
    [] => faulty(row, field~, "no body is named `\{name}`")
    many =>
      faulty(
        row,
        field~,
        "\{many.length()} bodies are named `\{name}`: the name must find one",
      )
  }
}

///|
fn World::one_face(
  self : World,
  row : Int32,
  field : String?,
  part : Int32,
  faces : Array[Int32],
) -> Int32 raise Faulty {
  let name = self.parts[part].name
  match faces {
    [face] => face
    [] =>
      raise Faulty([
        {
          row,
          field,
          reason: "the point is not on `\{name}`: it must lie on the top sheet's outer face, within \{@beads.TOUCH} mm",
        },
      ])
    many =>
      raise Faulty([
        {
          row,
          field,
          reason: "the point lies on \{many.length()} faces of `\{name}` (an edge or a corner): a spot is on one face",
        },
      ])
  }
}

///|
/// The part a point lies on, by its name or the only one there, and the face.
fn World::top_sheet(
  self : World,
  row : PointRow,
) -> (Int32, Int32) raise Faulty {
  let at = row.point
  if row.top_sheet is Some(name) {
    let part = self.part_named(row.row, "top_sheet", name)
    let faces = self.ask(row.row, part, p => p.faces_touched(at))
    return (part, self.one_face(row.row, Some("top_sheet"), part, faces))
  }
  let on = []
  for i in 0..<self.parts.length() {
    let faces = self.ask(row.row, i, p => p.faces_touched(at))
    if !faces.is_empty() {
      on.push((i, faces))
    }
  }
  match on {
    [(part, faces)] => (part, self.one_face(row.row, None, part, faces))
    [] =>
      faulty(
        row.row,
        "the point is on no body: it must lie on the top sheet's outer face, within \{@beads.TOUCH} mm",
      )
    many => {
      let names = many.map(p => "`\{self.parts[p.0].name}`").join(", ")
      faulty(
        row.row,
        field="top_sheet",
        "the point is on \{many.length()} bodies (\{names}): name the top one in `top_sheet`",
      )
    }
  }
}

///|
/// The sheets below, nearest first, each with the face the spot's line meets first, and where.
fn World::sheets_below(
  self : World,
  row : PointRow,
  top : Int32,
  face : Int32,
) -> Array[(Int32, Int32, @values.Vec3)] raise Faulty {
  let at = row.point
  let inward = self.ask(row.row, top, p => p.inward(face, at))
  let met : Array[(Double, Int32, Int32, @values.Vec3)] = []
  if row.sheets.is_empty() {
    for i in 0..<self.parts.length() {
      if i != top &&
        self.ask(row.row, i, p => p.under_spot(at, inward))
        is Some((face, q, d)) {
        met.push((d, i, face, q))
      }
    }
  }
  for name in row.sheets {
    let part = self.part_named(row.row, "sheets", name)
    if part == top {
      faulty(
        row.row,
        field="sheets",
        "`\{name}` is the top sheet: `sheets` names the sheets below it",
      )
    }
    if met.any(m => m.1 == part) {
      faulty(row.row, field="sheets", "`\{name}` is named twice")
    }
    match self.ask(row.row, part, p => p.under_spot(at, inward)) {
      Some((face, q, d)) => met.push((d, part, face, q))
      None =>
        faulty(
          row.row,
          field="sheets",
          "the spot's line does not meet `\{name}` within 10 mm below the point: the sheet is not under this spot",
        )
    }
  }
  nearest_first(met).map(m => (m.1, m.2, m.3))
}

///|
/// By how far down they are; as they come where that is the same.
fn[T] nearest_first(
  met : Array[(Double, Int32, Int32, T)],
) -> Array[(Double, Int32, Int32, T)] {
  let order = Array::makei(met.length(), i => i)
  order.sort_by((a, b) => {
    let by = met[a].0.compare(met[b].0)
    if by == 0 {
      a.compare(b)
    } else {
      by
    }
  })
  order.map(i => met[i])
}

///|
/// The design's spots where they are on the parts. A weld whose sheets aren't found has none.
fn World::spots_there(
  self : World,
  welds : Array[@weld.Record],
) -> Array[(UInt32, SpotOn)] {
  let out = []
  for weld in welds {
    if weld.settings.weld_type != "spot" {
      continue
    }
    let points = weld.settings.picks.get("point").unwrap_or([])
    let area = weld.settings.picks.get("area").unwrap_or([])
    let part_of = (pick : @weld.Pick) => pick.body.bind(name => self.find(name))
    let fixed = points.filter_map(p => p.point)
    let clicked = points.iter().find_first(p => p.point is None)
    let top = match clicked.bind(part_of) {
      Some(part) => Some(part)
      None =>
        match fixed {
          [at, ..] =>
            self.parts.search_by(p => {
              (!p.faces_touched(at).is_empty()) catch {
                _ => false
              }
            })
          [] => None
        }
    }
    guard top is Some(top) else { continue }
    let places = if fixed.is_empty() {
      points.filter(p => part_of(p) == Some(top)).filter_map(p => p.face)
    } else {
      fixed
    }
    let named = []
    for pick in [..points, ..area] {
      if part_of(pick) is Some(part) && part != top && !named.contains(part) {
        named.push(part)
      }
    }
    for at in places {
      if named.is_empty() {
        let below = self.found_below(top, at) catch { _ => None }
        if below is Some(below) {
          out.push((weld.number, { at, top, below, }))
        }
      } else {
        out.push((weld.number, { at, top, below: named.copy(), }))
      }
    }
  }
  out
}

///|
/// The sheets found under a spot whose weld names none.
fn World::found_below(
  self : World,
  top : Int32,
  at : @values.Vec3,
) -> Array[Int32]? raise @beads.Refusal {
  guard self.parts[top].face_at(at) is Some(face) else { return None }
  let inward = self.parts[top].inward(face, at)
  let met = []
  for i, part in self.parts {
    if i != top && part.under_spot(at, inward) is Some((face, _, d)) {
      met.push((d, i, face, ()))
    }
  }
  Some(nearest_first(met).map(m => m.1))
}
