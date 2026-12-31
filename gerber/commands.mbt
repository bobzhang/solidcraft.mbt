// The commands of a Gerber file (RS-274X), one after another. Ported from the first pass of
// `crates/io/src/gerber.rs`, with what `vendor/gerber_parser` accepts. Apertures only matter for
// the image layers and aren't read.

///|
/// Which operation a line asks for.
priv enum Way {
  Draw
  Move
  Flash
}

///|
/// The values of an operation, in units of the file. None: not given.
priv struct Values {
  x : Double?
  y : Double?
  i : Double?
  j : Double?
}

///|
priv enum Command {
  Straight
  /// `true`: counter-clockwise.
  Turn(Bool)
  /// `true`: offsets have signs and arcs any length (G75).
  Quadrants(Bool)
  Region(Bool)
  /// Millimetres per unit.
  Unit(Double)
  Relative(Bool)
  /// Whether an aperture's own drawing begins or ends.
  Block(Bool)
  /// How often and how far apart what follows repeats.
  Repeat(Int64, Int64, Double, Double)
  RepeatEnd
  /// A setting of the whole image that isn't followed.
  Setting(String)
  Operate(Way, Values)
}

///|
const MAX_DIGITS : Int32 = 12

///|
/// The most different messages about a file; the others are counted.
const MAX_SAID : Int32 = 50

///|
/// What is said about a file, each once with how often it came.
priv struct Said {
  seen : Map[String, Int32]
  mut unsaid : Int32
}

///|
fn Said::add(self : Said, what : String) -> Unit {
  match self.seen.get(what) {
    Some(n) => self.seen[what] = n + 1
    None =>
      if self.seen.length() < MAX_SAID {
        self.seen[what] = 1
      } else {
        self.unsaid += 1
      }
  }
}

///|
fn Said::lines(self : Said) -> Array[String] {
  let out = self.seen
    .to_array()
    .map(one => if one.1 > 1 { "\{one.0} (\{one.1} times)" } else { one.0 })
  if self.unsaid > 0 {
    out.push("\{self.unsaid} more warnings were not listed.")
  }
  out
}

///|
/// A short part of the file for a message.
fn quote(text : String) -> String {
  clip(
    text.iter().filter(c => !c.is_control()).collect() |> String::from_array,
    40,
  )
}

///|
/// How the file writes numbers.
priv struct Format {
  /// Trailing zeros are left out.
  trailing : Bool
  whole : Int32
  part : Int32
}

///|
priv struct Pass {
  said : Said
  commands : Array[Command]
  mut format : Format?
  mut unit : String?
  mut relative : Bool
  /// The last operation drew: values alone draw on.
  mut drawing : Bool
  mut named : Bool
  mut function : String?
  mut ended : Bool
}

///|
/// The commands of a file. Refused is what makes its places unknown.
fn commands_of(text : String) -> Pass raise Refused {
  if text.length() > MAX_BYTES {
    refuse("the Gerber file is too large (over \{MAX_BYTES / 1048576} MiB)")
  }
  let pass : Pass = {
    said: { seen: Map([]), unsaid: 0, },
    commands: [],
    format: None,
    unit: None,
    relative: false,
    drawing: false,
    named: false,
    function: None,
    ended: false,
  }
  let end = text.length()
  let mut at = 0
  while !pass.ended {
    while at < end && is_space(text[at]) {
      at += 1
    }
    if at >= end {
      break
    }
    if text[at] == '%' {
      let start = at + 1
      let mut stop = start
      while stop < end && text[stop] != '%' {
        stop += 1
      }
      if stop >= end {
        pass.said.add(
          "The file ends inside a `%` command; the rest was skipped.",
        )
        break
      }
      pass.extended(text[start:stop].to_owned())
      at = stop + 1
    } else {
      let start = at
      while at < end && text[at] != '*' && text[at] != '%' {
        at += 1
      }
      let word = text[start:at].to_owned()
      if at < end && text[at] == '*' {
        at += 1
        pass.word(word.trim().to_owned())
      } else {
        pass.said.add(
          "A command is missing its closing `*` and was skipped: `\{quote(word)}`",
        )
      }
    }
  }
  pass
}

///|
fn is_space(c : UInt16) -> Bool {
  c == ' ' || (c >= '\t' && c <= '\r') || c == '\u{85}' || c == '\u{a0}'
}

///|
fn is_ascii(text : String) -> Bool {
  for i in 0..<text.length() {
    if text[i] > '\u{7f}' {
      return false
    }
  }
  true
}

///|
/// The words of a block. A number is whether it is below 0 and its digits.
priv struct Block {
  g : Array[Int64]
  mut d : Int64?
  mut m : Int64?
  mut x : (Bool, String)?
  mut y : (Bool, String)?
  mut i : (Bool, String)?
  mut j : (Bool, String)?
}

///|
/// The words of a block without spaces. None: it has something else, or a word twice.
fn block_of(text : String) -> Block? {
  let b : Block = {
    g: [],
    d: None,
    m: None,
    x: None,
    y: None,
    i: None,
    j: None,
  }
  let end = text.length()
  let mut at = 0
  while at < end {
    let letter = text[at]
    at += 1
    let mut negative = false
    if letter is ('X' | 'Y' | 'I' | 'J') && at < end && text[at] is ('-' | '+') {
      negative = text[at] == '-'
      at += 1
    }
    let start = at
    while at < end && text[at] is ('0'..<='9') {
      at += 1
    }
    let digits = text[start:at].to_owned()
    if digits == "" {
      return None
    }
    let code = count(digits)
    if code is Some(n) && n > 4294967295L && letter is ('G' | 'D' | 'M') {
      return None
    }
    let place = Some((negative, digits))
    match letter {
      'G' if b.g.length() < 8 && code is Some(n) => b.g.push(n)
      'D' if b.d is None => b.d = code
      'M' if b.m is None => b.m = code
      'X' if b.x is None => b.x = place
      'Y' if b.y is None => b.y = place
      'I' if b.i is None => b.i = place
      'J' if b.j is None => b.j = place
      _ => return None
    }
  }
  Some(b)
}

///|
fn two(n : Int64) -> String {
  if n < 10L {
    "0\{n}"
  } else {
    n.to_string()
  }
}

///|
/// The text of a `G04` block.
fn comment_text(word : String) -> String? {
  guard after(word, "G") is Some(rest) else { return None }
  let mut at = 0
  while at < rest.length() && rest[at] is ('0'..<='9') {
    at += 1
  }
  if count(rest[:at]) == Some(4L) {
    Some(rest[at:].to_owned())
  } else {
    None
  }
}

///|
/// An operation as it is quoted: without the way to draw in front of it.
fn alone(word : String) -> String {
  for way in ["G01", "G02", "G03"] {
    if after(word, way) is Some(rest) && rest != "" {
      return "\{rest}*"
    }
  }
  "\{word}*"
}

///|
/// A block that ends with `*`.
fn Pass::word(self : Pass, word : String) -> Unit raise Refused {
  if word == "" {
    return
  }
  if comment_text(word) is Some(comment) {
    // Attributes can be written as comments, for older readers.
    if after(comment.trim_start().to_owned(), "#@!") is Some(attribute) {
      self.attribute(attribute.trim().to_owned())
    }
    return
  }
  if !is_ascii(word) {
    self.said.add(
      "Skipped a command with characters that are not plain ASCII: `\{quote(word)}`",
    )
    return
  }
  let packed = StringBuilder()
  for c in word {
    if !c.is_whitespace() {
      packed.write_char(c)
    }
  }
  guard block_of(packed.to_string()) is Some(b) else {
    self.not_known(word)
    return
  }
  for g in b.g {
    match g {
      // The rest is a comment.
      4L => return
      54L | 55L => ()
      90L => self.go_relative(false)
      91L => {
        self.said.add(
          "The file uses incremental coordinates (G91), a deprecated command; read anyway.",
        )
        self.go_relative(true)
      }
      1L => self.commands.push(Straight)
      2L => self.commands.push(Turn(false))
      3L => self.commands.push(Turn(true))
      36L => self.commands.push(Region(true))
      37L => self.commands.push(Region(false))
      74L => self.commands.push(Quadrants(false))
      75L => self.commands.push(Quadrants(true))
      70L => self.unit_is("MOIN")
      71L => self.unit_is("MOMM")
      _ => self.said.add("Skipped an unknown G code G\{two(g)}.")
    }
  }
  let values = [b.x, b.y, b.i, b.j]
  let mut given = false
  for v in values {
    if v is Some((_, digits)) {
      given = true
      if digits.length() > MAX_DIGITS {
        refuse(
          "a Gerber coordinate has \{digits.length()} digits; at most \{MAX_DIGITS} make sense",
        )
      }
    }
  }
  if given && self.format is None {
    refuse(
      "a Gerber coordinate comes before the format statement (%FS...%), so its scale is unknown",
    )
  }
  match b.d {
    Some(1L) => self.operate(Draw, b, word)
    Some(2L) => self.operate(Move, b, word)
    Some(3L) => self.operate(Flash, b, word)
    Some(d) if d >= 10L && d <= 2147483647L => {
      if given {
        self.said.add(
          "Coordinates together with an aperture selection were skipped.",
        )
      }
      self.drawing = false
    }
    Some(d) => {
      self.said.add(
        "Skipped a block with the D code D\{two(d)}, which selects nothing.",
      )
      return
    }
    None =>
      if given {
        self.said.add(
          "Coordinates without an operation code reuse the previous one (deprecated); read anyway.",
        )
        if self.drawing {
          self.operate(Draw, b, word)
        } else {
          self.not_read(alone(word))
        }
      }
  }
  match b.m {
    Some(0L | 1L | 2L) => self.ended = true
    Some(m) => self.said.add("Skipped an unknown M code M\{two(m)}.")
    None => ()
  }
}

///|
fn Pass::operate(self : Pass, way : Way, b : Block, word : String) -> Unit {
  let mut good = true
  let value = (given : (Bool, String)?) => {
    guard given is Some((negative, digits)) else { return None }
    guard self.format is Some(format) else { return None }
    let mut digits = digits
    if format.trailing {
      while digits.length() < format.whole + format.part {
        digits = digits + "0"
      }
    }
    // As a whole number of the smallest step, so that one division rounds.
    let mut n = count(digits).unwrap_or(0L)
    let mut most = 1L
    for _ in 0..<(format.whole + format.part) {
      most *= 10L
    }
    if n >= most {
      good = false
    }
    for _ in format.part..<6 {
      n *= 10L
    }
    Some((if negative { -n } else { n }).to_double() / 1.0e6)
  }
  let values : Values = {
    x: value(b.x),
    y: value(b.y),
    i: value(b.i),
    j: value(b.j),
  }
  if !good {
    self.not_read(alone(word))
    return
  }
  self.drawing = way is Draw
  self.commands.push(Operate(way, values))
}

///|
fn Pass::go_relative(self : Pass, relative : Bool) -> Unit {
  self.relative = relative
  self.commands.push(Relative(relative))
}

///|
/// The unit, which a file may give twice.
fn Pass::unit_is(self : Pass, unit : String) -> Unit {
  match self.unit {
    None => {
      self.unit = Some(unit)
      self.commands.push(Unit(if unit == "MOIN" { INCH } else { 1.0 }))
    }
    Some(said) => if said != unit { self.not_read("%\{unit}*%") }
  }
}

///|
fn Pass::not_known(self : Pass, what : String) -> Unit {
  self.said.add("Skipped a command this reader does not know: `\{quote(what)}`")
}

///|
fn Pass::not_read(self : Pass, what : String) -> Unit {
  self.said.add("Skipped a command that could not be read: `\{quote(what)}`")
}

///|
/// What stands between two `%`.
fn Pass::extended(self : Pass, body : String) -> Unit raise Refused {
  let kept = StringBuilder()
  for c in body {
    if c != '\r' && c != '\n' {
      kept.write_char(c)
    }
  }
  let body = kept.to_string().trim().to_owned()
  if !is_ascii(body) {
    self.said.add(
      "Skipped a command with characters that are not plain ASCII: `%\{quote(body)}%`",
    )
    return
  }
  if body.has_prefix("AM") {
    return
  }
  for cmd in body.split("*") {
    let cmd = cmd.trim().to_owned()
    if cmd == "" {
      continue
    }
    let head = if cmd.length() > 2 { cmd[:2].to_owned() } else { cmd }
    let rest = if cmd.length() > 2 { cmd[2:].to_owned() } else { "" }
    let good = match head {
      "FS" => {
        let format = self.format_of(cmd)
        if self.format is None {
          self.format = Some(format)
          self.commands.push(Relative(self.relative))
          true
        } else {
          false
        }
      }
      "MO" => {
        if !(rest is ("MM" | "IN")) {
          refuse(
            "the Gerber file uses an unknown unit `\{quote(cmd)}` (expected %MOMM*% or %MOIN*%)",
          )
        }
        self.unit_is(cmd)
        true
      }
      "TF" => {
        self.attribute(cmd)
        true
      }
      "TA" | "TO" | "TD" | "LN" | "AD" => true
      "AB" =>
        match (rest, after(rest, "D").bind(d => count(d))) {
          ("", _) => {
            self.commands.push(Block(false))
            true
          }
          (_, Some(code)) if code >= 10L => {
            self.commands.push(Block(true))
            true
          }
          _ => false
        }
      "LP" => rest.has_prefix("D") || rest.has_prefix("C")
      "LM" => rest is ("N" | "X" | "Y" | "XY")
      "LR" => number(rest) is Some(_)
      "LS" => number(rest).map(v => v >= 0.0).unwrap_or(false)
      "SR" =>
        if rest == "" {
          self.commands.push(RepeatEnd)
          true
        } else if repeat_of(rest) is Some(repeat) {
          self.commands.push(repeat)
          true
        } else {
          false
        }
      "IP" => rest is ("POS" | "NEG")
      "IN" => {
        let first = !self.named
        self.named = true
        first
      }
      "IR" =>
        match rest {
          "0" => true
          "90" | "180" | "270" => self.setting(head)
          _ => false
        }
      "AS" =>
        match rest {
          "AXBY" => true
          "AYBX" => self.setting(head)
          _ => false
        }
      "MI" | "OF" | "SF" => {
        let usual = if head == "SF" { 1.0 } else { 0.0 }
        match pair_of(rest, "A", "B") {
          Some((a, b)) =>
            if a.unwrap_or(usual) != usual || b.unwrap_or(usual) != usual {
              self.setting(head)
            } else {
              true
            }
          None => false
        }
      }
      _ => {
        self.said.add(
          "Skipped a command this reader does not know: `%\{quote(cmd)}%`",
        )
        true
      }
    }
    if !good {
      self.not_read("%\{cmd}*%")
    }
  }
}

///|
fn Pass::setting(self : Pass, code : String) -> Bool {
  self.commands.push(Setting(code))
  true
}

///|
/// A number as commands have them: a sign, digits and a point.
fn number(text : String) -> Double? {
  let (negative, body) = signed(text)
  let digits = match halves(body, ".") {
    Some((whole, part)) => {
      if part != "" && count(part) is None {
        return None
      }
      whole
    }
    None => body
  }
  if count(digits) is None || text.length() > 64 {
    return None
  }
  let v = @string.parse_double(
    "\{body}\{if body.has_suffix(".") { "0" } else { "" }}",
  ) catch {
    _ => return None
  }
  Some(if negative { -v } else { v })
}

///|
/// The numbers after two letters, each of which can be left out.
fn pair_of(
  text : String,
  first : String,
  second : String,
) -> (Double?, Double?)? {
  let (a, b) = match halves(text, second) {
    Some((a, b)) => (a, Some(b))
    None => (text, None)
  }
  let mut x : Double? = None
  let mut y : Double? = None
  if a != "" {
    guard after(a, first).bind(number) is Some(v) else { return None }
    x = Some(v)
  }
  if b is Some(b) {
    guard number(b) is Some(v) else { return None }
    y = Some(v)
  }
  Some((x, y))
}

///|
/// `X3Y2I5.0J4.0`.
fn repeat_of(text : String) -> Command? {
  guard after(text, "X") is Some(text) &&
    halves(text, "Y") is Some((nx, text)) &&
    halves(text, "I") is Some((ny, text)) &&
    halves(text, "J") is Some((dx, dy)) &&
    count(nx) is Some(nx) &&
    count(ny) is Some(ny) &&
    nx <= 4294967295L &&
    ny <= 4294967295L &&
    number(dx) is Some(dx) &&
    number(dy) is Some(dy) else {
    return None
  }
  Some(Repeat(nx, ny, dx, dy))
}

///|
fn[T] bad(cmd : String, why : String) -> T raise Refused {
  refuse("the Gerber format statement `%\{quote(cmd)}%` cannot be read\{why}")
}

///|
/// `FSLAX46Y46`.
fn Pass::format_of(self : Pass, cmd : String) -> Format raise Refused {
  if cmd.length() < 4 {
    bad(cmd, "")
  }
  let trailing = match cmd[2] {
    'L' | 'D' => false
    'T' => true
    _ => bad(cmd, "")
  }
  let relative = match cmd[3] {
    'A' => false
    'I' => true
    _ => bad(cmd, "")
  }
  let digit = (k : Int32) => {
    if k < cmd.length() && cmd[k] is ('0'..<='9') {
      Some((cmd[k] - '0').to_int())
    } else {
      None
    }
  }
  let mut x : (Int32, Int32)? = None
  let mut y : (Int32, Int32)? = None
  let mut k = 4
  while k < cmd.length() {
    match cmd[k] {
      'X' | 'Y' => {
        guard digit(k + 1) is Some(whole) && digit(k + 2) is Some(part) else {
          bad(cmd, "")
        }
        if cmd[k] == 'X' {
          x = Some((whole, part))
        } else {
          y = Some((whole, part))
        }
        k += 3
      }
      // Old files give the lengths of other codes too.
      'N' | 'G' | 'D' | 'M' => {
        if digit(k + 1) is None {
          bad(cmd, "")
        }
        k += 2
      }
      _ => bad(cmd, "")
    }
  }
  guard x is Some(x) && y is Some(y) else { bad(cmd, "") }
  if x != y {
    bad(cmd, ": X and Y have different numbers of digits")
  }
  let (whole, part) = x
  if whole < 1 || whole > 6 || part > 6 {
    bad(cmd, ": it needs 1 to 6 integer digits and at most 6 decimals")
  }
  if trailing {
    self.said.add(
      "The file omits trailing zeros, a deprecated coordinate format; read anyway.",
    )
  }
  if relative {
    self.said.add(
      "The file uses incremental coordinates, a deprecated coordinate format; read anyway.",
    )
  }
  if self.format is None {
    self.relative = relative
  }
  { trailing, whole, part, }
}

///|
/// `TF.FileFunction,Profile,NP`: what the file is.
fn Pass::attribute(self : Pass, text : String) -> Unit {
  guard after(text, "TF") is Some(rest) else { return }
  let (name, value) = halves(rest, ",").unwrap_or((rest, ""))
  if name.trim() == ".FileFunction" {
    self.function = Some(value.trim().to_owned())
  }
}
