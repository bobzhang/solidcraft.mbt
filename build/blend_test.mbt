// Blends and scales against SolidCraft 0.70.0: what it says and the numbers it gives for the
// same designs.

///|
fn all_built(features : Array[String]) -> @build.Model raise {
  let model = @build.Model::open(design(features))
  for i in 0..<features.length() {
    made(model, i)
  }
  model
}

///|
fn measured(
  model : @build.Model,
  name : String,
  volume : Double,
  area : Double,
  counts_ : (Int32, Int32, Int32),
) -> Unit raise {
  let found = body(model, name)
  guard found.shape.brep is Some(brep) else { fail("no record") }
  let (v, a) = @boolean.measure(brep)
  if (v - volume).abs() > 1.0e-7 * volume || (a - area).abs() > 1.0e-7 * area {
    fail("\{name}: \{v} \{a}, not \{volume} \{area}")
  }
  assert_eq(counts(found), counts_)
}

///|
fn blend(id : Int32, kind : String, size : String, edges : String) -> String {
  "{\"id\":\{id},\"name\":\"\{kind}\{id}\",\"type\":\"\{kind}\",\{size},\{edges}}"
}

///|
test "an edge whose faces meet tangentially has nothing to round" {
  let block = box(1, "0,0,0", "27 22 8", "new_body")
  let round = blend(
    2, "fillet", "\"radius\":\"1\"", "\"edges\":[[13.5,0,8]],\"edge_names\":[\"F1:+z|F1:-y\"]",
  )
  // fuzz f2059: alone it is refused
  let alone = @build.Model::open(
    design([
      block,
      round,
      blend(
        3, "fillet", "\"radius\":\"5\"", "\"edges\":[[13.5,0,7]],\"edge_names\":[\"F1:-y|F2:blend(F1:+z|F1:-y)\"]",
      ),
    ]),
  )
  assert_eq(
    alone.features()[2].reason(),
    Some(
      "invalid input: the edge at (13.500, 0.000, 7.000) is smooth: its faces meet tangentially, so there is nothing to round",
    ),
  )
  // among others it is left out
  let model = all_built([
    block,
    round,
    blend(
      3, "chamfer", "\"distance\":\"1\"", "\"edges\":[[13.5,0,7],[13.5,22,0]],\"edge_names\":[\"F1:-y|F2:blend(F1:+z|F1:-y)\",\"F1:+y|F1:-z\"]",
    ),
  ])
  assert_eq(model.features()[2].notes, [
    "1 edge skipped: its faces meet tangentially, so there is nothing to blend (the edge at (13.5, 0, 7))",
  ])
  let pi = @values.TAU / 2.0
  guard body(model, "Body1").shape.brep is Some(brep) else { fail("no block") }
  let (volume, _) = @boolean.measure(brep)
  assert_true(
    (volume - (27.0 * 22.0 * 8.0 - 27.0 * (1.0 - pi / 4.0) - 27.0 * 0.5)).abs() <
    1.0e-7,
  )
}

///|
test "a round on a scaled body has the radius asked for" {
  // fuzz f1059
  let scale = "{\"id\":2,\"name\":\"Scale\",\"type\":\"scale\",\"bodies\":[\"Body1\"],\"factor\":\"0.5\",\"origin\":[0,0,0]}"
  let model = all_built([
    box(1, "0,0,0", "50 38 15", "new_body"),
    scale,
    blend(
      3, "fillet", "\"radius\":\"0.5\"", "\"edges\":[[12.5,19,7.5],[12.5,19,0]],\"edge_names\":[\"F1:+y|F1:+z\",\"F1:+y|F1:-z\"]",
    ),
  ])
  measured(model, "Body1", 3559.81747704, 1599.05530633, (8, 18, 12))
}

///|
test "copies that stay apart when joined are bodies of their own" {
  let two = [
    box(1, "0,0,0", "5 5 5", "new_body"),
    box(2, "20,0,0", "3 3 3", "new_body"),
  ]
  let row = (more : String, spacing : String) => {
    "{\"id\":3,\"name\":\"Row\",\"type\":\"pattern\",\"features\":[],\"bodies\":[\"Body1\",\"Body2\"],\"join\":true,\"pattern\":{\"type\":\"rectangular\",\"dir1\":[1,0,0],\"count1\":\"2\",\"spacing1\":\"\{spacing}\"}\{more}}"
  }
  let model = all_built([..two, row("", "40")])
  assert_eq(model.bodies().map(b => b.name), [
    "Body1", "Body1 (2)", "Body1 (3)", "Body1 (4)",
  ])
  measured(model, "Body1", 125.0, 150.0, (6, 12, 8))
  measured(model, "Body1 (2)", 125.0, 150.0, (6, 12, 8))
  measured(model, "Body1 (3)", 27.0, 54.0, (6, 12, 8))
  let named = all_built(
    [..two, row(",\"body_names\":[\"P\",\"Q\",\"R\"]", "40")],
  )
  assert_eq(named.bodies().map(b => b.name), ["Body1", "P", "Q", "R"])
  // One copy touches the other body.
  let touching = all_built([..two, row("", "18")])
  assert_eq(touching.bodies().map(b => b.name), [
    "Body1", "Body1 (2)", "Body1 (3)",
  ])
}

///|
test "a copied pattern of bodies copies all of them" {
  let row = "{\"id\":2,\"name\":\"Row\",\"type\":\"pattern\",\"features\":[],\"bodies\":[\"Body1\"],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[1,0,0],\"count1\":\"2\",\"spacing1\":\"20\"}}"
  let again = (more : String) => {
    "{\"id\":3,\"name\":\"Again\",\"type\":\"pattern\",\"features\":[2],\"pattern\":{\"type\":\"rectangular\",\"dir1\":[0,1,0],\"count1\":\"2\",\"spacing1\":\"8\"}\{more}}"
  }
  let block = box(1, "0,0,0", "10 10 10", "new_body")
  let model = all_built([block, row, again("")])
  assert_eq(model.bodies().map(b => b.name), [
    "Body1", "Body1 (2)", "Body1 (3)", "Body1 (2) (2)",
  ])
  measured(model, "Body1 (2) (2)", 1000.0, 600.0, (6, 12, 8))
  let joined = all_built([block, row, again(",\"join\":true")])
  assert_eq(joined.bodies().map(b => b.name), ["Body1", "Body1 (2)"])
  measured(joined, "Body1 (2)", 1800.0, 920.0, (6, 12, 8))
}
