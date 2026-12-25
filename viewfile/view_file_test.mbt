// After the tests of crates/engine/src/cmd/view_dxf.rs: the file is read back.

///|
fn opened(rest : String) -> @build.Model raise {
  @build.Model::of(
    @design.Design::open(
      @utf8.encode(
        "{\"format\":\"solidcraft/99\",\"name\":\"t\",\"units\":\"mm\",\"next_id\":100,\"params\":[],\{rest}}",
      ),
    ),
  )
}

///|
/// The view of all bodies of a design from `right` and `up`, and what its file draws.
fn viewed(
  steps : Array[String],
  right : (Double, Double, Double),
  up : (Double, Double, Double),
  hidden~ : Bool,
) -> (@viewfile.ViewFile, Array[@dxf.Geom]) raise {
  let model = opened("\"features\":[\{steps.join(",")}]")
  let made = @viewfile.view_file(
    model,
    model.bodies().map(b => b.name),
    @values.vec3(right.0, right.1, right.2),
    @values.vec3(up.0, up.1, up.2),
    origin=@values.vec3(0.0, 0.0, 0.0),
    hidden~,
  )
  let read = @dxf.read(made.dxf)
  assert_eq(read.left_out, [])
  (made, read.geoms)
}

///|
fn view_box(
  id : Int32,
  corner : (Int32, Int32, Int32),
  size : (Int32, Int32, Int32),
) -> String {
  "{\"id\":\{id},\"name\":\"Box\{id}\",\"type\":\"box\",\"corner\":[\{corner.0},\{corner.1},\{corner.2}],\"length\":\"\{size.0}\",\"width\":\"\{size.1}\",\"height\":\"\{size.2}\",\"operation\":\"new_body\",\"body_names\":[\"B\{id}\"]}"
}

///|
let view_hole : String = "{\"id\":5,\"name\":\"Hole\",\"type\":\"cylinder\",\"base\":[10,12,-1],\"axis\":[0,0,1],\"radius\":\"3\",\"height\":\"20\",\"operation\":\"cut\"}"

///|
/// The round ones of what a file draws: centre and radius.
fn rounds(geoms : Array[@dxf.Geom]) -> Array[(Double, Double, Double)] {
  let near = (x : Double) => (x * 1.0e6).round() / 1.0e6
  geoms.filter_map(g => {
    match g {
      Circle(c, r) => Some((near(c.x), near(c.y), near(r)))
      _ => None
    }
  })
}

///|
test "a hole is a circle from above and two dashed lines from the side" {
  let steps = [view_box(1, (0, 0, 0), (40, 30, 10)), view_hole]
  let (top, drawn) = viewed(steps, (1, 0, 0), (0, 1, 0), hidden=true)
  assert_eq((top.seen, top.behind, top.exact), (5, 0, true))
  assert_eq(top.size, (40, 30))
  assert_eq(rounds(drawn), [(10, 12, 3)])
  let (front, _) = viewed(steps, (1, 0, 0), (0, 0, 1), hidden=true)
  assert_eq((front.seen, front.behind), (4, 2))
  assert_eq(front.size, (40, 10))
  assert_true(front.dxf.contains("HIDDEN"))
  let (plain, _) = viewed(steps, (1, 0, 0), (0, 0, 1), hidden=false)
  assert_eq((plain.seen, plain.behind), (4, 0))
  assert_true(!plain.dxf.contains("HIDDEN"))
}

///|
test "a sphere is a circle from everywhere" {
  let ball = "{\"id\":1,\"name\":\"Ball\",\"type\":\"sphere\",\"center\":[1,2,3],\"radius\":\"5\",\"operation\":\"new_body\",\"body_names\":[\"B\"]}"
  let (top, drawn) = viewed([ball], (1, 0, 0), (0, 1, 0), hidden=false)
  assert_eq(rounds(drawn), [(1, 2, 5)])
  assert_true((top.size.0 - 10).abs() < 1.0e-9)
  let (slant, _) = viewed([ball], (1, 1, 0), (-1, 1, 2), hidden=false)
  assert_true((slant.size.0 - 10).abs() < 0.02)
  assert_true((slant.size.1 - 10).abs() < 0.02)
}

///|
test "a body behind another is dashed, or not there" {
  // Looked at along y, the small box is behind the large one but for its top.
  let steps = [
    view_box(1, (0, 0, 0), (40, 10, 20)),
    view_box(2, (10, 30, 5), (12, 8, 25)),
  ]
  let (all, _) = viewed(steps, (1, 0, 0), (0, 0, 1), hidden=true)
  // The top of it: three lines. The rest of its sides and its bottom: three.
  assert_eq((all.seen, all.behind), (7, 3))
  assert_eq(all.size, (40, 30))
  let (plain, drawn) = viewed(steps, (1, 0, 0), (0, 0, 1), hidden=false)
  assert_eq((plain.seen, plain.behind), (7, 0))
  let mut length = 0.0
  for g in drawn {
    guard g is Line(a, b) else { fail("not a line") }
    length += ((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y)).sqrt()
  }
  assert_true((length - (120 + 12 + 2 * 10)).abs() < 1.0e-6)
}

///|
test "a view without a direction or bodies is refused" {
  let model = opened("\"features\":[\{view_box(1, (0, 0, 0), (4, 3, 1))}]")
  let why = (names : Array[String], right : @values.Vec3, up : @values.Vec3) => {
    try {
      ignore(
        @viewfile.view_file(
          model,
          names,
          right,
          up,
          origin=@values.vec3(0.0, 0.0, 0.0),
          hidden=false,
        ),
      )
      ""
    } catch {
      @viewfile.Refused(why) => why
    }
  }
  let (x, y, none) = (
    @values.vec3(1.0, 0.0, 0.0),
    @values.vec3(0.0, 1.0, 0.0),
    @values.vec3(0.0, 0.0, 0.0),
  )
  assert_eq(why(["B1"], x, x), "the view has no direction")
  assert_eq(why(["B1"], none, y), "the view has no direction")
  assert_eq(why([], x, y), "no body is visible")
  assert_eq(why(["no such"], x, y), "nothing is seen in this view")
}
