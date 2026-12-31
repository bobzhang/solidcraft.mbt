// Ported from crates/engine/src/drawing_view_flat.rs, and `flat_bend_notes` of
// crates/doc/src/bend_notes.rs: a sheet metal body's flat pattern as a view on a sheet. Its outlines
// are visible lines through points within 0.001 mm of them, its cut-outs visible lines along their
// exact shapes. A bend line bent up is a chain line with one dot, one bent down with two.

///|
/// The body a flat pattern view draws, and how it lies: turned 0, 90, 180 or 270 degrees.
#derive(Eq, @debug.Debug)
pub struct FlatOf {
  body : String
  turn : Int32
}

///|
/// The plane a flat lying on x and y is seen through when turned so.
fn FlatOf::basis(self : FlatOf) -> Plane {
  let (x, y) = match self.turn {
    90 => (vec3(0.0, -1.0, 0.0), vec3(1.0, 0.0, 0.0))
    180 => (vec3(-1.0, 0.0, 0.0), vec3(0.0, -1.0, 0.0))
    270 => (vec3(0.0, 1.0, 0.0), vec3(-1.0, 0.0, 0.0))
    _ => (vec3(1.0, 0.0, 0.0), vec3(0.0, 1.0, 0.0))
  }
  { origin: vec3_zero, x, y, }
}

///|
/// A flat on its view's plane: turned, not yet scaled or placed.
priv struct FlatLines {
  /// Each loop: the outlines first, then the cut-outs.
  loops : Array[Array[Seg2]]
  bends : Array[FlatBend]
  /// The box round the outlines.
  box : Aabb2
  /// What the body has and a flat pattern view doesn't show.
  unshown : Array[String]
}

///|
priv struct FlatBend {
  number : Int32
  a : Vec2
  b : Vec2
  up : Bool
}

///|
/// The tolerance of the points along a flat's curves.
const FLAT_TOLERANCE : Double = 1.0e-3

///|
/// The number, there and back through degrees, as the original's flat pattern passes it on.
fn through_degrees(angle : Double) -> Double {
  angle * (180.0 / PI) * (PI / 180.0)
}

///|
fn lines_through(points : Array[Vec2]) -> Array[Seg2] {
  let out = []
  for i in 1..<points.length() {
    out.push(Seg2::Line(a=points[i - 1], b=points[i]))
  }
  out
}

///|
/// The centre and radius of a loop that is one whole circle.
fn whole_circle(l : @values.Loop2) -> (Vec2, Double)? {
  guard l.segs.get(0) is Some(Arc(center~, radius~, sweep~, ..)) else {
    return None
  }
  let mut total = 0.0
  for s in l.segs {
    guard s is Arc(center=c, radius=r, sweep=a, ..) &&
      c.dist(center) < 1.0e-9 &&
      (r - radius).abs() < 1.0e-9 &&
      sign_of(a) == sign_of(sweep) else {
      return None
    }
    total += a
  }
  if (total.abs() - 2.0 * PI).abs() < 1.0e-9 {
    Some((center, radius))
  } else {
    None
  }
}

///|
/// `flat` turned as `of` is, then by its view's `rotation` degrees anticlockwise: `basis` is the
/// plane both give.
fn FlatLines::of(
  flat : @build.FlatDrawing,
  turn : Int32,
  rotation : Double,
  basis : Plane,
) -> FlatLines {
  let angle = (turn.to_double() + rotation) * (PI / 180.0)
  let (x, y) = (vec2(basis.x.x, basis.x.y), vec2(basis.y.x, basis.y.y))
  let on = (p : Vec2) => vec2(p.dot(x), p.dot(y))
  let loops : Array[Array[Seg2]] = []
  let mut box = Aabb2::from_iter(Iter::empty())
  // An outline that touches itself is an outline and cut-outs.
  let regions = []
  for region in flat.sheet.regions {
    let holes = region.holes.copy()
    for part in parted(region.outer, true) {
      if part.1 {
        regions.push((part.0, holes))
      }
    }
    for part in parted(region.outer, true) {
      if !part.1 {
        holes.push(part.0)
      }
    }
  }
  for region in regions {
    let ring = @profile.Loop2Geom::polyline(region.0, FLAT_TOLERANCE)
      .iter()
      .map(on)
      .collect()
    if ring.get(0) is Some(first) && ring[ring.length() - 1] != first {
      ring.push(first)
    }
    let lines = lines_through(ring)
    for seg in lines {
      box = box.union(seg.bounds())
    }
    loops.push(lines)
  }
  for i, region in regions {
    // Two outlines of one region share its cut-outs.
    if i > 0 && physical_equal(region.1, regions[i - 1].1) {
      continue
    }
    for hole in region.1 {
      if whole_circle(hole) is Some((center, radius)) {
        loops.push(
          [0.0, PI].map(start => {
            Seg2::Arc(center=on(center), radius~, start=start + angle, sweep=PI)
          }),
        )
        continue
      }
      let segs : Array[Seg2] = []
      for seg in hole.segs {
        match seg {
          Line(a~, b~) => segs.push(Line(a=on(a), b=on(b)))
          Arc(center~, radius~, start~, sweep~) =>
            segs.push(
              Arc(
                center=on(center),
                radius~,
                start=through_degrees(start) + angle,
                sweep=through_degrees(sweep),
              ),
            )
          _ =>
            segs.append(
              lines_through(
                @profile.Seg2Geom::polyline(seg, FLAT_TOLERANCE).map(on),
              ),
            )
        }
      }
      loops.push(segs)
    }
  }
  let unshown = []
  if flat.sheet.holes.iter().any(h => !h.centres.is_empty()) {
    unshown.push("the holes of its perforation")
  }
  if !flat.sheet.beads.is_empty() {
    unshown.push("its beads")
  }
  if !flat.pockets.is_empty() {
    unshown.push("its pockets")
  }
  if !flat.sheet.slits.is_empty() {
    unshown.push("the cuts where a bend's end is torn")
  }
  unshown.append(flat.left_out)
  {
    loops,
    bends: flat.sheet.bends.map(b => {
      number: b.number,
      a: on(b.start),
      b: on(b.end),
      up: b.up,
    }),
    box,
    unshown,
  }
}

///|
/// The flat a flat pattern view draws, worked out once for the same body and turn.
fn Bodies::flat_lines(
  self : Bodies,
  view : ResolvedView,
  of : FlatOf,
) -> FlatLines raise DrawingError {
  let key = "\{of.body}\n\{of.turn} \{view.rotation}"
  if self.flats.get(key) is Some(kept) {
    return kept
  }
  let made = FlatLines::of(
    self.flat_drawing(of.body),
    of.turn,
    view.rotation,
    view.drawn(),
  )
  self.flats[key] = made
  made
}

///|
/// The flat pattern of body `name`, or why it has none.
fn Bodies::flat_drawing(
  self : Bodies,
  name : String,
) -> @build.FlatDrawing raise DrawingError {
  match self.model.flat_drawing(name) {
    Ok(flat) => flat
    Err(why) =>
      if why.has_prefix("unknown body") ||
        why.has_prefix("not supported yet:") ||
        why.contains("is not a sheet metal body") {
        raise Invalid(why)
      } else {
        raise NotYet(why)
      }
  }
}

///|
/// A bend line's pattern in a line group, `length` long: a long dash at its middle, and after it a
/// dot when it bends up, two when it bends down.
fn bend_dashes(up : Bool, group : LineGroup, length : Double) -> Dashes {
  let d = group.narrow()
  let lengths = [24.0 * d, 3.0 * d, 0.5 * d, 3.0 * d]
  if !up {
    lengths.append([0.5 * d, 3.0 * d])
  }
  centred_dashes(lengths, length)
}

///|
/// The lines of a flat pattern view, round its middle.
fn FlatLines::items(
  self : FlatLines,
  frame : ViewFrame,
  group : LineGroup,
) -> Array[Item] {
  let out : Array[Item] = []
  for segs in self.loops {
    let path = segs.filter_map(seg => drawable(frame.seg_to_paper(seg)))
    if !path.is_empty() {
      out.push(Stroke(path~, closed=true, width=group.wide(), pattern=None))
    }
  }
  for bend in self.bends {
    guard drawable(Line(a=frame.map.apply(bend.a), b=frame.map.apply(bend.b)))
      is Some(line) else {
      continue
    }
    out.push(
      Stroke(
        path=[line],
        closed=false,
        width=group.narrow(),
        pattern=Some(bend_dashes(bend.up, group, line.length())),
      ),
    )
  }
  out
}

///|
/// The way text along the line from `a` to `b` runs, to be read from below or from the right.
fn reading_way(a : Vec2, b : Vec2) -> Vec2? {
  guard (b - a).normalized() is Some(along) else { return None }
  if along.x < -EPS || (along.x.abs() <= EPS && along.y < 0.0) {
    Some(-along)
  } else {
    Some(along)
  }
}

///|
/// A number with at most `digits` decimals, none when they are zeros.
fn compact(v : Double, digits : Int32) -> String {
  let text = fixed(v, digits)
  let text = if text.contains(".") {
    text.trim_end(chars="0").trim_end(chars=".").to_owned()
  } else {
    text
  }
  if text == "" || text == "-0" {
    "0"
  } else {
    text
  }
}

///|
/// The faces of body `name` the design's shown bend notes are on.
fn Bodies::noted_faces(
  self : Bodies,
  name : String,
) -> Array[ModelEdge] raise DrawingError {
  let out = []
  let notes = match design_root(self.model.design).get("bend_notes") {
    Some(Array(notes)) => notes
    _ => []
  }
  for note in notes {
    guard note is Object({ "face": face, .. } as note) else {
      damaged("a bend note")
    }
    if note.get("hidden") is Some(True) {
      continue
    }
    let face = read_model_face(face)
    if face.path.is_empty() && face.body == name {
      out.push(face)
    }
  }
  out
}

///|
/// Whether a cylinder's axis is that line, within `tol`.
fn on_axis(
  at : Vec3,
  along : Vec3,
  bend : @sheetmetal.BendAxis,
  tol : Double,
) -> Bool {
  let off = at - bend.at
  along.cross(bend.along).len() <= 1.0e-6 &&
  (off - bend.along.scale(off.dot(bend.along))).len() <= tol
}

///|
/// The text of each bend that one of the design's shown bend notes is on, by the bend's number, its
/// radius in units of `mm` millimetres. Why one can't be told goes to `unsure`.
fn Bodies::bend_texts(
  self : Bodies,
  name : String,
  mm : Double,
  unsure : Array[String],
) -> Array[(Int32, String)] raise DrawingError {
  let faces = self.noted_faces(name)
  if faces.is_empty() {
    return []
  }
  let axes = match self.model.bend_axes(name) {
    Ok(axes) => axes
    Err(why) => raise NotYet("bend notes of a sheet with \{why}")
  }
  let flat = self.flat_drawing(name)
  let out : Array[(Int32, String)] = []
  for face in faces {
    let (_, brep, found) = self.faces_of(face) catch {
      Invalid(_) => {
        // The original shows a note whose face is gone nowhere.
        unsure.push("a bend note (its face isn't there now)")
        continue
      }
      NotYet(why) => {
        unsure.push("a bend note (\{why})")
        continue
      }
    }
    guard found.get(0) is Some(i) &&
      brep.faces[i].surface is Cylinder(frame~, radius~) else {
      unsure.push("a bend note (its face isn't a bend's now)")
      continue
    }
    let along = frame.x_axis.cross(frame.y_axis)
    let tol = 1.0e-4 * fmax(radius, 1.0)
    guard axes.iter().find_first(b => on_axis(frame.origin, along, b, tol))
      is Some({ number, .. }) &&
      flat.sheet.bends.iter().find_first(b => b.number == number) is Some(bend) else {
      unsure.push("a bend note (its bend isn't found in the flat)")
      continue
    }
    if out.iter().any(t => t.0 == number) {
      continue
    }
    let turned = bend.angle * (180.0 / PI)
    let angle = if flat.angle_display.trim().to_lower() == "included" {
      180.0 - turned
    } else {
      turned
    }
    let way = if bend.up { "UP" } else { "DOWN" }
    let digits = if mm == 25.4 { 4 } else { 3 }
    out.push(
      (
        number,
        "B\{number} \{way} \{compact(angle, 3)}° R\{compact(bend.radius * (1.0 / mm), digits)}",
      ),
    )
  }
  out.sort_by((a, b) => a.0 - b.0)
  out
}

///|
/// The bend notes of a flat pattern view, round its middle: each along its bend line, half a
/// capital's height beside its middle.
fn FlatLines::notes(
  self : FlatLines,
  frame : ViewFrame,
  texts : Array[(Int32, String)],
  lettering : Lettering,
) -> Array[Item] raise DrawingError {
  let out = []
  for one in texts {
    let (number, text) = one
    guard self.bends.iter().find_first(b => b.number == number) is Some(bend) else {
      continue
    }
    let (a, b) = (frame.map.apply(bend.a), frame.map.apply(bend.b))
    guard reading_way(a, b) is Some(along) else { continue }
    let set = lettering.text(text, TEXT_MM)
    if set.runs.is_empty() {
      continue
    }
    let centre = (a + b).scale(0.5) +
      along.perp().scale(TEXT_MM * 1.5 - set.half.y)
    out.append(set.placed(TEXT_MM, centre, along))
  }
  out
}

///|
/// Why nothing on a flat pattern view can point at the model.
const NO_MODEL_EDGES : String = "a flat pattern view draws its body's flat, not the model's edges: nothing on it points at the model"

///|
/// How a new flat pattern view lies: turned by quarters, or with a line of the flat as it is now
/// laid level or upright. The line isn't kept.
pub(all) enum FlatLie {
  /// 0, 90, 180 or 270 degrees anticlockwise.
  Turned(Int32)
  /// The longest straight edge of its outlines level.
  LongestEdge
  /// The bend of this number, upright or level.
  Bend(Int32, upright~ : Bool)
}

///|
/// The rotation, in degrees, that lays the line from `a` to `b` level or upright: of the two ways
/// the one nearer to how it lies in a view turned by `quarter` and by `rotation` besides.
fn turn_to_lay(
  a : Vec2,
  b : Vec2,
  upright : Bool,
  quarter : Double,
  rotation : Double,
) -> Double raise DrawingError {
  let delta = b - a
  require(finite(delta.x) && finite(delta.y), "the alignment is not finite")
  require(
    delta.x != 0.0 || delta.y != 0.0,
    "the selected line has no direction",
  )
  let target = if upright { 90.0 } else { 0.0 }
  let angle = @det.atan2(delta.y, delta.x) * (180.0 / PI)
  let turned = rem_euclid(rotation, 360.0)
  let current = rem_euclid(quarter, 360.0) + turned
  let by = rem_euclid(target - angle - current + 90.0, 180.0) - 90.0
  kept_turn(rem_euclid(turned + by, 360.0))
}

///|
fn FlatLie::rotation(
  self : FlatLie,
  flat : @build.FlatDrawing,
  quarter~ : Double = 0.0,
  rotation~ : Double = 0.0,
) -> Double raise DrawingError {
  match self {
    Turned(_) => rotation
    LongestEdge => {
      let mut best = None
      for region in flat.sheet.regions {
        for seg in region.outer.segs {
          guard seg is Line(a~, b~) else { continue }
          let length = (b - a).len()
          if length > 0.0 && !(best is Some((_, _, l)) && length <= l) {
            best = Some((a, b, length))
          }
        }
      }
      guard best is Some((a, b, _)) else {
        raise Invalid("the flat has no straight outer edge")
      }
      turn_to_lay(a, b, false, quarter, rotation)
    }
    Bend(number, upright~) => {
      guard flat.sheet.bends.iter().find_first(b => b.number == number)
        is Some(bend) else {
        raise Invalid("the flat has no current bend numbered \{number}")
      }
      turn_to_lay(bend.start, bend.end, upright, quarter, rotation)
    }
  }
}

///|
/// The names of the design's bodies that have a flat pattern to draw.
pub fn Bodies::sheet_metal(self : Bodies) -> Array[String] {
  self.model
  .own_bodies()
  .iter()
  .filter(b => self.model.flat_drawing(b.name) is Ok(_))
  .map(b => b.name)
  .collect()
}

///|
/// The drawing with a view of the flat pattern of body `body` on a sheet, and the view's id. With
/// no scale it takes the largest preset one it fits at; with no place it goes to the middle of the
/// sheet, or of the room beside the title block where it fits larger.
pub fn Drawing::add_flat(
  self : Drawing,
  sheet : UInt64,
  body : String,
  lie : FlatLie,
  scale : Scale?,
  position : Vec2?,
  bodies : Bodies,
  ids : IdSource,
) -> (Drawing, UInt64) raise DrawingError {
  guard self.sheet(sheet) is Some(on) else {
    raise Invalid("no sheet \{encode_id(sheet)}")
  }
  guard self.own_source() is Some(source) else {
    raise Invalid("the drawing draws no design")
  }
  let flat = bodies.flat_drawing(body)
  let turn = match lie {
    Turned(turn) => turn
    _ => 0
  }
  require(
    turn == 0 || turn == 90 || turn == 180 || turn == 270,
    "a turn is 0, 90, 180 or 270 degrees",
  )
  let rotation = lie.rotation(flat)
  let middle = on.paper.size_mm().scale(0.5)
  let id = self.new_id(ids)
  let kind : Json = {
    "flat": {
      "source": id_json(source),
      "body": body,
      "turn": turn.to_double(),
    },
  }
  let make = (scale : Scale, at : Vec2) => {
    let view = view_json(id, sheet, kind, At(at), { "scale": "\{scale}" })
    if rotation != 0.0 && view is Object(fields) {
      fields["rotation"] = Json::number(rotation)
    }
    self.with_views([view])
  }
  let at = position.unwrap_or(middle)
  if scale is Some(scale) {
    return (make(scale, at), id)
  }
  let resolved = make(Scale::new(1.0, 1.0), at).resolve(id)
  let model = FlatLines::of(flat, turn, rotation, resolved.drawn()).box
  let room = self.room(on)
  let (scale, at) = match position {
    Some(p) => (fit(model, p, room), p)
    None => fit_unplaced(model, middle, room)
  }
  (make(scale, at), id)
}
