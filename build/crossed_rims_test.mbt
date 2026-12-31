// The word on a later step that works along a rim several steps lie flush with, where SolidCraft may
// leave the rim's vertex at another place.

///|
/// What each step of a model says, and why one can't be made.
fn all_said(model : @build.Model) -> Array[String] {
  let out = []
  for i, f in model.features() {
    if f.reason() is Some(why) {
      out.push("\{i + 1}: \{why}")
    }
    for note in f.notes {
      out.push("\{i + 1}: \{note}")
    }
  }
  out
}

///|
/// A cylinder.
let can = "{\"id\":1,\"name\":\"C\",\"type\":\"cylinder\",\"base\":[0,0,0],\"axis\":[0,0,1],\"radius\":\"5\",\"height\":\"10\",\"operation\":\"new_body\",\"body_names\":[\"Can\"]}"

///|
/// A box that is cut, flush with the cylinder's top over half of it, and takes nothing.
let flush = "{\"id\":2,\"name\":\"B\",\"type\":\"box\",\"corner\":[1,-10,10],\"length\":\"10\",\"width\":\"20\",\"height\":\"5\",\"operation\":\"cut\",\"targets\":[\"Can\"]}"

///|
let plane_on_rim = "{\"id\":3,\"name\":\"P\",\"type\":\"construction_plane\",\"plane\":{\"type\":\"along_path\",\"path\":{\"type\":\"edge\",\"at\":[-5,0,10]},\"t\":\"0.3\"}}"

///|
let ruled_on_rim = "{\"id\":4,\"name\":\"R\",\"type\":\"surface_ruled\",\"body\":\"Can\",\"edges\":[[-5,0,10]],\"distance\":\"2\",\"face\":[-3,0,10],\"body_names\":[\"Wall\"],\"stays_surface\":true}"

///|
const NOTHING_CUT : String = "2: the cut removes no material; check that the box overlaps a body"

///|
const OTHER_END : String = "SolidCraft may end this edge at another point; check it"

///|
test "a plane and a ruled surface on a rim another body lay flush with" {
  let clear = flush.replace(old="[1,-10,10]", new="[1,-10,11]")
  let steps = [plane_on_rim, ruled_on_rim]
  let of = (tool : String) => {
    all_said(@build.Model::open(design([can, tool, ..steps])))
  }
  let clear_of_it = of(clear)
  let on_it = of(flush)
  @debug.assert_eq(clear_of_it, [NOTHING_CUT])
  @debug.assert_eq(on_it, [NOTHING_CUT, "3: \{OTHER_END}", "4: \{OTHER_END}"])
  // Built again after another, each says the same.
  @debug.assert_eq(of(clear), clear_of_it)
  @debug.assert_eq(of(flush), on_it)
}

///|
test "a design open beside another keeps its rims to itself" {
  let doubtful = @build.Model::open(design([can, flush, plane_on_rim]))
  let plain = @build.Model::open(design([can, plane_on_rim]))
  @debug.assert_eq(all_said(plain), [])
  @debug.assert_eq(all_said(doubtful), [NOTHING_CUT, "3: \{OTHER_END}"])
}
