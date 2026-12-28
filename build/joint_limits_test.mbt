// How far joints go before parts meet: `crates/engine/src/cmd/motion_sweep_tests.rs`.

///|
priv enum PartPiece {
  Block(corner~ : (Double, Double, Double), size~ : (Double, Double, Double))
  /// Along z: added to the part's body, or cut from it.
  Round(
    at~ : (Double, Double, Double),
    radius~ : Double,
    height~ : Double,
    cut~ : Bool,
  )
}

///|
/// A design of parts, each of one body, or of one for each piece, and where it is drawn, the first
/// ones grounded.
fn parts_design(
  parts : Array[(String, Array[PartPiece])],
  grounded~ : Array[String] = [],
  separate~ : Bool = false,
) -> @build.Model raise {
  let features : Array[Json] = []
  let components : Array[Json] = []
  let occurrences : Array[Json] = []
  let size = (x : Double) => Json::string(x.to_string())
  let place = (p : (Double, Double, Double)) => {
    Json::array([Json::number(p.0), Json::number(p.1), Json::number(p.2)])
  }
  for k, part in parts {
    let component = Json::number((k + 1).to_double())
    for i, piece in part.1 {
      let id = features.length() + 1
      let operation = match piece {
        Round(cut=true, ..) => "cut"
        _ => if i == 0 || separate { "new_body" } else { "join" }
      }
      let feature : Map[String, Json] = {
        "id": Json::number(id.to_double()),
        "name": Json::string("F\{id}"),
        "component": component,
        "operation": Json::string(operation),
      }
      if i == 0 {
        feature["body_names"] = Json::array([Json::string("Body\{k + 1}")])
      } else if separate {
        feature["body_names"] = Json::array([Json::string("Body\{k + 1}.\{i}")])
      }
      match piece {
        Block(corner~, size=(l, w, h)) => {
          feature["type"] = "box"
          feature["corner"] = place(corner)
          feature["length"] = size(l)
          feature["width"] = size(w)
          feature["height"] = size(h)
        }
        Round(at~, radius~, height~, ..) => {
          feature["type"] = "cylinder"
          feature["base"] = place(at)
          feature["axis"] = [0, 0, 1]
          feature["radius"] = size(radius)
          feature["height"] = size(height)
        }
      }
      features.push(Json::object(feature))
    }
    components.push(
      Json::object({ "id": component, "name": Json::string(part.0) }),
    )
    occurrences.push(
      Json::object({
        "id": Json::number((k + 51).to_double()),
        "component": component,
        "parent": 0,
        "name": Json::string("\{part.0}:1"),
        "transform": [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]],
        "grounded": Json::boolean(grounded.contains(part.0)),
      }),
    )
  }
  let design = Json::object({
    "format": "solidcraft/99",
    "name": "parts",
    "units": "mm",
    "params": [],
    "features": Json::array(features),
    "next_id": 100,
    "components": Json::array(components),
    "occurrences": Json::array(occurrences),
  })
  @build.Model::open(@utf8.encode(design.stringify()))
}

///|
fn joined_as_built(
  model : @build.Model,
  kind : @joints.Kind,
  a : UInt64,
  b : UInt64,
  at : (Double, Double, Double),
  z : (Double, Double, Double),
) -> UInt64 raise {
  let to = (p : (Double, Double, Double)) => @values.vec3(p.0, p.1, p.2)
  let snap = @joints.Snap::Point(point=to(at), z=Some(to(z)), x=None)
  model.create_joint_as_built(kind, a, b, at=@joints.Origin::new(a, snap)).joint
}

///|
fn ends_near(found : Double?, wanted : Double, by : Double) -> Unit raise {
  guard found is Some(v) && (v - wanted).abs() <= by else {
    fail("\{Repr(found)} is not \{wanted}")
  }
}

///|
fn stopped_by(stop : @limits.Stop, a : String, b : String) -> Bool {
  stop is Contact(a=x, b=y, ..) && ((x == a && y == b) || (x == b && y == a))
}

///|
let swinging_door : (String, Array[PartPiece]) = (
  "Door",
  [Block(corner=(0, 0, 0), size=(100, 4, 50))],
)

///|
test "a door meets a block both ways round" {
  let model = parts_design([
    swinging_door,
    ("Block", [Block(corner=(60, 30, 0), size=(20, 20, 50))]),
  ])
  let hinge = joined_as_built(model, Revolute, 0, 51, (0, 0, 0), (0, 0, 1))
  ignore(model.limit_joint(hinge, 0, Some(("-30", "10"))))
  let before = model.save()
  let found = model.joint_limits({
    ..@limits.Ask::of(hinge),
    refine: Some(0.001),
  })
  assert_eq(model.save(), before)
  let v = found.values[0]
  // The door's face 4 mm off its hinge line meets the corner (80, 30); its other face reaches
  // (60, 50) a turn back.
  ends_near(v.max, 17.87267888, 0.002)
  ends_near(v.min, 39.80557109 - 360.0, 0.002)
  assert_true(stopped_by(v.min_by, "Door:1", "Block:1"))
  assert_true(stopped_by(v.max_by, "Door:1", "Block:1"))
  assert_eq((v.angle, v.value, v.range), (true, 0.0, 360.0))
  assert_eq((found.pairs, found.tolerance), (1, 0.0))
  assert_eq(found.touching, [])
}

///|
test "a door that meets nothing has a turn" {
  for lamp in [false, true] {
    let parts = [swinging_door]
    if lamp {
      parts.push(("Lamp", [Block(corner=(0, 0, 80), size=(20, 20, 20))]))
    }
    let model = parts_design(parts)
    let hinge = joined_as_built(model, Revolute, 0, 51, (0, 0, 0), (0, 0, 1))
    ignore(model.drive_joint(hinge, Index(0, "30")))
    let found = model.joint_limits(@limits.Ask::of(hinge))
    let v = found.values[0]
    ends_near(v.min, -150, 1.0e-6)
    ends_near(v.max, 210, 1.0e-6)
    assert_eq((v.min_by, v.max_by), (Turn, Turn))
    assert_eq(found.pairs, if lamp { 1 } else { 0 })
  }
}

///|
test "a slider stops at the wall and is free the other way" {
  let model = parts_design(
    [
      ("Wall", [Block(corner=(50, -20, -20), size=(10, 50, 50))]),
      ("Slide", [Block(corner=(0, 0, 0), size=(10, 10, 10))]),
    ],
    grounded=["Wall"],
  )
  let rail = joined_as_built(model, Slider, 51, 52, (0, 0, 0), (1, 0, 0))
  let ask = { ..@limits.Ask::of(rail), refine: Some(0.001), }
  let v = model.joint_limits(ask).values[0]
  let (closed, by, open, free) = if v.max is None {
    (v.min, v.min_by, v.max, v.max_by)
  } else {
    (v.max, v.max_by, v.min, v.min_by)
  }
  ends_near(closed.map(x => x.abs()), 39.9995, 0.0005)
  assert_true(stopped_by(by, "Slide:1", "Wall:1"))
  assert_eq((open, free), (None, @limits.Range))
  assert_true(v.range > 60.0)
}

///|
/// A bolt whose head rests on a block, its shank in the block's hole.
fn bolt_on_block(side : Double) -> (@build.Model, UInt64) raise {
  let model = parts_design(
    [
      (
        "Base",
        [
          Block(corner=(-side / 2.0, -side / 2.0, 0), size=(side, side, 10)),
          Round(at=(0, 0, -1), radius=5, height=12, cut=true),
        ],
      ),
      (
        "Bolt",
        [
          Round(at=(0, 0, 10), radius=10, height=5, cut=false),
          Round(at=(0, 0, -10), radius=4.8, height=20, cut=false),
        ],
      ),
    ],
    grounded=["Base"],
  )
  (model, joined_as_built(model, Cylindrical, 51, 52, (0, 0, 10), (0, 0, 1)))
}

///|
test "a bolt resting on a block goes no farther in" {
  let (model, joint) = bolt_on_block(40)
  let found = model.joint_limits({ ..@limits.Ask::of(joint), index: Some(1), })
  assert_eq(found.touching.length(), 1)
  assert_true(found.tolerance > 0.02)
  let v = found.values[0]
  let (down, by, up) = if v.min_by is Contact(..) {
    (v.min, v.min_by, v.max_by)
  } else {
    (v.max, v.max_by, v.min_by)
  }
  ends_near(down, 0, 0.011)
  assert_true(stopped_by(by, "Bolt:1", "Base:1"))
  assert_eq(up, Range)
}

///|
test "a screw stops where its head rests, however fine" {
  for (side, pitch) in [(40.0, 1.0), (70.0, 1.0), (40.0, 0.1)] {
    let (model, joint) = bolt_on_block(side)
    ignore(
      model.couple_joints(
        joint,
        joint,
        Thread(pitch=Some(@joints.Size::Length(pitch))),
      ),
    )
    let found = model.joint_limits(@limits.Ask::of(joint))
    // The slide follows the turn, so the turn is the one value to search.
    assert_eq(found.values.length(), 1)
    let v = found.values[0]
    let (stop, other) = if v.min_by is Contact(..) {
      (v.min, v.max_by)
    } else {
      (v.max, v.min_by)
    }
    ends_near(stop.map(x => x / 360.0 * pitch), 0, 0.011)
    assert_eq(other, Turn)
  }
}

///|
test "the rocker of a four-bar linkage stops at its toggles" {
  // Pivots at (0, 0) and (45, 0), crank 20 straight up, coupler 50, rocker 40.
  let (qx, qy) = (45.82951021559755, 39.99139798509449)
  let small = (x : Double, y : Double) => {
    [Block(corner=(x, y, -5), size=(10, 10, 10))]
  }
  let model = parts_design(
    [
      ("Ground", small(0, 0)),
      ("Crank", small(0, 20)),
      ("Coupler", small(qx / 2.0, (qy + 20.0) / 2.0)),
      ("Rocker", small(qx, qy)),
    ],
    grounded=["Ground"],
  )
  let z = (0.0, 0.0, 1.0)
  ignore(joined_as_built(model, Revolute, 51, 52, (0, 0, 0), z))
  ignore(joined_as_built(model, Revolute, 52, 53, (0, 20, 0), z))
  ignore(joined_as_built(model, Revolute, 53, 54, (qx, qy, 0), z))
  let rocker = joined_as_built(model, Revolute, 51, 54, (45, 0, 0), z)
  let ask = {
    ..@limits.Ask::of(rocker),
    among: Some([54]),
    against: Some([51]),
  }
  let v = model.joint_limits(ask).values[0]
  assert_eq((v.min_by, v.max_by), (Loop, Loop))
  guard (v.min, v.max) is (Some(min), Some(max)) else { fail("no ends") }
  // The rocker's pin is 70 from the crank's pivot at one end and 30 at the other: 69.3° and
  // 139.2° from the ground line.
  assert_true((max - min - (139.19556 - 69.25762)).abs() < 2.0)
}

///|
test "arms meet behind pins already in each other" {
  let post = (40.0, 10.0)
  let model = parts_design(
    [
      (
        "Post",
        [
          Block(corner=(post.0, post.1, 0), size=(10, 10, 20)),
          Round(at=(0, 0, 0), radius=5, height=20, cut=false),
        ],
      ),
      (
        "Arm",
        [
          Block(corner=(10, -2, 0), size=(50, 4, 20)),
          Round(at=(0, 0, 0), radius=3, height=20, cut=false),
        ],
      ),
    ],
    grounded=["Post"],
    separate=true,
  )
  let swing = joined_as_built(model, Revolute, 51, 52, (0, 0, 0), (0, 0, 1))
  let found = model.joint_limits({
    ..@limits.Ask::of(swing),
    refine: Some(0.001),
  })
  // Where the arm's sides, 2 mm from its middle, come to the block's corners.
  let mut max = 360.0
  let mut min = -360.0
  for corner in [(40.0, 10.0), (50.0, 10.0), (40.0, 20.0), (50.0, 20.0)] {
    let (x, y) = corner
    let at = @det.atan2(y, x)
    let half = @det.asin(2.0 / (x * x + y * y).sqrt())
    let turn = 180.0 / 3.141592653589793
    if (at - half) * turn < max {
      max = (at - half) * turn
    }
    if (at + half) * turn - 360.0 > min {
      min = (at + half) * turn - 360.0
    }
  }
  let v = found.values[0]
  ends_near(v.max, max, 0.05)
  ends_near(v.min, min, 0.05)
  assert_true(
    stopped_by(v.min_by, "Arm:1", "Post:1") &&
    stopped_by(v.max_by, "Arm:1", "Post:1"),
  )
  // The pins are 2 mm in each other all round.
  guard found.overlapping is [(_, _, deep)] else { fail("no overlap") }
  assert_true((deep - 2.0).abs() < 1.0e-3)
}

///|
test "parts in each other slide on until they go deeper" {
  let model = parts_design(
    [
      ("Low", [Block(corner=(0, 0, 0), size=(10, 10, 10))]),
      ("High", [Block(corner=(5, 0, 8), size=(10, 10, 10))]),
    ],
    grounded=["Low"],
  )
  let along = joined_as_built(model, Slider, 51, 52, (0, 0, 0), (1, 0, 0))
  let found = model.joint_limits(@limits.Ask::of(along))
  guard found.overlapping is [(_, _, deep)] else { fail("no overlap") }
  assert_true((deep - 2.0).abs() < 1.0e-4)
  assert_eq((found.values[0].min_by, found.values[0].max_by), (Range, Range))
  let model = parts_design(
    [
      ("Low", [Block(corner=(0, 0, 0), size=(10, 10, 10))]),
      ("High", [Block(corner=(5, 0, 8), size=(10, 10, 10))]),
    ],
    grounded=["Low"],
  )
  let up = joined_as_built(model, Slider, 51, 52, (0, 0, 0), (0, 0, 1))
  let v = model.joint_limits(@limits.Ask::of(up)).values[0]
  let (down, by, open) = if v.min_by is Contact(..) {
    (v.min, v.min_by, v.max_by)
  } else {
    (v.max, v.max_by, v.min_by)
  }
  ends_near(down, 0, 0.011)
  assert_true(stopped_by(by, "High:1", "Low:1"))
  assert_eq(open, Range)
}

///|
test "what can't be searched is refused" {
  let model = parts_design([
    swinging_door,
    ("Block", [Block(corner=(60, 30, 0), size=(20, 20, 50))]),
  ])
  let hinge = joined_as_built(model, Revolute, 0, 51, (0, 0, 0), (0, 0, 1))
  let ask = @limits.Ask::of(hinge)
  let refused = (ask : @limits.Ask) => {
    try model.joint_limits(ask) catch {
      e => e.message()
    } noraise {
      _ => "found"
    }
  }
  assert_eq(
    refused({ ..ask, index: Some(1), }),
    "`index` must be below 1, the joint's value count",
  )
  assert_eq(
    refused({ ..ask, refine: Some(0), }),
    "`refine` must be a number above 0, at most 1000",
  )
  assert_eq(
    refused({ ..ask, among: Some([51]), }),
    "list two or more occurrences to check against each other",
  )
  assert_eq(
    refused({ ..ask, against: Some([52]), }),
    "`against` checks the `occurrences` against other parts: list them too",
  )
  let lock = joined_as_built(model, Rigid, 0, 52, (0, 0, 0), (0, 0, 1))
  assert_eq(refused(@limits.Ask::of(lock)), "a rigid joint does not move")
}
