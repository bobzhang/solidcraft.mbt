// Saved values read strictly, with the words the original's reader has for what does not fit.

///|
/// Why a weld, or a request about one, is refused.
#derive(Eq, Debug)
pub suberror Refused {
  Refused(String)
}

///|
pub fn Refused::message(self : Refused) -> String {
  let Refused(why) = self
  why
}

///|
fn[T] refuse(why : String) -> T raise Refused {
  raise Refused(why)
}

///|
/// A number as its text has it; a whole one with no text of its own is an integer.
fn text_of(x : Double, repr : String?) -> String {
  match repr {
    Some(text) => text
    None if x == x.round() && x.abs() < 1.0e15 => x.to_int64().to_string()
    None => @jsontext.number(x)
  }
}

///|
/// A saved value named as the original's reader names one it did not expect.
fn unexpected(value : Json) -> String {
  match value {
    Null => "null"
    True => "boolean `true`"
    False => "boolean `false`"
    Number(x, repr~) => {
      let text = text_of(x, repr)
      if text.contains(".") || text.contains("e") || text.contains("E") {
        "floating point `\{text}`"
      } else {
        "integer `\{text}`"
      }
    }
    String(text) => "string \{Json::string(text).stringify()}"
    Array(_) => "sequence"
    Object(_) => "map"
  }
}

///|
fn[T] mismatch(value : Json, expected : String) -> T raise Refused {
  refuse("invalid type: \{unexpected(value)}, expected \{expected}")
}

///|
/// The fields of one saved record, each known by name.
priv struct Fields {
  of : Map[String, Json]
}

///|
/// The fields of `value`, which may have no others than `known`.
fn Fields::of(
  value : Json,
  known : ReadOnlyArray[String],
  what : String,
) -> Fields raise Refused {
  guard value is Object(of) else { mismatch(value, "struct \{what}") }
  for name, _ in of {
    if !known.contains(name) {
      let all = known.iter().map(k => "`\{k}`").join(", ")
      refuse("unknown field `\{name}`, expected \{one_of(known.length(), all)}")
    }
  }
  { of, }
}

///|
fn one_of(n : Int32, all : String) -> String {
  match n {
    1 => all
    2 => all.replace(old=", ", new=" or ")
    _ => "one of \{all}"
  }
}

///|
/// The value of `name`, one that may be left out or null.
fn[T] Fields::maybe(
  self : Fields,
  name : String,
  read : (Json) -> T raise Refused,
) -> T? raise Refused {
  match self.of.get(name) {
    None | Some(Null) => None
    Some(value) => Some(read(value))
  }
}

///|
/// The value of `name`, or `default` where it is left out.
fn[T] Fields::value(
  self : Fields,
  name : String,
  read : (Json) -> T raise Refused,
  default : T,
) -> T raise Refused {
  match self.of.get(name) {
    None => default
    Some(value) => read(value)
  }
}

///|
fn[T] Fields::needed(
  self : Fields,
  name : String,
  read : (Json) -> T raise Refused,
) -> T raise Refused {
  match self.of.get(name) {
    None => refuse("missing field `\{name}`")
    Some(value) => read(value)
  }
}

///|
fn flag(value : Json) -> Bool raise Refused {
  match value {
    True => true
    False => false
    _ => mismatch(value, "a boolean")
  }
}

///|
fn text(value : Json) -> String raise Refused {
  match value {
    String(text) => text
    _ => mismatch(value, "a string")
  }
}

///|
fn number(value : Json) -> Double raise Refused {
  match value {
    Number(x, ..) => x
    _ => mismatch(value, "f64")
  }
}

///|
/// A whole number up to `most`, of the type called `kind`.
fn whole(value : Json, kind : String, most : Double) -> Double raise Refused {
  match value {
    Number(x, repr~) => {
      let text = text_of(x, repr)
      if text.contains(".") || text.contains("e") || text.contains("E") {
        mismatch(value, kind)
      }
      if x < 0.0 || x > most {
        refuse("invalid value: \{unexpected(value)}, expected \{kind}")
      }
      x
    }
    _ => mismatch(value, kind)
  }
}

///|
fn count(value : Json) -> UInt32 raise Refused {
  whole(value, "u32", 4294967295.0).to_uint()
}

///|
fn id(value : Json) -> UInt64 raise Refused {
  whole(value, "u64", 18446744073709551615.0).to_uint64()
}

///|
fn index(value : Json) -> UInt64 raise Refused {
  whole(value, "usize", 18446744073709551615.0).to_uint64()
}

///|
fn byte(value : Json) -> Byte raise Refused {
  whole(value, "u8", 255.0).to_int().to_byte()
}

///|
fn[T] list(
  value : Json,
  read : (Json) -> T raise Refused,
) -> Array[T] raise Refused {
  guard value is Array(items) else { mismatch(value, "a sequence") }
  items.map(read)
}

///|
/// A list of exactly `n`.
fn[T] row(
  value : Json,
  n : Int32,
  read : (Json) -> T raise Refused,
) -> Array[T] raise Refused {
  guard value is Array(items) else {
    mismatch(value, "an array of length \{n}")
  }
  if items.length() != n {
    refuse("invalid length \{items.length()}, expected an array of length \{n}")
  }
  items.map(read)
}

///|
fn point(value : Json) -> Point raise Refused {
  let p = row(value, 3, number)
  { x: p[0], y: p[1], z: p[2], }
}

///|
fn pair(value : Json) -> (Double, Double) raise Refused {
  let p = row(value, 2, number)
  (p[0], p[1])
}

///|
/// Named values in the order of their names.
fn[T] table(
  value : Json,
  read : (Json) -> T raise Refused,
) -> Map[String, T] raise Refused {
  guard value is Object(items) else { mismatch(value, "a map") }
  let names = items.keys().to_array()
  names.sort()
  let sorted : Map[String, T] = Map([])
  for name in names {
    sorted[name] = read(items[name])
  }
  sorted
}

///|
fn of_number(x : Double) -> Json {
  Json::number(x, repr=@jsontext.number(x))
}

///|
fn of_count(n : UInt32) -> Json {
  Json::number(n.to_double(), repr=n.to_string())
}

///|
fn of_id(n : UInt64) -> Json {
  Json::number(n.to_double(), repr=n.to_string())
}

///|
fn of_point(p : Point) -> Json {
  Json::array([of_number(p.x), of_number(p.y), of_number(p.z)])
}

///|
fn of_pair(p : (Double, Double)) -> Json {
  Json::array([of_number(p.0), of_number(p.1)])
}

///|
/// Writes a value that may be missing: left out of the record then.
fn[T] put(
  into : Map[String, Json],
  name : String,
  value : T?,
  write : (T) -> Json,
) -> Unit {
  if value is Some(value) {
    into[name] = write(value)
  }
}

///|
fn or_null(value : String?) -> Json {
  match value {
    Some(text) => Json::string(text)
    None => Json::null()
  }
}

///|
fn finite(x : Double) -> Bool {
  x.is_finite()
}

///|
fn control(c : Char) -> Bool {
  c < ' ' || (c >= '\u{7f}' && c <= '\u{9f}')
}

///|
/// How long `text` is in the file.
fn bytes(text : String) -> Int32 {
  let mut n = 0
  for c in text {
    let code = c.to_int()
    n += if code < 0x80 {
      1
    } else if code < 0x800 {
      2
    } else if code < 0x10000 {
      3
    } else {
      4
    }
  }
  n
}

///|
fn blank(c : Char) -> Bool {
  c
  is (' '
  | '\t'..<='\r'
  | '\u{85}'
  | '\u{a0}'
  | '\u{1680}'
  | '\u{2000}'..<='\u{200a}'
  | '\u{2028}'
  | '\u{2029}'
  | '\u{202f}'
  | '\u{205f}'
  | '\u{3000}')
}

///|
/// `text` without the white space around it, by Unicode.
fn trimmed(text : String) -> String {
  let mut rest = text[:]
  while rest is [c, .. more] && blank(c) {
    rest = more
  }
  while rest is [.. more, c] && blank(c) {
    rest = more
  }
  rest.to_owned()
}

///|
/// Whether a line has no control characters, no white space but spaces, and nothing invisible
/// that would change how it reads.
fn is_plain_line(text : String) -> Bool {
  text
  .iter()
  .all(c => {
    !control(c) &&
    (!blank(c) || c == ' ') &&
    !(c
    is ('\u{ad}'
    | '\u{600}'..<='\u{605}'
    | '\u{61c}'
    | '\u{6dd}'
    | '\u{70f}'
    | '\u{890}'..<='\u{891}'
    | '\u{8e2}'
    | '\u{180e}'
    | '\u{200b}'..<='\u{200f}'
    | '\u{202a}'..<='\u{202e}'
    | '\u{2060}'..<='\u{206f}'
    | '\u{feff}'
    | '\u{fff9}'..<='\u{fffb}'
    | '\u{110bd}'
    | '\u{110cd}'
    | '\u{13430}'..<='\u{1343f}'
    | '\u{1bca0}'..<='\u{1bca3}'
    | '\u{1d173}'..<='\u{1d17a}'
    | '\u{e0000}'..<='\u{e007f}'))
  })
}
