// Ported from crates/io/src/paper/pdf.rs: sheets as a vector PDF, one page each at the sheet's true
// size, with a layer for each kind of object, and texts as text a viewer can select (pdf_text.mbt).

///|
/// Steps to the millimetre of the numbers written: five decimals.
const PDF_STEPS : Double = 1.0e5

///|
/// How far an arc's cubics may stray from the arc, rounding onto the grid included.
const PDF_ARC_ERROR_MM : Double = 1.0e-4

///|
/// Points to the millimetre.
const PT_PER_MM : Double = 72.0 / 25.4

///|
/// The most bytes the pages' drawing takes before it is packed.
const MAX_PDF_BYTES : Int32 = 67_108_864

///|
/// A picture of a page: its pixels' colours and their cover, packed; no cover when all is opaque.
priv struct PdfImage {
  width : Int32
  height : Int32
  colour : Bytes
  cover : Bytes?
}

///|
/// A page's drawing, with the pen last set.
priv struct PdfContent {
  out : StringBuilder
  mut width : Int64?
  mut dashes : (Array[Int64], Int64)?
}

///|
/// Whole ten-nanometre steps written as millimetres with up to five decimals.
fn PdfContent::number(self : PdfContent, n : Int64) -> Unit {
  put_number(self.out, n * 10L)
}

///|
fn PdfContent::point(self : PdfContent, p : GridPoint) -> Unit {
  self.number(p.0)
  self.out.write_char(' ')
  self.number(p.1)
  self.out.write_char(' ')
}

///|
/// A point in steps, rounded onto the grid.
fn PdfContent::near(self : PdfContent, p : Vec2) -> Unit raise DrawingError {
  self.point((steps(1.0, p.x), steps(1.0, p.y)))
}

///|
fn in_steps(p : GridPoint) -> Vec2 {
  vec2(p.0.to_double(), p.1.to_double())
}

///|
/// A path from its start; a closed one's closing line is left to the caller.
fn PdfContent::path(
  self : PdfContent,
  path : GridPath,
) -> Unit raise DrawingError {
  self.point(path.start)
  self.out.write_string("m\n")
  let mut at = path.start
  for piece in path.pieces {
    match piece {
      LineTo(to) => {
        self.point(to)
        self.out.write_string("l\n")
        at = to
      }
      CubicTo(c1, c2, to) => {
        self.point(c1)
        self.point(c2)
        self.point(to)
        self.out.write_string("c\n")
        at = to
      }
      // A parabola is the cubic with its control points two thirds of the way to its own.
      QuadraticTo(c, to) => {
        let (a, apex, b) = (in_steps(at), in_steps(c), in_steps(to))
        self.near(a + (apex - a).scale(2.0 / 3.0))
        self.near(b + (apex - b).scale(2.0 / 3.0))
        self.point(to)
        self.out.write_string("c\n")
        at = to
      }
      ArcTo(radius~, clockwise~, to~) => {
        self.arc(at, radius.to_double(), clockwise, to)
        at = to
      }
    }
  }
}

///|
/// An arc of less than half a turn as cubics, ending exactly on `to`.
fn PdfContent::arc(
  self : PdfContent,
  from : GridPoint,
  r : Double,
  clockwise : Bool,
  to : GridPoint,
) -> Unit raise DrawingError {
  let (at, end) = (in_steps(from), in_steps(to))
  let half = at.dist(end) / 2.0
  // The centre is off the chord's middle, to its left for an anticlockwise turn.
  let off = fmax(r * r - half * half, 0.0).sqrt()
  let side = match (end - at).normalized() {
    Some(along) => along.perp()
    None => vec2(0.0, 0.0)
  }
  let centre = (at + end).scale(0.5) +
    side.scale(if clockwise { -off } else { off })
  let sweep = 2.0 *
    @det.asin(fmin(half / r, 1.0)) *
    (if clockwise { -1.0 } else { 1.0 })
  let start = (at - centre).angle()
  guard cubics_for(r, sweep) is Some(n) else {
    raise Invalid("the sheet PDF: an arc needs too many cubics")
  }
  let h = sweep / n.to_double()
  let k = 4.0 / 3.0 * @det.tan(h / 4.0) * r
  let out_at = (a : Double) => vec2(@det.cos(a), @det.sin(a))
  let tangent = (a : Double) => vec2(-@det.sin(a), @det.cos(a))
  for i in 0..<n {
    let a0 = start + h * i.to_double()
    let a1 = start + h * (i + 1).to_double()
    let p0 = centre + out_at(a0).scale(r)
    let p3 = centre + out_at(a1).scale(r)
    self.near(p0 + tangent(a0).scale(k))
    self.near(p3 - tangent(a1).scale(k))
    if i + 1 == n {
      self.point(to)
    } else {
      self.near(p3)
    }
    self.out.write_string("c\n")
  }
}

///|
/// How many equal cubics keep an arc of `radius` steps within the tolerance, each a quarter turn at
/// most: that of an angle t strays r·(2/27)·sin⁶(t/4)/cos²(t/4), and rounding its control points
/// moves it by half a step's diagonal more.
fn cubics_for(radius : Double, sweep : Double) -> Int32? {
  let turn = sweep.abs()
  guard finite(sweep) && turn <= PI + 1.0e-9 && finite(radius) else {
    return None
  }
  let tolerance = PDF_ARC_ERROR_MM * PDF_STEPS - 0.7071067811865476
  let least = fmax((turn / (PI / 2.0) - 1.0e-9).ceil(), 1.0).to_int()
  for n in least..<=128 {
    let t = turn / n.to_double() / 4.0
    let strays = radius *
      (2.0 / 27.0) *
      @det.powi(@det.sin(t), 6) /
      @det.powi(@det.cos(t), 2)
    if strays <= tolerance {
      return Some(n)
    }
  }
  None
}

///|
/// The scene as a page's drawing, each kind of object in its layer.
fn Scene::pdf_content(
  self : Scene,
  layers : Array[ObjectKind],
  book : TextBook,
  fonts : Array[Int32],
  images : Array[PdfImage],
) -> String raise DrawingError {
  self.validate()
  let walk : GridWalk = { per_mm: PDF_STEPS, placed: 0, }
  let page : PdfContent = { out: StringBuilder(), width: None, dashes: None, }
  let out = page.out
  out.write_string("q 2.834645669 0 0 2.834645669 0 0 cm 1 J 1 j\n")
  let mut active : ObjectKind? = None
  for group in self.groups {
    guard !group.items.is_empty() else { continue }
    if active != Some(group.kind) {
      if active is Some(_) {
        out.write_string("EMC\n")
      }
      guard layers.search_by(k => k == group.kind) is Some(at) else {
        raise Invalid("missing paper PDF layer")
      }
      out.write_string("/OC /L\{at} BDC\n")
      active = Some(group.kind)
    }
    let loops = (loops : Array[Array[Seg2]]) => {
      for l in loops {
        if walk.path(l, true) is Some(path) {
          page.path(path)
          out.write_string("h\n")
        }
      }
    }
    for item in group.items {
      match item {
        Stroke(path~, closed~, width~, pattern~) => {
          guard walk.path(path, closed) is Some(path) else { continue }
          let wide = at_least_one(steps(PDF_STEPS, width))
          if page.width != Some(wide) {
            page.number(wide)
            out.write_string(" w\n")
            page.width = Some(wide)
          }
          let dashes = match pattern {
            Some(pattern) => Some(walk.dashes(pattern, width))
            None => None
          }
          if page.dashes != dashes {
            out.write_char('[')
            let mut phase = 0L
            if dashes is Some((lengths, from)) {
              for i, length in lengths {
                if i > 0 {
                  out.write_char(' ')
                }
                page.number(length)
              }
              phase = from
            }
            out.write_string("] ")
            page.number(phase)
            out.write_string(" d\n")
            page.dashes = dashes
          }
          page.path(path)
          out.write_string(if path.closed { "s\n" } else { "S\n" })
        }
        Fill(edges) => {
          loops(edges)
          out.write_string("f*\n")
        }
        Text(run) => out.write_string(book.set(run, fonts))
        Picture(picture) => {
          guard picture.on_page(self.size)
            is Some({ covers, width, height, rows, .. }) else {
            continue
          }
          let (low, high) = (walk.point(covers.min), walk.point(covers.max))
          let count = width * height
          let solid = Int32::until(0, count).all(i => rows[i * 4 + 3] == 255)
          let colour = Bytes::makei(count * 3, i => rows[i / 3 * 4 + i % 3])
          let cover = if solid {
            None
          } else {
            Some(zlib(Bytes::makei(count, i => rows[i * 4 + 3])))
          }
          out.write_string("q\n")
          if picture.cut_by() is Some(clip) &&
            walk.path(clip.path(), true) is Some(path) {
            page.path(path)
            out.write_string("h\nW n\n")
          }
          page.number(high.0 - low.0)
          out.write_string(" 0 0 ")
          page.number(high.1 - low.1)
          out.write_char(' ')
          page.point(low)
          out.write_string("cm\n/Im\{images.length()} Do\nQ\n")
          images.push({ width, height, colour: zlib(colour), cover, })
        }
      }
    }
  }
  if active is Some(_) {
    out.write_string("EMC\n")
  }
  out.write_string("Q\n")
  out.to_string()
}

///|
/// A text of a PDF: UTF-16 with its byte order mark, in hexadecimal digits.
fn pdf_text(text : String) -> String {
  let out = StringBuilder()
  out.write_string("<FEFF")
  for i in 0..<text.length() {
    let unit = text[i].to_int()
    for shift in [12, 8, 4, 0] {
      out.write_char("0123456789ABCDEF".get_char((unit >> shift) & 15).unwrap())
    }
  }
  out.write_char('>')
  out.to_string()
}

///|
/// Sheets as the pages of one PDF document of the name `title`, in this order. With `actual_size` a
/// viewer is asked to print them at their true size.
pub fn pdf_of(
  sheets : Array[SheetPicture],
  title : String,
  actual_size~ : Bool = false,
) -> Bytes raise DrawingError {
  let count = sheets.length()
  require(
    count >= 1 && count <= MAX_SHEETS,
    "a sheet PDF has 1 to \{MAX_SHEETS} pages",
  )
  require(
    title.iter().count() <= 1000,
    "a sheet PDF's title is at most 1000 characters",
  )
  let layers : Array[ObjectKind] = []
  for sheet in sheets {
    sheet.whole()
    for group in sheet.scene.groups {
      if !group.items.is_empty() && !layers.contains(group.kind) {
        layers.push(group.kind)
      }
    }
  }
  // Each page's drawing and the fonts it uses.
  let book = TextBook::new()
  let mut used = 0
  let drawn = []
  for sheet in sheets {
    let fonts = []
    let images = []
    let content = @utf8.encode(
      sheet.scene.pdf_content(layers, book, fonts, images),
    )
    used += content.length()
    for image in images {
      used += image.colour.length()
      if image.cover is Some(cover) {
        used += cover.length()
      }
    }
    require(
      used <= MAX_PDF_BYTES,
      "the PDF's drawing would be over \{MAX_PDF_BYTES} bytes",
    )
    drawn.push((content, fonts, images))
  }
  // The catalog, the page tree, each page and its drawing, the title, the layers, then the fonts.
  let info = 3 + 2 * count
  let layer = (i : Int32) => info + 1 + i
  let first_font = info + 1 + layers.length()
  let places = book.places()
  let font_objects = book.objects(first_font)
  let mut next_image = first_font + font_objects.length()
  let out = Buffer()
  let starts : Array[Int32] = []
  let text = (s : String) => out.write_bytesview(@utf8.encode(s))
  let begin = () => {
    starts.push(out.length())
    text("\{starts.length()} 0 obj\n")
  }
  let refs = (of : Array[Int32]) => of.map(n => "\{n} 0 R").join(" ")
  text("%PDF-1.7\n")
  out.write_bytesview(b"%\x80\x80\x80\x80\n\n")
  begin()
  let all = refs(Array::makei(layers.length(), layer))
  text("<<\n  /Type /Catalog\n  /Pages 2 0 R\n")
  if actual_size {
    text("  /ViewerPreferences << /PrintScaling /None >>\n")
  }
  if !layers.is_empty() {
    text(
      "  /OCProperties << /OCGs [\{all}] /D << /Name \{pdf_text("Layers")} /Order [\{all}] /ON [\{all}] /BaseState /ON >> >>\n",
    )
  }
  text(">>\nendobj\n\n")
  begin()
  text(
    "<<\n  /Type /Pages\n  /Kids [\{refs(Array::makei(count, i => 3 + 2 * i))}]\n  /Count \{count}\n>>\nendobj\n\n",
  )
  for i, sheet in sheets {
    let side = (mm : Double) => {
      let pt = steps(PDF_STEPS, mm).to_double() / PDF_STEPS * PT_PER_MM
      require(
        pt >= 3.0,
        "a sheet PDF's page is at least 3 pt (about 1.06 mm) a side",
      )
      let digits = StringBuilder()
      put_number(digits, steps(1.0e4, pt) * 100L)
      digits.to_string()
    }
    let size = sheet.scene.size
    let (w, h) = (side(size.x), side(size.y))
    let (content, fonts, images) = drawn[i]
    let shown = if images.is_empty() {
      ""
    } else {
      let refs = []
      for k, image in images {
        refs.push("/Im\{k} \{next_image} 0 R")
        next_image += if image.cover is Some(_) { 2 } else { 1 }
      }
      " /XObject << \{refs.join(" ")} >>"
    }
    let set_in = if fonts.is_empty() {
      ""
    } else {
      let refs = fonts.map(k => "/TF\{k} \{first_font + places[k]} 0 R")
      " /Font << \{refs.join(" ")} >>"
    }
    let on_page = []
    for k, kind in layers {
      if sheet.scene.groups
        .iter()
        .any(g => g.kind == kind && !g.items.is_empty()) {
        on_page.push("/L\{k} \{layer(k)} 0 R")
      }
    }
    begin()
    text(
      "<<\n  /Type /Page\n  /Parent 2 0 R\n  /MediaBox [0 0 \{w} \{h}]\n  /Contents \{4 + 2 * i} 0 R\n  /Resources << /Properties << \{on_page.join(" ")} >>\{set_in}\{shown} >>\n>>\nendobj\n\n",
    )
    let packed = zlib(content)
    begin()
    text(
      "<<\n  /Length \{packed.length()}\n  /Filter /FlateDecode\n>>\nstream\n",
    )
    out.write_bytesview(packed)
    text("\nendstream\nendobj\n\n")
  }
  begin()
  text("<<\n  /Producer \{pdf_text("solidcraft.mbt")}\n")
  if !title.is_empty() {
    text("  /Title \{pdf_text(title)}\n")
  }
  text(">>\nendobj\n\n")
  for kind in layers {
    begin()
    text(
      "<<\n  /Type /OCG\n  /Name \{pdf_text(kind.name().to_upper())}\n>>\nendobj\n\n",
    )
  }
  for object in font_objects {
    begin()
    text("\{object}\nendobj\n\n")
  }
  let pixels = (image : PdfImage, space : String, mask : String, packed : Bytes) => {
    begin()
    text(
      "<<\n  /Type /XObject\n  /Subtype /Image\n  /Width \{image.width}\n  /Height \{image.height}\n  /ColorSpace /\{space}\n  /BitsPerComponent 8\{mask}\n  /Length \{packed.length()}\n  /Filter /FlateDecode\n>>\nstream\n",
    )
    out.write_bytesview(packed)
    text("\nendstream\nendobj\n\n")
  }
  for page in drawn {
    for image in page.2 {
      match image.cover {
        Some(cover) => {
          // The cover comes right after its picture.
          let mask = "\n  /SMask \{starts.length() + 2} 0 R"
          pixels(image, "DeviceRGB", mask, image.colour)
          pixels(image, "DeviceGray", "", cover)
        }
        None => pixels(image, "DeviceRGB", "", image.colour)
      }
    }
  }
  let table = out.length()
  text("xref\n0 \{starts.length() + 1}\n0000000000 65535 f\r\n")
  for start in starts {
    text("\{start.to_string().pad_start(10, '0')} 00000 n\r\n")
  }
  text(
    "trailer\n<<\n  /Size \{starts.length() + 1}\n  /Root 1 0 R\n  /Info \{info} 0 R\n>>\nstartxref\n\{table}\n%%EOF",
  )
  out.to_bytes()
}

///|
/// Bytes packed as PDF's `FlateDecode` reads them: deflated, with a head and a check sum.
fn zlib(bytes : Bytes) -> Bytes {
  let out = Buffer()
  out.write_bytesview(b"\x78\x9c")
  out.write_bytesview(@zip.deflate(bytes))
  let mut a = 1U
  let mut b = 0U
  for byte in bytes {
    a = (a + byte.to_uint()) % 65521U
    b = (b + a) % 65521U
  }
  for part in [b >> 8, b, a >> 8, a] {
    out.write_byte((part & 255U).to_byte())
  }
  out.to_bytes()
}
