// A drawing's own symbols and where they are placed: crates/doc/src/drawing/symbol.rs and
// crates/engine/src/drawing_scene/symbol.rs.

///|
/// One piece of a symbol, in millimetres of paper from its insertion point: a line, closed or not,
/// a filled outline, or a text with the height of its capitals.
pub(all) enum SymbolPiece {
  Drawn(Array[Seg2], Bool, SymbolLine)
  Painted(Array[Seg2])
  Lettered(Vec2, Array[CellPart], Double, TextAlign)
}

///|
/// The kinds of line a symbol is drawn in. Those of centres and thin ones are drawn alike.
pub(all) enum SymbolLine {
  Wide
  Dashed
  Centre
  Thin
}

///|
priv struct Symbol {
  name : String
  pieces : Array[SymbolPiece]
}

///|
/// One place a symbol sits on a sheet or on a view.
priv struct PlacedSymbol {
  id : UInt64
  symbol : UInt64
  on : NoteOn
  /// What it is anchored to in the model.
  end : NoteEnd?
  at : Vec2
  scale : Double
  angle : Double
  answers : Map[String, String]
}

///|
fn read_symbol(json : Json) -> Symbol raise DrawingError {
  let f = fields_of(json, "a symbol", ["id", "name", "pieces"])
  let pieces = as_list(needed(f, "pieces"), "a symbol's pieces").map(json => {
    let (kind, inner) = variant_of(json, "a symbol's piece")
    let path = (f : Map[String, Json], closed : Bool) => {
      let path = as_list(needed(f, "path"), "a symbol's line").map(stored_piece)
      check_path(path, closed)
      let on_paper = (p : Vec2) => {
        is_paper_coordinate(p.x) && is_paper_coordinate(p.y)
      }
      require(
        path.all(seg => {
          let b = seg.bounds()
          on_paper(b.min) && on_paper(b.max)
        }),
        "each line is at most \{MAX_SIDE_MM} mm from its origin",
      )
      path
    }
    match kind {
      "stroke" => {
        let f = fields_of(inner, "a symbol's line", ["path", "closed", "line"])
        let closed = match given(f, "closed") {
          Some(json) => as_bool(json, "a symbol's `closed`")
          None => false
        }
        let line : SymbolLine = match
          as_text(needed(f, "line"), "a symbol's kind of line") {
          "visible" => Wide
          "hidden" => Dashed
          "centre" => Centre
          "thin" => Thin
          name => damaged("unknown kind of line `\{name}`")
        }
        SymbolPiece::Drawn(path(f, closed), closed, line)
      }
      "fill" =>
        SymbolPiece::Painted(
          path(fields_of(inner, "a symbol's fill", ["path"]), true),
        )
      "text" => {
        let f = fields_of(inner, "a symbol's text", [
          "at", "content", "cap_mm", "align",
        ])
        let content = read_content(needed(f, "content"), formats=true)
        require(!content.is_empty(), "a text has some text")
        require(content.length() <= 64, "a cell has at most 64 parts")
        for part in content {
          require(
            !(part is Field(Row, _)),
            "a text's fields read the drawing, its sheet, its component, its newest revision or a prompt",
          )
        }
        check_cell_text(
          content.map(part => {
            match part {
              Words(words) => words
              Field(_, key) => key
            }
          }),
        )
        let cap = match given(f, "cap_mm") {
          Some(json) => {
            let cap = as_number(json, "a text's height")
            require(
              cap >= 0.5 && cap <= 100.0,
              "a text's height is 0.5 to 100 mm",
            )
            cap
          }
          None => TEXT_MM
        }
        let at = stored_point(needed(f, "at"))
        require(
          is_paper_coordinate(at.x) && is_paper_coordinate(at.y),
          "a text starts at most \{MAX_SIDE_MM} mm from its origin",
        )
        SymbolPiece::Lettered(at, content, cap, read_align(given(f, "align")))
      }
      _ => damaged("unknown piece of a symbol `\{kind}`")
    }
  })
  require(
    pieces.length() >= 1 && pieces.length() <= 1000,
    "it has 1 to 1000 pieces",
  )
  require(
    pieces.iter().filter(p => p is Lettered(_, _, _, _)).count() <= 64,
    "at most 64 of its pieces are texts",
  )
  let name = as_text(needed(f, "name"), "a symbol's name")
  check_name(name, "its")
  { name, pieces, }
}

///|
fn read_placed_symbol(json : Json) -> PlacedSymbol raise DrawingError {
  let f = fields_of(json, "a placed symbol", [
    "id", "symbol", "anchor", "at", "scale", "angle", "answers",
  ])
  let (on, end) = read_note_anchor(needed(f, "anchor"))
  let at = stored_point(needed(f, "at"))
  require(
    is_paper_coordinate(at.x) && is_paper_coordinate(at.y),
    "its place is at most 5000 mm on paper",
  )
  let scale = as_number(needed(f, "scale"), "a symbol's scale")
  require(scale >= 0.01 && scale <= 100.0, "its scale is 0.01 to 100")
  let answers = Map([])
  if given(f, "answers") is Some(json) {
    guard json is Object(given) else { damaged("a symbol's answers") }
    for key, answer in given {
      answers[key] = as_text(answer, "an answer")
    }
  }
  {
    id: as_id(needed(f, "id")),
    symbol: as_id(needed(f, "symbol")),
    on,
    end,
    at,
    scale,
    angle: as_number(needed(f, "angle"), "a symbol's angle"),
    answers,
  }
}

///|
/// What a placement draws from the middle of its view or the corner of its sheet: its lines and
/// fills, and then its texts.
fn PlacedSymbol::items(
  self : PlacedSymbol,
  symbol : Symbol,
  group : LineGroup,
  values : FieldValues,
  origin : Vec2,
  lettering : Lettering?,
) -> (Array[Item], Bool) raise DrawingError {
  let odd = "its place, scale or angle isn't a finite number"
  guard Similarity2::new(self.scale, self.angle, self.at + origin) is Some(map) &&
    Similarity2::new(self.scale, self.angle, self.at) is Some(near) else {
    raise Invalid(odd)
  }
  let out = []
  for piece in symbol.pieces {
    match piece {
      Drawn(path, closed, line) =>
        out.push(
          Item::Stroke(
            path=path.map(seg => seg.similar(map)),
            closed~,
            width=if line is Wide { group.wide() } else { group.narrow() },
            pattern=if line is Dashed {
              Some({ lengths: group.hidden_dashes(), phase: 0.0, })
            } else {
              None
            },
          ),
        )
      Painted(path) => out.push(Item::Fill([path.map(seg => seg.similar(map))]))
      Lettered(_, _, _, _) => ()
    }
  }
  let dir = vec2(@det.cos(self.angle), @det.sin(self.angle))
  let mut unset = false
  for piece in symbol.pieces {
    guard piece is Lettered(at, content, cap, align) else { continue }
    guard lettering is Some(lettering) else {
      unset = true
      continue
    }
    let content = content.map(part => {
      match part {
        Field(Prompt, key) =>
          CellPart::Words(self.answers.get(key).unwrap_or(""))
        _ => part
      }
    })
    let text = values.text({
      content,
      cap: TEXT_MM,
      align: Left,
      wrap: false,
      image: None,
      mass_unit: "",
    })
    let cap = cap * self.scale
    let set = lettering.text(text, cap, align~)
    let reach = match align {
      Left => set.half.x
      Center => 0.0
      Right => -set.half.x
    }
    let centre = near.apply(at) + dir.scale(reach)
    for item in set.placed(cap, centre, dir) {
      if moved(item, origin) is Some(item) {
        out.push(item)
      }
    }
  }
  (out, unset)
}

///|
/// The symbols placed on a sheet and on its drawn views, by id. What can't be drawn goes to
/// `missing`; one whose edge or corner is gone, to `to_check`. Also whether a text waits for a font.
fn Drawing::symbol_groups(
  self : Drawing,
  sheet : Sheet,
  on_views : Map[UInt64, (ResolvedView, ViewPicture)],
  bodies : () -> Result[Bodies, DrawingError],
  values : FieldValues,
  lettering : Lettering?,
  missing : Array[String],
  to_check : Array[String],
  gaps : Omitted,
) -> (Array[Group], Bool) {
  let out = []
  let mut unset = false
  let symbols : Map[UInt64, Result[Symbol, DrawingError]] = Map([])
  for json in self.stored("symbols") {
    if stored_id(json) is Some(id) {
      symbols[id] = Ok(read_symbol(json)) catch { e => Err(e) }
    }
  }
  for json in self.stored("placed_symbols") {
    try {
      let one = read_placed_symbol(json)
      let (group, origin) = match one.on {
        Sheet(id) => {
          if id != sheet.id {
            continue
          }
          (sheet.line_group.unwrap_or(self.line_group), vec2(0.0, 0.0))
        }
        View(id) => {
          guard self.view(id) is Some(view) else {
            raise Invalid("its view doesn't exist")
          }
          if view.sheet != sheet.id {
            continue
          }
          guard on_views.get(id) is Some((resolved, _)) else {
            raise Invalid("its view isn't drawn")
          }
          (resolved.line_group, self.view_centre(id))
        }
      }
      guard symbols.get(one.symbol) is Some(symbol) else {
        raise Invalid("the drawing doesn't have its symbol")
      }
      let symbol = symbol.unwrap_or_error()
      let (items, waits) = one.items(symbol, group, values, origin, lettering)
      unset = unset || waits
      if one.end is Some(end) &&
        one.on is View(id) &&
        on_views.get(id) is Some((resolved, _)) {
        let bodies = self.source_bodies(resolved, bodies)
        ignore(bodies.settled(() => bodies.note_end(end), near_points)) catch {
          e => {
            to_check.push(
              "what the symbol \{quoted_name(symbol.name)} is placed on was not found again (\{e.message()}): it stays where it was",
            )
            gaps.loose.push({ kind: PlacedSymbol, id: one.id, why: e, })
          }
        }
      }
      if !items.is_empty() {
        out.push({ object: one.id, kind: PlacedSymbol, items, })
      }
    } catch {
      e => {
        missing.push("a symbol (\{e.message()})")
        gaps.unshown.push({
          kind: PlacedSymbol,
          id: stored_id(json).unwrap_or(0UL),
          why: e,
        })
      }
    }
  }
  out.sort_by((a, b) => a.object.compare(b.object))
  (out, unset)
}

///|
fn quoted_name(name : String) -> String {
  "\"" + name + "\""
}
