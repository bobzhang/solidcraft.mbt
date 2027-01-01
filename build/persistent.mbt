// Names saved before a name inside a name stood in parentheses (`F5:blend:A|B`), read as the
// names they were and written as today's (`F5:blend(A|B)`). Ported from
// `crates/doc/src/persistent_name.rs` and its `lexer.rs`, `parser.rs` and `write.rs`. A role and
// other text is kept as written, which is how the original writes each back.

///|
/// The longest name read.
const MAX_NAME_LEN : Int32 = 1048576

///|
/// The deepest nesting read.
const MAX_NAME_DEPTH : Int32 = 32

///|
priv enum NameTok {
  Feature(UInt64)
  Word
  Colon
  Pipe
  Comma
  Open
  Close
  Hash(UInt64)
  Tie(UInt64)
  Copy(UInt64, UInt64)
}

///|
priv struct NameToken {
  kind : NameTok
  start : Int32
  end : Int32
}

///|
priv enum NameBase {
  Blend(UInt64, ReadEdge)
  Inner(UInt64, ReadFace)
  /// Its feature, when it has one, and its text.
  Written(UInt64?, String)
}

///|
priv enum NameSuffix {
  CopyOf(UInt64, UInt64)
  Piece(Array[ReadFace], UInt64?)
  Numbered(UInt64)
}

///|
priv struct ReadFace {
  base : NameBase
  suffixes : Array[NameSuffix]
}

///|
priv struct ReadEdge {
  faces : Array[ReadFace]
  tie : UInt64?
}

///|
/// The name does not read.
priv suberror Unread

///|
/// Whether a name is written in the older form, with a name inside a name after a colon.
fn in_old_form(name : String) -> Bool {
  name.contains(":blend:") || name.contains(":inner:")
}

///|
/// An edge's name as it is written now; as it is when it does not read.
fn edge_written_now(name : String) -> String {
  let name = without_converted_walls(name)
  if !in_old_form(name) {
    return name
  }
  ReadEdge::parse(name, 0).write() catch {
    _ => name
  }
}

///|
/// A face's name as it is written now (`written_now`).
fn face_written_now(name : String) -> String {
  let name = without_converted_walls(name)
  if !in_old_form(name) {
    return name
  }
  ReadFace::parse(name, 0).write() catch {
    _ => name
  }
}

///|
/// `name` without the wall of a converted plate that version 21 wrote behind the faces of a flange
/// on it (`F9:top:F4:side(F3:+x|F3:+z)`): SolidCraft writes no such name.
fn without_converted_walls(name : String) -> String {
  guard name.contains(":side(") else { return name }
  let out = StringBuilder()
  let mut from = 0
  let mut i = 0
  while i < name.length() {
    if name[i] == ':' && name[i + 1:].has_prefix("F") {
      let mut j = i + 2
      while j < name.length() && name[j] is ('0'..<='9') {
        j += 1
      }
      if j > i + 2 && name[j:].has_prefix(":side(") {
        let mut depth = 1
        j += 6
        while j < name.length() && depth > 0 {
          match name[j] {
            '(' => depth += 1
            ')' => depth -= 1
            _ => ()
          }
          j += 1
        }
        guard depth == 0 else { return name }
        out.write_string(name[from:i].to_owned())
        from = j
        i = j
        continue
      }
    }
    i += 1
  }
  out.write_string(name[from:].to_owned())
  out.to_string()
}

///|
/// A plain decimal number, one that writes back the same.
fn plain_number(s : StringView, most : UInt64) -> UInt64? {
  if s.is_empty() || !all_digits(s) || (s.length() > 1 && s[0] == '0') {
    return None
  }
  let mut n = 0UL
  for c in s {
    let d = (c.to_int() - 48).to_uint64()
    if n > (most - d) / 10UL {
      return None
    }
    n = n * 10UL + d
  }
  Some(n)
}

///|
/// The digits from `i` on as a number, and where they end.
fn number_at(s : String, i : Int32, most : UInt64) -> (UInt64, Int32)? {
  let mut end = i
  while end < s.length() && s[end] >= '0' && s[end] <= '9' {
    end = end + 1
  }
  plain_number(s[i:end], most).map(n => (n, end))
}

///|
const MOST_U32 : UInt64 = 4294967295UL

///|
const MOST_U64 : UInt64 = 18446744073709551615UL

///|
/// The separator starting at `i`, if one does.
fn separator_at(s : String, i : Int32) -> NameToken? {
  if i >= s.length() {
    return None
  }
  let one = (kind : NameTok, end : Int32) => {
    Some(({ kind, start: i, end, } : NameToken))
  }
  let next = (c : UInt16) => i + 1 < s.length() && s[i + 1] == c
  match s[i] {
    ':' => one(Colon, i + 1)
    '|' => one(Pipe, i + 1)
    ',' => one(Comma, i + 1)
    ']' => one(Close, i + 1)
    '#' =>
      if next('[') {
        one(Open, i + 2)
      } else {
        match number_at(s, i + 1, MOST_U32) {
          Some((k, end)) => one(Hash(k), end)
          None => None
        }
      }
    '~' =>
      match number_at(s, i + 1, MOST_U32) {
        Some((k, end)) => one(Tie(k), end)
        None => None
      }
    '@' =>
      if next('F') &&
        number_at(s, i + 2, MOST_U64) is Some((feature, dot)) &&
        dot < s.length() &&
        s[dot] == '.' &&
        number_at(s, dot + 1, MOST_U32) is Some((instance, end)) {
        one(Copy(feature, instance), end)
      } else {
        None
      }
    _ => None
  }
}

///|
fn name_tokens(s : String) -> Array[NameToken] {
  let out = []
  let mut i = 0
  while i < s.length() {
    if separator_at(s, i) is Some(t) {
      out.push(t)
      i = t.end
      continue
    }
    if s[i] == 'F' &&
      number_at(s, i + 1, MOST_U64) is Some((n, end)) &&
      end < s.length() &&
      s[end] == ':' {
      out.push({ kind: Feature(n), start: i, end, })
      i = end
      continue
    }
    let start = i
    i = i + 1
    while i < s.length() && separator_at(s, i) is None {
      i = i + 1
    }
    out.push({ kind: Word, start, end: i, })
  }
  out
}

///|
priv struct NameParser {
  s : String
  toks : Array[NameToken]
  mut at : Int32
}

///|
fn NameParser::new(s : String, depth : Int32) -> NameParser raise Unread {
  if s.length() > MAX_NAME_LEN || depth > MAX_NAME_DEPTH {
    raise Unread
  }
  { s, toks: name_tokens(s), at: 0, }
}

///|
fn NameParser::kind(self : NameParser, ahead : Int32) -> NameTok? {
  self.toks.get(self.at + ahead).map(t => t.kind)
}

///|
fn NameParser::place(self : NameParser) -> Int32 {
  match self.toks.get(self.at) {
    Some(t) => t.start
    None => self.s.length()
  }
}

///|
fn ReadFace::parse(s : String, depth : Int32) -> ReadFace raise Unread {
  let p = NameParser::new(s, depth)
  let face = p.face(depth)
  if p.at < p.toks.length() {
    raise Unread
  }
  face
}

///|
fn ReadEdge::parse(s : String, depth : Int32) -> ReadEdge raise Unread {
  let p = NameParser::new(s, depth)
  // A number ending the text is this edge's, not that of a blend's edge inside it.
  let tie = if p.toks.last() is Some({ kind: Tie(k), .. }) {
    ignore(p.toks.pop())
    Some(k)
  } else {
    None
  }
  let edge = p.edge(depth, 2147483647)
  if p.at < p.toks.length() {
    raise Unread
  }
  { faces: edge.faces, tie, }
}

///|
/// Faces joined by `|`, at most `most` of them.
fn NameParser::edge(
  self : NameParser,
  depth : Int32,
  most : Int32,
) -> ReadEdge raise Unread {
  let faces = [self.face(depth + 1)]
  while faces.length() < most && self.kind(0) is Some(Pipe) {
    self.at = self.at + 1
    faces.push(self.face(depth + 1))
  }
  let tie = if self.kind(0) is Some(Tie(k)) {
    self.at = self.at + 1
    Some(k)
  } else {
    None
  }
  { faces, tie, }
}

///|
/// `<word>:` where the parser is.
fn NameParser::keyword(self : NameParser, word : String) -> Bool {
  self.toks.get(self.at) is Some({ kind: Word, start, end, }) &&
  self.s[start:end] == word &&
  self.kind(1) is Some(Colon)
}

///|
/// The text in parentheses from `from` on, the parser after them.
fn NameParser::nested(self : NameParser, from : Int32) -> String raise Unread {
  let mut depth = 1
  let mut close = from
  while close < self.s.length() {
    match self.s[close] {
      '(' => depth = depth + 1
      ')' => depth = depth - 1
      _ => ()
    }
    if depth == 0 {
      break
    }
    close = close + 1
  }
  if depth != 0 {
    raise Unread
  }
  while self.toks.get(self.at) is Some(t) && t.start <= close {
    if t.end > close + 1 {
      raise Unread
    }
    self.at = self.at + 1
  }
  self.s[from:close].to_owned()
}

///|
fn NameParser::face(self : NameParser, depth : Int32) -> ReadFace raise Unread {
  if depth > MAX_NAME_DEPTH {
    raise Unread
  }
  let face : ReadFace = if self.kind(0) is Some(Feature(feature)) &&
    self.kind(1) is Some(Colon) {
    self.at = self.at + 2
    let at = self.place()
    let rest = self.s[at:]
    if rest.has_prefix("blend(") {
      let inner = self.nested(at + 6)
      if plain_number(inner, MOST_U32) is Some(_) {
        { base: Written(Some(feature), "blend(\{inner})"), suffixes: [], }
      } else {
        {
          base: Blend(feature, ReadEdge::parse(inner, depth + 1)),
          suffixes: [],
        }
      }
    } else if rest.has_prefix("inner(") {
      let inner = self.nested(at + 6)
      { base: Inner(feature, ReadFace::parse(inner, depth + 1)), suffixes: [], }
    } else if rest.has_prefix("relief(") {
      let inner = self.nested(at + 7)
      ignore(ReadEdge::parse(inner, depth + 1))
      { base: Written(Some(feature), "relief(\{inner})"), suffixes: [], }
    } else if self.keyword("blend") {
      self.at = self.at + 2
      self.old_blend(feature, depth)
    } else if self.keyword("inner") {
      self.at = self.at + 2
      let (offsets, moved) = later_suffixes(feature, self.face(depth + 1))
      { base: Inner(feature, offsets), suffixes: moved, }
    } else {
      { base: Written(Some(feature), self.text()), suffixes: [], }
    }
  } else {
    { base: Written(None, self.text()), suffixes: [], }
  }
  self.suffixes(face, depth)
  face
}

///|
/// A blend's face in the older form, the parser after `blend:`.
fn NameParser::old_blend(
  self : NameParser,
  feature : UInt64,
  depth : Int32,
) -> ReadFace raise Unread {
  if self.toks.get(self.at) is Some({ kind: Word, start, end, }) &&
    plain_number(self.s[start:end], MOST_U32) is Some(k) &&
    !(self.kind(1) is Some(Word | Colon | Feature(_))) {
    self.at = self.at + 1
    return { base: Written(Some(feature), "blend(\{k})"), suffixes: [], }
  }
  // It names the edge it rounds by two faces at most: the rest is the outer edge's.
  let edge = self.edge(depth + 1, 2)
  let mut moved = []
  if edge.faces.pop() is Some(last) {
    let (kept, later) = later_suffixes(feature, last)
    edge.faces.push(kept)
    moved = later
  }
  { base: Blend(feature, edge), suffixes: moved, }
}

///|
/// Words and colons up to the next other token, as written.
fn NameParser::text(self : NameParser) -> String raise Unread {
  let start = self.place()
  let mut end = start
  while self.toks.get(self.at) is Some(t) &&
        t.kind is (Word | Colon | Feature(_)) {
    end = t.end
    self.at = self.at + 1
  }
  if end == start {
    raise Unread
  }
  self.s[start:end].to_owned()
}

///|
fn NameParser::suffixes(
  self : NameParser,
  face : ReadFace,
  depth : Int32,
) -> Unit raise Unread {
  while self.kind(0) is Some(kind) {
    match kind {
      Copy(feature, instance) => {
        self.at = self.at + 1
        face.suffixes.push(CopyOf(feature, instance))
      }
      Open => {
        self.at = self.at + 1
        let around = [self.face(depth + 1)]
        while self.kind(0) is Some(Comma) {
          self.at = self.at + 1
          around.push(self.face(depth + 1))
        }
        guard self.kind(0) is Some(Close) else { raise Unread }
        self.at = self.at + 1
        let tie = if self.kind(0) is Some(Hash(k)) {
          self.at = self.at + 1
          Some(k)
        } else {
          None
        }
        face.suffixes.push(Piece(around, tie))
      }
      Hash(k) => {
        self.at = self.at + 1
        face.suffixes.push(Numbered(k))
      }
      _ => return
    }
  }
}

///|
/// The feature a face was made by.
fn ReadFace::maker(self : ReadFace) -> UInt64? {
  match self.base {
    Blend(f, _) | Inner(f, _) => Some(f)
    Written(f, _) => f
  }
}

///|
/// A nested face without the suffixes at its end that name a later feature than the outer
/// face's, and those: they are the outer face's.
fn later_suffixes(
  feature : UInt64,
  inner : ReadFace,
) -> (ReadFace, Array[NameSuffix]) {
  let later = (s : NameSuffix) => {
    match s {
      CopyOf(f, _) => f > feature
      Piece(around, _) =>
        around.any(face => face.maker() is Some(f) && f > feature)
      Numbered(_) => false
    }
  }
  let moved = []
  let kept = inner.suffixes.copy()
  while kept.last() is Some(s) && later(s) {
    moved.push(s)
    ignore(kept.pop())
  }
  ({ base: inner.base, suffixes: kept, }, moved.rev())
}

///|
fn ReadFace::write(self : ReadFace) -> String {
  let mut out = match self.base {
    Blend(f, edge) => "F\{f}:blend(\{edge.write()})"
    Inner(f, face) => "F\{f}:inner(\{face.write()})"
    Written(Some(f), role) => "F\{f}:\{role}"
    Written(None, text) => text
  }
  for s in self.suffixes {
    out = out +
      (match s {
        CopyOf(f, k) => "@F\{f}.\{k}"
        Piece(around, tie) => {
          let faces = around.map(a => a.write()).join(",")
          "#[\{faces}]" + tie.map_or("", k => "#\{k}")
        }
        Numbered(k) => "#\{k}"
      })
  }
  out
}

///|
fn ReadEdge::write(self : ReadEdge) -> String {
  self.faces.map(f => f.write()).join("|") + self.tie.map_or("", k => "~\{k}")
}
