// Ported from crates/io/src/airfoil.rs and `sketch.insert_airfoil`
// (crates/engine/src/cmd/sketch_import.rs): files of a wing section's coordinates.

///|
/// The largest file that is read, in characters.
const MOST_AIRFOIL_TEXT : Int32 = 1048576

///|
/// The most points a file may hold.
const MOST_AIRFOIL_POINTS : Int32 = 20000

///|
/// Points closer than this, in chords, are one point written twice.
const SAME_AIRFOIL_POINT : Double = 1.0e-9

///|
/// How a file is laid out.
#derive(Eq, @debug.Debug)
pub(all) enum AirfoilLayout {
  /// One loop: the trailing edge, the upper side, the leading edge, the lower side.
  Selig
  /// The counts of two sides, then the upper and the lower one, each from the leading edge.
  Lednicer
}

///|
/// A wing section as it was read.
pub struct Airfoil {
  /// The file's first line; empty when it begins with coordinates.
  name : String
  layout : AirfoilLayout
  /// From the trailing edge over the upper side and back along the lower one, in chords.
  points : Array[Vec2]
  leading_edge : Int32
}

///|
fn is_space(c : Char) -> Bool {
  c
  is (' '
  | '\u{09}'..<='\u{0D}'
  | '\u{85}'
  | '\u{A0}'
  | '\u{1680}'
  | '\u{2000}'..<='\u{200A}'
  | '\u{2028}'
  | '\u{2029}'
  | '\u{202F}'
  | '\u{205F}'
  | '\u{3000}')
}

///|
/// The words of a line, parted by blanks and by the commas when `commas`.
fn words(line : StringView) -> Array[String] {
  let out : Array[String] = []
  let word = StringBuilder()
  let close = () => {
    if !word.is_empty() {
      out.push(word.to_string())
      word.reset()
    }
  }
  for c in line {
    if is_space(c) || c == ',' {
      close()
    } else {
      word.write_char(c)
    }
  }
  close()
  out
}

///|
/// A number written with nothing but digits, signs, points and exponents, so that what stands
/// for a missing one is never read as a value.
fn airfoil_number(token : String) -> Double? {
  let mut digits = false
  for c in token {
    if c is ('0'..<='9') {
      digits = true
    } else if !(c is ('.' | '+' | '-' | 'e' | 'E')) {
      return None
    }
  }
  if !digits {
    return None
  }
  let v = @string.parse_double(token) catch { _ => return None }
  if v.is_nan() || v.is_inf() {
    None
  } else {
    Some(v)
  }
}

///|
/// Whether it can be how many points a side has: a whole number above 1.
fn is_count(v : Double) -> Bool {
  v > 1.0 && v.floor() == v && v <= MOST_AIRFOIL_POINTS.to_double()
}

///|
/// Reads a file of coordinates. Without a `layout` it is told by what is in the file: two whole
/// numbers that add up to the points after them begin a Lednicer file. The errors name the line.
pub fn read_airfoil(
  text : String,
  layout? : AirfoilLayout,
) -> Airfoil raise Refused {
  if text.length() > MOST_AIRFOIL_TEXT {
    raise Refused("the airfoil file is too large")
  }
  let rows : Array[(Int32, Array[String])] = []
  let mut line = 0
  for raw in text.split("\n") {
    line += 1
    let raw = if line == 1 && raw.has_prefix("\u{feff}") {
      raw[1:]
    } else {
      raw
    }
    let row = words(raw)
    // A line of commas alone still is a line.
    if raw.iter().all(is_space) ||
      raw.iter().find_first(c => !is_space(c)) is Some('#') {
      continue
    }
    rows.push((line, row))
  }
  let mut next = 0
  let name = match rows {
    [] => raise Refused("the file is empty")
    [(_, [a, b]), ..] if airfoil_number(a) is Some(_) &&
      airfoil_number(b) is Some(_) => ""
    [(_, row), ..] => {
      next = 1
      row.join(" ")
    }
  }
  if rows.get(next) is Some((_, [a, b])) &&
    (a.to_lower(), b.to_lower()) is (("x", "y") | ("x/c", "y/c")) {
    next += 1
  }
  let pairs : Array[(Int32, Vec2)] = []
  for i in next..<rows.length() {
    let (line, row) = rows[i]
    if pairs.length() >= MOST_AIRFOIL_POINTS {
      raise Refused("more than \{MOST_AIRFOIL_POINTS} points")
    }
    guard row is [x, y] else {
      raise Refused(
        "line \{line}: expected two numbers, found \{row.length()}: `\{row.join(" ")}`",
      )
    }
    let number = (token : String) => {
      guard airfoil_number(token) is Some(v) else {
        raise Refused("line \{line}: not a number: `\{token}`")
      }
      v
    }
    pairs.push((line, vec2(number(x), number(y))))
  }
  guard pairs.get(0) is Some((first_line, first)) else {
    raise Refused("no coordinates")
  }
  let body = pairs.length() - 1
  let counts = if is_count(first.x) && is_count(first.y) {
    Some((first.x.to_int(), first.y.to_int()))
  } else {
    None
  }
  let layout = match layout {
    Some(layout) => layout
    None =>
      if counts is Some((upper, lower)) && upper + lower == body {
        Lednicer
      } else {
        Selig
      }
  }
  let loop_ = match layout {
    Lednicer => {
      guard counts is Some((upper, lower)) else {
        raise Refused(
          "line \{first_line}: a Lednicer file starts with the two point counts",
        )
      }
      if upper + lower != body {
        let mut found = body
        for i in 2..<pairs.length() {
          if pairs[i].1.x < pairs[i - 1].1.x {
            found = i - 1
            break
          }
        }
        raise Refused(
          "line \{first_line}: Lednicer counts say \{upper}+\{lower}, found \{found}+\{body - found}",
        )
      }
      if upper < 2 || lower < 2 {
        raise Refused("line \{first_line}: each side needs at least two points")
      }
      Array::makei(body, i => {
        if i < upper {
          pairs[upper - i]
        } else {
          pairs[i + 1]
        }
      })
    }
    Selig => {
      if counts is Some(_) {
        raise Refused("line \{first_line}: x = \{first.x} is outside 0..1")
      }
      pairs
    }
  }
  let points : Array[Vec2] = []
  for p in in_chords(loop_) {
    if points.last() is Some(q) && q.dist(p) <= SAME_AIRFOIL_POINT {
      continue
    }
    points.push(p)
  }
  if points.length() < 4 {
    raise Refused("\{points.length()} points; an airfoil needs at least four")
  }
  { name, layout, points, leading_edge: nose_of(points), }
}

///|
/// The place of the point of the least x, which isn't an end of the loop.
fn nose_of(points : Array[Vec2]) -> Int32 raise Refused {
  let mut nose = 0
  for i, p in points {
    let least = points[nose]
    if p.x < least.x || (p.x == least.x && p.y.abs() < least.y.abs()) {
      nose = i
    }
  }
  if nose == 0 || nose + 1 == points.length() {
    raise Refused(
      "the leading edge is at an end of the points: not a loop from the trailing edge and back",
    )
  }
  nose
}

///|
/// The points in chords, from the leading edge to the further end of the trailing one. One
/// beyond that, as by a slip in the file, is refused.
fn in_chords(pairs : Array[(Int32, Vec2)]) -> Array[Vec2] raise Refused {
  if pairs.length() < 4 {
    raise Refused("\{pairs.length()} points; an airfoil needs at least four")
  }
  let leading = pairs[nose_of(pairs.map(p => p.1))].1.x
  let (a, b) = (pairs[0].1.x, pairs[pairs.length() - 1].1.x)
  let trailing = if a > b { a } else { b }
  let chord = trailing - leading
  pairs.map(pair => {
    let (line, p) = pair
    if p.x > trailing {
      raise Refused(
        "line \{line}: x = \{p.x} is outside \{leading}..\{trailing}",
      )
    }
    if chord.is_inf() || !(chord > 0.0) {
      raise Refused("line \{line}: the section has no length from nose to tail")
    }
    let q = vec2((p.x - leading) / chord, p.y / chord)
    if !finite(q) {
      raise Refused("line \{line}: the coordinates are too large for the chord")
    }
    if q.y.abs() > 1.0 {
      raise Refused("line \{line}: y = \{q.y} is outside -1..1")
    }
    q
  })
}

///|
/// Where and how a section is inserted.
pub(all) struct AirfoilPlacing {
  /// Its length from the leading to the trailing edge (mm).
  chord : Double
  /// Where on the chord it is held, 0 at the leading edge and 1 at the trailing one.
  pivot : Double
  /// Where that place goes.
  at : Vec2
  /// Counter-clockwise, in radians.
  angle : Double
  /// Turn it upside down.
  flip : Bool
  /// Points closer than this become one (mm).
  tolerance : Double
}

///|
/// What was inserted of a section.
pub struct AirfoilMade {
  curves : Array[String]
  /// How many of the file's points went into the one before.
  merged : Int32
  closed : Bool
  /// How far the two ends of the trailing edge are apart (mm).
  gap : Double
  /// How far the file's points are from the spline at most (mm).
  deviation : Double
  /// How far the spline is from the straight lines between its points at most (mm).
  bulge : Double
}

///|
/// Inserts a section into a sketch as one spline through its points, with a line across an open
/// trailing edge. The sketch stays as it was when it is refused, and is not solved here.
pub fn insert_airfoil(
  sk : Sketch,
  airfoil : Airfoil,
  placing : AirfoilPlacing,
) -> AirfoilMade raise Refused {
  let chord = placing.chord
  if !(chord > 0.0) || chord.is_inf() {
    raise Refused("`chord` must be a positive number (mm)")
  }
  if airfoil.points.length() > @sketch.MAX_SPLINE_POINTS {
    raise Refused(
      "\{airfoil.points.length()} points; a spline takes at most \{@sketch.MAX_SPLINE_POINTS}",
    )
  }
  let tolerance = if placing.tolerance > 0.0 && !placing.tolerance.is_inf() {
    Double::min(Double::max(placing.tolerance, 1.0e-9), 10.0)
  } else {
    JOINED
  }
  let (sin, cos) = @det.sin_cos(placing.angle)
  let up = if placing.flip { -chord } else { chord }
  let through : Array[Vec2] = []
  // The points that went into others, with the places of those.
  let near : Array[(Int32, Vec2)] = []
  let mut last = vec2(0.0, 0.0)
  for q in airfoil.points {
    let (x, y) = ((q.x - placing.pivot) * chord, q.y * up)
    let p = vec2(x * cos - y * sin, x * sin + y * cos) + placing.at
    if !finite(p) {
      raise Refused("the section would be too far away")
    }
    if through.last() is Some(kept) && kept.dist(p) <= tolerance {
      near.push((through.length() - 1, p))
    } else {
      through.push(p)
      last = p
    }
  }
  let first = through[0]
  let merged = near.length()
  let gap = first.dist(last)
  let closed = gap <= tolerance
  if closed {
    // It ends where it starts, with a sharp edge and not a rounded one.
    through[through.length() - 1] = first
    if gap > 0.0 {
      near.push((through.length() - 1, last))
    }
  }
  if through.length() < 4 {
    raise Refused(
      "\{through.length()} points left within a tolerance of \{tolerance} mm; an airfoil needs at least four",
    )
  }
  let geoms = [Geom::Spline(points=through, control=false, degree=3)]
  if !closed {
    geoms.push(Line(last, first))
  }
  let copy = sk.copy()
  try {
    let bulge = bulge_of(@sketch.fit_beziers_mode(through, false))
    let (curves, _) = add_geometry(copy, geoms, p => p, 1.0, tolerance)
    let ids = curves.map(c => copy.curves[c].id)
    sk.become(copy)
    let mut deviation = 0.0
    for one in near {
      deviation = Double::max(deviation, through[one.0].dist(one.1))
    }
    { curves: ids, merged, closed, gap, deviation, bulge, }
  } catch {
    e => raise Refused(said(e))
  }
}

///|
/// How far the pieces of a spline are from the straight lines between their ends at most: a
/// line is a piece too, with its middle points at its thirds.
fn bulge_of(pieces : Array[@values.Seg2]) -> Double {
  let mut most = 0.0
  for piece in pieces {
    if piece is Cubic(p0=a, p1=b, p2=c, p3=d) {
      let third = (d - a).scale(1.0 / 3.0)
      most = Double::max(
        most,
        Double::max(b.dist(a + third), c.dist(d - third)),
      )
    }
  }
  most
}
