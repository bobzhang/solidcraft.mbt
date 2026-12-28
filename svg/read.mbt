// SVG drawings for a sketch, ported from crates/io/src/svg.rs: paths, lines, rectangles, circles,
// ellipses, polylines, polygons and texts, with their transforms, nested drawings and references.
// The fields of drawing templates are not read.

///|
/// The most characters of a field's name.
const MAX_FIELD : Int32 = 64

///|
/// The deepest elements may be nested.
const MAX_NESTED : Int32 = 256

///|
/// The longest chain of references to references.
const MAX_CHAIN : Int32 = 16

///|
/// How many elements, and bytes, are read again through references.
const MAX_REPEATED : Int32 = 4 * @dxf.MAX_ENTITIES

///|
const MAX_REPEATED_BYTES : Int32 = 4 * @dxf.MAX_BYTES

///|
/// The pixels of an inch when nothing else is said.
pub const DPI : Double = 96.0

///|
/// A drawing: its things in millimetres, y up; its sheet, when it says how large it is; and what
/// was left out or would fail as a body.
pub struct Drawing {
  geoms : Array[Geom]
  sheet : (Vec2, Vec2)?
  warnings : Array[String]
}

///|
/// The root's transformation, from the drawing's units to millimetres with y up, and its sheet
/// in those units as `[x, y, width, height]`.
fn root_of(a : Attributes, pixel : Double) -> (Affine, Array[Double]?) {
  let size = (key : String) => {
    match a.get(key) {
      Some(text) => length_mm(text, pixel)
      None => None
    }
  }
  // a b / c, without passing the largest number on the way.
  let share = (a : Double, b : Double, c : Double) => {
    let r = a * (b / c)
    if finite(r) {
      r
    } else {
      a / c * b
    }
  }
  let box = a.view_box()
  let filled = box is Some([_, _, w, h]) && w > 0.0 && h > 0.0
  // One side alone takes the other from the shape of the `viewBox`.
  let (w, h) = match (size("width"), size("height"), box) {
    (Some(w), None, Some([_, _, vw, vh])) if filled &&
      a.get("height") is None &&
      w > 0.0 => (Some(w), Some(share(w, vh, vw)))
    (None, Some(h), Some([_, _, vw, vh])) if filled &&
      a.get("width") is None &&
      h > 0.0 => (Some(share(h, vw, vh)), Some(h))
    (w, h, _) => (w, h)
  }
  let plain = (pixel, pixel, 0.0, 0.0)
  let ((sx, sy, tx, ty), x, y, sheet) = match (box, w, h) {
    (Some([x, y, vw, vh]), Some(w), Some(h)) if filled =>
      (a.fitted(w, h, vw, vh), x, y, box)
    (Some([x, y, _, _]), _, _) => (plain, x, y, if filled { box } else { None })
    (None, Some(w), Some(h)) if w > 0.0 && h > 0.0 =>
      (plain, 0.0, 0.0, Some([0.0, 0.0, w / pixel, h / pixel]))
    _ => (plain, 0.0, 0.0, None)
  }
  (affine(sx, 0.0, 0.0, -sy, tx - x * sx, y * sy - ty), sheet)
}

///|
/// What shares in the root are of: its `viewBox`, or its size in pixels.
fn root_viewport(a : Attributes, pixel : Double) -> Viewport {
  if a.view_box() is Some([_, _, w, h]) && w > 0.0 && h > 0.0 {
    return { width: Some(w), height: Some(h), }
  }
  let size = (key : String) => {
    match a.get(key) {
      Some(text) => length_mm(text, pixel).map(mm => mm / pixel)
      None => None
    }
  }
  { width: size("width"), height: size("height"), }
}

///|
/// What a `use` gives what it points at.
priv struct Reference {
  size : Viewport
  within : Viewport
  hidden : Bool
}

///|
/// How a nested drawing or a symbol stands in its box, and what shares in it are of. `None` when
/// the box holds nothing.
fn boxed(a : Attributes, pixel : Double, r : Reference) -> (Affine, Viewport)? {
  let side = (key : String, given : Double?, whole : Double?) => {
    if given is Some(_) {
      return given
    }
    let own = a.length(key, pixel, whole)
    if own is Some(_) {
      own
    } else {
      whole
    }
  }
  let width = side("width", r.size.width, r.within.width)
  let height = side("height", r.size.height, r.within.height)
  if (width is Some(w) && w <= 0.0) || (height is Some(h) && h <= 0.0) {
    return None
  }
  guard a.view_box() is Some([x, y, vw, vh]) else {
    return Some((shift(0.0, 0.0), { width, height, }))
  }
  if vw <= 0.0 || vh <= 0.0 {
    return None
  }
  let (w, h) = (width.unwrap_or(vw), height.unwrap_or(vh))
  let (sx, sy, tx, ty) = a.fitted(w, h, vw, vh)
  let placed = shift(tx - x * sx, ty - y * sy).mul(
    affine(sx, 0.0, 0.0, sy, 0.0, 0.0),
  )
  Some((placed, { width: Some(vw), height: Some(vh), }))
}

///|
priv struct SvgReader {
  text : BytesView
  /// A pixel in millimetres.
  pixel : Double
  /// Where the elements with an `id` are, looked for at the first reference.
  mut ids : Map[String, (Int32, Int32)]?
  out : Out
  /// The references being followed.
  chain : Array[String]
  mut repeated : Int32
  mut repeated_bytes : Int32
}

///|
/// Why a file is not XML, in the words of SolidCraft's reader.
fn ill_formed(error : @xml.XmlError) -> SvgError {
  let why = error.to_string()
  if why.has_prefix("expected `</") {
    Invalid("SVG: ill-formed document: \{why}")
  } else {
    Invalid("SVG: \{why}")
  }
}

///|
fn events(text : BytesView) -> @xml.Reader raise SvgError {
  @xml.Reader::new(text, max_depth=@int.MAX_VALUE, skip_doctype=true) catch {
    e => raise ill_formed(e)
  }
}

///|
/// The characters of a piece of text as it is written: a reference that only a document type
/// could explain is left out.
fn characters(reader : @xml.Reader, raw : BytesView) -> String {
  let out = StringBuilder()
  let n = raw.length()
  let mut from = 0
  while from < n {
    let mut start = from
    while start < n && raw[start] != b'&' {
      start += 1
    }
    out.write_string(@utf8.decode_lossy(raw[from:start]))
    let mut end = start
    while end < n && raw[end] != b';' {
      end += 1
    }
    if end < n {
      out.write_string(reader.text(raw[start:end + 1]) catch { _ => "" })
    }
    from = end + 1
  }
  out.to_string()
}

///|
/// Read the elements from `start` to `end`, drawn as `base` places them. With `target` the first
/// of them is what a reference points at.
fn SvgReader::span(
  self : SvgReader,
  start : Int32,
  end : Int32,
  base : Affine,
  target : Reference?,
) -> Unit raise SvgError {
  let reader = events(self.text[start:end])
  let referred = self.chain.length() > 0
  let out = self.out
  // What each open element does to what it holds, and whether it is seen.
  let open : Array[(Affine, Bool)] = []
  let mut root : Affine? = None
  let mut viewport : Viewport = match target {
    Some(r) => r.within
    None => { width: None, height: None, }
  }
  // The text being read and how deep it stands. It ends with its element, or after its first
  // characters when another element starts or ends.
  let mut lettering : Lettering? = None
  let mut letters = StringBuilder()
  let mut text_depth = 0
  // How deep a text stands that ended before its element did: characters there aren't read.
  let mut ended : Int32? = None
  // How deep the element stands that is not drawn, with all it holds.
  let mut skipped : Int32? = None
  // The nested drawings that are open: their depth and the viewport outside.
  let nested : Array[(Int32, Viewport)] = []
  let mut first = true
  while true {
    let event = reader.next() catch { e => raise ill_formed(e) }
    let (tag, empty) = match event {
      Start(tag) => (tag, false)
      Empty(tag) => (tag, true)
      End(_) => {
        open.pop() |> ignore
        let depth = open.length()
        if ended is Some(d) && depth <= d {
          ended = None
        }
        if skipped is Some(d) && depth <= d {
          skipped = None
        }
        if nested.last() is Some((d, outside)) && depth <= d {
          nested.pop() |> ignore
          viewport = outside
        }
        if (depth <= text_depth || !letters.is_empty()) &&
          lettering is Some(place) {
          lettering = None
          out.text(letters.to_string(), place)
          letters = StringBuilder()
          if depth > text_depth {
            ended = Some(text_depth)
          }
        }
        continue
      }
      Text(raw) | CData(raw) => {
        if (lettering is Some(_) || ended is Some(_)) && skipped is None {
          let piece = if event is Text(_) {
            characters(reader, raw)
          } else {
            @utf8.decode_lossy(raw)
          }
          let blank = piece.trim().is_empty()
          if lettering is Some(_) {
            if !letters.is_empty() || !blank {
              letters.write_string(piece)
            }
          } else if !blank {
            // Once for each text.
            out.unread += 1
            ended = None
          }
        }
        continue
      }
      Eof => break
      _ => continue
    }
    if !letters.is_empty() && lettering is Some(place) {
      lettering = None
      out.text(letters.to_string(), place)
      letters = StringBuilder()
      ended = Some(text_depth)
    }
    let a = attributes_of(tag)
    let parent = match (open.last(), root) {
      (Some((t, _)), _) | (None, Some(t)) => t
      _ => base
    }
    let name = @utf8.decode_lossy(tag.local_name())
    // A symbol or a drawing that a reference points at is drawn there, whatever hides it.
    let referenced = first && target is Some(_) && name is ("symbol" | "svg")
    let shown = match (a.shows(), open.last()) {
      (Some(shown), _) => shown
      (None, Some((_, shown))) => shown
      _ => !(target is Some({ hidden: true, .. }))
    }
    first = false
    if referred {
      self.repeated += 1
      if self.repeated > MAX_REPEATED {
        raise Invalid("the drawing is too complex")
      }
    }
    let is_root = name == "svg" && !referred && root is None
    let nests = name == "svg" && !is_root && !referenced
    let mut box : (Affine, Viewport)? = None
    if referenced || nests {
      let given : Reference = match target {
        Some(r) if referenced => r
        _ =>
          {
            size: { width: None, height: None, },
            within: viewport,
            hidden: false,
          }
      }
      box = boxed(a, self.pixel, given)
    }
    let kept_away = !referenced &&
      (
        name is ("defs" | "clipPath" | "mask" | "symbol" | "marker" | "pattern") ||
        a.hides()
      )
    let enter = (t : Affine) => {
      open.push((t, shown))
      if open.length() > MAX_NESTED {
        raise SvgError::Invalid("SVG nested too deeply")
      }
    }
    if skipped is Some(_) ||
      ((referenced || nests) && box is None) ||
      kept_away ||
      (name == "text" && !shown) {
      if !empty {
        if skipped is None {
          skipped = Some(open.length())
        }
        enter(parent)
      }
      continue
    }
    let mut t = match a.get("transform") {
      Some(text) => parent.mul(transform_of(text))
      None => parent
    }
    if is_root {
      t = root_of(a, self.pixel).0
      root = Some(t)
      viewport = root_viewport(a, self.pixel)
    }
    if box is Some((inner, inside)) {
      if nests {
        let l : Lengths = { attributes: a, pixel: self.pixel, viewport, }
        t = t.mul(shift(l.x("x"), l.y("y")).mul(inner))
      } else {
        t = t.mul(inner)
        viewport = inside
      }
    }
    if !t.is_finite() {
      raise Invalid(TOO_FAR)
    }
    let l : Lengths = { attributes: a, pixel: self.pixel, viewport, }
    match name {
      "use" => self.reference(a, l, t, shown)
      _ if !shown => ()
      "text" => {
        let size = match a.get("font-size") {
          Some(text) => user_units(text, self.pixel).unwrap_or(16.0)
          None => 16.0
        }
        let place : Lettering = {
          placed: t,
          at: vec2(l.x("x"), l.y("y")),
          size,
          field: a.field(),
        }
        if empty {
          out.text("", place)
        } else {
          lettering = Some(place)
        }
        letters = StringBuilder()
        text_depth = open.length()
      }
      "image" => out.pictures += 1
      _ => out.shape(name, a, l, t)
    }
    if !empty {
      if nests && box is Some((_, inside)) {
        nested.push((open.length(), viewport))
        viewport = inside
      }
      enter(t)
    }
  }
  // A text the file never closes still has its characters.
  if lettering is Some(place) {
    out.text(letters.to_string(), place)
  }
}

///|
/// Draw what a `use` points at, where the `use` stands.
fn SvgReader::reference(
  self : SvgReader,
  a : Attributes,
  l : Lengths,
  t : Affine,
  shown : Bool,
) -> Unit raise SvgError {
  let href = a.get("href").unwrap_or("").trim()
  if href.is_empty() {
    return
  }
  guard href.strip_prefix("#") is Some(id) else {
    self.out.other_files += 1
    return
  }
  let id = id.to_owned()
  let ids = match self.ids {
    Some(ids) => ids
    None => {
      let ids = named_elements(self.text)
      self.ids = Some(ids)
      ids
    }
  }
  guard ids.get(id) is Some((start, end)) else {
    self.out.missing += 1
    return
  }
  // One that leads back to itself is not read again.
  if self.chain.contains(id) {
    return
  }
  // Both are at most the largest file, so their sum stays a number.
  self.repeated_bytes += end - start
  if self.chain.length() >= MAX_CHAIN ||
    self.repeated_bytes > MAX_REPEATED_BYTES {
    raise Invalid("the drawing is too complex")
  }
  let within = l.viewport
  let size : Viewport = {
    width: a.length("width", self.pixel, within.width),
    height: a.length("height", self.pixel, within.height),
  }
  let placed = t.mul(shift(l.x("x"), l.y("y")))
  self.chain.push(id)
  self.span(start, end, placed, Some({ size, within, hidden: !shown, }))
  self.chain.pop() |> ignore
}

///|
/// Where the elements that have an `id` are in the file: the first of each name to end.
fn named_elements(
  text : BytesView,
) -> Map[String, (Int32, Int32)] raise SvgError {
  let ids : Map[String, (Int32, Int32)] = Map([])
  let reader = events(text)
  let open : Array[(String, Int32)] = []
  let id_of = (tag : @xml.Tag) => {
    attributes_of(tag).get("id").unwrap_or("").trim().to_owned()
  }
  while true {
    let start = reader.position()
    // A file that breaks off is refused by the reading itself.
    let event = reader.next() catch { _ => break }
    let (id, from) = match event {
      Start(tag) => {
        if open.length() >= MAX_NESTED {
          raise Invalid("the SVG file nests too deeply to index its references")
        }
        open.push((id_of(tag), start))
        continue
      }
      Empty(tag) => (id_of(tag), start)
      End(_) => open.pop().unwrap_or(("", 0))
      Eof => break
      _ => continue
    }
    if id != "" && !ids.contains(id) {
      ids[id] = (from, reader.position())
      if ids.length() >= @dxf.MAX_ENTITIES {
        raise Invalid(
          "the SVG file names too many elements to index its references",
        )
      }
    }
  }
  ids
}

///|
/// The tags of a file, one after another, until `see` has enough or it breaks off; then why.
fn each_tag(text : BytesView, see : (String, @xml.Tag) -> Bool) -> String? {
  try {
    let reader = @xml.Reader::new(
      text,
      max_depth=@int.MAX_VALUE,
      skip_doctype=true,
    )
    let mut left = @dxf.MAX_ENTITIES
    while left > 0 {
      match reader.next() {
        Start(tag) | Empty(tag) => {
          left -= 1
          if see(@utf8.decode_lossy(tag.local_name()), tag) {
            break
          }
        }
        Eof => break
        _ => ()
      }
    }
    None
  } catch {
    e => Some(e.to_string())
  }
}

///|
/// The corners of the sheet, in the drawing's millimetres.
fn sheet_of(text : BytesView, pixel : Double) -> (Vec2, Vec2)? {
  let mut sheet = None
  each_tag(text, (name, tag) => {
    guard name == "svg" else { return false }
    let (t, box) = root_of(attributes_of(tag), pixel)
    if box is Some([x, y, w, h]) {
      let (a, b) = (t.apply(vec2(x, y)), t.apply(vec2(x + w, y + h)))
      let lo = vec2(smaller(a.x, b.x), smaller(a.y, b.y))
      let hi = vec2(larger(a.x, b.x), larger(a.y, b.y))
      if [lo.x, lo.y, hi.x, hi.y].iter().all(finite) &&
        hi.x > lo.x &&
        hi.y > lo.y {
        sheet = Some((lo, hi))
      }
    }
    true
  })
  |> ignore
  sheet
}

///|
/// The name of the template's field a text is marked as, by `data-field` or by FreeCAD's
/// `freecad:editable`: the first that isn't blank.
fn Attributes::field(self : Attributes) -> String? {
  for key in ["data-field", "editable", "EditableText"] {
    if self.get(key) is Some(name) {
      let name = String::from_iter(name.trim().iter().take(MAX_FIELD))
      if name != "" {
        return Some(name)
      }
    }
  }
  None
}

///|
/// A template: a drawing with the texts that are marked as fields, a blank one kept with no
/// characters, and how many texts have characters after their first ones, which aren't read.
pub struct Template {
  drawing : Drawing
  /// Each one's place in the drawing's `geoms` and its field's name.
  fields : Array[(Int32, String)]
  unread : Int32
}

///|
/// Read a drawing as a template (`read_svg_with_fields` of the original).
pub fn read_template(text : BytesView) -> Template raise SvgError {
  let (drawing, out) = read_as(text, DPI, keep_blanks=true)
  { drawing, fields: out.fields, unread: out.unread, }
}

///|
/// Read a drawing, which is UTF-8 (`text_of`), its pixels taken at `dpi` in an inch.
pub fn read(text : BytesView, dpi~ : Double = DPI) -> Drawing raise SvgError {
  read_as(text, dpi, keep_blanks=false).0
}

///|
fn read_as(
  text : BytesView,
  dpi : Double,
  keep_blanks~ : Bool,
) -> (Drawing, Out) raise SvgError {
  if text.length() > @dxf.MAX_BYTES {
    raise Invalid("the SVG file is too large")
  }
  let pixel = 25.4 / dpi
  let out : Out = {
    geoms: [],
    curves: [],
    pictures: 0,
    other_files: 0,
    missing: 0,
    fields: [],
    keep_blanks,
    unread: 0,
  }
  let reader : SvgReader = {
    text,
    pixel,
    ids: None,
    out,
    chain: [],
    repeated: 0,
    repeated_bytes: 0,
  }
  reader.span(0, text.length(), shift(0.0, 0.0), None)
  let warnings = out.curves
  if out.pictures > 0 {
    warnings.push(
      "\{out.pictures} <image> picture(s) are not outlines and were left out",
    )
  }
  if out.other_files > 0 {
    warnings.push(
      "\{out.other_files} <use> element(s) point into another file, which is not followed, and were left out",
    )
  }
  if out.missing > 0 {
    warnings.push(
      "\{out.missing} <use> element(s) point at an id the file does not hold and were left out",
    )
  }
  ({ geoms: out.geoms, sheet: sheet_of(text, pixel), warnings, }, out)
}

///|
/// A file's text as UTF-8: UTF-16 is taken by its mark, and what is not UTF-8 is replaced.
pub fn text_of(bytes : BytesView) -> BytesView raise SvgError {
  if bytes.length() > @dxf.MAX_BYTES {
    raise Invalid("the SVG file is too large")
  }
  let wide = (rest : BytesView, low : Int32) => {
    let out = StringBuilder()
    let unit = (i : Int32) => {
      rest[2 * i + low].to_int() + rest[2 * i + 1 - low].to_int() * 256
    }
    let n = rest.length() / 2
    let mut i = 0
    while i < n {
      let a = unit(i)
      i += 1
      if a >= 0xD800 && a < 0xDC00 && i < n {
        let b = unit(i)
        if b >= 0xDC00 && b < 0xE000 {
          i += 1
          let code = 0x10000 + (a - 0xD800) * 1024 + (b - 0xDC00)
          out.write_char(code.to_char().unwrap_or('\u{FFFD}'))
          continue
        }
      }
      out.write_char(a.to_char().unwrap_or('\u{FFFD}'))
    }
    @utf8.encode(out.to_string())[:]
  }
  let plain = match bytes {
    [0x1F, 0x8B, ..] =>
      raise Invalid(
        "this SVG is gzip-compressed (an .svgz file); SolidCraft reads plain SVG only: save it as plain (uncompressed) SVG in a vector editor first",
      )
    [0xFF, 0xFE, .. rest] => return wide(rest, 0)
    [0xFE, 0xFF, .. rest] => return wide(rest, 1)
    [0xEF, 0xBB, 0xBF, .. rest] => rest
    _ => bytes
  }
  try {
    @utf8.decode(plain) |> ignore
    plain
  } catch {
    _ => @utf8.encode(@utf8.decode_lossy(plain))[:]
  }
}

///|
/// Why there was nothing to draw in a file.
pub fn nothing_drawn(text : BytesView) -> String {
  let mut svg = false
  let mut pictures = 0
  let mut other_files = 0
  let broken = each_tag(text, (name, tag) => {
    match name {
      "svg" => svg = true
      "image" => pictures += 1
      "use" =>
        if attributes_of(tag).get("href") is Some(href) &&
          !href.trim_start().has_prefix("#") {
          other_files += 1
        }
      _ => ()
    }
    false
  })
  if !svg {
    return match broken {
      Some(why) => "the file is not a readable SVG drawing (\{why})"
      None =>
        "the file is not an SVG drawing: it has no <svg> element (it may be a picture or a web page saved with an .svg name)"
    }
  }
  if pictures > 0 {
    let (some, s) = if pictures == 1 { ("an", "") } else { ("several", "s") }
    return "the SVG holds only \{some} embedded picture\{s} (<image>), not outlines, so there is nothing to draw in the sketch; trace the picture into paths in a vector editor, or save it as PNG/JPEG and use Insert > Canvas, then Canvas to Sketch"
  }
  if other_files > 0 {
    return "the SVG's shapes are drawn with <use> from another file, which SolidCraft does not follow; save the drawing as a single self-contained SVG first"
  }
  "the SVG has no shapes SolidCraft reads (path, line, rect, circle, ellipse, polyline, polygon or text)"
}
