// New in this port, not ported: blends of two straight edges with a slight turn between them. The
// numbers are SolidCraft's app's for the same designs.

///|
/// A block 8 high over the outline (0, 0), (10, y), (20, 0), (20, 12), (0, 12).
fn bent_block(y : Double) -> @brep.Brep raise {
  let points = [
    v2(0.0, 0.0),
    v2(10.0, y),
    v2(20.0, 0.0),
    v2(20.0, 12.0),
    v2(0.0, 12.0),
  ]
  @extrude.extrude_region(
    { origin: v3(0.0, 0.0, 0.0), x: v3(1.0, 0.0, 0.0), y: v3(0.0, 1.0, 0.0), },
    { outer: @values.Loop2::polygon(points), holes: [], },
    0.0,
    8.0,
  ).brep
}

///|
test "blends of two straight edges with a slight turn part along a mitre" {
  let radians = 3.141592653589793 / 180.0
  for
    row in [
      (
        0.01, 1.0, 1915.6381496029, 982.969270025, 1909.9301863132, 979.266818396,
      ),
      (0.1, 1.0, 1915.0098249706, 982.812246189, 1909.3018595292, 979.109793164),
      (1.0, 1.0, 1908.72577, 981.24697, 1903.01759, 977.54437),
      (1.0, -1.0, 1922.68983, 984.73798, 1916.98165, 981.03539),
      (1.9, 1.0, 1902.43801, 979.69015, 1896.72926, 975.98719),
      (1.9, -1.0, 1928.97674, 986.32483, 1923.26799, 982.62187),
    ] {
    let (turn, bend, v, a, v2_, a2) = row
    let y = bend * 5.0 * @det.tan(turn * radians)
    let body = bent_block(y)
    let picks = EdgePicks::at([v3(5.0, y / 2.0, 8.0), v3(15.0, y / 2.0, 8.0)])
    let round = fillet(body, picks, 1.0).body
    measures("round \{turn} \{bend}", round, v, a, 1.0e-8)
    let flat = chamfer(body, picks, 1.0).body
    measures("chamfer \{turn} \{bend}", flat, v2_, a2, 1.0e-8)
    assert_eq(round.faces.length(), 9)
    ignore(fillet(body, picks, 1.0, style=Curvature))
  }
}

///|
test "a turn slighter than was asked of the app is not covered" {
  let picks = EdgePicks::at([v3(5.0, 0.0002, 8.0), v3(15.0, 0.0002, 8.0)])
  let made = Some(fillet(bent_block(0.0004), picks, 1.0)) catch {
    NotCovered(_) => None
    e => raise e
  }
  assert_true(made is None)
}

///|
/// A slab over two arcs and the straight sides between them, 1e-5 off tangent, with a post on each
/// arc's own cylinder. Its volume and area after the round are the original's app's (f481890).
/// About some vertices the sliver between side and arc counts more than the check allows, so it
/// mustn't matter which vertex the record has first.
test "a round along a side a hair off tangent, whichever vertex comes first" {
  let r = 13.799999999996377
  let hair = 9.999999999619312e-6
  let off = @det.atan2(hair, r)
  let a = v2(-hair, r)
  let b = v2(-hair, -r)
  let c = v2(43.3 + hair, -r)
  let d = v2(43.3 - hair, r)
  let slab = @extrude.extrude_region(
      flat_xy,
      {
        outer: {
          segs: [
            Arc(
              center=v2(0.0, 0.0),
              radius=13.8,
              start=PI / 2.0 + off,
              sweep=PI - 2.0 * off,
            ),
            Line(a=b, b=c),
            Arc(
              center=v2(43.3, 0.0),
              radius=13.8,
              start=@det.atan2(-r, hair),
              sweep=PI,
            ),
            Line(a=d, b=a),
          ],
        },
        holes: [],
      },
      0.0,
      7.5,
    ).brep
  let mut body = slab
  for post in [(0.0, 17.0), (43.3, 16.6)] {
    let tool = @primitives.make_cylinder(
        v3(post.0, 0.0, 0.0),
        v3(0.0, 0.0, 1.0),
        13.8,
        post.1,
      ).brep
    guard @boolean.boolean(body, tool, Union).body is Some(made) else {
      fail("no body")
    }
    body = made
  }
  let picks = EdgePicks::at([v3(21.65, -13.8, 7.5)])
  for k in 0..<body.vertices.length() {
    let to = (v : Int32) => if v == k { 0 } else if v == 0 { k } else { v }
    let vertices = Array::makei(body.vertices.length(), i => {
      body.vertices[to(i)]
    })
    let edges = body.edges.map(e => {
      ..e,
      vertices: (to(e.vertices.0), to(e.vertices.1)),
    })
    let made = fillet(
      { ..body, vertices, edges, },
      picks,
      1.0,
      tangent_chain=true,
    )
    let (v, _) = measure(made.body)
    assert_true((v - 24569.999796).abs() < 1.0e-4)
    assert_eq(made.faces.length(), 9)
  }
}
