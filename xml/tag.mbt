///|
/// A start tag, or a whole empty element.
pub struct Tag {
  /// What is between `<` and `>`, or `/>`.
  priv raw : BytesView
  /// How long the name is.
  priv name_size : Int32
  /// Where the tag is in the document.
  at : Int32
}

///|
/// The name as written, prefix and all.
pub fn Tag::name(self : Tag) -> BytesView {
  self.raw.clamped_view(end=self.name_size)
}

///|
/// The name without its prefix.
pub fn Tag::local_name(self : Tag) -> BytesView {
  local_name(self.name())
}

///|
/// The attributes, read one by one. Nothing about them has been checked yet: a
/// tag with broken attributes is still an event of the reader.
pub fn Tag::attributes(self : Tag) -> Attributes {
  { tag: self, at: self.name_size, skip: No, keys: [], more_keys: None, }
}

///|
/// An attribute.
pub struct Attribute {
  /// The name as written, prefix and all.
  key : BytesView
  /// The value as written, without its quotes.
  raw : BytesView
  /// Where the value is in the document.
  at : Int32
}

///|
/// The name without its prefix.
pub fn Attribute::local_name(self : Attribute) -> BytesView {
  local_name(self.key)
}

///|
/// The value as it is meant: references put in place, and each line end, tab or
/// new line as a space. An error if a reference is unknown or it is not UTF-8.
pub fn Attribute::value(self : Attribute) -> String raise XmlError {
  resolved(self.raw, self.at, true)
}

///|
/// What to pass over after an attribute that was refused.
priv enum Skip {
  No
  /// A value without quotes: up to the next white space.
  Word
  /// The value of a repeated attribute, at its `=`.
  Value
}

///|
/// The attributes of a tag that are still to come.
struct Attributes {
  tag : Tag
  mut at : Int32
  mut skip : Skip
  /// The names so far, and all of them by hash once they are many.
  keys : Array[BytesView]
  mut more_keys : Map[BytesView, Unit]?
}

///|
/// How many names are compared one by one.
const FEW_KEYS : Int32 = 16

///|
/// Remember a name; false if the tag had it before.
fn Attributes::is_new(self : Attributes, key : BytesView) -> Bool {
  match self.more_keys {
    Some(seen) => {
      if seen.contains(key) {
        return false
      }
      seen[key] = ()
    }
    None => {
      for k in self.keys {
        if k == key {
          return false
        }
      }
      self.keys.push(key)
      if self.keys.length() > FEW_KEYS {
        let seen = Map([])
        for k in self.keys {
          seen[k] = ()
        }
        self.more_keys = Some(seen)
      }
    }
  }
  true
}

///|
/// The first place from `at` on that is not white space, or the end.
fn Attributes::past_blanks(self : Attributes, at : Int32) -> Int32 {
  let raw = self.tag.raw
  let mut at = at
  while at < raw.length() && is_blank(raw[at]) {
    at += 1
  }
  at
}

///|
/// Pass over what an attribute that was refused left.
fn Attributes::recover(self : Attributes) -> Unit {
  let raw = self.tag.raw
  let n = raw.length()
  let word_end = (from : Int32) => {
    let mut at = from
    while at < n && !is_blank(raw[at]) {
      at += 1
    }
    at
  }
  match self.skip {
    No => ()
    Word => self.at = word_end(self.at)
    Value => {
      let start = self.past_blanks(self.at + 1)
      self.at = if start < n && raw[start] is (b'"' | b'\'') {
        index_of(raw, raw[start], start + 1) + 1
      } else {
        word_end(start)
      }
    }
  }
  self.skip = No
}

///|
/// The next attribute; `None` after the last. After an error, the one after it
/// can still be asked for: a repeated name, a name without a value and a value
/// without quotes are each passed over, and a name whose value was broken counts
/// as used.
pub fn Attributes::next(self : Attributes) -> Attribute? raise XmlError {
  self.recover()
  let raw = self.tag.raw
  let n = raw.length()
  // Bytes from the document's start; the tag's `<` is before `raw`.
  let base = self.tag.at + 1
  let start = self.past_blanks(self.at)
  if start >= n {
    self.at = n
    return None
  }
  let mut end = start
  while end < n && raw[end] != b'=' && !is_blank(raw[end]) {
    end += 1
  }
  let equals = self.past_blanks(end)
  let key = raw.clamped_view(start~, end~)
  if equals >= n || raw[equals] != b'=' {
    self.at = equals
    fail_at("attribute `\{shown(key)}` has no value", base + start)
  }
  if !self.is_new(key) {
    self.at = equals
    self.skip = Value
    fail_at("attribute `\{shown(key)}` is there twice", base + start)
  }
  let open = self.past_blanks(equals + 1)
  if open >= n {
    self.at = n
    fail_at("attribute `\{shown(key)}` has no value", base + start)
  }
  let quote = raw[open]
  if !(quote is (b'"' | b'\'')) {
    self.at = open
    self.skip = Word
    fail_at("the value of attribute `\{shown(key)}` is not quoted", base + open)
  }
  let close = index_of(raw, quote, open + 1)
  if close >= n {
    self.at = n
    fail_at("the value of attribute `\{shown(key)}` has no end", base + open)
  }
  self.at = close + 1
  Some({
    key,
    raw: raw.clamped_view(start=open + 1, end=close),
    at: base + open + 1,
  })
}
