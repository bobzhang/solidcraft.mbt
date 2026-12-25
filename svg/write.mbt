// Ported from crates/io/src/svg_out.rs: a sketch as an SVG drawing at its real size. The file's
// width and height carry the unit, its viewBox is the same size without one, and y points down.

///|
/// How far a curve written as lines may lie from itself, in millimetres.
const FLATTEN_TOL : Double = 0.01

///|
/// The width of the lines, in millimetres.
const STROKE_MM : Double = 0.1

///|
/// One thing in the drawing, in millimetres with y up.
pub(all) enum Shape {
  Line(Vec2, Vec2)
  Circle(Vec2, Double)
  /// Counter-clockwise from `a` to `b`; the same point twice is a full circle.
  Arc(c~ : Vec2, a~ : Vec2, b~ : Vec2)
  /// The pieces of one curve end to end, closed when it ends where it starts.
  Curve(Array[Seg2])
  /// A closed outline and the holes in it.
  Region(outer~ : Loop2, holes~ : Array[Loop2])
}

///|
/// A unit by its name: how a file writes it, and how many of it a millimetre is.
pub fn unit(name : String) -> (String, Double)? {
  match name.to_lower() {
    "mm" => Some(("mm", 1.0))
    "cm" => Some(("cm", 0.1))
    "in" | "inch" => Some(("in", 1.0 / 25.4))
    _ => None
  }
}

///|
/// The box round what is drawn.
priv struct Bounds {
  mut min : Vec2
  mut max : Vec2
  mut any : Bool
}

///|
fn Bounds::add(self : Bounds, p : Vec2) -> Unit {
  let least = (a : Double, b : Double) => {
    if a.is_nan() || b < a {
      b
    } else {
      a
    }
  }
  let most = (a : Double, b : Double) => if a.is_nan() || b > a { b } else { a }
  self.min = vec2(least(self.min.x, p.x), least(self.min.y, p.y))
  self.max = vec2(most(self.max.x, p.x), most(self.max.y, p.y))
  self.any = true
}

///|
/// An arc's ends and where it is furthest along an axis.
fn Bounds::add_arc(
  self : Bounds,
  c : Vec2,
  r : Double,
  start : Double,
  sweep : Double,
) -> Unit {
  self.add(c + from_angle(start).scale(r))
  self.add(c + from_angle(start + sweep).scale(r))
  for k in 0..<4 {
    let at = k.to_double() * (PI / 2.0)
    if rem_euclid(at - start, TAU) <= sweep {
      self.add(c + from_angle(at).scale(r))
    }
  }
}

///|
fn Bounds::add_segs(self : Bounds, segs : Array[Seg2]) -> Unit {
  for s in segs {
    match s {
      Line(a~, b~) => {
        self.add(a)
        self.add(b)
      }
      Arc(center~, radius~, start~, sweep~) =>
        if sweep >= 0.0 {
          self.add_arc(center, radius, start, sweep)
        } else {
          self.add_arc(center, radius, start + sweep, -sweep)
        }
      _ =>
        for p in s.polyline(FLATTEN_TOL) {
          self.add(p)
        }
    }
  }
}

///|
/// Where the arc about `c` from `a` to `b` starts, and how far it turns counter-clockwise.
fn arc_angles(c : Vec2, a : Vec2, b : Vec2) -> (Double, Double) {
  let start = (a - c).angle()
  let sweep = rem_euclid((b - c).angle() - start, TAU)
  (start, if sweep < 1.0e-12 { TAU } else { sweep })
}

///|
/// A number with at most four decimals and no zeros at its end.
fn num(v : Double) -> String {
  let s = @dxf.fixed(v, 4)
  let mut end = s.length()
  while s.get_char(end - 1) is Some('0') {
    end -= 1
  }
  if s.get_char(end - 1) is Some('.') {
    end -= 1
  }
  let s = s[:end].to_owned()
  if s == "-0" {
    "0"
  } else {
    s
  }
}

///|
/// Where a point of the sketch lands: from the drawing's lower left, y flipped, in the unit.
priv struct Page {
  left : Double
  top : Double
  k : Double
}

///|
fn Page::xy(self : Page, p : Vec2) -> String {
  "\{num((p.x - self.left) * self.k)} \{num((self.top - p.y) * self.k)}"
}

///|
fn Page::len(self : Page, v : Double) -> String {
  num(v * self.k)
}

///|
fn Page::arc_to(self : Page, r : Double, sweep : Double, to : Vec2) -> String {
  let large = if sweep.abs() > PI { 1 } else { 0 }
  let flag = if sweep < 0.0 { 1 } else { 0 }
  let r = self.len(r)
  "A\{r} \{r} 0 \{large} \{flag} \{self.xy(to)}"
}

///|
fn Page::circle(self : Page, c : Vec2, r : Double) -> String {
  let x = num((c.x - self.left) * self.k)
  let y = num((self.top - c.y) * self.k)
  "<circle cx=\"\{x}\" cy=\"\{y}\" r=\"\{self.len(r)}\"/>"
}

///|
/// Pieces end to end as a part of a path.
fn Page::segs(self : Page, segs : Array[Seg2]) -> String {
  let out = StringBuilder()
  if segs.get(0) is Some(first) {
    out.write_string("M\{self.xy(first.start())}")
  }
  for s in segs {
    self.piece(s, out)
  }
  out.to_string()
}

///|
fn Page::closed(self : Page, l : Loop2) -> String {
  if l.segs.is_empty() {
    ""
  } else {
    self.segs(l.segs) + "Z"
  }
}

///|
/// One piece from where the path is to its end, as what it is wherever SVG has that.
fn Page::piece(self : Page, s : Seg2, out : StringBuilder) -> Unit {
  match s {
    Line(b~, ..) => out.write_string("L\{self.xy(b)}")
    Arc(center~, radius~, start~, sweep~) => {
      let at = (angle : Double) => center + from_angle(angle).scale(radius)
      if (sweep.abs() - TAU).abs() < 1.0e-9 {
        // A full circle is two half turns.
        let way = if sweep >= 0.0 { PI } else { -PI }
        out.write_string(self.arc_to(radius, way, at(start + way)))
        out.write_string(self.arc_to(radius, way, at(start)))
      } else {
        out.write_string(self.arc_to(radius, sweep, at(start + sweep)))
      }
    }
    Cubic(p1~, p2~, p3~, ..) =>
      out.write_string("C\{self.xy(p1)} \{self.xy(p2)} \{self.xy(p3)}")
    Conic(apex~, b~, w=1.0, ..) =>
      out.write_string("Q\{self.xy(apex)} \{self.xy(b)}")
    _ => {
      if self.elliptic_arc(s) is Some(arc) {
        out.write_string(arc)
        return
      }
      for i, p in s.polyline(FLATTEN_TOL) {
        if i > 0 {
          out.write_string("L\{self.xy(p)}")
        }
      }
    }
  }
}

///|
fn Page::elliptic_arc(self : Page, s : Seg2) -> String? {
  guard s is Conic(a~, apex~, b~, w~) &&
    @dxf.ellipse_arc(a, apex, b, w) is Some(arc) else {
    return None
  }
  let rx = arc.major.len()
  let sweep = arc.end - arc.start
  guard finite(rx) &&
    rx > 0.0 &&
    finite(sweep) &&
    sweep != 0.0 &&
    sweep.abs() < TAU else {
    return None
  }
  let rotation = num(-(arc.major.angle() * (180.0 / PI)))
  let large = if sweep.abs() > PI { 1 } else { 0 }
  let flag = if sweep < 0.0 { 1 } else { 0 }
  Some(
    "A\{self.len(rx)} \{self.len(rx * arc.ratio)} \{rotation} \{large} \{flag} \{self.xy(b)}",
  )
}

///|
/// The shapes as an SVG drawing in `unit`, `per_mm` of which a millimetre is.
pub fn write(
  shapes : Array[Shape],
  unit : String,
  per_mm : Double,
) -> String raise SvgError {
  let bounds : Bounds = {
    min: vec2(@double.max_value, @double.max_value),
    max: vec2(@double.min_value, @double.min_value),
    any: false,
  }
  for shape in shapes {
    match shape {
      Line(p, q) => {
        bounds.add(p)
        bounds.add(q)
      }
      Circle(c, r) => {
        bounds.add(c + vec2(r, r))
        bounds.add(c - vec2(r, r))
      }
      Arc(c~, a~, b~) => {
        let (start, sweep) = arc_angles(c, a, b)
        bounds.add_arc(c, c.dist(a), start, sweep)
      }
      Curve(segs) => bounds.add_segs(segs)
      Region(outer~, holes~) => {
        bounds.add_segs(outer.segs)
        for hole in holes {
          bounds.add_segs(hole.segs)
        }
      }
    }
  }
  guard bounds.any else {
    raise Invalid("nothing to export: the sketch has no visible curves")
  }
  let w = (bounds.max.x - bounds.min.x) * per_mm
  let h = (bounds.max.y - bounds.min.y) * per_mm
  guard finite(w) && finite(h) && finite(per_mm) && per_mm > 0.0 else {
    raise Invalid("the sketch has a coordinate that is not a finite number")
  }
  guard w > 0.0 && h > 0.0 else {
    raise Invalid(
      "the visible curves have no width or no height, so the SVG would have no size",
    )
  }
  let page : Page = { left: bounds.min.x, top: bounds.max.y, k: per_mm, }
  let (w, h) = (num(w), num(h))
  let out = StringBuilder()
  let line = (s : String) => {
    out.write_string(s)
    out.write_char('\n')
  }
  line("<?xml version=\"1.0\" encoding=\"UTF-8\"?>")
  line(
    "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\{w}\{unit}\" height=\"\{h}\{unit}\" viewBox=\"0 0 \{w} \{h}\">",
  )
  line(
    "<g fill=\"none\" stroke=\"#000000\" stroke-width=\"\{page.len(STROKE_MM)}\">",
  )
  for shape in shapes {
    match shape {
      Line(p, q) => line("<path d=\"M\{page.xy(p)}L\{page.xy(q)}\"/>")
      Circle(c, r) => line(page.circle(c, r))
      Arc(c~, a~, b~) => {
        let (start, sweep) = arc_angles(c, a, b)
        let r = c.dist(a)
        if (sweep - TAU).abs() < 1.0e-9 {
          line(page.circle(c, r))
        } else {
          let end = c + from_angle(start + sweep).scale(r)
          line("<path d=\"M\{page.xy(a)}\{page.arc_to(r, sweep, end)}\"/>")
        }
      }
      Curve(segs) => {
        guard segs.get(0) is Some(first) else { continue }
        let (from, to) = (first.start(), segs[segs.length() - 1].end())
        let close = if from.dist(to) <= 1.0e-9 * (1.0 + from.len()) {
          "Z"
        } else {
          ""
        }
        line("<path d=\"\{page.segs(segs)}\{close}\"/>")
      }
      Region(outer~, holes~) => {
        let d = StringBuilder()
        d.write_string(page.closed(outer))
        for hole in holes {
          d.write_string(page.closed(hole))
        }
        line("<path d=\"\{d.to_string()}\"/>")
      }
    }
  }
  line("</g>")
  line("</svg>")
  out.to_string()
}
