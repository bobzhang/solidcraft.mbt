// The board outline layer of a Gerber file: the lines and arcs that its strokes run along, or
// that bound its regions, in mm. Ported from `crates/io/src/gerber.rs`.

///|
/// The outline a file draws.
pub struct Outline {
  geometry : Array[Geom]
  /// What was left out or guessed.
  said : Array[String]
}

///|
/// The longest arc that is within a quadrant.
const QUADRANT : Double = 1.5707973267948965

///|
/// A block that is repeated.
priv struct Copies {
  nx : Int64
  ny : Int64
  dx : Double
  dy : Double
  start : Int32
}

///|
priv struct OutlineReader {
  said : Said
  mut unit : Double?
  mut relative : Bool
  /// None: not said yet.
  mut way : Motion?
  /// Whether arcs can have any length. None: not said yet.
  mut quadrants : Bool?
  mut current : Vec2
  mut in_region : Bool
  mut contour : Vec2?
  mut depth : Int32
  mut flashes : Int32
  geometry : Array[Geom]
  mut copies : Copies?
}

///|
/// Read the board outline layer.
pub fn read_outline(text : String) -> Outline raise Refused {
  let pass = commands_of(text)
  let r : OutlineReader = {
    said: pass.said,
    unit: None,
    relative: false,
    way: None,
    quadrants: None,
    current: vec2(0.0, 0.0),
    in_region: false,
    contour: None,
    depth: 0,
    flashes: 0,
    geometry: [],
    copies: None,
  }
  for command in pass.commands {
    r.follow(command)
  }
  if r.in_region {
    r.close_contour()
    r.said.add("The file ends inside a region (G36 without G37).")
  }
  if r.copies is Some(_) {
    r.said.add(
      "The file ends inside a step and repeat block (%SR% without its closing %SR%).",
    )
  }
  r.repeat()
  if !pass.ended {
    r.said.add("The file has no end command (M02); it may be cut short.")
  }
  if pass.function is Some(function) {
    let kind = match halves(function, ",") {
      Some((kind, _)) => kind
      None => function
    }
    if kind.trim() != "Profile" {
      r.said.add(
        "The file says it is a `\{quote(function)}` layer, not a board outline (Profile); its drawing was read as an outline anyway.",
      )
    }
  }
  if r.geometry.is_empty() {
    let hint = if r.flashes > 0 {
      " It only flashes apertures (pads), so it is probably not the board outline layer."
    } else {
      ""
    }
    refuse(
      "the Gerber file draws no lines or arcs, so there is no board outline in it.\{hint}",
    )
  }
  { geometry: r.geometry, said: r.said.lines(), }
}

///|
fn OutlineReader::follow(
  self : OutlineReader,
  command : Command,
) -> Unit raise Refused {
  match command {
    Straight => self.way = Some(Motion::Straight)
    Turn(ccw) => self.way = Some(Motion::Turn(ccw))
    Quadrants(any) => self.quadrants = Some(any)
    Region(true) => {
      if self.in_region {
        self.close_contour()
        self.said.add("A region starts inside another region (G36 twice).")
      }
      self.in_region = true
      self.contour = None
    }
    Region(false) => {
      if self.in_region {
        self.close_contour()
      }
      self.in_region = false
    }
    Unit(mm) => self.unit = Some(mm)
    Relative(relative) => self.relative = relative
    Block(true) => self.depth += 1
    Block(false) => self.depth = Int32::max(self.depth - 1, 0)
    Setting(code) =>
      self.said.add(
        "The deprecated image setting %\{code}% is not supported; it was ignored.",
      )
    RepeatEnd => self.repeat()
    Repeat(nx, ny, dx, dy) => {
      self.repeat()
      if nx == 0L || ny == 0L {
        self.said.add(
          "A step and repeat (%SR%) asks for no copies; its block was read once.",
        )
      } else if nx > 1L || ny > 1L {
        self.copies = Some({ nx, ny, dx, dy, start: self.geometry.length(), })
      }
    }
    Operate(way, values) => self.operate(way, values)
  }
}

///|
/// Put the open block at the other places of its grid.
fn OutlineReader::repeat(self : OutlineReader) -> Unit raise Refused {
  guard self.copies is Some(c) else { return }
  self.copies = None
  if self.in_region {
    self.close_contour()
  }
  let unit = self.scale()
  let (dx, dy) = (c.dx * unit, c.dy * unit)
  in_reach(dx * (c.nx - 1L).to_double())
  in_reach(dy * (c.ny - 1L).to_double())
  let block = self.geometry[c.start:].to_owned()
  if block.is_empty() {
    return
  }
  let made = (c.nx.to_double() * c.ny.to_double() - 1.0) *
    block.length().to_double() +
    self.geometry.length().to_double()
  if made > MAX_ENTITIES.to_double() {
    refuse(
      "the Gerber file's step and repeat makes more than \{MAX_ENTITIES} objects",
    )
  }
  for j in 0..<c.ny.to_int() {
    for i in 0..<c.nx.to_int() {
      if i == 0 && j == 0 {
        continue
      }
      let by = vec2(dx * i.to_double(), dy * j.to_double())
      let to = (p : Vec2) => {
        let q = p + by
        in_reach(q.x)
        in_reach(q.y)
        q
      }
      for g in block {
        self.geometry.push(
          match g {
            Line(a, b) => Line(to(a), to(b))
            Arc(c~, a~, b~) => Arc(c=to(c), a=to(a), b=to(b))
            Circle(c, r) => Circle(to(c), r)
            other => other
          },
        )
      }
    }
  }
}

///|
/// Millimetres per unit of the file.
fn OutlineReader::scale(self : OutlineReader) -> Double {
  match self.unit {
    Some(unit) => unit
    None => {
      self.said.add(
        "The file does not give its unit (%MO..%); millimetres were assumed.",
      )
      self.unit = Some(1.0)
      1.0
    }
  }
}

///|
fn OutlineReader::operate(
  self : OutlineReader,
  way : Way,
  values : Values,
) -> Unit raise Refused {
  let mm = (v : Double) => {
    let mm = v * self.scale()
    in_reach(mm)
    mm
  }
  let axis = (old : Double, given : Double?) => {
    match given {
      Some(v) => if self.relative { mm(v) + old } else { mm(v) }
      None => old
    }
  }
  let start = self.current
  let end = vec2(axis(start.x, values.x), axis(start.y, values.y))
  in_reach(end.x)
  in_reach(end.y)
  match way {
    Draw => {
      let di = values.i.map(mm).unwrap_or(0.0)
      let dj = values.j.map(mm).unwrap_or(0.0)
      self.current = end
      if self.depth == 0 {
        self.draw(start, end, di, dj)
      }
    }
    Move => {
      if self.in_region {
        self.close_contour()
      }
      self.current = end
    }
    Flash => {
      self.current = end
      if self.depth == 0 {
        self.flashes += 1
        self.said.add(
          "Flashed apertures (D03, pads) are not part of an outline and were skipped.",
        )
      }
    }
  }
}

///|
/// End the region's outline, which must come back to its start.
fn OutlineReader::close_contour(self : OutlineReader) -> Unit {
  if self.contour is Some(start) && start != self.current {
    self.said.add("A region's contour does not end where it starts.")
  }
  self.contour = None
}

///|
fn OutlineReader::draw(
  self : OutlineReader,
  start : Vec2,
  end : Vec2,
  di : Double,
  dj : Double,
) -> Unit raise Refused {
  if self.in_region && self.contour is None {
    self.contour = Some(start)
  }
  let way = match self.way {
    Some(way) => way
    None => {
      self.said.add(
        "The file draws before choosing an interpolation mode; straight lines (G01) were assumed.",
      )
      self.way = Some(Motion::Straight)
      Motion::Straight
    }
  }
  let made : Geom? = match way {
    Turn(ccw) => self.arc(start, end, di, dj, ccw)
    _ => if start != end { Some(Line(start, end)) } else { None }
  }
  guard made is Some(made) else { return }
  if self.geometry.length() >= MAX_ENTITIES {
    refuse("the Gerber outline has more than \{MAX_ENTITIES} lines and arcs")
  }
  self.geometry.push(made)
}

///|
/// The arc whose centre the offsets give.
fn OutlineReader::arc(
  self : OutlineReader,
  start : Vec2,
  end : Vec2,
  di : Double,
  dj : Double,
  ccw : Bool,
) -> Geom? {
  let centre = vec2(start.x + di, start.y + dj)
  let any = match self.quadrants {
    Some(any) => any
    None => {
      self.said.add(
        "The file draws an arc before choosing a quadrant mode (G74/G75); it was guessed from the arc.",
      )
      let r = centre.dist(start)
      (centre.dist(end) - r).abs() <= off_circle(r)
    }
  }
  let c = if any {
    centre
  } else {
    quadrant_centre(start, end, di.abs(), dj.abs(), ccw)
  }
  let r = c.dist(start)
  if !r.is_finite() || r <= 1.0e-9 {
    if start == end {
      return None
    }
    self.said.add("An arc with zero radius was read as a straight line.")
    return Some(Line(start, end))
  }
  if start == end {
    return if any { Some(Circle(c, r)) } else { None }
  }
  let off = (c.dist(end) - r).abs()
  if off > off_circle(r) {
    self.said.add(
      "An arc's end point is \{@dxf.fixed(off, 4)} mm off its circle; read anyway.",
    )
  }
  Some(if ccw { Arc(c~, a=start, b=end) } else { Arc(c~, a=end, b=start) })
}

///|
/// How far an arc's end can be off its circle before it is said.
fn off_circle(r : Double) -> Double {
  Double::max(1.0e-3 * r, 1.0e-3)
}

///|
/// The centre of an arc within a quadrant (G74): its offsets have no signs, so of the four
/// centres it is the one the arc goes round by a quadrant at most, with its end nearest the circle.
fn quadrant_centre(
  start : Vec2,
  end : Vec2,
  i : Double,
  j : Double,
  ccw : Bool,
) -> Vec2 {
  let mut best = (false, @double.infinity, vec2(start.x + i, start.y + j))
  for way in [(1.0, 1.0), (-1.0, 1.0), (1.0, -1.0), (-1.0, -1.0)] {
    let c = vec2(start.x + way.0 * i, start.y + way.1 * j)
    let sweep = if ccw { turn(c, start, end) } else { turn(c, end, start) }
    let fits = sweep <= QUADRANT
    let off = (c.dist(end) - c.dist(start)).abs()
    if (fits && !best.0) || (fits == best.0 && off < best.1) {
      best = (fits, off, c)
    }
  }
  best.2
}

///|
/// The angle from `a` counter-clockwise to `b` about `c`, from 0 up to a whole turn.
fn turn(c : Vec2, a : Vec2, b : Vec2) -> Double {
  let whole = 6.283185307179586
  let by = @det.atan2(b.y - c.y, b.x - c.x) - @det.atan2(a.y - c.y, a.x - c.x)
  if by < 0.0 {
    by + whole
  } else {
    by
  }
}

///|
fn in_reach(mm : Double) -> Unit raise Refused {
  if !(mm.is_finite() && mm.abs() <= MAX_COORD) {
    refuse(
      "a Gerber coordinate is more than a kilometre from the origin; the file is probably damaged",
    )
  }
}
