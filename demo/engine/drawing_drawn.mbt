// What a person draws on a sheet: lines, rectangles, circles and arcs in sketches of the sheet,
// fills of their outlines, patterns for them, and symbols of the drawing's own.

///|
/// How near two ends of lines are one point, in millimetres of paper.
let one_point = 1.0e-6

///|
/// How far the points sent for a curve may be from it, in millimetres of paper.
let seen_apart = 0.05

///|
/// The points of a shape, in millimetres on the sheet.
fn asked_places(asked : Map[String, Json]) -> Array[@values.Vec2] raise Unfit {
  guard asked.get("points") is Some(Array(items)) else {
    raise Unfit("The shape has no points.")
  }
  items.map(item => {
    guard asked_point(Map([("at", item)])) is Some(at) else {
      raise Unfit("That is no place on the sheet.")
    }
    at
  })
}

///|
/// The sketch of `sheet` that shapes go into: the last of its own.
fn sketch_on(
  d : @drawing.Drawing,
  sheet : UInt64,
) -> @drawing.DrawnSketch? raise {
  d
  .sketches()
  .filter(s => s.sheet == sheet && s.view is None && !s.format)
  .last()
}

///|
/// The point of a sketch at `at`: one that is there, or a new one.
fn point_at(sketch : @sketch.Sketch, at : @values.Vec2) -> Int32 raise {
  for i, p in sketch.points {
    // The first is the origin, which stays.
    if i > 0 && p.pos.dist(at) <= one_point {
      return i
    }
  }
  sketch.add_point(at)
}

///|
/// Puts a shape through `at` into a sketch.
fn draw_shape(
  sketch : @sketch.Sketch,
  shape : String,
  at : Array[@values.Vec2],
) -> Unit raise {
  for i in 1..<at.length() {
    if at[i].dist(at[i - 1]) <= one_point {
      raise Unfit("Two of its points are the same.")
    }
  }
  match (shape, at) {
    ("line", [_, _, ..]) => {
      let ends = at.map(p => point_at(sketch, p))
      for i in 1..<ends.length() {
        ignore(sketch.add_line_pts(ends[i - 1], ends[i]))
      }
    }
    ("rectangle", [p, q]) => {
      if (p.x - q.x).abs() <= one_point || (p.y - q.y).abs() <= one_point {
        raise Unfit("The two corners must lie apart both ways.")
      }
      let ends : Array[@values.Vec2] = [
        p,
        { x: q.x, y: p.y, },
        q,
        { x: p.x, y: q.y, },
      ]
      let ends = ends.map(p => point_at(sketch, p))
      for i in 0..<4 {
        ignore(sketch.add_line_pts(ends[i], ends[(i + 1) % 4]))
      }
    }
    ("circle", [centre, rim]) =>
      ignore(sketch.add_circle(centre, centre.dist(rim)))
    ("arc", [from, through, to]) => {
      let (u, v) = (through - from, to - from)
      let area = u.x * v.y - u.y * v.x
      if area.abs() <= 1.0e-9 * u.len() * v.len() || from.dist(to) <= one_point {
        raise Unfit("The three points of an arc can't lie in one line.")
      }
      let (a, b) = (u.dot(u), v.dot(v))
      let centre : @values.Vec2 = {
        x: from.x + (v.y * a - u.y * b) / (2.0 * area),
        y: from.y + (u.x * b - v.x * a) / (2.0 * area),
      }
      // An arc runs counterclockwise.
      let (start, end) = if area > 0.0 { (from, to) } else { (to, from) }
      let (a, b) = (point_at(sketch, start), point_at(sketch, end))
      ignore(sketch.add_arc(centre, start, end, a~, b~))
    }
    _ => raise Unfit("There is no such shape with that many points.")
  }
}

///|
/// The outline at `at` of what is drawn on a sheet, the smallest, and its sketch.
fn outline_at(
  d : @drawing.Drawing,
  sheet : UInt64,
  at : @values.Vec2,
  model : @build.Model,
) -> (UInt64, @drawing.FillOutline) raise {
  let mut best = None
  let mut parts = 0
  for s in d.sketches() {
    if s.sheet != sheet || s.view is Some(_) || s.format {
      continue
    }
    let (found, others) = d.fill_outlines(s.id, model~)
    parts += others
    for o in found {
      if !@profile.Region2Geom::contains(o.region, at) {
        continue
      }
      let sides = bounds_of(o.region.outer.segs).size()
      let size = sides.x * sides.y
      if best is Some((least, _, _)) && least <= size {
        continue
      }
      best = Some((size, s.id, o))
    }
  }
  match best {
    Some((_, sketch, outline)) => (sketch, outline)
    None =>
      raise Unfit(
        if parts > 0 {
          "No closed outline is there. Lines that cross or end on another line aren't joined: draw the outline from corner to corner."
        } else {
          "No closed outline is there. Click inside a shape that you have drawn on the sheet."
        },
      )
  }
}

///|
/// The box round some curves.
fn bounds_of(segs : Array[@values.Seg2]) -> @geom.Aabb2 {
  segs.fold(init=@geom.Aabb2::from_iter(Iter::empty()), (box, s) => {
    box.union(@profile.Seg2Geom::bounds(s))
  })
}

///|
/// How a fill looks: `solid`, `lines`, `cross`, or the id of a pattern of the drawing, drawn with
/// lines `pen` wide. A built-in pattern comes into the drawing with its first use.
fn asked_look_of_fill(
  d : @drawing.Drawing,
  asked : Map[String, Json],
  ids : @drawing.IdSource,
) -> (@drawing.Drawing, @drawing.FillLook) raise {
  let look = asked_text(asked, "look").unwrap_or("solid")
  if look == "solid" {
    return (d, Solid)
  }
  let pen = match asked.get("pen") {
    Some(Number(n, ..)) if n > 0.0 && n <= 5.0 => n
    None => 0.18
    _ =>
      raise Unfit("The width of the lines is a number of millimetres up to 5.")
  }
  let own : (@drawing.BuiltInPattern, String)? = match look {
    "lines" => Some((Lines45, "LINES_45"))
    "cross" => Some((CrossHatch, "CROSS_HATCH"))
    _ => None
  }
  match own {
    Some((pattern, name)) =>
      match d.patterns().iter().find_first(p => p.1 == name) {
        Some((id, _, _)) => (d, Pattern(id, pen~))
        None => {
          let (d, id) = d.add_pattern(pattern, ids)
          (d, Pattern(id, pen~))
        }
      }
    None =>
      (d, Pattern(asked_id(Map([("look", Json::string(look))]), "look"), pen~))
  }
}

///|
/// The pieces of a symbol made of what is drawn on a sheet, round the middle of it, with a text
/// under it that is `asked` for at each place.
fn symbol_of_sheet(
  d : @drawing.Drawing,
  sheet : UInt64,
  text : Bool,
) -> Array[@drawing.SymbolPiece] raise {
  let curves = []
  for s in d.sketches() {
    if s.sheet == sheet && s.view is None && !s.format {
      for i, c in s.sketch.curves {
        if !c.construction && !c.centerline {
          curves.push(
            (s.sketch.exact_pieces(i), c.kind is (Circle(..) | Ellipse(..))),
          )
        }
      }
    }
  }
  if curves.is_empty() {
    raise Unfit("Draw the symbol on the sheet first.")
  }
  let box = bounds_of(curves.map(c => c.0).flatten())
  let middle = box.center()
  let pieces : Array[@drawing.SymbolPiece] = curves.map(c => {
    Drawn(
      c.0.map(s => @profile.Seg2Geom::map_controls(s, p => p - middle)),
      c.1,
      Thin,
    )
  })
  if text {
    pieces.push(
      Lettered(
        { x: 0.0, y: box.min.y - middle.y - 5.0, },
        [Field(Prompt, "text")],
        3.5,
        Center,
      ),
    )
  }
  pieces
}

///|
/// The sketch with a curve moved `by` with its ends, and with what else ends there.
fn moved_curve(
  sketch : @sketch.Sketch,
  id : String,
  by : @values.Vec2,
) -> @sketch.Sketch raise {
  let sketch = sketch.copy()
  guard sketch.curve_index(id) is Some(i) else {
    raise Unfit("The shape is gone.")
  }
  let ends = match sketch.curves[i].kind {
    Line(a~, b~) => [a, b]
    Circle(c~, ..) => [c]
    Arc(c~, a~, b~) => [c, a, b]
    _ =>
      raise Unfit(
        "Only lines, circles and arcs can be moved here. Move this one in SolidCraft.",
      )
  }
  for k in ends {
    let p = sketch.points[k]
    if k == 0 || p.fixed {
      raise Unfit("The shape is held where it is.")
    }
    sketch.points[k] = { ..p, pos: p.pos + by, }
  }
  // An arc whose end another arc took along keeps its middle where it can.
  for j, c in sketch.curves {
    if j != i && c.kind is Arc(c=centre, a~, b~) {
      let (o, p, q) = (
        sketch.points[centre].pos,
        sketch.points[a].pos,
        sketch.points[b].pos,
      )
      if (o.dist(p) - o.dist(q)).abs() > one_point {
        raise Unfit(
          "An arc is joined to it, which can't follow. Remove the shapes and draw them again there.",
        )
      }
    }
  }
  sketch
}

///|
/// A change of what is drawn on a sheet; None for another kind of change.
fn drawn_on(
  s : Session,
  d : @drawing.Drawing,
  what : String,
  asked : Map[String, Json],
  file : Bytes?,
  ids : @drawing.IdSource,
  made : Map[String, Json],
) -> @drawing.Drawing? raise {
  let place = () => {
    guard asked_point(asked) is Some(at) else {
      raise Unfit("That is no place on the sheet.")
    }
    at
  }
  let answers = () => {
    let out : Map[String, String] = Map([])
    if asked.get("answers") is Some(Object(texts)) {
      for key, text in texts {
        if text is String(text) {
          out[key] = text
        }
      }
    }
    out
  }
  let real = (name : String, least : Double, why : String) => {
    match asked.get(name) {
      None => None
      Some(Number(n, ..)) if n >= least && n.abs() <= 1.0e6 => Some(n)
      _ => raise Unfit(why)
    }
  }
  let scale = () => {
    real("scale", 1.0e-3, "The scale of a symbol is a number above 0.")
  }
  let angle = () => {
    real("angle", -1.0e6, "The angle is a number of degrees.").map(a => {
      a * @math.PI / 180.0
    })
  }
  // The sketch of the shape asked for, by its id.
  let holder = () => {
    let id = asked_id(asked, "sketch")
    guard d.sketches().iter().find_first(s => s.id == id) is Some(one) else {
      raise Unfit("The shape is gone.")
    }
    one
  }
  let next = match what {
    "shape" => {
      let sheet = asked_sheet(d, asked)
      let old = sketch_on(d, sheet)
      let sketch = match old {
        Some(old) => old.sketch.copy()
        None => @sketch.Sketch::new()
      }
      draw_shape(
        sketch,
        asked_text(asked, "shape").unwrap_or(""),
        asked_places(asked),
      )
      match old {
        Some(old) => d.set_sketch(old.id, sketch)
        None => d.add_sketch(sheet, sketch, ids).0
      }
    }
    "move_shape" => {
      let one = holder()
      d.set_sketch(
        one.id,
        moved_curve(
          one.sketch,
          asked_text(asked, "curve").unwrap_or(""),
          place(),
        ),
      )
    }
    "remove_shape" => {
      let one = holder()
      let sketch = one.sketch.copy()
      guard sketch.curve_index(asked_text(asked, "curve").unwrap_or(""))
        is Some(i) else {
        raise Unfit("The shape is gone.")
      }
      sketch.remove_curves([i])
      if sketch.curves.is_empty() {
        d.remove_sketch(one.id)
      } else {
        d.set_sketch(one.id, sketch)
      }
    }
    "remove_drawn" => {
      let sheet = asked_sheet(d, asked)
      let mut next = d
      for s in d.sketches() {
        if s.sheet == sheet && s.view is None && !s.format {
          next = next.remove_sketch(s.id)
        }
      }
      next
    }
    "fill" => {
      let (sketch, outline) = outline_at(
        d,
        asked_sheet(d, asked),
        place(),
        s.model,
      )
      let same = d
        .fills()
        .iter()
        .any(f => {
          f.sketch == sketch &&
          f.outer == outline.outer &&
          f.holes == outline.holes
        })
      if same {
        raise Unfit(
          "This outline is filled already. Choose the fill to change it.",
        )
      }
      let (d, look) = asked_look_of_fill(d, asked, ids)
      let (next, id) = d.add_fill(sketch, outline, look, ids, model=s.model)
      made["fill"] = id_text(id)
      next
    }
    "set_fill" => {
      let (d, look) = asked_look_of_fill(d, asked, ids)
      d.set_fill(asked_id(asked, "fill"), look~, model=s.model)
    }
    "move_fill" => {
      let id = asked_id(asked, "fill")
      let (sketch, outline) = outline_at(
        d,
        asked_sheet(d, asked),
        place(),
        s.model,
      )
      for f in d.fills() {
        if f.id == id && f.sketch != sketch {
          raise Unfit("A fill stays with the drawing it was made in.")
        }
        if f.id != id &&
          f.sketch == sketch &&
          f.outer == outline.outer &&
          f.holes == outline.holes {
          raise Unfit("This outline is filled already.")
        }
      }
      d.set_fill(id, outline~, model=s.model)
    }
    "remove_fill" => d.remove_fill(asked_id(asked, "fill"))
    "patterns" => {
      guard file is Some(bytes) else { raise Unfit("There is no file.") }
      let text = @utf8.decode(bytes) catch {
        _ => raise Unfit("This is no pattern file: it is not plain text.")
      }
      let (next, new) = d.import_patterns(
        text,
        if asked.get("inches") is Some(True) {
          Inches
        } else {
          Millimetres
        },
        ids,
      )
      made["patterns"] = Json::array(new.map(id_text))
      next
    }
    "remove_pattern" => d.remove_pattern(asked_id(asked, "pattern"))
    "symbol" => {
      let name = asked_text(asked, "name").unwrap_or("").trim().to_owned()
      if name.is_empty() {
        raise Unfit("Give the symbol a name.")
      }
      let (next, id) = d.define_symbol(
        name,
        symbol_of_sheet(
          d,
          asked_sheet(d, asked),
          asked.get("text") is Some(True),
        ),
        ids,
      )
      made["symbol"] = id_text(id)
      next
    }
    "rename_symbol" =>
      d.set_symbol(
        asked_id(asked, "symbol"),
        name=asked_text(asked, "name").unwrap_or("").trim().to_owned(),
      )
    "remove_symbol" =>
      d.remove_symbol(
        asked_id(asked, "symbol"),
        placements=asked.get("placed") is Some(True),
      )
    "place_symbol" => {
      let (next, id) = d.place_symbol(
        asked_id(asked, "symbol"),
        asked_sheet(d, asked),
        place(),
        ids,
        scale=scale().unwrap_or(1.0),
        angle=angle().unwrap_or(0.0),
        answers=answers(),
      )
      made["placed"] = id_text(id)
      next
    }
    "point_symbol" => {
      let bodies = bodies_to_draw(s)
      let view = asked_id(asked, "view")
      guard asked_picks(asked) is [spot] &&
        d.pick(view, spot, bodies) is Some(pick) else {
        raise Unfit("There is no line of the view there.")
      }
      let (next, id) = d.place_symbol(
        asked_id(asked, "symbol"),
        view,
        place(),
        ids,
        scale=scale().unwrap_or(1.0),
        angle=angle().unwrap_or(0.0),
        answers=answers(),
        pick=(pick, bodies),
      )
      made["placed"] = id_text(id)
      next
    }
    "set_symbol_place" =>
      d.set_symbol_place(
        asked_id(asked, "placed"),
        at?=asked_point(asked),
        scale?=scale(),
        angle?=angle(),
        answers?=if asked.contains("answers") { Some(answers()) } else { None },
      )
    "remove_symbol_place" => d.remove_symbol_place(asked_id(asked, "placed"))
    _ => return None
  }
  Some(next)
}

///|
/// What is drawn on a sheet, for `drawing_show`: `shapes`, `fills`, `patterns`, `symbols` and
/// `placed`; and the fills `at_risk`, which SolidCraft 0.70 may refuse.
fn drawn_there(
  d : @drawing.Drawing,
  sheet : UInt64,
  picture : @drawing.SheetPicture,
  model : @build.Model,
  out : Map[String, Json],
) -> Unit raise {
  let shapes = []
  let own = Map([])
  for s in d.sketches() {
    own[s.id] = s.sheet == sheet && !s.format
    if s.sheet != sheet || s.view is Some(_) || s.format {
      continue
    }
    for i, c in s.sketch.curves {
      let line = []
      for piece in s.sketch.exact_pieces(i) {
        for p in @geom.seg_polyline(piece, seen_apart) {
          line.push(on_paper(p))
        }
      }
      shapes.push(
        Json::object({
          "id": Json::string("\{s.id}/\{c.id}"),
          "sketch": id_text(s.id),
          "curve": Json::string(c.id),
          "kind": Json::string(
            match c.kind {
              Line(..) => "Line"
              Circle(..) => "Circle"
              Arc(..) => "Arc"
              Ellipse(..) => "Ellipse"
              Spline(..) => "Spline"
              Conic(..) => "Conic"
            },
          ),
          "line": Json::array(line),
        }),
      )
    }
  }
  // The box round what an object draws.
  let box_of = (id : UInt64) => {
    let segs = []
    for g in picture.scene.groups {
      if g.object == id {
        for item in g.items {
          match item {
            Stroke(path~, ..) => segs.append(path)
            Fill(loops) => segs.append(loops.flatten())
            _ => ()
          }
        }
      }
    }
    if segs.is_empty() {
      Json::null()
    } else {
      box_json(bounds_of(segs))
    }
  }
  out["shapes"] = Json::array(shapes)
  out["at_risk"] = Json::array(
    fills_at_risk(
      d,
      d.fills().filter(f => own.get(f.sketch) is Some(true)),
      model,
    ),
  )
  out["fills"] = Json::array(
    d
    .fills()
    .filter(f => own.get(f.sketch) is Some(true))
    .map(f => {
      Json::object({
        "id": id_text(f.id),
        "look": match f.look {
          Solid => Json::string("solid")
          Pattern(id, ..) => id_text(id)
        },
        "pen": match f.look {
          Solid => Json::null()
          Pattern(_, pen~) => number(Some(pen))
        },
        "box": box_of(f.id),
      })
    }),
  )
  out["patterns"] = Json::array(
    d
    .patterns()
    .map(p => {
      Json::object({
        "id": id_text(p.0),
        "name": Json::string(p.1),
        "about": Json::string(p.2),
      })
    }),
  )
  out["symbols"] = Json::array(
    d
    .symbols()
    .map(s => {
      Json::object({
        "id": id_text(s.id),
        "name": Json::string(s.name),
        "prompts": Json::array(s.prompts.map(p => Json::string(p))),
      })
    }),
  )
  out["placed"] = Json::array(
    d
    .symbol_places()
    .filter(p => p.sheet == sheet)
    .map(p => {
      let answers : Map[String, Json] = Map([])
      for key, text in p.answers {
        answers[key] = Json::string(text)
      }
      Json::object({
        "id": id_text(p.id),
        "symbol": id_text(p.symbol),
        "view": match p.view {
          Some(view) => id_text(view)
          None => Json::null()
        },
        "at": on_paper(p.at),
        "scale": number(Some(p.scale)),
        "angle": number(Some(p.angle * 180.0 / @math.PI)),
        "answers": Json::object(answers),
        "box": box_of(p.id),
      })
    }),
  )
}
