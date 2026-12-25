// Ported from crates/io/src/dxf_out.rs (`write_drawing_views`): an AutoCAD 2000 DXF file.

///|
/// The most characters a file has.
const MAX_CHARS : Int32 = 67_108_864

///|
/// The largest length a file holds, in its unit.
pub const MAX_LENGTH : Double = 9_000_000.0

///|
/// The unit of a file's lengths.
#derive(Eq, @debug.Debug)
pub(all) enum LengthUnit {
  Inch
  Foot
  Millimetre
  Centimetre
  Metre
}

///|
/// The number `$INSUNITS` has for it.
pub fn LengthUnit::code(self : LengthUnit) -> Int32 {
  match self {
    Inch => 1
    Foot => 2
    Millimetre => 4
    Centimetre => 5
    Metre => 6
  }
}

///|
/// How many of it a millimetre is.
pub fn LengthUnit::per_mm(self : LengthUnit) -> Double {
  match self {
    Inch => 1.0 / 25.4
    Foot => 1.0 / 304.8
    Millimetre => 1.0
    Centimetre => 0.1
    Metre => 0.001
  }
}

///|
#derive(Eq, @debug.Debug)
pub(all) enum Linetype {
  Continuous
  Dashed
  Hidden
}

///|
/// A layer: its colour by the AutoCAD index, and its line weight in hundredths of a millimetre.
pub(all) struct Layer {
  name : String
  color : Int32
  linetype : Linetype
  weight : Int32?
}

///|
/// A shape on its layer, with the weight of its own line.
pub(all) struct Entity {
  layer : String
  shape : Shape
  weight : Int32?
}

///|
/// `steps` of ten to the minus `places` as a decimal with at least one digit after the point.
fn decimal_text(steps : Int64, places : Int32) -> String {
  let mut per = 1L
  for _ in 0..<places {
    per = per * 10L
  }
  let n = steps.abs()
  let digits = (n % per).to_string().pad_start(places, '0')
  let mut end = digits.length()
  while end > 1 && digits.get_char(end - 1) is Some('0') {
    end -= 1
  }
  let sign = if steps < 0L { "-" } else { "" }
  "\{sign}\{n / per}.\{digits[:end]}"
}

///|
/// Group codes and handles, in file order.
priv struct Out {
  text : StringBuilder
  mut next : Int32
  mut size : Int32
}

///|
fn Out::code(self : Out, c : Int32, v : String) -> Unit raise DxfError {
  self.text.write_string(c.to_string().pad_start(3, ' '))
  self.text.write_char('\n')
  self.text.write_string(v)
  self.text.write_char('\n')
  self.size += v.length() + 5
  if self.size > MAX_CHARS {
    raise Invalid("DXF file output exceeds the drawing-byte limit")
  }
}

///|
fn Out::int(self : Out, c : Int32, v : Int32) -> Unit raise DxfError {
  self.code(c, v.to_string())
}

///|
/// A dimensionless number: up to twelve decimals.
fn Out::num(self : Out, c : Int32, v : Double) -> Unit raise DxfError {
  if !finite(v) {
    raise Invalid("DXF file contains a non-finite output number")
  }
  let text = fixed(v, 12)
  let mut end = text.length()
  while text.get_char(end - 1) is Some('0') &&
        !(text.get_char(end - 2) is Some('.')) {
    end -= 1
  }
  let text = text[:end].to_owned()
  self.code(c, if text == "-0.0" { "0.0" } else { text })
}

///|
/// A length, on the grid of 1e-9.
fn Out::len(self : Out, c : Int32, v : Double) -> Unit raise DxfError {
  if !finite(v) {
    raise Invalid("DXF length must be finite (the value is \{v})")
  }
  if v.abs() > MAX_LENGTH {
    raise Invalid(
      "DXF length magnitude exceeds 9000000 in the file's unit (the value is \{v})",
    )
  }
  self.code(c, decimal_text(grid_steps(v, LENGTH_STEPS), 9))
}

///|
fn Out::point2(
  self : Out,
  c : Int32,
  x : Double,
  y : Double,
) -> Unit raise DxfError {
  self.len(c, x)
  self.len(c + 10, y)
}

///|
fn Out::point(
  self : Out,
  c : Int32,
  x : Double,
  y : Double,
) -> Unit raise DxfError {
  self.point2(c, x, y)
  self.len(c + 20, 0.0)
}

///|
fn Out::handle(self : Out) -> String {
  let h = self.next.to_string(radix=16).to_upper()
  self.next += 1
  h
}

///|
/// The start of a symbol table; its handle.
fn Out::table(
  self : Out,
  name : String,
  entries : Int32,
) -> String raise DxfError {
  let h = self.handle()
  self.code(0, "TABLE")
  self.code(2, name)
  self.code(5, h)
  self.int(330, 0)
  self.code(100, "AcDbSymbolTable")
  self.int(70, entries)
  h
}

///|
fn Out::end_table(self : Out) -> Unit raise DxfError {
  self.code(0, "ENDTAB")
}

///|
fn Out::record(
  self : Out,
  kind : String,
  subclass : String,
  table : String,
) -> Unit raise DxfError {
  let h = self.handle()
  self.code(0, kind)
  self.code(5, h)
  self.code(330, table)
  self.code(100, "AcDbSymbolTableRecord")
  self.code(100, subclass)
}

///|
/// An object's owner, which is also among its reactors.
fn Out::owned(self : Out, owner : String) -> Unit raise DxfError {
  self.code(102, "{ACAD_REACTORS")
  self.code(330, owner)
  self.code(102, "}")
  self.code(330, owner)
}

///|
/// The layout of model or paper space: no plotter, ISO A3 landscape at 1:1.
fn Out::layout(
  self : Out,
  handle : String,
  owner : String,
  record : String,
  paper : Bool,
  extents : (Vec2, Vec2),
) -> Unit raise DxfError {
  self.code(0, "LAYOUT")
  self.code(5, handle)
  self.owned(owner)
  self.code(100, "AcDbPlotSettings")
  self.code(1, "")
  self.code(2, "none_device")
  self.code(4, "")
  self.code(6, "")
  for c in [40, 41, 42, 43] {
    self.len(c, 0.0)
  }
  self.len(44, 420.0)
  self.len(45, 297.0)
  for c in [46, 47, 48, 49, 140, 141] {
    self.len(c, 0.0)
  }
  self.num(142, 1.0)
  self.num(143, 1.0)
  self.int(70, 16 + 32 + 128 + 512 + (if paper { 0 } else { 1024 }))
  self.int(72, 1)
  self.int(73, 0)
  self.int(74, 5)
  self.code(7, "")
  self.int(75, 16)
  self.code(100, "AcDbLayout")
  self.code(1, if paper { "Layout1" } else { "Model" })
  self.int(70, 1)
  self.int(71, if paper { 1 } else { 0 })
  self.point2(10, 0.0, 0.0)
  self.point2(11, 420.0, 297.0)
  self.point(12, 0.0, 0.0)
  let none = vec2(0.0, 0.0)
  let (lo, hi) = if paper { (none, none) } else { extents }
  self.point(14, lo.x, lo.y)
  self.point(15, hi.x, hi.y)
  self.len(146, 0.0)
  self.point(13, 0.0, 0.0)
  self.point(16, 1.0, 0.0)
  self.point(17, 0.0, 1.0)
  self.int(76, 0)
  self.code(330, record)
}

///|
/// A block and its end, empty.
fn Out::block(
  self : Out,
  owner : String,
  name : String,
  paper : Bool,
) -> Unit raise DxfError {
  for part in [("BLOCK", "AcDbBlockBegin"), ("ENDBLK", "AcDbBlockEnd")] {
    let h = self.handle()
    self.code(0, part.0)
    self.code(5, h)
    self.code(330, owner)
    self.code(100, "AcDbEntity")
    if paper {
      self.int(67, 1)
    }
    self.code(8, "0")
    self.code(100, part.1)
    if part.0 == "BLOCK" {
      self.code(2, name)
      self.int(70, 0)
      self.point(10, 0.0, 0.0)
      self.code(3, name)
      self.code(1, "")
    }
  }
}

///|
/// Points that hold a shape.
fn Shape::sample(self : Shape, out : Array[Vec2]) -> Unit {
  match self {
    Line(a, b) => {
      out.push(a)
      out.push(b)
    }
    Plain(vertices~, closed~) =>
      for i, v in vertices {
        out.push(v.at)
        if v.bulge.abs() > 1.0e-12 && (i + 1 < vertices.length() || closed) {
          let next = vertices[(i + 1) % vertices.length()].at
          let middle = (v.at + next).scale(0.5) +
            (next - v.at).perp().scale(v.bulge * 0.5)
          if middle.is_finite() {
            out.push(middle)
          }
        }
      }
    Polyline(vertices~, closed~) =>
      for i in 1..<=vertices.length() {
        if i < vertices.length() {
          bulged_edge_points(vertices[i - 1], vertices[i].at, out)
        } else if closed {
          bulged_edge_points(vertices[i - 1], vertices[0].at, out)
        }
      }
    Circle(c~, r~) => {
      out.push(c - vec2(r, r))
      out.push(c + vec2(r, r))
    }
    Arc(c~, r~, a0~, a1~) => {
      let sweep = rem_euclid(a1 - a0, 360.0)
      for i in 0..<=64 {
        let degrees = a0 + sweep * i.to_double() / 64.0
        out.push(c + from_angle(degrees * (PI / 180.0)).scale(r))
      }
    }
    Ellipse(c~, major~, ratio~, t0~, t1~) => {
      let minor = major.perp().scale(ratio)
      let sweep = if (t1 - t0 - TAU).abs() < 1.0e-12 {
        TAU
      } else {
        rem_euclid(t1 - t0, TAU)
      }
      for i in 0..<=128 {
        let t = t0 + sweep * i.to_double() / 128.0
        out.push(c + major.scale(@det.cos(t)) + minor.scale(@det.sin(t)))
      }
    }
    Spline(controls~, ..) => out.append(controls)
    Text(at~, height~, angle~, text~) =>
      sample_text(at, height, angle, text, out)
  }
}

///|
/// The file of `entities` on `layers`, their lengths in `unit`. Layer 0 is always there.
pub fn write(
  layers : Array[Layer],
  entities : Array[Entity],
  unit~ : LengthUnit,
) -> String raise DxfError {
  let points = []
  let mut lo = vec2(0.0, 0.0)
  let mut hi = lo
  let mut first = true
  for e in entities {
    points.clear()
    e.shape.sample(points)
    for p in points {
      if !p.is_finite() {
        continue
      }
      if first {
        lo = p
        hi = p
        first = false
      }
      lo = vec2(fmin(lo.x, p.x), fmin(lo.y, p.y))
      hi = vec2(fmax(hi.x, p.x), fmax(hi.y, p.y))
    }
  }
  let base : Layer = {
    name: "0",
    color: 7,
    linetype: Continuous,
    weight: None,
  }
  let all = [base]
  for l in layers {
    if !all.iter().any(a => a.name == l.name) {
      all.push(l)
    }
  }
  let layers = all
  // Everything but the header, which needs the last handle.
  let o : Out = { text: StringBuilder(), next: 0x20, size: 0, }
  let model = o.handle()
  let paper = o.handle()
  let root = o.handle()
  let layouts = o.handle()
  let model_layout = o.handle()
  let paper_layout = o.handle()
  let plot_styles = o.handle()
  let normal = o.handle()
  o.code(0, "SECTION")
  o.code(2, "CLASSES")
  for
    c in [
      ("ACDBDICTIONARYWDFLT", "AcDbDictionaryWithDefault"),
      ("ACDBPLACEHOLDER", "AcDbPlaceHolder"),
      ("LAYOUT", "AcDbLayout"),
    ] {
    o.code(0, "CLASS")
    o.code(1, c.0)
    o.code(2, c.1)
    o.code(3, "ObjectDBX Classes")
    o.int(90, 0)
    o.int(280, 0)
    o.int(281, 0)
  }
  o.code(0, "ENDSEC")
  o.code(0, "SECTION")
  o.code(2, "TABLES")
  // The viewport looks down on the whole sheet.
  let t = o.table("VPORT", 1)
  o.record("VPORT", "AcDbViewportTableRecord", t)
  o.code(2, "*Active")
  o.int(70, 0)
  o.point2(10, 0.0, 0.0)
  o.point2(11, 1.0, 1.0)
  o.point2(12, (lo.x + hi.x) * 0.5, (lo.y + hi.y) * 0.5)
  o.point2(13, 0.0, 0.0)
  o.point2(14, 10.0, 10.0)
  o.point2(15, 10.0, 10.0)
  o.num(16, 0.0)
  o.num(26, 0.0)
  o.num(36, 1.0)
  o.point(17, 0.0, 0.0)
  let size = hi - lo
  o.len(40, fmax(fmax(size.y, size.x / 1.5) * 1.1, 1.0))
  o.num(41, 1.5)
  o.num(42, 50.0)
  for c in [43, 44, 50, 51] {
    o.num(c, 0.0)
  }
  for
    pair in [
      (71, 0),
      (72, 1000),
      (73, 1),
      (74, 3),
      (75, 0),
      (76, 0),
      (77, 0),
      (78, 0),
    ] {
    o.int(pair.0, pair.1)
  }
  o.end_table()
  let linetypes = [
    ("ByBlock", "", []),
    ("ByLayer", "", []),
    ("Continuous", "Solid line", []),
    ("DASHED", "Dashed __ __ __ __ __ __ __ __ __ __", [12.7, -6.35]),
  ]
  if layers.iter().any(l => l.linetype is Hidden) {
    linetypes.push(("HIDDEN", "Hidden edges", [2.0, -1.0]))
  }
  let t = o.table("LTYPE", linetypes.length())
  for l in linetypes {
    let (name, description, pattern) = l
    o.record("LTYPE", "AcDbLinetypeTableRecord", t)
    o.code(2, name)
    o.int(70, 0)
    o.code(3, description)
    o.int(72, 65)
    o.int(73, pattern.length())
    o.len(40, sum(pattern.map(d => d.abs())) * unit.per_mm())
    for d in pattern {
      o.len(49, d * unit.per_mm())
      o.int(74, 0)
    }
  }
  o.end_table()
  let t = o.table("LAYER", layers.length())
  for l in layers {
    o.record("LAYER", "AcDbLayerTableRecord", t)
    o.code(2, l.name)
    o.int(70, 0)
    o.int(62, l.color)
    o.code(
      6,
      match l.linetype {
        Continuous => "Continuous"
        Dashed => "DASHED"
        Hidden => "HIDDEN"
      },
    )
    o.int(370, l.weight.unwrap_or(-3))
    o.code(390, normal)
  }
  o.end_table()
  let t = o.table("STYLE", 1)
  o.record("STYLE", "AcDbTextStyleTableRecord", t)
  o.code(2, "Standard")
  o.int(70, 0)
  o.len(40, 0.0)
  o.num(41, 1.0)
  o.num(50, 0.0)
  o.int(71, 0)
  o.len(42, 2.5)
  o.code(3, "txt")
  o.code(4, "")
  o.end_table()
  for name in ["VIEW", "UCS"] {
    let _ = o.table(name, 0)
    o.end_table()
  }
  let t = o.table("APPID", 1)
  o.record("APPID", "AcDbRegAppTableRecord", t)
  o.code(2, "ACAD")
  o.int(70, 0)
  o.end_table()
  let t = o.table("DIMSTYLE", 1)
  o.code(100, "AcDbDimStyleTable")
  let h = o.handle()
  o.code(0, "DIMSTYLE")
  o.code(105, h)
  o.code(330, t)
  o.code(100, "AcDbSymbolTableRecord")
  o.code(100, "AcDbDimStyleTableRecord")
  o.code(2, "Standard")
  o.int(70, 0)
  o.end_table()
  let t = o.table("BLOCK_RECORD", 2)
  for
    space in [
      (model, "*Model_Space", model_layout),
      (paper, "*Paper_Space", paper_layout),
    ] {
    o.code(0, "BLOCK_RECORD")
    o.code(5, space.0)
    o.code(330, t)
    o.code(100, "AcDbSymbolTableRecord")
    o.code(100, "AcDbBlockTableRecord")
    o.code(2, space.1)
    o.code(340, space.2)
  }
  o.end_table()
  o.code(0, "ENDSEC")
  o.code(0, "SECTION")
  o.code(2, "BLOCKS")
  o.block(model, "*Model_Space", false)
  o.block(paper, "*Paper_Space", true)
  o.code(0, "ENDSEC")
  o.code(0, "SECTION")
  o.code(2, "ENTITIES")
  for index, e in entities {
    let encoded = if e.shape is Text(text~, ..) {
      encode_text(text) catch {
        Invalid(why) =>
          raise Invalid(
            "DXF TEXT entity \{index + 1} on layer \"\{e.layer}\": \{why}",
          )
      }
    } else {
      One("")
    }
    let kind = match e.shape {
      Line(_, _) => "LINE"
      Polyline(..) | Plain(..) => "LWPOLYLINE"
      Circle(..) => "CIRCLE"
      Arc(..) => "ARC"
      Ellipse(..) => "ELLIPSE"
      Spline(..) => "SPLINE"
      Text(..) => if encoded is Many(_) { "MTEXT" } else { "TEXT" }
    }
    let h = o.handle()
    o.code(0, kind)
    o.code(5, h)
    o.code(330, model)
    o.code(100, "AcDbEntity")
    o.code(8, if e.layer.trim().is_empty() { "0" } else { e.layer })
    if e.weight is Some(weight) {
      o.int(370, weight)
    }
    try {
      match e.shape {
        Line(a, b) => {
          o.code(100, "AcDbLine")
          o.point(10, a.x, a.y)
          o.point(11, b.x, b.y)
        }
        Plain(vertices~, closed~) => {
          o.code(100, "AcDbPolyline")
          o.int(90, vertices.length())
          o.int(70, 128 + (if closed { 1 } else { 0 }))
          for v in vertices {
            o.point2(10, v.at.x, v.at.y)
            if v.bulge.abs() > 1.0e-12 {
              o.num(42, v.bulge)
            }
          }
        }
        Polyline(vertices~, closed~) => {
          o.code(100, "AcDbPolyline")
          o.int(90, vertices.length())
          // 128: the dash pattern goes on along the whole line.
          o.int(70, 128 + (if closed { 1 } else { 0 }))
          for v in vertices {
            o.point2(10, v.at.x, v.at.y)
            o.num(42, v.bulge)
          }
        }
        Circle(c~, r~) => {
          o.code(100, "AcDbCircle")
          o.point(10, c.x, c.y)
          o.len(40, r)
        }
        Arc(c~, r~, a0~, a1~) => {
          o.code(100, "AcDbCircle")
          o.point(10, c.x, c.y)
          o.len(40, r)
          o.code(100, "AcDbArc")
          o.num(50, a0)
          o.num(51, a1)
        }
        Ellipse(c~, major~, ratio~, t0~, t1~) => {
          o.code(100, "AcDbEllipse")
          o.point(10, c.x, c.y)
          o.point(11, major.x, major.y)
          o.num(210, 0.0)
          o.num(220, 0.0)
          o.num(230, 1.0)
          o.num(40, ratio)
          o.num(41, t0)
          o.num(42, t1)
        }
        Spline(controls~, weight~) => {
          let n = controls.length()
          o.code(100, "AcDbSpline")
          o.num(210, 0.0)
          o.num(220, 0.0)
          o.num(230, 1.0)
          // 8: planar, 4: rational.
          o.int(70, if weight is Some(_) { 12 } else { 8 })
          o.int(71, n - 1)
          o.int(72, 2 * n)
          o.int(73, n)
          o.int(74, 0)
          for i in 0..<(2 * n) {
            o.num(40, if i < n { 0.0 } else { 1.0 })
          }
          if weight is Some(w) {
            for w in [1.0, w, 1.0] {
              o.num(41, w)
            }
          }
          for p in controls {
            o.point(10, p.x, p.y)
          }
        }
        Text(at~, height~, angle~, ..) =>
          o.text_groups(encoded, at, height, angle)
      }
    } catch {
      Invalid(why) =>
        raise Invalid(
          "DXF \{kind} entity \{index + 1} on layer \"\{e.layer}\": \{why}",
        )
    }
  }
  o.code(0, "ENDSEC")
  o.code(0, "SECTION")
  o.code(2, "OBJECTS")
  let groups = o.handle()
  o.code(0, "DICTIONARY")
  o.code(5, root)
  o.int(330, 0)
  o.code(100, "AcDbDictionary")
  o.int(281, 1)
  for
    held in [
      ("ACAD_GROUP", groups),
      ("ACAD_LAYOUT", layouts),
      ("ACAD_PLOTSTYLENAME", plot_styles),
    ] {
    o.code(3, held.0)
    o.code(350, held.1)
  }
  o.code(0, "DICTIONARY")
  o.code(5, groups)
  o.owned(root)
  o.code(100, "AcDbDictionary")
  o.int(281, 1)
  o.code(0, "DICTIONARY")
  o.code(5, layouts)
  o.owned(root)
  o.code(100, "AcDbDictionary")
  o.int(281, 1)
  for held in [("Layout1", paper_layout), ("Model", model_layout)] {
    o.code(3, held.0)
    o.code(350, held.1)
  }
  o.code(0, "ACDBDICTIONARYWDFLT")
  o.code(5, plot_styles)
  o.owned(root)
  o.code(100, "AcDbDictionary")
  o.int(281, 1)
  o.code(3, "Normal")
  o.code(350, normal)
  o.code(100, "AcDbDictionaryWithDefault")
  o.code(340, normal)
  o.code(0, "ACDBPLACEHOLDER")
  o.code(5, normal)
  o.owned(plot_styles)
  o.layout(model_layout, layouts, model, false, (lo, hi))
  o.layout(paper_layout, layouts, paper, true, (lo, hi))
  o.code(0, "ENDSEC")
  o.code(0, "EOF")
  let head : Out = { text: StringBuilder(), next: 0, size: 0, }
  head.code(0, "SECTION")
  head.code(2, "HEADER")
  head.code(9, "$ACADVER")
  head.code(1, "AC1015")
  head.code(9, "$DWGCODEPAGE")
  head.code(3, "ANSI_1252")
  head.code(9, "$HANDSEED")
  head.code(5, o.handle())
  head.code(9, "$INSUNITS")
  head.int(70, unit.code())
  head.code(9, "$MEASUREMENT")
  head.int(70, if unit is (Inch | Foot) { 0 } else { 1 })
  head.code(9, "$EXTMIN")
  head.point(10, lo.x, lo.y)
  head.code(9, "$EXTMAX")
  head.point(10, hi.x, hi.y)
  head.code(0, "ENDSEC")
  head.text.to_string() + o.text.to_string()
}
