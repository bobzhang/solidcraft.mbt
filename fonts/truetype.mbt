// Reads TrueType fonts for text on paper: which glyph a character has, how far it advances and
// its outline, with the rules crates/sketch/src/text.rs draws by. The original reads fonts with
// the crate ttf-parser; this is written from the format's description. Fonts with other outlines
// (CFF), variations and collections aren't read.

///|
/// Raised for a file that is no font this reads. It shows as its message.
pub(all) suberror FontError {
  BadFont(String)
}

///|
pub impl Show for FontError with fn output(self, logger) {
  let BadFont(why) = self
  logger.write_string("font: \{why}")
}

///|
/// The largest font file.
const MAX_FONT_BYTES : Int32 = 64 << 20

///|
/// The most pieces a glyph's outline may have.
const MAX_GLYPH_PIECES : Int32 = 4096

///|
/// How deep a glyph made of other glyphs may go.
const MAX_DEPTH : Int32 = 32

///|
/// One table of the file.
priv struct Table {
  start : Int32
  length : Int32
}

///|
/// A font.
pub struct Font {
  units_per_em : Int32
  glyph_count : Int32
  /// How high a capital stands, in font units.
  cap_height : Double
  ascender : Int32
  descender : Int32
  line_gap : Int32
  priv bytes : Bytes
  priv tables : Map[String, Table]
  priv long_offsets : Bool
  priv advances : Int32
  /// The starts of the maps from characters to glyphs, in the file's order.
  priv maps : Array[Int32]
  priv outlines : Map[Int32, Array[Array[@values.Seg2]]]
}

///|
fn u8(bytes : Bytes, at : Int32) -> Int32? {
  bytes.get(at).map(b => b.to_int())
}

///|
fn u16(bytes : Bytes, at : Int32) -> Int32? {
  guard at >= 0 && at < bytes.length() - 1 else { return None }
  Some((bytes[at].to_int() << 8) | bytes[at + 1].to_int())
}

///|
fn i16(bytes : Bytes, at : Int32) -> Int32? {
  u16(bytes, at).map(signed)
}

///|
fn signed(n : Int32) -> Int32 {
  if n >= 0x8000 {
    n - 0x10000
  } else {
    n
  }
}

///|
/// 32 bits, when they fit the numbers used here.
fn u32(bytes : Bytes, at : Int32) -> Int32? {
  guard u16(bytes, at) is Some(high) && u16(bytes, at + 2) is Some(low) else {
    return None
  }
  if high >= 0x8000 {
    None
  } else {
    Some((high << 16) | low)
  }
}

///|
/// Reads a font file.
pub fn Font::parse(bytes : Bytes) -> Font raise FontError {
  let bad = (why : String) => BadFont(why)
  guard bytes.length() <= MAX_FONT_BYTES else {
    raise bad("the file is too large")
  }
  guard (u16(bytes, 0), u16(bytes, 2))
    is ((Some(1), Some(0)) | (Some(0x7472), Some(0x7565))) else {
    raise bad("it is no TrueType font")
  }
  let tables : Map[String, Table] = Map([])
  for i in 0..<u16(bytes, 4).unwrap_or(0) {
    let at = 12 + 16 * i
    guard u32(bytes, at + 8) is Some(start) &&
      u32(bytes, at + 12) is Some(length) &&
      length <= bytes.length() &&
      start <= bytes.length() - length else {
      raise bad("a table lies outside the file")
    }
    let name = StringBuilder()
    for k in 0..<4 {
      name.write_char(bytes[at + k].to_char())
    }
    tables[name.to_string()] = { start, length, }
  }
  let field = (table : String, at : Int32) => {
    match tables.get(table) {
      Some(t) if at + 2 <= t.length => i16(bytes, t.start + at)
      _ => None
    }
  }
  guard field("head", 18) is Some(units_per_em) &&
    units_per_em >= 16 &&
    units_per_em <= 16384 &&
    field("head", 50) is Some(offsets) &&
    field("maxp", 4) is Some(count) &&
    field("hhea", 4) is Some(ascender) &&
    field("hhea", 6) is Some(descender) &&
    field("hhea", 8) is Some(line_gap) &&
    field("hhea", 34) is Some(advances) &&
    tables.contains("hmtx") &&
    tables.contains("loca") &&
    tables.contains("glyf") else {
    raise bad("a table it needs is missing")
  }
  let glyph_count = count & 0xFFFF
  let maps = []
  if tables.get("cmap") is Some(cmap) {
    for i in 0..<u16(bytes, cmap.start + 2).unwrap_or(0) {
      let at = cmap.start + 4 + 8 * i
      if (u16(bytes, at), u16(bytes, at + 2))
        is ((Some(0), _) | (Some(3), Some(1 | 10))) &&
        u32(bytes, at + 4) is Some(offset) &&
        offset < cmap.length {
        maps.push(cmap.start + offset)
      }
    }
  }
  // The heights OS/2 gives, when it says they are the ones to use, or hhea gives none.
  let version = field("OS/2", 0).unwrap_or(0)
  let typographic = version >= 4 && (field("OS/2", 62).unwrap_or(0) & 0x80) != 0
  let height = (own : Int32, typo : Int32, win : Int32, sign : Int32) => {
    if typographic {
      field("OS/2", typo).unwrap_or(own)
    } else if own != 0 {
      own
    } else {
      match field("OS/2", typo) {
        Some(n) if n != 0 => n
        _ => field("OS/2", win).unwrap_or(0) * sign
      }
    }
  }
  let font = {
    units_per_em,
    glyph_count,
    cap_height: 0.0,
    ascender: height(ascender, 68, 74, 1),
    descender: height(descender, 70, 76, -1),
    line_gap: if typographic || ascender == 0 || descender == 0 {
      field("OS/2", 72).unwrap_or(line_gap)
    } else {
      line_gap
    },
    bytes,
    tables,
    long_offsets: offsets != 0,
    advances: advances & 0xFFFF,
    maps,
    outlines: Map([]),
  }
  let own = if version >= 2 { field("OS/2", 88).unwrap_or(0) } else { 0 }
  let cap_height = if own > 0 {
    own.to_double()
  } else {
    match font.glyph('H') {
      Some(h) if font.top(h) is Some(top) && top > 0 => top.to_double()
      _ => units_per_em.to_double() * 0.7
    }
  }
  { ..font, cap_height, }
}

///|
/// The glyph of a character; none when the font lacks it.
pub fn Font::glyph(self : Font, char : Char) -> Int32? {
  let code = char.to_int()
  for map in self.maps {
    let found = match u16(self.bytes, map) {
      Some(4) => self.by_segments(map, code)
      Some(12) => self.by_groups(map, code)
      _ => None
    }
    if found is Some(id) && id > 0 && id < self.glyph_count {
      return Some(id)
    }
  }
  None
}

///|
/// A map of format 4: the segments of the first 65,536 characters.
fn Font::by_segments(self : Font, map : Int32, code : Int32) -> Int32? {
  let bytes = self.bytes
  guard code <= 0xFFFF && u16(bytes, map + 6) is Some(doubled) else {
    return None
  }
  let count = doubled / 2
  let ends = map + 14
  for i in 0..<count {
    guard u16(bytes, ends + 2 * i) is Some(end) else { return None }
    if code > end {
      continue
    }
    let starts = ends + 2 * count + 2
    let offset_at = starts + 4 * count + 2 * i
    guard u16(bytes, starts + 2 * i) is Some(start) &&
      code >= start &&
      u16(bytes, starts + 2 * count + 2 * i) is Some(delta) &&
      u16(bytes, offset_at) is Some(offset) else {
      return None
    }
    if offset == 0 {
      return Some((code + delta) & 0xFFFF)
    }
    return match u16(bytes, offset_at + offset + 2 * (code - start)) {
      Some(id) if id != 0 => Some((id + delta) & 0xFFFF)
      _ => None
    }
  }
  None
}

///|
/// A map of format 12: groups of characters.
fn Font::by_groups(self : Font, map : Int32, code : Int32) -> Int32? {
  guard u32(self.bytes, map + 12) is Some(count) else { return None }
  let mut low = 0
  let mut high = Int32::min(count, self.bytes.length() / 12)
  while low < high {
    let mid = (low + high) / 2
    let at = map + 16 + 12 * mid
    guard u32(self.bytes, at) is Some(start) &&
      u32(self.bytes, at + 4) is Some(end) &&
      u32(self.bytes, at + 8) is Some(first) else {
      return None
    }
    if code < start {
      high = mid
    } else if code > end {
      low = mid + 1
    } else {
      return Some(first + (code - start))
    }
  }
  None
}

///|
/// How far a glyph moves the pen, in font units.
pub fn Font::advance(self : Font, glyph : Int32) -> Int32 {
  guard self.tables.get("hmtx") is Some(t) && self.advances > 0 && glyph >= 0 else {
    return 0
  }
  // The glyphs past the last advance all have it.
  let at = 4 * Int32::min(glyph, self.advances - 1)
  if at + 2 > t.length {
    return 0
  }
  u16(self.bytes, t.start + at).unwrap_or(0)
}

///|
/// Where a glyph's outline is in the file; none for one without an outline, such as a space.
fn Font::data(self : Font, glyph : Int32) -> Table? {
  guard glyph >= 0 &&
    glyph < self.glyph_count &&
    self.tables.get("loca") is Some(loca) &&
    self.tables.get("glyf") is Some(glyf) else {
    return None
  }
  let offset = (i : Int32) => {
    if self.long_offsets {
      if 4 * i + 4 > loca.length {
        None
      } else {
        u32(self.bytes, loca.start + 4 * i)
      }
    } else if 2 * i + 2 > loca.length {
      None
    } else {
      u16(self.bytes, loca.start + 2 * i).map(n => 2 * n)
    }
  }
  guard offset(glyph) is Some(from) &&
    offset(glyph + 1) is Some(to) &&
    from < to &&
    to <= glyf.length else {
    return None
  }
  Some({ start: glyf.start + from, length: to - from, })
}

///|
/// The top of a glyph's box.
fn Font::top(self : Font, glyph : Int32) -> Int32? {
  self.data(glyph).bind(at => i16(self.bytes, at.start + 8))
}

///|
/// A glyph's outline in font units: closed loops of lines and parabolas (conics of weight 1),
/// filled where they wind round at all. Empty for a glyph that draws nothing.
pub fn Font::outline(
  self : Font,
  glyph : Int32,
) -> Array[Array[@values.Seg2]] raise FontError {
  if self.outlines.get(glyph) is Some(kept) {
    return kept
  }
  let pen = { loops: [], start: (0.0, 0.0), at: (0.0, 0.0), pieces: 0, }
  self.walk(glyph, unmoved, pen, 0)
  let loops = pen.loops.filter(l => !l.is_empty())
  self.outlines[glyph] = loops
  loops
}

///|
/// What places a glyph that is part of another: x' = a x + c y + e, y' = b x + d y + f.
priv struct Placed {
  a : Float
  b : Float
  c : Float
  d : Float
  e : Float
  f : Float
}

///|
let unmoved : Placed = { a: 1.0, b: 0.0, c: 0.0, d: 1.0, e: 0.0, f: 0.0, }

///|
fn Placed::point(self : Placed, x : Float, y : Float) -> (Double, Double) {
  (
    (self.a * x + self.c * y + self.e).to_double(),
    (self.b * x + self.d * y + self.f).to_double(),
  )
}

///|
/// `inner`, then `self`.
fn Placed::after(self : Placed, inner : Placed) -> Placed {
  {
    a: self.a * inner.a + self.c * inner.b,
    b: self.b * inner.a + self.d * inner.b,
    c: self.a * inner.c + self.c * inner.d,
    d: self.b * inner.c + self.d * inner.d,
    e: self.a * inner.e + self.c * inner.f + self.e,
    f: self.b * inner.e + self.d * inner.f + self.f,
  }
}

///|
/// The outline as it is walked.
priv struct Pen {
  loops : Array[Array[@values.Seg2]]
  mut start : (Double, Double)
  mut at : (Double, Double)
  mut pieces : Int32
}

///|
fn vec(p : (Double, Double)) -> @values.Vec2 {
  { x: p.0, y: p.1, }
}

///|
fn apart(p : (Double, Double), q : (Double, Double)) -> Double {
  let (x, y) = (p.0 - q.0, p.1 - q.1)
  (x * x + y * y).sqrt()
}

///|
fn Pen::push(self : Pen, seg : @values.Seg2) -> Unit raise FontError {
  self.pieces += 1
  if self.pieces > MAX_GLYPH_PIECES {
    raise BadFont("a glyph has too many pieces")
  }
  match self.loops.last() {
    Some(open) => open.push(seg)
    None => self.loops.push([seg])
  }
}

///|
fn Pen::move_to(self : Pen, p : (Double, Double)) -> Unit {
  self.loops.push([])
  self.start = p
  self.at = p
}

///|
fn Pen::line_to(self : Pen, p : (Double, Double)) -> Unit raise FontError {
  if apart(self.at, p) > 1.0e-9 {
    self.push(Line(a=vec(self.at), b=vec(p)))
  }
  self.at = p
}

///|
fn Pen::quad_to(
  self : Pen,
  apex : (Double, Double),
  p : (Double, Double),
) -> Unit raise FontError {
  let a = self.at
  let (x, y) = (p.0 - a.0, p.1 - a.1)
  let long = (x * x + y * y).sqrt()
  let off = (x * (apex.1 - a.1) - y * (apex.0 - a.0)).abs() /
    (if long > 1.0e-12 { long } else { 1.0e-12 })
  if off < 1.0e-6 || long < 1.0e-9 {
    self.line_to(p)
    return
  }
  self.push(Conic(a=vec(a), apex=vec(apex), b=vec(p), w=1.0))
  self.at = p
}

///|
fn halfway(p : (Double, Double), q : (Double, Double)) -> (Double, Double) {
  (p.0 + 0.5 * (q.0 - p.0), p.1 + 0.5 * (q.1 - p.1))
}

///|
/// One loop: points on the outline and off it, where two off it have one on it between them.
fn Pen::contour(
  self : Pen,
  points : Array[((Double, Double), Bool)],
) -> Unit raise FontError {
  let mut first_off : (Double, Double)? = None
  let mut last_off : (Double, Double)? = None
  let mut begun = false
  for point in points {
    let (p, on) = point
    if !begun {
      if on {
        begun = true
        self.move_to(p)
      } else if first_off is Some(off) {
        begun = true
        last_off = Some(p)
        self.move_to(halfway(off, p))
      } else {
        first_off = Some(p)
      }
      continue
    }
    match (last_off, on) {
      (Some(off), true) => {
        last_off = None
        self.quad_to(off, p)
      }
      (Some(off), false) => {
        last_off = Some(p)
        self.quad_to(off, halfway(off, p))
      }
      (None, true) => self.line_to(p)
      (None, false) => last_off = Some(p)
    }
  }
  if !begun {
    return
  }
  if first_off is Some(first) && last_off is Some(last) {
    last_off = None
    self.quad_to(last, halfway(last, first))
  }
  match (first_off, last_off) {
    (Some(off), _) | (None, Some(off)) => self.quad_to(off, self.start)
    _ => self.line_to(self.start)
  }
}

///|
fn Font::walk(
  self : Font,
  glyph : Int32,
  placed : Placed,
  pen : Pen,
  depth : Int32,
) -> Unit raise FontError {
  if depth >= MAX_DEPTH {
    raise BadFont("a glyph is made of too many glyphs")
  }
  guard self.data(glyph) is Some(data) else { return }
  guard i16(self.bytes, data.start) is Some(count) else {
    raise BadFont("a glyph is cut short")
  }
  if count < 0 {
    self.walk_parts(data, placed, pen, depth)
  } else if count > 0 {
    self.walk_points(data, count, placed, pen)
  }
}

///|
/// A glyph of its own points.
fn Font::walk_points(
  self : Font,
  data : Table,
  count : Int32,
  placed : Placed,
  pen : Pen,
) -> Unit raise FontError {
  let end = data.start + data.length
  let mut at = data.start + 10
  let short = BadFont("a glyph is cut short")
  let byte = () => {
    guard at < end && u8(self.bytes, at) is Some(b) else { raise short }
    at += 1
    b
  }
  let word = () => {
    let high = byte()
    (high << 8) | byte()
  }
  let ends = []
  for _ in 0..<count {
    let last = word()
    if ends.last() is Some(before) && last < before {
      raise BadFont("a glyph's loops overlap")
    }
    ends.push(last)
  }
  let total = ends[count - 1] + 1
  let hints = word()
  at += hints
  let flags = []
  while flags.length() < total {
    let flag = byte()
    let times = if (flag & 8) != 0 { byte() + 1 } else { 1 }
    for _ in 0..<times {
      if flags.length() < total {
        flags.push(flag)
      }
    }
  }
  let along = (small : Int32, same : Int32) => {
    let out = []
    let mut value = 0
    for flag in flags {
      if (flag & small) != 0 {
        let step = byte()
        value += if (flag & same) != 0 { step } else { -step }
      } else if (flag & same) == 0 {
        value += signed(word())
      }
      out.push(Float::from_int(signed(value & 0xFFFF)))
    }
    out
  }
  let xs = along(2, 16)
  let ys = along(4, 32)
  let mut from = 0
  for last in ends {
    let points = []
    for i in from..<(last + 1) {
      points.push((placed.point(xs[i], ys[i]), (flags[i] & 1) != 0))
    }
    pen.contour(points)
    from = last + 1
  }
}

///|
/// A glyph made of others.
fn Font::walk_parts(
  self : Font,
  data : Table,
  placed : Placed,
  pen : Pen,
  depth : Int32,
) -> Unit raise FontError {
  let end = data.start + data.length
  let mut at = data.start + 10
  let word = () => {
    guard at + 2 <= end && i16(self.bytes, at) is Some(n) else {
      raise BadFont("a glyph is cut short")
    }
    at += 2
    n
  }
  let part = () => Float::from_int(word()) / 16384
  while true {
    let flags = word()
    let glyph = word() & 0xFFFF
    if (flags & 2) == 0 {
      raise BadFont("a glyph's parts are placed by their points")
    }
    let (e, f) = if (flags & 1) != 0 {
      let e = word()
      (e, word())
    } else {
      let both = word() & 0xFFFF
      let byte = (n : Int32) => if n >= 128 { n - 256 } else { n }
      (byte(both >> 8), byte(both & 0xFF))
    }
    let (a, b, c, d) : (Float, Float, Float, Float) = if (flags & 0x80) != 0 {
      let a = part()
      let b = part()
      let c = part()
      (a, b, c, part())
    } else if (flags & 0x40) != 0 {
      let a = part()
      (a, 0.0, 0.0, part())
    } else if (flags & 8) != 0 {
      let a = part()
      (a, 0.0, 0.0, a)
    } else {
      (1.0, 0.0, 0.0, 1.0)
    }
    let own = { a, b, c, d, e: Float::from_int(e), f: Float::from_int(f), }
    self.walk(glyph, placed.after(own), pen, depth + 1)
    if (flags & 0x20) == 0 {
      break
    }
  }
}
