// The welds' symbols as they stand on the model: each drawn in points of the screen from its elbow,
// x to the right and y up, and where its joint is.

///|
/// The height of the lettering of a symbol whose look says none, in points of the screen.
const LETTERS = 12.0

///|
/// A curve of a symbol as points.
fn drawn_points(curves : Array[@values.Seg2], scale : Double) -> Json {
  let out : Array[Json] = []
  let put = (x : Double, y : Double) => {
    out.push([Json::number(x * scale), Json::number(y * scale)])
  }
  for curve in curves {
    match curve {
      Line(a~, b~) => {
        put(a.x, a.y)
        put(b.x, b.y)
      }
      Arc(center~, radius~, start~, sweep~) =>
        for i in 0..<=24 {
          let t = start + sweep * i.to_double() / 24.0
          put(
            center.x + radius * @math.cos(t),
            center.y + radius * @math.sin(t),
          )
        }
      Cubic(p0~, p1~, p2~, p3~) =>
        for i in 0..<=16 {
          let t = i.to_double() / 16.0
          let u = 1.0 - t
          let (a, b, c, d) = (
            u * u * u,
            3.0 * u * u * t,
            3.0 * u * t * t,
            t * t * t,
          )
          put(
            a * p0.x + b * p1.x + c * p2.x + d * p3.x,
            a * p0.y + b * p1.y + c * p2.y + d * p3.y,
          )
        }
      _ => ()
    }
  }
  Json::array(out)
}

///|
/// A length as a symbol writes it: to six places, without zeros at its end.
fn written_length(x : Double) -> (String, Double) {
  let near = (x * 1.0e6).round() / 1.0e6
  (shown_number(near), near)
}

///|
/// The symbols of the welds, `{look, welds}`: the design's look, and for each weld `id`, `name`,
/// `hidden`, `deleted`, `suppressed`, `look`, `offset`, `along` and, where it can be drawn, `ink`:
/// `lines` {points, closed, width, dashes}, `fills`, `letters` {text, at, height, width}, `width`
/// and `scale`; `ties` are the places it stands at, {run, frame, arrow, elbow}, or `why` not. `widths` gives the page's widths of the characters at a
/// height of one, by the kind of font: `proportional`, `monospace`, or a font's own name.
#export_name("weld_symbols")
pub fn weld_symbols(widths : String) -> String {
  let out : Json = try {
    guard session.val is Some(s) else { raise Unfit("No design is open.") }
    let widths : Map[String, Json] = match @json.parse(widths) {
      Object(all) => all
      _ => Map([])
    }
    let own = @welding.symbols_look(s.model)
    let stands : Map[UInt64, @welding.SymbolStand] = Map([])
    for stand in @welding.symbol_stands(s.model) {
      stands[stand.id] = stand
    }
    let hidden = @welding.hidden_symbols(s.model)
    let rows = @welding.welds(s.model).map(record => {
      let row : Map[String, Json] = {
        "id": Json::number(record.id.to_double()),
        "name": Json::string(record.name()),
        "hidden": Json::boolean(hidden.contains(record.id)),
        "deleted": Json::boolean(record.symbol_deleted),
        "suppressed": Json::boolean(record.suppressed),
      }
      if record.settings.symbol_look is Some(look) {
        row["look"] = look.to_json()
      }
      if record.symbol_place is Some(place) {
        if place.offset is Some(offset) {
          row["offset"] = point(offset)
        }
        if place.along is Some(along) {
          row["along"] = Json::number(along)
        }
      }
      if stands.get(record.id) is Some(stand) {
        if stand.why is Some(why) {
          row["why"] = Json::string(sentence(why))
        }
        let place = record.symbol_place.unwrap_or({ offset: None, along: None, })
        row["ties"] = Json::array(
          stand.ties.map(tie => {
            let at = tie.resolve(place)
            let (along, side, across) = tie.frame()
            let out : Map[String, Json] = {
              "run": [point(tie.run.0), point(tie.run.1)],
              "frame": [point(along), point(side), point(across)],
              "arrow": point(at.arrow),
            }
            if at.elbow is Some(elbow) {
              out["elbow"] = point(elbow)
            }
            Json::object(out)
          }),
        )
      }
      let ink = symbol_ink(record, own, widths) catch { _ => None }
      if ink is Some(ink) {
        row["ink"] = ink
      }
      Json::object(row)
    })
    {
      "look": match own {
        Some(look) => look.to_json()
        None => Json::object(Map([]))
      },
      "welds": Json::array(rows),
    }
  } catch {
    e => { "error": reason(e), "welds": [] }
  }
  out.stringify()
}

///|
fn symbol_ink(
  record : @weld.Record,
  design : @weld.Look?,
  widths : Map[String, Json],
) -> Json? raise {
  let symbol = match record.symbol {
    Some(symbol) => symbol
    None => record.settings.symbol()
  }
  let none : @weld.Look = {
    colour: None,
    line_width: None,
    font: None,
    font_size: None,
  }
  let own = record.settings.symbol_look.unwrap_or(none)
  let all = design.unwrap_or(none)
  let font = if own.font is None { all.font } else { own.font }
  let size = if own.font_size is None { all.font_size } else { own.font_size }
  let line = if own.line_width is None {
    all.line_width
  } else {
    own.line_width
  }
  let colour = if own.colour is None { all.colour } else { own.colour }
  let scale = size.unwrap_or(LETTERS) / LETTERS
  let width = line
    .map_or(LETTERS / 10.0, d => d / scale)
    .clamp(min=0.01, max=LETTERS / 4.0)
  let family = match font {
    Some(Monospace) => "monospace"
    Some(Named(name)) => name
    _ => "proportional"
  }
  let table = match widths.get(family) {
    Some(Object(table)) => table
    _ =>
      match widths.get("proportional") {
        Some(Object(table)) => table
        _ => Map([])
      }
  }
  let measure = (text : String, height : Double) => {
    let mut sum = 0.0
    for c in text {
      sum += match table.get(c.to_string()) {
        Some(Number(w, ..)) => w
        _ => 0.6
      }
    }
    sum * height
  }
  let drawing = symbol.draw(
    @weld.Convention::named(record.settings.symbol_standard),
    written_length,
    measure,
    height=LETTERS,
    width~,
  )
  let lines : Array[Json] = []
  let fills : Array[Json] = []
  for mark in drawing.marks {
    match mark {
      Fill(curves) => fills.push(drawn_points(curves, scale))
      Stroke(curves, closed~, width~, dashes~) =>
        lines.push({
          "points": drawn_points(curves, scale),
          "closed": closed,
          "width": width * scale,
          "dashes": match dashes {
            Some((dash, gap, from)) => [dash * scale, gap * scale, from * scale]
            None => Json::null()
          },
        })
    }
  }
  let ink : Map[String, Json] = {
    "lines": Json::array(lines),
    "fills": Json::array(fills),
    "letters": Json::array(
      drawing.letters.map(l => {
        "text": l.text,
        "at": [
          Json::number(l.baseline.x * scale),
          Json::number(l.baseline.y * scale),
        ],
        "height": l.height * scale,
      }),
    ),
    "font": Json::string(family),
    "width": Json::number(width * scale),
    "scale": Json::number(scale),
  }
  if colour is Some((r, g, b)) {
    ink["colour"] = [
      Json::number(r.to_double()),
      Json::number(g.to_double()),
      Json::number(b.to_double()),
    ]
  }
  Some(Json::object(ink))
}
