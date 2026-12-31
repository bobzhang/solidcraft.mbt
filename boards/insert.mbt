// Insert PCB: a printed circuit board from the files it is made from, as a component with a sketch
// of its outline and holes and an extrude, which are edited as any other. Ported from
// `crates/engine/src/cmd/board_import.rs`. The copper, mask and silkscreen files aren't used.

///|
using @timeline {type Refused}

///|
fn[T] refuse(why : String) -> T raise Refused {
  raise Refused(why)
}

///|
fn words(error : Error) -> String {
  match error {
    @sketch.TooLarge =>
      "the board's outline and holes have more than the \{@sketch.DEFAULT_POINTS} points of a sketch"
    e => @timeline.said(e)
  }
}

///|
const THICKNESS : Double = 1.6

///|
const MAX_THICKNESS : Double = 20.0

///|
/// The most curves that an outline is looked for in: more take minutes.
const MAX_CURVES : Int32 = 200_000

///|
const MAX_DRILL_FILES : Int32 = 16

///|
const MAX_NAME : Int32 = 200

///|
/// What inserting a board made.
pub struct Board {
  component : UInt64
  /// The sketch `Outline`, the extrude and its bodies.
  sketch : UInt64
  feature : UInt64
  bodies : Array[String]
  holes : Int32
  slots : Int32
  /// How many vias there are. They aren't cut but in the sketch `Vias`, which is better hidden.
  vias : Int32
  via_sketch : UInt64?
  /// Holes and slots that aren't wholly in the board, or are there twice.
  skipped : Int32
  thickness : Double
  /// How far the board was moved from where the files have it.
  moved : Vec2
  /// A point on the top and the bottom that shows the solder mask, and points on the plated walls.
  mask : Array[@values.Vec3]
  plated : Array[@values.Vec3]
  said : Array[String]
}

///|
/// Insert the board of a set of files into a new component of the active one, named `name` or
/// after the set. `outline` and `drills` name other files of the set than its own. `corner` puts
/// the lower left corner of the outline's box at the origin.
pub fn insert_files(
  model : @build.Model,
  active : @components.Active,
  files : @gerber.BoardFiles,
  outline? : String,
  drills? : Array[String],
  thickness? : Double,
  name? : String,
  corner~ : Bool = false,
) -> Board raise Refused {
  let said = files.said.copy()
  let named = (name : String) => {
    guard files.files.iter().find_first(f => f.name == name) is Some(f) else {
      refuse("`\{name}` is not one of the files in \{files.name}")
    }
    f
  }
  let edge = match outline {
    Some(name) => named(name)
    None =>
      match files.with_role(Outline) {
        Some(f) => f
        None =>
          refuse(
            "\{files.name}: no board outline file was found; name it in `outline`",
          )
      }
  }
  let holes = match drills {
    Some(names) => {
      if names.length() > MAX_DRILL_FILES {
        refuse("give at most \{MAX_DRILL_FILES} drill files")
      }
      names.map(named)
    }
    None => {
      let found = files.files.filter(f => f.role == Drill)
      let left = found.length() - MAX_DRILL_FILES
      if left > 0 {
        let shown = found[MAX_DRILL_FILES:]
          .iter()
          .take(3)
          .map(f => f.name)
          .to_array()
          .join(", ")
        let more = if left > 3 { " and \{left - 3} more" } else { "" }
        said.push(
          "\{files.name}: \{found.length()} drill files were found; only the first \{MAX_DRILL_FILES} were read, so the holes of \{shown}\{more} are missing",
        )
      }
      found.iter().take(MAX_DRILL_FILES).to_array()
    }
  }
  let printed = files.files
    .filter(f => {
      f.role
      is (TopCopper
      | BottomCopper
      | TopMask
      | BottomMask
      | TopSilk
      | BottomSilk)
    })
    .map(f => f.name)
  if !printed.is_empty() {
    said.push(
      "the board's copper, solder mask and print are not shown: \{printed.join(", ")}",
    )
  }
  insert_board(
    model,
    active,
    outline=(edge.name, edge.text),
    drills=holes.map(f => (f.name, f.text)),
    thickness=thickness.unwrap_or(files.thickness.unwrap_or(THICKNESS)),
    name=name
      .map(n => n.trim().to_owned())
      .filter(n => n != "")
      .unwrap_or(files.name),
    corner~,
    said~,
  )
}

///|
/// Insert a board from the text of its outline layer and drill files, each with the file's name.
pub fn insert_board(
  model : @build.Model,
  active : @components.Active,
  outline~ : (String, String),
  drills~ : Array[(String, String)] = [],
  thickness~ : Double = THICKNESS,
  name? : String,
  corner~ : Bool = false,
  said~ : Array[String] = [],
) -> Board raise Refused {
  if !(thickness.is_finite() && thickness > 0.0 && thickness <= MAX_THICKNESS) {
    refuse(
      "`thickness` must be more than 0 and at most \{mm(MAX_THICKNESS)} mm",
    )
  }
  if name is Some(name) && name.char_length() > MAX_NAME {
    refuse("`name` must be a name of at most \{MAX_NAME} characters")
  }
  if drills.length() > MAX_DRILL_FILES {
    refuse("give at most \{MAX_DRILL_FILES} drill files")
  }
  if model.marker() < model.features().length() {
    refuse("move the timeline marker to the end before inserting a board")
  }
  let said = said.copy()
  let read = @gerber.read_outline(outline.1) catch {
    Refused(why) => refuse("\{outline.0}: \{why}")
  }
  if read.geometry.length() > MAX_CURVES {
    refuse(
      "\{outline.0}: the board outline has more than \{MAX_CURVES} lines and arcs",
    )
  }
  said.append(read.said.map(s => "\{outline.0}: \{s}"))
  let box = @sketchfile.bounds_of(read.geometry)
  let all = @gerber.Drills::new()
  for file in drills {
    let d = @gerber.read_drills(file.1) catch {
      Refused(why) => refuse("\{file.0}: \{why}")
    }
    let fit = if d.guessed_decimals is Some(decimals) && box is Some(box) {
      fitted(d, decimals, box, file.0, said)
    } else {
      d
    }
    all.hits.append(fit.hits)
    all.slots.append(fit.slots)
    all.arcs.append(fit.arcs)
    said.append(d.said.map(s => "\{file.0}: \{s}"))
  }
  let edge = Outline::new(trace_steps(read.geometry, said), said) catch {
    Refused(why) => refuse("\{outline.0}: \{why}")
  }
  let moved = if corner {
    guard @sketchfile.bounds_of(edge.edges.map(e => e.geom())) is Some((low, _)) else {
      refuse("the board outline has no size")
    }
    vec2(0.0, 0.0) - low
  } else {
    vec2(0.0, 0.0)
  }
  let holes = all.hits.length() + all.slots.length() + all.arcs.length()
  if holes > @sketch.DEFAULT_POINTS / 4 ||
    edge.edges.length() + holes * 4 > @sketch.DEFAULT_POINTS {
    refuse(words(@sketch.TooLarge))
  }
  let holes = Holes::pick(edge, all, said)
  let title = match name {
    Some(name) if name.trim() != "" => name.trim().to_owned()
    _ => stem(outline.0)
  }
  @timeline.changing(model, () => {
    let (component, _) = @components.create(model, active, name=title)
    let (sketch, feature) = build(
      model, component, edge, holes, moved, thickness,
    )
    let via_sketch = if holes.vias.is_empty() {
      None
    } else {
      let id = add_sketch(
        model,
        component,
        "Vias",
        {
          "type": "offset",
          "base": { "type": "origin", "name": "XY" },
          "distance": Json::string("\{thickness} mm"),
        },
        sketch => add(sketch, holes.vias, moved, 1.0e-6) |> ignore,
      )
      Some(id)
    }
    let properties : Map[String, Json] = {
      "pcb.outline": Json::string(outline.0),
      "pcb.thickness": Json::string(mm(thickness)),
    }
    if !drills.is_empty() {
      properties["pcb.drills"] = Json::string(drills.map(d => d.0).join(", "))
    }
    @components.set_properties(model, active, component, {
      "properties": Json::object(properties),
    })
    |> ignore
    model.update()
    model.set_marker(model.features().length())
    for id in [sketch, feature] {
      guard model.features().iter().find_first(f => f.id == id) is Some(f) else {
        continue
      }
      match f.outcome {
        Failed(why) => refuse(why)
        NotCovered(what) => refuse("\{what} can't be done here yet")
        _ => if !f.notes.is_empty() { said.push(f.notes.join("; ")) }
      }
    }
    let bodies = model
      .own_bodies()
      .filter(b => b.feature == feature)
      .map(b => b.name)
    model.design.keep_body_names(Map([(feature, bodies)]))
    {
      component,
      sketch,
      feature,
      bodies,
      holes: holes.hits,
      slots: holes.slots,
      vias: holes.vias.length(),
      via_sketch,
      skipped: holes.skipped,
      thickness,
      moved,
      mask: match material_point(edge, holes) {
        Some(p) => {
          let p = p + moved
          [p.with_z(thickness), p.with_z(0.0)]
        }
        None => []
      },
      plated: holes.plated.map(p => (p + moved).with_z(thickness / 2.0)),
      said,
    }
  })
}

///|
/// A file's name without its folder and ending.
fn stem(file : String) -> String {
  let mut start = 0
  for i in 0..<file.length() {
    if file[i] is ('/' | '\\') {
      start = i + 1
    }
  }
  let base = file[start:]
  let base = match base.rev_find(".") {
    Some(at) if at > 0 => base[:at]
    _ => base
  }
  let text = base.trim().iter().take(MAX_NAME).collect() |> String::from_array
  if text == "" {
    "Board"
  } else {
    text
  }
}

///|
/// Add curves to a sketch, `moved` from where the files have them.
fn add(
  sketch : @sketch.Sketch,
  geoms : Array[Geom],
  moved : Vec2,
  join : Double,
) -> Array[String] raise Refused {
  let (curves, _) = @sketchfile.add_geometry(
    sketch,
    geoms,
    p => p + moved,
    1.0,
    join,
  ) catch {
    e => refuse(words(e))
  }
  curves.map(i => sketch.curves[i].id)
}

///|
/// A sketch in the component with what `draw` adds.
fn add_sketch(
  model : @build.Model,
  component : UInt64,
  name : String,
  plane : Json,
  draw : (@sketch.Sketch) -> Unit raise Refused,
) -> UInt64 raise Refused {
  let sketch = @sketch.Sketch::new()
  draw(sketch)
  let made = () => {
    let id = model.design.add_sketch(plane, among={
      "component": Json::number(component.to_double()),
    })
    model.design.rename_feature(id, name)
    if model.design.sketches.search_by(s => s.id == id) is Some(index) {
      model.design.write_sketch(index, sketch, Map([])) |> ignore
    }
    id
  }
  made() catch {
    e => refuse(words(e))
  }
}

///|
/// The sketch `Outline` and the extrude of the board.
fn build(
  model : @build.Model,
  component : UInt64,
  outline : Outline,
  holes : Holes,
  moved : Vec2,
  thickness : Double,
) -> (UInt64, UInt64) raise Refused {
  let loops = []
  let sketch = add_sketch(
    model,
    component,
    "Outline",
    { "type": "origin", "name": "XY" },
    sketch => {
      // Each loop on its own, so that its curves are known.
      for one in outline.loops() {
        let curves = add(
          sketch,
          one.0.map(e => outline.edges[e].geom()),
          moved,
          JOIN,
        )
        if one.1 % 2 == 0 {
          loops.push(Json::array(curves.map(id => Json::string(id))))
        }
      }
      add(sketch, holes.geometry, moved, JOIN) |> ignore
    },
  )
  if loops.is_empty() {
    refuse("the board outline has no closed loop with board in it")
  }
  let feature = model.design.add_feature({
    kind: "extrude",
    title: "Extrude",
    fields: {
      "component": Json::number(component.to_double()),
      "sketch": Json::number(sketch.to_double()),
      "profiles": { "type": "curves", "loops": Json::array(loops) },
      "extent": {
        "distance": Json::string("\{thickness} mm"),
        "convention": "total_distance",
        "direction": "positive",
      },
      "operation": "new_body",
      "body_names": [Json::string("Board")],
      "requested_body_names": [Json::string("Board")],
    },
    inputs: 1,
    bodies: 0,
  }) catch {
    e => refuse(words(e))
  }
  (sketch, feature)
}

///|
/// A point of the board away from its edges and holes, where its top and bottom can be picked.
fn material_point(outline : Outline, holes : Holes) -> Vec2? {
  let clearance = 0.2
  guard @sketchfile.bounds_of(outline.edges.map(e => e.geom()))
    is Some((low, high)) else {
    return None
  }
  let cuts = holes.geometry.filter_map(g => {
    match g {
      Line(a, b) => Some(Edge::Line(a, b))
      Arc(c~, a~, b~) => Some(round_edge(c, a, b))
      Circle(c, r) => Some(Edge::Circle(c, r))
      _ => None
    }
  })
  let steps = 24
  for i in 1..<steps {
    for j in 1..<steps {
      let u = i.to_double() / steps.to_double()
      let v = j.to_double() / steps.to_double()
      let p = vec2(low.x + (high.x - low.x) * u, low.y + (high.y - low.y) * v)
      let mut crossed = 0
      let mut clear = outline.fits_hole(p, clearance)
      for e in cuts {
        if !clear {
          break
        }
        crossed += e.crossings(p)
        clear = e.from_point(p) > clearance
      }
      if clear && crossed % 2 == 0 {
        return Some(p)
      }
    }
  }
  None
}
