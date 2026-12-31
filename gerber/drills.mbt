// Excellon drill files: the holes and routed slots of a printed circuit board, in mm. Ported from
// `crates/io/src/excellon.rs`.
//
// Read are the header (`M48` up to `%` or `M95`) with `METRIC` and `INCH`, `LZ` and `TZ` and
// patterns of digits; tools (`T1C0.8`); places with a decimal point or as whole numbers with the
// decimals left out; `G90` and `G91`; drilling (`G05`), slots (`G85`) and routing with its arcs;
// repeats (`R3X2.0`); and what comments say about plating, vias and the format. Anything else is
// said and left out.

///|
/// One drilled hole.
#derive(Eq, @debug.Debug)
pub(all) struct Hit {
  mut at : Vec2
  diameter : Double
  /// Plated through. None: the file doesn't say.
  plated : Bool?
  /// A via, or a hole for a part or a screw. None: the file doesn't say.
  via : Bool?
}

///|
/// A slot as wide as the tool, whose centre ran from `a` to `b`.
#derive(Eq, @debug.Debug)
pub(all) struct Slot {
  mut a : Vec2
  mut b : Vec2
  diameter : Double
  plated : Bool?
}

///|
/// A slot along an arc: the tool's centre ran counter-clockwise about `c` from `a` to `b`, all the
/// way round when they are the same.
#derive(Eq, @debug.Debug)
pub(all) struct ArcSlot {
  mut c : Vec2
  mut a : Vec2
  mut b : Vec2
  diameter : Double
  plated : Bool?
}

///|
/// What drill files hold.
#derive(Eq, @debug.Debug)
pub(all) struct Drills {
  hits : Array[Hit]
  slots : Array[Slot]
  arcs : Array[ArcSlot]
  /// What was left out or guessed.
  said : Array[String]
  /// How many decimals the places were read with where the file doesn't say.
  mut guessed_decimals : Int32?
}

///|
pub fn Drills::new() -> Drills {
  { hits: [], slots: [], arcs: [], said: [], guessed_decimals: None, }
}

///|
/// The outline of an arc's slot: the arcs outside and inside and a half circle about each end,
/// with the same ends; two circles for a whole turn. Empty where the arc has no size or is tighter
/// than its tool.
pub fn ArcSlot::outline(self : ArcSlot) -> Array[Geom] {
  let r = self.diameter / 2.0
  if !usable(self.diameter) ||
    !finite(self.c) ||
    !finite(self.a) ||
    !finite(self.b) {
    return []
  }
  let { c, a, b, .. } = self
  let radius = @det.hypot(a.x - c.x, a.y - c.y)
  let rb = @det.hypot(b.x - c.x, b.y - c.y)
  if !(radius - r > 1.0e-9) || !(rb > 1.0e-9) {
    return []
  }
  let (inner, outer) = (radius - r, radius + r)
  if @det.hypot(a.x - b.x, a.y - b.y) < 1.0e-9 {
    return [Circle(c, outer), Circle(c, inner)]
  }
  let ua = ((a.x - c.x) / radius, (a.y - c.y) / radius)
  let ub = ((b.x - c.x) / rb, (b.y - c.y) / rb)
  let on = (u : (Double, Double), d : Double) => {
    vec2(c.x + u.0 * d, c.y + u.1 * d)
  }
  [
    Arc(c~, a=on(ua, outer), b=on(ub, outer)),
    Arc(c=on(ub, radius), a=on(ub, outer), b=on(ub, inner)),
    Arc(c~, a=on(ua, inner), b=on(ub, inner)),
    Arc(c=on(ua, radius), a=on(ua, inner), b=on(ua, outer)),
  ]
}

///|
/// The outline of a slot of radius `r`: its right side, the half circle about `b`, its left side
/// and the half circle about `a`, with the same ends.
fn slot_outline(a : Vec2, b : Vec2, r : Double) -> Array[Geom] {
  let (dx, dy) = (b.x - a.x, b.y - a.y)
  let len = @det.hypot(dx, dy)
  if !(len > 1.0e-9) {
    return [Circle(a, r)]
  }
  let (nx, ny) = (-dy / len * r, dx / len * r)
  let a_left = vec2(a.x + nx, a.y + ny)
  let a_right = vec2(a.x - nx, a.y - ny)
  let b_left = vec2(b.x + nx, b.y + ny)
  let b_right = vec2(b.x - nx, b.y - ny)
  [
    Line(a_right, b_right),
    Arc(c=b, a=b_right, b=b_left),
    Line(b_left, a_left),
    Arc(c=a, a=a_left, b=a_right),
  ]
}

///|
/// A circle for every hole and the outline of every slot.
pub fn Drills::geometry(self : Drills) -> Array[Geom] {
  let out : Array[Geom] = []
  for h in self.hits {
    if usable(h.diameter) && finite(h.at) {
      out.push(Circle(h.at, h.diameter / 2.0))
    }
  }
  for s in self.slots {
    if usable(s.diameter) && finite(s.a) && finite(s.b) {
      out.append(slot_outline(s.a, s.b, s.diameter / 2.0))
    }
  }
  for a in self.arcs {
    out.append(a.outline())
  }
  out
}

///|
fn usable(d : Double) -> Bool {
  d.is_finite() && d > 0.0
}

///|
fn finite(p : Vec2) -> Bool {
  p.x.is_finite() && p.y.is_finite()
}

///|
/// The widest tool that is believed, in mm.
const MAX_DIAMETER : Double = 100.0

///|
const MAX_DRILL_SAID : Int32 = 100

///|
/// The most different commands that are said to be unknown.
const MAX_UNKNOWN : Int32 = 64

///|
const MAX_TOOLS : Int32 = 10_000

///|
/// The longest number, in characters.
const MAX_NUMBER : Int32 = 32

///|
priv enum Tool {
  Sized(Double, Bool?, Bool?)
  /// It has a size that isn't believed.
  Unbelieved
}

///|
priv enum Motion {
  Move
  Straight
  /// `true`: counter-clockwise.
  Turn(Bool)
}

///|
/// The letters and values of a line.
type Words = Array[(Char, String)]

///|
priv struct DrillReader {
  mut inch : Bool
  mut units_given : Bool
  /// `LZ`: the leading zeros are there, and digits count from the left.
  mut leading : Bool
  mut zeros_given : Bool
  mut digits : (Int32, Int32)?
  mut digits_given : Bool
  mut incremental : Bool
  /// The file writes decimal points: a place without one is a whole number.
  mut decimal_points : Bool
  mut guessed : Int32?
  mut in_header : Bool
  mut rout : Bool
  mut motion : Motion
  mut tool_down : Bool
  mut pos : (Double, Double)
  mut tool : Int32?
  tools : Map[Int32, Tool]
  mut file_plated : Bool?
  mut next_plated : Bool?
  mut next_via : Bool?
  /// What a `;TYPE=` comment says of the tools after it.
  mut section_plated : Bool?
  out : Drills
  mut unsaid : Int32
  unknown : Set[String]
  mut no_tool : Int64
  undefined : Map[Int32, Int64]
  unbelieved : Map[Int32, Int64]
  mut far : Int64
  mut bad_arcs : Int32
  mut too_many_tools : Bool
  /// Something was there that only drill files have.
  mut is_drill : Bool
  mut stop : Bool
}

///|
/// Read an Excellon drill file. Refused is only what is too large or no drill file at all.
pub fn read_drills(text : String) -> Drills raise Refused {
  if text.length() > MAX_BYTES {
    refuse("the drill file is too large to read")
  }
  let text = after(text, "\u{feff}").unwrap_or(text)
  let lines = text
    .split("\n")
    .flat_map(l => l.split("\r"))
    .map(l => l.to_owned())
    .to_array()
  let r : DrillReader = {
    inch: false,
    units_given: false,
    leading: false,
    zeros_given: false,
    digits: None,
    digits_given: false,
    incremental: false,
    decimal_points: lines.iter().any(writes_points),
    guessed: None,
    in_header: false,
    rout: false,
    motion: Move,
    tool_down: false,
    pos: (0.0, 0.0),
    tool: None,
    tools: Map([]),
    file_plated: None,
    next_plated: None,
    next_via: None,
    section_plated: None,
    out: Drills::new(),
    unsaid: 0,
    unknown: Set([]),
    no_tool: 0L,
    undefined: Map([]),
    unbelieved: Map([]),
    far: 0L,
    bad_arcs: 0,
    too_many_tools: false,
    is_drill: false,
    stop: false,
  }
  for line in lines {
    r.line(line)
    if r.stop {
      break
    }
  }
  r.finish()
}

///|
/// Whether a line has a place written with a decimal point.
fn writes_points(line : String) -> Bool {
  let mut in_number = false
  for c in line {
    match c {
      ';' => return false
      'X' | 'Y' | 'x' | 'y' => in_number = true
      '0'..<='9' | '+' | '-' => ()
      '.' => if in_number { return true }
      _ => in_number = false
    }
  }
  false
}

///|
fn DrillReader::say(self : DrillReader, what : String) -> Unit {
  if self.out.said.length() < MAX_DRILL_SAID {
    self.out.said.push(what)
  } else {
    self.unsaid += 1
  }
}

///|
/// Say once that a command isn't known.
fn DrillReader::not_known(self : DrillReader, what : String) -> Unit {
  let what : String = what.iter().take(24).collect() |> String::from_array
  if self.unknown.length() < MAX_UNKNOWN && !self.unknown.contains(what) {
    self.unknown.insert(what)
    self.say("`\{what}` in the drill file is not understood and was ignored")
  }
}

///|
fn DrillReader::scale(self : DrillReader) -> Double {
  if self.inch {
    INCH
  } else {
    1.0
  }
}

///|
fn DrillReader::line(self : DrillReader, raw : String) -> Unit {
  let (code, comment) = match halves(raw, ";") {
    Some((code, comment)) => (code, Some(comment))
    None => (raw, None)
  }
  if comment is Some(comment) {
    self.comment(comment)
  }
  let packed = StringBuilder()
  for c in code {
    if !c.is_whitespace() {
      packed.write_char(c.to_ascii_uppercase())
    }
  }
  let code = packed.to_string()
  match code {
    "" => ()
    "%" => self.in_header = false
    [a, b, ..] if a.is_ascii_alphabetic() && b.is_ascii_alphabetic() =>
      self.named(code)
    _ => self.words(code)
  }
}

///|
/// What comments say: plating, vias and the format.
fn DrillReader::comment(self : DrillReader, comment : String) -> Unit {
  let lower = comment.trim().to_owned().to_lower()
  let fields = (text : String) => {
    text.split(",").map(f => f.trim().to_owned()).to_array()
  }
  if after(lower, "#@!") is Some(rest) {
    let rest = rest.trim().to_owned()
    if after(rest, "tf.filefunction,") is Some(f) {
      match fields(f)[0] {
        "plated" => self.file_plated = Some(true)
        "nonplated" => self.file_plated = Some(false)
        _ => ()
      }
    } else if after(rest, "ta.aperfunction,") is Some(f) {
      let fields = fields(f)
      match fields[0] {
        "plated" => self.next_plated = Some(true)
        "nonplated" => self.next_plated = Some(false)
        _ => ()
      }
      if fields.contains("viadrill") {
        self.next_via = Some(true)
      } else if fields.any(f => {
          f
          is ("componentdrill" | "mechanicaldrill" | "backdrill" | "otherdrill")
        }) {
        self.next_via = Some(false)
      }
    } else if rest.has_prefix("td") {
      self.next_plated = None
      self.next_via = None
    }
  } else if after(lower, "format") is Some(rest) {
    let mut inner = assigned(rest)
    while inner.has_prefix("{") {
      inner = inner[1:].to_owned()
    }
    let inner = match halves(inner, "}") {
      Some((inner, _)) => inner
      None => inner
    }
    for i, p in inner.split("/") {
      let p = p.trim().to_owned()
      if i == 0 {
        self.comment_digits(p)
        continue
      }
      if p == "decimal" {
        self.decimal_points = true
      }
      if !self.units_given {
        match p {
          "metric" => self.inch = false
          "inch" => self.inch = true
          _ => ()
        }
      }
      if !self.zeros_given {
        if p.contains("suppress trailing") || p.contains("keep zeros") {
          self.leading = true
        } else if p.contains("suppress leading") {
          self.leading = false
        }
      }
    }
  } else if after(lower, "file_format") is Some(rest) {
    self.comment_digits(assigned(rest))
  } else if after(lower, "type") is Some(rest) {
    let plated = match assigned(rest) {
      "plated" => Some(true)
      "non_plated" | "nonplated" | "non-plated" => Some(false)
      _ => None
    }
    if plated is Some(_) {
      self.section_plated = plated
      if self.file_plated is None {
        self.file_plated = plated
      }
    }
  }
}

///|
/// `3:3` of a comment; what the header says wins.
fn DrillReader::comment_digits(self : DrillReader, text : String) -> Unit {
  if self.digits_given {
    return
  }
  let digits = (t : String) => {
    let t = t.trim().to_owned()
    count(after(t, "+").unwrap_or(t)).filter(n => n <= 9L).map(n => n.to_int())
  }
  if halves(text, ":") is Some((whole, part)) &&
    digits(whole) is Some(i) &&
    digits(part) is Some(f) &&
    i + f > 0 {
    self.digits = Some((i, f))
  }
}

///|
/// Commands that are words: `METRIC,TZ`, `FMAT,2`, `ICI,ON`.
fn DrillReader::named(self : DrillReader, code : String) -> Unit {
  let parts = code.split(",").map(p => p.to_owned()).to_array()
  let head = parts[0]
  match head {
    "METRIC" | "INCH" => {
      self.inch = head == "INCH"
      self.units_given = true
      self.is_drill = true
      for p in parts[1:] {
        match p {
          "LZ" => {
            self.leading = true
            self.zeros_given = true
          }
          "TZ" => {
            self.leading = false
            self.zeros_given = true
          }
          _ =>
            if p != "" && p.iter().all(c => c is ('0' | '.')) {
              match digit_pattern(p) {
                Some(d) => {
                  self.digits = Some(d)
                  self.digits_given = true
                }
                None =>
                  self.say(
                    "the number format `\{clip(p, 24)}` is not usable; the usual digits were assumed",
                  )
              }
            } else {
              self.not_known("\{head},\{p}")
            }
        }
      }
    }
    "FMAT" =>
      if !(parts is [_, "2", ..]) {
        self.say(
          "the drill file asks for an old command format (FMAT,1); it was read as format 2",
        )
      }
    "ICI" =>
      match parts {
        [_, "ON", ..] => self.incremental = true
        [_, "OFF", ..] => self.incremental = false
        _ => self.not_known(code)
      }
    // Settings of the machine that don't move a hole.
    "VER"
    | "DETECT"
    | "ATC"
    | "AFS"
    | "BLKD"
    | "TCST"
    | "CP"
    | "RSB"
    | "OSTOP" => ()
    _ => self.not_known(head)
  }
}

///|
/// Commands of letters with numbers: `T1C0.8`, `G90`, `X1.5Y2`, `X1Y2G85X3Y2`.
fn DrillReader::words(self : DrillReader, code : String) -> Unit {
  guard words_of(code) is Some(words) else {
    self.not_known(code)
    return
  }
  if words is [('R', _), ..] {
    self.repeat(code, words)
    return
  }
  if words.search_by(w => w.0 == 'G' && code_number(w.1) == Some(85)) is Some(i) {
    self.g85(code, words[:i].to_owned(), words[i + 1:].to_owned())
    return
  }
  let mut x : Double? = None
  let mut y : Double? = None
  let mut tool : Int32? = None
  let mut size : (Double, String)? = None
  let mut i : Double? = None
  let mut j : Double? = None
  let mut radius : Double? = None
  // An unknown code may change what the places mean: they aren't used.
  let mut strange = false
  let rout = (motion : Motion) => {
    self.rout = true
    self.motion = motion
  }
  for word in words {
    let (letter, v) = word
    match letter {
      'G' =>
        match code_number(v) {
          Some(90) => self.incremental = false
          Some(91) => self.incremental = true
          Some(5) => {
            self.rout = false
            self.tool_down = false
          }
          Some(0) => rout(Move)
          Some(1) => rout(Straight)
          Some(2) => rout(Turn(false))
          Some(3) => rout(Turn(true))
          Some(81) => self.rout = false
          _ => {
            strange = true
            self.not_known("G\{v}")
          }
        }
      'M' =>
        match code_number(v) {
          Some(48) => {
            self.in_header = true
            self.is_drill = true
          }
          Some(95) => self.in_header = false
          Some(30) => {
            self.stop = true
            return
          }
          Some(15) => self.tool_down = true
          Some(16 | 17) => self.tool_down = false
          Some(71) => self.inch = false
          Some(72) => self.inch = true
          _ => {
            strange = true
            self.not_known("M\{v}")
          }
        }
      'T' =>
        match code_number(v) {
          Some(n) => tool = Some(n)
          None => {
            self.not_known("T\{v}")
            return
          }
        }
      'C' =>
        match plain_number(v) {
          Some(d) => size = Some((d, v))
          None => {
            self.say("the tool size `C\{clip(v, 24)}` could not be read")
            size = Some((@double.not_a_number, v))
          }
        }
      'X' | 'Y' =>
        match self.place(v) {
          Some(at) => if letter == 'X' { x = Some(at) } else { y = Some(at) }
          None => {
            self.say(
              "the coordinate `\{letter}\{clip(v, 24)}` could not be read; the line was skipped",
            )
            return
          }
        }
      'I' | 'J' | 'A' =>
        match self.place(v) {
          Some(at) =>
            match letter {
              'I' => i = Some(at)
              'J' => j = Some(at)
              _ => radius = Some(at)
            }
          None => {
            self.say(
              "the arc value `\{letter}\{clip(v, 24)}` could not be read; the line was skipped",
            )
            return
          }
        }
      'F' | 'S' => ()
      'B' | 'H' | 'Z' | 'D' if tool is Some(_) => ()
      _ => self.not_known("\{letter}\{v}")
    }
  }
  if tool is Some(n) {
    match size {
      Some((d, text)) => {
        self.tool(n, d, text)
        if !self.in_header {
          self.tool = Some(n)
        }
      }
      None => self.tool = if n != 0 { Some(n) } else { None }
    }
  }
  if (x is Some(_) || y is Some(_)) && !strange {
    let from = self.pos
    guard self.target(from, x, y) is Some(to) else { return }
    if !self.rout {
      if self.room() {
        self.is_drill = true
        if self.current(1L) is Some((diameter, plated, via)) {
          self.out.hits.push({ at: vec2(to.0, to.1), diameter, plated, via, })
        }
      }
    } else if self.tool_down {
      match self.motion {
        Move => ()
        Straight => self.slot(from, to)
        Turn(ccw) => self.arc(from, to, ccw, (i, j), radius)
      }
    }
    self.pos = to
  }
}

///|
/// `R3X2.0`: as many more holes, each so far from the one before.
fn DrillReader::repeat(
  self : DrillReader,
  code : String,
  words : Words,
) -> Unit {
  let digits = words[0].1
  guard digits.length() <= MAX_NUMBER && count(digits) is Some(n) else {
    self.say("the repeat `\{clip(code, 24)}` could not be read; it was skipped")
    return
  }
  guard self.xy(code, words[1:]) is Some((dx, dy)) else { return }
  let (dx, dy) = (dx.unwrap_or(0.0), dy.unwrap_or(0.0))
  if self.rout {
    self.say("the repeat `\{clip(code, 24)}` in rout mode was skipped")
    return
  }
  if n == 0L {
    return
  }
  guard self.current(n) is Some((diameter, plated, via)) else { return }
  for done = 0L; done < n; done = done + 1L {
    if !self.room() {
      return
    }
    let next = (self.pos.0 + dx, self.pos.1 + dy)
    if !in_range(next) {
      self.far += n - done
      return
    }
    self.out.hits.push({ at: vec2(next.0, next.1), diameter, plated, via, })
    self.pos = next
  }
}

///|
/// A cut along an arc whose centre is given from its start, or by a radius: the shorter way round
/// for one above 0, the longer way below.
fn DrillReader::arc(
  self : DrillReader,
  from : (Double, Double),
  to : (Double, Double),
  ccw : Bool,
  offset : (Double?, Double?),
  radius : Double?,
) -> Unit {
  let centre = match offset {
    (None, None) =>
      match radius {
        Some(r) => centre_of(from, to, r, ccw)
        None => None
      }
    (i, j) => Some((from.0 + i.unwrap_or(0.0), from.1 + j.unwrap_or(0.0)))
  }
  guard centre is Some(c) && in_range(c) else {
    self.bad_arcs += 1
    return
  }
  let path = @det.hypot(from.0 - c.0, from.1 - c.1)
  if !(path > 1.0e-9) || !(@det.hypot(to.0 - c.0, to.1 - c.1) > 1.0e-9) {
    self.bad_arcs += 1
    return
  }
  if !self.room() {
    return
  }
  guard self.current(1L) is Some((diameter, plated, _)) else { return }
  if !(path - diameter / 2.0 > 1.0e-9) {
    self.bad_arcs += 1
    return
  }
  let (a, b) = if ccw { (from, to) } else { (to, from) }
  self.out.arcs.push({
    c: vec2(c.0, c.1),
    a: vec2(a.0, a.1),
    b: vec2(b.0, b.1),
    diameter,
    plated,
  })
}

///|
/// `X1Y2G85X3Y2`: a slot from the first place to the second.
fn DrillReader::g85(
  self : DrillReader,
  code : String,
  before : Words,
  after : Words,
) -> Unit {
  guard self.xy(code, before) is Some((x0, y0)) &&
    self.xy(code, after) is Some((x1, y1)) &&
    self.target(self.pos, x0, y0) is Some(start) &&
    self.target(start, x1, y1) is Some(end) else {
    return
  }
  self.slot(start, end)
  self.pos = end
}

///|
/// The X and Y of words that are nothing else.
fn DrillReader::xy(
  self : DrillReader,
  code : String,
  words : ArrayView[(Char, String)],
) -> (Double?, Double?)? {
  let mut x : Double? = None
  let mut y : Double? = None
  for word in words {
    match
      (word.0, if word.0 is ('X' | 'Y') { self.place(word.1) } else { None }) {
      ('X', Some(at)) => x = Some(at)
      ('Y', Some(at)) => y = Some(at)
      _ => {
        self.say(
          "the line `\{clip(code, 24)}` could not be read; it was skipped",
        )
        return None
      }
    }
  }
  Some((x, y))
}

///|
fn DrillReader::tool(
  self : DrillReader,
  n : Int32,
  size : Double,
  text : String,
) -> Unit {
  if !self.tools.contains(n) && self.tools.length() >= MAX_TOOLS {
    if !self.too_many_tools {
      self.too_many_tools = true
      self.say(
        "the drill file defines more than \{MAX_TOOLS} tools; the rest were ignored",
      )
    }
    return
  }
  self.is_drill = true
  let mm = size * self.scale()
  let plated = match self.next_plated {
    None => self.section_plated
    said => said
  }
  let via = self.next_via
  self.next_plated = None
  self.next_via = None
  self.tools[n] = if mm.is_finite() && mm > 0.0 && mm <= MAX_DIAMETER {
    Sized(mm, plated, via)
  } else {
    if size.is_finite() {
      self.say(
        "tool T\{n} has an unusable size `C\{clip(text, 24)}`; its holes are skipped",
      )
    }
    Unbelieved
  }
}

///|
/// The size, plating and use of the tool that is chosen. None, with the `holes` that wanted it
/// counted: there is none to use.
fn DrillReader::current(
  self : DrillReader,
  holes : Int64,
) -> (Double, Bool?, Bool?)? {
  guard self.tool is Some(n) else {
    self.no_tool += holes
    return None
  }
  let missing = match self.tools.get(n) {
    Some(Sized(diameter, plated, via)) =>
      return Some(
        (diameter, if plated is None { self.file_plated } else { plated }, via),
      )
    Some(Unbelieved) => self.unbelieved
    None => self.undefined
  }
  missing[n] = missing.get(n).unwrap_or(0L) + holes
  None
}

///|
/// Whether there is room for one more; reading stops where there isn't.
fn DrillReader::room(self : DrillReader) -> Bool {
  let { hits, slots, arcs, .. } = self.out
  if hits.length() + slots.length() + arcs.length() >= MAX_ENTITIES {
    self.say(
      "the drill file has more than \{MAX_ENTITIES} holes and slots; the rest were skipped",
    )
    self.stop = true
    return false
  }
  true
}

///|
fn DrillReader::slot(
  self : DrillReader,
  a : (Double, Double),
  b : (Double, Double),
) -> Unit {
  if !self.room() {
    return
  }
  self.is_drill = true
  if self.current(1L) is Some((diameter, plated, _)) {
    self.out.slots.push({
      a: vec2(a.0, a.1),
      b: vec2(b.0, b.1),
      diameter,
      plated,
    })
  }
}

///|
/// Where the given places lead from `from`; an axis that isn't given stays. None, counted: too far.
fn DrillReader::target(
  self : DrillReader,
  from : (Double, Double),
  x : Double?,
  y : Double?,
) -> (Double, Double)? {
  let axis = (old : Double, new : Double?) => {
    match new {
      Some(v) => if self.incremental { old + v } else { v }
      None => old
    }
  }
  let p = (axis(from.0, x), axis(from.1, y))
  if in_range(p) {
    Some(p)
  } else {
    self.far += 1L
    None
  }
}

///|
/// A place or a length in mm.
fn DrillReader::place(self : DrillReader, v : String) -> Double? {
  let (negative, body) = signed(v)
  let value = if body.contains(".") || self.decimal_points {
    plain_number(body)
  } else {
    let (whole, part) = match self.digits {
      Some(d) => d
      None => {
        let usual = if self.inch { (2, 4) } else { (3, 3) }
        self.guessed = Some(usual.1)
        usual
      }
    }
    implied(body, whole, part, self.leading)
  }
  guard value is Some(value) else { return None }
  let mm = (if negative { -value } else { value }) * self.scale()
  if mm.is_finite() {
    Some(mm)
  } else {
    None
  }
}

///|
fn DrillReader::finish(self : DrillReader) -> Drills raise Refused {
  self.out.guessed_decimals = self.guessed
  if self.no_tool > 0L {
    self.say(
      "\{self.no_tool} hole(s) came before any tool was chosen; they were skipped",
    )
  }
  let in_order = (tools : Map[Int32, Int64]) => {
    let out = tools.to_array()
    out.sort_by((a, b) => a.0.compare(b.0))
    out
  }
  for one in in_order(self.undefined) {
    self.say(
      "\{one.1} hole(s) use tool T\{one.0}, which the file never defines; they were skipped",
    )
  }
  for one in in_order(self.unbelieved) {
    self.say(
      "\{one.1} hole(s) use tool T\{one.0}, whose size was refused; they were skipped",
    )
  }
  if self.bad_arcs > 0 {
    self.say(
      "\{self.bad_arcs} routed arc(s) had no usable centre (missing, unreachable, or tighter than the tool); they were skipped",
    )
  }
  if self.far > 0L {
    self.say(
      "\{self.far} position(s) lie more than 1000000 mm from the origin; they were skipped",
    )
  }
  if self.unsaid > 0 {
    self.out.said.push("... and \{self.unsaid} more warning(s)")
  }
  if self.out.hits.is_empty() &&
    self.out.slots.is_empty() &&
    self.out.arcs.is_empty() {
    if !self.is_drill {
      refuse(
        "this is not an Excellon drill file: it has no drill header, tools or holes",
      )
    }
    // A board without unplated holes has such a file.
    self.out.said.insert(0, "the drill file has no holes or slots")
  }
  self.out
}

///|
fn in_range(p : (Double, Double)) -> Bool {
  p.0.is_finite() &&
  p.1.is_finite() &&
  p.0.abs() <= MAX_COORD &&
  p.1.abs() <= MAX_COORD
}

///|
/// The centre of an arc of radius `r` between two points. None: no such circle reaches both.
fn centre_of(
  a : (Double, Double),
  b : (Double, Double),
  r : Double,
  ccw : Bool,
) -> (Double, Double)? {
  let (dx, dy) = (b.0 - a.0, b.1 - a.1)
  let d = @det.hypot(dx, dy)
  let half = d / 2.0
  if !(d > 1.0e-9) || !r.is_finite() || r.abs() < half - 1.0e-9 {
    return None
  }
  let h = Double::max(r * r - half * half, 0.0).sqrt()
  let side = if ccw == (r > 0.0) { h } else { -h }
  Some(((a.0 + b.0) / 2.0 + -dy / d * side, (a.1 + b.1) / 2.0 + dx / d * side))
}

///|
/// A line's letters with what follows each. None: it has something else.
fn words_of(code : String) -> Words? {
  let out : Words = []
  let mut value = StringBuilder()
  let mut letter : Char? = None
  for c in code {
    if c.is_ascii_alphabetic() {
      if letter is Some(l) {
        out.push((l, value.to_string()))
      }
      letter = Some(c)
      value = StringBuilder()
    } else if letter is Some(_) && c is ('0'..<='9' | '+' | '-' | '.') {
      value.write_char(c)
    } else {
      return None
    }
  }
  if letter is Some(l) {
    out.push((l, value.to_string()))
  }
  Some(out)
}

///|
/// The number of a G, M or T code.
fn code_number(v : String) -> Int32? {
  if v.length() > 9 {
    return None
  }
  count(v).map(n => n.to_int())
}

///|
fn signed(v : String) -> (Bool, String) {
  match after(v, "-") {
    Some(rest) => (true, rest)
    None => (false, after(v, "+").unwrap_or(v))
  }
}

///|
/// A number of digits with a sign and one decimal point at most.
fn plain_number(v : String) -> Double? {
  let (negative, body) = signed(v)
  if body.length() > MAX_NUMBER ||
    !body.iter().all(c => c.is_ascii_digit() || c == '.') ||
    !body.iter().any(c => c.is_ascii_digit()) ||
    body.iter().filter(c => c == '.').count() > 1 {
    return None
  }
  let text = if body.contains(".") { "0\{body}0" } else { "0\{body}.0" }
  let value = @string.parse_double(text) catch { _ => return None }
  if !value.is_finite() {
    None
  } else if negative {
    Some(-value)
  } else {
    Some(value)
  }
}

///|
/// A number whose decimal point is left out, of `whole` digits before it and `part` after it.
fn implied(
  digits : String,
  whole : Int32,
  part : Int32,
  leading : Bool,
) -> Double? {
  if digits.length() > MAX_NUMBER || count(digits) is None {
    return None
  }
  let mut d = digits
  let split = if leading {
    while d.length() < whole {
      d = d + "0"
    }
    whole
  } else {
    while d.length() < part {
      d = "0" + d
    }
    d.length() - part
  }
  let value = @string.parse_double("0\{d[:split]}.\{d[split:]}0") catch {
    _ => return None
  }
  if value.is_finite() {
    Some(value)
  } else {
    None
  }
}

///|
/// How many digits a pattern like `000.000` has before and after its point.
fn digit_pattern(p : String) -> (Int32, Int32)? {
  let (whole, part) = halves(p, ".").unwrap_or((p, ""))
  if part.contains(".") ||
    whole.length() > 9 ||
    part.length() > 9 ||
    whole.length() + part.length() == 0 {
    return None
  }
  Some((whole.length(), part.length()))
}
