// Moving a joint until parts meet: `crates/engine/src/cmd/motion_sweep_tests.rs`.

///|
/// A door of 100 x 4 x 50 on a hinge along z at the origin, a block at (60…80, 30…50) and others.
fn door_with(
  others : Array[(String, Array[PartPiece])],
) -> (@build.Model, @limits.Ask) raise {
  let block : (String, Array[PartPiece]) = (
    "Block",
    [Block(corner=(60, 30, 0), size=(20, 20, 50))],
  )
  let model = parts_design([swinging_door, block, ..others])
  let hinge = joined_as_built(model, Revolute, 0, 51, (0, 0, 0), (0, 0, 1))
  (model, @limits.Ask::of(hinge))
}

///|
/// Where the door's face, 4 mm off the hinge, meets the block's corner at (80, 30), in degrees.
const BLOCK_MET : Double = 17.872678879542306

///|
test "a door swings until it meets the block" {
  let (model, ask) = door_with([])
  let ask = { ..ask, refine: Some(0.001), }
  let before = model.save()
  let r = model.sweep_joint(ask, "0", "90 deg", gaps=true)
  assert_eq(model.save(), before)
  guard r.stop is Some((at, by)) else { fail("nothing stops it") }
  assert_true(at <= BLOCK_MET + 1.0e-9 && at > BLOCK_MET - 0.002)
  assert_true(stopped_by(by, "Door:1", "Block:1"))
  assert_true(
    by is Contact(at~, ..) &&
    (at.x - 80.0).abs() < 0.05 &&
    (at.y - 30.0).abs() < 0.05,
  )
  assert_eq((r.tolerance, r.ran_out), (0.0, None))
  assert_true(r.samples.length() > 2)
  let gap = (s : @limits.Sample) => s.gap.unwrap().0
  assert_true((gap(r.samples[0]) - 26.0).abs() < 1.0e-9)
  for i in 1..<r.samples.length() {
    assert_true(gap(r.samples[i]) < gap(r.samples[i - 1]))
  }
  guard r.nearest is [("Block:1", _), ("Door:1", nearest)] else {
    fail("not two parts")
  }
  assert_eq(nearest.to, "Block:1")
  assert_true(nearest.mm < 2.0 && nearest.at < at)
  // Kept where it stopped when that is asked for.
  let kept = model.sweep_joint(ask, "0", "90", apply=true)
  let shown = model.joints().joint(ask.joint).unwrap().values[0] *
    57.29577951308232
  assert_true((shown - kept.stop.unwrap().0).abs() < 1.0e-9)
}

///|
test "a door swings free until its limit" {
  let (model, ask) = door_with([])
  let r = model.sweep_joint({ ..ask, step: Some(5.0), }, "0", "-90")
  assert_eq((r.stop, r.samples.length()), (None, 19))
  ignore(model.limit_joint(ask.joint, 0, Some(("-30", "10"))))
  let r = model.sweep_joint(ask, "0", "-90")
  assert_true(
    r.stop is Some((at, @limits.Stop::Limit)) && (at + 30.0).abs() < 1.0e-6,
  )
  let refused = Err(model.sweep_joint(ask, "20", "0")) catch { e => Ok(e) }
  assert_true(
    refused is Ok(@joints.JointError::Invalid(why)) && why.contains("limits"),
  )
}

///|
test "parts that touch at the start stop it only going into each other" {
  let (model, ask) = door_with([
    ("Frame", [Block(corner=(0, -10, 0), size=(100, 10, 50))]),
  ])
  let r = model.sweep_joint(ask, "0", "90")
  assert_eq(r.touching.length(), 1)
  assert_true(stopped_by(r.stop.unwrap().1, "Door:1", "Block:1"))
  let ask = { ..ask, among: Some([51]), against: Some([53]), }
  let r = model.sweep_joint(ask, "0", "90")
  assert_eq((r.stop, r.touching.length()), (None, 1))
  let (at, by) = model.sweep_joint(ask, "0", "-90").stop.unwrap()
  assert_true(at.abs() < 0.01 && stopped_by(by, "Frame:1", "Door:1"))
}

///|
test "a thin part just inside a limit is met" {
  let model = parts_design([
    ("Door", [Block(corner=(0, 0, 0), size=(100, 1, 50))]),
    ("Plate", [Block(corner=(80, -32, 0), size=(0.5, 6, 50))]),
  ])
  let hinge = joined_as_built(model, Revolute, 0, 51, (0, 0, 0), (0, 0, 1))
  ignore(model.limit_joint(hinge, 0, Some(("-30", "10"))))
  let r = model.sweep_joint(@limits.Ask::of(hinge), "0", "-1800")
  let (at, by) = r.stop.unwrap()
  let met = -17.89948983735748
  assert_true(stopped_by(by, "Door:1", "Plate:1"))
  assert_true((at - met).abs() < 0.01 && at >= met - 1.0e-9)
  assert_true(r.samples.length() > 100)
}

///|
test "a sweep past its samples stops with what it found" {
  let (model, ask) = door_with([])
  let r = model.sweep_joint({ ..ask, step: Some(1.0e-6), }, "0", "1e8")
  assert_true(
    r.stop is Some((at, @limits.Stop::Budget)) &&
    (at - 4096.0e-6).abs() < 1.0e-9,
  )
  assert_eq((r.ran_out, r.samples.length()), (Some("samples"), 4097))
}

///|
test "a pair meant to meet stops nothing" {
  let (model, ask) = door_with([])
  let alone = model.sweep_joint(ask, "0", "90")
  assert_true(alone.stop is Some(_))
  guard @json.parse(@utf8.decode(model.save())) is Object(design) &&
    design.get("assembly") is Some(Object(assembly)) else {
    fail("no joints saved")
  }
  assembly["intended_contacts"] = [
    { "a": { "occurrence": 51 }, "b": { "body": "Body2" }, "reason": "a latch" },
  ]
  let model = @build.Model::open(@utf8.encode(Json::object(design).stringify()))
  let r = model.sweep_joint(ask, "0", "90")
  assert_eq((r.stop, r.pairs), (None, alone.pairs - 1))
  assert_eq(r.intended.length(), 1)
  assert_eq(r.intended[0].2, "a latch")
  let limits = model.joint_limits(ask)
  assert_true(limits.values[0].max_by is Turn)
  assert_eq(limits.intended, r.intended)
}

///|
test "a hub turning in its bore turns in place" {
  let model = parts_design(
    [
      (
        "Plate",
        [
          Block(corner=(-20, -20, 0), size=(40, 40, 10)),
          Round(at=(0, 0, -1), radius=5, height=12, cut=true),
        ],
      ),
      ("Hub", [Round(at=(0, 0, 0), radius=5, height=10, cut=false)]),
    ],
    grounded=["Plate"],
  )
  let hinge = joined_as_built(model, Revolute, 51, 52, (0, 0, 0), (0, 0, 1))
  let r = model.sweep_joint(@limits.Ask::of(hinge), "0", "360")
  assert_eq((r.stop, r.touching.length()), (None, 1))
  assert_eq(r.turning, r.touching)
}

///|
/// The sweep moves no part that nothing grounded holds; the solve after it does.
test "a joint of two free parts is left where its sweep ended" {
  let model = parts_design(
    [
      ("Base", [Block(corner=(200, 0, 0), size=(10, 10, 10))]),
      ("Plate", [Block(corner=(0, 0, 0), size=(100, 4, 50))]),
      ("Door", [Block(corner=(0, 10, 0), size=(100, 4, 50))]),
    ],
    grounded=["Base"],
  )
  let hinge = joined_as_built(model, Revolute, 52, 53, (0, 0, 0), (0, 0, 1))
  let r = model.sweep_joint(@limits.Ask::of(hinge), "0", "90", apply=true)
  assert_eq(r.stop, None)
  guard @json.parse(@utf8.decode(model.save())) is Object(design) &&
    design.get("occurrences") is Some(Array(parts)) else {
    fail("no parts saved")
  }
  let turned = parts.filter(p => {
    p is Object({ "transform": Array([Array([Number(x, ..), ..]), ..]), .. }) &&
    x.abs() < 1.0e-9
  })
  assert_eq(turned.length(), 1)
}
