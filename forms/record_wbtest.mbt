///|
/// A Form with everything that a file can keep of it.
fn full_definition() -> Definition raise {
  let base = Definition::of(
    Parameters::new("box", dimensions=(20, 20, 20), segments=(1, 1, 1)),
  )
  let cage = base.cage.with_creases([(0, 1)], [2], 1.5)
  {
    ..base,
    cage,
    placement: {
      origin: at(1, 2, 3),
      axes: (at(0, 1, 0), at(-1, 0, 0), at(0, 0, 1)),
    },
    result: Some(Solid),
    imported: Some(("a.blend", "Cube")),
    frozen: [3],
  }
}

///|
test "a Form read back from its file is the same" {
  let whole = full_definition()
  let plain = Definition::of(
    Parameters::new("box", dimensions=(20, 20, 20), segments=(1, 1, 1)),
  )
  let mirror = { ..plain, symmetry: Some(Symmetry::new(plain.cage, 0)), }
  let turn = @geom.CircularAxis::new(at(0, 0, 0), at(0, 0, 1), 2).unwrap()
  let circular = Symmetry::of(Circular(turn), []).rederive(plain.cage)
  for d in [whole, plain, mirror, { ..plain, symmetry: Some(circular), }] {
    let read = Definition::of_json(@json.parse(d.to_json().stringify()))
    assert_true(read == d)
    read.validate()
    assert_true(read.opened() == (d, None))
  }
  guard plain.to_json() is Object(fields) else { fail("no object") }
  assert_eq(fields.keys().to_array(), ["cage", "parameters"])
}

///|
test "a circular symmetry that is not the cage's own is turned off on opening" {
  let plain = Definition::of(
    Parameters::new("box", dimensions=(20, 20, 20), segments=(1, 1, 1)),
  )
  let turn = @geom.CircularAxis::new(at(0, 0, 0), at(0, 0, 1), 2).unwrap()
  let circular = Symmetry::of(Circular(turn), []).rederive(plain.cage)
  let own = {
    ..plain,
    symmetry: Some({ ..circular, partners: Array::makei(8, i => i), }),
  }
  assert_true(refusal(() => own.validate()) != "")
  let (opened, why) = own.opened()
  assert_true(opened == plain)
  assert_eq(
    why,
    Some(
      "its saved circular symmetry does not match its cage (control positions must repeat around the axis); symmetry was turned off",
    ),
  )
  // A mirror record is read by its partners alone, and a damaged one is left for the Form to report.
  let mirror = Symmetry::new(plain.cage, 0)
  let own = {
    ..plain,
    symmetry: Some({ ..mirror, partners: Array::makei(8, i => i), }),
  }
  assert_true(own.opened() == (own, None))
  let short = {
    ..plain,
    symmetry: Some({ ..circular, partners: Array::makei(7, i => i), }),
  }
  assert_true(short.opened() == (short, None))
  let why = refusal(() => short.validate())
  check(why.contains("invalid saved symmetry"), why)
}

///|
test "a damaged Form is refused in words" {
  let good = full_definition().to_json().stringify()
  let damaged = [
    good.replace(old="\"faces\"", new="\"sides\""),
    good.replace(old="\"origin\"", new="\"orig\""),
    good.replace(old="1.5", new="\"much\""),
    good.replace(old="\"solid\"", new="\"gas\""),
    good.replace(old="[3]", new="[3.5]"),
    good.replace(old="[3]", new="[-3]"),
    good.replace(old="[3]", new="[8]"),
    good.replace(old="\"kind\":\"box\"", new="\"kind\":\"bag\""),
    good.replace(old="\"vertex\":2", new="\"vertex\":2000000"),
    good.replace(old="\"edge\":[0,1]", new="\"edge\":[0,2147483647]"),
    good.replace(old="{\"imported\"", new="{\"hierarchy\":{},\"imported\""),
    good.replace(old="{\"imported\"", new="{\"other\":1,\"imported\""),
    "[]",
    "{}",
    "null",
    "{\"cage\":{\"points\":[],\"faces\":[]},\"parameters\":{}}",
  ]
  for i, text in damaged {
    let json = @json.parse(text)
    let why = refusal(() => {
      let d = Definition::of_json(json)
      d.validate()
      d.cage.validate()
    })
    check(why != "", "\{i}: \{text}")
  }
  let matched = @json.parse(
    good.replace(old="{\"imported\"", new="{\"matching\":{},\"imported\""),
  )
  assert_eq(
    refusal(() => Definition::of_json(matched) |> ignore),
    "a Form with a matched opening isn't built here yet",
  )
}
