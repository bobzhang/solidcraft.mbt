// Ported from solidcore/crates/solidcore-record/src/step/p21.rs: the text of an ISO 10303-21
// exchange file as entities and their parameters. Input is hostile: sizes, counts and nesting
// are capped, nothing is allocated from a count read out of the file, and every refusal is an
// error with the line it is at.

///|
/// The longest file read.
const MAX_BYTES : Int32 = 268_435_456

///|
/// Fewest bytes a real file spends on one parameter and on one record. The counts are held to
/// it, so the memory follows the text.
const BYTES_PER_PARAM : Int32 = 4

///|
const BYTES_PER_RECORD : Int32 = 16

///|
/// The deepest parameter list.
const MAX_NESTING : Int32 = 64

///|
/// The most parts of a complex entity.
const MAX_PARTS : Int32 = 64

///|
/// A parameter.
priv enum Val {
  Int(Int64)
  Real(Double)
  Text(String)
  /// `.NAME.`, without its dots.
  Enum(String)
  Ref(Int64)
  List(Array[Val])
  /// `NAME(…)`: what it holds.
  Typed(Array[Val])
  /// `$`, `*` or a binary value: nothing this reader can use.
  Null
}

///|
fn Val::number(self : Val) -> Double? {
  match self {
    Real(x) => if x.is_nan() || x.is_inf() { None } else { Some(x) }
    Int(i) => Some(i.to_double())
    Typed([v]) => v.number()
    _ => None
  }
}

///|
/// An integer that fits a count or an index.
fn Val::whole(self : Val) -> Int32? {
  match self {
    Int(i) =>
      if i >= -2147483648L && i <= 2147483647L {
        Some(i.to_int())
      } else {
        None
      }
    Real(x) =>
      if x.floor() == x && x.abs() < 2147483647.0 {
        Some(x.to_int())
      } else {
        None
      }
    _ => None
  }
}

///|
/// The parts of an entity: one, or those of a complex one.
priv struct Entity {
  records : Array[(String, Array[Val])]
}

///|
fn Entity::is_complex(self : Entity) -> Bool {
  self.records.length() > 1
}

///|
fn Entity::name(self : Entity) -> String {
  match self.records.get(0) {
    Some((name, _)) => name
    None => ""
  }
}

///|
/// The parameters of a simple entity.
fn Entity::params(self : Entity) -> Array[Val] {
  match self.records.get(0) {
    Some((_, p)) => p
    None => []
  }
}

///|
fn Entity::record(self : Entity, name : String) -> Array[Val]? {
  for r in self.records {
    if r.0 == name {
      return Some(r.1)
    }
  }
  None
}

///|
fn Entity::has(self : Entity, name : String) -> Bool {
  self.record(name) is Some(_)
}

///|
/// Parameter `i` of a simple entity, `$` when there is none.
fn Entity::at(self : Entity, i : Int32) -> Val {
  self.params().get(i).unwrap_or(Null)
}

///|
fn Entity::ref_at(self : Entity, i : Int32) -> Int64? {
  if self.at(i) is Ref(r) {
    Some(r)
  } else {
    None
  }
}

///|
/// A parsed file.
priv struct Exchange {
  /// FILE_NAME's preprocessor version.
  mut preprocessor : String
  /// The schemas of FILE_SCHEMA.
  mut schemas : Array[String]
  entities : @hashmap.HashMap[Int64, Entity]
  /// Their numbers, as the file lists them.
  order : Array[Int64]
  /// How many entities have a number another one had first. The first is kept.
  mut repeated : Int32
  /// The first of those.
  mut first_repeated : Int64
}

///|
fn Exchange::get(self : Exchange, id : Int64) -> Entity? {
  self.entities.get(id)
}

///|
priv struct Lexer {
  s : BytesView
  mut i : Int32
  mut params : Int32
  mut records : Int32
}

///|
/// The byte at `i`, -1 past the end.
fn Lexer::at(self : Lexer, i : Int32) -> Int32 {
  if i >= 0 && i < self.s.length() {
    self.s[i].to_int()
  } else {
    -1
  }
}

///|
fn Lexer::peek(self : Lexer) -> Int32 {
  self.at(self.i)
}

///|
fn Lexer::error(self : Lexer, message : String) -> StepError {
  let mut line = 1
  for k in 0..<self.i {
    if self.at(k) == '\n' {
      line += 1
    }
  }
  Refused("STEP syntax error at line \{line}: \{message}")
}

///|
fn is_space(c : Int32) -> Bool {
  c == ' ' || (c >= 9 && c <= 13)
}

///|
fn is_digit(c : Int32) -> Bool {
  c >= '0' && c <= '9'
}

///|
fn is_letter(c : Int32) -> Bool {
  (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z')
}

///|
/// Where the comment that starts at `i` ends, `None` when it doesn't.
fn Lexer::comment_end(self : Lexer, i : Int32) -> Int32? {
  for k in (i + 2)..<(self.s.length() - 1) {
    if self.s[k] == b'*' && self.s[k + 1] == b'/' {
      return Some(k + 2)
    }
  }
  None
}

///|
/// Passes blanks and comments.
fn Lexer::blanks(self : Lexer) -> Unit raise StepError {
  while true {
    let c = self.peek()
    if is_space(c) {
      self.i += 1
    } else if c == '/' && self.at(self.i + 1) == '*' {
      match self.comment_end(self.i) {
        Some(end) => self.i = end
        None => raise self.error("unterminated comment")
      }
    } else {
      break
    }
  }
}

///|
fn Lexer::eat(self : Lexer, c : Char) -> Bool raise StepError {
  self.blanks()
  if self.peek() == c.to_int() {
    self.i += 1
    true
  } else {
    false
  }
}

///|
fn Lexer::expect(self : Lexer, c : Char) -> Unit raise StepError {
  if !self.eat(c) {
    raise self.error("expected `\{c}`")
  }
}

///|
fn Lexer::text(self : Lexer, from : Int32, to : Int32) -> String {
  @utf8.decode_lossy(self.s[from:to])
}

///|
fn Lexer::keyword(self : Lexer) -> String raise StepError {
  self.blanks()
  let start = self.i
  if self.peek() == '!' {
    self.i += 1
  }
  while true {
    let c = self.peek()
    if is_letter(c) || is_digit(c) || c == '_' || c == '-' {
      self.i += 1
    } else {
      break
    }
  }
  if self.i == start {
    raise self.error("expected a keyword")
  }
  self.text(start, self.i).to_upper()
}

///|
/// The digits here as a whole number, `None` when there are none or too many.
fn Lexer::digits(self : Lexer) -> Int64? {
  let start = self.i
  let mut n = 0L
  while is_digit(self.peek()) {
    if self.i - start < 18 {
      n = n * 10L + (self.peek() - '0').to_int64()
    }
    self.i += 1
  }
  if self.i == start || self.i - start > 18 {
    None
  } else {
    Some(n)
  }
}

///|
fn Lexer::number(self : Lexer) -> Val raise StepError {
  let start = self.i
  let mut whole = true
  let mut digits = 0
  let mut exponent = false
  let o = StringBuilder()
  while true {
    let c = self.peek()
    if is_digit(c) {
      if !exponent {
        digits += 1
      }
    } else if c == '.' || c == 'E' || c == 'e' {
      whole = false
      if c != '.' {
        // (`1.` and `1.E5` are STEP's, not every number parser's)
        if self.at(self.i - 1) == '.' {
          o.write_char('0')
        }
        exponent = true
      }
    } else if c != '+' && c != '-' {
      break
    }
    o.write_char(c.unsafe_to_char())
    self.i += 1
  }
  let shown = self.text(start, self.i)
  if digits == 0 {
    raise self.error("bad number `\{shown}`")
  }
  if whole {
    let end = self.i
    let negative = self.at(start) == '-'
    self.i = start + (if negative || self.at(start) == '+' { 1 } else { 0 })
    let n = self.digits()
    if self.i != end {
      raise self.error("bad number `\{shown}`")
    }
    match n {
      Some(n) => return Int(if negative { -n } else { n })
      None => raise self.error("integer `\{shown}` out of range")
    }
  }
  if self.at(self.i - 1) == '.' {
    o.write_char('0')
  }
  // One sign, one point before the exponent, one exponent with digits.
  let mut k = start
  let sign = () => if self.at(k) == '+' || self.at(k) == '-' { k += 1 }
  let run = () => {
    let from = k
    while is_digit(self.at(k)) {
      k += 1
    }
    k > from
  }
  sign()
  run() |> ignore
  if self.at(k) == '.' {
    k += 1
    run() |> ignore
  }
  if self.at(k) == 'E' || self.at(k) == 'e' {
    k += 1
    sign()
    if !run() {
      k = start
    }
  }
  if k != self.i {
    raise self.error("bad number `\{shown}`")
  }
  let text = o.to_string()
  let text = if text.has_prefix("+") { text[1:].to_owned() } else { text }
  let x = @string.parse_double(text) catch {
    _ =>
      // Too large or too small a power of ten isn't an error of the syntax.
      if exponent {
        return Real(@double.not_a_number)
      } else {
        raise self.error("bad number `\{shown}`")
      }
  }
  Real(x)
}

///|
/// Whether a string may end before `j`: what follows, past blanks and comments, is `,`, `)` or
/// the end of the file.
fn Lexer::string_may_end(self : Lexer, j : Int32) -> Bool {
  let mut j = j
  while true {
    let c = self.at(j)
    if is_space(c) {
      j += 1
    } else if c == '/' && self.at(j + 1) == '*' {
      match self.comment_end(j) {
        Some(end) => j = end
        None => return true
      }
    } else {
      return c < 0 || c == ',' || c == ')'
    }
  }
  true
}

///|
/// A string, past its opening quote.
fn Lexer::string(self : Lexer) -> String raise StepError {
  let raw = Buffer()
  while true {
    let c = self.peek()
    if c < 0 {
      raise self.error("unterminated string")
    }
    if c == '\'' {
      if self.at(self.i + 1) == '\'' {
        raw.write_byte(b'\'')
        self.i += 2
        continue
      }
      self.i += 1
      if self.string_may_end(self.i) {
        break
      }
      // An apostrophe the writer did not double.
      raw.write_byte(b'\'')
      continue
    }
    if c != '\n' && c != '\r' {
      raw.write_byte(c.to_byte())
    }
    self.i += 1
  }
  decoded(raw.to_bytes())
}

///|
/// The value of `n` hexadecimal digits at `i`, -1 when they aren't.
fn hex_at(s : BytesView, i : Int32, n : Int32) -> Int32 {
  if i + n > s.length() {
    return -1
  }
  let mut v = 0
  for k in i..<(i + n) {
    let c = s[k].to_int()
    let d = if is_digit(c) {
      c - '0'
    } else if c >= 'A' && c <= 'F' {
      c - 'A' + 10
    } else if c >= 'a' && c <= 'f' {
      c - 'a' + 10
    } else {
      return -1
    }
    v = (v << 4) | d
  }
  v
}

///|
fn char_or(code : Int32) -> Char {
  match code.to_char() {
    Some(c) => c
    None => '?'
  }
}

///|
/// A string with its escapes read: `\X\hh`, `\X2\...\X0\`, `\X4\...\X0\`, `\S\c`, `\\`.
fn decoded(raw : Bytes) -> String {
  let o = StringBuilder()
  let n = raw.length()
  let at = (i : Int32) => if i < n { raw[i].to_int() } else { -1 }
  let mut i = 0
  // No `\X0\` from here on.
  let mut unended = n + 1
  while i < n {
    if at(i) != '\\' {
      let start = i
      while i < n && at(i) != '\\' {
        i += 1
      }
      o.write_string(@utf8.decode_lossy(raw[start:i]))
      continue
    }
    if at(i + 1) == '\\' {
      o.write_char('\\')
      i += 2
      continue
    }
    if at(i + 1) == 'X' && at(i + 2) == '\\' {
      let v = hex_at(raw, i + 3, 2)
      if v >= 0 {
        o.write_char(char_or(v))
        i += 5
        continue
      }
    }
    let width = if at(i + 1) != 'X' || at(i + 3) != '\\' {
      0
    } else if at(i + 2) == '2' {
      4
    } else if at(i + 2) == '4' {
      8
    } else {
      0
    }
    if width > 0 && i < unended {
      let mut end = i + 4
      while end < n &&
            !(at(end) == '\\' &&
            at(end + 1) == 'X' &&
            at(end + 2) == '0' &&
            at(end + 3) == '\\') {
        end += 1
      }
      if end < n {
        let mut k = i + 4
        while k < end {
          let v = hex_at(raw, k, if k + width <= end { width } else { end - k })
          k += width
          if v >= 0xD800 && v < 0xDC00 && width == 4 && k + width <= end {
            let low = hex_at(raw, k, width)
            if low >= 0xDC00 && low < 0xE000 {
              o.write_char(
                char_or(0x10000 + ((v - 0xD800) << 10) + (low - 0xDC00)),
              )
              k += width
              continue
            }
          }
          o.write_char(char_or(v))
        }
        i = end + 4
        continue
      }
      unended = i
    }
    if at(i + 1) == 'S' &&
      at(i + 2) == '\\' &&
      at(i + 3) >= 0x20 &&
      at(i + 3) <= 0x7E {
      o.write_char(char_or(at(i + 3) + 128))
      i += 4
      continue
    }
    o.write_char('\\')
    i += 1
  }
  o.to_string()
}

///|
fn Lexer::param(self : Lexer, depth : Int32) -> Val raise StepError {
  if depth > MAX_NESTING {
    raise self.error("parameters nested too deeply")
  }
  if self.params >= self.s.length() / BYTES_PER_PARAM {
    raise Refused("STEP file has more parameters than its length allows")
  }
  self.params += 1
  self.blanks()
  let c = self.peek()
  if c < 0 {
    raise self.error("unexpected end of file")
  }
  match c {
    '$' => {
      self.i += 1
      Null
    }
    '*' => {
      self.i += 1
      Null
    }
    '\'' => {
      self.i += 1
      Text(self.string())
    }
    '"' => {
      self.i += 1
      while self.peek() >= 0 && self.peek() != '"' {
        self.i += 1
      }
      self.expect('"')
      Null
    }
    '#' => {
      self.i += 1
      match self.digits() {
        Some(n) => Ref(n)
        None => raise self.error("bad entity reference")
      }
    }
    '(' => {
      self.i += 1
      List(self.rest_of_list(depth + 1))
    }
    _ =>
      if c == '.' &&
        (is_letter(self.at(self.i + 1)) || self.at(self.i + 1) == '_') {
        self.i += 1
        let start = self.i
        while self.peek() >= 0 && self.peek() != '.' {
          self.i += 1
        }
        let name = self.text(start, self.i).trim().to_owned().to_upper()
        self.expect('.')
        Enum(name)
      } else if is_digit(c) || c == '+' || c == '-' || c == '.' {
        self.number()
      } else if is_letter(c) || c == '!' {
        self.keyword() |> ignore
        self.expect('(')
        Typed(self.rest_of_list(depth + 1))
      } else {
        raise self.error("unexpected `\{char_or(c)}`")
      }
  }
}

///|
/// Parameters past an opening `(`, and the `)`.
fn Lexer::rest_of_list(
  self : Lexer,
  depth : Int32,
) -> Array[Val] raise StepError {
  let out = []
  if self.eat(')') {
    return out
  }
  while true {
    out.push(self.param(depth))
    if self.eat(',') {
      continue
    }
    self.expect(')')
    break
  }
  out
}

///|
fn Lexer::record(self : Lexer) -> (String, Array[Val]) raise StepError {
  if self.records >= self.s.length() / BYTES_PER_RECORD + 1 {
    raise Refused("STEP file has more records than its length allows")
  }
  self.records += 1
  let name = self.keyword()
  let name = short_names.get(name).unwrap_or(name)
  self.expect('(')
  if name == "FILL_AREA_STYLE" && self.eat(',') {
    // Some writers leave out the blank name before the list of styles.
    self.expect('(')
    let styles = Val::List(self.rest_of_list(2))
    self.expect(')')
    return (name, [Text(""), styles])
  }
  (name, self.rest_of_list(1))
}

///|
/// Passes a section that is not read (edition 3's anchors, references and signatures).
fn Lexer::pass_section(self : Lexer) -> Unit raise StepError {
  while true {
    self.blanks()
    let c = self.peek()
    if c < 0 {
      raise self.error("unterminated section")
    }
    if c == '\'' || c == '"' || c == '<' {
      let end = if c == '<' { '>'.to_int() } else { c }
      self.i += 1
      while self.peek() != end {
        if self.peek() < 0 {
          raise self.error("unterminated section")
        }
        self.i += 1
      }
      self.i += 1
    } else if is_letter(c) || is_digit(c) || c == '_' || c == '-' || c == '!' {
      if self.keyword() == "ENDSEC" && self.eat(';') {
        break
      }
    } else {
      self.i += 1
    }
  }
}

///|
/// Where the next line that starts with a capital begins.
fn Lexer::next_header_line(self : Lexer, from : Int32) -> Int32? {
  let n = self.s.length()
  let mut i = from
  while i < n {
    while i < n && self.at(i) != '\n' {
      i += 1
    }
    i += 1
    while i < n && (self.at(i) == ' ' || self.at(i) == '\t') {
      i += 1
    }
    if self.at(i) >= 'A' && self.at(i) <= 'Z' {
      return Some(i)
    }
  }
  None
}

///|
fn Lexer::header(self : Lexer, ex : Exchange) -> Unit raise StepError {
  while true {
    // The header only describes the file: a record that doesn't parse is passed over.
    self.blanks()
    let start = self.i
    let record = try {
      let name = self.keyword()
      if name == "DATA" {
        self.i = start
        raise NotCovered("")
      }
      if name == "ENDSEC" {
        self.expect(';')
        (name, [])
      } else {
        self.expect('(')
        let p = self.rest_of_list(1)
        self.expect(';')
        (name, p)
      }
    } catch {
      NotCovered(_) => raise self.error("expected `ENDSEC;` before `DATA`")
      e =>
        match self.next_header_line(start) {
          Some(i) => {
            self.i = i
            continue
          }
          None => raise e
        }
    }
    match record {
      ("ENDSEC", _) => break
      ("FILE_NAME", p) => if p.get(4) is Some(Text(s)) { ex.preprocessor = s }
      ("FILE_SCHEMA", [List(names), ..]) =>
        ex.schemas = names.filter_map(n => {
          if n is Text(s) {
            Some(s)
          } else {
            None
          }
        })
      _ => ()
    }
  }
}

///|
fn Lexer::data(self : Lexer, ex : Exchange) -> Unit raise StepError {
  if self.eat('(') {
    self.rest_of_list(1) |> ignore
  }
  self.expect(';')
  while true {
    self.blanks()
    if self.peek() != '#' {
      let k = self.keyword()
      if k == "ENDSEC" {
        self.expect(';')
        break
      }
      raise self.error("unexpected `\{k}` in DATA")
    }
    self.i += 1
    guard self.digits() is Some(id) else { raise self.error("bad entity id") }
    self.expect('=')
    let records = []
    if self.eat('(') {
      while !self.eat(')') {
        if records.length() > MAX_PARTS {
          raise self.error("complex entity with too many parts")
        }
        records.push(self.record())
      }
    } else {
      records.push(self.record())
    }
    self.expect(';')
    if ex.entities.contains(id) {
      if ex.repeated == 0 {
        ex.first_repeated = id
      }
      ex.repeated += 1
    } else {
      ex.entities.set(id, { records, })
      ex.order.push(id)
    }
  }
}

///|
/// The file's entities.
fn parse(text : BytesView) -> Exchange raise StepError {
  if text.length() > MAX_BYTES {
    raise Refused(
      "STEP file too large (\{text.length() >> 20} MB, limit \{MAX_BYTES >> 20} MB)",
    )
  }
  // (a UTF-8 byte order mark)
  let text = if text.length() >= 3 &&
    text[0] == b'\xEF' &&
    text[1] == b'\xBB' &&
    text[2] == b'\xBF' {
    text[3:]
  } else {
    text
  }
  let lx = { s: text, i: 0, params: 0, records: 0, }
  let magic = lx.keyword() catch { _ => "" }
  if magic != "ISO-10303-21" {
    raise Refused("not a STEP file (no ISO-10303-21 header)")
  }
  lx.expect(';')
  let ex = {
    preprocessor: "",
    schemas: [],
    entities: @hashmap.HashMap([]),
    order: [],
    repeated: 0,
    first_repeated: 0L,
  }
  while true {
    lx.blanks()
    if lx.peek() < 0 {
      raise Refused("STEP file ends without END-ISO-10303-21")
    }
    match lx.keyword() {
      "HEADER" => {
        lx.expect(';')
        lx.header(ex)
      }
      "DATA" => lx.data(ex)
      "END-ISO-10303-21" => {
        lx.expect(';')
        break
      }
      "ANCHOR" | "REFERENCE" | "SIGNATURE" => lx.pass_section()
      k => raise lx.error("unexpected `\{k}`")
    }
  }
  ex
}
