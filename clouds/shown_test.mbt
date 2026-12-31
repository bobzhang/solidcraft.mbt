// Ported from the tests in `crates/doc/src/point_cloud.rs` and `point_cloud_distribution_tests.rs`,
// without the histograms.

///|
/// A cloud from PLY text: points with their numbers, then segments and triangles.
fn shaped(
  points : Array[String],
  more : String,
  segments~ : Array[String] = [],
  triangles~ : Array[String] = [],
  on_segments~ : String = "",
) -> (@design.Design, @clouds.PointCloud) raise {
  let lines = (list : Array[String]) => list.map(s => "\{s}\n").join("")
  let design = empty()
  let c = @clouds.insert(
      design,
      @utf8.encode(
        "ply\nformat ascii 1.0\nelement vertex \{points.length()}\nproperty float x\nproperty float y\nproperty float z\n\{more}element edge \{segments.length()}\nproperty int vertex1\nproperty int vertex2\n\{on_segments}element face \{triangles.length()}\nproperty list uchar int vertex_indices\nend_header\n" +
        lines(points) +
        lines(segments) +
        lines(triangles.map(t => "3 \{t}")),
      ),
      "c.ply",
    ).cloud
  (design, c)
}

///|
fn range(property : String, lo : Double, hi : Double) -> @clouds.Filter {
  { property, keep: Range(lo, hi), }
}

///|
test "the ramp spans what is shown unless set" {
  let (design, c) = shaped(
    ["0 0 0 0", "1 0 0 10", "2 0 0 20"],
    "property float t\n",
    segments=["0 1"],
  )
  assert_eq(c.isolated_points(), 1)
  assert_eq(c.color_range(), None)
  let by = (filters : Array[@clouds.Filter]) => {
    @clouds.edit(design, c.id, color_by="t", filters~).color_range()
  }
  assert_eq(by([]), Some((0, 20)))
  assert_eq(by([range("t", 5, 50)]), Some((5, 20)))
  // Every filter counts: x from 0.2 to 0.4 keeps t from 2 to 4.
  let near = (a : (Double, Double)?, lo : Double, hi : Double) => {
    a is Some((x, y)) && (x - lo).abs() < 1.0e-6 && (y - hi).abs() < 1.0e-6
  }
  assert_true(near(by([range("x", 0.2, 0.4)]), 2, 4))
  // The point at x = 2 alone: one value, one unit wide.
  assert_eq(by([range("x", 1.9, 2.1)]), Some((19.5, 20.5)))
  // Nothing kept: the whole span, within the ranges on the property itself.
  assert_eq(by([range("x", 50, 60)]), Some((0, 20)))
  assert_eq(by([range("x", 50, 60), range("t", 5, 50)]), Some((5, 20)))
  let set = @clouds.edit(design, c.id, color_range=Some((1, 2)))
  assert_eq(set.color_range(), Some((1, 2)))
}

///|
test "points are coloured by the file, one colour or their height" {
  // Heights from 0 to 100 mm, and a stray point far above the rest.
  let points = Array::makei(101, i => "0 0 \{i} \{i} 7 9")
  points.push("0 0 1000 101 7 9")
  let (design, c) = shaped(
    points, "property uchar red\nproperty uchar green\nproperty uchar blue\n",
  )
  assert_eq(c.color_of(3, c.color_range()), (3, 7, 9))
  let c = @clouds.edit(design, c.id, color=Some({ r: 1, g: 0.5, b: 0, }))
  assert_eq(c.color_of(50, c.color_range()), (255, 128, 0))
  // The stray point doesn't stretch the automatic range: the 2nd and the 99th of 102 points.
  let c = @clouds.edit(design, c.id, color_by="height")
  assert_eq(c.heights(), Some((2, 99)))
  let r = c.color_range()
  assert_eq(c.color_of(0, r), @clouds.ramp(0))
  assert_eq(c.color_of(101, r), @clouds.ramp(1))
  assert_eq(c.color_of(50, r), @clouds.ramp(48.0 / 97.0))
  // A range of its own; moved up 100 mm, everything is above it.
  let c = @clouds.edit(design, c.id, color_range=Some((0, 50)))
  assert_eq(c.color_of(25, c.color_range()), @clouds.ramp(0.5))
  let c = @clouds.edit(design, c.id, matrix=[
    1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 100,
  ])
  assert_eq(c.color_of(0, c.color_range()), @clouds.ramp(1))
  assert_eq(@clouds.ramp(0), (40, 70, 200))
  assert_eq(@clouds.ramp(1), (230, 70, 50))
  assert_eq(@clouds.ramp(@double.not_a_number), (40, 70, 200))
  // Without colours of its own a cloud is plain.
  let (_, bare) = shaped(["0 0 0"], "")
  assert_eq(bare.color_of(0, None), (150, 161, 176))
}

///|
test "whole numbers have colours of a palette" {
  assert_eq(@clouds.label_color(0), (240, 140, 40))
  assert_eq(@clouds.label_color(13), (165, 75, 190))
  assert_eq(@clouds.label_color(-1), (150, 161, 176))
  assert_eq(@clouds.label_color(@double.not_a_number), (150, 161, 176))
  assert_eq(@clouds.label_color(1.0e300), (75, 150, 220))
}

///|
test "lines and triangles are cut where a filter crosses them" {
  let (design, c) = shaped(
    ["0 0 0 0", "10 0 0 10", "0 10 0 0", "50 0 0 5"],
    "property float t\n",
    segments=["0 1"],
    triangles=["0 1 2"],
  )
  let all = c.drawn()
  assert_eq(
    (all.dots.length(), all.lines.length(), all.triangles.length()),
    (3, 6, 9),
  )
  let cut = @clouds.edit(design, c.id, color_by="t", filters=[
    range("t", 2.5, 5),
  ]).drawn()
  // The dot has t = 5, the line runs from x = 2.5 to 5.
  assert_eq(floats(cut.dots), [50, 0, 0])
  assert_eq(floats(cut.lines), [2.5, 0, 0, 5, 0, 0])
  assert_eq(cut.line_colors, [40, 70, 200, 230, 70, 50])
  // The strip of the triangle between x = 2.5 and 5: two triangles, whose area is
  // (7.5² − 5²) / 2.
  assert_eq(cut.triangles.length(), 18)
  let p = floats(cut.triangles)
  let mut area = 0.0
  for i in 0..<2 {
    let at = (k : Int32, c : Int32) => p[i * 9 + k * 3 + c]
    area += ((at(1, 0) - at(0, 0)) * (at(2, 1) - at(0, 1)) -
      (at(1, 1) - at(0, 1)) * (at(2, 0) - at(0, 0))).abs() /
      2.0
  }
  assert_true((area - 15.625).abs() < 1.0e-5)
  // By values: what rounds to 3 is between 2.5 and 3.5.
  let (design, c) = shaped(
    ["0 0 0", "10 0 0"],
    "",
    segments=["0 1 3"],
    on_segments="property int role\n",
  )
  let gone = @clouds.edit(design, c.id, filters=[range("role", 4, 9)])
  assert_eq(gone.drawn().lines.length(), 0)
}
