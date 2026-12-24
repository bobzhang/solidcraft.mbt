// Reading a design's JSON while keeping the way to each value. The original reads the
// design into records first (`Document` in `crates/doc/src/document.rs`), so there is
// nothing like this there.

///|
/// The way to a value, from the value up.
priv enum Way {
  Root
  Under(Way, Step)
}

///|
fn Way::steps(self : Way) -> Array[Step] {
  let out = []
  let mut way = self
  while way is Under(up, step) {
    out.push(step)
    way = up
  }
  out.rev_in_place()
  out
}

///|
/// A value of the document, and the way to it.
priv struct Node {
  value : Json
  way : Way
}

///|
fn Node::root(document : Json) -> Node {
  { value: document, way: Root, }
}

///|
/// Raise: the value is not `wanted`.
fn[T] Node::damaged(self : Node, wanted : String) -> T raise UsesError {
  let where_ = StringBuilder()
  for i, step in self.way.steps() {
    match step {
      Key(key) => {
        if i > 0 {
          where_.write_char('.')
        }
        where_.write_string(key)
      }
      At(index) => where_.write_string("[\{index}]")
    }
  }
  let what = if where_.is_empty() { "it" } else { "`\{where_}`" }
  raise Invalid("damaged design: \{what} is not \{wanted}")
}

///|
fn Node::fields(self : Node) -> Map[String, Json] raise UsesError {
  match self.value {
    Object(fields) => fields
    _ => self.damaged("an object")
  }
}

///|
/// The field `key`, when there is one.
fn Node::field(self : Node, key : String) -> Node? raise UsesError {
  self
  .fields()
  .get(key)
  .map(value => { value, way: Under(self.way, Key(key)), })
}

///|
/// The field `key`, when there is one and it is not `null`.
fn Node::option(self : Node, key : String) -> Node? raise UsesError {
  match self.field(key) {
    Some({ value: Null, .. }) => None
    found => found
  }
}

///|
/// The field `key`, which has to be there.
fn Node::need(self : Node, key : String) -> Node raise UsesError {
  match self.field(key) {
    Some(node) => node
    None => self.damaged("whole: it has no `\{key}`")
  }
}

///|
fn Node::items(self : Node) -> Array[Node] raise UsesError {
  match self.value {
    Array(items) =>
      items.mapi((i, value) => { value, way: Under(self.way, At(i)), })
    _ => self.damaged("a list")
  }
}

///|
/// The items of the list `key`, none when there is no such field.
fn Node::list(self : Node, key : String) -> Array[Node] raise UsesError {
  match self.field(key) {
    Some(node) => node.items()
    None => []
  }
}

///|
fn Node::text(self : Node) -> String raise UsesError {
  match self.value {
    String(text) => text
    _ => self.damaged("a text")
  }
}

///|
/// The name an object has.
fn Node::name(self : Node) -> String raise UsesError {
  self.need("name").text()
}

///|
/// The field `type` that says which of several things an object is.
fn Node::kind(self : Node) -> String raise UsesError {
  self.need("type").text()
}

///|
/// An id: a whole number of up to 64 bits.
fn Node::id(self : Node) -> UInt64 raise UsesError {
  let wanted = "an id"
  guard self.value is Number(x, repr~) else { self.damaged(wanted) }
  match repr {
    Some(digits) => {
      if digits.is_empty() || !digits.iter().all(c => c.is_ascii_digit()) {
        self.damaged(wanted)
      }
      @string.parse_uint64(digits) catch {
        _ => self.damaged(wanted)
      }
    }
    None =>
      if x >= 0 && x <= 9007199254740991.0 && x == x.floor() {
        x.to_uint64()
      } else {
        self.damaged(wanted)
      }
  }
}

///|
fn Node::number(self : Node) -> Double raise UsesError {
  match self.value {
    Number(x, ..) => x
    _ => self.damaged("a number")
  }
}

///|
/// Add the text that is this value to the places.
fn Node::found(
  self : Node,
  reads : Reads,
  user : String,
  out : Array[Place],
) -> Unit raise UsesError {
  out.push({ path: self.way.steps(), text: self.text(), reads, user, })
}

///|
/// A number as Rust writes it: the shortest digits that read back as it, never with an
/// exponent, and no point after a whole number.
fn number_text(x : Double) -> String {
  if x == 0 {
    return if 1.0 / x < 0 { "-0" } else { "0" }
  }
  let text = x.abs().to_string()
  let sign = if x < 0 { "-" } else { "" }
  let (digits, exponent) = match text.split_once("e") {
    Some((digits, exponent)) =>
      (
        digits,
        @string.parse_int(exponent.strip_prefix("+").unwrap_or(exponent)) catch {
          _ => 0
        },
      )
    None => (text[:], 0)
  }
  let (whole, part) = digits.split_once(".").unwrap_or((digits, ""))
  let part = if part == "0" { part[:0] } else { part }
  let all = "\{whole}\{part}"
  let point = whole.length() + exponent
  if point <= 0 {
    "\{sign}0.\{"0".repeat(-point)}\{all}"
  } else if point >= all.length() {
    "\{sign}\{all}\{"0".repeat(point - all.length())}"
  } else {
    "\{sign}\{all[:point]}.\{all[point:]}"
  }
}
