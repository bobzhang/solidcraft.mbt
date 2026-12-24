// The original's tests of blends and sweeps by their definitions, from
// solidcore/crates/cad-values/src/brep/tests.rs. There the definitions are typed; here they
// are the JSON they are written as, and a fault is put into that.

///|
let nan : Double = 0.0 / 0.0

///|
/// `json` with `value` at `path`, a field or an index a step; without the field when
/// `value` is none.
fn put(json : Json, path : ArrayView[String], value : Json?) -> Json {
  match (json, path) {
    (_, []) => value.unwrap_or(Json::null())
    (Object(fields), [key, .. rest]) => {
      let fields = fields.copy()
      if rest.is_empty() && value is None {
        fields.remove(key)
      } else {
        fields[key] = put(fields.get(key).unwrap_or(Json::null()), rest, value)
      }
      Json::object(fields)
    }
    (Array(items), [key, .. rest]) =>
      Json::array(
        items.mapi((i, x) => {
          if i.to_string() == key {
            put(x, rest, value)
          } else {
            x
          }
        }),
      )
    _ => json
  }
}

///|
fn num(x : Double) -> Json? {
  Some(Json::number(x))
}

///|
fn a_map() -> ParameterMap {
  { a: (0, 0), b: (1, 1), swapped: false, }
}

///|
fn a_net(z : Double) -> NurbsSurface {
  {
    u_degree: 1,
    v_degree: 1,
    u_count: 2,
    v_count: 2,
    u_knots: [0, 0, 1, 1],
    v_knots: [0, 0, 1, 1],
    points: [p3(0, 0, z), p3(0, 1, z), p3(1, 0, z), p3(1, 1, z)],
    weights: None,
  }
}

///|
/// A small, structurally valid procedural blend definition (its numbers mean nothing).
fn a_blend(depth : Int32) -> BallBlend {
  let a_curve = (dim : UInt32) => {
    let c : NurbsCurve = {
      dim,
      points_3d: dim == 3,
      degree: 1,
      knots: [0, 0, 1, 1],
      points: [p3(0, 0, 0), p3(1, 0, 0)],
      weights: None,
    }
    c
  }
  let plane : Support = Nurbs(
    kind="Plane",
    form=a_net(0),
    revolution=None,
    plane=None,
  )
  {
    supports: (
      if depth > 1 {
        Blend({ definition: a_blend(depth - 1), net: a_net(0), })
      } else {
        plane
      },
      plane,
    ),
    sides: (1, 1),
    radius: Constant((1, 1)),
    order: 1,
    thumbweight: 0,
    leader: a_curve(3),
    seeds: (a_curve(2), a_curve(2)),
    bound: 1.0e-6,
    map: a_map(),
    chamfer: None,
  }
}

///|
fn blend_json(depth : Int32) -> Json {
  BlendDefinition::Procedural(a_blend(depth)).value().json()
}

///|
fn blend_sheet(definition : Json) -> Brep {
  labelled(Blend(definition~))
}

///|
test "a blend face is its definition on its net" {
  let b = blend_sheet(blend_json(3))
  assert_eq(refusal(() => b.validate()), None)
  assert_true(b.to_json().stringify().contains("\"kind\":\"blend\""))
  assert_eq(reread(b), b)
  let bare = without_form(b)
  assert_true(refusal(() => bare.validate()) is Some(_))
  let deep = blend_sheet(blend_json(4))
  assert_eq(
    refusal(() => deep.validate()),
    Some("blends nest at most 3 definitions deep"),
  )
  let damaged = blend_sheet(
    put(blend_json(3), ["procedural", "bound"], num(nan)),
  )
  assert_eq(
    refusal(() => damaged.validate()),
    Some("a definition's numbers are finite"),
  )
}

///|
test "a chamfer of setbacks is its kind and the edge" {
  let old = "{\"size\":{\"Distances\":[1.0,2.0]},\"wedge\":1.5}"
  let offsets = Chamfer::read(Value::of_json(parse_json(old)))
  assert_true(
    offsets is { size: Distances((1, 2)), wedge: 1.5, setbacks: false, },
  )
  assert_eq(offsets.value().json().stringify(), old)
  let d = {
    ..a_blend(1),
    order: 0,
    radius: Edge,
    chamfer: Some({ size: Chord(1.5), wedge: 0, setbacks: true, }),
  }
  assert_eq(refusal(() => d.check(1)), None)
  let text = d.value().json().stringify()
  assert_true(
    text.contains("\"radius\":\"Edge\"") &&
    text.contains("\"kind\":\"Setbacks\""),
  )
  assert_eq(
    BallBlend::read(Value::of_json(parse_json(text))).value().json().stringify(),
    text,
  )
  let wedged = {
    ..d,
    chamfer: Some({ size: Chord(1.5), wedge: 1.5, setbacks: true, }),
  }
  assert_eq(
    refusal(() => wedged.check(1)),
    Some("a chamfer of setbacks has no wedge: it is 0"),
  )
  let angled = {
    ..d,
    chamfer: Some({
      size: DistanceAngle(distance=1, angle=0.5),
      wedge: 0,
      setbacks: true,
    }),
  }
  assert_eq(
    refusal(() => angled.check(1)),
    Some("a chamfer of setbacks by a distance and an angle is not defined yet"),
  )
  let balled = { ..d, radius: Constant((1, 1)), }
  assert_true(refusal(() => balled.check(1)) is Some(_))
  let bare = { ..a_blend(1), radius: Edge, }
  assert_true(refusal(() => bare.check(1)) is Some(_))
}

///|
/// What a reader that knows only `kinds` says of `value`.
fn older(value : Value, kinds : Array[(String, Array[String])]) -> String {
  try {
    value.tagged("OlderSurface", kinds) |> ignore
    "read"
  } catch {
    e => e.to_string()
  }
}

///|
test "an older reader refuses a blend or sweep face by name" {
  let blend : Surface = Blend(definition=blend_json(1))
  assert_eq(
    older(blend.value(), [
      ("plane", ["origin", "u_axis", "v_axis"]),
      ("ball_patch", ["center", "radius"]),
    ]),
    "unknown variant `blend`, expected `plane` or `ball_patch`",
  )
  let sweep : Surface = Sweep(definition=sweep_json())
  assert_eq(
    older(sweep.value(), [("ball_patch", ["center", "radius"])]),
    "unknown variant `sweep`, expected `ball_patch`",
  )
}

///|
/// A screw-swept wall's definition: a straight profile across the axis, one turn in eight
/// spans, with a run-out law.
fn a_sweep() -> SweepDefinition {
  let quarter = @values.TAU / 16.0
  {
    profile: Spline(knots=[0, 0, 1, 1], points=[p3(5, 0, 0), p3(6, 0, 0.5)]),
    motion: {
      origin: p3(0, 0, 0),
      axis: p3(0, 0, 1),
      pitch: 1.5,
      law: Some({
        direction: p3(1, 0, 0),
        angles: [0, @values.TAU],
        offsets: [0, -0.5],
      }),
    },
    stations: Array::makei(9, i => i.to_double() * 2.0 * quarter),
    half_angles: Array::make(8, quarter),
    map: a_map(),
    bound: 1.0e-7,
    normal_offset: None,
  }
}

///|
fn sweep_json() -> Json {
  a_sweep().value().json()
}

///|
test "a sweep face is its definition on its net" {
  let b = labelled(Sweep(definition=sweep_json()))
  assert_eq(refusal(() => b.validate()), None)
  let text = b.to_json().stringify()
  assert_true(text.contains("\"kind\":\"sweep\""))
  assert_true(text.contains("\"kind\":\"screw\""))
  assert_eq(reread(b), b)
  let bare = without_form(b)
  assert_true(refusal(() => bare.validate()) is Some(_))
  let line : Curve = Line(start=p3(0, 0, 0), end=p3(1, 1, 1))
  let d = a_sweep()
  let swapped = d.stations.copy()
  swapped[1] = d.stations[2]
  swapped[2] = d.stations[1]
  let wide = d.half_angles.copy()
  wide[0] = 1
  let faults : Array[(SweepDefinition, String)] = [
    ({ ..d, bound: -1, }, "a sweep's bound"),
    ({ ..d, profile: line, }, "a sweep's profile is a spline"),
    (
      { ..d, stations: [0], half_angles: [], },
      "a sweep has two to MAX_STATIONS stations",
    ),
    ({ ..d, stations: swapped, }, "a sweep's stations ascend strictly"),
    (
      { ..d, half_angles: Array::make(7, 0.1), },
      "a sweep has one half angle per span",
    ),
    (
      { ..d, half_angles: wide, },
      "a sweep's spans turn more than nothing and at most an eighth of a turn",
    ),
    ({ ..d, motion: { ..d.motion, pitch: 0, }, }, "a screw's pitch is not zero"),
    (
      { ..d, motion: { ..d.motion, axis: p3(0, 0, 2), }, },
      "a sweep's axis is a unit vector",
    ),
    (
      {
        ..d,
        motion: {
          ..d.motion,
          law: Some({
            direction: p3(0, 0, 1),
            angles: [0, @values.TAU],
            offsets: [0, -0.5],
          }),
        },
      },
      "a radial law's direction is a unit vector square to the axis",
    ),
    (
      { ..d, map: { ..d.map, b: (1, 0), }, },
      "a sweep's map has non-zero scales",
    ),
  ]
  for fault in faults {
    let bad = labelled(Sweep(definition=fault.0.value().json()))
    assert_eq(refusal(() => bad.validate()), Some(fault.1))
  }
  let bad = labelled(
    Sweep(definition=put(sweep_json(), ["stations", "3"], num(nan))),
  )
  assert_eq(
    refusal(() => bad.validate()),
    Some("non-finite or excessive coordinate"),
  )
}

///|
fn offset_json() -> Json {
  BlendDefinition::Offset({
    base: a_net(0),
    distance: 0.5,
    bound: 1.0e-7,
    map: a_map(),
  })
  .value()
  .json()
}

///|
fn blend_offset_json(depth : Int32) -> Json {
  BlendDefinition::BlendOffset({
    blend: { definition: a_blend(depth), net: a_net(1), },
    distance: 0.5,
    net_bound: 1.0e-7,
  })
  .value()
  .json()
}

///|
/// The items a face's surface holds, as the record's budget counts them.
fn items_of(s : Surface) -> Int64 raise Invalid {
  let budget = Budget::input()
  check_surface(s, budget)
  budget.used()
}

///|
test "an offset face validates and round trips" {
  let b = blend_sheet(offset_json())
  assert_eq(b.version, VERSION)
  assert_eq(refusal(() => b.validate()), None)
  let text = b.to_json().stringify()
  assert_true(text.contains("\"offset\"") && text.contains("\"bound\""))
  assert_eq(reread(b), b)
  // One for the surface, then the base's 8 knots and 4 points.
  assert_eq(items_of(b.faces[0].surface), 13)
  let bare = without_form(b)
  assert_true(refusal(() => bare.validate()) is Some(_))
}

///|
test "a blend offset face validates and round trips" {
  let b = blend_sheet(blend_offset_json(3))
  assert_eq(refusal(() => b.validate()), None)
  let text = b.to_json().stringify()
  assert_true(
    text.contains("\"blend_offset\"") && text.contains("\"net_bound\""),
  )
  assert_eq(reread(b), b)
  // One for the surface; seven nets of 12 (three definitions with a plane each, the
  // innermost with two, a net each); three definitions of three curves of 6.
  assert_eq(items_of(b.faces[0].surface), 1 + 7 * 12 + 9 * 6)
  let bare = without_form(b)
  assert_true(refusal(() => bare.validate()) is Some(_))
}

///|
test "a version 4 record with an offset is refused" {
  let b = { ..blend_sheet(offset_json()), version: 4, }
  assert_eq(
    refusal(() => b.validate()),
    Some("an offset needs record version 5"),
  )
  let b = { ..blend_sheet(blend_offset_json(1)), version: 4, }
  assert_eq(
    refusal(() => b.validate()),
    Some("an offset of a blend by its definition needs record version 5"),
  )
}

///|
test "a malformed offset is refused typed" {
  let whole = Some(Json::number(3, repr="3"))
  let o = offset_json()
  let b = blend_offset_json(1)
  let cases = [
    (
      put(o, ["offset", "distance"], num(nan)),
      "a definition's numbers are finite",
    ),
    (put(o, ["offset", "bound"], num(nan)), "a definition's numbers are finite"),
    (
      put(o, ["offset", "bound"], num(1.0 / 0.0)),
      "a definition's numbers are finite",
    ),
    (
      put(o, ["offset", "map", "a", "1"], num(nan)),
      "a definition's numbers are finite",
    ),
    (
      put(o, ["offset", "base", "u_count"], whole),
      "a surface has u_count * v_count points",
    ),
    (
      put(b, ["blend_offset", "distance"], num(nan)),
      "an offset's distance is finite and not zero",
    ),
    (
      put(b, ["blend_offset", "distance"], num(0)),
      "an offset's distance is finite and not zero",
    ),
    (
      put(b, ["blend_offset", "net_bound"], num(-1.0e-9)),
      "a bound is finite and not negative",
    ),
    (blend_offset_json(4), "blends nest at most 3 definitions deep"),
    (
      put(b, ["blend_offset", "blend", "net", "u_count"], whole),
      "a surface has u_count * v_count points",
    ),
  ]
  for case in cases {
    let bad = blend_sheet(case.0)
    assert_eq(refusal(() => bad.validate()), Some(case.1))
  }
}

///|
test "an older reader refuses an offset by name" {
  let read = (json : Json) => {
    try {
      Value::of_json(json).variant(["procedural", "exact_round"]) |> ignore
      "read"
    } catch {
      e => e.to_string()
    }
  }
  assert_eq(
    read(offset_json()),
    "unknown variant `offset`, expected `procedural` or `exact_round`",
  )
  assert_eq(
    read(blend_offset_json(1)),
    "unknown variant `blend_offset`, expected `procedural` or `exact_round`",
  )
}

// Beyond the original's tests.

///|
/// `ExactRound`, which the original's tests leave out, with every optional part.
fn an_exact_round() -> ExactRound {
  let form = a_net(0)
  let at = p3(0, 0, 0)
  let x = p3(1, 0, 0)
  let y = p3(0, 1, 0)
  {
    class: "Chord",
    supports: (
      Nurbs(
        kind="Cone",
        form={ ..form, weights: Some([1, 1, 1, 1]), },
        revolution=Some({
          origin: at,
          x_axis: x,
          y_axis: y,
          radius: 2,
          semi_angle_deg: 30,
        }),
        plane=None,
      ),
      Nurbs(
        kind="Plane",
        form~,
        revolution=None,
        plane=Some({ origin: at, x_axis: x, y_axis: y, uv_scale: (1, -2), }),
      ),
    ),
    radius: 0,
    order: 0,
    leader: Some(a_blend(1).leader),
    inputs: {
      uv: ((0, 0.5), (0.25, 1)),
      offsets: (1, -1),
      centre: at,
      tol: 1.0e-6,
      ball_on_collapsed: false,
      radii_can_change: true,
    },
    chamfer: Some({
      size: DistanceAngle(distance=1, angle=0.5),
      wedge: 1.5,
      setbacks: false,
    }),
    leader_map: { a: 0, b: 1, along_v: true, },
    net_kind: "Plane",
  }
}

///|
test "an exact round is checked and round trips" {
  let r = an_exact_round()
  let b = blend_sheet(BlendDefinition::ExactRound(r).value().json())
  assert_eq(refusal(() => b.validate()), None)
  assert_eq(reread(b), b)
  let nested : Support = Blend({ definition: a_blend(1), net: a_net(0), })
  let faults = [
    ({ ..r, chamfer: None, }, "a chord keeps its chamfer's sizes"),
    ({ ..r, order: 1, }, "a chord's section is of order 0, with no ball"),
    ({ ..r, class: "Line", }, "the ball's radius is positive"),
    (
      { ..r, class: "Line", radius: 1, },
      "an exact round's section is the ball's circle",
    ),
    (
      { ..r, leader_map: { a: 0, b: 0, along_v: false, }, },
      "the leader's map is singular",
    ),
    (
      { ..r, supports: (r.supports.0, nested), },
      "an exact round's supports are faces",
    ),
    (
      { ..r, chamfer: Some({ size: Chord(1), wedge: 0, setbacks: true, }), },
      "an exact round's chamfer is of offsets: one of setbacks has no exact class yet",
    ),
  ]
  for fault in faults {
    assert_eq(refusal(() => fault.0.check()), Some(fault.1))
  }
}

///|
test "a radius law and a local wedge" {
  let d = a_blend(1)
  let law = { ..d, radius: Law(d.leader), }
  assert_eq(refusal(() => law.check(1)), None)
  assert_eq(law.items(), d.items() + 6)
  assert_true(BallBlend::read(law.value()).value() == law.value())
  let wedge = { ..d, order: 0, radius: EqualSetback, }
  let expected = Some("a local wedge needs a chamfer of two positive setbacks")
  assert_eq(refusal(() => wedge.check(1)), expected)
  let with_size = (a : Double) => {
    let size : ChamferSize = Distances((a, 2))
    { ..wedge, chamfer: Some({ size, wedge: 1.5, setbacks: false, }), }
  }
  assert_eq(refusal(() => with_size(1).check(1)), None)
  assert_eq(refusal(() => with_size(0).check(1)), expected)
}

///|
test "a normal screw source" {
  let d = a_sweep()
  let straight = {
    ..d,
    motion: { ..d.motion, law: None, },
    normal_offset: Some({
      points: (p3(5, 0, 0), p3(6, 0, 0.5)),
      parameters: (0, 1),
      distance: -0.25,
    }),
  }
  assert_eq(refusal(() => straight.check(Budget::input())), None)
  let b = labelled(Sweep(definition=straight.value().json()))
  assert_eq(reread(b), b)
  let tapered = { ..straight, motion: d.motion, }
  assert_eq(
    refusal(() => tapered.check(Budget::input())),
    Some("a normal screw source has no radial law"),
  )
}

///|
test "a definition is written in its one form" {
  // Whole numbers for floats, a field nobody knows, and nulls for what is not there: read,
  // and written as the original writes it.
  let loose = put(
    put(offset_json(), ["offset", "distance"], Some(Json::number(2, repr="2"))),
    ["offset", "later"],
    Some("x"),
  )
  let b = blend_sheet(loose)
  assert_eq(refusal(() => b.validate()), None)
  let strict = put(
    offset_json(),
    ["offset", "distance"],
    Some(Json::number(2, repr="2.0")),
  )
  assert_eq(b.to_json(), blend_sheet(strict).to_json())
  assert_eq(reread(b), blend_sheet(strict))
}

///|
test "a definition that is none is refused" {
  for
    json in [
      Json::null(),
      Json::object(Map([])),
      { "procedural": null },
      { "sheared": {} },
      "offset",
      { "offset": {} },
    ] {
    let b = blend_sheet(json)
    assert_true(refusal(() => b.validate()) is Some(_))
    let b = labelled(Sweep(definition=json))
    assert_true(refusal(() => b.validate()) is Some(_))
  }
}
