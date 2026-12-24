// Reading the parts of a stored drawing: what isn't as the format says is refused.

///|
fn[T] damaged(why : String) -> T raise DrawingError {
  raise Invalid("damaged drawing: \{why}")
}

///|
/// The fields of a JSON object that has none but `known`.
fn fields_of(
  json : Json,
  what : String,
  known : ReadOnlyArray[String],
) -> Map[String, Json] raise DrawingError {
  guard json is Object(fields) else { damaged("\{what} is not an object") }
  for key in fields.keys() {
    if !known.contains(key) {
      damaged("unknown field `\{key}` in \{what}")
    }
  }
  fields
}

///|
fn needed(fields : Map[String, Json], key : String) -> Json raise DrawingError {
  match fields.get(key) {
    Some(json) => json
    None => damaged("missing field `\{key}`")
  }
}

///|
/// A field that may be left out or `null`.
fn given(fields : Map[String, Json], key : String) -> Json? {
  match fields.get(key) {
    None | Some(Null) => None
    json => json
  }
}

///|
fn as_text(json : Json, what : String) -> String raise DrawingError {
  guard json is String(text) else { damaged("\{what} is not a string") }
  text
}

///|
fn as_number(json : Json, what : String) -> Double raise DrawingError {
  guard json is Number(v, ..) && finite(v) else {
    damaged("\{what} is not a number")
  }
  v
}

///|
fn as_bool(json : Json, what : String) -> Bool raise DrawingError {
  match json {
    True => true
    False => false
    _ => damaged("\{what} is not true or false")
  }
}

///|
fn as_list(json : Json, what : String) -> Array[Json] raise DrawingError {
  guard json is Array(items) else { damaged("\{what} is not a list") }
  items
}

///|
fn as_numbers(
  json : Json,
  count : Int32,
  what : String,
) -> Array[Double] raise DrawingError {
  let items = as_list(json, what)
  if items.length() != count {
    damaged("\{what} has \{count} numbers")
  }
  items.map(item => as_number(item, what))
}

///|
fn as_id(json : Json) -> UInt64 raise DrawingError {
  match json {
    String(text) =>
      match decode_id(text) {
        Some(id) => id
        None =>
          damaged(
            "an id is 13 characters of lowercase Crockford base32, not all 0",
          )
      }
    _ => damaged("an id is not a string")
  }
}

///|
/// An enum's variant that holds something, `{"name": …}`.
fn variant_of(json : Json, what : String) -> (String, Json) raise DrawingError {
  match json {
    String(name) => (name, Json::null())
    Object(fields) if fields.length() == 1 => {
      for name, inner in fields {
        return (name, inner)
      }
      damaged("\{what} is empty")
    }
    _ => damaged("\{what} is not one kind")
  }
}

///|
/// `list` in the order of its ids, each once.
fn[T] by_id(list : Array[T], id : (T) -> UInt64) -> Array[T] {
  let order = Array::makei(list.length(), i => i)
  order.sort_by((a, b) => {
    match id(list[a]).compare(id(list[b])) {
      0 => a - b
      c => c
    }
  })
  order.map(i => list[i])
}
