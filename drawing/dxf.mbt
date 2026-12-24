// Ported from crates/io/src/paper/dxf.rs and the writer it uses, crates/io/src/dxf_out.rs: a
// sheet as an AutoCAD 2000 DXF file in millimetres, with a layer for each kind of line.

///|
/// The most characters a file has.
const MAX_DXF_CHARS : Int32 = 67_108_864

///|
/// The largest length a file holds, in millimetres.
const MAX_LENGTH : Double = 9_000_000.0

///|
/// The least width of a wide line of the sheet's own furniture, drawn in fixed widths.
const FURNITURE_WIDE_MM : Double = 0.5

///|
/// The layers of a sheet's file, in the order they are declared.
#derive(Eq)
priv enum DxfLayer {
  Visible
  Thin
  Hidden
  Dashed
  Text
  Fill
}

///|
/// Its name, its colour and its linetype.
fn DxfLayer::look(self : DxfLayer) -> (String, Int32, String) {
  match self {
    Visible => ("VISIBLE", 7, "Continuous")
    Thin => ("THIN", 4, "Continuous")
    Hidden => ("HIDDEN", 8, "HIDDEN")
    Dashed => ("DASHED", 1, "DASHED")
    Text => ("TEXT", 2, "Continuous")
    Fill => ("FILL", 7, "Continuous")
  }
}

///|
/// The layer of a stroke, dashed in `pattern` lengths, among lines whose wide one is `wide`.
fn stroke_layer(
  width : Double,
  pattern : Int32?,
  wide : Double,
  kind : ObjectKind,
) -> DxfLayer {
  let furniture = kind
    is (SheetBorder | DrawingBorder | TitleBlock | PartsList | RevisionTable)
  match pattern {
    Some(2) => Hidden
    Some(_) => Dashed
    None => {
      let least = if furniture { FURNITURE_WIDE_MM } else { 0.75 * wide }
      if width >= least {
        Visible
      } else {
        Thin
      }
    }
  }
}

///|
let standard_weights : ReadOnlyArray[Int32] = [
  0, 5, 9, 13, 15, 18, 20, 25, 30, 35, 40, 50, 53, 60, 70, 80, 90, 100, 106, 120,
  140, 158, 200, 211,
]

///|
/// The nearest standard line weight, in hundredths of a millimetre, the heavier of two as near;
/// `None` past the heaviest.
fn line_weight(mm : Double) -> Int32? {
  if !(mm >= 0.0 && mm <= 2.11) {
    return None
  }
  for i in 1..<standard_weights.length() {
    let middle = (standard_weights[i - 1] + standard_weights[i]).to_double()
    let scaled = mm * 200.0
    if scaled < middle ||
      (scaled == middle && @det.fma(mm, 200.0, -scaled) < 0.0) {
      return Some(standard_weights[i - 1])
    }
  }
  Some(211)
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
priv struct DxfOut {
  text : StringBuilder
  mut next : Int32
  mut size : Int32
}

///|
fn DxfOut::code(
  self : DxfOut,
  c : Int32,
  v : String,
) -> Unit raise DrawingError {
  self.text.write_string(c.to_string().pad_start(3, ' '))
  self.text.write_char('\n')
  self.text.write_string(v)
  self.text.write_char('\n')
  self.size += v.length() + 5
  if self.size > MAX_DXF_CHARS {
    raise Invalid("DXF file output exceeds the drawing-byte limit")
  }
}

///|
fn DxfOut::int(self : DxfOut, c : Int32, v : Int32) -> Unit raise DrawingError {
  self.code(c, v.to_string())
}

///|
/// A dimensionless number: up to twelve decimals.
fn DxfOut::num(self : DxfOut, c : Int32, v : Double) -> Unit raise DrawingError {
  if !(v.abs() <= 9000.0) {
    raise Invalid("DXF file contains a non-finite output number")
  }
  self.code(c, decimal_text(grid_steps(v, NUMBER_STEPS), 12))
}

///|
/// A length, on the grid of 1e-9 mm.
fn DxfOut::len(self : DxfOut, c : Int32, v : Double) -> Unit raise DrawingError {
  if !(v.abs() <= MAX_LENGTH) {
    raise Invalid("DXF length is outside the range (the value is \{v})")
  }
  self.code(c, decimal_text(grid_steps(v, LENGTH_STEPS), 9))
}

///|
fn DxfOut::point2(
  self : DxfOut,
  c : Int32,
  x : Double,
  y : Double,
) -> Unit raise DrawingError {
  self.len(c, x)
  self.len(c + 10, y)
}

///|
fn DxfOut::point(
  self : DxfOut,
  c : Int32,
  x : Double,
  y : Double,
) -> Unit raise DrawingError {
  self.point2(c, x, y)
  self.len(c + 20, 0.0)
}

///|
fn DxfOut::handle(self : DxfOut) -> String {
  let h = self.next.to_string(radix=16).to_upper()
  self.next += 1
  h
}

///|
/// The start of a symbol table; its handle.
fn DxfOut::table(
  self : DxfOut,
  name : String,
  entries : Int32,
) -> String raise DrawingError {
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
fn DxfOut::end_table(self : DxfOut) -> Unit raise DrawingError {
  self.code(0, "ENDTAB")
}

///|
fn DxfOut::record(
  self : DxfOut,
  kind : String,
  subclass : String,
  table : String,
) -> Unit raise DrawingError {
  let h = self.handle()
  self.code(0, kind)
  self.code(5, h)
  self.code(330, table)
  self.code(100, "AcDbSymbolTableRecord")
  self.code(100, subclass)
}

///|
/// An object's owner, which is also among its reactors.
fn DxfOut::owned(self : DxfOut, owner : String) -> Unit raise DrawingError {
  self.code(102, "{ACAD_REACTORS")
  self.code(330, owner)
  self.code(102, "}")
  self.code(330, owner)
}

///|
/// The layout of model or paper space: no plotter, ISO A3 landscape at 1:1.
fn DxfOut::layout(
  self : DxfOut,
  handle : String,
  owner : String,
  record : String,
  paper : Bool,
  extents : (Vec2, Vec2),
) -> Unit raise DrawingError {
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
fn DxfOut::block(
  self : DxfOut,
  owner : String,
  name : String,
  paper : Bool,
) -> Unit raise DrawingError {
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
/// A shape on its layer, with the weight of its own stroke.
priv struct DxfEntity {
  layer : DxfLayer
  shape : DxfShape
  weight : Int32?
}

///|
/// A layer a sheet uses, with its weight.
priv struct DxfUsed {
  layer : DxfLayer
  weight : Int32?
}

///|
/// Points that hold a shape.
fn DxfShape::sample(self : DxfShape, out : Array[Vec2]) -> Unit {
  match self {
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
  }
}

///|
/// The scene as a DXF file. `wide` gives the wide line of each object's line group.
pub fn Scene::to_dxf(
  self : Scene,
  wide : (UInt64) -> Double,
) -> String raise DrawingError {
  self.validate()
  let used : Array[DxfUsed] = []
  let entities : Array[DxfEntity] = []
  let on = (layer : DxfLayer, wide : Double) => {
    if !used.iter().any(u => u.layer == layer) {
      let width = if layer is Visible { wide } else { wide / 2.0 }
      used.push({ layer, weight: line_weight(width), })
    }
  }
  for group in self.groups {
    let wide = wide(group.object)
    require(
      finite(wide) && wide > 0.0,
      "a sheet DXF's wide line is above 0 mm, not \{wide}",
    )
    for item in group.items {
      match item {
        Stroke(path~, closed~, width~, pattern~) => {
          let layer = stroke_layer(
            width,
            pattern.map(p => p.lengths.length()),
            wide,
            group.kind,
          )
          on(layer, wide)
          for shape in dxf_shapes(path, closed) {
            entities.push({ layer, shape, weight: line_weight(width), })
          }
        }
        Fill(loops) => {
          on(Fill, wide)
          for l in loops {
            for shape in dxf_shapes(l, true) {
              entities.push({ layer: Fill, shape, weight: None, })
            }
          }
        }
        Text(run) => {
          on(Text, wide)
          for l in run.outlines() {
            if l.iter().all(seg => seg is Line(a~, b~) && a == b) {
              continue
            }
            for shape in dxf_shapes(l, true) {
              entities.push({ layer: Text, shape, weight: None, })
            }
          }
        }
      }
    }
  }
  let points = []
  let mut lo = vec2(0.0, 0.0)
  let mut hi = lo
  let mut first = true
  for e in entities {
    points.clear()
    e.shape.sample(points)
    for p in points {
      if first {
        lo = p
        hi = p
        first = false
      }
      lo = vec2(fmin(lo.x, p.x), fmin(lo.y, p.y))
      hi = vec2(fmax(hi.x, p.x), fmax(hi.y, p.y))
    }
  }
  write_dxf(used, entities, lo, hi)
}

///|
fn write_dxf(
  used : Array[DxfUsed],
  entities : Array[DxfEntity],
  lo : Vec2,
  hi : Vec2,
) -> String raise DrawingError {
  // Everything but the header, which needs the last handle.
  let o : DxfOut = { text: StringBuilder(), next: 0x20, size: 0, }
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
  if used.iter().any(u => u.layer is Hidden) {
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
    o.len(40, sum(pattern.map(d => d.abs())))
    for d in pattern {
      o.len(49, d)
      o.int(74, 0)
    }
  }
  o.end_table()
  // Layer 0 is always there.
  let t = o.table("LAYER", used.length() + 1)
  let layer = (name : String, color : Int32, linetype : String, weight : Int32?) => {
    o.record("LAYER", "AcDbLayerTableRecord", t)
    o.code(2, name)
    o.int(70, 0)
    o.int(62, color)
    o.code(6, linetype)
    o.int(370, weight.unwrap_or(-3))
    o.code(390, normal)
  }
  layer("0", 7, "Continuous", None)
  for u in used {
    let (name, color, linetype) = u.layer.look()
    layer(name, color, linetype, u.weight)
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
  for e in entities {
    let kind = match e.shape {
      Polyline(..) => "LWPOLYLINE"
      Circle(..) => "CIRCLE"
      Arc(..) => "ARC"
      Ellipse(..) => "ELLIPSE"
      Spline(..) => "SPLINE"
    }
    let h = o.handle()
    o.code(0, kind)
    o.code(5, h)
    o.code(330, model)
    o.code(100, "AcDbEntity")
    o.code(8, e.layer.look().0)
    if e.weight is Some(weight) {
      o.int(370, weight)
    }
    match e.shape {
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
  let head : DxfOut = { text: StringBuilder(), next: 0, size: 0, }
  head.code(0, "SECTION")
  head.code(2, "HEADER")
  head.code(9, "$ACADVER")
  head.code(1, "AC1015")
  head.code(9, "$DWGCODEPAGE")
  head.code(3, "ANSI_1252")
  head.code(9, "$HANDSEED")
  head.code(5, o.handle())
  head.code(9, "$INSUNITS")
  head.int(70, 4)
  head.code(9, "$MEASUREMENT")
  head.int(70, 1)
  head.code(9, "$EXTMIN")
  head.point(10, lo.x, lo.y)
  head.code(9, "$EXTMAX")
  head.point(10, hi.x, hi.y)
  head.code(0, "ENDSEC")
  head.text.to_string() + o.text.to_string()
}
