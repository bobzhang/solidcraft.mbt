// Ported from crates/geom/src/drawing_sheet.rs: paper sizes, the drawing border with its
// reference fields, and the marks around it, in sheet millimetres.

///|
/// The sides of a standard paper size, the short one first, and its label.
fn paper_size(name : String) -> (Double, Double, String)? {
  let inches = (short : Double, long : Double, label : String) => {
    Some((short * 25.4, long * 25.4, label))
  }
  match name {
    "a0" => Some((841.0, 1189.0, "A0"))
    "a1" => Some((594.0, 841.0, "A1"))
    "a2" => Some((420.0, 594.0, "A2"))
    "a3" => Some((297.0, 420.0, "A3"))
    "a4" => Some((210.0, 297.0, "A4"))
    "a5" => Some((148.0, 210.0, "A5"))
    "letter" => inches(8.5, 11.0, "Letter")
    "legal" => inches(8.5, 14.0, "Legal")
    "ansi_a" => inches(8.5, 11.0, "ANSI A")
    "ansi_b" => inches(11.0, 17.0, "ANSI B")
    "ansi_c" => inches(17.0, 22.0, "ANSI C")
    "ansi_d" => inches(22.0, 34.0, "ANSI D")
    "ansi_e" => inches(34.0, 44.0, "ANSI E")
    "ansi_f" => inches(28.0, 40.0, "ANSI F")
    "arch_a" => inches(9.0, 12.0, "Arch A")
    "arch_b" => inches(12.0, 18.0, "Arch B")
    "arch_c" => inches(18.0, 24.0, "Arch C")
    "arch_d" => inches(24.0, 36.0, "Arch D")
    "arch_e" => inches(36.0, 48.0, "Arch E")
    "arch_e1" => inches(30.0, 42.0, "Arch E1")
    "a0x2" => Some((1189.0, 1682.0, "A0×2"))
    "a0x3" => Some((1189.0, 2523.0, "A0×3"))
    "a1x3" => Some((841.0, 1783.0, "A1×3"))
    "a1x4" => Some((841.0, 2378.0, "A1×4"))
    "a2x3" => Some((594.0, 1261.0, "A2×3"))
    "a2x4" => Some((594.0, 1682.0, "A2×4"))
    "a2x5" => Some((594.0, 2102.0, "A2×5"))
    "a3x3" => Some((420.0, 891.0, "A3×3"))
    "a3x4" => Some((420.0, 1189.0, "A3×4"))
    "a3x5" => Some((420.0, 1486.0, "A3×5"))
    "a3x6" => Some((420.0, 1783.0, "A3×6"))
    "a3x7" => Some((420.0, 2080.0, "A3×7"))
    "a4x3" => Some((297.0, 630.0, "A4×3"))
    "a4x4" => Some((297.0, 841.0, "A4×4"))
    "a4x5" => Some((297.0, 1051.0, "A4×5"))
    "a4x6" => Some((297.0, 1261.0, "A4×6"))
    "a4x7" => Some((297.0, 1471.0, "A4×7"))
    "a4x8" => Some((297.0, 1682.0, "A4×8"))
    "a4x9" => Some((297.0, 1892.0, "A4×9"))
    _ => None
  }
}

///|
/// A sheet's size: a standard one by its stored name, or two sides in either order.
#derive(Eq, @debug.Debug)
pub(all) enum PaperSize {
  Standard(String)
  Custom(Double, Double)
}

///|
/// The paper: its size and the way it lies.
#derive(Eq, @debug.Debug)
pub(all) struct Paper {
  size : PaperSize
  portrait : Bool
}

///|
fn sheet_require(holds : Bool, why : String) -> Unit raise DrawingError {
  if !holds {
    raise Invalid("drawing sheet: \{why}")
  }
}

///|
/// The sheet's width and height as it lies.
pub fn Paper::size_mm(self : Paper) -> Vec2 raise DrawingError {
  let (short, long) = match self.size {
    Standard(name) => {
      guard paper_size(name) is Some((short, long, _)) else {
        raise Invalid("drawing sheet: unknown size `\{name}`")
      }
      (short, long)
    }
    Custom(a, b) => {
      for side in [a, b] {
        sheet_require(
          side > 0.0 && side <= MAX_SIDE_MM,
          "a custom side is finite, above 0 and at most 5000 mm",
        )
      }
      (fmin(a, b), fmax(a, b))
    }
  }
  if self.portrait {
    vec2(short, long)
  } else {
    vec2(long, short)
  }
}

///|
/// Its size as its label writes it: `A3`, `Letter`, `210 x 297 mm`.
pub fn Paper::label(self : Paper) -> String {
  match self.size {
    Standard(name) =>
      match paper_size(name) {
        Some((_, _, label)) => label
        None => name
      }
    Custom(a, b) => {
      let side = (v : Double) => {
        let tenths = (v * 10.0).round().to_int64()
        if tenths % 10L == 0L {
          (tenths / 10L).to_string()
        } else {
          "\{tenths / 10L}.\{tenths % 10L}"
        }
      }
      "\{side(fmin(a, b))} x \{side(fmax(a, b))} mm"
    }
  }
}

///|
/// How the drawing border is cut into reference fields.
#derive(Eq, @debug.Debug)
pub(all) enum GridRule {
  NoGrid
  /// Fields of this length counted out from the sheet's centre lines.
  FromCentre(Double)
  /// Equal fields: columns and rows.
  Equal(Int32, Int32)
}

///|
/// Sides of the drawing border.
#derive(Eq, @debug.Debug)
pub(all) struct Sides {
  top : Bool
  bottom : Bool
  left : Bool
  right : Bool
}

///|
/// The rule for a drawing border and the marks around it.
#derive(Eq, @debug.Debug)
pub(all) struct BorderProfile {
  /// Left, right, top and bottom.
  margins : (Double, Double, Double, Double)
  /// ISO 5457's 20 mm on the left in place of the left margin.
  filing_margin : Bool
  line : Double
  grid : GridRule
  skip_i_and_o : Bool
  /// The sides that carry the fields' labels; `None` for ISO 5457's: the top and right of an A4
  /// sheet, every side of the others.
  label_sides : Sides?
  zone_labels : Bool
  /// How far outside the drawing border the grid reference border runs.
  grid_border : Double
  zone_cap : Double
  zone_min_cap : Double
  /// How far each centring mark reaches inside the drawing border.
  centring_mark : Double?
  /// The centring marks start at the grid reference border, not at the sheet's edge.
  centring_from_grid : Bool
  /// A trimming mark's length along the sheet's edge and its width.
  trimming_mark : (Double, Double)?
}

///|
/// The built-in border, after ISO 5457.
pub fn BorderProfile::iso() -> BorderProfile {
  {
    margins: (10.0, 10.0, 10.0, 10.0),
    filing_margin: false,
    line: 0.7,
    grid: FromCentre(50.0),
    skip_i_and_o: true,
    label_sides: None,
    zone_labels: true,
    grid_border: 5.0,
    zone_cap: 3.5,
    zone_min_cap: 2.0,
    centring_mark: Some(0.0),
    centring_from_grid: false,
    trimming_mark: None,
  }
}

///|
/// Left, right, top and bottom as laid out.
fn BorderProfile::laid_out(
  self : BorderProfile,
) -> (Double, Double, Double, Double) {
  let (left, right, top, bottom) = self.margins
  (if self.filing_margin { 20.0 } else { left }, right, top, bottom)
}

///|
fn BorderProfile::validate(self : BorderProfile) -> Unit raise DrawingError {
  let (left, right, top, bottom) = self.margins
  for margin in [left, right, top, bottom] {
    sheet_require(
      margin >= 0.0 && margin <= MAX_SIDE_MM,
      "a margin is finite and 0 to 5000 mm",
    )
  }
  sheet_require(
    self.zone_cap <= MAX_SIDE_MM &&
    self.zone_min_cap >= 2.0 &&
    self.zone_min_cap <= self.zone_cap,
    "zone label heights are finite and 2 to 5000 mm, with the minimum no higher than the preferred height",
  )
  sheet_require(
    self.line > 0.0 && self.line <= MAX_LINE_MM,
    "the drawing border's line is above 0 and at most 10 mm wide",
  )
  match self.grid {
    NoGrid => ()
    FromCentre(field) =>
      sheet_require(
        field >= 1.0 && field <= 1000.0,
        "a field is 1 to 1000 mm long",
      )
    Equal(columns, rows) =>
      sheet_require(
        columns >= 1 && columns <= 200 && rows >= 1 && rows <= 200,
        "an equal division has 1 to 200 fields each way",
      )
  }
  let (left, right, top, bottom) = self.laid_out()
  let narrowest = fmin(fmin(left, right), fmin(top, bottom))
  let g = self.grid_border
  sheet_require(
    g >= 0.0 && g <= narrowest,
    "the grid reference border lies between the sheet border and the drawing border",
  )
  sheet_require(
    g == 0.0 || g >= 1.0,
    "the grid reference border lies on the drawing border or at least 1 mm outside it",
  )
  if self.centring_mark is Some(reach) {
    sheet_require(
      reach >= 0.0 && reach <= MAX_SIDE_MM,
      "a centring mark ends on the drawing border or at most 5000 mm inside it",
    )
    let outside = if self.centring_from_grid { g } else { narrowest }
    sheet_require(
      outside > 0.0 || reach > 0.0,
      "a centring mark needs room outside the drawing border to start from, or a reach inside it",
    )
  }
  if self.trimming_mark is Some((length, width)) {
    sheet_require(
      length <= MAX_SIDE_MM && width > 0.0 && width <= length,
      "a trimming mark is above 0, at most 5000 mm long and no wider than it is long",
    )
    sheet_require(
      width <= narrowest - g,
      "a trimming mark lies between the sheet border and the grid reference border",
    )
  }
}

///|
/// One reference field along its axis.
#derive(Eq, @debug.Debug)
pub struct Field {
  from : Double
  to : Double
  label : String
}

///|
/// A sheet's drawing border and the marks around it, worked out.
#derive(Eq, @debug.Debug)
pub struct SheetLayout {
  size : Vec2
  drawing_border : Aabb2
  line : Double
  /// Left to right, numbered from 1.
  columns : Array[Field]
  /// Top to bottom, lettered from A.
  rows : Array[Field]
  label_sides : Sides
  zone_labels : Bool
  size_label : String
  grid_border : Aabb2
  zone_cap : Double
  zone_min_cap : Double
  centring_marks : Array[(Vec2, Vec2)]
  trimming_marks : Array[Aabb2]
}

///|
fn inflated(b : Aabb2, by : Double) -> Aabb2 {
  { min: b.min - vec2(by, by), max: b.max + vec2(by, by), }
}

///|
/// The drawing border and the marks around it on `paper`.
pub fn BorderProfile::layout(
  self : BorderProfile,
  paper : Paper,
) -> SheetLayout raise DrawingError {
  self.validate()
  let size = paper.size_mm()
  let (left, right, top, bottom) = self.laid_out()
  let border : Aabb2 = {
    min: vec2(left, bottom),
    max: vec2(size.x - right, size.y - top),
  }
  let space = border.max - border.min
  sheet_require(
    space.x >= 1.0 && space.y >= 1.0,
    "the margins leave no drawing space",
  )
  let (lo, hi) = (border.min, border.max)
  let (across, down) = match self.grid {
    NoGrid => ([], [])
    FromCentre(field) =>
      (
        from_centre(lo.x, hi.x, size.x / 2.0, field),
        from_centre(lo.y, hi.y, size.y / 2.0, field),
      )
    Equal(columns, rows) =>
      (equal_fields(lo.x, hi.x, columns), equal_fields(lo.y, hi.y, rows))
  }
  let columns = Array::makei(imax(across.length() - 1, 0), i => {
    ({ from: across[i], to: across[i + 1], label: (i + 1).to_string(), } : Field)
  })
  let n = imax(down.length() - 1, 0)
  let rows = Array::makei(n, i => {
    (
      {
        from: down[n - 1 - i],
        to: down[n - i],
        label: letters(
          i,
          if self.skip_i_and_o {
            "ABCDEFGHJKLMNPQRSTUVWXYZ"
          } else {
            "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
          },
        ),
      } : Field)
  })
  let grid_border = inflated(border, self.grid_border)
  let start : Aabb2 = if self.centring_from_grid {
    grid_border
  } else {
    { min: vec2(0.0, 0.0), max: size, }
  }
  let centring_marks = []
  if self.centring_mark is Some(reach) {
    let (cx, cy) = (size.x / 2.0, size.y / 2.0)
    let room = fmin(fmin(cx - lo.x, hi.x - cx), fmin(cy - lo.y, hi.y - cy))
    sheet_require(
      reach <= room,
      "a centring mark stops at the sheet's centre lines",
    )
    centring_marks.push((vec2(cx, start.min.y), vec2(cx, lo.y + reach)))
    centring_marks.push((vec2(cx, start.max.y), vec2(cx, hi.y - reach)))
    centring_marks.push((vec2(start.min.x, cy), vec2(lo.x + reach, cy)))
    centring_marks.push((vec2(start.max.x, cy), vec2(hi.x - reach, cy)))
  }
  let trimming_marks : Array[Aabb2] = []
  if self.trimming_mark is Some((length, width)) {
    sheet_require(
      length <= fmin(size.x, size.y) / 2.0,
      "a trimming mark is at most half the sheet's shorter side long",
    )
    let span = (far : Bool, side : Double, extent : Double) => {
      if far {
        (side - extent, side)
      } else {
        (0.0, extent)
      }
    }
    for corner in [(false, false), (true, false), (false, true), (true, true)] {
      for mark in [(length, width), (width, length)] {
        let (x0, x1) = span(corner.0, size.x, mark.0)
        let (y0, y1) = span(corner.1, size.y, mark.1)
        trimming_marks.push({ min: vec2(x0, y0), max: vec2(x1, y1), })
      }
    }
  }
  let label_sides = match (self.label_sides, paper.size) {
    (Some(sides), _) => sides
    (None, Standard("a4")) =>
      { top: true, bottom: false, left: false, right: true, }
    (None, _) => { top: true, bottom: true, left: true, right: true, }
  }
  {
    size,
    drawing_border: border,
    line: self.line,
    columns,
    rows,
    label_sides,
    zone_labels: self.zone_labels,
    size_label: paper.label(),
    grid_border,
    zone_cap: self.zone_cap,
    zone_min_cap: self.zone_min_cap,
    centring_marks,
    trimming_marks,
  }
}

///|
fn imax(a : Int32, b : Int32) -> Int32 {
  if a > b {
    a
  } else {
    b
  }
}

///|
/// The field edges from `lo` to `hi`, in rising order, for fields of `field` out from `centre`.
fn from_centre(
  lo : Double,
  hi : Double,
  centre : Double,
  field : Double,
) -> Array[Double] raise DrawingError {
  let (below, above) = (centre - lo, hi - centre)
  sheet_require(
    below > 1.0e-9 && above > 1.0e-9,
    "the sheet's centre lines cross the drawing border",
  )
  let n = fmax((fmax(below, above) / field).round(), 1.0)
  let count = (half : Double) => {
    fmin(n, ((half - 1.0e-9) / field).ceil()).to_int()
  }
  let edges = [lo]
  for j = count(below) - 1; j >= 1; j = j - 1 {
    edges.push(centre - j.to_double() * field)
  }
  edges.push(centre)
  for j in 1..<count(above) {
    edges.push(centre + j.to_double() * field)
  }
  edges.push(hi)
  edges
}

///|
fn equal_fields(lo : Double, hi : Double, n : Int32) -> Array[Double] {
  let step = (hi - lo) / n.to_double()
  let edges = Array::makei(n, i => lo + i.to_double() * step)
  edges.push(hi)
  edges
}

///|
/// The letters of the `i`th place in `alphabet`: A to Z, then AA, AB and on.
fn letters(i : Int32, alphabet : String) -> String {
  let mut out = ""
  let mut n = i + 1
  while n > 0 {
    n -= 1
    out = alphabet.get_char(n % alphabet.length()).unwrap_or('A').to_string() +
      out
    n = n / alphabet.length()
  }
  out
}

///|
/// The `i`th letter a drawing's views are named by: I, O and Q are skipped.
pub fn view_letter(i : Int32) -> String {
  letters(i, "ABCDEFGHJKLMNPRSTUVWXYZ")
}

///|
/// The width of the grid reference border and the fields' marks.
const GRID_LINE_MM : Double = 0.35

///|
/// One text the frame prints.
#derive(Eq, @debug.Debug)
pub struct FrameLabel {
  text : String
  /// The middle of the text's capital height, and its middle or its start along the line.
  at : Vec2
  cap : Double
  centred : Bool
}

///|
/// The texts the frame prints: the fields' numbers and letters, and the sheet's size.
pub fn SheetLayout::frame_labels(self : SheetLayout) -> Array[FrameLabel] {
  let out : Array[FrameLabel] = []
  if !self.zone_labels {
    return out
  }
  let clear = 0.4
  let (d, g) = (self.drawing_border, self.grid_border)
  let (inner, outer) = (self.line / 2.0, GRID_LINE_MM / 2.0)
  let strip = fmin(
      fmin(fmin(d.min.x - g.min.x, d.min.y - g.min.y), g.max.x - d.max.x),
      g.max.y - d.max.y,
    ) -
    inner -
    outer
  let cap = fmin(self.zone_cap, strip - 2.0 * clear)
  let side = self.label_sides
  let one = (on : Bool) => if on { 1 } else { 0 }
  let count = self.columns.length() * (one(side.top) + one(side.bottom)) +
    self.rows.length() * (one(side.left) + one(side.right))
  if cap >= self.zone_min_cap && count <= 200 {
    let mid = (a : Double, b : Double) => (a + b) / 2.0
    let put = (text : String, at : Vec2) => {
      out.push({ text, at, cap, centred: true, })
    }
    for column in self.columns {
      if column.to - column.from < cap * 1.2 {
        continue
      }
      let x = mid(column.from, column.to)
      if side.top {
        put(column.label, vec2(x, mid(d.max.y + inner, g.max.y - outer)))
      }
      if side.bottom {
        put(column.label, vec2(x, mid(g.min.y + outer, d.min.y - inner)))
      }
    }
    for row in self.rows {
      if row.to - row.from < cap * 1.2 {
        continue
      }
      let y = mid(row.from, row.to)
      if side.left {
        put(row.label, vec2(mid(g.min.x + outer, d.min.x - inner), y))
      }
      if side.right {
        put(row.label, vec2(mid(d.max.x + inner, g.max.x - outer), y))
      }
    }
  }
  let edge = if g.min.y < d.min.y { outer } else { inner }
  let room = g.min.y - edge
  if room >= 2.5 + 2.0 * clear && self.size_label != "" {
    out.push({
      text: self.size_label,
      at: vec2(d.min.x + 2.0, room / 2.0),
      cap: 2.5,
      centred: false,
    })
  }
  out
}

///|
/// A box's outline, anticlockwise from its lower-left corner.
fn rectangle(r : Aabb2) -> Array[Seg2] {
  let corners = [r.min, vec2(r.max.x, r.min.y), r.max, vec2(r.min.x, r.max.y)]
  Array::makei(4, i => Line(a=corners[i], b=corners[(i + 1) % 4]))
}

///|
/// What the drawing border draws, but for its labels: the border, the grid reference border with
/// the fields' marks, the centring marks and the trimming marks, each a group when it has any.
pub fn SheetLayout::paper(self : SheetLayout, object : UInt64) -> Array[Group] {
  let line = (a : Vec2, b : Vec2, width : Double) => {
    (Stroke(path=[Line(a~, b~)], closed=false, width~, pattern=None) : Item)
  }
  let outline = (r : Aabb2, width : Double) => {
    (Stroke(path=rectangle(r), closed=true, width~, pattern=None) : Item)
  }
  let (d, g) = (self.drawing_border, self.grid_border)
  let grid = []
  if !self.columns.is_empty() && g.min.x < d.min.x {
    grid.push(outline(g, GRID_LINE_MM))
    for i in 0..<(self.columns.length() - 1) {
      let x = self.columns[i].to
      grid.push(line(vec2(x, g.min.y), vec2(x, d.min.y), GRID_LINE_MM))
      grid.push(line(vec2(x, d.max.y), vec2(x, g.max.y), GRID_LINE_MM))
    }
    for i in 0..<(self.rows.length() - 1) {
      let y = self.rows[i].from
      grid.push(line(vec2(g.min.x, y), vec2(d.min.x, y), GRID_LINE_MM))
      grid.push(line(vec2(d.max.x, y), vec2(g.max.x, y), GRID_LINE_MM))
    }
  }
  let centring = self.centring_marks.map(m => line(m.0, m.1, self.line))
  let trimming = self.trimming_marks.map(r => (Fill([rectangle(r)]) : Item))
  [[outline(d, self.line)], grid, centring, trimming].filter_map(items => {
    if items.is_empty() {
      None
    } else {
      Some({ object, kind: DrawingBorder, items, })
    }
  })
}
