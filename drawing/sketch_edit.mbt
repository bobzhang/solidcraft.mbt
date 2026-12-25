// Ported from crates/engine/src/cmd/drawing_sketch.rs and drawing_fill.rs, and from
// crates/doc/src/drawing/fill.rs: sketches on sheets and views, their fills and patterns, made and
// changed.

///|
/// The most fills and the most patterns of a drawing.
const MAX_SKETCH_FILLS : Int32 = 1000

///|
/// The most pieces of outline of all of a drawing's fills together.
const MAX_FILL_PIECES : Int32 = 8192

///|
/// A sketch of the drawing. On a sheet it is in millimetres of paper from the lower left corner;
/// on a view in millimetres of the model, from the middle of the view's plane.
pub struct DrawnSketch {
  id : UInt64
  name : String
  sheet : UInt64
  view : UInt64?
  /// As it is stored, not solved.
  sketch : @sketch.Sketch
  /// One of the sheet's format isn't edited: another template changes it.
  format : Bool
}

///|
/// An outline a fill can take: the ids of its curves and of its holes' curves, and its region.
pub struct FillOutline {
  outer : Array[String]
  holes : Array[Array[String]]
  region : @values.Region2
}

///|
/// How a fill is painted: all over, or with a pattern of the drawing and a pen of this width.
#derive(Eq, @debug.Debug)
pub(all) enum FillLook {
  Solid
  Pattern(UInt64, pen~ : Double)
}

///|
/// A fill of the drawing.
pub struct DrawnFill {
  id : UInt64
  sketch : UInt64
  outer : Array[String]
  holes : Array[Array[String]]
  look : FillLook
}

///|
/// The two patterns SolidCraft offers without a file: lines at 45 degrees 1 mm apart, and these
/// crossed.
pub(all) enum BuiltInPattern {
  Lines45
  CrossHatch
}

///|
/// The unit of the lengths in a pattern file, which doesn't say it.
pub(all) enum PatternUnits {
  Millimetres
  Inches
}

///|
/// The drawing's sketches, by id.
pub fn Drawing::sketches(
  self : Drawing,
) -> Array[DrawnSketch] raise DrawingError {
  let out = self
    .stored("sketches")
    .map(json => {
      let one = self.read_sketch(json)
      guard json is Object(fields) else { damaged("a sheet sketch") }
      {
        id: one.id,
        name: match fields.get("name") {
          Some(String(name)) => name
          _ => ""
        },
        sheet: one.sheet,
        view: one.view,
        sketch: one.drawn,
        format: fields.get("format") is Some(True),
      }
    })
  out.sort_by((a, b) => a.id.compare(b.id))
  out
}

///|
/// The drawing with a sketch on sheet or view `owner`, and its id. The sketch's first point is its
/// fixed origin, as `Sketch::new` makes it.
pub fn Drawing::add_sketch(
  self : Drawing,
  owner : UInt64,
  sketch : @sketch.Sketch,
  ids : IdSource,
  name~ : String = "Sheet sketch",
) -> (Drawing, UInt64) raise DrawingError {
  let kind = if self.sheets.iter().any(s => s.id == owner) {
    "sheet"
  } else if self.view(owner) is Some(_) {
    "view"
  } else {
    raise Invalid("the open drawing has no such sheet or view")
  }
  let id = self.new_id(ids)
  let record : Json = {
    "id": id_json(id),
    "owner": Json::object(Map([(kind, id_json(owner))])),
    "name": Json::string(name),
    "sketch": sketch.to_json(),
  }
  let next = self.with_fields([
    ("sketches", sorted_records([..self.stored("sketches"), record])),
  ])
  ignore(next.sheet_sketches())
  (next, id)
}

///|
/// The drawing with sketch `id` as `sketch`. A fill whose outline it no longer has stays as it last
/// was, and is told as missing.
pub fn Drawing::set_sketch(
  self : Drawing,
  id : UInt64,
  sketch : @sketch.Sketch,
) -> Drawing raise DrawingError {
  let items = self.stored("sketches")
  let (i, fields) = self.own_sketch(items, id)
  let fields = fields.copy()
  fields["sketch"] = sketch.to_json()
  items[i] = Json::object(fields)
  let next = self.with_fields([("sketches", Json::array(items))])
  ignore(next.sheet_sketches())
  next.refreshed_fills(id)
}

///|
/// The drawing without sketch `id` and its fills.
pub fn Drawing::remove_sketch(
  self : Drawing,
  id : UInt64,
) -> Drawing raise DrawingError {
  let items = self.stored("sketches")
  let (i, _) = self.own_sketch(items, id)
  ignore(items.remove(i))
  let fills = self.sheet_fills().filter(f => f.sketch == id).map(f => f.id)
  self.with_fields([
    ("sketches", Json::array(items)),
    (
      "fills",
      Json::array(
        self
        .stored("fills")
        .filter(f => !(stored_id(f) is Some(id) && fills.contains(id))),
      ),
    ),
  ])
}

///|
fn Drawing::own_sketch(
  self : Drawing,
  items : Array[Json],
  id : UInt64,
) -> (Int32, Map[String, Json]) raise DrawingError {
  ignore(self.id)
  guard items.search_by(item => stored_id(item) == Some(id)) is Some(i) &&
    items[i] is Object(fields) else {
    raise Invalid("the open drawing has no such sketch")
  }
  if fields.get("format") is Some(True) {
    raise Invalid(
      "this sketch is part of its sheet's format, so it can't be edited: apply another template to change it",
    )
  }
  (i, fields)
}

///|
/// The sketch solved, for its outlines. `values` are the design's parameters, asked for only where
/// one of its expressions names one.
fn Drawing::solved_sketch(
  self : Drawing,
  id : UInt64,
  values : () -> Map[String, @expr.Value] raise DrawingError,
) -> (SheetSketch, @sketch.Sketch) raise DrawingError {
  guard self.sheet_sketches().iter().find_first(s => s.id == id) is Some(one) else {
    raise Invalid("the open drawing has no such sketch")
  }
  (one, one.solved(self.sources.length(), values))
}

///|
fn values_of(
  model : @build.Model?,
) -> () -> Map[String, @expr.Value] raise DrawingError {
  () => {
    guard model is Some(model) else {
      raise Invalid(
        "sheet sketch parameters need the drawing's declared design source",
      )
    }
    HoleInputs::of(model.design, Map([])).values
  }
}

///|
/// The outlines of sketch `id` that a fill can take, and how many others it has whose curves are
/// only partly on them. `model` is the design, for a sketch that names its parameters.
pub fn Drawing::fill_outlines(
  self : Drawing,
  id : UInt64,
  model? : @build.Model,
) -> (Array[FillOutline], Int32) raise DrawingError {
  let (one, solved) = self.solved_sketch(id, values_of(model))
  if one.view is Some(_) {
    raise Invalid("not supported yet: a fill on a view sketch")
  }
  fill_outlines_in(solved)
}

///|
fn fill_outlines_in(
  solved : @sketch.Sketch,
) -> (Array[FillOutline], Int32) raise DrawingError {
  check_exact_curves(solved)
  let search = @regions.find_profiles_checked(solved)
  if search.incomplete {
    raise Invalid(
      "sheet fill: profile search is incomplete; no boundary can be certified",
    )
  }
  let out = []
  let mut others = 0
  let mut pieces = 0
  for p in search.profiles {
    for l in p.region.loops() {
      pieces += l.segs.length()
      check_path(l.segs, true) catch {
        e => raise Invalid("sheet fill: \{e.message()}")
      }
    }
    if pieces > MAX_FILL_PIECES {
      raise Invalid(
        "sheet fill: profile search exceeds \{MAX_FILL_PIECES} boundary pieces",
      )
    }
    match p.whole_curve_boundaries() {
      Some((outer, holes)) => out.push({ outer, holes, region: p.region, })
      None => others += 1
    }
  }
  (out, others)
}

///|
/// Refuses a sketch with a curve whose pieces on paper aren't exactly it.
fn check_exact_curves(solved : @sketch.Sketch) -> Unit raise DrawingError {
  for i, c in solved.curves {
    if c.construction || c.centerline || c.infinite {
      continue
    }
    let bad = (why : String) => Invalid("sheet fill: curve \{c.id}: \{why}")
    match c.kind {
      Conic(rho~, ..) if 1.0 - rho < 1.0e-9 =>
        raise bad("conic rho is too close to one for exact paper conversion")
      Arc(c=centre, a~, b~) => {
        let (o, from, to) = (
          solved.points[centre].pos,
          solved.points[a].pos,
          solved.points[b].pos,
        )
        if from != to {
          let (u, v) = (from - o, to - o)
          let sweep = rem_euclid(
            @det.atan2(u.x * v.y - u.y * v.x, u.dot(v)),
            TAU,
          )
          if sweep <= 1.0e-12 {
            raise bad(
              "noncoincident arc sweep at or below 1e-12 radians cannot be converted exactly",
            )
          }
        }
        guard solved.exact_pieces(i).last() is Some(last) &&
          last.end().dist(to) <= 1.0e-9 else {
          raise bad(
            "analytic arc does not retain its authored end within the paper endpoint tolerance",
          )
        }
      }
      _ => ()
    }
  }
}

///|
/// The drawing's fills, by id.
pub fn Drawing::fills(self : Drawing) -> Array[DrawnFill] raise DrawingError {
  self
  .sheet_fills()
  .map(f => {
    id: f.id,
    sketch: f.sketch,
    outer: f.outer,
    holes: f.holes,
    look: match f.paint {
      Solid => Solid
      Hatch(pattern, pen) => Pattern(pattern, pen~)
    },
  })
}

///|
/// The drawing with a fill of one outline of sketch `sketch`, as `fill_outlines` gives it, and its
/// id.
pub fn Drawing::add_fill(
  self : Drawing,
  sketch : UInt64,
  outline : FillOutline,
  look : FillLook,
  ids : IdSource,
  model? : @build.Model,
) -> (Drawing, UInt64) raise DrawingError {
  let id = self.new_id(ids)
  let region = self.outline_now(sketch, outline, model)
  let fills = self.stored("fills")
  require(
    fills.length() < MAX_SKETCH_FILLS,
    "sheet fill: more than \{MAX_SKETCH_FILLS} fills",
  )
  fills.push({
    "id": id_json(id),
    "sketch": id_json(sketch),
    "boundary": outline.to_json(),
    "paint": look.to_json(),
    "last_region": region_json(region),
  })
  let next = self.with_fields([("fills", sorted_records(fills))])
  next.admit_fill(id, region)
  (next, id)
}

///|
/// The drawing with another outline or look of fill `id`. What isn't given stays.
pub fn Drawing::set_fill(
  self : Drawing,
  id : UInt64,
  outline? : FillOutline,
  look? : FillLook,
  model? : @build.Model,
) -> Drawing raise DrawingError {
  let fills = self.stored("fills")
  guard fills.search_by(f => stored_id(f) == Some(id)) is Some(i) &&
    fills[i] is Object(fields) else {
    raise Invalid("the open drawing has no such fill")
  }
  let one = read_fill(fills[i])
  let fields = fields.copy()
  let mut region = one.last
  if outline is Some(outline) {
    region = self.outline_now(one.sketch, outline, model)
    fields["boundary"] = outline.to_json()
    fields["last_region"] = region_json(region)
  }
  if look is Some(look) {
    fields["paint"] = look.to_json()
  }
  fills[i] = Json::object(fields)
  let next = self.with_fields([("fills", Json::array(fills))])
  next.admit_fill(id, region)
  next
}

///|
/// The drawing without fill `id`.
pub fn Drawing::remove_fill(
  self : Drawing,
  id : UInt64,
) -> Drawing raise DrawingError {
  let fills = self.stored("fills")
  guard fills.search_by(f => stored_id(f) == Some(id)) is Some(i) else {
    raise Invalid("the open drawing has no such fill")
  }
  ignore(fills.remove(i))
  self.with_fields([("fills", Json::array(fills))])
}

///|
/// The region of an outline in the sketch as it is.
fn Drawing::outline_now(
  self : Drawing,
  sketch : UInt64,
  outline : FillOutline,
  model : @build.Model?,
) -> @values.Region2 raise DrawingError {
  let (found, _) = self.fill_outlines(sketch, model?)
  match
    found.filter(o => o.outer == outline.outer && o.holes == outline.holes) {
    [one] => one.region
    [] => raise Invalid("sheet fill: complete boundary is absent")
    _ =>
      raise Invalid(
        "sheet fill: ambiguous complete source profile in sheet sketch",
      )
  }
}

///|
/// Refuses a fill that can't be painted, or one too many pieces of outline.
fn Drawing::admit_fill(
  self : Drawing,
  id : UInt64,
  region : @values.Region2,
) -> Unit raise DrawingError {
  let fills = self.sheet_fills()
  let mut pieces = 0
  for f in fills {
    for l in f.last.loops() {
      pieces += l.segs.length()
    }
  }
  require(
    pieces <= MAX_FILL_PIECES,
    "sheet fill: retained regions exceed \{MAX_FILL_PIECES} boundary pieces",
  )
  guard fills.iter().find_first(f => f.id == id) is Some(one) else {
    raise Invalid("the open drawing has no such fill")
  }
  // SolidCraft fills only these with a pattern, and writes no sheet that has another.
  require(
    one.paint is Solid ||
    region.loops().all(l => l.segs.all(s => s is (Line(..) | Arc(..)))),
    "sheet fill: hatch pattern: not supported yet: free-form hatch boundary",
  )
  ignore(one.items(region, self.fill_patterns()))
}

///|
/// The drawing with the fills of sketch `id` keeping their outlines as they are now. One whose
/// outline isn't found keeps what it had.
fn Drawing::refreshed_fills(
  self : Drawing,
  id : UInt64,
) -> Drawing raise DrawingError {
  let fills = self.stored("fills")
  if !self.sheet_fills().iter().any(f => f.sketch == id) {
    return self
  }
  // A sketch that names parameters keeps them until it is drawn.
  let (found, _) = self.fill_outlines(id) catch { _ => return self }
  for i, json in fills {
    let one = read_fill(json)
    if one.sketch == id &&
      json is Object(fields) &&
      found.filter(o => o.outer == one.outer && o.holes == one.holes) is [now] {
      let fields = fields.copy()
      fields["last_region"] = region_json(now.region)
      fills[i] = Json::object(fields)
    }
  }
  self.with_fields([("fills", Json::array(fills))])
}

///|
fn FillOutline::to_json(self : FillOutline) -> Json {
  let names = (ids : Array[String]) => {
    Json::array(ids.map(id => Json::string(id)))
  }
  { "outer": names(self.outer), "holes": Json::array(self.holes.map(names)) }
}

///|
fn FillLook::to_json(self : FillLook) -> Json {
  match self {
    Solid => { "kind": "solid" }
    Pattern(id, pen~) =>
      { "kind": "hatch", "pattern": id_json(id), "pen_width_mm": number(pen) }
  }
}

///|
fn region_json(region : @values.Region2) -> Json {
  let ring = (l : @values.Loop2) => {
    ({ "segs": Json::array(l.segs.map(piece_json)) } : Json)
  }
  { "outer": ring(region.outer), "holes": Json::array(region.holes.map(ring)) }
}

///|
/// A piece of an outline as `stored_piece` reads it.
fn piece_json(seg : Seg2) -> Json {
  let at = (p : Vec2) => ([number(p.x), number(p.y)] : Json)
  match seg {
    Line(a~, b~) => { "type": "line", "a": at(a), "b": at(b) }
    Arc(center~, radius~, start~, sweep~) =>
      {
        "type": "arc",
        "center": at(center),
        "radius": number(radius),
        "start": number(start),
        "sweep": number(sweep),
      }
    Cubic(p0~, p1~, p2~, p3~) =>
      {
        "type": "cubic",
        "p0": at(p0),
        "p1": at(p1),
        "p2": at(p2),
        "p3": at(p3),
      }
    Conic(a~, apex~, b~, w~) =>
      {
        "type": "conic",
        "a": at(a),
        "apex": at(apex),
        "b": at(b),
        "w": number(w),
      }
    Bezier(points) => {
      // Ten points are kept whatever the degree, the rest zero.
      let all = Array::makei(10, i => points.get(i).unwrap_or(vec2(0.0, 0.0)))
      {
        "type": "bezier",
        "n": number((points.length() - 1).to_double()),
        "p": Json::array(all.map(at)),
      }
    }
  }
}

///|
/// The drawing's patterns: id, name and description.
pub fn Drawing::patterns(
  self : Drawing,
) -> Array[(UInt64, String, String)] raise DrawingError {
  ignore(self.fill_patterns())
  let out = []
  for json in self.stored("patterns") {
    if json is Object({ "pattern": Object(pattern), .. }) &&
      stored_id(json) is Some(id) {
      let text = (key : String) => {
        match pattern.get(key) {
          Some(String(text)) => text
          _ => ""
        }
      }
      out.push((id, text("name"), text("description")))
    }
  }
  out
}

///|
/// The drawing with one of the patterns that need no file, and its id.
pub fn Drawing::add_pattern(
  self : Drawing,
  pattern : BuiltInPattern,
  ids : IdSource,
) -> (Drawing, UInt64) raise DrawingError {
  let line = (angle : Double) => {
    angle,
    origin: vec2(0.0, 0.0),
    delta_x: 0.0,
    delta_y: 1.0,
    dashes: [],
  }
  let made = match pattern {
    Lines45 =>
      {
        name: "LINES_45",
        description: "Parallel lines at 45 degrees, 1 mm apart",
        families: [line(PI / 4.0)],
      }
    CrossHatch =>
      {
        name: "CROSS_HATCH",
        description: "Crossed lines at 45 and 135 degrees, 1 mm apart",
        families: [line(PI / 4.0), line(3.0 * (PI / 4.0))],
      }
  }
  let (next, added) = self.with_patterns([made], ids)
  (next, added[0])
}

///|
/// The drawing with all the patterns of a PAT file, and their ids. A file that isn't right as a
/// whole is refused.
pub fn Drawing::import_patterns(
  self : Drawing,
  text : String,
  units : PatternUnits,
  ids : IdSource,
  scale~ : Double = 1.0,
) -> (Drawing, Array[UInt64]) raise DrawingError {
  self.with_patterns(read_pat(text, units, scale), ids)
}

///|
fn Drawing::with_patterns(
  self : Drawing,
  patterns : Array[NamedPattern],
  ids : IdSource,
) -> (Drawing, Array[UInt64]) raise DrawingError {
  let items = self.stored("patterns")
  require(
    items.length() + patterns.length() <= MAX_SKETCH_FILLS,
    "sheet fill: more than \{MAX_SKETCH_FILLS} patterns",
  )
  let added = []
  let mut next = self
  for pattern in patterns {
    let id = next.new_id(ids)
    added.push(id)
    items.push({ "id": id_json(id), "pattern": pattern.to_json() })
    next = self.with_fields([("patterns", sorted_records(items.copy()))])
  }
  ignore(next.fill_patterns())
  (next, added)
}

///|
/// The drawing without pattern `id`, which no fill may use.
pub fn Drawing::remove_pattern(
  self : Drawing,
  id : UInt64,
) -> Drawing raise DrawingError {
  if self.sheet_fills().iter().any(f => f.paint is Hatch(p, _) && p == id) {
    raise Invalid("the pattern is still referenced by a fill")
  }
  let items = self.stored("patterns")
  guard items.search_by(p => stored_id(p) == Some(id)) is Some(i) else {
    raise Invalid("the open drawing has no such pattern")
  }
  ignore(items.remove(i))
  self.with_fields([("patterns", Json::array(items))])
}
