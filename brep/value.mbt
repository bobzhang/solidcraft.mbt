// The values a record is made of, as `serde_json` holds them: a number is an integer or a
// float, and which one is part of the value. MoonBit's `Json` keeps that only in the text of
// a number (`repr`), so the record and the binary file go through this type.

///|
/// A JSON value whose integers and floats differ. `UInt` is every integer from 0 up, `Int`
/// one below 0, as in `serde_json`'s `Number`.
#derive(Eq, @debug.Debug)
pub(all) enum Value {
  Null
  Bool(Bool)
  UInt(UInt64)
  Int(Int64)
  Float(Double)
  String(String)
  Array(Array[Value])
  Object(Map[String, Value])
}

///|
/// A value that is not what its place in a record asks for. It shows as its message.
#derive(Eq, @debug.Debug)
pub(all) suberror DecodeError {
  DecodeError(String)
}

///|
pub impl Show for DecodeError with fn output(self, logger) {
  let DecodeError(message) = self
  logger.write_string(message)
}

///|
pub extend DecodeError with Show::{to_string}

///|
/// An integer as `Value` holds it.
fn signed(n : Int64) -> Value {
  if n < 0 {
    Int(n)
  } else {
    UInt(n.reinterpret_as_uint64())
  }
}

///|
/// A float as `serde_json` makes a value of it: what is not finite is null.
fn real(x : Double) -> Value {
  if @values.is_finite(x) {
    Float(x)
  } else {
    Null
  }
}

///|
/// `Json` for a value, each number with its text as `serde_json` writes it.
pub fn Value::json(self : Value) -> Json {
  match self {
    Null => Json::null()
    Bool(b) => Json::boolean(b)
    UInt(n) => Json::number(n.to_double(), repr=n.to_string())
    Int(n) => Json::number(n.to_double(), repr=n.to_string())
    Float(x) =>
      if @values.is_finite(x) {
        Json::number(x, repr=@jsontext.number(x))
      } else {
        Json::null()
      }
    String(s) => Json::string(s)
    Array(items) => Json::array(items.map(x => x.json()))
    Object(fields) => Json::object(fields.map((_, x) => x.json()))
  }
}

///|
/// The value of `json`. A number with a text is an integer or a float as `serde_json` reads
/// that text; one without (`@json.parse` keeps texts only on request) is an integer when it
/// is whole.
pub fn Value::of_json(json : Json) -> Value {
  match json {
    Null => Null
    True => Bool(true)
    False => Bool(false)
    Number(x, repr=Some(text)) =>
      match integer(text) {
        Some(n) => n
        None => Float(x)
      }
    Number(x, repr=None) =>
      if x.abs() <= 9007199254740992.0 &&
        x == x.floor() &&
        !(x == 0.0 && x.reinterpret_as_int64() < 0L) {
        signed(x.to_int64())
      } else {
        Float(x)
      }
    String(s) => String(s)
    Array(items) => Array(items.map(Value::of_json))
    Object(fields) => Object(fields.map((_, x) => Value::of_json(x)))
  }
}

///|
/// The integer `text` is, if it is one of 64 bits. `-0` is a float.
fn integer(text : String) -> Value? {
  let negative = text is ['-', ..]
  let mut n = 0UL
  for i in (if negative { 1 } else { 0 })..<text.length() {
    guard text[i] is ('0'..<='9') else { return None }
    let d = (text[i].to_int() - 48).to_uint64()
    if n > (18446744073709551615UL - d) / 10UL {
      return None
    }
    n = n * 10UL + d
  }
  if !negative {
    if text.is_empty() {
      None
    } else {
      Some(UInt(n))
    }
  } else if n == 0UL || n > 9223372036854775808UL {
    None
  } else {
    Some(Int((0UL - n).reinterpret_as_int64()))
  }
}

///|
/// Rust's order of strings, by their UTF-8 bytes, which is that of their characters. (Core's
/// `String` puts the shorter first.)
fn key_order(a : String, b : String) -> Int32 {
  let x = a.iter()
  let y = b.iter()
  for ;; {
    match (x.next(), y.next()) {
      (None, None) => return 0
      (None, Some(_)) => return -1
      (Some(_), None) => return 1
      (Some(p), Some(q)) => if p != q { return p.to_int().compare(q.to_int()) }
    }
  }
}

///|
/// An object's entries in the order of `serde_json`'s map.
fn sorted_entries(fields : Map[String, Value]) -> Array[(String, Value)] {
  let entries = fields.to_array()
  entries.sort_by((a, b) => key_order(a.0, b.0))
  entries
}

// Reading a record from a value: what serde's derived readers accept, with their messages for
// a value of the wrong type, a missing field, and an unknown field or variant.

///|
/// serde's words for a value that is not what was expected.
fn Value::unexpected(self : Value) -> String {
  match self {
    Null => "null"
    Bool(b) => "boolean `\{b}`"
    UInt(n) => "integer `\{n}`"
    Int(n) => "integer `\{n}`"
    Float(x) => "floating point `\{@jsontext.number(x)}`"
    String(s) => "string \{Json::string(s).stringify()}"
    Array(_) => "sequence"
    Object(_) => "map"
  }
}

///|
fn[T] Value::mismatch(self : Value, expected : String) -> T raise DecodeError {
  raise DecodeError("invalid type: \{self.unexpected()}, expected \{expected}")
}

///|
fn Value::real(self : Value) -> Double raise DecodeError {
  match self {
    Float(x) => x
    UInt(n) => n.to_double()
    Int(n) => n.to_double()
    _ => self.mismatch("f64")
  }
}

///|
/// The nearest `Float`, as Rust's `as f32`.
fn Value::single(self : Value) -> Float raise DecodeError {
  match self {
    Float(_) | UInt(_) | Int(_) => Float::from_double(self.real())
    _ => self.mismatch("f32")
  }
}

///|
/// An integer from 0 to `most`, the greatest of the type `name`.
fn Value::unsigned(
  self : Value,
  most : UInt64,
  name : String,
) -> UInt64 raise DecodeError {
  match self {
    UInt(n) if n <= most => n
    UInt(_) | Int(_) =>
      raise DecodeError("invalid value: \{self.unexpected()}, expected \{name}")
    _ => self.mismatch(name)
  }
}

///|
fn Value::u32(self : Value) -> UInt32 raise DecodeError {
  self.unsigned(4294967295UL, "u32").to_uint()
}

///|
fn Value::u64(self : Value) -> UInt64 raise DecodeError {
  self.unsigned(18446744073709551615UL, "u64")
}

///|
/// An index: a `u32` in the file, held in an `Int`. One over the `Int` range comes out
/// negative, so it is out of range everywhere as it is in the original, and is written back
/// as it was.
fn Value::index(self : Value) -> Int32 raise DecodeError {
  self.u32().reinterpret_as_int()
}

///|
fn index(i : Int32) -> Value {
  UInt(i.reinterpret_as_uint().to_uint64())
}

///|
fn Value::flag(self : Value) -> Bool raise DecodeError {
  match self {
    Bool(b) => b
    _ => self.mismatch("a boolean")
  }
}

///|
fn Value::text(self : Value) -> String raise DecodeError {
  match self {
    String(s) => s
    _ => self.mismatch("a string")
  }
}

///|
fn[T] Value::list(
  self : Value,
  item : (Value) -> T raise DecodeError,
) -> Array[T] raise DecodeError {
  match self {
    Array(items) => items.map(item)
    _ => self.mismatch("a sequence")
  }
}

///|
/// A list of `n`.
fn Value::fixed(self : Value, n : Int32) -> Array[Value] raise DecodeError {
  match self {
    Array(items) =>
      if items.length() == n {
        items
      } else if items.length() < n {
        raise DecodeError(
          "invalid length \{items.length()}, expected an array of length \{n}",
        )
      } else {
        raise DecodeError(
          "invalid length \{items.length()}, expected fewer elements in array",
        )
      }
    _ => self.mismatch("an array of length \{n}")
  }
}

///|
fn[T] Value::pair(
  self : Value,
  item : (Value) -> T raise DecodeError,
) -> (T, T) raise DecodeError {
  let items = self.fixed(2)
  (item(items[0]), item(items[1]))
}

///|
fn Value::vec2(self : Value) -> @values.Vec2 raise DecodeError {
  let items = self.fixed(2)
  { x: items[0].real(), y: items[1].real(), }
}

///|
fn Value::vec3(self : Value) -> @values.Vec3 raise DecodeError {
  let items = self.fixed(3)
  { x: items[0].real(), y: items[1].real(), z: items[2].real(), }
}

///|
fn Value::hpoint(self : Value) -> @geom.HPoint raise DecodeError {
  let items = self.fixed(4)
  {
    x: items[0].real(),
    y: items[1].real(),
    z: items[2].real(),
    w: items[3].real(),
  }
}

///|
fn Value::reals(self : Value) -> Array[Double] raise DecodeError {
  self.list(x => x.real())
}

///|
/// serde's list of the names it knows.
fn one_of(names : ArrayView[String]) -> String {
  match names {
    [a] => "`\{a}`"
    [a, b] => "`\{a}` or `\{b}`"
    _ => "one of " + names.map(n => "`\{n}`").join(", ")
  }
}

///|
/// The fields of a record. `name` is what serde calls it.
priv struct Fields(Map[String, Value])

///|
/// The object `self` is. No fields but `known` when `strict` (`deny_unknown_fields`).
fn Value::fields(
  self : Value,
  name : String,
  known : ArrayView[String],
  strict~ : Bool = true,
) -> Fields raise DecodeError {
  guard self is Object(fields) else { self.mismatch(name) }
  if strict {
    for key in fields.keys() {
      if !known.contains(key) {
        raise DecodeError(
          if known.is_empty() {
            "unknown field `\{key}`, there are no fields"
          } else {
            "unknown field `\{key}`, expected \{one_of(known)}"
          },
        )
      }
    }
  }
  Fields(fields)
}

///|
fn Fields::must(self : Fields, key : String) -> Value raise DecodeError {
  match self.0.get(key) {
    Some(value) => value
    None => raise DecodeError("missing field `\{key}`")
  }
}

///|
/// An `Option` field: absent or null is none.
fn[T] Fields::maybe(
  self : Fields,
  key : String,
  read : (Value) -> T raise DecodeError,
) -> T? raise DecodeError {
  match self.0.get(key) {
    None | Some(Null) => None
    Some(value) => Some(read(value))
  }
}

///|
/// An enum tagged by its `kind`: the variant, whose fields are those of `variants` under it.
fn Value::tagged(
  self : Value,
  name : String,
  variants : Array[(String, Array[String])],
) -> (String, Fields) raise DecodeError {
  guard self is Object(fields) else {
    self.mismatch("internally tagged enum \{name}")
  }
  guard fields.get("kind") is Some(tag) else {
    raise DecodeError("missing field `kind`")
  }
  guard tag is String(kind) else { tag.mismatch("variant identifier") }
  for variant in variants {
    if variant.0 == kind {
      for key in fields.keys() {
        if key != "kind" && !variant.1.contains(key) {
          raise DecodeError(
            "unknown field `\{key}`, expected \{one_of(variant.1)}",
          )
        }
      }
      return (kind, Fields(fields))
    }
  }
  raise DecodeError(
    "unknown variant `\{kind}`, expected \{one_of(variants.map(v => v.0))}",
  )
}

///|
/// An enum as serde has it without a tag: a variant's name, or an object of its name and its
/// data.
fn Value::variant(
  self : Value,
  variants : ArrayView[String],
) -> (String, Value?) raise DecodeError {
  let (name, data) : (String, Value?) = match self {
    String(name) => (name, None)
    Object(fields) =>
      match fields.to_array() {
        [(name, data)] => (name, Some(data))
        _ =>
          raise DecodeError(
            "invalid value: map, expected map with a single key",
          )
      }
    _ => self.mismatch("string or map")
  }
  if !variants.contains(name) {
    raise DecodeError("unknown variant `\{name}`, expected \{one_of(variants)}")
  }
  (name, data)
}

///|
/// A variant's data.
fn data(value : Value?) -> Value raise DecodeError {
  match value {
    Some(value) => value
    None =>
      raise DecodeError("invalid type: unit variant, expected struct variant")
  }
}

///|
/// A variant without data. Its name.
fn unit(variant : (String, Value?)) -> String raise DecodeError {
  match variant {
    (name, None | Some(Null)) => name
    (_, Some(value)) => value.mismatch("unit")
  }
}

///|
fn[T] list(items : ArrayView[T], item : (T) -> Value) -> Value {
  Array(items.to_owned().map(item))
}

///|
fn[T] maybe(item : T?, write : (T) -> Value) -> Value {
  match item {
    Some(item) => write(item)
    None => Null
  }
}

///|
fn reals(items : ArrayView[Double]) -> Value {
  list(items, real)
}

///|
fn real_pair(p : (Double, Double)) -> Value {
  Array([real(p.0), real(p.1)])
}

///|
fn vec2(p : @values.Vec2) -> Value {
  Array([real(p.x), real(p.y)])
}

///|
fn vec3(p : @values.Vec3) -> Value {
  Array([real(p.x), real(p.y), real(p.z)])
}

///|
fn hpoint(p : @geom.HPoint) -> Value {
  Array([real(p.x), real(p.y), real(p.z), real(p.w)])
}
