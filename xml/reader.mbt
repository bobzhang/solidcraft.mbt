// A pull parser for XML 1.0, written from the specification. It stands in for
// the Rust crate `quick_xml`, which SolidCraft reads with, and is as lenient
// where that is: attributes are looked at only when asked for, the document may
// end with elements open or have text outside its root. It is stricter in one
// thing: a document type declaration is an error, or is passed over where that is
// asked for, so there are no entities to expand or to fetch.

///|
/// What a document is made of, in order.
pub(all) enum Event {
  Start(Tag)
  /// `<name …/>`: no `End` follows.
  Empty(Tag)
  /// The name, as written.
  End(BytesView)
  /// Text between tags, as written; `Reader::text` gives what it means.
  Text(BytesView)
  /// The inside of a `<![CDATA[…]]>`.
  CData(BytesView)
  /// The inside of a `<!--…-->`.
  Comment(BytesView)
  /// The inside of a `<?…?>`, the XML declaration too.
  Instruction(BytesView)
  Eof
}

///|
/// The prefix of a namespace declaration, what it stands for, and how deep the
/// element that makes it is.
priv struct Binding {
  prefix : BytesView
  uri : String
  depth : Int32
}

///|
/// Reads a document held in memory as UTF-8.
struct Reader {
  bytes : BytesView
  mut at : Int32
  /// The names of the open elements.
  open : Array[BytesView]
  max_depth : Int32
  mut skip_doctype : Bool
  bindings : Array[Binding]
  /// The bindings of deeper elements end with the next event.
  mut scope : Int32
}

///|
/// The deepest elements may be nested, if the reader is not told otherwise.
pub const MAX_DEPTH : Int32 = 1024

///|
/// The largest document read, if the reader is not told otherwise.
pub const MAX_BYTES : Int32 = 1073741824

///|
/// Most namespace declarations in force at once.
const MAX_BINDINGS : Int32 = 1024

///|
/// A reader at the start of `bytes`. It refuses a document of more than
/// `max_bytes`, one that is not UTF-8 by its first bytes, and, when it gets
/// there, elements nested more than `max_depth` deep. A document type declaration is
/// refused too, or passed over with `skip_doctype`: one, of 64 KiB at most, whose entities stay
/// unknown.
pub fn Reader::new(
  bytes : BytesView,
  max_depth~ : Int32 = MAX_DEPTH,
  max_bytes~ : Int32 = MAX_BYTES,
  skip_doctype~ : Bool = false,
) -> Reader raise XmlError {
  if bytes.length() > max_bytes {
    fail_at("a document of more than \{max_bytes} bytes", 0)
  }
  let at = match bytes {
    [0xEF, 0xBB, 0xBF, ..] => 3
    [0xFE, 0xFF, ..] | [0xFF, 0xFE, ..] =>
      fail_at("the document is in UTF-16, and only UTF-8 is read", 0)
    _ => 0
  }
  { bytes, at, open: [], max_depth, skip_doctype, bindings: [], scope: 0, }
}

///|
/// How many elements are open.
pub fn Reader::depth(self : Reader) -> Int32 {
  self.open.length()
}

///|
/// How many bytes have been read.
pub fn Reader::position(self : Reader) -> Int32 {
  self.at
}

///|
/// Where `end` is, from `from` on.
fn Reader::find_end(
  self : Reader,
  from : Int32,
  end : Bytes,
  what : String,
) -> Int32 raise XmlError {
  let bytes = self.bytes
  let last = end[end.length() - 1]
  let mut at = from + end.length() - 1
  while true {
    at = index_of(bytes, last, at)
    if at >= bytes.length() {
      fail_at(
        "\{what} not closed: `\{shown(end)}` not found before end of input",
        self.at,
      )
    }
    let start = at + 1 - end.length()
    if bytes.clamped_view(start~, end=at + 1) == end[:] {
      return start
    }
    at += 1
  }
  from
}

///|
/// The next piece of the document. After `Eof` it is `Eof` again; after an error
/// the reader is where it was.
pub fn Reader::next(self : Reader) -> Event raise XmlError {
  while self.bindings.last() is Some(b) && b.depth > self.scope {
    self.bindings.pop() |> ignore
  }
  let bytes = self.bytes
  let start = self.at
  if start >= bytes.length() {
    return Eof
  }
  if bytes[start] != b'<' {
    let end = self.text_end()
    self.at = end
    return Text(bytes.clamped_view(start~, end~))
  }
  match bytes.clamped_view(start=start + 1) {
    [b'/', ..] => self.end_tag()
    [b'?', ..] => {
      let end = self.find_end(start + 2, b"?>", "instruction")
      self.at = end + 2
      Instruction(bytes.clamped_view(start=start + 2, end~))
    }
    [.. b"!--", ..] => {
      let end = self.find_end(start + 4, b"-->", "comment")
      self.at = end + 3
      Comment(bytes.clamped_view(start=start + 4, end~))
    }
    [.. b"![CDATA[", ..] => {
      let end = self.find_end(start + 9, b"]]>", "CDATA section")
      self.at = end + 3
      CData(bytes.clamped_view(start=start + 9, end~))
    }
    [b'!', .. rest] =>
      if @utf8.decode_lossy(rest.clamped_view(end=7)).equal_ignore_ascii_case(
          "DOCTYPE",
        ) {
        if self.skip_doctype {
          self.at = self.doctype_end()
          self.skip_doctype = false
          return self.next()
        }
        fail_at("a document type declaration is not read", start)
      } else {
        fail_at("`<!` starts neither a comment nor a CDATA section", start)
      }
    _ => self.start_tag()
  }
}

///|
/// The most bytes of a document type declaration that is passed over.
const MAX_DOCTYPE_BYTES : Int32 = 65536

///|
/// Where the document type declaration at the reader ends: at the first `>` outside its
/// quotes, comments, instructions and the declarations in its brackets.
fn Reader::doctype_end(self : Reader) -> Int32 raise XmlError {
  let most = self.at + MAX_DOCTYPE_BYTES
  let cut = self.bytes.length() > most
  let bytes = if cut { self.bytes[:most] } else { self.bytes }
  let mut at = self.at + 9
  let mut inside = false
  while at < bytes.length() {
    match bytes.clamped_view(start=at) {
      [.. b"<!--", ..] => at = self.find_end(at + 4, b"-->", "comment") + 3
      [.. b"<?", ..] => at = self.find_end(at + 2, b"?>", "instruction") + 2
      [b'"' | b'\'' as quote, ..] => at = index_of(bytes, quote, at + 1) + 1
      [b'[', ..] => {
        inside = true
        at += 1
      }
      [b']', ..] => {
        inside = false
        at += 1
      }
      [b'>', ..] => {
        at += 1
        if !inside {
          return at
        }
      }
      _ => at += 1
    }
  }
  fail_at(
    if cut {
      "the document type declaration is larger than 64 KiB"
    } else {
      "the document type declaration is not closed"
    },
    self.at,
  )
}

///|
/// Where the text at the reader ends. A `&` in it must have its `;`, though what
/// is between is looked at only by `text`.
fn Reader::text_end(self : Reader) -> Int32 raise XmlError {
  let bytes = self.bytes
  let n = bytes.length()
  let mut ampersand = -1
  let mut at = self.at
  while at < n {
    match bytes[at] {
      b'<' => break
      b'&' => {
        if ampersand >= 0 {
          break
        }
        ampersand = at
      }
      b';' => ampersand = -1
      _ => ()
    }
    at += 1
  }
  if ampersand >= 0 {
    fail_at("`&` without a `;` after it", ampersand)
  }
  at
}

///|
fn Reader::end_tag(self : Reader) -> Event raise XmlError {
  let start = self.at + 2
  let close = self.find_end(start, b">", "tag")
  let mut end = close
  while end > start && is_blank(self.bytes[end - 1]) {
    end -= 1
  }
  let name = self.bytes.clamped_view(start~, end~)
  match self.open.last() {
    None =>
      fail_at(
        "close tag `</\{shown(name)}>` does not match any open tag",
        self.at,
      )
    Some(expected) if expected != name =>
      fail_at(
        "expected `</\{shown(expected)}>`, but `</\{shown(name)}>` was found",
        self.at,
      )
    Some(_) => ()
  }
  self.open.pop() |> ignore
  self.scope = self.open.length()
  self.at = close + 1
  End(name)
}

///|
fn Reader::start_tag(self : Reader) -> Event raise XmlError {
  let bytes = self.bytes
  let n = bytes.length()
  let start = self.at + 1
  // A `>` in quotes is part of a value. The name ends at the first white space.
  let mut name_size = -1
  let mut quote = b'\x00'
  let mut may_bind = false
  let mut close = start
  while close < n {
    let b = bytes[close]
    if quote != 0 {
      if b == quote {
        quote = 0
      }
    } else if b == b'>' {
      break
    } else if b is (b'"' | b'\'') {
      quote = b
    } else if is_blank(b) {
      if name_size < 0 {
        name_size = close - start
      }
    } else if b == b'x' && !may_bind {
      may_bind = bytes.clamped_view(start=close) is [.. b"xmlns", ..]
    }
    close += 1
  }
  if close >= n {
    fail_at("tag not closed: `>` not found before end of input", self.at)
  }
  let is_empty = close > start && bytes[close - 1] == b'/'
  let end = if is_empty { close - 1 } else { close }
  let size = end - start
  let name_size = if name_size < 0 || name_size > size {
    size
  } else {
    name_size
  }
  if name_size == 0 {
    fail_at("a tag without a name", self.at)
  }
  let tag : Tag = {
    raw: bytes.clamped_view(start~, end~),
    name_size,
    at: self.at,
  }
  let depth = self.open.length() + 1
  if depth > self.max_depth {
    fail_at("elements nested more than \{self.max_depth} deep", self.at)
  }
  if may_bind {
    self.bind(tag, depth)
  }
  self.at = close + 1
  if is_empty {
    // Its declarations hold until the next event.
    self.scope = depth - 1
    Empty(tag)
  } else {
    self.open.push(tag.name())
    self.scope = depth
    Start(tag)
  }
}

///|
/// Note the namespaces a tag declares. What is wrong with an attribute is left
/// for whoever reads it.
fn Reader::bind(self : Reader, tag : Tag, depth : Int32) -> Unit raise XmlError {
  let attributes = tag.attributes()
  while true {
    let attribute = attributes.next() catch { _ => continue }
    guard attribute is Some(a) else { break }
    let prefix = match a.key {
      [.. b"xmlns"] => a.key.clamped_view(end=0)
      [.. b"xmlns:", .. prefix] => prefix
      _ => continue
    }
    let uri = a.value() catch { _ => continue }
    if self.bindings.length() >= MAX_BINDINGS {
      fail_at("more than \{MAX_BINDINGS} namespace declarations", tag.at)
    }
    self.bindings.push({ prefix, uri, depth, })
  }
}

///|
/// The namespace that the element name `name` of the last event is in, or an
/// attribute's name: an attribute without a prefix is in none. `None` too for a
/// prefix that was not declared.
pub fn Reader::namespace_of(
  self : Reader,
  name : BytesView,
  of_attribute~ : Bool = false,
) -> String? {
  let colon = index_of(name, b':', 0)
  let prefix = if colon < name.length() {
    name.clamped_view(end=colon)
  } else if of_attribute {
    return None
  } else {
    name.clamped_view(end=0)
  }
  if prefix is [.. b"xml"] {
    return Some("http://www.w3.org/XML/1998/namespace")
  }
  for i = self.bindings.length() - 1; i >= 0; i = i - 1 {
    let b = self.bindings[i]
    if b.prefix == prefix {
      return if b.uri.is_empty() { None } else { Some(b.uri) }
    }
  }
  None
}

///|
/// What the text of the last event, a `Text`, means: references put in place and line ends
/// as `\n`. An error if a reference is unknown or it is not UTF-8.
pub fn Reader::text(self : Reader, raw : BytesView) -> String raise XmlError {
  resolved(raw, self.at - raw.length(), false)
}
