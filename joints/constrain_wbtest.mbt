// Tests of the original's `crates/engine/src/cmd/joints_relations_tests.rs`: its plate of
// 100 x 100 x 10 and its 20 mm block, by the middles of their faces, and its roller of radius 4.

///|
/// A flat face by its middle, named by the way it looks.
fn flat_face(
  occurrence : UInt64,
  middle : @values.Vec3,
  name : String,
) -> Origin {
  Origin::new(occurrence, FaceCenter(pick=middle, face=Some(name), x=None))
}

///|
let plate_top : Origin = flat_face(1, { x: 50, y: 50, z: 10, }, "+z")

///|
let plate_front : Origin = flat_face(1, { x: 50, y: 0, z: 5, }, "-y")

///|
/// The plate, grounded; a block at x, 40, 50; and a roller along x at y 60, z 50.
fn plate_and_block(x : Double) -> (Setting, Origin) {
  let part = (id : UInt64, name : String) => Part::{
    id,
    name,
    component: id,
    parent: 0,
    grounded: id == 1,
    transform: Mat::identity(),
  }
  let setting = {
    ..parts_only([part(1, "Plate"), part(2, "Block"), part(3, "Roller")]),
    frame: (_, o) => {
      match o.snap {
        FaceCenter(pick~, face=Some(name), ..) =>
          frame(
            pick,
            if name == "+z" {
              @values.vec3_z
            } else if name == "-z" {
              -@values.vec3_z
            } else {
              -@values.vec3_y
            },
            None,
          ).unwrap()
        CircleCenter(pick~, ..) => frame(pick, @values.vec3_x, None).unwrap()
        _ => raise NotCovered("no model")
      }
    },
    radius: o => {
      if o.snap is CircleCenter(..) {
        4.0
      } else {
        raise JointError::Invalid("no round face")
      }
    },
  }
  (setting, flat_face(2, { x: x + 10.0, y: 50, z: 50, }, "-z"))
}

///|
fn roller_side() -> Origin {
  Origin::new(
    3,
    CircleCenter(pick={ x: 0, y: 60, z: 50, }, face=None, end=None, x=None),
  )
}

///|
/// Where the point of a part that was at `p` is.
fn stands(
  made : Edited,
  setting : Setting,
  occurrence : UInt64,
  p : @values.Vec3,
) -> @values.Vec3 {
  setting.moved(made.placed.written).world(occurrence).point(p)
}

///|
fn is_at(p : @values.Vec3, x : Double, y : Double, z : Double) -> Bool {
  (p - { x, y, z, }).len() < 1.0e-6
}

///|
fn refused_with(act : () -> Edited raise JointError) -> String {
  try {
    ignore(act())
    ""
  } catch {
    e => e.message()
  }
}

///|
test "a mate closes the gap, and centres the faces only when asked" {
  let (s, bottom) = plate_and_block(130)
  let made = s.constrain(
    Assembly::empty(),
    7,
    NewConstraint::new(Mate, plate_top, bottom),
  )
  let corner : @values.Vec3 = { x: 130, y: 40, z: 50, }
  assert_true(is_at(stands(made, s, 2, corner), 130, 40, 10))
  assert_eq(made.placed.solution.dof.get(2), Some(3))
  assert_eq(made.placed.written.assembly.joints[0].name, "Mate1")
  let made = s.constrain(Assembly::empty(), 7, {
    ..NewConstraint::new(Mate, plate_top, bottom),
    center_faces: Some(true),
  })
  assert_true(is_at(stands(made, s, 2, corner), 40, 40, 10))
  assert_true(
    refused_with(() => {
      s.constrain(Assembly::empty(), 7, {
        ..NewConstraint::new(Flush, plate_top, bottom),
        center_faces: Some(true),
      })
    }).contains("two planar faces"),
  )
}

///|
test "a constraint's rule changes in place" {
  let (s, bottom) = plate_and_block(30)
  let made = s.constrain(
    Assembly::empty(),
    7,
    NewConstraint::new(Mate, plate_top, bottom),
  )
  let mut now = (s.moved(made.placed.written), made.placed.written.assembly)
  // The block's bottom and top, which way up it is.
  let step = (change : ConstraintChange, low : Double, high : Double) => {
    let made = now.0.edit_constraint(now.1, 7, change)
    now = (now.0.moved(made.placed.written), made.placed.written.assembly)
    let z = (h : Double) => now.0.world(2).point({ x: 30, y: 40, z: h, }).z
    let (a, b) = (z(50), z(70))
    assert_true((fmin(a, b) - low).abs() < 1.0e-6)
    assert_true((fmax(a, b) - high).abs() < 1.0e-6)
  }
  let none = ConstraintChange::none()
  step({ ..none, rule: Some(Distance), offset: Some("15"), }, 25, 45)
  // The gap carries over.
  step({ ..none, rule: Some(Flush), }, 5, 25)
  step({ ..none, offset: Some("0"), }, -10, 10)
  let j = now.1.joints[0]
  assert_true(j.kind is Planar && j.flip && j.constraint is Some(Flush))
  step({ ..none, flip: true, }, 10, 30)
  step({ ..none, rule: Some(Parallel), }, 10, 30)
  let j = now.1.joints[0]
  assert_true(j.kind is Parallel && j.constraint is Some(Parallel))
  assert_eq(j.name, "Mate1")
  // As a joint it is changed to a plain one.
  let made = now.0.edit(now.1, 7, { ..Change::none(), kind: Some(Planar), })
  assert_true(made.placed.written.assembly.joints[0].constraint is None)
  for
    refused in [
      ({ ..none, rule: Some(Insert), }, "insert needs two round edges"),
      (
        { ..none, rule: Some(Tangent), },
        "tangent needs a planar face and a round face",
      ),
      ({ ..none, rule: Some(Angle), }, "angle needs `angle`"),
    ] {
    assert_true(
      refused_with(() => now.0.edit_constraint(now.1, 7, refused.0)).contains(
        refused.1,
      ),
    )
  }
  assert_true(
    refused_with(() => {
      now.0.edit_constraint(made.placed.written.assembly, 7, none)
    }).contains("was made as a joint"),
  )
}

///|
test "a tangent keeps its gap over the radius" {
  let (s, _) = plate_and_block(30)
  // Given the round face first, the plane still goes to side a.
  let made = s.constrain(
    Assembly::empty(),
    7,
    NewConstraint::new(Tangent, roller_side(), plate_top),
  )
  let axis : @values.Vec3 = { x: 0, y: 60, z: 50, }
  let j = made.placed.written.assembly.joints[0]
  assert_true(j.kind is LineOnPlane && j.a == plate_top)
  assert_eq(j.exprs.offset, Some("0 mm"))
  assert_true((stands(made, s, 3, axis).z - 14).abs() < 1.0e-6)
  let now = s.moved(made.placed.written)
  let made = now.edit_constraint(made.placed.written.assembly, 7, {
    ..ConstraintChange::none(),
    offset: Some("2"),
  })
  assert_true((stands(made, now, 3, axis).z - 16).abs() < 1.0e-6)
  let now = now.moved(made.placed.written)
  let made = now.edit_constraint(made.placed.written.assembly, 7, {
    ..ConstraintChange::none(),
    rule: Some(Tangent),
  })
  assert_true((stands(made, now, 3, axis).z - 16).abs() < 1.0e-6)
}

///|
test "a rule takes only the references it can hold" {
  let (s, bottom) = plate_and_block(30)
  let point = Origin::new(2, Point(point=@values.vec3_zero, z=None, x=None))
  let refused = (rule : Constraint, a : Origin, b : Origin) => {
    refused_with(() => {
      s.constrain(Assembly::empty(), 7, NewConstraint::new(rule, a, b))
    })
  }
  assert_true(refused(Mate, plate_top, point).contains("two planar faces"))
  assert_true(refused(Insert, plate_top, bottom).contains("two round edges"))
  assert_true(refused(Distance, plate_top, bottom).contains("`offset`"))
  assert_true(refused(Angle, plate_top, bottom).contains("`angle`"))
  assert_true(refused(Center, plate_top, bottom).contains("between-faces"))
  for rule in [Constraint::Parallel, Perpendicular, Angle] {
    assert_true(
      refused(rule, plate_top, point).contains("a point has no direction"),
    )
  }
  assert_eq(constraints_fitting(plate_top, bottom), [
    Mate,
    Flush,
    Distance,
    Parallel,
    Perpendicular,
    Angle,
  ])
  assert_eq(constraints_fitting(roller_side(), point), [PointOnAxis])
  // Each leaves the freedom it should.
  for
    rule in [
      (Constraint::Parallel, bottom, 4),
      (Perpendicular, bottom, 5),
      (Angle, bottom, 5),
      (Distance, bottom, 3),
      (Distance, point, 5),
    ] {
    let made = s.constrain(Assembly::empty(), 7, {
      ..NewConstraint::new(rule.0, plate_front, rule.1),
      offset: Some("12"),
      angle: Some("30"),
    })
    assert_eq(made.placed.solution.dof.get(2), Some(rule.2))
    assert_true(made.placed.solution.conflicts.is_empty())
  }
}
