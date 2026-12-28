// The settings of a drawing, and of what it holds: `drawing.set`, `drawing.sheet.set` and the
// `….edit` commands. A request has only what changes; null takes a setting away, so that it follows
// the view's parent, the sheet or the drawing again.

///|
/// What a request says of the setting `key`: nothing, that it goes (`Some(None)`), or its value.
fn[T] setting(
  asked : Map[String, Json],
  key : String,
  read : (Json) -> T? raise,
) -> T?? raise {
  match asked.get(key) {
    None => None
    Some(Null) => Some(None)
    Some(value) => {
      guard read(value) is Some(value) else {
        raise Unfit("`\{key}` is not a value it can have.")
      }
      Some(Some(value))
    }
  }
}

///|
/// The same for a setting that always has a value.
fn[T] value(
  asked : Map[String, Json],
  key : String,
  read : (Json) -> T? raise,
) -> T? raise {
  match setting(asked, key, read) {
    None => None
    Some(None) => raise Unfit("`\{key}` can't be empty.")
    Some(one) => one
  }
}

///|
fn as_words(json : Json) -> String? {
  match json {
    String(text) => Some(text)
    _ => None
  }
}

///|
fn as_flag(json : Json) -> Bool? {
  match json {
    True => Some(true)
    False => Some(false)
    _ => None
  }
}

///|
fn as_size(json : Json) -> Double? {
  match json {
    Number(n, ..) if !(n.is_nan() || n.is_inf()) => Some(n)
    _ => None
  }
}

///|
fn as_count(json : Json) -> Int32? {
  match json {
    Number(n, ..) if n.floor() == n && n.abs() <= 1000.0 => Some(n.to_int())
    _ => None
  }
}

///|
fn as_place(json : Json) -> @values.Vec2? {
  match json {
    [Number(x, ..), Number(y, ..)] => Some({ x, y, })
    _ => None
  }
}

///|
fn as_group(json : Json) -> @drawing.LineGroup? {
  match json {
    String(name) => @drawing.LineGroup::of_name(name)
    _ => None
  }
}

///|
fn as_style(json : Json) -> @drawing.VisualStyle? {
  match json {
    String(name) => @drawing.VisualStyle::named(name)
    _ => None
  }
}

///|
fn as_scale(json : Json) -> @drawing.Scale? raise {
  match json {
    String(text) => Some(@drawing.Scale::parse(text))
    _ => None
  }
}

///|
/// 0 for decimals, else what a fraction of an inch is rounded to.
fn as_format(json : Json) -> @drawing.LengthFormat? {
  match as_count(json) {
    Some(0) => Some(Decimal)
    Some(n) => Some(FractionalInch(n))
    None => None
  }
}

///|
fn as_end(json : Json) -> @drawing.EndStyle? {
  match json {
    "filled_arrow" => Some(FilledArrow)
    "closed_arrow" => Some(ClosedArrow)
    "open_arrow" => Some(OpenArrow)
    "oblique" => Some(Oblique)
    "dot" => Some(Dot)
    "open_circle" => Some(OpenCircle)
    "none" => Some(Nothing)
    _ => None
  }
}

///|
fn as_tolerance(json : Json) -> @sketch.DimensionTolerance? {
  match json {
    { "plus": Number(plus, ..), "minus": Number(minus, ..), .. } =>
      Some(PlusMinus(plus~, minus~))
    { "upper": Number(upper, ..), "lower": Number(lower, ..), .. } =>
      Some(Limits(upper~, lower~))
    { "fit": String(fit), .. } => Some(Fit(fit))
    _ => None
  }
}

///|
/// The columns of a table, as `drawing_columns` gives them.
fn as_columns(json : Json) -> Array[@drawing.TableColumn]? raise {
  guard json is Array(list) else { return None }
  let columns = []
  for one in list {
    guard one is Object({ "name": String(name), .. } as column) else {
      return None
    }
    let shows = list_of(column.get("shows")).map(part => {
      match part {
        { "say": String(words), .. } => @drawing.ColumnPart::Say(words)
        { "value": String(key), .. } => Value(key)
        _ => raise Unfit("A column shows words and values.")
      }
    })
    let one : @drawing.TableColumn = {
      name,
      heading: asked_text(column, "heading").unwrap_or(""),
      shows,
      width_mm: setting(column, "width", json => as_size(json)).unwrap_or(None),
      align: match column.get("align") {
        Some("centre") => Center
        Some("right") => Right
        _ => Left
      },
      printed: !(column.get("printed") is Some(False)),
    }
    columns.push(one)
  }
  Some(columns)
}

///|
/// The columns of a table, `{columns: [{name, heading, shows: [{say} or {value}], width, align,
/// printed}]}` or `{error}`: `{drawing, table}` asks for them.
#export_name("drawing_columns")
pub fn drawing_columns(text : String) -> String {
  let answer : Json = try {
    guard session.val is Some(s) && @json.parse(text) is Object(asked) else {
      raise Unfit("No design is open.")
    }
    let columns = asked_drawing(s, asked).table_columns(
      asked_id(asked, "table"),
    )
    let list = columns.map(c => {
      let shows = c.shows.map(part => {
        match part {
          Say(words) => ({ "say": Json::string(words) } : Json)
          Value(key) => { "value": Json::string(key) }
        }
      })
      let one : Json = {
        "name": Json::string(c.name),
        "heading": Json::string(c.heading),
        "shows": Json::array(shows),
        "width": number(c.width_mm),
        "align": match c.align {
          Left => "left"
          Center => "centre"
          Right => "right"
        },
        "printed": Json::boolean(c.printed),
      }
      one
    })
    Json::object({ "columns": Json::array(list) })
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) })
  }
  answer.stringify()
}

///|
/// The drawing with settings changed as `what` says, or None when it isn't one of these changes.
/// `lost` in `made` names the cells whose typed text a new title block has no place for.
fn set_up(
  s : Session,
  d : @drawing.Drawing,
  what : String,
  asked : Map[String, Json],
  made : Map[String, Json],
) -> @drawing.Drawing? raise {
  let to = match asked.get("to") {
    Some(Object(to)) => to
    _ => Map([])
  }
  let next = match what {
    "tune_drawing" =>
      d.set_settings({
        name: value(to, "name", json => as_words(json)),
        profile: value(to, "profile", json => as_words(json)),
        language: value(to, "language", json => as_words(json)),
        units: value(to, "units", json => as_words(json)),
        projection: value(to, "projection", x => {
          match x {
            String(name) => @drawing.Projection::of_name(name)
            _ => None
          }
        }),
        deferred: value(to, "deferred", json => as_flag(json)),
        font: value(to, "font", json => as_words(json)),
        text_height_mm: value(to, "text_height", json => as_size(json)),
        line_group: value(to, "line_group", json => as_group(json)),
        tangent_edges: value(to, "tangent_edges", json => as_flag(json)),
        revisions_from: value(to, "revisions_from", json => as_count(json)),
        letters_again: value(to, "letters_again", json => as_flag(json)),
        length_format: value(to, "fraction", json => as_format(json)),
      })
    "tune_sheet" => {
      let paper : @drawing.Paper? = match
        value(to, "paper", x => {
          match x {
            String("custom") =>
              match
                (
                  value(to, "width", json => as_size(json)),
                  value(to, "height", json => as_size(json)),
                ) {
                (Some(w), Some(h)) => Some(@drawing.PaperSize::Custom(w, h))
                _ => None
              }
            String(name) => Some(Standard(name))
            _ => None
          }
        }) {
        Some(size) =>
          Some({ size, portrait: to.get("portrait") is Some(True), })
        None => None
      }
      let typed = match to.get("typed") {
        Some(Object(cells)) =>
          cells.iter().map(cell => (cell.0, as_words(cell.1))).collect()
        _ => []
      }
      let (next, lost) = d.change_sheet(asked_sheet(d, asked), {
        name: value(to, "name", json => as_words(json)),
        paper,
        title_block: value(to, "title_block", x => {
          match x {
            "built_in" => Some(@drawing.SheetBlock::BuiltIn)
            "compact" => Some(Compact)
            "none" => Some(NoBlock)
            _ => None
          }
        }),
        typed,
        dpi: value(to, "dpi", json => as_size(json)),
        scale: setting(to, "scale", as_scale),
        line_group: setting(to, "line_group", json => as_group(json)),
        terminator: setting(to, "terminator", json => as_end(json)),
        uncounted: value(to, "uncounted", json => as_flag(json)),
        unprinted: value(to, "unprinted", json => as_flag(json)),
        margins: (
          value(to, "left", json => as_size(json)),
          value(to, "right", json => as_size(json)),
          value(to, "top", json => as_size(json)),
          value(to, "bottom", json => as_size(json)),
        ),
        filing_margin: value(to, "filing_margin", json => as_flag(json)),
      })
      if !lost.is_empty() {
        made["lost"] = Json::array(lost.map(name => Json::string(name)))
      }
      next
    }
    "tune_view" =>
      d.change_view(
        asked_id(asked, "view"),
        {
          ..@drawing.ViewChanges::none(),
          name: value(to, "name", json => as_words(json)),
          scale: setting(to, "scale", as_scale),
          style: setting(to, "style", json => as_style(json)),
          reference_style: setting(to, "reference_style", json => as_style(json)),
          reference_hides_model: setting(to, "reference_hides_model", json => {
            as_flag(json)
          }),
          reference_shown_percent: value(to, "reference_shown", json => {
            as_size(json)
          }),
          tangent_edges: setting(to, "tangent_edges", json => as_flag(json)),
          line_group: setting(to, "line_group", json => as_group(json)),
          linked: value(to, "linked", json => as_flag(json)),
          rotation: value(to, "rotation", json => as_size(json)),
          direction: value(to, "direction", x => {
            match x {
              String(name) => @drawing.NamedView::of_name(name)
              _ => None
            }
          }),
          border: value(to, "border", json => as_flag(json)),
          label: {
            letter: value(to, "letter", json => as_words(json)),
            words: value(to, "words", json => as_words(json)),
            scale_words: value(to, "scale_words", json => as_words(json)),
            name: value(to, "label_name", json => as_words(json)),
            show_letter: value(to, "show_letter", json => as_flag(json)),
            show_scale: value(to, "show_scale", json => as_flag(json)),
            shown: value(to, "label_shown", json => as_flag(json)),
            offset: setting(to, "label_offset", json => as_place(json)),
          },
        },
        bodies_to_draw(s),
      )
    "tune_dimension" =>
      d.change_dimension(
        asked_id(asked, "dimension"),
        {
          ..@drawing.DimensionChanges::none(),
          offset_mm: value(to, "offset", json => as_size(json)),
          text_at: setting(to, "text_at", json => as_place(json)),
          decimals: value(to, "decimals", json => as_count(json)),
          text_height_mm: setting(to, "text_height", json => as_size(json)),
          length_format: setting(to, "fraction", json => as_format(json)),
          override_text: value(to, "text", json => as_words(json)),
          first_end: setting(to, "first_end", json => as_end(json)),
          second_end: setting(to, "second_end", json => as_end(json)),
          tolerance: setting(to, "tolerance", json => as_tolerance(json)),
          role: value(to, "role", x => {
            match x {
              "normal" => Some(@drawing.Role::Normal)
              "auxiliary" => Some(Auxiliary)
              "exact" => Some(Exact)
              _ => None
            }
          }),
          direction: value(to, "direction", json => as_words(json)),
          as_model: value(to, "as_model", json => as_flag(json)),
          other_side: value(to, "other_side", json => as_flag(json)),
          diameter: value(to, "diameter", json => as_flag(json)),
        },
        bodies_to_draw(s),
      )
    "tune_table" =>
      d.change_table(asked_id(asked, "table"), {
        sheet: if to.contains("sheet") {
          Some(asked_id(to, "sheet"))
        } else {
          None
        },
        columns: value(to, "columns", as_columns),
        heading_below: value(to, "heading_below", json => as_flag(json)),
        row_height_mm: value(to, "row_height", json => as_size(json)),
        cap_mm: value(to, "cap", json => as_size(json)),
        rows: value(to, "rows", x => {
          match x {
            "all" => Some(@drawing.RowsShown::AllRows)
            "parts" => Some(OnlyParts)
            "assemblies" => Some(OnlyAssemblies)
            "purchased" => Some(OnlyPurchased)
            _ => None
          }
        }),
        ballooned: value(to, "ballooned", x => {
          match x {
            "any" => Some(@drawing.RowsBallooned::AnyRow)
            "sheet" => Some(BalloonOnSheet)
            "drawing" => Some(BalloonInDrawing)
            _ => None
          }
        }),
        contains: match to.get("contains") {
          Some(Object(texts)) =>
            Some(
              texts
              .iter()
              .filter(one => one.1 is String(text) && text != "")
              .map(one => (one.0, as_words(one.1).unwrap_or("")))
              .collect(),
            )
          _ => None
        },
        corner: value(to, "corner", x => {
          let corner : @drawing.TableCorner = match x {
            "top_left" => TopLeft
            "top_right" => TopRight
            "bottom_left" => BottomLeft
            "bottom_right" => BottomRight
            _ => return None
          }
          Some((corner, { x: 0.0, y: 0.0, }))
        }),
      })
    "tune_balloon" =>
      d.change_balloon(
        asked_id(asked, "balloon"),
        list?=if to.contains("list") {
          Some(
            if to.get("list") is Some(Null) {
              None
            } else {
              Some(asked_id(to, "list"))
            },
          )
        } else {
          None
        },
        along?=setting(to, "along", json => as_size(json)),
      )
    _ => return None
  }
  Some(next)
}

///|
/// Where the text of a dimension snaps while it is dragged, for `{drawing, sheet, dimension}`:
/// `{unit, across: [[at, kind, a, b]], along}`. `unit` runs along its line; the places of `along`
/// are measured on it, those of `across` square to it, turned left. `kind` is "part", "spacing" (`a`
/// of them), "share" (`a` of `b`) or "centre". `{}` where it goes freely.
#export_name("drawing_snaps")
pub fn drawing_snaps(text : String) -> String {
  let answer : Json = try {
    guard session.val is Some(s) && @json.parse(text) is Object(asked) else {
      raise Unfit("Nothing was asked.")
    }
    let back = rolled_to_end(s)
    defer back()
    let (d, picture) = asked_picture(s, text)
    guard sheet_letters.val is Some(letters) else {
      raise Unfit("The letters are not there yet.")
    }
    let snaps = d.dimension_snaps(
      asked_id(asked, "dimension"),
      picture,
      bodies_to_draw(s),
      letters,
    )
    let places = (all : Array[(Double, @drawing.SnapKind)]) => {
      Json::array(
        all.map(one => {
          let (kind, a, b) = match one.1 {
            PartOffset => ("part", 0, 0)
            Spacing(n) => ("spacing", n, 0)
            Fraction(a, b) => ("share", a, b)
            Centre => ("centre", 0, 0)
          }
          Json::array([
            number(Some(one.0)),
            Json::string(kind),
            whole(a),
            whole(b),
          ])
        }),
      )
    }
    match snaps {
      Some(snaps) =>
        {
          "unit": on_paper(snaps.unit),
          "across": places(snaps.across),
          "along": places(snaps.along),
        }
      None => Json::object(Map([]))
    }
  } catch {
    e => Json::object({ "error": Json::string(reason(e)) })
  }
  answer.stringify()
}
