///|
fn read(text : String) -> Json raise {
  @json.parse(text, reject_duplicate_keys=true, preserve_number_repr=true)
}

///|
/// The value a path leads to.
fn at(document : Json, path : Array[@uses.Step]) -> Json raise {
  let mut value = document
  for step in path {
    value = match (step, value) {
      (Key(key), Object(fields)) => fields[key]
      (At(index), Array(items)) => items[index]
      _ => fail("the path \{@debug.to_string(path)} leads nowhere")
    }
  }
  value
}

///|
/// The places of a design, a line each: the path, the text, how it reads and who. Each path
/// has to lead to its text.
fn listed(text : String, texts~ : Array[String] = []) -> String raise {
  let document = read(text)
  let out = StringBuilder()
  for place in @uses.places(document, @set.Set(texts)) {
    guard at(document, place.path) is String(there) && there == place.text else {
      fail("no such text at \{@debug.to_string(place.path)}")
    }
    let path = place.path
      .map(step => {
        match step {
          Key(key) => key
          At(index) => index.to_string()
        }
      })
      .join("/")
    let reads = @debug.to_string(place.reads)
    out.write_string("\{path} | \{place.text} | \{reads} | \{place.user}\n")
  }
  out.to_string()
}

///|
/// The users of a parameter, where the caller reads the words with what `words` says.
fn users_of(
  text : String,
  name : String,
  words~ : (String) -> Bool = _ => false,
) -> Array[String] raise {
  let places = @uses.places(read(text), @set.Set([]))
  @uses.users(places, place => {
    place.reads_parameter(name) || (place.reads is Text && words(place.text))
  })
}

///|
fn refusal(text : String) -> String {
  try @uses.places(read(text), @set.Set([])) catch {
    e => e.to_string()
  } noraise {
    _ => ""
  }
}

///|
test "a design without any" {
  assert_eq(listed("{}"), "")
  assert_eq(
    listed(
      (
        #|{"format": "solidcraft/98", "name": "k", "params": [{"name": "k", "expr": "2 * k2", "unit": ""}],
        #| "text_params": [{"name": "t", "text": "'A' + number(k)", "built": true}], "favorites": ["k"],
        #| "param_comments": {"k": "k"}, "assembly": {}, "configs": {"columns": [], "rows": []},
        #| "features": [{"id": 1, "name": "Box", "type": "box", "size": ["k", "k", "k"], "param_names": ["k"]},
        #|   {"id": 2, "name": "S", "type": "sketch", "plane": {"type": "offset", "distance": "k"}, "sketch": {}}]}
      ),
    ),
    "",
  )
}

///|
test "configuration rules" {
  inspect(
    listed(
      (
        #|{"configs": {"columns": [], "rows": [], "rules": [
        #|  {"id": "a", "name": "Fit", "condition": {"type": "all", "conditions": [
        #|     {"type": "not", "condition": {"type": "parameter", "parameter": "a", "operator": "lt", "expression": "b + 1"}},
        #|     {"type": "suppression", "feature": 3, "value": true},
        #|     {"type": "any", "conditions": [{"type": "always"},
        #|        {"type": "parameter", "parameter": "c", "operator": "eq", "expression": "2"}]}]},
        #|   "effect": {"type": "parameter_range", "parameter": "d", "minimum": "a", "maximum": "a * 2"}},
        #|  {"id": "b", "name": "Drive", "condition": {"type": "always"},
        #|   "effect": {"type": "drive_parameter", "parameter": "d", "expression": "a / 2"}},
        #|  {"id": "c", "name": "Sizes", "condition": {"type": "always"},
        #|   "effect": {"type": "allow_parameter_values", "parameter": "d", "expressions": ["1", "a"]}},
        #|  {"id": "d", "name": "Off", "condition": {"type": "always"},
        #|   "effect": {"type": "drive_suppression", "feature": 3, "value": true}}]}}
      ),
    ),
    content=(
      #|configs/rules/0/condition/conditions/0/condition/parameter | a | Name | configuration column rule `Fit`
      #|configs/rules/0/condition/conditions/0/condition/expression | b + 1 | Numeric | configuration column rule `Fit`
      #|configs/rules/0/condition/conditions/2/conditions/1/parameter | c | Name | configuration column rule `Fit`
      #|configs/rules/0/condition/conditions/2/conditions/1/expression | 2 | Numeric | configuration column rule `Fit`
      #|configs/rules/0/effect/parameter | d | Name | configuration column rule `Fit`
      #|configs/rules/0/effect/minimum | a | Numeric | configuration column rule `Fit`
      #|configs/rules/0/effect/maximum | a * 2 | Numeric | configuration column rule `Fit`
      #|configs/rules/1/effect/parameter | d | Name | configuration column rule `Drive`
      #|configs/rules/1/effect/expression | a / 2 | Numeric | configuration column rule `Drive`
      #|configs/rules/2/effect/parameter | d | Name | configuration column rule `Sizes`
      #|configs/rules/2/effect/expressions/0 | 1 | Numeric | configuration column rule `Sizes`
      #|configs/rules/2/effect/expressions/1 | a | Numeric | configuration column rule `Sizes`
      #|
    ),
  )
}

///|
/// A design with a rule for each effect that names `a`: the rule is listed once.
test "a rule is one user" {
  let design =
    #|{"configs": {"columns": [], "rows": [], "rules": [
    #|  {"id": "a", "name": "Fit", "condition": {"type": "parameter", "parameter": "a", "operator": "lt", "expression": "a + 1"},
    #|   "effect": {"type": "parameter_range", "parameter": "d", "minimum": "a", "maximum": "a * 2"}},
    #|  {"id": "b", "name": "Fit", "condition": {"type": "always"},
    #|   "effect": {"type": "drive_parameter", "parameter": "d", "expression": "a / 2"}}]}}
  assert_eq(users_of(design, "a"), [
    "configuration column rule `Fit`", "configuration column rule `Fit`",
  ])
  assert_eq(users_of(design, "d").length(), 2)
  assert_eq(users_of(design, "e"), [])
}

///|
let configurations : String =
  #|{"user_parameter_groups": {"groups": [{"id": 5, "name": "servo", "namespace": true},
  #|    {"id": 6, "name": "arm", "parent": 5, "namespace": true}, {"id": 7, "name": "plain"}]},
  #| "configs": {"columns": [{"param": "w"}, {"suppress": 4}, {"param": "label"}, {"material": "Body1"}],
  #|   "rows": [
  #|    {"id": 1, "name": "Small", "cells": ["k * 2", "true", "'A' + number(k)", "Steel"]},
  #|    {"id": 2, "name": "Typed", "cells": ["3", "k", "k", "k"]},
  #|    {"id": 3, "name": "Deep", "cells": ["w", "", "servo.arm.n + 'x'", ""]},
  #|    {"id": 4, "name": "Lost", "cells": ["servo.k", "", "servo.gone.n + 'x'", ""]},
  #|    {"id": 5, "name": "Short", "cells": ["k"]}]}}

///|
test "configuration columns and cells" {
  inspect(
    listed(configurations, texts=["label"]),
    content=(
      #|configs/columns/0/param | w | Name | configuration column param:w
      #|configs/rows/0/cells/0 | k * 2 | NumericOverride | configuration `Small` (param:w)
      #|configs/rows/1/cells/0 | 3 | NumericOverride | configuration `Typed` (param:w)
      #|configs/rows/2/cells/0 | w | NumericOverride | configuration `Deep` (param:w)
      #|configs/rows/3/cells/0 | servo.k | NumericOverride | configuration `Lost` (param:w)
      #|configs/rows/4/cells/0 | k | NumericOverride | configuration `Short` (param:w)
      #|configs/columns/2/param | label | Name | configuration column param:label
      #|configs/rows/0/cells/2 | 'A' + number(k) | Text | configuration `Small` (param:label)
      #|configs/rows/2/cells/2 | servo.arm.n + 'x' | Text | configuration `Deep` (param:label)
      #|configs/rows/3/cells/2 | servo.gone.n + 'x' | UnlistedText | configuration `Lost` (param:label)
      #|
    ),
  )
  assert_eq(users_of(configurations, "w"), [
    "configuration column param:w", "configuration `Deep` (param:w)",
  ])
}

///|
test "thread sizes" {
  inspect(
    listed(
      (
        #|{"features": [
        #|  {"id": 1, "name": "T1", "type": "thread", "designation": "size_name"},
        #|  {"id": 2, "name": "H2", "type": "hole", "thread": "'M' + number(size)", "diameter": "k"},
        #|  {"id": 3, "name": "T3", "type": "thread", "designation": "M8"},
        #|  {"id": 4, "name": "T4", "type": "thread", "designation": "M8x1.25"},
        #|  {"id": 5, "name": "T5", "type": "thread", "designation": "'M8'"},
        #|  {"id": 6, "name": "T6", "type": "thread", "designation": null},
        #|  {"id": 7, "name": "T7", "type": "hole"},
        #|  {"id": 8, "name": "T8", "type": "coil", "thread": "k", "designation": "k"}]}
      ),
    ),
    content=(
      #|features/0/designation | size_name | Text | T1 (Thread size)
      #|features/1/thread | 'M' + number(size) | Text | H2 (Thread size)
      #|
    ),
  )
}

///|
test "captured positions of joints" {
  inspect(
    listed(
      (
        #|{"assembly": {"joints": [{"id": 9, "name": "Hinge", "kind": "cylindrical", "a": {}, "b": {}}]},
        #| "features": [{"id": 1, "name": "Pos1", "type": "capture_position", "joints": [
        #|   {"joint": 9, "values": [0, 1, 2], "exprs": ["a", null, "b"]},
        #|   {"joint": 9, "values": [0, 1], "exprs": [null, "c"]},
        #|   {"joint": 18446744073709551615, "values": [0], "exprs": ["d"]},
        #|   {"joint": 9, "values": [0, 1]}]}]}
      ),
    ),
    content=(
      #|features/0/joints/0/exprs/0 | a | Numeric | Pos1 (Hinge (angle))
      #|features/0/joints/0/exprs/2 | b | Numeric | Pos1 (Hinge (value))
      #|features/0/joints/1/exprs/1 | c | Numeric | Pos1 (Hinge (distance))
      #|features/0/joints/2/exprs/0 | d | Numeric | Pos1 (18446744073709551615 (value))
      #|
    ),
  )
}

///|
test "joints" {
  inspect(
    listed(
      (
        #|{"assembly": {"joints": [
        #|  {"id": 1, "name": "J1", "kind": "planar", "a": {}, "b": {},
        #|   "exprs": {"offset_x": "a", "offset_y": "b", "offset": "c", "angle": "d", "values": ["e", null, "f", "g"],
        #|     "limits": [["h", null], [null, null], [null, "i"], ["j", "k"]]},
        #|   "base_exprs": ["e", "l", null, "m", "n"]},
        #|  {"id": 2, "name": "J2", "kind": "rigid", "exprs": {"offset": null}},
        #|  {"id": 3, "name": "J3", "kind": "ball", "base_exprs": ["a"]}]}}
      ),
    ),
    content=(
      #|assembly/joints/0/exprs/offset_x | a | Numeric | joint J1 (offset_x)
      #|assembly/joints/0/exprs/offset_y | b | Numeric | joint J1 (offset_y)
      #|assembly/joints/0/exprs/offset | c | Numeric | joint J1 (offset)
      #|assembly/joints/0/exprs/angle | d | Numeric | joint J1 (angle)
      #|assembly/joints/0/exprs/values/0 | e | Numeric | joint J1 (x)
      #|assembly/joints/0/exprs/values/2 | f | Numeric | joint J1 (angle)
      #|assembly/joints/0/exprs/values/3 | g | Numeric | joint J1 (value)
      #|assembly/joints/0/exprs/limits/0/0 | h | Numeric | joint J1 (x minimum)
      #|assembly/joints/0/exprs/limits/2/1 | i | Numeric | joint J1 (angle maximum)
      #|assembly/joints/0/exprs/limits/3/0 | j | Numeric | joint J1 (value minimum)
      #|assembly/joints/0/exprs/limits/3/1 | k | Numeric | joint J1 (value maximum)
      #|assembly/joints/0/base_exprs/0 | e | UnlistedNumeric | joint J1 (x (before capture))
      #|assembly/joints/0/base_exprs/1 | l | Numeric | joint J1 (y (before capture))
      #|assembly/joints/0/base_exprs/3 | m | Numeric | joint J1 (value (before capture))
      #|assembly/joints/0/base_exprs/4 | n | Numeric | joint J1 (value (before capture))
      #|assembly/joints/2/base_exprs/0 | a | Numeric | joint J3 (yaw (before capture))
      #|
    ),
  )
}

///|
test "each kind of joint says what its values are" {
  let kinds = [
    ("rigid", "value value value value value value"),
    ("revolute", "angle value value value value value"),
    ("slider", "distance value value value value value"),
    ("cylindrical", "angle distance value value value value"),
    ("pin_slot", "angle slide value value value value"),
    ("planar", "x y angle value value value"),
    ("ball", "yaw pitch roll value value value"),
    ("parallel", "x y z angle value value"),
    ("perpendicular", "x y z turn spin value"),
    ("angle", "x y z turn spin value"),
    ("point_on_plane", "x y yaw pitch roll value"),
    ("point_on_line", "slide yaw pitch roll value value"),
    ("line_on_plane", "x y turn spin value value"),
  ]
  for row in kinds {
    let (kind, values) = row
    let design = "{\"assembly\": {\"joints\": [{\"id\": 1, \"name\": \"J\", \"kind\": \"\{kind}\", \"exprs\": {\"values\": [\"k\", \"k\", \"k\", \"k\", \"k\", \"k\"]}}]}}"
    assert_eq(
      users_of(design, "k"),
      values.split(" ").map(value => "joint J (\{value})").collect(),
    )
  }
  assert_eq(
    refusal(
      (
        #|{"assembly": {"joints": [{"id": 1, "name": "J", "kind": "loose"}]}}
      ),
    ),
    "damaged design: `assembly.joints[0].kind` is not a kind of joint",
  )
}

///|
test "motion links" {
  inspect(
    listed(
      (
        #|{"assembly": {"joints": [{"id": 1, "name": "Crank", "kind": "revolute"}], "links": [
        #|  {"a": 2, "b": 1, "ratio": 1, "offset_expr": "a", "coupling": {"type": "gear", "ra": "b", "rb": "c"}},
        #|  {"a": 2, "b": 1, "ratio": 1, "offset_expr": null, "coupling": {"type": "gear", "ra": 5, "rb": {"occurrence": 1, "snap": {}}}},
        #|  {"a": 1, "b": 7, "ratio": 1, "coupling": {"type": "rack_pinion", "radius": "d"}},
        #|  {"a": 1, "b": 1, "ratio": 1, "coupling": {"type": "screw", "pitch": "e"}},
        #|  {"a": 1, "b": 1, "ratio": 1, "coupling": {"type": "cam", "profile": {}, "follower": {"type": "roller", "radius": "f"}}},
        #|  {"a": 1, "b": 1, "ratio": 1, "coupling": {"type": "cam", "profile": {}, "follower": {"type": "flat"}}},
        #|  {"a": 1, "b": 1, "ratio": 1, "coupling": {"type": "cam", "profile": {}}},
        #|  {"a": 1, "b": 1, "ratio": 1, "coupling": null}]}}
      ),
    ),
    content=(
      #|assembly/links/0/offset_expr | a | Numeric | joint Crank (link offset)
      #|assembly/links/0/coupling/ra | b | Numeric | joint Crank (coupling)
      #|assembly/links/0/coupling/rb | c | Numeric | joint Crank (coupling)
      #|assembly/links/2/coupling/radius | d | Numeric | joint 7 (coupling)
      #|assembly/links/3/coupling/pitch | e | Numeric | joint Crank (coupling)
      #|assembly/links/4/coupling/follower/radius | f | Numeric | joint Crank (coupling)
      #|
    ),
  )
}

///|
test "motion traces" {
  inspect(
    listed(
      (
        #|{"assembly": {"joints": [{"id": 1, "name": "Crank", "kind": "revolute"}], "traces": [
        #|  {"sketch": 12, "wire": "w1", "motion": {"type": "joint", "joint": 1, "index": 0, "from": "a", "to": "b * 2"}},
        #|  {"sketch": 13, "wire": "w1", "motion": {"type": "joint", "joint": 3, "index": 0, "from": 0, "to": "c"}},
        #|  {"sketch": 14, "wire": "w1", "motion": {"type": "study", "study": 4}}]}}
      ),
    ),
    content=(
      #|assembly/traces/0/motion/from | a | Numeric | joint Crank (trace 12 from)
      #|assembly/traces/0/motion/to | b * 2 | Numeric | joint Crank (trace 12 to)
      #|assembly/traces/1/motion/to | c | Numeric | joint 3 (trace 13 to)
      #|
    ),
  )
}

///|
test "motion studies" {
  inspect(
    listed(
      (
        #|{"assembly": {"joints": [{"id": 1, "name": "Crank", "kind": "revolute"}], "studies": [
        #|  {"id": 5, "name": "Run", "steps": 10, "keys": [
        #|     {"joint": 1, "points": [[0, 0], [2.5, 1], [10, 2]], "exprs": ["a", "b", null, "c"], "curves": [null, "a * t + step"]},
        #|     {"joint": 8, "points": [[1e21, 0], [1e-7, 0]], "exprs": ["a", "a"], "curves": ["a"]}],
        #|   "configs": [{"step": 0, "config": "k"}],
        #|   "params": [{"step": 0, "name": "w", "value": "a * 2"}, {"step": 1, "name": "label", "value": "'A' + number(a)"},
        #|     {"step": 2, "name": "label", "value": "a"}]}]}}
      ),
      texts=["label"],
    ),
    content=(
      #|assembly/studies/0/keys/0/exprs/0 | a | Numeric | joint Crank (motion study Run step 0)
      #|assembly/studies/0/keys/0/exprs/1 | b | Numeric | joint Crank (motion study Run step 2.5)
      #|assembly/studies/0/keys/0/exprs/3 | c | UnlistedNumeric | joint Crank (motion study Run)
      #|assembly/studies/0/keys/1/exprs/0 | a | Numeric | joint 8 (motion study Run step 1000000000000000000000)
      #|assembly/studies/0/keys/1/exprs/1 | a | Numeric | joint 8 (motion study Run step 0.0000001)
      #|assembly/studies/0/keys/0/curves/1 | a * t + step | Curve | joint Crank (motion study Run curve)
      #|assembly/studies/0/keys/1/curves/0 | a | Curve | joint 8 (motion study Run curve)
      #|assembly/studies/0/params/0/name | w | Name | configuration column motion study `Run` param `w`
      #|assembly/studies/0/params/0/value | a * 2 | NumericOverride | configuration column motion study `Run` param `w`
      #|assembly/studies/0/params/1/name | label | Name | configuration column motion study `Run` param `label`
      #|assembly/studies/0/params/1/value | 'A' + number(a) | TextOverride | configuration column motion study `Run` param `label`
      #|assembly/studies/0/params/2/name | label | Name | configuration column motion study `Run` param `label`
      #|assembly/studies/0/params/2/value | a | TypedOverride | configuration column motion study `Run` param `label`
      #|
    ),
  )
}

///|
test "quantities and part numbers" {
  inspect(
    listed(
      (
        #|{"metadata": {"part_number_expression": "'KIT-' + number(k * 2, 0)", "bom_quantity": "k"},
        #| "components": [
        #|  {"id": 1, "name": "Cable", "metadata": {"bom_quantity": "2 * span", "part_number": "k"}},
        #|  {"id": 2, "name": "Strip", "metadata": {"part_number_expression": "code + '-' + number(k, 0)", "bom_quantity": ""}},
        #|  {"id": 3, "name": "Odd", "metadata": {"part_number_expression": 3, "bom_quantity": null}},
        #|  {"id": 4, "name": "Bare"}]}
      ),
    ),
    content=(
      #|components/0/metadata/bom_quantity | 2 * span | Numeric | component Cable (quantity)
      #|metadata/part_number_expression | 'KIT-' + number(k * 2, 0) | Text | the design's part number
      #|components/1/metadata/part_number_expression | code + '-' + number(k, 0) | Text | component Strip (part number)
      #|
    ),
  )
}

///|
let moved : String =
  #|{"occurrences": [
  #|  {"id": 1, "component": 1, "name": "Arm:1", "expressed_moves": [
  #|    {"translate": ["a", null, "a + b"], "at": [0, 0, 0], "origin": [null, "a", null]},
  #|    {"translate": ["a", "a", null], "at": [0, 0, 0]}]},
  #|  {"id": 2, "component": 1, "name": "Arm:2"},
  #|  {"id": 3, "component": 1, "name": "Arm:3", "expressed_moves": [{"translate": ["a", null, null], "at": [0, 0, 0]}]}]}

///|
test "occurrences moved by expressions" {
  inspect(
    listed(moved),
    content=(
      #|occurrences/0/expressed_moves/0/translate/0 | a | Numeric | occurrence Arm:1 (translate x)
      #|occurrences/0/expressed_moves/0/translate/2 | a + b | Numeric | occurrence Arm:1 (translate z)
      #|occurrences/0/expressed_moves/0/origin/1 | a | Numeric | occurrence Arm:1 (origin y)
      #|occurrences/0/expressed_moves/1/translate/0 | a | Numeric | occurrence Arm:1 (translate x)
      #|occurrences/0/expressed_moves/1/translate/1 | a | Numeric | occurrence Arm:1 (translate y)
      #|occurrences/2/expressed_moves/0/translate/0 | a | Numeric | occurrence Arm:3 (translate x)
      #|
    ),
  )
  // Of one occurrence each once, in alphabetical order.
  assert_eq(users_of(moved, "a"), [
    "occurrence Arm:1 (origin y)", "occurrence Arm:1 (translate x)", "occurrence Arm:1 (translate y)",
    "occurrence Arm:1 (translate z)", "occurrence Arm:3 (translate x)",
  ])
  assert_eq(users_of(moved, "b"), ["occurrence Arm:1 (translate z)"])
}

///|
let rules : String =
  #|{"sheet": {"active": "S", "rules": [{"name": "S", "thickness": "Thickness", "k_factor": "0.44", "bend_radius": "Thickness",
  #|    "relief_width": "a", "relief_depth": "Thickness * a", "corner_relief": "1", "corner_relief_shape": "a", "hem_gap": "a",
  #|    "gap": "a", "unfold_value": "a", "material": "a", "units": "mm"},
  #|   {"name": "Old", "thickness": "a", "k_factor": "0.44", "bend_radius": "2"}]},
  #| "plastic": {"assigned": {"a": "P"}, "rules": [{"name": "P", "material": "a", "thickness": "2", "nominal_radius": "0.5 * Thickness",
  #|    "clearance": "a", "knife_edge": "1", "reveal_height": "a", "thickness_variation": "1", "draft": "a", "max_thickness": "a",
  #|    "min_thickness": "a", "min_draft": "a"}]}}

///|
test "sheet metal and plastic rules" {
  inspect(
    listed(rules),
    content=(
      #|sheet/rules/0/thickness | Thickness | RuleField("thickness") | sheet metal rule S (thickness)
      #|sheet/rules/0/k_factor | 0.44 | RuleField("k_factor") | sheet metal rule S (k_factor)
      #|sheet/rules/0/bend_radius | Thickness | RuleField("bend_radius") | sheet metal rule S (bend_radius)
      #|sheet/rules/0/relief_width | a | RuleField("relief_width") | sheet metal rule S (relief_width)
      #|sheet/rules/0/relief_depth | Thickness * a | RuleField("relief_depth") | sheet metal rule S (relief_depth)
      #|sheet/rules/0/corner_relief | 1 | RuleField("corner_relief") | sheet metal rule S (corner_relief)
      #|sheet/rules/0/hem_gap | a | RuleField("hem_gap") | sheet metal rule S (hem_gap)
      #|sheet/rules/0/gap | a | RuleField("gap") | sheet metal rule S (gap)
      #|sheet/rules/0/unfold_value | a | RuleField("unfold_value") | sheet metal rule S (unfold_value)
      #|sheet/rules/1/thickness | a | RuleField("thickness") | sheet metal rule Old (thickness)
      #|sheet/rules/1/k_factor | 0.44 | RuleField("k_factor") | sheet metal rule Old (k_factor)
      #|sheet/rules/1/bend_radius | 2 | RuleField("bend_radius") | sheet metal rule Old (bend_radius)
      #|plastic/rules/0/thickness | 2 | RuleField("thickness") | plastic rule P (thickness)
      #|plastic/rules/0/nominal_radius | 0.5 * Thickness | RuleField("nominal_radius") | plastic rule P (nominal_radius)
      #|plastic/rules/0/clearance | a | RuleField("clearance") | plastic rule P (clearance)
      #|plastic/rules/0/knife_edge | 1 | RuleField("knife_edge") | plastic rule P (knife_edge)
      #|plastic/rules/0/reveal_height | a | RuleField("reveal_height") | plastic rule P (reveal_height)
      #|plastic/rules/0/thickness_variation | 1 | RuleField("thickness_variation") | plastic rule P (thickness_variation)
      #|plastic/rules/0/draft | a | RuleField("draft") | plastic rule P (draft)
      #|plastic/rules/0/max_thickness | a | RuleField("max_thickness") | plastic rule P (max_thickness)
      #|plastic/rules/0/min_thickness | a | RuleField("min_thickness") | plastic rule P (min_thickness)
      #|plastic/rules/0/min_draft | a | RuleField("min_draft") | plastic rule P (min_draft)
      #|
    ),
  )
  // `Thickness` is the rule's own, but where the thickness itself is given.
  assert_eq(users_of(rules, "Thickness"), ["sheet metal rule S (thickness)"])
}

///|
test "planes of canvases" {
  inspect(
    listed(
      (
        #|{"canvases": [
        #|  {"id": "c1", "name": "Front", "plane": {"type": "offset", "distance": "a", "base": {"type": "flipped", "base":
        #|     {"type": "at_angle", "angle": "b", "axis_origin": ["c", 0, "d"], "axis_dir": [0, 0, 1], "base":
        #|       {"type": "through_point", "point": {}, "base": {"type": "placed", "origin": [1, "e", "f"], "x_dir": [1, 0, 0], "y_dir": [0, 1, 0]}}}}}},
        #|  {"id": "c2", "name": "Path", "plane": {"type": "along_path", "path": {}, "t": "a"}},
        #|  {"id": "c3", "name": "Round", "plane": {"type": "tangent", "face": {}, "at": [0, 0, 0], "angle": "a"}},
        #|  {"id": "c4", "name": "Round2", "plane": {"type": "tangent", "face": {}, "at": [0, 0, 0]}},
        #|  {"id": "c5", "name": "Flat", "plane": {"type": "origin", "name": "a"}}]}
      ),
    ),
    content=(
      #|canvases/0/plane/distance | a | Numeric | canvas Front (Offset)
      #|canvases/0/plane/base/base/angle | b | Numeric | canvas Front (Angle)
      #|canvases/0/plane/base/base/axis_origin/0 | c | Numeric | canvas Front (Axis X)
      #|canvases/0/plane/base/base/axis_origin/2 | d | Numeric | canvas Front (Axis Z)
      #|canvases/0/plane/base/base/base/base/origin/1 | e | Numeric | canvas Front (Y)
      #|canvases/0/plane/base/base/base/base/origin/2 | f | Numeric | canvas Front (Z)
      #|canvases/1/plane/t | a | Numeric | canvas Path (Distance (0 to 1))
      #|canvases/2/plane/angle | a | Numeric | canvas Round (Angle)
      #|
    ),
  )
}

///|
test "mirror planes" {
  inspect(
    listed(
      (
        #|{"occurrences": [{"id": 4, "name": "Wing:1"}], "assembly": {"mirrors": [
        #|  {"occurrence": 4, "source": 3, "plane": {"type": "offset", "distance": "a", "base": {"type": "origin", "name": "XY"}}},
        #|  {"occurrence": 9, "source": 3, "plane": {"type": "offset", "distance": "a", "base": {"type": "origin", "name": "XY"}}}]}}
      ),
    ),
    content=(
      #|assembly/mirrors/0/plane/distance | a | Numeric | mirror plane of Wing:1 (Offset)
      #|assembly/mirrors/1/plane/distance | a | Numeric | mirror plane of 9 (Offset)
      #|
    ),
  )
}

///|
/// Planes are looked into 64 deep.
test "planes made from many planes" {
  let deep = count => {
    let open = "{\"type\": \"offset\", \"distance\": \"a\", \"base\": ".repeat(
      count,
    )
    "{\"canvases\": [{\"id\": 1, \"name\": \"C\", \"plane\": \{open}{\"type\": \"origin\", \"name\": \"XY\"}\{"}".repeat(count)}}]}"
  }
  assert_eq(users_of(deep(64), "a").length(), 64)
  assert_eq(users_of(deep(70), "a").length(), 64)
}

///|
test "who uses it is asked by how a place reads" {
  let place = (text, reads) => {
    ({ path: [], text, reads, user: "", } : @uses.Place)
  }
  assert_true(place("2 * k", Numeric).reads_parameter("k"))
  assert_false(place("2 * k2", Numeric).reads_parameter("k"))
  assert_true(place("k", NumericOverride).reads_parameter("k"))
  assert_true(place("k * t", Curve).reads_parameter("k"))
  assert_false(place("k * t", Curve).reads_parameter("t"))
  assert_false(place("step", Curve).reads_parameter("step"))
  assert_true(place("t", Numeric).reads_parameter("t"))
  assert_true(place("k", Name).reads_parameter("k"))
  assert_false(place("k + 1", Name).reads_parameter("k"))
  assert_true(
    place("Thickness", RuleField("thickness")).reads_parameter("Thickness"),
  )
  assert_false(
    place("Thickness", RuleField("gap")).reads_parameter("Thickness"),
  )
  assert_true(place("k", RuleField("gap")).reads_parameter("k"))
  assert_true(place("k", TypedOverride).reads_parameter("k"))
  // The caller reads words, and the original does not look for users in the last two.
  assert_false(place("k", Text).reads_parameter("k"))
  assert_false(place("k", UnlistedText).reads_parameter("k"))
  assert_false(place("k", UnlistedNumeric).reads_parameter("k"))
}

///|
test "damaged designs are refused" {
  let cases = [
    ("[]", "it is not an object"),
    ("{\"features\": {}}", "`features` is not a list"),
    ("{\"features\": [3]}", "`features[0]` is not an object"),
    ("{\"features\": [{}]}", "`features[0]` is not whole: it has no `type`"),
    (
      "{\"features\": [{\"type\": \"thread\", \"designation\": \"k\"}]}", "`features[0]` is not whole: it has no `name`",
    ),
    ("{\"assembly\": null}", "`assembly` is not an object"),
    (
      "{\"assembly\": {\"joints\": [{\"id\": 1.5, \"name\": \"J\", \"kind\": \"ball\"}]}}",
      "`assembly.joints[0].id` is not an id",
    ),
    (
      "{\"assembly\": {\"joints\": [{\"id\": 18446744073709551616, \"name\": \"J\", \"kind\": \"ball\"}]}}",
      "`assembly.joints[0].id` is not an id",
    ),
    (
      "{\"assembly\": {\"joints\": [{\"id\": 1, \"name\": \"J\", \"kind\": \"ball\", \"exprs\": {\"limits\": [[\"a\"]]}}]}}",
      "`assembly.joints[0].exprs.limits[0]` is not a list of 2",
    ),
    (
      "{\"occurrences\": [{\"name\": \"O\", \"expressed_moves\": [{\"translate\": [1, 2, 3]}]}]}",
      "`occurrences[0].expressed_moves[0].translate[0]` is not a text",
    ),
    (
      "{\"sheet\": {\"rules\": [{\"name\": \"S\", \"thickness\": 2}]}}", "`sheet.rules[0].thickness` is not a text",
    ),
    ("{\"metadata\": 3}", "`metadata` is not an object"),
  ]
  for row in cases {
    let (text, why) = row
    assert_eq(refusal(text), "damaged design: \{why}")
  }
  let nested = "{\"type\": \"not\", \"condition\": ".repeat(8)
  let rule = condition => {
    "{\"configs\": {\"rules\": [{\"name\": \"R\", \"condition\": \{condition}, \"effect\": {\"type\": \"drive_suppression\"}}]}}"
  }
  assert_eq(
    refusal(rule("\{nested}{\"type\": \"always\"}\{"}".repeat(8)}")),
    "configuration rules: condition nesting or node limit exceeded",
  )
  assert_eq(
    refusal(rule("{\"type\": \"sometimes\"}")),
    "configuration rules: unknown condition type",
  )
}
