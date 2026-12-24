// Features damaged at random: they are read or refused, and nothing else happens.

///|
priv struct Draws {
  mut state : UInt64
}

///|
fn Draws::below(self : Draws, n : Int32) -> Int32 {
  self.state = self.state ^ (self.state << 13)
  self.state = self.state ^ (self.state >> 7)
  self.state = self.state ^ (self.state << 17)
  ((self.state >> 11) % n.to_uint64()).to_int()
}

///|
fn Draws::pick(self : Draws, from : Array[String]) -> String {
  from[self.below(from.length())]
}

///|
/// Names and values that mean something somewhere in a feature.
let words : Array[String] = [
  "type", "plane", "base", "offset", "at_angle", "axis_origin", "partial_overlap",
  "variable", "snap", "between_faces", "length", "spline", "kind", "source", "library",
  "é", "", "0", "d1", "distance", "null",
]

///|
fn Draws::value(self : Draws, old : Json) -> Json {
  match self.below(12) {
    0 => Json::null()
    1 => Json::boolean(true)
    2 => Json::number(-1.5e300)
    3 => Json::number(0.0 / 0.0)
    4 => Json::string(self.pick(words))
    5 => Json::array([])
    6 => Json::empty_object()
    7 => Json::array([old, old])
    8 => Json::object({ "type": old })
    9 => Json::object(Map([(self.pick(words), old)]))
    10 => Json::array([old, old, old])
    _ => Json::number(1.0, repr="1e999999")
  }
}

///|
/// The value with one thing in it changed.
fn Draws::damage(self : Draws, json : Json) -> Json {
  match json {
    Object(fields) if fields.length() > 0 && self.below(6) != 0 => {
      let out : Map[String, Json] = Map([])
      let at = self.below(fields.length())
      let mut i = 0
      for key, value in fields {
        if i != at {
          out[key] = value
        } else {
          match self.below(8) {
            0 => ()
            1 => out[self.pick(words)] = value
            _ => out[key] = self.damage(value)
          }
        }
        i += 1
      }
      Json::object(out)
    }
    Array(items) if items.length() > 0 && self.below(6) != 0 => {
      let at = self.below(items.length())
      let out = items.copy()
      if self.below(8) == 0 {
        out.remove(at) |> ignore
      } else {
        out[at] = self.damage(items[at])
      }
      Json::array(out)
    }
    _ => self.value(json)
  }
}

///|
test "damaged features are read or refused" {
  let draws = { state: 0x9e3779b97f4a7c15UL, }
  let whole = all_fixtures().map(fixture => fixture.1)
  for line in saved.split("\n") {
    whole.push(read(line.to_owned()))
  }
  let mut read = 0
  let mut refused = 0
  for feature in whole {
    for _ in 0..<120 {
      let mut feature = feature
      for _ in 0..<(1 + draws.below(3)) {
        feature = draws.damage(feature)
      }
      try {
        check_damaged(feature)
        @inputs.named(feature) |> ignore
      } catch {
        @inputs.InputError(_) => refused += 1
        error => raise error
      } noraise {
        _ => read += 1
      }
    }
  }
  assert_true(read > 1000 && refused > 1000)
}

///|
/// Where a damaged feature is read, its paths still lead to what they say.
fn check_damaged(feature : Json) -> Unit raise {
  for input in @inputs.inputs(feature) {
    let there = follow(feature, input.path)
    assert_eq(there is Some(_), input.stored)
    if there is Some(value) {
      assert_true(value is (String(_) | Number(_, ..)))
    }
  }
}
