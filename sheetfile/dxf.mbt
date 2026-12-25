// Ported from crates/engine/src/cmd/sheet.rs (`FlatDrawing::dxf` and what it needs) and
// crates/io/src/dxf_out/export_compatibility.rs (`write`): a flat pattern as a DXF file, a layer
// for each role.

///|
/// The outlines in the order they are written: a program that follows the file cuts from the
/// inside out.
#derive(Eq)
priv enum Pass {
  Cut
  Etch
  Pocket
  Outline
}

///|
/// A full circle of arcs round one centre: that and its radius.
fn circle_of(l : Loop2) -> (Vec2, Double)? {
  guard l.segs.get(0) is Some(Arc(center~, radius~, sweep~, ..)) else {
    return None
  }
  let mut total = 0.0
  for s in l.segs {
    guard s is Arc(center=c, radius=r, sweep=a, ..) &&
      c.dist(center) < 1.0e-9 &&
      (r - radius).abs() < 1.0e-9 &&
      (a < 0.0) == (sweep < 0.0) else {
      return None
    }
    total += a
  }
  if (total.abs() - TAU).abs() < 1.0e-9 {
    Some((center, radius))
  } else {
    None
  }
}

///|
/// A number as a note has it: at most `digits` decimals, none when they are zeros.
fn compact(v : Double, digits : Int32) -> String {
  let text = @dxf.fixed(v, digits)
  let mut end = text.length()
  while end > 0 && text.get_char(end - 1) is Some('0') {
    end -= 1
  }
  if end > 0 && text.get_char(end - 1) is Some('.') {
    end -= 1
  }
  match text[:end].to_owned() {
    "" | "-0" => "0"
    short => short
  }
}

///|
/// An angle as the rule reads it: how far the sheet turns, or what is left between its sides.
fn read_angle(degrees : Double, display : String) -> Double {
  if display.trim().to_lower() == "included" {
    180.0 - degrees
  } else {
    degrees
  }
}

///|
fn degrees(angle : Double) -> Double {
  angle * (180.0 / PI)
}

///|
/// The note beside a bend's line, `B1 UP 90° R2.5`: half its height from the middle, along the
/// line, to be read from below or from the right.
fn bend_note(
  b : @sheetmetal.BendLine,
  height : Double,
  display : String,
  scale : Double,
  digits : Int32,
) -> @dxf.Shape {
  let along = (b.end - b.start).normalized().unwrap_or(vec2(1.0, 0.0))
  let mut angle = degrees(along.angle())
  if angle > 90.0 + 1.0e-9 {
    angle -= 180.0
  } else if angle <= -90.0 + 1.0e-9 {
    angle += 180.0
  }
  let (sin, cos) = @det.sin_cos(angle * (PI / 180.0))
  let beside = vec2(cos, sin).perp()
  let way = if b.up { "UP" } else { "DOWN" }
  let turned = compact(read_angle(degrees(b.angle), display), 3)
  Text(
    at=(b.start + b.end).scale(0.5) + beside.scale(height * 0.5),
    height~,
    angle~,
    text="B\{b.number} \{way} \{turned}° R\{compact(b.radius * scale, digits)}",
  )
}

///|
/// The layer of what is machined from `z0` to `z1`.
fn pocket_layer(
  p : @build.FlatPocket,
  thickness : Double,
  inches : Bool,
  scale : Double,
) -> String {
  let side = if p.z0 == 0.0 {
    "BOTTOM"
  } else if p.z1 == thickness {
    "TOP"
  } else {
    "INTERNAL"
  }
  let (suffix, z0, z1) = if inches {
    ("IN", p.z0 * scale, p.z1 * scale)
  } else {
    ("MM", p.z0, p.z1)
  }
  "POCKET_\{side}_Z\{@dxf.fixed(z0, 6)}_TO_\{@dxf.fixed(z1, 6)}_\{suffix}"
}

///|
/// A file, and what someone who cuts by it has to know of.
pub struct Written {
  text : String
  warning : String?
}

///|
/// Tells which outlines are letters or their counters (`sheet::Letters`).
fn is_letter(labels : Array[@values.Region2]) -> (Loop2) -> Bool {
  let letters = labels.map(r => {
    (
      @profile.Region2Geom::bounds(r),
      [..r.outer.segs, ..r.holes.iter().flat_map(l => l.segs.iter())],
    )
  })
  l => {
    guard l.segs.get(0) is Some(first) else { return false }
    let p = first.start()
    letters.any(letter => {
      let (box, curves) = letter
      let near = (p : Vec2) => curves.any(c => c.distance_to(p) <= 1.0e-4)
      p.x >= box.min.x - 0.01 &&
      p.x <= box.max.x + 0.01 &&
      p.y >= box.min.y - 0.01 &&
      p.y <= box.max.y + 0.01 &&
      l.segs.all(g => near(g.start()) && near(g.mid()) && near(g.end()))
    })
  }
}

///|
/// How many bends a flat pattern has: stretches of one count once.
pub fn bend_count(flat : @build.FlatDrawing) -> Int32 {
  Set::from_iter(flat.sheet.bends.iter().map(b => b.number)).length()
}

///|
/// The flat pattern of the body `name` as a DXF file. OUTLINE is what the blank is cut round, CUT
/// what is cut out inside it, BEND_UP and BEND_DOWN the bends' lines, BEND_NOTES their notes,
/// PERFORATION the holes of perforations, FORM_UP and FORM_DOWN beads, ROLL the lines of rolls, and
/// every depth of pocket has a layer.
pub fn export_dxf(
  name : String,
  flat : @build.FlatDrawing,
  o : Options,
) -> Written raise Refused {
  let unit : @dxf.LengthUnit = if o.inches { Inch } else { Millimetre }
  let scale = unit.per_mm()
  let digits = if o.inches { 4 } else { 3 }
  let sheet = flat.sheet
  let entities : Array[@dxf.Entity] = []
  let names = Set([])
  let layer = (role : String) => {
    if o.one_layer {
      "0"
    } else {
      names.insert(role)
      role
    }
  }
  let put = (layer : String, shape : @dxf.Shape) => {
    entities.push({ layer, shape: shape.scaled(scale), weight: None, })
  }
  if !o.one_layer {
    for role in ["BEND_DOWN", "BEND_UP", "CUT", "OUTLINE"] {
      names.insert(role)
    }
  }
  let is_letter = is_letter(flat.labels)
  // Letters are markings: with none asked for they are left out.
  let letter : (Pass, String)? = if !o.markings {
    None
  } else if o.etch {
    Some((Etch, "ETCH"))
  } else {
    Some((Cut, "TEXT"))
  }
  let loops : Array[(Pass, Loop2, String)] = []
  let inside = (l : Loop2) => {
    if !is_letter(l) {
      loops.push((Cut, l, "CUT"))
    } else if letter is Some((pass, role)) {
      loops.push((pass, l, role))
    }
  }
  for j, r in sheet.regions {
    // A piece in another's hole is left loose by the cut round it.
    let loose = r.outer.segs.get(0) is Some(first) &&
      ({
        let p = first.mid()
        sheet.regions
        .mapi((i, other) => i != j && other.outer.contains(p))
        .any(inside => inside)
      })
    if loose {
      inside(r.outer)
    } else {
      loops.push((Outline, r.outer, "OUTLINE"))
    }
    for hole in r.holes {
      inside(hole)
    }
  }
  for p in flat.pockets {
    let role = pocket_layer(p, sheet.thickness, o.inches, scale)
    for l in [p.region.outer, ..p.region.holes] {
      if !is_letter(l) {
        loops.push((Pocket, l, role))
      } else if o.markings {
        loops.push((Etch, l, "ETCH"))
      }
    }
  }
  let style : @dxf.Style = if o.arcs {
    Arcs(tolerance=1.0e-3, certify=true)
  } else {
    Exact
  }
  let mut contour = 0
  for pass in [Pass::Cut, Etch, Pocket, Outline] {
    for l in loops {
      if l.0 != pass {
        continue
      }
      contour += 1
      let shapes = match circle_of(l.1) {
        Some((c, r)) => [@dxf.Shape::Circle(c~, r~)]
        None =>
          @dxf.path_shapes(l.1.segs, closed=true, style) catch {
            Invalid(why) =>
              raise Refused(
                "flat-pattern body \"\{name}\", layer \"\{l.2}\", contour \{contour}: \{why}",
              )
          }
      }
      if !shapes.is_empty() {
        let on = layer(l.2)
        for shape in shapes {
          put(on, shape)
        }
      }
    }
  }
  // Out along a cut without a width and back, as an outline would run.
  for s in sheet.slits {
    let on = layer("OUTLINE")
    put(on, Line(s.0, s.1))
    put(on, Line(s.1, s.0))
  }
  let notes = if o.markings { o.bend_notes } else { None }
  for b in sheet.bends {
    if o.bend_lines {
      put(
        layer(if b.up { "BEND_UP" } else { "BEND_DOWN" }),
        Line(b.start, b.end),
      )
    }
    if notes is Some(height) {
      put(
        layer("BEND_NOTES"),
        bend_note(b, height, flat.angle_display, scale, digits),
      )
    }
  }
  for holes in sheet.holes {
    for c in holes.centres {
      put(layer("PERFORATION"), Circle(c~, r=holes.diameter / 2.0))
    }
  }
  for b in sheet.beads {
    let on = layer(if b.up { "FORM_UP" } else { "FORM_DOWN" })
    put(on, Line(b.start, b.end))
    for i, corner in b.footprint {
      put(on, Line(corner, b.footprint[(i + 1) % b.footprint.length()]))
    }
    if o.bend_notes is Some(height) {
      let (at, angle) = b.note(height)
      let way = if b.up { "UP" } else { "DOWN" }
      let depth = compact(b.shape.depth * scale, digits)
      let width = compact(b.shape.width * scale, digits)
      put(
        layer("BEND_NOTES"),
        Text(
          at~,
          height~,
          angle=degrees(angle),
          text="BEAD \{way} D\{depth} W\{width}",
        ),
      )
    }
  }
  if o.bend_lines {
    for line in sheet.rolls {
      put(layer("ROLL"), Line(line.0, line.1))
    }
  }
  let layers = names
    .to_array()
    .map(name => {
      let (color, linetype) = match role_of(name) {
        Some((role, _)) => (role.color, role.linetype)
        None => (3, @dxf.Linetype::Continuous)
      }
      ({ name, color, linetype, weight: None, } : @dxf.Layer)
    })
  let (layers, entities) = match o.profile {
    None => (layers, entities)
    Some(profile) => styled(profile, layers, entities)
  }
  layers.sort_by((a, b) => a.name.lexical_compare(b.name))
  let text = @dxf.write(layers, entities, unit~) catch {
    Invalid(why) => raise Refused(why)
  }
  {
    text,
    warning: if flat.left_out.is_empty() {
      None
    } else {
      Some("The file does not show \{flat.left_out.join(", ")}.")
    },
  }
}

///|
/// The layers and entities as `profile` has them, without the roles it turns off.
fn styled(
  profile : Profile,
  layers : Array[@dxf.Layer],
  entities : Array[@dxf.Entity],
) -> (Array[@dxf.Layer], Array[@dxf.Entity]) raise Refused {
  let written : Map[String, @dxf.Layer?] = Map([])
  for l in layers {
    written[l.name] = profile.written(l)
  }
  let kept : Array[@dxf.Layer] = []
  let sorted = written.values().filter_map(l => l).to_array()
  sorted.sort_by((a, b) => a.name.lexical_compare(b.name))
  for l in sorted {
    // DXF doesn't tell the case of a layer's name.
    match kept.iter().find_first(k => k.name.to_lower() == l.name.to_lower()) {
      None => kept.push(l)
      Some(k) =>
        if k.color != l.color || k.linetype != l.linetype {
          raise Refused(
            "DXF profile: two roles share a layer but give it different colours or linetypes",
          )
        }
    }
  }
  let drawn = entities.filter_map(e => {
    match written.get(e.layer) {
      Some(Some(l)) => Some({ ..e, layer: l.name, })
      Some(None) => None
      None => Some(e)
    }
  })
  (kept, drawn)
}
