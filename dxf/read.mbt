// Ported from crates/io/src/dxf.rs and dxf/source_import.rs: a DXF file's entities as what a
// sketch can hold, in millimetres. Blocks are placed where they are inserted.

///|
/// What a file holds, and what of its top level is left out: DXF's names with how many of each,
/// by name.
pub struct Read {
  geoms : Array[Geom]
  left_out : Array[(String, Int32)]
}

///|
/// How deep blocks in blocks are followed.
const MAX_BLOCK_DEPTH : Int32 = 16

///|
/// The most entities, cells of an array and copied points that placing blocks may take: blocks
/// that only insert each other make nothing, but could go on for ever.
const MAX_WORK : Int32 = 4_000_000

///|
/// Rust's `trim`: every white space of Unicode.
let white : String = "\t\n\u{b}\u{c}\r \u{85}\u{a0}\u{1680}\u{2000}\u{2001}\u{2002}\u{2003}\u{2004}\u{2005}\u{2006}\u{2007}\u{2008}\u{2009}\u{200a}\u{2028}\u{2029}\u{202f}\u{205f}\u{3000}"

///|
fn trimmed(text : StringView) -> StringView {
  let n = text.length()
  if n == 0 {
    return text
  }
  let plain = (c : UInt16) => c > ' ' && c < '\u{85}'
  if plain(text[0]) && plain(text[n - 1]) {
    return text
  }
  text.trim(chars=white)
}

///|
/// A whole number as Rust reads an `i32`.
fn whole_number(text : StringView) -> Int32? {
  let n = text.length()
  let from = if n > 0 && text[0] is ('+' | '-') { 1 } else { 0 }
  if n == from || n - from > 4096 {
    return None
  }
  let mut v = 0L
  for i in from..<n {
    guard text[i] is ('0'..<='9') else { return None }
    v = v * 10L + (text[i].to_int() - '0'.to_int()).to_int64()
    if v > 2147483648L {
      return None
    }
  }
  let v = if text[0] == '-' { -v } else { v }
  if v > 2147483647L {
    None
  } else {
    Some(v.to_int())
  }
}

///|
/// A finite number, as Rust reads one. (`parse_double` takes underscores and hexadecimals too.)
pub fn number(text : StringView) -> Double? {
  let mut digit = false
  let mut before : UInt16 = ' '
  for i in 0..<text.length() {
    let c = text[i]
    match c {
      '0'..<='9' => digit = true
      '+' | '-' => if i > 0 && !(before is ('e' | 'E')) { return None }
      '.' => ()
      'e' | 'E' => if !digit { return None }
      _ => return None
    }
    before = c
  }
  if !digit {
    return None
  }
  let v = @string.parse_double(text) catch { _ => return None }
  if finite(v) {
    Some(v)
  } else {
    None
  }
}

///|
/// Millimetres in a unit of `$INSUNITS`; without one, the drawing is in millimetres.
fn unit_mm(code : Int32) -> Double? {
  let survey_foot = 1200000.0 / 3937.0
  match code {
    0 | 4 => Some(1.0)
    1 => Some(25.4)
    2 => Some(304.8)
    3 => Some(1609344.0)
    5 => Some(10.0)
    6 => Some(1000.0)
    7 => Some(1.0e6)
    8 => Some(25.4e-6)
    9 => Some(0.0254)
    10 => Some(914.4)
    11 => Some(1.0e-7)
    12 => Some(1.0e-6)
    13 => Some(1.0e-3)
    14 => Some(100.0)
    15 => Some(1.0e4)
    16 => Some(1.0e5)
    17 => Some(1.0e12)
    18 => Some(149597870700000.0)
    19 => Some(9.4607304725808e18)
    20 => Some(3.085677581491367e19)
    21 => Some(survey_foot)
    22 => Some(survey_foot / 12.0)
    23 => Some(survey_foot * 3.0)
    24 => Some(survey_foot * 5280.0)
    _ => None
  }
}

///|
/// The group codes and values of a file, two lines each.
fn groups(text : String) -> Array[(Int32, StringView)] raise DxfError {
  if text.length() > MAX_BYTES {
    raise Invalid("the DXF file is too large")
  }
  if text.has_prefix("AutoCAD Binary DXF") {
    raise Invalid(
      "a binary DXF is read from its file, not as text: give its path",
    )
  }
  if text.has_prefix("AC1") {
    raise Invalid(
      "this is a DWG file, not a DXF: save the drawing as ASCII DXF and insert that",
    )
  }
  let out = []
  let n = text.length()
  let mut at = 0
  let line = () => {
    if at >= n {
      return None
    }
    let from = at
    while at < n && text[at] != '\n' {
      at += 1
    }
    let ended = at < n
    let to = if ended && at > from && text[at - 1] == '\r' {
      at - 1
    } else {
      at
    }
    at += 1
    Some(text[from:to])
  }
  while line() is Some(code) && line() is Some(value) {
    guard whole_number(trimmed(code)) is Some(code) else { continue }
    out.push((code, if code is (1 | 3) { value } else { trimmed(value) }))
  }
  out
}

///|
/// A record of a section: its numbers and its texts, in order.
priv struct Record {
  kind : StringView
  numbers : Array[(Int32, Double)]
  texts : Array[(Int32, StringView)]
}

///|
fn Record::get(self : Record, code : Int32) -> Double? {
  for f in self.numbers {
    if f.0 == code {
      return Some(f.1)
    }
  }
  None
}

///|
fn Record::text(self : Record, code : Int32) -> StringView? {
  for t in self.texts {
    if t.0 == code {
      return Some(trimmed(t.1))
    }
  }
  None
}

///|
/// Whether a bit of the record's flags (group 70) is set.
fn Record::flag(self : Record, bits : Int64) -> Bool {
  self.get(70) is Some(v) && (v.to_int64() & bits) != 0L
}

///|
/// The one number of a group; `None` when it isn't there, raises when it's there twice or is no
/// number.
fn Record::only(self : Record, code : Int32) -> Double? raise DxfError {
  let mut found = None
  for f in self.numbers {
    if f.0 == code {
      if found is Some(_) {
        raise Invalid("duplicate layered DXF group \{code}")
      }
      found = Some(f.1)
    }
  }
  if self.texts.iter().any(t => t.0 == code) {
    raise Invalid("invalid layered DXF group \{code}")
  }
  found
}

///|
/// Whether the record's X axis runs along -X: its normal is -Z, for which DXF's rule for
/// the axes gives -X and +Y. Circles, arcs, polylines and insertions are drawn on those.
fn Record::reversed(self : Record) -> Bool {
  (self.only(210) is (None | Some(0.0)) &&
  self.only(220) is (None | Some(0.0)) &&
  self.only(230) is Some(-1.0)) catch {
    _ => false
  }
}

///|
/// The records from after `start` to the end of the section.
fn section(
  groups : Array[(Int32, StringView)],
  start : Int32,
) -> Array[Record] raise DxfError {
  let out : Array[Record] = []
  for i in (start + 1)..<groups.length() {
    let (code, value) = groups[i]
    if code == 0 {
      if value is ("ENDSEC" | "EOF") {
        break
      }
      if out.length() >= MAX_ENTITIES {
        raise Invalid(
          "the drawing has more than \{MAX_ENTITIES} entities: simplify it in its own program, or split it across files",
        )
      }
      out.push({ kind: value, numbers: [], texts: [], })
      continue
    }
    guard out.last() is Some(record) else { continue }
    if code is (10..<=61 | 63..<=99 | 140..<=147 | 210..<=239) &&
      number(value) is Some(v) &&
      v.abs() < 1.0e12 {
      record.numbers.push((code, v))
    } else {
      record.texts.push((code, value))
    }
  }
  out
}

///|
/// An entity as the file has it, in millimetres.
priv enum Drawn {
  LeftOut(String)
  Insert(Insertion)
  /// What it draws, alone.
  One(Geom)
  Polyline(vertices~ : Array[Vertex], closed~ : Bool)
  Ellipse(
    c~ : Vec2,
    major~ : Vec2,
    a~ : Double,
    ratio~ : Double,
    t0~ : Double,
    t1~ : Double,
  )
  Spline(
    degree~ : Double,
    knots~ : Array[Double],
    controls~ : Array[Vec2],
    fit~ : Array[Vec2],
    weights~ : Array[Double],
  )
}

///|
/// A block placed, or an array of it.
priv struct Insertion {
  block : String
  at : Vec2
  scale : Vec2
  angle : Double
  columns : Int32
  rows : Int32
  column_spacing : Double
  row_spacing : Double
}

///|
/// A block by its base point and what is in it.
priv struct Block {
  base : Vec2
  entities : Array[Drawn]
}

///|
/// What reading the file has cost so far.
priv struct Work {
  mut done : Int32
}

///|
fn Work::visit(self : Work, count : Int32) -> Unit raise DxfError {
  if count > MAX_WORK - self.done {
    raise Invalid("the drawing is too complex")
  }
  self.done += count
}

///|
/// Millimetres in the drawing's unit.
fn drawing_unit(groups : Array[(Int32, StringView)]) -> Double {
  match groups.search_by(g => g.0 == 9 && g.1 == "$INSUNITS") {
    Some(i) if i + 1 < groups.length() &&
      whole_number(groups[i + 1].1) is Some(code) =>
      unit_mm(code).unwrap_or(1.0)
    _ => 1.0
  }
}

///|
/// The things a sketch takes from a DXF file. A long spline is cut into pieces that each fit
/// one of a sketch, or thinned when `split_long` is false.
pub fn read(text : String, split_long~ : Bool = true) -> Read raise DxfError {
  let groups = groups(text)
  let place = (code : Int32, name : String) => {
    groups.search_by(g => g.0 == code && g.1 == name)
  }
  let k = drawing_unit(groups)
  guard place(2, "ENTITIES") is Some(start) else {
    raise Invalid("no ENTITIES section")
  }
  let work : Work = { done: 0, }
  let blocks : Map[String, Block] = Map([])
  if place(2, "BLOCKS") is Some(at) {
    let mut current : (String, Vec2, Array[Record])? = None
    for record in section(groups, at) {
      match record.kind {
        "BLOCK" => {
          let base = vec2(
            record.get(10).unwrap_or(0.0) * k,
            record.get(20).unwrap_or(0.0) * k,
          )
          current = Some((record.text(2).unwrap_or("").to_owned(), base, []))
        }
        "ENDBLK" => {
          if current is Some((name, base, list)) {
            let entities = entities(list, k, work)
            if !base.is_finite() {
              raise Invalid("invalid DXF source block")
            }
            // The last block of a name counts.
            blocks[name] = { base, entities, }
          }
          current = None
        }
        _ => if current is Some((_, _, list)) { list.push(record) }
      }
    }
  }
  let top = entities(section(groups, start), k, work)
  let geoms = []
  project(top, blocks, 0, geoms, work, split_long)
  let left_out : Map[String, Int32] = Map([])
  for entity in top {
    if entity is LeftOut(kind) {
      left_out[kind] = left_out.get(kind).unwrap_or(0) + 1
    }
  }
  let left_out = left_out.to_array()
  left_out.sort_by((a, b) => a.0.lexical_compare(b.0))
  { geoms, left_out, }
}

///|
/// Whether an arc from `a0` to `a1` degrees goes round a whole number of times, but for
/// rounding: some programs write a circle so.
fn whole_turns(a0 : Double, a1 : Double) -> Bool {
  let sweep = (a1 - a0).abs()
  sweep >= 180.0 &&
  (sweep - 360.0 * (sweep / 360.0 + 0.5).floor()).abs() <= 1.0e-13 * sweep
}

///|
/// A text's angle in degrees: TEXT has it in degrees, MTEXT in radians or as the direction of
/// its lines, whichever comes later.
fn text_angle(record : Record) -> Double {
  let long = record.kind == "MTEXT"
  let turned = record.get(50).map(r => if long { r * (180.0 / PI) } else { r })
  guard long &&
    record.get(11) is Some(x) &&
    record.get(21) is Some(y) &&
    (x != 0.0 || y != 0.0) else {
    return turned.unwrap_or(0.0)
  }
  let place = (code : Int32) => {
    record.numbers.search_by(f => f.0 == code).unwrap_or(-1)
  }
  match turned {
    Some(angle) if place(50) > place(11) => angle
    _ => vec2(x, y).angle() * (180.0 / PI)
  }
}

///|
/// A text's value: an MTEXT's is in chunks.
fn text_value(record : Record) -> String? {
  guard record.texts.search_by(t => t.0 == 1) is Some(tail) else { return None }
  let long = record.kind == "MTEXT"
  let out = StringBuilder()
  for i in 0..<=tail {
    let (code, part) = record.texts[i]
    if code == 1 || (long && code == 3) {
      out.write_view(part)
    }
  }
  Some(out.to_string())
}

///|
fn entities(
  records : Array[Record],
  k : Double,
  work : Work,
) -> Array[Drawn] raise DxfError {
  let out = []
  let pt = (x : Double, y : Double) => vec2(x * k, y * k)
  let mut i = 0
  while i < records.length() {
    let e = records[i]
    i += 1
    if e.get(67) is Some(v) && v != 0.0 {
      // It is on a sheet, not in the drawing.
      out.push(LeftOut(e.kind.to_owned()))
      continue
    }
    let side = if e.reversed() { -1.0 } else { 1.0 }
    let radians = (degrees : Double) => degrees * (PI / 180.0)
    let made : Drawn? = match e.kind {
      "INSERT" => {
        let or = (code : Int32, otherwise : Double) => {
          e.get(code).unwrap_or(otherwise)
        }
        let count = (code : Int32) => {
          fmin(fmax(or(code, 1.0), 1.0), 10000.0).to_int()
        }
        Some(
          Drawn::Insert({
            block: e.text(2).unwrap_or("").to_owned(),
            at: pt(side * or(10, 0.0), or(20, 0.0)),
            scale: vec2(side * or(41, 1.0), or(42, 1.0)),
            angle: radians(side * or(50, 0.0)),
            columns: count(70),
            rows: count(71),
            column_spacing: side * or(44, 0.0) * k,
            row_spacing: or(45, 0.0) * k,
          }),
        )
      }
      "LINE" =>
        if (e.get(10), e.get(20), e.get(11), e.get(21))
          is (Some(x), Some(y), Some(a), Some(b)) {
          Some(One(Geom::Line(pt(x, y), pt(a, b))))
        } else {
          None
        }
      "POINT" =>
        if (e.get(10), e.get(20)) is (Some(x), Some(y)) {
          Some(One(Geom::Point(pt(x, y))))
        } else {
          None
        }
      "CIRCLE" =>
        if (e.get(10), e.get(20), e.get(40)) is (Some(x), Some(y), Some(r)) {
          Some(One(Geom::Circle(pt(if side < 0.0 { -x } else { x }, y), r * k)))
        } else {
          None
        }
      "ARC" =>
        if (e.get(10), e.get(20), e.get(40), e.get(50), e.get(51))
          is (Some(x), Some(y), Some(r), Some(a0), Some(a1)) {
          let c = pt(if side < 0.0 { -x } else { x }, y)
          let r = r * k
          if whole_turns(a0, a1) {
            Some(One(Geom::Circle(c, r)))
          } else {
            // Mirrored, the arc runs from 180° - a1 to 180° - a0.
            let (a0, a1) = if side < 0.0 {
              (rem_euclid(180.0 - a1, 360.0), rem_euclid(180.0 - a0, 360.0))
            } else {
              (a0, a1)
            }
            let on = (degrees : Double) => {
              c + from_angle(radians(degrees)).scale(r)
            }
            Some(One(Geom::Arc(c~, a=on(a0), b=on(a1))))
          }
        } else {
          None
        }
      "LWPOLYLINE" => {
        let ys = e.numbers.iter().filter(f => f.0 == 20).map(f => f.1).collect()
        work.visit(ys.length())
        let vertices : Array[Vertex] = []
        let mut index = 0
        for f in e.numbers {
          if f.0 == 10 {
            if index < ys.length() {
              vertices.push({ at: pt(side * f.1, ys[index]), bulge: 0.0, })
            }
            index += 1
          } else if f.0 == 42 && vertices.last() is Some(last) {
            vertices[vertices.length() - 1] = {
              at: last.at,
              bulge: side * f.1,
            }
          }
        }
        work.visit(vertices.length())
        Some(Drawn::Polyline(vertices~, closed=e.flag(1L)))
      }
      "POLYLINE" => {
        // A mesh's vertices aren't the corners of a line, and a fitted curve keeps the
        // points of its frame beside its own.
        let mesh = e.flag(16L | 64L)
        let side = if e.flag(8L) { 1.0 } else { side }
        let vertices : Array[Vertex] = []
        while i < records.length() && records[i].kind == "VERTEX" {
          let v = records[i]
          i += 1
          if !mesh &&
            !v.flag(16L) &&
            (v.get(10), v.get(20)) is (Some(x), Some(y)) {
            work.visit(1)
            vertices.push({
              at: pt(side * x, y),
              bulge: side * v.get(42).unwrap_or(0.0),
            })
          }
        }
        if i < records.length() && records[i].kind == "SEQEND" {
          i += 1
        }
        if mesh {
          None
        } else {
          Some(Drawn::Polyline(vertices~, closed=e.flag(1L)))
        }
      }
      "ELLIPSE" =>
        if (e.get(10), e.get(20), e.get(11), e.get(21), e.get(40))
          is (Some(x), Some(y), Some(mx), Some(my), Some(ratio)) {
          let t0 = e.get(41).unwrap_or(0.0)
          let t1 = e.get(42).unwrap_or(TAU)
          // The parameters run about the normal, the axes are the drawing's.
          let (t0, t1) = if side < 0.0 { (-t1, -t0) } else { (t0, t1) }
          Some(
            Drawn::Ellipse(
              c=pt(x, y),
              major=vec2(mx, my).scale(k),
              a=vec2(mx, my).len() * k,
              ratio~,
              t0~,
              t1~,
            ),
          )
        } else {
          None
        }
      "SPLINE" => {
        let numbers = (code : Int32) => {
          let found = e.numbers
            .iter()
            .filter(f => f.0 == code)
            .map(f => f.1)
            .collect()
          work.visit(found.length())
          found
        }
        let points = (x : Int32, y : Int32) => {
          let xs = e.numbers
            .iter()
            .filter(f => f.0 == x)
            .map(f => f.1)
            .collect()
          let ys = e.numbers
            .iter()
            .filter(f => f.0 == y)
            .map(f => f.1)
            .collect()
          if xs.length() != ys.length() {
            return []
          }
          work.visit(xs.length())
          xs.mapi((i, x) => pt(x, ys[i]))
        }
        Some(
          Drawn::Spline(
            degree=e.get(71).unwrap_or(3.0),
            knots=numbers(40),
            controls=points(10, 20),
            fit=points(11, 21),
            weights=numbers(41),
          ),
        )
      }
      "TEXT" | "MTEXT" =>
        if (e.get(10), e.get(20), e.get(40), text_value(e))
          is (Some(x), Some(y), Some(height), Some(raw)) {
          let raw = trimmed(raw).to_owned()
          work.visit(raw.length())
          let read = if e.kind == "MTEXT" { mtext(raw) } else { None }
          Some(
            One(
              Geom::Text(
                text=read.unwrap_or(raw.replace_all(old="\\P", new="\n")),
                at=pt(x, y),
                height=height * k,
                angle=radians(text_angle(e)),
              ),
            ),
          )
        } else {
          None
        }
      _ => None
    }
    out.push(made.unwrap_or(LeftOut(e.kind.to_owned())))
  }
  out
}

///|
fn put(out : Array[Geom], geom : Geom) -> Unit raise DxfError {
  if out.length() >= MAX_ENTITIES {
    raise Invalid("the drawing is too complex")
  }
  out.push(geom)
}

///|
/// Draw the entities, the blocks they insert too.
fn project(
  entities : Array[Drawn],
  blocks : Map[String, Block],
  depth : Int32,
  out : Array[Geom],
  work : Work,
  split_long : Bool,
) -> Unit raise DxfError {
  for entity in entities {
    work.visit(1)
    match entity {
      LeftOut(_) => ()
      One(Text(text~, ..) as geom) => {
        work.visit(text.length())
        put(out, geom)
      }
      One(geom) => put(out, geom)
      Insert(placed) => {
        guard blocks.get(placed.block) is Some(block) && depth < MAX_BLOCK_DEPTH else {
          continue
        }
        let inner = []
        project(block.entities, blocks, depth + 1, inner, work, split_long)
        if !inner.is_empty() {
          insert(placed, block, inner, out, work)
        }
      }
      Polyline(vertices~, closed~) => {
        let n = vertices.length()
        let count = if closed || n == 0 { n } else { n - 1 }
        work.visit(count)
        for i in 0..<count {
          let (a, b) = (vertices[i], vertices[(i + 1) % n])
          if a.at.dist(b.at) < 1.0e-12 {
            continue
          }
          if bulged(a.at, b.at, a.bulge) is Some(geom) {
            put(out, geom)
          }
        }
      }
      Ellipse(c~, major~, a~, ratio~, t0~, t1~) =>
        ellipse(out, c, major, a, ratio, t0, t1)
      Spline(degree~, knots~, controls~, fit~, weights~) =>
        match
          knotted(
            degree,
            controls,
            knots,
            weights,
            fit.length() < 2,
            split_long,
            work,
          ) {
          Some(pieces) =>
            for piece in pieces {
              put(out, piece)
            }
          None =>
            if fit.length() >= 2 {
              work.visit(fit.length())
              put(out, Geom::Spline(points=fit, control=false, degree=3))
            } else if controls.length() >= 2 {
              work.visit(controls.length())
              let degree = fmin(
                fmax(degree, 1.0),
                @values.MAX_BEZIER_DEGREE.to_double(),
              ).to_int()
              put(out, Geom::Spline(points=controls, control=true, degree~))
            }
        }
    }
  }
}

///|
/// A whole ellipse, or a part of one as conics of at most a quarter turn.
fn ellipse(
  out : Array[Geom],
  c : Vec2,
  major : Vec2,
  a : Double,
  ratio : Double,
  t0 : Double,
  t1 : Double,
) -> Unit raise DxfError {
  let major = c + major
  let sweep = rem_euclid(t1 - t0, TAU)
  if sweep < 1.0e-9 || TAU - sweep < 1.0e-9 {
    put(out, Geom::Ellipse(c~, major~, minor=a * ratio))
    return
  }
  let axis = major - c
  let over = fmax(a, 1.0e-12)
  let u = vec2(axis.x / over, axis.y / over)
  let v = u.perp().scale(a * ratio)
  let at = (t : Double) => c + u.scale(a * @det.cos(t)) + v.scale(@det.sin(t))
  let pieces = fmin(fmax((sweep / (PI / 2.0) - 1.0e-9).ceil(), 1.0), 4.0)
  let step = sweep / pieces
  let w = @det.cos(step / 2.0)
  for j in 0..<pieces.to_int() {
    let from = t0 + step * j.to_double()
    let to = t0 + step * (j + 1).to_double()
    let middle = (from + to) / 2.0
    let off = u.scale(a * @det.cos(middle)) + v.scale(@det.sin(middle))
    let apex = c + vec2(off.x / w, off.y / w)
    put(out, Geom::Conic(a=at(from), apex~, b=at(to), rho=w / (1.0 + w)))
  }
}

///|
/// Put a block's things where it is inserted, once for each cell of its array.
fn insert(
  placed : Insertion,
  block : Block,
  inner : Array[Geom],
  out : Array[Geom],
  work : Work,
) -> Unit raise DxfError {
  let too_complex : DxfError = Invalid("the drawing is too complex")
  let cells = placed.columns * placed.rows
  if cells > MAX_ENTITIES ||
    cells.to_int64() * inner.length().to_int64() >
    (MAX_ENTITIES - out.length()).to_int64() {
    raise too_complex
  }
  work.visit(cells)
  let place = (at : Vec2) => {
    Affine::insert(at, block.base, placed.scale, placed.angle)
  }
  // What the cells copy is counted before the first one is.
  let first = place(placed.at)
  let copied = inner.fold(init=0L, (n, g) => n + first.copies(g).to_int64())
  if copied * cells.to_int64() > (MAX_WORK - work.done).to_int64() {
    raise Invalid(
      "the drawing is too complex: INSERT copied payload exceeds work budget",
    )
  }
  let along = from_angle(placed.angle)
  for r in 0..<placed.rows {
    for c in 0..<placed.columns {
      let off = along.scale(placed.column_spacing * c.to_double()) +
        along.perp().scale(placed.row_spacing * r.to_double())
      let to = place(placed.at + off)
      for g in inner {
        put(out, to.apply(g, work))
      }
    }
  }
}

///|
/// p ↦ m·p + t.
priv struct Affine {
  m : (Double, Double, Double, Double)
  t : Vec2
}

///|
/// A block with its base point at `at`, scaled, then turned.
fn Affine::insert(
  at : Vec2,
  base : Vec2,
  scale : Vec2,
  angle : Double,
) -> Affine {
  let (s, c) = @det.sin_cos(angle)
  let m = (c * scale.x, -s * scale.y, s * scale.x, c * scale.y)
  let moved : Affine = { m, t: vec2(0.0, 0.0), }
  { m, t: at - moved.turned(base), }
}

///|
/// A direction, without the move.
fn Affine::turned(self : Affine, v : Vec2) -> Vec2 {
  let (a, b, c, d) = self.m
  vec2(a * v.x + b * v.y, c * v.x + d * v.y)
}

///|
fn Affine::point(self : Affine, p : Vec2) -> Vec2 {
  self.turned(p) + self.t
}

///|
/// The scale, when it is the same in every direction.
fn Affine::uniform(self : Affine) -> Double? {
  let a = self.turned(vec2(1.0, 0.0))
  let b = self.turned(vec2(0.0, 1.0))
  let (la, lb) = (a.len(), b.len())
  if (la - lb).abs() <= 1.0e-9 * fmax(la, lb) &&
    a.dot(b).abs() <= 1.0e-9 * la * lb {
    Some(la)
  } else {
    None
  }
}

///|
/// How much of a thing's list is copied when it is placed.
fn Affine::copies(self : Affine, g : Geom) -> Int32 {
  match g {
    Spline(points~, ..) => points.length()
    Nurbs(points~, knots~, weights~, ..) =>
      points.length() + knots.length() + weights.length()
    Text(text~, ..) => text.length()
    Arc(..) | Ellipse(..) if self.uniform() is None => 33
    _ => 0
  }
}

///|
/// A curve as a spline through 32 even steps of it.
fn Affine::sampled(
  self : Affine,
  f : (Double) -> Vec2,
  closed : Bool,
  work : Work,
) -> Geom raise DxfError {
  work.visit(33)
  let points = Array::makei(33, j => self.point(f(j.to_double() / 32.0)))
  if closed {
    points[32] = points[0]
  }
  Spline(points~, control=false, degree=3)
}

///|
fn Affine::apply(self : Affine, g : Geom, work : Work) -> Geom raise DxfError {
  let (a, b, c, d) = self.m
  let flip = a * d - b * c < 0.0
  let all = (points : Array[Vec2]) => {
    work.visit(points.length())
    points.map(p => self.point(p))
  }
  match g {
    Point(p) => Point(self.point(p))
    Line(a, b) => Line(self.point(a), self.point(b))
    Circle(c, r) =>
      match self.uniform() {
        Some(s) => Circle(self.point(c), r * s)
        None => {
          // The scaled axes are the ellipse's: the scale comes before the turn.
          let u = self.turned(vec2(r, 0.0))
          let w = self.turned(vec2(0.0, r))
          let (major, minor) = if u.len() >= w.len() { (u, w) } else { (w, u) }
          let c = self.point(c)
          Ellipse(c~, major=c + major, minor=minor.len())
        }
      }
    Arc(c~, a~, b~) =>
      match self.uniform() {
        Some(_) if flip =>
          Arc(c=self.point(c), a=self.point(b), b=self.point(a))
        Some(_) => Arc(c=self.point(c), a=self.point(a), b=self.point(b))
        None => {
          let r = (a - c).len()
          let a0 = (a - c).angle()
          let mut sweep = (b - c).angle() - a0
          while sweep <= 0.0 {
            sweep += TAU
          }
          self.sampled(
            t => c + from_angle(a0 + sweep * t).scale(r),
            false,
            work,
          )
        }
      }
    Ellipse(c~, major~, minor~) => {
      let u = major - c
      let w = u.perp().scale(minor / fmax(u.len(), 1.0e-300))
      match self.uniform() {
        Some(s) =>
          Ellipse(c=self.point(c), major=self.point(major), minor=minor * s)
        None =>
          self.sampled(
            t => {
              let t = t * TAU
              c + u.scale(@det.cos(t)) + w.scale(@det.sin(t))
            },
            true,
            work,
          )
      }
    }
    Spline(points~, control~, degree~) =>
      Spline(points=all(points), control~, degree~)
    Nurbs(points~, degree~, knots~, weights~) =>
      Nurbs(points=all(points), degree~, knots~, weights~)
    Conic(a~, apex~, b~, rho~) =>
      Conic(a=self.point(a), apex=self.point(apex), b=self.point(b), rho~)
    Text(text~, at~, height~, angle~) => {
      work.visit(text.length())
      let along = self.turned(from_angle(angle))
      let up = self.turned(from_angle(angle).perp())
      Text(
        text~,
        at=self.point(at),
        height=height * up.len(),
        angle=along.angle(),
      )
    }
  }
}

///|
/// Whether the knots are evenly spaced.
fn evenly(knots : ArrayView[Double]) -> Bool {
  let spans = knots.length() - 1
  let lo = knots[0]
  let size = knots[spans] - lo
  for i, k in knots {
    if !((k - (lo + size * i.to_double() / spans.to_double())).abs() <=
      1.0e-9 * size) {
      return false
    }
  }
  true
}

///|
fn rises(knots : Array[Double]) -> Bool {
  for i in 1..<knots.length() {
    if !(knots[i - 1] <= knots[i]) {
      return false
    }
  }
  true
}

///|
/// A SPLINE's controls, knots and weights as the curve they are: one `Nurbs` for each piece,
/// clamped at its ends, cut where a knot repeats more than the degree and where a piece would
/// have more points than a sketch's spline. `None` when the curve is the one a sketch draws over
/// the points anyway, or when the knots or the weights are no spline's.
fn knotted(
  degree : Double,
  controls : Array[Vec2],
  knots : Array[Double],
  weights : Array[Double],
  no_fit : Bool,
  split_long : Bool,
  work : Work,
) -> Array[Geom]? {
  let n = controls.length()
  guard degree >= 1.0 &&
    degree <= @values.MAX_BEZIER_DEGREE.to_double() &&
    degree == degree.floor() else {
    return None
  }
  let p = degree.to_int()
  let cap = @sketch.MAX_SPLINE_POINTS
  if n <= p {
    return None
  }
  let mut weights = weights
  let valid = knots.length() == n + p + 1 && rises(knots) && knots[n] > knots[p]
  let knots = if valid {
    if !(weights.is_empty() || weights.length() == n) ||
      !weights.iter().all(w => w > 0.0) {
      return None
    }
    knots
  } else if split_long && n > cap && no_fit {
    // The knots a sketch gives these points, which it draws without weights.
    work.visit(n + p + 1) catch {
      _ => return None
    }
    weights = []
    Array::makei(n + p + 1, i => {
      if i <= p {
        0.0
      } else if i >= n {
        1.0
      } else {
        (i - p).to_double() / (n - p).to_double()
      }
    })
  } else {
    return None
  }
  let most = weights.fold(init=0.0, fmax)
  let least = weights.fold(init=@double.infinity, fmin)
  let rational = !weights.is_empty() && most - least > 1.0e-12 * most
  let (lo, hi) = (knots[p], knots[n])
  if !(hi > lo) || (hi - lo).is_inf() {
    return None
  }
  let uniform = knots[:p + 1].iter().all(k => k == lo) &&
    knots[n:].iter().all(k => k == hi) &&
    evenly(knots[p:n + 1])
  if uniform && !rational && (n <= cap || !split_long || !no_fit) {
    return None
  }
  try {
    work.visit(knots.length() + n)
    let points = controls.mapi((i, q) => {
      @geom.HPoint::weighted(
        @values.vec3(q.x, q.y, 0.0),
        if rational {
          weights[i]
        } else {
          1.0
        },
      )
    })
    // A piece has p + 1 points and one more for each knot inside it.
    let inside_most = if split_long { cap - (p + 1) } else { @int.MAX_VALUE }
    let cuts = [lo]
    let mut i = p + 1
    let mut inside = 0
    while i < n {
      let mut run = 1
      while i + run < knots.length() && knots[i + run] == knots[i] {
        run += 1
      }
      if knots[i] > lo && knots[i] < hi {
        if run > p || inside + run > inside_most {
          cuts.push(knots[i])
          inside = 0
        } else {
          inside += run
        }
      }
      i += run
    }
    cuts.push(hi)
    let pieces = []
    for i in 1..<cuts.length() {
      let (own, held) = @nurbs.segment(p, knots, points, cuts[i - 1], cuts[i])
      work.visit(held.length())
      let points = []
      for h in held {
        guard h.project() is Some(q) && q.is_finite() else { return None }
        points.push(vec2(q.x, q.y))
      }
      pieces.push(
        Geom::Nurbs(
          points~,
          degree=p,
          knots=own,
          weights=if rational { held.map(h => h.w) } else { [] },
        ),
      )
    }
    Some(pieces)
  } catch {
    _ => None
  }
}
