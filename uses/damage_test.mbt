///|
/// A design with every kind of place.
let everything : String =
  #|{"user_parameter_groups": {"groups": [{"id": 5, "name": "servo", "namespace": true}, {"id": 6, "name": "arm", "parent": 5, "namespace": true}]},
  #| "configs": {"columns": [{"param": "w"}, {"param": "label"}], "rows": [{"id": 1, "name": "A", "cells": ["k * 2", "'A' + number(servo.arm.k)"]}],
  #|   "rules": [{"id": "a", "name": "R", "condition": {"type": "all", "conditions": [{"type": "not", "condition":
  #|     {"type": "parameter", "parameter": "k", "operator": "lt", "expression": "k + 1"}}]},
  #|     "effect": {"type": "allow_parameter_values", "parameter": "k", "expressions": ["k"]}}]},
  #| "features": [{"id": 1, "name": "T", "type": "thread", "designation": "k"}, {"id": 2, "name": "H", "type": "hole", "thread": "'M' + number(k)"},
  #|   {"id": 3, "name": "P", "type": "capture_position", "joints": [{"joint": 1, "exprs": ["k", null]}]}],
  #| "assembly": {"joints": [{"id": 1, "name": "J", "kind": "planar", "exprs": {"offset": "k", "values": ["k", null], "limits": [["k", null]]}, "base_exprs": ["k", "w"]}],
  #|   "links": [{"a": 1, "b": 1, "offset_expr": "k", "coupling": {"type": "cam", "follower": {"type": "roller", "radius": "k"}}}],
  #|   "traces": [{"sketch": 2, "motion": {"type": "joint", "joint": 1, "from": "k", "to": 3}}],
  #|   "studies": [{"name": "S", "keys": [{"joint": 1, "points": [[0, 1], [1e300, 2]], "exprs": ["k", "k", "k"], "curves": ["k * t"]}],
  #|     "params": [{"name": "label", "value": "'A' + number(k)"}, {"name": "w", "value": "k"}]}],
  #|   "mirrors": [{"occurrence": 4, "plane": {"type": "offset", "distance": "k", "base": {"type": "origin", "name": "XY"}}}]},
  #| "metadata": {"part_number_expression": "'P' + k"}, "components": [{"id": 1, "name": "C", "metadata": {"bom_quantity": "k"}}],
  #| "occurrences": [{"id": 4, "name": "O", "expressed_moves": [{"translate": ["k", null, "k"], "origin": [null, "k", null]}]}],
  #| "sheet": {"rules": [{"name": "S", "thickness": "k", "gap": "Thickness"}]}, "plastic": {"rules": [{"name": "P", "draft": "k"}]},
  #| "canvases": [{"id": 1, "name": "V", "plane": {"type": "at_angle", "angle": "k", "axis_origin": ["k", 0, 1], "base":
  #|   {"type": "tangent", "angle": "k"}}}]}

///|
priv struct Random {
  mut seed : UInt32
}

///|
fn Random::below(self : Random, n : Int32) -> Int32 {
  self.seed = self.seed * 1664525U + 1013904223U
  ((self.seed >> 8) % n.reinterpret_as_uint()).reinterpret_as_int()
}

///|
fn Random::junk(self : Random) -> Json raise {
  let deep = "{\"type\": \"not\", \"condition\": ".repeat(200) +
    "1" +
    "}".repeat(200)
  // Half a character, which a file cannot hold but a JSON value can.
  let half = String::from_array(['k', ' ', '+', ' ']) +
    "😀".unsafe_substring(start=0, end=1)
  match self.below(16) {
    0 => Json::null()
    1 => Json::boolean(true)
    2 => Json::number(-1.5)
    3 => Json::number(@double.not_a_number)
    4 => read("123456789012345678901234567890")
    5 => Json::string("")
    6 => Json::string(half)
    7 => Json::string("'\{half}' + k")
    8 => Json::string("(".repeat(5000))
    9 => Json::string("M8")
    10 => Json::string("k".repeat(70000))
    11 => Json::array([])
    12 => Json::array([Json::string("k"), Json::null(), Json::number(1)])
    13 => Json::object(Map([]))
    14 => read(deep)
    _ => Json::string("step")
  }
}

///|
/// The value with one part, somewhere in it, taken away or replaced.
fn Random::damage(self : Random, value : Json) -> Json raise {
  match value {
    Object(fields) if fields.length() > 0 && self.below(12) > 0 => {
      let chosen = self.below(fields.length())
      let drop = self.below(10) == 0
      let out : Map[String, Json] = Map([])
      let mut i = 0
      for key, item in fields {
        if i != chosen {
          out[key] = item
        } else if !drop {
          out[key] = self.damage(item)
        }
        i += 1
      }
      Json::object(out)
    }
    Array(items) if items.length() > 0 && self.below(12) > 0 => {
      let out = items.copy()
      let chosen = self.below(items.length())
      out[chosen] = self.damage(items[chosen])
      Json::array(out)
    }
    _ => self.junk()
  }
}

///|
/// Whatever a design holds, each place found leads to its text, and nothing crashes.
test "random damage" {
  let random = { seed: 7, }
  let whole = read(everything)
  let texts = @set.Set(["label"])
  assert_eq(@uses.places(whole, texts).length(), 39)
  let mut refused = 0
  for _ in 0..<6000 {
    let mut design = whole
    for _ in 0..<(1 + random.below(3)) {
      design = random.damage(design)
    }
    let found = @uses.places(design, texts) catch {
      _ => {
        refused += 1
        []
      }
    }
    for place in found {
      guard at(design, place.path) is String(there) && there == place.text else {
        fail("no such text at \{@debug.to_string(place.path)}")
      }
    }
    ignore(@uses.users(found, place => place.reads_parameter("k")))
    for new in ["Thickness", "step", "M8", "x"] {
      ignore(@uses.rename_problem(design, "k", new))
    }
  }
  assert_true(refused > 500 && refused < 5500)
}
