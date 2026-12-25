// The lines, arcs and curves that an SVG's shapes are, from crates/io/src/svg.rs.

///|
const TOO_FAR : String = "SVG geometry is out of range: a transform or size scales a shape past the largest number SolidCraft can store"

///|
priv struct Out {
  geoms : Array[Geom]
  /// What is to be said of curves.
  curves : Array[String]
  mut pictures : Int32
  mut other_files : Int32
  mut missing : Int32
  /// The texts marked as a template's fields: each one's place in `geoms` and its field's name.
  fields : Array[(Int32, String)]
  /// Whether such a text is kept with no characters, as a blank to fill in.
  keep_blanks : Bool
  /// How many texts have characters after their first ones, which aren't read.
  mut unread : Int32
}

///|
fn check(points : Array[Vec2]) -> Unit raise SvgError {
  if !points.iter().all(p => finite(p.x) && finite(p.y)) {
    raise Invalid(TOO_FAR)
  }
}

///|
/// Add a thing whose numbers are `points`.
fn Out::push(self : Out, g : Geom, points : Array[Vec2]) -> Unit raise SvgError {
  if self.geoms.length() >= @dxf.MAX_ENTITIES {
    raise Invalid(
      "the drawing has more than \{@dxf.MAX_ENTITIES} elements (lines, arcs, shapes and texts): simplify it in its own program, or split it across files",
    )
  }
  check(points)
  self.geoms.push(g)
}

///|
fn Out::line(self : Out, t : Affine, a : Vec2, b : Vec2) -> Unit raise SvgError {
  let (a, b) = (t.apply(a), t.apply(b))
  check([a, b])
  if a.dist(b) > 1.0e-12 {
    self.push(Line(a, b), [a, b])
  }
}

///|
/// A cubic, as pieces the kernel can keep; one that can't be split so stays as it is drawn, with
/// a warning.
fn Out::cubic(
  self : Out,
  t : Affine,
  a : Vec2,
  b : Vec2,
  c : Vec2,
  d : Vec2,
) -> Unit raise SvgError {
  let cubic = (t.apply(a), t.apply(b), t.apply(c), t.apply(d))
  let points = [cubic.0, cubic.1, cubic.2, cubic.3]
  check(points)
  let warn = (what : String) => {
    let at = (p : Vec2) => "(\{@dxf.fixed(p.x, 4)}, \{@dxf.fixed(p.y, 4)})"
    self.curves.push(
      "curve \{self.geoms.length() + 1} of the drawing, from \{at(cubic.0)} to \{at(cubic.3)} mm, \{what}",
    )
  }
  if points.iter().any(p => p.x.abs() > MAX_COORD || p.y.abs() > MAX_COORD) {
    warn("could not be checked: invalid argument")
    self.push(Spline(points~, control=true, degree=3), points)
    return
  }
  for piece in pieces(cubic) {
    let ((a, b, c, d), standing) = piece
    if standing is Chord {
      self.line(shift(0.0, 0.0), a, d)
      continue
    }
    if standing is Refused {
      warn(
        "bends too sharply or slows almost to a stop near an end: SolidCraft's curve check refuses it, so a body made from it will fail. Move its handles away from its ends, or draw it as a line",
      )
    }
    let points = [a, b, c, d]
    self.push(Spline(points~, control=true, degree=3), points)
  }
}

///|
fn Out::quadratic(
  self : Out,
  t : Affine,
  a : Vec2,
  c : Vec2,
  b : Vec2,
) -> Unit raise SvgError {
  let (a, c, b) = (t.apply(a), t.apply(c), t.apply(b))
  if cross(b - a, c - a).abs() < 1.0e-12 {
    self.push(Line(a, b), [a, b])
  } else {
    self.push(Conic(a~, apex=c, b~, rho=0.5), [a, c, b])
  }
}

///|
/// Where a `text` stands, and its font's size.
priv struct Lettering {
  placed : Affine
  at : Vec2
  size : Double
  field : String?
}

///|
/// A text whose characters are complete.
fn Out::text(
  self : Out,
  characters : String,
  place : Lettering,
) -> Unit raise SvgError {
  let text = characters.trim().to_owned()
  if text.is_empty() && !(self.keep_blanks && place.field is Some(_)) {
    return
  }
  let t = place.placed
  let angle = t.vector(vec2(1.0, 0.0)).angle()
  // Stretched letters keep the height square to their line.
  let k = match t.uniform() {
    Some(k) => k
    None => cross(from_angle(angle), t.vector(vec2(0.0, 1.0))).abs()
  }
  let at = t.apply(place.at)
  let height = place.size * 0.7 * k
  self.push(Text(text~, at~, height~, angle~), [at, vec2(height, angle)])
  if place.field is Some(field) {
    self.fields.push((self.geoms.length() - 1, field))
  }
}

///|
/// The part of an ellipse that starts at `start` and sweeps `sweep`, its first axis at `tilt`.
fn Out::elliptic(
  self : Out,
  t : Affine,
  c : Vec2,
  rx : Double,
  ry : Double,
  tilt : Double,
  start : Double,
  sweep : Double,
) -> Unit raise SvgError {
  let u = from_angle(tilt)
  let v = vec2(-u.y, u.x)
  let at = (a : Double) => {
    c + u.scale(rx * @det.cos(a)) + v.scale(ry * @det.sin(a))
  }
  let whole = sweep.abs() >= TAU - 1.0e-9
  let centre = t.apply(c)
  if (rx - ry).abs() < 1.0e-9 * larger(rx, ry) && t.uniform() is Some(k) {
    if whole {
      let r = rx * k
      return self.push(Circle(centre, r), [centre, vec2(r, r)])
    }
    let (p, q) = (t.apply(at(start)), t.apply(at(start + sweep)))
    let (a, b) = if (sweep > 0.0) != t.flips() { (p, q) } else { (q, p) }
    return self.push(Arc(c=centre, a~, b~), [centre, a, b])
  }
  if whole {
    // It is an ellipse again: its axes are where it is farthest and nearest.
    let mut major = centre
    let mut minor = @double.infinity
    for i in 0..<720 {
      let p = t.apply(at(i.to_double() / 720.0 * TAU))
      let r = p.dist(centre)
      if r > major.dist(centre) {
        major = p
      }
      minor = smaller(r, minor)
    }
    return self.push(Ellipse(c=centre, major~, minor~), [
      centre,
      major,
      vec2(minor, minor),
    ])
  }
  let turns = (sweep.abs() / (PI / 2.0)).ceil()
  let n = if turns > 1.0 { turns.to_int() } else { 1 }
  let step = sweep / n.to_double()
  let k = 4.0 / 3.0 * @det.tan(step / 4.0)
  let slope = (a : Double) => {
    u.scale(-rx * @det.sin(a)) + v.scale(ry * @det.cos(a))
  }
  for i in 0..<n {
    let a = start + step * i.to_double()
    let b = start + step * (i + 1).to_double()
    let (p, q) = (at(a), at(b))
    self.cubic(t, p, p + slope(a).scale(k), q - slope(b).scale(k), q)
  }
}

///|
/// An arc of a path, given by its ends (SVG 1.1, F.6.5).
fn Out::arc(
  self : Out,
  t : Affine,
  p : Vec2,
  rx : Double,
  ry : Double,
  degrees : Double,
  large : Bool,
  sweep : Bool,
  q : Vec2,
) -> Unit raise SvgError {
  if p.dist(q) < 1.0e-12 {
    return
  }
  let mut rx = rx.abs()
  let mut ry = ry.abs()
  if rx < 1.0e-12 || ry < 1.0e-12 {
    return self.line(t, p, q)
  }
  let tilt = radians(degrees)
  let (s, c) = @det.sin_cos(tilt)
  let half = (p - q).scale(0.5)
  let (x, y) = (c * half.x + s * half.y, -s * half.x + c * half.y)
  let over = x / rx * (x / rx) + y / ry * (y / ry)
  if over > 1.0 {
    rx *= over.sqrt()
    ry *= over.sqrt()
  }
  let above = larger(rx * rx * ry * ry - rx * rx * y * y - ry * ry * x * x, 0.0)
  let below = rx * rx * y * y + ry * ry * x * x
  let k = if below > 0.0 { (above / below).sqrt() } else { 0.0 }
  let k = if large == sweep { -k } else { k }
  let (cx, cy) = (k * rx * y / ry, -k * ry * x / rx)
  let centre = vec2(c * cx - s * cy, s * cx + c * cy) + (p + q).scale(0.5)
  let between = (a : Vec2, b : Vec2) => @det.atan2(cross(a, b), dot(a, b))
  let from = vec2((x - cx) / rx, (y - cy) / ry)
  let to = vec2((-x - cx) / rx, (-y - cy) / ry)
  let start = between(vec2(1.0, 0.0), from)
  let turn = between(from, to)
  let turn = if !sweep && turn > 0.0 {
    turn - TAU
  } else if sweep && turn < 0.0 {
    turn + TAU
  } else {
    turn
  }
  self.elliptic(t, centre, rx, ry, tilt, start, turn)
}

///|
/// The commands of a path's `d`, each a letter with its numbers.
fn commands(d : String) -> Array[(UInt16, Array[Double])] {
  let out = []
  let mut start = -1
  let finish = (start : Int32, end : Int32) => {
    if start >= 0 {
      let flags = d[start] is ('a' | 'A')
      out.push((d[start], numbers(d[start + 1:end], flags~)))
    }
  }
  for i in 0..<d.length() {
    if d[i] is ('a'..<='d' | 'f'..<='z' | 'A'..<='D' | 'F'..<='Z') {
      finish(start, i)
      start = i
    }
  }
  finish(start, d.length())
  out
}

///|
fn Out::path(self : Out, t : Affine, d : String) -> Unit raise SvgError {
  let mut p = vec2(0.0, 0.0)
  let mut start = p
  // The control before the last point, of a cubic and of a quadratic.
  let mut last_cubic : Vec2? = None
  let mut last_quadratic : Vec2? = None
  for command in commands(d) {
    let (letter, n) = command
    let relative = letter >= 'a'
    let kind = if relative { letter - 32 } else { letter }
    let count = match kind {
      'Z' => {
        self.line(t, p, start)
        p = start
        last_cubic = None
        last_quadratic = None
        continue
      }
      'M' | 'L' | 'T' => 2
      'H' | 'V' => 1
      'C' => 6
      'S' | 'Q' => 4
      'A' => 7
      _ => continue
    }
    for k in 0..<(n.length() / count) {
      let a = n[k * count:(k + 1) * count]
      let from = p
      let origin = if relative { from } else { vec2(0.0, 0.0) }
      let at = (i : Int32) => vec2(a[i], a[i + 1]) + origin
      let opposite = (control : Vec2?) => {
        match control {
          Some(c) => from.scale(2.0) - c
          None => from
        }
      }
      let mut cubic = None
      let mut quadratic = None
      p = match kind {
        'M' | 'L' => at(0)
        'H' => vec2(a[0] + origin.x, from.y)
        'V' => vec2(from.x, a[0] + origin.y)
        'C' => at(4)
        'S' | 'Q' => at(2)
        'T' => at(0)
        _ => at(5)
      }
      match kind {
        'M' if k == 0 => start = p
        'C' => {
          self.cubic(t, from, at(0), at(2), p)
          cubic = Some(at(2))
        }
        'S' => {
          self.cubic(t, from, opposite(last_cubic), at(0), p)
          cubic = Some(at(0))
        }
        'Q' | 'T' => {
          let c = if kind is 'Q' { at(0) } else { opposite(last_quadratic) }
          self.quadratic(t, from, c, p)
          quadratic = Some(c)
        }
        'A' => self.arc(t, from, a[0], a[1], a[2], a[3] != 0.0, a[4] != 0.0, p)
        _ => self.line(t, from, p)
      }
      last_cubic = cubic
      last_quadratic = quadratic
    }
  }
}

///|
/// Draw a path or a basic shape; anything else is nothing.
fn Out::shape(
  self : Out,
  name : String,
  a : Attributes,
  l : Lengths,
  t : Affine,
) -> Unit raise SvgError {
  match name {
    "path" => self.path(t, a.get("d").unwrap_or(""))
    "line" =>
      self.line(t, vec2(l.x("x1"), l.y("y1")), vec2(l.x("x2"), l.y("y2")))
    "rect" => {
      let (x, y, w, h) = (l.x("x"), l.y("y"), l.x("width"), l.y("height"))
      if w > 0.0 && h > 0.0 {
        let (rx, ry) = l.corner(w, h)
        // Each side ends where its corner starts, whose centre is third.
        let (left, right) = (x + rx, x + w - rx)
        let (top, bottom) = (y + ry, y + h - ry)
        let sides = [
          (vec2(left, y), vec2(right, y), vec2(right, top)),
          (vec2(x + w, top), vec2(x + w, bottom), vec2(right, bottom)),
          (vec2(right, y + h), vec2(left, y + h), vec2(left, bottom)),
          (vec2(x, bottom), vec2(x, top), vec2(left, top)),
        ]
        for i, side in sides {
          self.line(t, side.0, side.1)
          if rx > 0.0 {
            let start = (i.to_double() - 1.0) * (PI / 2.0)
            self.elliptic(t, side.2, rx, ry, 0.0, start, PI / 2.0)
          }
        }
      }
    }
    "circle" => {
      let r = l.r("r")
      if r > 0.0 {
        self.elliptic(t, vec2(l.x("cx"), l.y("cy")), r, r, 0.0, 0.0, TAU)
      }
    }
    "ellipse" => {
      let (rx, ry) = (l.x("rx"), l.y("ry"))
      if rx > 0.0 && ry > 0.0 {
        self.elliptic(t, vec2(l.x("cx"), l.y("cy")), rx, ry, 0.0, 0.0, TAU)
      }
    }
    "polyline" | "polygon" => {
      let n = numbers(a.get("points").unwrap_or(""))
      let points = Array::makei(n.length() / 2, i => {
        vec2(n[2 * i], n[2 * i + 1])
      })
      for i in 1..<points.length() {
        self.line(t, points[i - 1], points[i])
      }
      if name == "polygon" && !points.is_empty() {
        self.line(t, points[points.length() - 1], points[0])
      }
    }
    _ => ()
  }
}
