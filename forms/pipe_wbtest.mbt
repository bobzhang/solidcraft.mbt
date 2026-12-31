// Ported from crates/doc/src/forms.rs and the tests of pipes and extrusions in
// crates/engine/src/cmd/forms_prototype.rs and forms_prototype/extrude.rs.

///|
fn rim(extrude : ExtrudeSettings?, settings? : PipeSettings) -> Pipe {
  {
    source: Sketch(sketch=7, curves=["rim"]),
    settings: settings.unwrap_or(PipeSettings::new()),
    follow_path: true,
    extrude,
  }
}

///|
fn thick(diameter : Double) -> PipeSettings {
  { ..PipeSettings::new(), diameter, }
}

///|
/// Some closed cage that stands for what the curves make.
fn stand_in(size : Double) -> Cage raise FormError {
  Definition::of(Parameters::new("box", dimensions=(size, size, size))).cage
}

///|
test "a pipe is saved with its settings and an extrusion without" {
  let extrusion = rim(Some({ ..ExtrudeSettings::new(), distance: -4, }))
  let saved = extrusion.to_json()
  let expected : Json = {
    "source": { "kind": "sketch", "sketch": 7, "curves": ["rim"] },
    "follow_path": true,
    "generator": {
      "extrude": {
        "distance": -4,
        "symmetric": false,
        "segments": 16,
        "layers": 2,
        "corner_angle": 30,
        "caps": true,
      },
    },
  }
  assert_true(saved == expected)
  assert_true(Pipe::of_json(saved) == extrusion)
  let round = rim(None, settings=thick(2))
  let saved = round.to_json()
  let expected : Json = {
    "source": { "kind": "sketch", "sketch": 7, "curves": ["rim"] },
    "settings": {
      "diameter": 2,
      "section_density": 1,
      "path_samples": 3,
      "overrides": {},
    },
    "follow_path": true,
  }
  assert_true(saved == expected)
  assert_true(Pipe::of_json(saved) == round)
  let source : Json = { "kind": "sketch", "sketch": 7, "curves": ["rim"] }
  // The settings may be left out of an extrusion alone, and are kept where they are there.
  let both : Json = {
    "source": source,
    "settings": { "diameter": 2 },
    "follow_path": true,
    "generator": { "extrude": { "distance": -4 } },
  }
  assert_true(Pipe::of_json(both) == { ..extrusion, settings: round.settings, })
  let own : Map[String, SegmentOverride] = Map([
    ("b", { diameter: Some(3.0), samples: None, }),
    ("a", { diameter: None, samples: Some(4), }),
  ])
  let some = rim(None, settings={ ..thick(2), overrides: own, })
  assert_true(Pipe::of_json(some.to_json()) == some)
  let edges : Pipe = {
    ..round,
    source: Edges(body="Body", edges=[
      { name: "e1", pick: at(1, 2, 3), },
      { name: "e2", pick: at(0, 0, 0.5), },
    ]),
    follow_path: false,
  }
  assert_true(Pipe::of_json(edges.to_json()) == edges)
}

///|
test "a damaged source of a Form is refused in words" {
  let extrusion = rim(Some(ExtrudeSettings::new())).to_json().stringify()
  let pipe = rim(None).to_json().stringify()
  let edges = {
      ..rim(None),
      source: Edges(body="Body", edges=[{ name: "e1", pick: at(1, 2, 3), }]),
    }
    .to_json()
    .stringify()
  let damaged = [
    "[]",
    "{}",
    "null",
    "{\"source\":{\"kind\":\"sketch\",\"sketch\":7,\"curves\":[\"rim\"]},\"follow_path\":true}",
    pipe.replace(old="{\"source\"", new="{\"spacing\":1,\"source\""),
    pipe.replace(old="\"follow_path\"", new="\"follow\""),
    pipe.replace(old="true", new="1"),
    pipe.replace(old="\"sketch\":7", new="\"sketch\":-7"),
    pipe.replace(old="\"sketch\":7", new="\"sketch\":7.5"),
    pipe.replace(old="\"sketch\":7", new="\"sketch\":1e300"),
    pipe.replace(old="\"sketch\":7", new="\"sketch\":0"),
    pipe.replace(old="[\"rim\"]", new="[]"),
    pipe.replace(old="[\"rim\"]", new="[\"\"]"),
    pipe.replace(old="[\"rim\"]", new="[1]"),
    pipe.replace(old="[\"rim\"]", new="[\"rim\",\"rim\"]"),
    pipe.replace(old="\"kind\":\"sketch\"", new="\"kind\":\"mesh\""),
    pipe.replace(old="\"path_samples\":3", new="\"path_samples\":21"),
    pipe.replace(old="\"path_samples\":3", new="\"path_samples\":2.5"),
    pipe.replace(old="\"diameter\":10", new="\"diameter\":0"),
    pipe.replace(old="\"section_density\":1", new="\"section_density\":13"),
    pipe.replace(old="{}", new="{\"a\":{\"samples\":21}}"),
    pipe.replace(old="{}", new="{\"a\":{\"diameter\":0.01}}"),
    pipe.replace(old="{}", new="{\"\":{}}"),
    pipe.replace(old="{}", new="{\"a\":{\"width\":1}}"),
    pipe.replace(old="{}", new="[]"),
    extrusion.replace(old="\"extrude\"", new="\"revolve\""),
    extrusion.replace(old="\"segments\":16", new="\"segments\":2"),
    extrusion.replace(old="\"segments\":16", new="\"segments\":1e12"),
    extrusion.replace(old="\"distance\":20", new="\"distance\":0"),
    extrusion.replace(old="\"caps\"", new="\"cap\""),
    edges.replace(old="\"e1\"", new="\"\""),
    edges.replace(old="[1,2,3]", new="[1,2]"),
    edges.replace(old="[1,2,3]", new="[1,2,1e300]"),
    edges.replace(old="\"Body\"", new="7"),
  ]
  for i, text in damaged {
    let json = @json.parse(text)
    check(refusal(() => Pipe::of_json(json).validate()) != "", "\{i}: \{text}")
  }
}

///|
test "too many curves are refused before anything is made of them" {
  let many = Array::makei(129, i => "c\{i}")
  let source : PipeSource = Sketch(sketch=1, curves=many)
  assert_true(
    refusal(() => source.validate()).contains("at most 128 sketch curves"),
  )
  Sketch(sketch=1, curves=many[:128].to_owned()).validate()
  let edges = many.map(name => { name, pick: at(0, 0, 0), })
  let source : PipeSource = Edges(body="Body", edges~)
  assert_true(refusal(() => source.validate()).contains("at most 128 edges"))
}

///|
test "a source is the same wherever the points on its edges are" {
  let source = (x : Double, name : String) => {
    PipeSource::Edges(body="Body", edges=[{ name, pick: at(x, 0, 0), }])
  }
  assert_true(source(1, "a").same(source(2, "a")))
  assert_false(source(1, "a").same(source(1, "b")))
  let moved = source(1, "a").moved(@geom.Matrix::translation_of(at(1, 0, 0)))
  assert_true(moved == source(2, "a"))
}

///|
test "a Form follows its curves until its cage is edited" {
  let form = Form::new(
    Definition::of_pipe(
      rim(None, settings=thick(2)),
      stand_in(2),
      Placement::new(),
      2,
    ),
  )
  let follows = () => form.definition.pipe is Some({ follow_path: true, .. })
  assert_true(follows())
  form.transform(@geom.Matrix::translation_of(at(0, 0, 3)))
  assert_true(follows())
  let place = form.definition.placement
  form.set_points([0], [form.points()[0] + at(0, 0, 1)])
  assert_false(follows())
  form.step_history(false)
  assert_true(follows())
  form.step_history(true)
  let request = (diameter : Double, regenerate : Bool) => {
    form.adopt_pipe(
      rim(None, settings=thick(diameter)),
      () => stand_in(diameter),
      Placement::new(),
      diameter,
      regenerate~,
    )
  }
  check_unchanged(
    form,
    "changing a sculpted pipe requires explicit regeneration from its path",
    () => request(3, false),
  )
  // The same request as before is no change.
  let before = form.state()
  request(2, false)
  assert_true(form.state() == before)
  request(3, true)
  assert_true(follows() && form.definition.cage == stand_in(3))
  // It stays where the Form was moved to.
  assert_true(form.definition.placement == place)
  assert_true(Definition::of_json(form.definition.to_json()) == form.definition)
  form.step_history(false)
  assert_true(form.state().0 == before.0)
  let why = refusal(() => {
    form.set_parameters(Parameters::new("box"), 0.1, _ => {
      (at(0, 0, 0), at(1, 1, 1))
    })
  })
  assert_eq(why, "use Pipe settings to regenerate its source path")
}

///|
test "frozen points hold a Form made anew from the same curves" {
  let form = Form::new(
    Definition::of_pipe(rim(None), stand_in(10), Placement::new(), 10),
  )
  form.freeze(Some({ vertices: [0], edges: [], faces: [], }), true)
  assert_true(form.definition.pipe is Some({ follow_path: false, .. }))
  let request = (pipe : Pipe, size : Double) => {
    form.adopt_pipe(
      pipe,
      () => stand_in(size),
      Placement::new(),
      size,
      regenerate=true,
    )
  }
  let before = form.state()
  let why = refusal(() => request(rim(None), 12))
  assert_true(why.contains("would move frozen points"))
  assert_true(form.state() == before)
  // Nothing moves: the point stays frozen, and the Form doesn't follow the curves.
  request(rim(None), 10)
  assert_true(form.definition.frozen == [0])
  assert_true(form.definition.pipe is Some({ follow_path: false, .. }))
  // Other curves make another Form.
  request({ ..rim(None), source: Sketch(sketch=7, curves=["other"]), }, 12)
  assert_true(form.definition.frozen.is_empty())
  assert_true(form.definition.pipe is Some({ follow_path: true, .. }))
}
