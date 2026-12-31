// The welds of a design as it saves them.

///|
/// Most welds of a design.
pub const MOST_WELDS = 1000

///|
/// The longest label, in bytes.
const LONGEST_LABEL = 16

///|
const MOST_NUMBER = 1000000U

///|
/// 2^52.
const MOST_ID = 4503599627370496UL

///|
#derive(Eq, Debug)
pub(all) struct Record {
  id : UInt64
  number : UInt32
  /// Shown in place of W<number>.
  label : String?
  settings : Settings
  symbol : Symbol?
  /// Where the user moved the symbol to.
  symbol_place : Placement?
  /// Kept with its settings, but not built or drawn.
  suppressed : Bool
  /// The symbol is taken away; the bead stays.
  symbol_deleted : Bool
}

///|
fn is_label(label : String) -> Bool {
  // "W12" would read as the number of another weld.
  let numbered = label.strip_prefix("W") is Some(rest) &&
    !rest.is_empty() &&
    rest.iter().all(c => c is ('0'..<='9'))
  trimmed(label) == label &&
  label != "" &&
  bytes(label) <= LONGEST_LABEL &&
  is_plain_line(label) &&
  !numbered
}

///|
pub fn Record::read(value : Json) -> Record raise Refused {
  let f = Fields::of(
    value,
    [
      "id", "number", "label", "settings", "symbol", "symbol_place", "suppressed",
      "symbol_deleted",
    ],
    "WrittenRecord",
  )
  let record : Record = {
    id: f.needed("id", id),
    number: f.needed("number", count),
    label: f.maybe("label", text),
    settings: f.needed("settings", Settings::read),
    symbol: f.maybe("symbol", Symbol::read),
    symbol_place: f.maybe("symbol_place", Placement::read),
    suppressed: f.value("suppressed", flag, false),
    symbol_deleted: f.value("symbol_deleted", flag, false),
  }
  if record.id == 0 ||
    record.id > MOST_ID ||
    record.number == 0 ||
    record.number > MOST_NUMBER ||
    (record.label is Some(label) && !is_label(label)) {
    refuse("invalid weld identity")
  }
  record.settings.check()
  if record.symbol is Some(symbol) {
    symbol.check()
  }
  if record.symbol_place is Some(place) {
    place.check()
  }
  record
}

///|
pub fn Record::to_json(self : Record) -> Json {
  let o : Map[String, Json] = {
    "id": of_id(self.id),
    "number": of_count(self.number),
  }
  put(o, "label", self.label, v => Json::string(v))
  o["settings"] = self.settings.to_json()
  o["symbol"] = self.symbol.map_or(Json::null(), v => v.to_json())
  put(o, "symbol_place", self.symbol_place, v => v.to_json())
  if self.suppressed {
    o["suppressed"] = true
  }
  if self.symbol_deleted {
    o["symbol_deleted"] = true
  }
  Json::object(o)
}

///|
/// What lists, the browser and drawings call it: its label, or W<number>.
pub fn Record::name(self : Record) -> String {
  self.label.unwrap_or("W\{self.number}")
}

///|
/// The saved list, in which no id, number, label or source id is there twice.
pub fn read_records(value : Json) -> Array[Record] raise Refused {
  guard value is Array(items) else {
    mismatch(value, "a bounded list of weld graphics")
  }
  let records = []
  let ids : Set[UInt64] = Set([])
  let numbers : Set[UInt32] = Set([])
  let labels : Set[String] = Set([])
  let sources : Set[Source] = Set([])
  for item in items {
    let record = Record::read(item)
    let mut twice = records.length() >= MOST_WELDS ||
      ids.contains(record.id) ||
      numbers.contains(record.number) ||
      (record.label is Some(label) && labels.contains(label))
    ids.insert(record.id)
    numbers.insert(record.number)
    if record.label is Some(label) {
      labels.insert(label)
    }
    for source in record.settings.sources() {
      twice = twice || sources.contains(source)
      sources.insert(source)
    }
    if twice {
      refuse("too many welds or repeated weld identity")
    }
    records.push(record)
  }
  records
}

///|
/// The weld that has a point with one of these settings' source ids, and that id.
pub fn source_taken(
  welds : Array[Record],
  settings : Settings,
) -> (Record, Source)? {
  let wanted = Set::from_array(settings.sources())
  for weld in welds {
    for source in weld.settings.sources() {
      if wanted.contains(source) {
        return Some((weld, source))
      }
    }
  }
  None
}

///|
/// A place to a thousandth of a millimetre.
fn at(p : Point?) -> String {
  match p {
    None => ""
    Some(p) => {
      let mm = (v : Double) => {
        let n = (v * 1000.0).round()
        shown(n)
      }
      "\{mm(p.x)},\{mm(p.y)},\{mm(p.z)}"
    }
  }
}

///|
/// What a weld is on, wherever on its faces and edges it was clicked; a place on a face, and the
/// face of a hole, by where it is too.
fn Settings::place(self : Settings) -> Set[String] {
  let places : Set[String] = Set([])
  for group, picks in self.picks {
    if group == "start" {
      continue
    }
    for p in picks {
      let name = match (p.body, p.index) {
        (Some(body), Some(index)) if group != "point" &&
          p.point is None &&
          !(group == "hole" && p.edge is None) =>
          "\{group}|\{body}|\{index}|\{p.edge is Some(_)}"
        _ => {
          let body = p.body.map_or("", b => Json::string(b).stringify())
          let index = p.index.map_or("", n => n.to_string())
          "\{group}|\{body}|\{index}|\{at(p.point)}|\{at(p.edge)}|\{at(p.face)}"
        }
      }
      places.insert(name)
    }
  }
  places
}

///|
/// The weld that lies where one with these settings would: of the same type, on the same faces and
/// edges, on a side both are on, with lengths that overlap.
pub fn place_taken(welds : Array[Record], settings : Settings) -> Record? {
  let wanted = settings.place()
  if wanted.is_empty() {
    return None
  }
  let sides = (s : Settings) => {
    (s.both_sides || s.side != "other", s.both_sides || s.side == "other")
  }
  let mine = sides(settings)
  let overlap = (w : Settings) => {
    match (w.extent, settings.extent) {
      (Some(p), Some(q)) => {
        let apart = (p.0 + p.1 / 2.0 - (q.0 + q.1 / 2.0)).abs()
        w.picks.get("start") == settings.picks.get("start") &&
        apart - (p.1.abs() / 2.0 + q.1.abs() / 2.0) < 0.0
      }
      _ => true
    }
  }
  for weld in welds {
    let w = weld.settings
    let theirs = sides(w)
    if w.weld_type == settings.weld_type &&
      ((mine.0 && theirs.0) || (mine.1 && theirs.1)) &&
      (w.spans is None || settings.spans is None || w.spans == settings.spans) &&
      overlap(w) &&
      w.place() == wanted {
      return Some(weld)
    }
  }
  None
}

///|
/// The number a new weld gets; `None` past the last one.
pub fn next_number(welds : Array[Record]) -> UInt32? {
  let mut most = 0U
  for weld in welds {
    most = most.max(weld.number)
  }
  if most < MOST_NUMBER {
    Some(most + 1)
  } else {
    None
  }
}
