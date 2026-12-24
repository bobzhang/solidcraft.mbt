// Tabs and slots between flat plates. The volumes are those of the original's own tests
// (`eval_tab_slot.rs`, `ops/plate_contact.rs`); the web app 0.70.0 gave the same, and the same
// words for what is left out.

///|
let bottom : String = box(1, "0,0,0", "160 100 6", "new_body")

///|
let wall : String = box(2, "20,30,6", "120 6 60", "new_body")

///|
fn tabs(tab : String, slot : String, more : String) -> String {
  "{\"id\":9,\"name\":\"Joints\",\"type\":\"tab_slot\",\"tab_plates\":[{\"key\":1,\"body\":\"\{tab}\"}],\"slot_plates\":[{\"key\":2,\"body\":\"\{slot}\"}],\"clearance\":\"0.1\"\{more}}"
}

///|
const THREE : String = ",\"count\":\"3\",\"tab_width\":\"20\",\"end_distance\":\"10\""

///|
/// The volumes of the wall and the bottom.
fn joined(steps : Array[String], more : String) -> (Double, Double) raise {
  let model = opened([..steps, tabs("Body2", "Body1", more)])
  made(model, steps.length())
  (volume(body(model, "Body2")), volume(body(model, "Body1")))
}

///|
test "tabs on a wall fit slots in the plate it stands on" {
  let both = (more : String) => joined([bottom, wall], more)
  let (tab, slot) = both(THREE)
  near(tab, 45360.0)
  near(slot, 93745.68)
  // Two corners of 2 by 2 off each tab, none off the slots.
  let (tab, slot) = both(THREE + ",\"tip_chamfer\":\"2\"")
  near(tab, 45360.0 - 72.0)
  near(slot, 93745.68)
  let (tab, slot) = both(THREE + ",\"thickness_clearance\":\"0.4\"")
  near(tab, 45360.0)
  near(slot, 93527.52)
  let (tab, slot) = both(
    ",\"count\":\"2\",\"tab_width\":\"10\",\"end_distance\":\"5\",\"protrusion\":\"1\"",
  )
  near(tab, 44040.0)
  near(slot, 96000.0 - 2.0 * 10.2 * 6.2 * 6.0)
  // The width is three times the wall's thickness, and there are two of them.
  let (tab, _) = both("")
  near(tab, 43200.0 + 2.0 * 18.0 * 6.0 * 6.0)
}

///|
test "slots and tab roots are relieved for a round bit" {
  let more = THREE + ",\"relief\":\"dogbone\",\"bit_diameter\":\"3\""
  let (tab, slot) = joined([bottom, wall], more)
  let corner = PI / 2.0 - 1.0
  near(tab, 45360.0 - 81.0 * corner)
  near(slot, 93745.68 - 162.0 * corner)
  let square = more + ",\"relief_tab_roots\":false"
  near(joined([bottom, wall], square).0, 45360.0)
}

///|
test "a varied width is the same each time and its slot follows it" {
  let more = THREE + ",\"width_jitter\":\"4\",\"seed\":\"5\""
  let (tab, slot) = joined([bottom, wall], more)
  assert_true((tab - 45360.0).abs() > 1.0)
  // Each slot is its tab with the clearance about it.
  near(96000.0 - slot, (tab - 43200.0) / 6.0 * 6.2 + 3.0 * 0.2 * 6.2 * 6.0)
}

///|
test "a wall sunk into the plate is cut back to its face" {
  let sunk = box(2, "20,30,2", "120 6 60", "new_body")
  let (tab, slot) = joined([bottom, sunk], THREE)
  near(tab, 120.0 * 6.0 * 56.0 + 3.0 * 20.0 * 6.0 * 6.0)
  near(slot, 93745.68)
}

///|
test "joints and tabs that can't be are named" {
  let why = (steps : Array[String], more : String) => {
    let model = opened([..steps, tabs("Body2", "Body1", more)])
    reason(model, steps.length())
  }
  assert_eq(
    why([bottom, box(2, "20,30,6.5", "120 6 60", "new_body")], THREE),
    "tab and slot: no plate joint to make (Body2 → Body1 does not meet it (0.50 mm apart)) (no_plate_joint)",
  )
  assert_eq(
    why([bottom, box(2, "20,30,-3", "120 6 60", "new_body")], THREE),
    "tab and slot: no plate joint to make (Body2 → Body1 runs out past its far face) (no_plate_joint)",
  )
  let hole = box(3, "76,36.4,-1", "8 8 20", "cut")
  let model = opened([bottom, hole, wall, tabs("Body2", "Body1", THREE)])
  made(model, 2)
  assert_eq(model.features()[3].notes, [
    "tab and slot: left out in 1 plate joint: Body2 → Body1 the tab at 70.0 mm: its slot comes 0.30 mm from a hole of the slot plate",
  ])
}
