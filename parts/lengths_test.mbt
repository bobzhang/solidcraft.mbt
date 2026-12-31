// Lengths that SolidCraft 0.70.0 found for screws from the holes they go in, and the kinds of
// screws it would do without, recorded from it.

///|
/// What is asked, then the name of the part, the length it tells of (0 where it tells of none)
/// and its warnings; or an empty name and why it refuses.
let lengths : ReadOnlyArray[(String, String, Double, Array[String])] = [
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [13.3, 15, 44]}",
    "SHCS M6x25",
    25.0,
    [],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [13.3, 15, 44], \"through_bolt\": true}",
    "SHCS M6x25",
    25.0,
    [],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [13.3, 15, 44], \"min_engagement_d\": 0.7}",
    "SHCS M6x20",
    20.0,
    [],
  ),
  (
    "{\"family\": \"hex_bolt\", \"size\": \"M6\", \"auto_length\": true, \"at\": [13.3, 15, 44], \"washer_thickness_mm\": 1.6, \"through_bolt\": true}",
    "Hex Bolt M6x25",
    25.0,
    [],
  ),
  (
    "{\"family\": \"hex_bolt_gost\", \"size\": \"M6\", \"auto_length\": true, \"at\": [13.3, 15, 44], \"through_bolt\": true}",
    "Hex Bolt M6x25",
    25.0,
    [],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [33.3, 15, 44]}",
    "SHCS M6x20",
    20.0,
    [
      "auto_length: a blind hole's floor (less the bottoming clearance of two pitches) allows 24 mm at most, short of the 23 mm that gives the engagement: 20 mm engages 3 mm less than asked",
    ],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [33.3, 15, 44], \"through_bolt\": true}",
    "SHCS M6x20",
    20.0,
    [
      "auto_length: a blind hole's floor (less the bottoming clearance of two pitches) allows 24 mm at most, short of the 23 mm that gives the engagement: 20 mm engages 3 mm less than asked",
    ],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [33.3, 15, 44], \"min_engagement_d\": 0.7}",
    "SHCS M6x20",
    20.0,
    [],
  ),
  (
    "{\"family\": \"hex_bolt\", \"size\": \"M6\", \"auto_length\": true, \"at\": [33.3, 15, 44], \"washer_thickness_mm\": 1.6, \"through_bolt\": true}",
    "Hex Bolt M6x25",
    25.0,
    [],
  ),
  (
    "{\"family\": \"hex_bolt_gost\", \"size\": \"M6\", \"auto_length\": true, \"at\": [33.3, 15, 44], \"through_bolt\": true}",
    "Hex Bolt M6x20",
    20.0,
    [
      "auto_length: a blind hole's floor (less the bottoming clearance of two pitches) allows 24 mm at most, short of the 23 mm that gives the engagement: 20 mm engages 3 mm less than asked",
    ],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [53.3, 15, 44]}",
    "SHCS M6x16",
    0.0,
    [
      "auto_length: pick 1: the stack has no tapped layer: pass `through_bolt: true` to size the screw for a nut",
      "auto_length: the length is the default",
    ],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [53.3, 15, 44], \"through_bolt\": true}",
    "SHCS M6x55",
    55.0,
    [],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [53.3, 15, 44], \"min_engagement_d\": 0.7}",
    "SHCS M6x16",
    0.0,
    [
      "auto_length: pick 1: the stack has no tapped layer: pass `through_bolt: true` to size the screw for a nut",
      "auto_length: the length is the default",
    ],
  ),
  (
    "{\"family\": \"hex_bolt\", \"size\": \"M6\", \"auto_length\": true, \"at\": [53.3, 15, 44], \"washer_thickness_mm\": 1.6, \"through_bolt\": true}",
    "Hex Bolt M6x55",
    55.0,
    [],
  ),
  (
    "{\"family\": \"hex_bolt_gost\", \"size\": \"M6\", \"auto_length\": true, \"at\": [53.3, 15, 44], \"through_bolt\": true}",
    "Hex Bolt M6x55",
    55.0,
    [],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [73.3, 15, 44]}",
    "SHCS M6x16",
    16.0,
    [
      "auto_length: pick 1: the tapped layer leaves 4 mm of thread, short of the 9 mm of engagement asked: sized for the 4 mm it holds",
    ],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [73.3, 15, 44], \"through_bolt\": true}",
    "SHCS M6x16",
    16.0,
    [
      "auto_length: pick 1: the tapped layer leaves 4 mm of thread, short of the 9 mm of engagement asked: sized for the 4 mm it holds",
    ],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [73.3, 15, 44], \"min_engagement_d\": 0.7}",
    "SHCS M6x16",
    16.0,
    [
      "auto_length: pick 1: the tapped layer leaves 4 mm of thread, short of the 4.2 mm of engagement asked: sized for the 4 mm it holds",
    ],
  ),
  (
    "{\"family\": \"hex_bolt\", \"size\": \"M6\", \"auto_length\": true, \"at\": [73.3, 15, 44], \"washer_thickness_mm\": 1.6, \"through_bolt\": true}",
    "Hex Bolt M6x16",
    16.0,
    [
      "auto_length: pick 1: the tapped layer leaves 4 mm of thread, short of the 9 mm of engagement asked: sized for the 4 mm it holds",
    ],
  ),
  (
    "{\"family\": \"hex_bolt_gost\", \"size\": \"M6\", \"auto_length\": true, \"at\": [73.3, 15, 44], \"through_bolt\": true}",
    "Hex Bolt M6x14",
    14.0,
    [
      "auto_length: pick 1: the tapped layer leaves 4 mm of thread, short of the 9 mm of engagement asked: sized for the 4 mm it holds",
    ],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [113.3, 15, 44]}",
    "SHCS M6x16",
    0.0,
    [
      "auto_length: pick 1: the stack ends in a blind hole with no thread to hold a screw",
      "auto_length: the length is the default",
    ],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [113.3, 15, 44], \"through_bolt\": true}",
    "SHCS M6x16",
    0.0,
    [
      "auto_length: pick 1: the stack ends in a blind hole with no thread to hold a screw",
      "auto_length: the length is the default",
    ],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [113.3, 15, 44], \"min_engagement_d\": 0.7}",
    "SHCS M6x16",
    0.0,
    [
      "auto_length: pick 1: the stack ends in a blind hole with no thread to hold a screw",
      "auto_length: the length is the default",
    ],
  ),
  (
    "{\"family\": \"hex_bolt\", \"size\": \"M6\", \"auto_length\": true, \"at\": [113.3, 15, 44], \"washer_thickness_mm\": 1.6, \"through_bolt\": true}",
    "Hex Bolt M6x16",
    0.0,
    [
      "auto_length: pick 1: the stack ends in a blind hole with no thread to hold a screw",
      "auto_length: the length is the default",
    ],
  ),
  (
    "{\"family\": \"hex_bolt_gost\", \"size\": \"M6\", \"auto_length\": true, \"at\": [113.3, 15, 44], \"through_bolt\": true}",
    "Hex Bolt M6x16",
    0.0,
    [
      "auto_length: pick 1: the stack ends in a blind hole with no thread to hold a screw",
      "auto_length: the length is the default",
    ],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [153.3, 15, 44]}",
    "SHCS M6x25",
    25.0,
    [],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [153.3, 15, 44], \"through_bolt\": true}",
    "SHCS M6x25",
    25.0,
    [],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [153.3, 15, 44], \"min_engagement_d\": 0.7}",
    "SHCS M6x20",
    20.0,
    [],
  ),
  (
    "{\"family\": \"hex_bolt\", \"size\": \"M6\", \"auto_length\": true, \"at\": [153.3, 15, 44], \"washer_thickness_mm\": 1.6, \"through_bolt\": true}",
    "Hex Bolt M6x25",
    25.0,
    [],
  ),
  (
    "{\"family\": \"hex_bolt_gost\", \"size\": \"M6\", \"auto_length\": true, \"at\": [153.3, 15, 44], \"through_bolt\": true}",
    "Hex Bolt M6x25",
    25.0,
    [],
  ),
  (
    "{\"family\": \"countersunk_socket_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [96.3, 15, 44]}",
    "CSK M6x25",
    25.0,
    [],
  ),
  (
    "{\"family\": \"countersunk_socket_screw\", \"size\": \"M5\", \"auto_length\": true, \"at\": [96.3, 15, 44], \"through_bolt\": true}",
    "CSK M5x50",
    50.0,
    [],
  ),
  (
    "{\"family\": \"hex_cap_screw_inch\", \"size\": \"1/4-20 UNC\", \"auto_length\": true, \"at\": [133.4, 15, 44]}",
    "Hex Cap Screw 1/4-20 UNC x 1",
    25.4,
    [],
  ),
  (
    "{\"family\": \"hex_cap_screw_inch\", \"size\": \"1/4-20 UNC\", \"auto_length\": true, \"at\": [53.3, 15, 44], \"through_bolt\": true}",
    "Hex Cap Screw 1/4-20 UNC x 2-1/4",
    57.15,
    [],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [13.3, 15, 0]}",
    "SHCS M6x16",
    0.0,
    [
      "auto_length: pick 1 is not on a hole", "auto_length: the length is the default",
    ],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [53.3, 15, 0], \"through_bolt\": true}",
    "SHCS M6x55",
    55.0,
    [],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [32.5, 15, 18]}",
    "SHCS M6x16",
    0.0,
    [
      "auto_length: pick 1 is on a hole's floor: pick its open rim", "auto_length: the length is the default",
    ],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [[13.3, 15, 44], [33.3, 15, 44]]}",
    "SHCS M6x20",
    20.0,
    [
      "auto_length: a blind hole's floor (less the bottoming clearance of two pitches) allows 24 mm at most, short of the 23 mm that gives the engagement: 20 mm engages 3 mm less than asked",
    ],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [[13.3, 15, 44], [53.3, 15, 44], [73.3, 15, 44]]}",
    "SHCS M6x25",
    25.0,
    [
      "auto_length: pick 2: the stack has no tapped layer: pass `through_bolt: true` to size the screw for a nut",
      "auto_length: pick 3: the tapped layer leaves 4 mm of thread, short of the 9 mm of engagement asked: sized for the 4 mm it holds",
    ],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [[13.3, 15, 44], [20, 5, 44]]}",
    "SHCS M6x25",
    25.0,
    ["auto_length: pick 2 is not on a hole"],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true}",
    "SHCS M6x16",
    0.0,
    ["auto_length: pass `at` (a hole's rim) to measure its stack"],
  ),
  (
    "{\"family\": \"washer\", \"size\": \"M6\", \"auto_length\": true, \"at\": [13.3, 15, 44]}",
    "Washer M6",
    0.0,
    [
      "auto_length: a washer's length is not chosen from the stack (screws and bolts only)",
    ],
  ),
  (
    "{\"family\": \"set_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [13.3, 15, 44]}",
    "Set Screw M6x6",
    0.0,
    [
      "auto_length: a set_screw's length is not chosen from the stack (screws and bolts only)",
    ],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [13.3, 15, 44], \"length\": 30}",
    "SHCS M6x30",
    0.0,
    ["auto_length is ignored: `length` is given"],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"auto_length\": true, \"at\": [13.3, 15, 44]}",
    "SHCS M6x25",
    25.0,
    [],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": false, \"at\": [13.3, 15, 44], \"min_engagement_d\": -1}",
    "SHCS M6x16",
    0.0,
    [],
  ),
  (
    "{\"family\": \"wood_screw\", \"size\": \"6\", \"auto_length\": true, \"at\": [13.3, 15, 44]}",
    "Wood Screw 6x30",
    30.0,
    [],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M4\", \"auto_length\": true, \"at\": [13.3, 15, 44], \"through_bolt\": true}",
    "SHCS M4x50",
    50.0,
    [],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M20\", \"auto_length\": true, \"at\": [13.3, 15, 44]}",
    "SHCS M20x10",
    10.0,
    [
      "auto_length: pick 1: the tapped layer leaves 10 mm of thread, short of the 30 mm of engagement asked: sized for the 10 mm it holds",
    ],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [13.3, 15, 44], \"min_engagement_d\": 10, \"washer_thickness_mm\": 90}",
    "SHCS M6x120",
    120.0,
    [
      "auto_length: pick 1: the tapped layer leaves 30 mm of thread, short of the 60 mm of engagement asked: sized for the 30 mm it holds",
      "auto_length: 134 mm is longer than the longest standard length (120 mm): using 120 mm",
    ],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [20, 5, 44]}",
    "SHCS M6x16",
    0.0,
    [
      "auto_length: pick 1 is not on a hole", "auto_length: the length is the default",
    ],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [13.3, 15, 44], \"min_engagement_d\": 0}",
    "",
    0.0,
    ["`min_engagement_d` must be a number above 0 to 10"],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [13.3, 15, 44], \"washer_thickness_mm\": 101}",
    "",
    0.0,
    ["`washer_thickness_mm` must be a number from 0 to 100"],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": true, \"at\": [13.3, 15, 44], \"through_bolt\": \"yes\"}",
    "",
    0.0,
    ["`through_bolt` must be true or false"],
  ),
  (
    "{\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"auto_length\": \"yes\", \"at\": [13.3, 15, 44]}",
    "",
    0.0,
    ["`auto_length` must be true or false"],
  ),
]

///|
test "a screw gets the shortest length that holds in its hole" {
  for row in lengths {
    let (text, name, length, warnings) = row
    let (_, r) = made(stacked, text) catch {
      e => {
        assert_eq(("", [@timeline.said(e)]), (name, warnings), msg=text)
        continue
      }
    }
    assert_eq(r.name, name, msg=text)
    assert_eq(r.length.unwrap_or(0.0), length, msg=text)
    assert_eq(r.warnings, warnings, msg=text)
  }
}

///|
/// Screws in a design, how many of a kind are few and how much longer one may be, and the kinds
/// there are with those that others can stand in for.
let folds : ReadOnlyArray[(String, Int32, Double, String, String)] = [
  (
    "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20, \"at\": [[13.3, 15, 44]]}], [\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 25, \"at\": [[53.3, 15, 44], [73.3, 15, 44], [113.3, 15, 44]]}]]",
    2, 5.0, "[[\"socket_head_cap_screw\", \"M6\", 20, [61]], [\"socket_head_cap_screw\", \"M6\", 25, [69, 75, 76]]]",
    "[[\"socket_head_cap_screw M6x20\", \"socket_head_cap_screw M6x25\", [61], 5, \"1 fastener(s) of a rare SKU, 3 in the common one; each sits in a hole that takes the 5 mm longer screw (blind floors, less two pitches in a tapped hole, and free space checked)\", true]]",
  ),
  (
    "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20, \"at\": [[33.3, 15, 44]]}], [\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 25, \"at\": [[13.3, 15, 44], [53.3, 15, 44], [73.3, 15, 44]]}]]",
    2, 5.0, "[[\"socket_head_cap_screw\", \"M6\", 20, [61]], [\"socket_head_cap_screw\", \"M6\", 25, [69, 75, 76]]]",
    "[]",
  ),
  (
    "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20, \"at\": [[33.3, 15, 44]]}], [\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 25, \"at\": [[13.3, 15, 44], [53.3, 15, 44], [73.3, 15, 44]]}]]",
    2, 3.0, "[[\"socket_head_cap_screw\", \"M6\", 20, [61]], [\"socket_head_cap_screw\", \"M6\", 25, [69, 75, 76]]]",
    "[]",
  ),
  (
    "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20, \"at\": [[33.3, 15, 44]]}], [\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 25, \"at\": [[13.3, 15, 44], [53.3, 15, 44], [73.3, 15, 44]]}]]",
    0, 5.0, "[[\"socket_head_cap_screw\", \"M6\", 20, [61]], [\"socket_head_cap_screw\", \"M6\", 25, [69, 75, 76]]]",
    "[]",
  ),
  (
    "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 25, \"at\": [[33.3, 15, 44]]}], [\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 30, \"at\": [[13.3, 15, 44], [53.3, 15, 44], [73.3, 15, 44]]}]]",
    2, 5.0, "[[\"socket_head_cap_screw\", \"M6\", 25, [61]], [\"socket_head_cap_screw\", \"M6\", 30, [69, 75, 76]]]",
    "[]",
  ),
  (
    "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20, \"point\": [10, 15, 80]}], [\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 25, \"at\": [[13.3, 15, 44], [53.3, 15, 44], [73.3, 15, 44]]}]]",
    2, 5.0, "[[\"socket_head_cap_screw\", \"M6\", 20, [61]], [\"socket_head_cap_screw\", \"M6\", 25, [68, 74, 75]]]",
    "[[\"socket_head_cap_screw M6x20\", \"socket_head_cap_screw M6x25\", [61], 5, \"1 fastener(s) of a rare SKU, 3 in the common one; 1 not found in a hole stack, so only the free space along their axis was checked\", false]]",
  ),
  (
    "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 20, \"point\": [20, 15, 44]}], [\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 25, \"at\": [[13.3, 15, 44], [53.3, 15, 44], [73.3, 15, 44]]}]]",
    2, 5.0, "[[\"socket_head_cap_screw\", \"M6\", 20, [61]], [\"socket_head_cap_screw\", \"M6\", 25, [68, 74, 75]]]",
    "[]",
  ),
  (
    "[[\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 45, \"at\": [[53.3, 15, 44]]}], [\"parts.insert\", {\"family\": \"socket_head_cap_screw\", \"size\": \"M6\", \"length\": 50, \"at\": [[13.3, 15, 44], [73.3, 15, 44], [113.3, 15, 44]]}]]",
    2, 5.0, "[[\"socket_head_cap_screw\", \"M6\", 45, [61]], [\"socket_head_cap_screw\", \"M6\", 50, [69, 75, 76]]]",
    "[[\"socket_head_cap_screw M6x45\", \"socket_head_cap_screw M6x50\", [61], 5, \"1 fastener(s) of a rare SKU, 3 in the common one; each sits in a hole that takes the 5 mm longer screw (blind floors, less two pitches in a tapped hole, and free space checked)\", true]]",
  ),
  (
    "[[\"parts.insert\", {\"family\": \"hex_cap_screw_inch\", \"size\": \"1/4-20 UNC\", \"length\": 25.4, \"at\": [[133.3, 15, 44]]}], [\"parts.insert\", {\"family\": \"hex_cap_screw_inch\", \"size\": \"1/4-20 UNC\", \"length\": 28.575, \"at\": [[53.3, 15, 44], [13.3, 15, 44], [73.3, 15, 44]]}]]",
    2, 5.0, "[[\"hex_cap_screw_inch\", \"1/4-20 UNC\", 25.4, [61]], [\"hex_cap_screw_inch\", \"1/4-20 UNC\", 28.575, [68, 73, 74]]]",
    "[[\"hex_cap_screw_inch 1/4-20 UNC x 1\", \"hex_cap_screw_inch 1/4-20 UNC x 1-1/8\", [61], 3.175, \"1 fastener(s) of a rare SKU, 3 in the common one; each sits in a hole that takes the 3.175 mm longer screw (blind floors, less two pitches in a tapped hole, and free space checked)\", true]]",
  ),
]

///|
test "kinds of screws that another kind can stand in for" {
  let ids = (list : Array[UInt64]) => {
    Json::array(list.map(id => Json::number(id.to_double())))
  }
  for row in folds {
    let (steps, rare, longer, kinds, stand_ins) = row
    let r = @parts.fasteners(begun(stacked, steps), rare~, longer~)
    @debug.assert_eq(
      Json::array(
        r.skus.map(s => {
          Json::array([
            Json::string(s.family),
            Json::string(s.size),
            Json::number(s.length),
            ids(s.occurrences),
          ])
        }),
      ),
      @json.parse(kinds),
    )
    @debug.assert_eq(
      Json::array(
        r.folds.map(f => {
          Json::array([
            Json::string(f.from),
            Json::string(f.to),
            ids(f.occurrences),
            Json::number(f.longer),
            Json::string(f.why),
            Json::boolean(f.safe),
          ])
        }),
      ),
      @json.parse(stand_ins),
    )
  }
}
