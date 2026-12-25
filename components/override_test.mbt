///|
test "a mass is given by hand and taken away" {
  let m = nested()
  let id = 20UL
  let refusal = (
    id : UInt64,
    mass : Double?,
    com : Array[Double]?,
    inertia : Array[Double]?,
    has_mass : Bool,
  ) => {
    refused(() => {
      @components.set_physical_override(m, id, mass, com?, inertia?, has_mass~)
    })
  }
  assert_eq(refusal(id, Some(5.0), Some([1.0, 2.0, 3.0]), None, true), "")
  debug_inspect(
    @components.physical_override(m, id),
    content=(
      #|Some(
      #|  {
      #|    "mass": Number(5, repr=Some("5")),
      #|    "com": Array(
      #|      [
      #|        Number(1, repr=Some("1")),
      #|        Number(2, repr=Some("2")),
      #|        Number(3, repr=Some("3")),
      #|      ],
      #|    ),
      #|  },
      #|)
    ),
  )
  debug_inspect(
    [
      refusal(0, Some(1.0), None, None, true),
      refusal(id, Some(0.0), None, None, true),
      refusal(id, Some(1.0), None, None, false),
      refusal(id, None, Some([0.0, 0.0, 0.0]), None, true),
      refusal(id, Some(1.0), None, Some([1.0, 1.0, 0.0, 0.0, 0.0, 0.0]), true),
    ],
    content=(
      #|[
      #|  "the root design is not a component: move its bodies into a component to give them a mass override",
      #|  "`mass` must be above 0 and at most 1000000000, and `com` and `inertia` usable numbers, with the inertia's first three above 0",
      #|  "this component has no closed body to work the inertia out from: give `inertia` too",
      #|  "give `mass` with `com` or `inertia`",
      #|  "`mass` must be above 0 and at most 1000000000, and `com` and `inertia` usable numbers, with the inertia's first three above 0",
      #|]
    ),
  )
  @components.set_physical_override(m, id, None, has_mass=true)
  assert_true(@components.physical_override(m, id) is None)
}

///|
test "bodies are left out of the mass and counted again" {
  let m = nested()
  let names = m.bodies().map(b => b.name)
  @components.count_in_mass(m, [names[0]], false)
  debug_inspect(
    m.design.root().get("massless_bodies"),
    content=(
      #|Some(Array([String("Body1")]))
    ),
  )
  debug_inspect(
    refused(() => @components.count_in_mass(m, ["Nope"], false)),
    content=(
      #|"no body `Nope`"
    ),
  )
  @components.count_in_mass(m, [names[0]], true)
  assert_true(m.design.root().get("massless_bodies") is None)
}
