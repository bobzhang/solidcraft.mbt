// The tests of `crates/feature-frames/src/sweep_member.rs`, but for those of `from_parts`, which only
// takes a record back into the kernel.

///|
const STOCK_PI : Double = 3.141592653589793

///|
let quarter : Double = STOCK_PI / 2.0

///|
fn at3(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
fn compound_path() -> Array[@frame.StockPiece] raise {
  [
    @frame.StockPiece::line(at3(100, -200, 0), at3(100, 0, 0)),
    @frame.StockPiece::arc(
      at3(100, 0, 0),
      at3(0, 100, 0),
      at3(0, 0, 0),
      at3(0, 0, 1),
      quarter,
    ),
    @frame.StockPiece::arc(
      at3(0, 100, 0),
      at3(-100, 100, 100),
      at3(0, 100, 100),
      at3(0, 1, 0),
      quarter,
    ),
    @frame.StockPiece::line(at3(-100, 100, 100), at3(-100, 100, 300)),
  ]
}

///|
fn near_to(actual : @values.Vec3, expected : @values.Vec3) -> Unit raise {
  if !(actual.dist(expected) < 1.0e-10) {
    fail("\{actual.x} \{actual.y} \{actual.z}")
  }
}

///|
fn refusal(f : () -> Unit raise @frame.PathRefusal) -> String {
  try f() catch {
    e => e.words()
  } noraise {
    _ => "taken"
  }
}

///|
test "traversal reverses drawn curves but does not sort picks" {
  let expected = compound_path()
  let path = expected.copy()
  path[0] = path[0].reversed()
  path[2] = path[2].reversed()
  let path = @frame.orient_stock(path)
  // the axis of an arc turned twice has zeros of the other sign, which count as equal
  assert_true(path == expected)
  let swapped = [path[0], path[2], path[1], path[3]]
  assert_eq(
    refusal(() => @frame.orient_stock(swapped) |> ignore),
    @frame.PathRefusal::Connection(1).words(),
  )
  let corner = [
    @frame.StockPiece::line(at3(0, 0, 0), at3(1, 0, 0)),
    @frame.StockPiece::line(at3(1, 0, 0), at3(1, 1, 0)),
  ]
  assert_eq(
    refusal(() => @frame.orient_stock(corner) |> ignore),
    @frame.PathRefusal::Tangency(1).words(),
  )
}

///|
test "compound terminal frames carry the section and its anchor" {
  let path = compound_path()
  let (start, end) = @frame.stock_terminal_planes(path, @values.vec2(3, 7), 0.0)
  near_to(start.origin, at3(103, -200, -7))
  near_to(start.x, at3(-1, 0, 0))
  near_to(start.y, at3(0, 0, 1))
  near_to(end.origin, at3(-107, 103, 300))
  near_to(end.x, at3(0, -1, 0))
  near_to(end.y, at3(1, 0, 0))
  near_to(start.x.cross(start.y), at3(0, 1, 0))
  near_to(end.x.cross(end.y), at3(0, 0, 1))
  let (start, end) = @frame.stock_terminal_planes(path, @values.vec2(0, 0), 0.0)
  near_to(start.origin, path[0].a)
  near_to(end.origin, path[3].b)
}

///|
test "reversing a compound path keeps its endpoints and terminal normals" {
  let path = @frame.orient_stock(compound_path().rev())
  let (start, end) = @frame.stock_terminal_planes(path, @values.vec2(0, 0), 0.0)
  near_to(start.origin, at3(-100, 100, 300))
  near_to(end.origin, at3(100, -200, 0))
  near_to(start.x.cross(start.y), at3(0, 0, -1))
  near_to(end.x.cross(end.y), at3(0, -1, 0))
}

///|
fn stock_rectangle(half_width : Double) -> @values.Region2 {
  let a = @values.vec2(-half_width, -2)
  let b = @values.vec2(half_width, -2)
  let c = @values.vec2(half_width, 2)
  let d = @values.vec2(-half_width, 2)
  {
    outer: {
      segs: [Line(a~, b~), Line(a=b, b=c), Line(a=c, b=d), Line(a=d, b=a)],
    },
    holes: [],
  }
}

///|
fn clearance(
  path : Array[@frame.StockPiece],
  region : @values.Region2,
  at : @values.Vec2,
  turn : Double,
) -> String {
  refusal(() => @frame.check_bend_clearance(path, region, at, turn))
}

///|
test "bend clearance accounts for the anchored section enclosure" {
  let path = compound_path()
  let zero = @values.vec2(0, 0)
  assert_eq(clearance(path, stock_rectangle(10), zero, 0.0), "taken")
  let bend = @frame.PathRefusal::Bend(1).words()
  assert_eq(clearance(path, stock_rectangle(101), zero, 0.0), bend)
  assert_eq(
    clearance(path, stock_rectangle(10), @values.vec2(-91, 0), 0.0),
    bend,
  )
}

///|
test "arc endpoint agreement uses the absolute join gap at large radii" {
  let radius = 1.0e6
  let a = at3(radius, 0, 0)
  let b = at3(0, radius, 0)
  let (zero, up) = (at3(0, 0, 0), at3(0, 0, 1))
  let bad = @frame.PathRefusal::Arc.words()
  let off = b + at3(0, 0.5, 0)
  assert_eq(
    refusal(() => {
      @frame.StockPiece::spatial_arc(a, off, zero, up, radius) |> ignore
    }),
    bad,
  )
  for off in [off, b + at3(0.5, 0, 0)] {
    assert_eq(
      refusal(() => @frame.StockPiece::arc(a, off, zero, up, quarter) |> ignore),
      bad,
    )
  }
  let arc = @frame.StockPiece::spatial_arc(a, b, zero, up, radius)
  @frame.orient_stock([arc, @frame.StockPiece::line(b, b - at3(100, 0, 0))])
  |> ignore
  let origin = @values.vec2(0, 0)
  let (_, end) = @frame.stock_terminal_planes([arc], origin, 0.0)
  near_to(end.origin, b)
  near_to(end.x.cross(end.y), at3(-1, 0, 0))
  let (_, end) = @frame.stock_terminal_planes([arc.reversed()], origin, 0.0)
  near_to(end.origin, a)
  near_to(end.x.cross(end.y), at3(0, -1, 0))
}

///|
test "round section clearance is independent of section rotation" {
  let path = [compound_path()[1]]
  let zero = @values.vec2(0, 0)
  let circle = (radius : Double) => {
    (
      {
        outer: {
          segs: [Arc(center=zero, radius~, start=0.0, sweep=2.0 * STOCK_PI)],
        },
        holes: [],
      } : @values.Region2)
  }
  for turn in [0.0, STOCK_PI / 4.0, quarter] {
    assert_eq(clearance(path, circle(80), zero, turn), "taken")
    assert_eq(
      clearance(path, circle(100), zero, turn),
      @frame.PathRefusal::Bend(0).words(),
    )
  }
}

///|
test "nonfinite circle and retained line data are refused" {
  let (o, x, y, z) = (at3(0, 0, 0), at3(1, 0, 0), at3(0, 1, 0), at3(0, 0, 1))
  let bad = @frame.PathRefusal::Arc.words()
  for value in [@double.not_a_number, @double.infinity, @double.neg_infinity] {
    assert_eq(
      refusal(() => @frame.StockPiece::spatial_arc(x, y, o, z, value) |> ignore),
      bad,
    )
    assert_eq(
      refusal(() => @frame.StockPiece::arc(x, y, o, z, value) |> ignore),
      bad,
    )
    assert_eq(
      refusal(() => {
        @frame.StockPiece::retained_line(o, x, (0.0, value)) |> ignore
      }),
      @frame.PathRefusal::Line.words(),
    )
    let path = compound_path()
    assert_eq(
      clearance(path, stock_rectangle(10), @values.vec2(value, 0), 0.0),
      @frame.PathRefusal::Frame.words(),
    )
  }
  assert_eq(
    refusal(() => {
      @frame.StockPiece::spatial_arc(x, y, o, at3(0, 0, 2), 1.0) |> ignore
    }),
    bad,
  )
}
