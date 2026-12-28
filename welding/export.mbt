// The design's welds as a list for quality assurance (`weld.export`), as JSON or CSV. Ported from
// `crates/engine/src/cmd/weld_export.rs`.

///|
/// The sizes with a column, in column order; the second list's come last in the row.
let size_columns : ReadOnlyArray[String] = [
  "a", "z", "z1", "z2", "h", "s", "d", "w", "t", "l", "e", "c", "n",
]

///|
let later_size_columns : ReadOnlyArray[String] = ["h2", "o"]

///|
/// Which welds a list has: each filter given narrows it.
pub(all) struct Wanted {
  ids : Array[UInt64]?
  numbers : Array[UInt32]?
  process : Array[String]?
  weld_type : Array[String]?
}

///|
pub fn Wanted::all() -> Wanted {
  { ids: None, numbers: None, process: None, weld_type: None, }
}

///|
fn chosen(
  welds : Array[@weld.Record],
  wanted : Wanted,
) -> Array[@weld.Record] raise @timeline.Refused {
  let long = (n : Int32?) => n is Some(n) && n > @weld.MOST_WELDS
  if long(wanted.ids.map(v => v.length())) ||
    long(wanted.numbers.map(v => v.length())) ||
    long(wanted.process.map(v => v.length())) ||
    long(wanted.weld_type.map(v => v.length())) {
    refuse("a filter names at most \{@weld.MOST_WELDS} values")
  }
  for id in wanted.ids.unwrap_or([]) {
    if !welds.any(w => w.id == id) {
      refuse("`ids`: no weld has the identity \{id}")
    }
  }
  for number in wanted.numbers.unwrap_or([]) {
    if !welds.any(w => w.number == number) {
      refuse("`numbers`: there is no weld W\{number}")
    }
  }
  for name in wanted.weld_type.unwrap_or([]) {
    if !@weld.types.contains(name) {
      refuse(
        "`weld_type`: `\{name}` is not a weld type (\{@weld.types.iter().join(", ")})",
      )
    }
  }
  let kept = welds.filter(w => {
    (match wanted.ids {
      Some(ids) => ids.contains(w.id)
      None => true
    }) &&
    (match wanted.numbers {
      Some(numbers) => numbers.contains(w.number)
      None => true
    }) &&
    (match wanted.process {
      Some(all) => w.settings.process is Some(process) && all.contains(process)
      None => true
    }) &&
    (match wanted.weld_type {
      Some(all) => all.contains(w.settings.weld_type)
      None => true
    })
  })
  kept.sort_by((a, b) => {
    let by = a.number.compare(b.number)
    if by == 0 {
      a.id.compare(b.id)
    } else {
      by
    }
  })
  kept
}

///|
fn sides(settings : @weld.Settings) -> Array[String] {
  if settings.both_sides {
    ["arrow", "other"]
  } else if settings.side == "other" {
    ["other"]
  } else {
    ["arrow"]
  }
}

///|
/// What the lengths of an intermittent weld come to on one side.
fn deposited(settings : @weld.Settings) -> Double? {
  settings.spans.map(s => s.count.to_double() * s.length_mm)
}

///|
/// The passes in each layer: as saved, else as `laid` has them by the weld's id.
fn passes(
  weld : @weld.Record,
  laid : Map[UInt64, Array[UInt32]],
) -> Array[UInt32]? {
  if weld.settings.passes.is_empty() {
    laid.get(weld.id)
  } else {
    Some(weld.settings.passes)
  }
}

///|
fn sum(numbers : Array[UInt32]) -> UInt32 {
  numbers.fold(init=0, (a, b) => a + b)
}

///|
/// How a weld stands with its parts, in words: its status, and why where it isn't built.
pub(all) struct Standing {
  status : String
  why : String?
}

///|
/// The welds as JSON, each with its sides. A value the design doesn't say is null.
pub fn welds_json(
  model : @build.Model,
  wanted~ : Wanted = Wanted::all(),
  laid~ : Map[UInt64, Array[UInt32]] = Map([]),
  standing~ : Map[UInt64, Standing] = Map([]),
) -> String raise @timeline.Refused {
  let root = root_of(model)
  let class = class_in(root)
  let word = (v : String?) => v.map_or(Json::null(), t => Json::string(t))
  let size = (v : Double?) => v.map_or(Json::null(), of_number)
  let of_count = (n : UInt32) => Json::number(n.to_double(), repr=n.to_string())
  let welds = chosen(records_in(root), wanted).map(w => {
    let s = w.settings
    let passes = passes(w, laid)
    let sizes : Map[String, Json] = Map([])
    for name, v in s.size {
      sizes[name] = of_number(v)
    }
    let own = deposited(s)
    let sides = sides(s)
    Json::object({
      "id": of_id(w.id),
      "number": of_count(w.number),
      "label": word(w.label),
      "weld_type": Json::string(s.weld_type),
      "process": word(s.process),
      "position": word(s.position),
      "wps": word(s.wps),
      "execution_class": word(class),
      "quality": word(s.quality),
      "ndt": match s.ndt {
        None => Json::null()
        Some(ndt) => {
          let methods : Map[String, Json] = Map([])
          for name, extent in ndt.methods {
            methods[name] = of_number(extent)
          }
          { "methods": Json::object(methods), "note": word(ndt.note) }
        }
      },
      "filler": word(s.filler),
      "tail_text": word(s.tail_text),
      "joint_length_mm": Json::null(),
      "deposited_length_mm": size(
        own.map(v => if sides.length() == 2 { v + v } else { v }),
      ),
      "passes": passes.map_or(Json::null(), p => Json::array(p.map(of_count))),
      "layer_count": passes.map_or(Json::null(), p => {
        of_count(p.length().reinterpret_as_uint())
      }),
      "pass_total": passes.map_or(Json::null(), p => of_count(sum(p))),
      "sides": Json::array(
        sides.map(side => {
          Json::object({
            "side": Json::string(side),
            "size": Json::object(sizes),
            "spans": match s.spans {
              None => Json::null()
              Some(spans) =>
                {
                  "count": of_count(spans.count),
                  "length_mm": of_number(spans.length_mm),
                  "pitch_mm": of_number(spans.pitch_mm),
                }
            },
            "deposited_length_mm": size(own),
          })
        }),
      ),
      "status": word(standing.get(w.id).map(s => s.status)),
      "status_reason": word(standing.get(w.id).bind(s => s.why)),
    })
  })
  let list : Json = {
    "format": "solidcraft.weld_qa",
    "version": Json::number(1.0, repr="1"),
    "units": { "length": "mm", "ndt": "percent" },
    "welds": Json::array(welds),
  }
  @jsontext.pretty(list.stringify())
}

///|
/// The welds as CSV, a row for each side of each, and how many rows. Every field is quoted, and
/// one a spreadsheet would take for a formula is written as text.
pub fn welds_csv(
  model : @build.Model,
  wanted~ : Wanted = Wanted::all(),
  laid~ : Map[UInt64, Array[UInt32]] = Map([]),
  standing~ : Map[UInt64, Standing] = Map([]),
) -> (String, Int32) raise @timeline.Refused {
  let root = root_of(model)
  let class = class_in(root)
  let header = [
    "id",
    "number",
    "label",
    "side",
    "side_count",
    "weld_type",
    ..size_columns
    .iter()
    .map(name => if name == "n" { "size_n" } else { "size_\{name}_mm" }),
    "spans_count",
    "spans_length_mm",
    "spans_pitch_mm",
    "joint_length_mm",
    "deposited_length_mm",
    "passes",
    "layer_count",
    "pass_total",
    "process",
    "position",
    "wps",
    "execution_class",
    "quality",
    ..@weld.ndt_methods.iter().map(name => "ndt_\{name.to_lower()}_percent"),
    "ndt_note",
    "filler",
    "tail_text",
    "status",
    "status_reason",
    ..later_size_columns.iter().map(name => "size_\{name}_mm"),
  ]
  let out = StringBuilder()
  let line = (fields : Array[String]) => {
    out.write_string(fields.map(@paramtext.quoted).join(","))
    out.write_char('\n')
  }
  line(header)
  let word = (v : String?) => v.unwrap_or("")
  let size = (v : Double?) => v.map_or("", @jsontext.number)
  let mut rows = 0
  for w in chosen(records_in(root), wanted) {
    let s = w.settings
    let passes = passes(w, laid)
    let sides = sides(s)
    for side in sides {
      line(
        [
          w.id.to_string(),
          w.number.to_string(),
          word(w.label),
          side,
          sides.length().to_string(),
          s.weld_type,
          ..size_columns.iter().map(name => size(s.size.get(name))),
          s.spans.map_or("", s => s.count.to_string()),
          size(s.spans.map(s => s.length_mm)),
          size(s.spans.map(s => s.pitch_mm)),
          "",
          size(deposited(s)),
          passes.map_or("", p => p.map(n => n.to_string()).join(";")),
          passes.map_or("", p => p.length().to_string()),
          passes.map_or("", p => sum(p).to_string()),
          word(s.process),
          word(s.position),
          word(s.wps),
          word(class),
          word(s.quality),
          ..@weld.ndt_methods
          .iter()
          .map(name => size(s.ndt.bind(ndt => ndt.methods.get(name)))),
          word(s.ndt.bind(ndt => ndt.note)),
          word(s.filler),
          word(s.tail_text),
          word(standing.get(w.id).map(s => s.status)),
          word(standing.get(w.id).bind(s => s.why)),
          ..later_size_columns.iter().map(name => size(s.size.get(name))),
        ],
      )
      rows += 1
    }
  }
  (out.to_string(), rows)
}
