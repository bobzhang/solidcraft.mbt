// Ported from crates/doc/src/drawing/cutting_line.rs: the line across a view a section view is
// cut along.

///|
/// How near square or parallel two pieces of a cutting line are, by the cosine or sine of their
/// angle.
const CUT_PARALLEL : Double = 1.0e-9

///|
const MAX_CUT_NUMBER : Double = 1.0e12

///|
const MAX_CUT_POINTS : Int32 = 32

///|
/// The shortest piece of a cutting line, in millimetres.
const MIN_CUT_LENGTH : Double = 1.0e-6

///|
/// A cutting line's shape: straight; to the middle and square away; stepped; two arms about a
/// centre.
#derive(Eq, @debug.Debug)
pub(all) enum SectionKind {
  Full
  Half
  Offset
  Aligned
}

///|
/// A cutting line on the plane of the view it crosses, in millimetres of the model. Its arrows
/// point to its left or its right, walked from its first point: to the side that is kept.
#derive(Eq, @debug.Debug)
pub struct CuttingLine {
  kind : SectionKind
  points : Array[Vec2]
  left : Bool
}

///|
fn cross(a : Vec2, b : Vec2) -> Double {
  a.x * b.y - a.y * b.x
}

///|
fn SectionKind::name(self : SectionKind) -> String {
  match self {
    Full => "full"
    Half => "half"
    Offset => "offset"
    Aligned => "aligned"
  }
}

///|
/// The line through `points`, checked.
pub fn CuttingLine::new(
  kind : SectionKind,
  points : Array[Vec2],
  left : Bool,
) -> CuttingLine raise DrawingError {
  let n = points.length()
  require(n >= 2 && n <= MAX_CUT_POINTS, "a cutting line has 2 to 32 points")
  require(
    points
    .iter()
    .all(p => {
      finite(p.x) &&
      finite(p.y) &&
      p.x.abs() <= MAX_CUT_NUMBER &&
      p.y.abs() <= MAX_CUT_NUMBER
    }),
    "a cutting line's points are finite and within 1e12 mm",
  )
  let pieces = Array::makei(n - 1, i => points[i + 1] - points[i])
  require(
    pieces.iter().all(s => s.len() >= MIN_CUT_LENGTH),
    "a cutting line's points are at least 0.000001 mm apart",
  )
  let sin_cos = (a : Vec2, b : Vec2) => {
    let lengths = a.len() * b.len()
    (cross(a, b) / lengths, a.dot(b) / lengths)
  }
  let turns = Array::makei(n - 2, i => sin_cos(pieces[i], pieces[i + 1]))
  let square = turns.iter().all(t => t.1.abs() <= CUT_PARALLEL)
  match kind {
    Full => require(n == 2, "a full section's cutting line has 2 points")
    Half => {
      require(n == 3, "a half section's cutting line has 3 points")
      require(square, "a half section's cutting line turns a square corner")
      require(
        turns.iter().all(t => t.0 > 0.0) == !left,
        "a half section's cutting line turns away from its arrows",
      )
    }
    Offset => {
      require(
        n >= 4 && n % 2 == 0,
        "an offset section's cutting line has an even number of points, 4 or more",
      )
      require(
        square, "an offset section's cutting line turns only square corners",
      )
      let mut along = true
      for i = 0; i < pieces.length(); i = i + 2 {
        let (sin, cos) = sin_cos(pieces[0], pieces[i])
        along = along && sin.abs() <= CUT_PARALLEL && cos > 0.0
      }
      require(
        along, "an offset section's legs all run the same way as its first",
      )
    }
    Aligned => {
      require(
        n == 3,
        "an aligned section's cutting line has 3 points, the centre in the middle",
      )
      require(
        turns.iter().all(t => t.0.abs() >= CUT_PARALLEL),
        "an aligned section's arms meet at an angle, not straight on or folded back",
      )
    }
  }
  { kind, points, left, }
}

///|
/// A cutting line as a design stores it.
fn CuttingLine::read(json : Json) -> CuttingLine raise DrawingError {
  let fields = fields_of(json, "a cutting line", ["kind", "points", "arrows"])
  let kind = match as_text(needed(fields, "kind"), "a cutting line's kind") {
    "full" => SectionKind::Full
    "half" => Half
    "offset" => Offset
    "aligned" => Aligned
    other => damaged("unknown kind of cutting line `\{other}`")
  }
  let left = match
    as_text(needed(fields, "arrows"), "a cutting line's arrows") {
    "left" => true
    "right" => false
    other => damaged("unknown arrows `\{other}`")
  }
  guard needed(fields, "points") is Array(items) else {
    damaged("a cutting line's points aren't a list")
  }
  require(items.length() <= MAX_CUT_POINTS, "a cutting line has 2 to 32 points")
  let points = items.map(item => {
    let v = as_numbers(item, 2, "a cutting line's point")
    vec2(v[0], v[1])
  })
  CuttingLine::new(kind, points, left)
}

///|
fn CuttingLine::to_json(self : CuttingLine) -> Json {
  {
    "kind": self.kind.name(),
    "points": Json::array(
      self.points.map(p => Json::array([number(p.x), number(p.y)])),
    ),
    "arrows": if self.left {
      "left"
    } else {
      "right"
    },
  }
}

///|
/// Whether its last end carries an arrow and the letter as its first does.
fn CuttingLine::last_end_arrowed(self : CuttingLine) -> Bool {
  !(self.kind is Half)
}

///|
/// The direction of its first piece, and that of its arrows.
fn CuttingLine::first_way(self : CuttingLine) -> (Vec2, Vec2) {
  let along = (self.points[1] - self.points[0])
    .normalized()
    .unwrap_or(vec2(1.0, 0.0))
  let arrows = if self.left { along.perp() } else { -along.perp() }
  (along, arrows)
}

///|
/// The plane a section view looks at: its parent's turned a quarter about the line's first piece,
/// the viewer behind the arrows.
fn CuttingLine::basis(
  self : CuttingLine,
  parent : Plane,
) -> Plane raise DrawingError {
  let (along, arrows) = self.first_way()
  let line = parent.x.scale(along.x) + parent.y.scale(along.y)
  let normal = parent.x.cross(parent.y)
  let turned = (axis : Vec2) => {
    line.scale(axis.dot(along)) + normal.scale(axis.dot(arrows))
  }
  let basis : Plane = {
    origin: parent.origin,
    x: turned(vec2(1.0, 0.0)),
    y: turned(vec2(0.0, 1.0)),
  }
  let one = (v : Vec3) => (v.len() - 1.0).abs() <= 1.0e-9
  require(
    one(basis.x) && one(basis.y) && basis.x.dot(basis.y).abs() <= 1.0e-9,
    "a view's basis is finite and orthonormal",
  )
  basis
}

///|
/// The side of its parent the section view stands on.
fn CuttingLine::side(
  self : CuttingLine,
  projection : Projection,
) -> ProjectedSide {
  let arrows = self.first_way().1
  let first = projection is First
  if arrows.x.abs() >= arrows.y.abs() {
    if (arrows.x > 0.0) == first {
      Right
    } else {
      Left
    }
  } else if (arrows.y > 0.0) == first {
    Above
  } else {
    Below
  }
}

///|
/// The plane its first piece cuts along: through it and the parent's normal, its own normal
/// towards the arrows.
fn CuttingLine::first_plane(
  self : CuttingLine,
  parent : Plane,
) -> Plane raise DrawingError {
  let world = (p : Vec2) => parent.x.scale(p.x) + parent.y.scale(p.y)
  let normal = parent.x.cross(parent.y)
  let (a, b) = (self.points[0], self.points[1])
  guard world(b - a).normalized() is Some(x) else {
    raise Invalid("a cutting line's segment is too short")
  }
  {
    origin: parent.origin + world(a),
    x,
    y: if self.left {
      -normal
    } else {
      normal
    },
  }
}

///|
/// A cutting line through `points` on paper: a thin long-dash dotted line, and over it a wide
/// piece at each end and each turn.
fn cutting_line_strokes(points : Array[Vec2], group : LineGroup) -> Array[Item] {
  let n = points.length()
  let path = Array::makei(n - 1, i => Seg2::Line(a=points[i], b=points[i + 1]))
  let thin = group.narrow()
  let length = path.iter().fold(init=0.0, (sum, s) => sum + s.length())
  let items = [
    Item::Stroke(
      path~,
      closed=false,
      width=thin,
      pattern=Some(chain_line(thin, length)),
    ),
  ]
  let long = 24.0 * thin
  // The point `along` mm on the way, never past the middle.
  let toward = (from : Vec2, to : Vec2, along : Double) => {
    let d = to - from
    let size = (d.x * d.x + d.y * d.y).sqrt()
    let t = if size > 0.0 { fmin(along / size, 0.5) } else { 0.0 }
    from + d.scale(t)
  }
  let piece = (path : Array[Seg2]) => {
    items.push(Stroke(path~, closed=false, width=group.wide(), pattern=None))
  }
  piece([Line(a=points[0], b=toward(points[0], points[1], long))])
  for i in 1..<(n - 1) {
    let at = points[i]
    let a = toward(at, points[i - 1], long / 2.0)
    let b = toward(at, points[i + 1], long / 2.0)
    piece([Line(a~, b=at), Line(a=at, b~)])
  }
  piece([Line(a=toward(points[n - 1], points[n - 2], long), b=points[n - 1])])
  items
}

///|
/// The line on its parent, drawn through `frame`: its strokes, then at each end that has one an
/// arrow and the letter past it.
fn CuttingLine::mark(
  self : CuttingLine,
  frame : ViewFrame,
  group : LineGroup,
  letter : String,
  cap : Double,
  lettering : Lettering,
) -> Array[Item] raise DrawingError {
  let points = self.points.map(p => frame.map.apply(p))
  let items = cutting_line_strokes(points, group)
  let first = points[0]
  let delta = frame.map.apply(self.points[0] + self.first_way().1) - first
  let size = (delta.x * delta.x + delta.y * delta.y).sqrt()
  if !(size > 0.0) {
    return []
  }
  let way = vec2(delta.x / size, delta.y / size)
  let set = lettering.text(letter, cap)
  let ends = [first]
  if self.last_end_arrowed() {
    ends.push(points[points.length() - 1])
  }
  for end in ends {
    if EndStyle::FilledArrow.place(
        end + way.scale(ARROW_MM),
        end,
        group.narrow(),
      )
      is Some((arrow, _)) {
      items.append(arrow)
    }
    let anchor = end + way.scale(ARROW_MM + CUT_GAP_MM)
    let at = anchor + vec2(way.x * set.half.x, way.y * set.half.y)
    items.append(
      set
      .placed(cap, vec2(0.0, 0.0), vec2(1.0, 0.0))
      .filter_map(item => moved(item, at)),
    )
  }
  items
}

///|
/// How far past its arrow's tip a cutting line's letter stands.
const CUT_GAP_MM : Double = 2.0

///|
/// The long-dash dotted pattern of a line `length` long and `d` wide, a long dash at its middle.
fn chain_line(d : Double, length : Double) -> Dashes {
  let long = 24.0 * d
  centred_dashes([long, 3.0 * d, 0.5 * d, 3.0 * d], length)
}

///|
/// `lengths` started so that a line `length` long has the first, long dash at its middle.
fn centred_dashes(lengths : Array[Double], length : Double) -> Dashes {
  let period = lengths.iter().fold(init=0.0, (sum, l) => sum + l)
  let length = if finite(length) { fmax(length, 0.0) } else { 0.0 }
  let phase = rem_euclid(lengths[0] / 2.0 - length / 2.0, period)
  { lengths, phase: if phase < period { phase } else { 0.0 }, }
}
