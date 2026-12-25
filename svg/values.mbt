// What an SVG's attributes say, from crates/io/src/svg.rs.

///|
/// x' = a x + c y + e, y' = b x + d y + f.
priv struct Affine {
  a : Double
  b : Double
  c : Double
  d : Double
  e : Double
  f : Double
}

///|
fn affine(
  a : Double,
  b : Double,
  c : Double,
  d : Double,
  e : Double,
  f : Double,
) -> Affine {
  { a, b, c, d, e, f, }
}

///|
fn shift(x : Double, y : Double) -> Affine {
  affine(1.0, 0.0, 0.0, 1.0, x, y)
}

///|
fn Affine::mul(self : Affine, o : Affine) -> Affine {
  let { a, b, c, d, e, f, } = self
  affine(
    a * o.a + c * o.b,
    b * o.a + d * o.b,
    a * o.c + c * o.d,
    b * o.c + d * o.d,
    a * o.e + c * o.f + e,
    b * o.e + d * o.f + f,
  )
}

///|
fn Affine::apply(self : Affine, p : Vec2) -> Vec2 {
  vec2(
    self.a * p.x + self.c * p.y + self.e,
    self.b * p.x + self.d * p.y + self.f,
  )
}

///|
fn Affine::vector(self : Affine, v : Vec2) -> Vec2 {
  vec2(self.a * v.x + self.c * v.y, self.b * v.x + self.d * v.y)
}

///|
/// The scale, when it is the same all round.
fn Affine::uniform(self : Affine) -> Double? {
  let u = self.vector(vec2(1.0, 0.0))
  let v = self.vector(vec2(0.0, 1.0))
  let size = u.len()
  if (size - v.len()).abs() < 1.0e-9 * larger(size, 1.0e-12) &&
    dot(u, v).abs() < 1.0e-9 * larger(dot(u, u), 1.0e-24) {
    Some(size)
  } else {
    None
  }
}

///|
fn Affine::flips(self : Affine) -> Bool {
  self.a * self.d - self.b * self.c < 0.0
}

///|
fn Affine::is_finite(self : Affine) -> Bool {
  [self.a, self.b, self.c, self.d, self.e, self.f].iter().all(finite)
}

///|
/// The numbers in a text, with commas or space between them or nothing where they can still be
/// told apart, as in `1-2` and `1.5.5`. In the arguments of an arc (`flags`) the fourth and
/// fifth of every seven are one digit, 0 or 1.
fn numbers(text : StringView, flags~ : Bool = false) -> Array[Double] {
  let out = []
  let n = text.length()
  let mut i = 0
  let sign = (c : UInt16) => c is ('-' | '+')
  while i < n && out.length() < 1000000 {
    while i < n && !(sign(text[i]) || text[i] is ('.' | '0'..<='9')) {
      i += 1
    }
    if flags && (out.length() % 7) is (3 | 4) && i < n && text[i] is ('0' | '1') {
      out.push(if text[i] is '1' { 1.0 } else { 0.0 })
      i += 1
      continue
    }
    let start = i
    let mut dot = false
    let mut exponent = false
    if i < n && sign(text[i]) {
      i += 1
    }
    while i < n {
      match text[i] {
        '0'..<='9' => i += 1
        '.' if !dot && !exponent => {
          dot = true
          i += 1
        }
        'e' | 'E' if !exponent => {
          exponent = true
          i += 1
          if i < n && sign(text[i]) {
            i += 1
          }
        }
        _ => break
      }
    }
    if @dxf.number(text[start:i]) is Some(v) {
      out.push(v)
    } else if i == start {
      i += 1
    }
  }
  out
}

///|
fn radians(degrees : Double) -> Double {
  degrees * (PI / 180.0)
}

///|
/// What a `transform` attribute does.
fn transform_of(text : String) -> Affine {
  let mut out = shift(0.0, 0.0)
  for part in text.split(")") {
    guard part.find("(") is Some(open) else { continue }
    let n = numbers(part[open + 1:])
    let get = (i : Int32, otherwise : Double) => n.get(i).unwrap_or(otherwise)
    let name = part[:open].trim().trim_start(chars=",").trim()
    let next = match name {
      "matrix" if n.length() >= 6 => affine(n[0], n[1], n[2], n[3], n[4], n[5])
      "translate" => shift(get(0, 0.0), get(1, 0.0))
      "scale" => {
        let x = get(0, 1.0)
        affine(x, 0.0, 0.0, get(1, x), 0.0, 0.0)
      }
      "rotate" => {
        let (s, c) = @det.sin_cos(radians(get(0, 0.0)))
        let (x, y) = (get(1, 0.0), get(2, 0.0))
        shift(x, y).mul(affine(c, s, -s, c, 0.0, 0.0)).mul(shift(-x, -y))
      }
      "skewX" => affine(1.0, 0.0, @det.tan(radians(get(0, 0.0))), 1.0, 0.0, 0.0)
      "skewY" => affine(1.0, @det.tan(radians(get(0, 0.0))), 0.0, 1.0, 0.0, 0.0)
      _ => continue
    }
    out = out.mul(next)
  }
  out
}

///|
/// A tag's attributes by their local names, in order.
priv struct Attributes(Array[(String, String)])

///|
fn attributes_of(tag : @xml.Tag) -> Attributes {
  let out = []
  let all = tag.attributes()
  while true {
    let next = all.next() catch {
      // A broken or repeated one is passed over.
      _ => continue
    }
    guard next is Some(a) else { break }
    let value = a.value() catch { _ => @utf8.decode_lossy(a.raw) }
    out.push((@utf8.decode_lossy(a.local_name()), value))
  }
  Attributes(out)
}

///|
fn Attributes::get(self : Attributes, key : String) -> String? {
  self.0.iter().find_first(a => a.0 == key).map(a => a.1)
}

///|
/// A length with a unit, in millimetres; without one it is pixels. `None` for a share and for
/// the units of a font or a window.
fn length_mm(text : StringView, pixel : Double) -> Double? {
  guard numbers(text) is [v, ..] else { return None }
  match text.trim().trim_start(chars="0123456789.-+eE").trim() {
    "mm" => Some(v)
    "cm" => Some(v * 10.0)
    "in" => Some(v * 25.4)
    "pt" => Some(v * 25.4 / 72.0)
    "pc" => Some(v * 25.4 / 6.0)
    "px" | "" => Some(v * pixel)
    _ => None
  }
}

///|
/// A length in the drawing's own units, which are pixels.
fn user_units(text : StringView, pixel : Double) -> Double? {
  let text = text.trim()
  guard numbers(text) is [v, ..] else { return None }
  let named = text[text.length() - 1] is ('a'..<='z' | 'A'..<='Z')
  if text.has_suffix("px") || !named {
    return Some(v)
  }
  match length_mm(text, pixel) {
    Some(mm) => Some(mm / pixel)
    None => Some(v)
  }
}

///|
/// The size of what shares are of, as far as it is known.
priv struct Viewport {
  width : Double?
  height : Double?
}

///|
/// An attribute's length in the drawing's units, a percentage of `whole`.
fn Attributes::length(
  self : Attributes,
  key : String,
  pixel : Double,
  whole : Double?,
) -> Double? {
  guard self.get(key) is Some(text) else { return None }
  if text.trim().strip_suffix("%") is Some(share) {
    guard numbers(share) is [v, ..] && whole is Some(whole) else { return None }
    return Some(v / 100.0 * whole)
  }
  user_units(text, pixel)
}

///|
/// The coordinates and lengths of an element: 0 where it gives none. A share of a size that
/// isn't known is its number.
priv struct Lengths {
  attributes : Attributes
  pixel : Double
  viewport : Viewport
}

///|
fn Lengths::read(self : Lengths, key : String, whole : Double?) -> Double {
  guard self.attributes.get(key) is Some(text) else { return 0.0 }
  match (text.trim().strip_suffix("%"), whole) {
    (Some(share), Some(whole)) =>
      if numbers(share) is [v, ..] {
        v / 100.0 * whole
      } else {
        0.0
      }
    _ => user_units(text, self.pixel).unwrap_or(0.0)
  }
}

///|
fn Lengths::x(self : Lengths, key : String) -> Double {
  self.read(key, self.viewport.width)
}

///|
fn Lengths::y(self : Lengths, key : String) -> Double {
  self.read(key, self.viewport.height)
}

///|
/// A length along no axis: a share is of the diagonal over √2.
fn Lengths::r(self : Lengths, key : String) -> Double {
  let whole = match self.viewport {
    { width: Some(w), height: Some(h), } =>
      Some(vec2(w, h).len() / 1.4142135623730951)
    _ => None
  }
  self.read(key, whole)
}

///|
/// The radii of a rectangle's corners; both 0 where they are square.
fn Lengths::corner(self : Lengths, w : Double, h : Double) -> (Double, Double) {
  let given = (key : String, read : (String) -> Double) => {
    guard self.attributes.get(key) is Some(text) && !numbers(text).is_empty() else {
      return None
    }
    let r = read(key)
    if r >= 0.0 {
      Some(r)
    } else {
      None
    }
  }
  let (rx, ry) = match
    (given("rx", k => self.x(k)), given("ry", k => self.y(k))) {
    (Some(rx), Some(ry)) => (rx, ry)
    (Some(r), None) | (None, Some(r)) => (r, r)
    (None, None) => (0.0, 0.0)
  }
  let (rx, ry) = (smaller(rx, w / 2.0), smaller(ry, h / 2.0))
  if rx > 0.0 && ry > 0.0 {
    (rx, ry)
  } else {
    (0.0, 0.0)
  }
}

///|
/// The declarations of a `style` attribute: names and values, in small letters.
fn Attributes::styles(self : Attributes) -> Array[(String, String)] {
  let out = []
  if self.get("style") is Some(style) {
    for part in style.to_lower().split(";") {
      if part.find(":") is Some(colon) {
        let name = part[:colon].trim().to_owned()
        out.push((name, part[colon + 1:].trim().to_owned()))
      }
    }
  }
  out
}

///|
/// Whether `display: none` hides an element with all it holds.
fn Attributes::hides(self : Attributes) -> Bool {
  let none = (value : String) => {
    let mut value = value.trim()
    while value.strip_suffix("!important") is Some(rest) {
      value = rest
    }
    value.trim() == "none"
  }
  (self.get("display") is Some(value) && none(value.to_lower())) ||
  self.styles().iter().any(s => s.0 == "display" && none(s.1))
}

///|
/// What an element says of its own `visibility`; `None` when it has its parent's.
fn Attributes::shows(self : Attributes) -> Bool? {
  // The outer `None` is a value that means nothing.
  let read = (value : StringView) => {
    match value.trim() {
      "hidden" | "collapse" => Some(Some(false))
      "visible" => Some(Some(true))
      "inherit" => Some(None)
      _ => None
    }
  }
  let mut winner : (Bool, Bool?)? = None
  for s in self.styles() {
    if s.0 != "visibility" {
      continue
    }
    let (word, important) = match s.1.strip_suffix("!important") {
      Some(word) => (word, true)
      None => (s.1[:], false)
    }
    if read(word) is Some(shown) && (important || !(winner is Some((true, _)))) {
      winner = Some((important, shown))
    }
  }
  match (winner, self.get("visibility")) {
    (Some((_, shown)), _) => shown
    (None, Some(value)) => read(value.to_lower()).unwrap_or(None)
    _ => None
  }
}

///|
/// The four numbers of a `viewBox`.
fn Attributes::view_box(self : Attributes) -> Array[Double]? {
  guard self.get("viewBox") is Some(text) else { return None }
  let box = numbers(text)
  if box.length() == 4 {
    Some(box)
  } else {
    None
  }
}

///|
/// The scales and the shift that fit a `viewBox` of `vw` by `vh` into `w` by `h`, as
/// `preserveAspectRatio` says: in the middle and whole, if nothing else.
fn Attributes::fitted(
  self : Attributes,
  w : Double,
  h : Double,
  vw : Double,
  vh : Double,
) -> (Double, Double, Double, Double) {
  let keep = (x : Double, y : Double, cover : Bool) => {
    let k = if cover { larger(w / vw, h / vh) } else { smaller(w / vw, h / vh) }
    (k, k, (w - vw * k) * x, (h - vh * k) * y)
  }
  let text = self.get("preserveAspectRatio").unwrap_or("")
  let words = []
  for
    word in text
    .replace_all(old="\t", new=" ")
    .replace_all(old="\n", new=" ")
    .replace_all(old="\r", new=" ")
    .split(" ") {
    if !word.is_empty() {
      words.push(word.to_owned())
    }
  }
  if words is ["defer", ..] {
    words.remove(0) |> ignore
  }
  let (align, cover) = match words {
    [align] | [align, "meet"] => (align, false)
    [align, "slice"] => (align, true)
    _ => return keep(0.5, 0.5, false)
  }
  if align == "none" {
    return (w / vw, h / vh, 0.0, 0.0)
  }
  let along = (part : StringView) => {
    match part {
      "Min" => Some(0.0)
      "Mid" => Some(0.5)
      "Max" => Some(1.0)
      _ => None
    }
  }
  if align.length() == 8 &&
    align[0] is 'x' &&
    align[4] is 'Y' &&
    along(align[1:4]) is Some(x) &&
    along(align[5:]) is Some(y) {
    keep(x, y, cover)
  } else {
    keep(0.5, 0.5, false)
  }
}
