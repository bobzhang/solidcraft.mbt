// Ported from crates/geom/src/gdt/geometry.rs and geometry/provisional.rs: the strokes of tolerance
// frames and datum boxes, their symbols and their single-stroke letters.

///|
/// The gap between letters and the widths of the signs, in heights of the letters.
const GDT_GAP_H : Double = 0.2

///|
/// A letter's or a digit's strokes in its height, from its lower-left corner.
fn gdt_letter(c : Char) -> Array[Array[(Double, Double)]]? {
  let paths : Array[Array[(Double, Double)]] = match c {
    '0' =>
      [
        [
          (0.15, 0.0),
          (0.0, 0.2),
          (0.0, 0.8),
          (0.15, 1.0),
          (0.45, 1.0),
          (0.6, 0.8),
          (0.6, 0.2),
          (0.45, 0.0),
          (0.15, 0.0),
        ],
      ]
    '1' => [[(0.1, 0.75), (0.3, 1.0), (0.3, 0.0)], [(0.05, 0.0), (0.55, 0.0)]]
    '2' =>
      [
        [
          (0.0, 0.8),
          (0.15, 1.0),
          (0.45, 1.0),
          (0.6, 0.8),
          (0.6, 0.65),
          (0.0, 0.0),
          (0.6, 0.0),
        ],
      ]
    '3' =>
      [
        [
          (0.0, 1.0),
          (0.6, 1.0),
          (0.3, 0.55),
          (0.6, 0.35),
          (0.6, 0.15),
          (0.45, 0.0),
          (0.0, 0.0),
        ],
      ]
    '4' => [[(0.45, 0.0), (0.45, 1.0), (0.0, 0.3), (0.6, 0.3)]]
    '5' =>
      [
        [
          (0.6, 1.0),
          (0.0, 1.0),
          (0.0, 0.55),
          (0.45, 0.55),
          (0.6, 0.4),
          (0.6, 0.15),
          (0.45, 0.0),
          (0.0, 0.0),
        ],
      ]
    '6' =>
      [
        [
          (0.6, 1.0),
          (0.15, 1.0),
          (0.0, 0.75),
          (0.0, 0.15),
          (0.15, 0.0),
          (0.45, 0.0),
          (0.6, 0.15),
          (0.6, 0.4),
          (0.45, 0.55),
          (0.0, 0.55),
        ],
      ]
    '7' => [[(0.0, 1.0), (0.6, 1.0), (0.15, 0.0)]]
    '8' =>
      [
        [
          (0.15, 0.5),
          (0.0, 0.7),
          (0.0, 0.85),
          (0.15, 1.0),
          (0.45, 1.0),
          (0.6, 0.85),
          (0.6, 0.7),
          (0.45, 0.5),
          (0.15, 0.5),
          (0.0, 0.3),
          (0.0, 0.15),
          (0.15, 0.0),
          (0.45, 0.0),
          (0.6, 0.15),
          (0.6, 0.3),
          (0.45, 0.5),
        ],
      ]
    '9' =>
      [
        [
          (0.6, 0.45),
          (0.15, 0.45),
          (0.0, 0.6),
          (0.0, 0.85),
          (0.15, 1.0),
          (0.45, 1.0),
          (0.6, 0.85),
          (0.6, 0.25),
          (0.45, 0.0),
          (0.0, 0.0),
        ],
      ]
    'A' => [[(0.0, 0.0), (0.3, 1.0), (0.6, 0.0)], [(0.15, 0.5), (0.45, 0.5)]]
    'B' =>
      [
        [(0.0, 0.0), (0.0, 1.0), (0.4, 1.0), (0.6, 0.8), (0.4, 0.5), (0.0, 0.5)],
        [(0.4, 0.5), (0.6, 0.3), (0.4, 0.0), (0.0, 0.0)],
      ]
    'C' =>
      [
        [
          (0.6, 0.85),
          (0.45, 1.0),
          (0.15, 1.0),
          (0.0, 0.8),
          (0.0, 0.2),
          (0.15, 0.0),
          (0.45, 0.0),
          (0.6, 0.15),
        ],
      ]
    'D' =>
      [
        [
          (0.0, 0.0),
          (0.0, 1.0),
          (0.3, 1.0),
          (0.6, 0.7),
          (0.6, 0.3),
          (0.3, 0.0),
          (0.0, 0.0),
        ],
      ]
    'E' =>
      [
        [(0.6, 1.0), (0.0, 1.0), (0.0, 0.0), (0.6, 0.0)],
        [(0.0, 0.5), (0.45, 0.5)],
      ]
    'F' => [[(0.0, 0.0), (0.0, 1.0), (0.6, 1.0)], [(0.0, 0.5), (0.45, 0.5)]]
    'G' =>
      [
        [
          (0.6, 0.85),
          (0.45, 1.0),
          (0.15, 1.0),
          (0.0, 0.8),
          (0.0, 0.2),
          (0.15, 0.0),
          (0.6, 0.0),
          (0.6, 0.5),
          (0.35, 0.5),
        ],
      ]
    'H' =>
      [
        [(0.0, 0.0), (0.0, 1.0)],
        [(0.6, 0.0), (0.6, 1.0)],
        [(0.0, 0.5), (0.6, 0.5)],
      ]
    'J' => [[(0.0, 0.2), (0.15, 0.0), (0.4, 0.0), (0.55, 0.2), (0.55, 1.0)]]
    'K' => [[(0.0, 0.0), (0.0, 1.0)], [(0.6, 1.0), (0.0, 0.45), (0.6, 0.0)]]
    'L' => [[(0.0, 1.0), (0.0, 0.0), (0.6, 0.0)]]
    'M' => [[(0.0, 0.0), (0.0, 1.0), (0.3, 0.45), (0.6, 1.0), (0.6, 0.0)]]
    'N' => [[(0.0, 0.0), (0.0, 1.0), (0.6, 0.0), (0.6, 1.0)]]
    'P' =>
      [
        [
          (0.0, 0.0),
          (0.0, 1.0),
          (0.4, 1.0),
          (0.6, 0.8),
          (0.6, 0.65),
          (0.4, 0.5),
          (0.0, 0.5),
        ],
      ]
    'R' =>
      [
        [
          (0.0, 0.0),
          (0.0, 1.0),
          (0.4, 1.0),
          (0.6, 0.8),
          (0.6, 0.65),
          (0.4, 0.5),
          (0.0, 0.5),
        ],
        [(0.3, 0.5), (0.6, 0.0)],
      ]
    'S' =>
      [
        [
          (0.6, 0.85),
          (0.45, 1.0),
          (0.15, 1.0),
          (0.0, 0.8),
          (0.0, 0.65),
          (0.6, 0.35),
          (0.6, 0.2),
          (0.45, 0.0),
          (0.15, 0.0),
          (0.0, 0.15),
        ],
      ]
    'T' => [[(0.0, 1.0), (0.6, 1.0)], [(0.3, 1.0), (0.3, 0.0)]]
    'U' =>
      [
        [
          (0.0, 1.0),
          (0.0, 0.2),
          (0.15, 0.0),
          (0.45, 0.0),
          (0.6, 0.2),
          (0.6, 1.0),
        ],
      ]
    'V' => [[(0.0, 1.0), (0.3, 0.0), (0.6, 1.0)]]
    'W' => [[(0.0, 1.0), (0.15, 0.0), (0.3, 0.55), (0.45, 0.0), (0.6, 1.0)]]
    'X' => [[(0.0, 0.0), (0.6, 1.0)], [(0.0, 1.0), (0.6, 0.0)]]
    'Y' => [[(0.0, 1.0), (0.3, 0.5), (0.6, 1.0)], [(0.3, 0.5), (0.3, 0.0)]]
    'Z' => [[(0.0, 1.0), (0.6, 1.0), (0.0, 0.0), (0.6, 0.0)]]
    _ => return None
  }
  Some(paths)
}

///|
fn gdt_width(c : Char, asme : Bool) -> Double raise DrawingError {
  match c {
    'Ⓜ' | 'Ⓛ' | 'Ⓟ' => 1.2
    '⌀' => if asme { 0.9 } else { 0.7 }
    '.' => 0.2
    '0'..<='9' | 'A'..<='Z' => 0.6
    _ => raise Invalid("unsupported character in the bounded symbol alphabet")
  }
}

///|
fn gdt_text_width(
  text : String,
  h : Double,
  asme : Bool,
) -> Double raise DrawingError {
  let mut width = 0.0
  for i, c in text.to_array() {
    if i > 0 {
      width += GDT_GAP_H * h
    }
    width += gdt_width(c, asme) * h
  }
  width
}

///|
/// The strokes of a frame or a datum box, its lower-left corner at the origin.
priv struct GdtPen {
  h : Double
  asme : Bool
  items : Array[Item]
}

///|
fn GdtPen::stroke(self : GdtPen, path : Array[Seg2], closed : Bool) -> Unit {
  self.items.push(Stroke(path~, closed~, width=self.h / 10.0, pattern=None))
}

///|
fn GdtPen::line(self : GdtPen, a : Vec2, b : Vec2) -> Unit {
  self.stroke([Line(a~, b~)], false)
}

///|
fn GdtPen::path(
  self : GdtPen,
  points : Array[(Double, Double)],
  origin : Vec2,
  scale : Double,
  closed : Bool,
) -> Unit {
  let points = points.map(p => origin + vec2(p.0, p.1).scale(scale))
  let path : Array[Seg2] = []
  for i in 1..<points.length() {
    path.push(Line(a=points[i - 1], b=points[i]))
  }
  if closed {
    path.push(Line(a=points[points.length() - 1], b=points[0]))
  }
  self.stroke(path, closed)
}

///|
fn GdtPen::arc(
  self : GdtPen,
  center : Vec2,
  radius : Double,
  sweep : Double,
) -> Unit {
  self.stroke([Arc(center~, radius~, start=0.0, sweep~)], sweep == TAU)
}

///|
fn GdtPen::rectangle(self : GdtPen, width : Double, height : Double) -> Unit {
  self.path(
    [(0.0, 0.0), (width, 0.0), (width, height), (0.0, height)],
    vec2(0.0, 0.0),
    1.0,
    true,
  )
}

///|
fn GdtPen::letter(
  self : GdtPen,
  c : Char,
  origin : Vec2,
  h : Double,
) -> Unit raise DrawingError {
  if c == '.' {
    self.arc(origin + vec2(0.1, 0.05).scale(h), 0.05 * h, TAU)
    return
  }
  guard gdt_letter(c) is Some(paths) else {
    raise Invalid("unsupported character in the bounded symbol alphabet")
  }
  for points in paths {
    self.path(points, origin, h, false)
  }
}

///|
fn GdtPen::text(
  self : GdtPen,
  text : String,
  origin : Vec2,
) -> Unit raise DrawingError {
  let h = self.h
  let mut x = origin.x
  for c in text {
    let origin = vec2(x, origin.y)
    match c {
      '⌀' if !self.asme => {
        self.arc(origin + vec2(0.35, 0.5).scale(h), 0.3 * h, TAU)
        let a = origin + vec2(0.2, 0.05).scale(h)
        let b = origin + vec2(0.5, 0.95).scale(h)
        self.line(a, b)
        for center in [a, b] {
          self.items.push(
            Fill([[Arc(center~, radius=h / 20.0, start=0.0, sweep=TAU)]]),
          )
        }
      }
      '⌀' => {
        self.arc(origin + vec2(0.45, 0.5).scale(h), 0.4 * h, TAU)
        self.path([(0.05, 0.0), (0.85, 1.0)], origin, h, false)
      }
      'Ⓜ' | 'Ⓛ' | 'Ⓟ' => {
        self.arc(origin + vec2(0.6, 0.5).scale(h), 0.6 * h, TAU)
        let letter = match c {
          'Ⓜ' => 'M'
          'Ⓛ' => 'L'
          _ => 'P'
        }
        self.letter(letter, origin + vec2(0.405, 0.175).scale(h), 0.65 * h)
      }
      _ => self.letter(c, origin, h)
    }
    x += (gdt_width(c, self.asme) + GDT_GAP_H) * h
  }
}

///|
/// A characteristic's symbol round `center`.
fn GdtPen::characteristic(
  self : GdtPen,
  what : Characteristic,
  center : Vec2,
) -> Unit {
  let h = self.h
  let at = (x : Double, y : Double) => center + vec2(x, y).scale(h)
  match what {
    Straightness => self.line(at(-0.7, 0.0), at(0.7, 0.0))
    Flatness =>
      self.path(
        [(-0.7, -0.35), (0.3, -0.35), (0.7, 0.35), (-0.3, 0.35)],
        center,
        h,
        true,
      )
    Roundness => self.arc(center, h / 2.0, TAU)
    Cylindricity => {
      self.arc(center, 0.4 * h, TAU)
      self.line(at(-0.75, -0.5), at(-0.45, 0.5))
      self.line(at(0.45, -0.5), at(0.75, 0.5))
    }
    LineProfile | SurfaceProfile => {
      self.arc(at(0.0, -0.35), 0.7 * h, PI)
      if what is SurfaceProfile {
        self.line(at(-0.7, -0.35), at(0.7, -0.35))
      }
    }
    Parallelism => {
      self.line(at(-0.5, -0.5), at(0.0, 0.5))
      self.line(at(0.0, -0.5), at(0.5, 0.5))
    }
    Perpendicularity => {
      self.line(at(-0.6, -0.5), at(0.6, -0.5))
      self.line(at(0.0, -0.5), at(0.0, 0.5))
    }
    Angularity =>
      self.path([(0.65, -0.5), (-0.65, -0.5), (0.05, 0.5)], center, h, false)
    Position => {
      self.arc(center, 0.4 * h, TAU)
      self.line(at(-0.65, 0.0), at(0.65, 0.0))
      self.line(at(0.0, -0.65), at(0.0, 0.65))
    }
    Concentricity => {
      self.arc(center, 0.5 * h, TAU)
      self.arc(center, 0.25 * h, TAU)
    }
    Symmetry => {
      self.line(at(-0.65, 0.0), at(0.65, 0.0))
      for y in [-0.35, 0.35] {
        self.line(at(-0.45, y), at(0.45, y))
      }
    }
    CircularRunout | TotalRunout => {
      let offsets = if what is TotalRunout { [-0.2, 0.2] } else { [0.0] }
      for x in offsets {
        self.line(at(x - 0.35, -0.5), at(x + 0.35, 0.5))
        let (a, b, c) = (
          at(x - 0.02, 0.35),
          at(x + 0.35, 0.5),
          at(x + 0.33, 0.1),
        )
        self.items.push(Fill([[Line(a~, b~), Line(a=b, b=c), Line(a=c, b=a)]]))
      }
      if what is TotalRunout {
        self.line(at(-0.55, -0.5), at(-0.15, -0.5))
      }
    }
  }
}

///|
/// The clear space beside a compartment's text.
fn gdt_inset(h : Double) -> Double {
  let d = h / 10.0
  fmax(2.0 * d, 0.7) + 2.5 * d
}

///|
/// A tolerance frame's strokes for letters `h` high and its size, its numbers in a unit `per_mm`
/// of which are a millimetre.
fn ToleranceFrame::layout(
  self : ToleranceFrame,
  h : Double,
  per_mm : Double,
) -> (Array[Item], Vec2) raise DrawingError {
  let cells = self.cells(per_mm)
  let pen : GdtPen = { h, asme: self.asme, items: [], }
  let mut x = 0.0
  for i, cell in cells {
    let width = if i == 0 {
      2.0 * h
    } else {
      gdt_text_width(cell, h, self.asme) + 2.0 * gdt_inset(h)
    }
    if i == 0 {
      pen.characteristic(self.characteristic, vec2(h, h))
    } else {
      pen.text(
        cell,
        vec2(x + (width - gdt_text_width(cell, h, self.asme)) / 2.0, h / 2.0),
      )
    }
    x += width
    if i + 1 < cells.length() {
      pen.line(vec2(x, 0.0), vec2(x, 2.0 * h))
    }
  }
  pen.rectangle(x, 2.0 * h)
  (pen.items, vec2(x, 2.0 * h))
}

///|
/// A datum's box with its letters, and its size.
fn datum_box(
  letters : String,
  h : Double,
  asme : Bool,
) -> (Array[Item], Vec2) raise DrawingError {
  check_datum_letters(letters)
  let text = gdt_text_width(letters, h, asme)
  let width = fmax(text + 2.0 * gdt_inset(h), 2.0 * h)
  let pen : GdtPen = { h, asme, items: [], }
  pen.rectangle(width, 2.0 * h)
  pen.text(letters, vec2((width - text) / 2.0, h / 2.0))
  (pen.items, vec2(width, 2.0 * h))
}
