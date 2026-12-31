// A weld laid in the design (`weld.create`). Ported from `crates/engine/src/cmd/weld.rs`.

///|
/// A weld saved: what the builder says of it, and its beads where they lie in the design.
pub(all) struct Laid {
  id : UInt64
  number : UInt32
  notes : Array[String]
  beads : Array[@brep.Brep]
  notices : Array[@beads.Notice]
}

///|
/// The text of a builder's message with its lengths in the design's unit (`in_unit`).
fn in_unit(text : String, unit : String, mm : Double) -> String {
  if unit == "mm" || !(mm > 0.0) {
    return text
  }
  let mut more = 0
  for p in [1.0, 2.0, 3.0, 4.0] {
    if mm >= @det.exp((p - 0.5) * 2.302585092994046) {
      more += 1
    }
  }
  let out = StringBuilder()
  let chars = text.to_array()
  let mut from = 0
  let mut i = 0
  while i + 2 < chars.length() {
    if chars[i] == ' ' && chars[i + 1] == 'm' && chars[i + 2] == 'm' {
      let alone = match chars.get(i + 3) {
        Some(c) =>
          !(c is ('a'..<='z' | 'A'..<='Z' | '0'..<='9' | '²' | '³' | '/'))
        None => true
      }
      let mut at = i
      while at > from && chars[at - 1] is ('0'..<='9' | '.') {
        at -= 1
      }
      let number = String::from_array(chars[at:i].to_owned())
      let value = if at == i || !alone {
        None
      } else {
        Some(@string.parse_double(number)) catch {
          _ => None
        }
      }
      match value {
        Some(value) => {
          for c in chars[from:at] {
            out.write_char(c)
          }
          let places = match number.split_once(".") {
            Some((_, f)) => f.length()
            None => 0
          }
          out.write_string("\{@dxf.fixed(value / mm, places + more)} \{unit}")
        }
        None =>
          for c in chars[from:i + 3] {
            out.write_char(c)
          }
      }
      i += 3
      from = i
      continue
    }
    i += 1
  }
  for c in chars[from:] {
    out.write_char(c)
  }
  out.to_string()
}

///|
/// A builder's message in the design's unit.
fn words(model : @build.Model, text : String) -> String raise @timeline.Refused {
  let unit = model.design.units() catch { e => refuse(@timeline.said(e)) }
  let unit = unit.trim().to_owned()
  let mm = @expr.eval_with("1 \{unit}", name => {
    raise @expr.ExprError("no parameter `\{name}`")
  }).to_kind(Length) catch {
    _ => 1.0
  }
  in_unit(text, unit, mm)
}

///|
/// Why a setting can't be built as asked, by its key.
fn not_built(s : @weld.Settings) -> String? {
  let kind = s.weld_type
  let round = kind is ("fillet" | "edge")
  if !round {
    let key = if s.ends != "square" {
      Some("ends")
    } else if s.last_end is Some(end) && end != "square" {
      Some("last_end")
    } else {
      None
    }
    if key is Some(key) {
      return Some(
        match kind {
          "butt" =>
            "`\{key}`: a butt weld keeps its full throat out to its ends (BS EN 1090-2:2008 7.5.9.1), so its ends are square"
          "surfacing" =>
            "`\{key}`: a surfacing layer is given by its thickness over the area it covers (AWS A2.4:2012 clause 15), so its ends are square"
          _ =>
            "`\{key}`: only fillet and edge welds have tapered or rounded ends"
        },
      )
    }
  }
  if @weld.backing_roots.contains(s.root) {
    return Some(
      "`root` \{s.root}: backing strips are not modelled; the root is as welded, melt-through or a backing run",
    )
  }
  if s.root != "as_welded" && kind != "butt" {
    return Some(
      if kind is ("spot" | "seam") {
        "`root` \{s.root}: a spot or seam weld is sized where the sheets meet (ISO 2553:2019 5.8, 5.9); melt-through is for a weld made from one side through the joint (AWS A2.4:2012 6.13)"
      } else {
        "`root` \{s.root}: a root finish belongs to a butt weld"
      },
    )
  }
  if s.root_gap is Some(_) && kind != "butt" {
    return Some("`root_gap`: a root gap belongs to a butt weld's groove")
  }
  let toes = kind is ("fillet" | "butt")
  if s.blend_toes && !toes {
    return Some(
      "`blend_toes`: toes are blended on fillet and butt welds (ISO 2553:2019 Table 3 No. 4)",
    )
  }
  if s.overlap is Some(_) && !(kind == "surfacing" || (s.blend_toes && toes)) {
    return Some(
      if kind == "seam" {
        "`overlap`: a seam weld is given by its width c (ISO 2553:2019 5.9); how far the sheets overlap comes from the parts"
      } else {
        "`overlap`: an overlap is a surfacing layer's between its rows, or blended toes' over the parts"
      },
    )
  }
  if s.penetration_shown && !(kind == "butt" || (round && s.size.contains("s"))) {
    return Some(
      "`penetration_shown`: a \{kind} weld's penetration is drawn with its bead where its depth s is given (fillet, edge) or on a butt weld",
    )
  }
  if s.sharp_mitre && !round {
    return Some("`sharp_mitre`: corners are turned by fillet and edge welds")
  }
  None
}

///|
/// Checks that every pick lies on what it names.
fn World::check_picks(
  self : World,
  settings : @weld.Settings,
) -> Unit raise @timeline.Refused {
  let groups = settings.picks.keys().to_array()
  groups.sort()
  for group in groups {
    for n, pick in settings.picks[group] {
      guard pick.body is Some(name) else { continue }
      guard self.find(name) is Some(part) else {
        refuse("picked body does not exist")
      }
      let brep = self.parts[part].brep
      let face = pick.face is Some(_) ||
        (pick.edge is None && group is ("groove" | "area" | "backing"))
      let count = if face { brep.faces.length() } else { brep.edges.length() }
      guard pick.index is Some(index) && index < count.to_uint64() else {
        refuse("picked topology index does not exist")
      }
      if pick.edge is None && pick.face is None {
        continue
      }
      let what = if pick.edge is Some(_) { "edge" } else { "face" }
      let on = self.is_on(part, pick, index.to_int()) catch {
        e => refuse(e.message())
      }
      if !on {
        refuse(
          "pick \{n + 1} in `\{group}` is not on \{what} \{index} of part `\{name}`: pick on the \{what} itself",
        )
      }
    }
  }
}

///|
/// Each edge picked brings the edges it runs on into (Tangent Chain).
fn World::chained(
  self : World,
  settings : @weld.Settings,
) -> @weld.Settings raise @timeline.Refused {
  if !settings.tangent_chain {
    return settings
  }
  let picks : Map[String, Array[@weld.Pick]] = Map([])
  for group, all in settings.picks {
    let chained = all.copy()
    for pick in all {
      guard pick is { edge: Some(_), body: Some(name), index: Some(index), .. } &&
        self.find(name) is Some(part) else {
        continue
      }
      for edge in self.shown[part].edge_chain(index.to_int()) {
        let edge = edge.to_uint64()
        if chained.any(p => p.body == pick.body && p.index == Some(edge)) {
          continue
        }
        let at = self.parts[part].edge_middle(edge.to_int()) catch {
          e => refuse(e.message())
        }
        chained.push({
          point: None,
          edge: Some(at),
          face: None,
          body: pick.body,
          index: Some(edge),
          name: None,
          from_edges: None,
          source: None,
        })
      }
    }
    picks[group] = chained
  }
  { ..settings, picks, }
}

///|
/// The settings a request describes, checked against the design's parts, and its beads.
fn placed(
  world : World,
  settings : @weld.Settings,
) -> (@weld.Settings, @beads.Built) raise @timeline.Refused {
  world.check_picks(settings)
  if settings.path is None && settings.picks.values().all(g => g.is_empty()) {
    refuse(
      "pick the joint first: a weld needs the faces or edges it joins, or a sketch path",
    )
  }
  if not_built(settings) is Some(why) {
    refuse(why)
  }
  for group in settings.picks.values() {
    for pick in group {
      if pick.body is Some(name) &&
        world.find(name) is Some(part) &&
        world.shown[part].not_final is Some(_) {
        refuse(
          "This port can't do that yet: a weld on `\{name}`, which isn't rebuilt as SolidCraft makes it",
        )
      }
    }
  }
  let settings = world.chained(settings)
  let built = world.beads(settings) catch {
    e => refuse(words(world.model, e.message()))
  }
  (world.name_new_picks(settings), built)
}

///|
/// The beads a request would lay, for showing them before it is made.
pub fn preview_weld(
  model : @build.Model,
  asked : Map[String, Json],
) -> Laid raise @timeline.Refused {
  let (settings, _) = settings_of(model, asked)
  let (_, built) = placed(World::of(model), settings)
  {
    id: 0,
    number: 0,
    notes: notes(model, built),
    beads: built.beads,
    notices: built.notices,
  }
}

///|
fn settings_of(
  model : @build.Model,
  asked : Map[String, Json],
) -> (@weld.Settings, @weld.Symbol?) raise @timeline.Refused {
  if !asked.contains("weld_type") {
    refuse("missing field `weld_type`")
  }
  let (settings, symbol) = asked_settings(model, asked)
  let mitred = settings.sharp_mitre &&
    settings.corners.is_empty() &&
    settings.weld_type is ("fillet" | "edge")
  (if mitred { { ..settings, corners: "mitred", } } else { settings }, symbol)
}

///|
fn notes(
  model : @build.Model,
  built : @beads.Built,
) -> Array[String] raise @timeline.Refused {
  let out = []
  for notice in built.notices {
    if notice.text() is Some(text) {
      out.push(words(model, text))
    }
  }
  out
}

///|
/// Lays a weld, or gives one the design has (`replace`) other settings.
pub fn create_weld(
  model : @build.Model,
  asked : Map[String, Json],
) -> Laid raise @timeline.Refused {
  let (settings, symbol) = settings_of(model, asked)
  let world = World::of(model)
  let (settings, built) = placed(world, settings)
  let notes = notes(model, built)
  let root = root_of(model)
  let welds = records_in(root)
  if asked.get("replace") is Some(replace) && whole(replace) is Some(old) {
    guard welds.search_by(w => w.id == old) is Some(at) else {
      refuse("the weld to replace does not exist")
    }
    welds[at] = { ..welds[at], settings, symbol, }
    put_welds(root, welds)
    take(model, root)
    return {
      id: old,
      number: welds[at].number,
      notes,
      beads: built.beads,
      notices: built.notices,
    }
  }
  let (id, number) = add(world, root, welds, settings, symbol)
  take(model, root)
  { id, number, notes, beads: built.beads, notices: built.notices, }
}

///|
/// Adds a weld to those of the design: its identity and number.
fn add(
  world : World,
  root : Map[String, Json],
  welds : Array[@weld.Record],
  settings : @weld.Settings,
  symbol : @weld.Symbol?,
) -> (UInt64, UInt32) raise @timeline.Refused {
  if welds.length() >= @weld.MOST_WELDS {
    refuse("too many weld graphics")
  }
  if @weld.source_taken(welds, settings) is Some((weld, source)) {
    refuse(
      "the source id \{source.shown()} is already on a point of weld \{weld.name()}",
    )
  }
  // on the faces and edges their picks name now
  let now = welds.map(w => {
    { ..w, settings: world.follow(w.settings).0, } catch {
      _ => w
    }
  })
  if @weld.place_taken(now, settings) is Some(weld) {
    refuse(
      "weld \{weld.name()} is already here, on the same side: edit it instead",
    )
  }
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
  (id, number)
}

///|
/// The identity and the number the next weld gets.
fn next_weld(
  root : Map[String, Json],
  welds : Array[@weld.Record],
) -> (UInt64, UInt32) raise @timeline.Refused {
  guard @weld.next_number(welds) is Some(number) else {
    refuse("too many weld numbers")
  }
  let mut id : UInt64 = match root.get("next_id") {
    Some(next) => whole(next).unwrap_or(1)
    None => 1
  }
  for list in ["features", "components", "occurrences", "welds"] {
    if root.get(list) is Some(Array(items)) {
      for item in items {
        if item is Object({ "id": own, .. }) &&
          whole(own) is Some(own) &&
          own >= id {
          id = own + 1
        }
      }
    }
  }
  (id, number)
}
