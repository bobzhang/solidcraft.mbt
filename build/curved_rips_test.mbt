// Sheets cut open along curved edges, as a cup's wall from its base. New in this port: the volumes
// are worked out by hand.

///|
fn cup_of(convert : String, more : String) -> @build.Model raise {
  @build.Model::open(
    @utf8.encode(
      (
        #|{"format":"solidcraft/99","name":"cup","units":"mm","next_id":30,"params":[],"features":[
        #|{"id":1,"name":"C1","type":"cylinder","suppressed":false,"base":[18,0,0],"axis":[0,0,1],"radius":"18","height":"45","operation":"new_body","body_names":["P"]},
        #|{"id":9,"name":"S9","type":"sheet_surface_convert","suppressed":false,"body":"P",CONVERT}MORE]}
      )
      .replace(old="CONVERT", new=convert)
      .replace(old="MORE", new=more),
    ),
  )
}

///|
/// A cup of radius 18 and height 45 whose panels are `cut` back where they meet, the wall's middle
/// at `middle`: the seam's gap of 2.5 is measured on the wall's face.
fn cup_holds(model : @build.Model, cut : Double, middle : Double) -> Unit raise {
  assert_true(model.features().all(f => f.reason() is None))
  guard! model.own_bodies() is [body]
  guard! body.shape.brep is Some(brep)
  let pi = 3.141592653589793
  let base = pi * (18.0 - cut) * (18.0 - cut)
  let wall = (45.0 - cut) * (2.0 * pi * middle - 2.5 * middle / 18.0)
  let volume = 2.5 * (base + wall)
  let m = @tess.measure(brep)
  assert_true((m.volume - volume).abs() < 1.0e-9 * volume)
}

///|
let unfolded_cup =
  #|,{"id":20,"name":"S20","type":"sheet_unfold","suppressed":false,"body":"P"}

///|
test "a cup's wall and base are parted along the circle they share" {
  let half = 2.5 / 2.0.sqrt()
  let inside = "\"skip\":[[18,1,45]]"
  cup_holds(cup_of(inside, ""), 2.5 + half, 16.75)
  cup_holds(cup_of(inside, unfolded_cup), 2.5 + half, 16.75)
  let outside = "\"skip\":[[18,1,45]],\"direction\":\"outside\""
  cup_holds(cup_of(outside, ""), half, 19.25)
  cup_holds(cup_of(outside, unfolded_cup), half, 19.25)
}

///|
test "a face left out by a point on its edge is refused" {
  let model = cup_of("\"skip\":[[18,18,45]]", "")
  guard! model.features()[1].reason() is Some(why)
  assert_true(why.contains("a face picked on an edge"))
}
