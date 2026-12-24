// Tests of the cell grid planner. Ported from `crates/feature-cell-grid/src/tests.rs`.

///|
let grid_s : Double = 5.0

///|
let grid_w : Double = 1.2

///|
let grid_p : Double = 6.2

///|
let grid_h : Double = 6.2 * SQRT_3 / 2.0

///|
let grid_r : Double = 5.0 / SQRT_3

///|
let hexagon_area : Double = SQRT_3 / 2.0 * 25.0

///|
let half_turn : Double = @values.TAU / 2.0

///|
fn at2(x : Double, y : Double) -> @values.Vec2 {
  @values.vec2(x, y)
}

///|
fn grid_ring(pts : Array[(Double, Double)]) -> @values.Loop2 {
  let n = pts.length()
  {
    segs: Array::makei(n, k => {
      let (a, b) = (pts[k], pts[(k + 1) % n])
      @values.Seg2::Line(a=at2(a.0, a.1), b=at2(b.0, b.1))
    }),
  }
}

///|
fn grid_rect(
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
) -> @values.Loop2 {
  grid_ring([(x0, y0), (x1, y0), (x1, y1), (x0, y1)])
}

///|
/// A circle as two half arcs, as a sketch draws one.
fn grid_circle(cx : Double, cy : Double, r : Double) -> @values.Loop2 {
  {
    segs: [
      Arc(center=at2(cx, cy), radius=r, start=0.0, sweep=half_turn),
      Arc(center=at2(cx, cy), radius=r, start=half_turn, sweep=half_turn),
    ],
  }
}

///|
fn grid_of(
  shape : CellShape,
  clip~ : CellClip = Snap,
  keepout_clip? : CellClip,
  size~ : Double = 5.0,
  web~ : Double = 1.2,
  sides~ : Int32 = 8,
  square~ : Bool = false,
  angle~ : Double = 0.0,
  anchor~ : @values.Vec2 = at2(0.0, 0.0),
  snap_inset~ : Int32 = 0,
  seed~ : UInt64 = 0,
  irregularity~ : Double = 0.7,
  corner_radius~ : Double = 0.0,
  margin~ : Double = 0.0,
) -> CellGridSpec {
  {
    shape,
    sides,
    square,
    size,
    web,
    angle,
    anchor,
    clip,
    keepout_clip,
    snap_inset,
    seed,
    irregularity,
    corner_radius,
    margin,
  }
}

///|
/// How many cells are whole and how many are not.
fn CellGridPlan::counts(self : CellGridPlan) -> (Int32, Int32) {
  let whole = self.cells.filter(c => c.whole).length()
  (whole, self.cells.length() - whole)
}

///|
fn CellGridPlan::open_area(self : CellGridPlan) -> Double {
  let mut area = 0.0
  for c in self.cells {
    area += c.area
  }
  area
}

///|
fn CellGridPlan::cell(self : CellGridPlan, i : Int64, j : Int64) -> GridCell? {
  self.cells.iter().find_first(c => c.i == i && c.j == j)
}

///|
fn GridCell::corners(self : GridCell) -> Array[@values.Vec2] {
  let out = []
  for l in self.loops {
    for s in l.segs {
      out.push(@profile.Seg2Geom::point_at(s, 0.0))
    }
  }
  out
}

///|
fn close2(a : Double, b : Double, by~ : Double = 1.0e-6) -> Bool {
  (a - b).abs() < by
}

///|
fn frame_ring(pts : Array[(Double, Double)]) -> GridLoop raise Failure {
  let n = pts.length()
  guard GridLoop::new(
      Array::makei(n, k => {
        let (a, b) = (pts[k], pts[(k + 1) % n])
        GridPiece::line(at2(a.0, a.1), at2(b.0, b.1))
      }),
      false,
    )
    is Some(l) else {
    raise Invalid("no loop")
  }
  l
}

///|
fn frame_box(
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
) -> GridLoop raise Failure {
  frame_ring([(x0, y0), (x1, y0), (x1, y1), (x0, y1)])
}

///|
fn round_ring(c : @values.Vec2, r : Double) -> GridLoop raise Failure {
  guard GridLoop::new(
      [
        GridPiece::arc(c, r, 0.0, half_turn),
        GridPiece::arc(c, r, half_turn, half_turn),
      ],
      false,
    )
    is Some(l) else {
    raise Invalid("no loop")
  }
  l
}

///|
fn grid_lattice(shape : CellShape) -> Lattice raise Failure {
  Lattice::new(shape, grid_s, grid_w, false, 8)
}

///|
/// What the planner refuses a grid with.
fn grid_refusal(
  spec : CellGridSpec,
  field : Array[@values.Loop2],
  cell? : SketchCell,
) -> String {
  try {
    ignore(
      match cell {
        Some(cell) => spec.plan_sketched(field, cell)
        None => spec.plan(field)
      },
    )
    "planned"
  } catch {
    e => e.message()
  }
}

///|
/// Cell `(i, j)` of a lattice, where it lies.
fn Lattice::cell(self : Lattice, i : Int64, j : Int64) -> Array[@values.Vec2] {
  let c = self.center(i, j)
  self.keys[self.key(i, j)].outline.map(q => q + c)
}

///|
/// A field whose edges all lie on lattice lines: 11 whole cells and 12 partial ones.
fn aligned_field(grow~ : Double = 0.0) -> @values.Loop2 {
  grid_rect(
    -grid_r / 2.0 - grow,
    -grow,
    4.0 * grid_h + grid_r / 2.0 + grow,
    4.0 * grid_p + grow,
  )
}

///|
let aligned_area : Double = hexagon_area *
  (11.0 + 6.0 * 5.0 / 6.0 + 4.0 * 5.0 / 12.0 + 2.0 * 0.5)

///|
test "a hexagon lattice has the documented dimensions" {
  let lat = grid_lattice(Hexagon)
  assert_true(close2(lat.p, 6.2, by=1.0e-12))
  assert_true(close2(lat.center(0, 1).y - lat.center(0, 0).y, 6.2, by=1.0e-12))
  assert_true(
    close2(apart2(lat.center(1, 0), lat.center(0, 0)), 6.2, by=1.0e-12),
  )
  assert_true(close2(lat.center(1, 0).x, grid_h, by=1.0e-12))
}

///|
test "sizes, webs, angles, anchors and sides that make no grid are refused" {
  let field = [grid_rect(0.0, 0.0, 10.0, 10.0)]
  let nan = @double.not_a_number
  let inf = @double.infinity
  for
    pair in [
      (5.0, 0.0),
      (0.0, 1.0),
      (-5.0, 1.0),
      (5.0, -1.0),
      (nan, 1.0),
      (5.0, nan),
      (inf, 1.0),
      (5.0, inf),
      (1.0e-9, 1.0),
    ] {
    let said = grid_refusal(grid_of(Hexagon, size=pair.0, web=pair.1), field)
    assert_true(said.contains("cell grid: the "))
  }
  for
    spec in [
      grid_of(Hexagon, angle=nan),
      grid_of(Hexagon, angle=inf),
      grid_of(Hexagon, anchor=at2(nan, 0.0)),
      grid_of(Hexagon, anchor=at2(0.0, inf)),
      grid_of(Hexagon, anchor=at2(1.0e300, 0.0)),
    ] {
    assert_true(grid_refusal(spec, field).contains("finite"))
  }
  for sides in [0, 1, 2, 65, 2147483647] {
    assert_true(grid_refusal(grid_of(Polygon, sides~), field) != "planned")
  }
  for sides in [3, 5, 64] {
    assert_eq(
      grid_refusal(grid_of(Polygon, sides~), [grid_rect(0.0, 0.0, 30.0, 30.0)]),
      "planned",
    )
  }
  assert_true(
    grid_refusal(grid_of(Hexagon, size=0.0), []).contains("cell size"),
  )
}

///|
test "a hexagon cell has 24 faces between its chords and 18 pieces beside the whole" {
  let keys = grid_lattice(Hexagon).keys[0]
  assert_eq(keys.tiles.length(), 24)
  let mut area = 0.0
  for t in keys.tiles {
    area += poly_area(t)
  }
  assert_true(close2(area, hexagon_area, by=1.0e-9))
  for part in [5.0 / 6.0, 0.5, 1.0 / 6.0] {
    let same = keys.parts.filter(p => {
      close2(poly_area(p) / hexagon_area, part, by=1.0e-9)
    })
    assert_eq(same.length(), 6)
  }
}

///|
test "every lattice line meets a cell along a chord through two vertices or misses it" {
  for shape in [CellShape::Hexagon, Square, Triangle] {
    let lat = grid_lattice(shape)
    for k in 0..<(2 * lat.ways) {
      let (period, phases) = lat.family(k)
      let normal = lat.normal(k)
      for m in -4..<5 {
        for phase in phases {
          let c = phase + m.to_double() * period
          for i in -4L..<5L {
            for j in -4L..<5L {
              let d = lat.cell(i, j).map(q => normal.dot(q) - c)
              if d.any(x => x < -1.0e-9) && d.any(x => x > 1.0e-9) {
                assert_eq(d.filter(x => x.abs() < 1.0e-9).length(), 2)
              }
            }
          }
        }
      }
    }
  }
}

///|
fn least_gap(a : Array[@values.Vec2], b : Array[@values.Vec2]) -> Double {
  let mut best = @double.infinity
  for pair in [(a, b), (b, a)] {
    for p in pair.0 {
      for k, q in pair.1 {
        best = fmin(best, to_segment(p, q, pair.1[(k + 1) % pair.1.length()]))
      }
    }
  }
  best
}

///|
test "neighbouring cells of every tiling are exactly one web apart and their tiles cover them" {
  for shape in [CellShape::Hexagon, Square, Triangle] {
    let lat = grid_lattice(shape)
    let mut least = @double.infinity
    for i in -2L..<3L {
      for j in -2L..<3L {
        if !(i == 0L && j == 0L) {
          least = fmin(least, least_gap(lat.cell(0, 0), lat.cell(i, j)))
        }
      }
    }
    assert_true(close2(least, grid_w, by=1.0e-9))
    for key in lat.keys {
      let mut area = 0.0
      for t in key.tiles {
        area += poly_area(t)
      }
      assert_true(close2(area, lat.cell_area, by=1.0e-9))
    }
  }
  let triangles = grid_lattice(Triangle)
  assert_eq(
    (
      triangles.key(0, 0),
      triangles.key(1, 0),
      triangles.key(0, 1),
      triangles.key(-1, 0),
    ),
    (0, 1, 1, 1),
  )
  // The extreme indices are never added.
  assert_true(triangles.key(9223372036854775807L, 1) <= 1)
}

///|
test "a circle whose centre is off by float noise still contains the points at its seam height" {
  let r = 26.4
  for cy in [0.0, 1.0e-15, -1.0e-15, 3.552713678800501e-15, 1.0e-13, -1.0e-12] {
    let ring = round_ring(at2(0.0, cy), r)
    for dy in [0.0, 1.0e-16, -1.0e-16, 1.0e-15, -7.0e-15, 1.0e-12, -1.0e-12] {
      for x in [-r + 1.0e-6, -20.0, 0.0, 20.0, r - 1.0e-6] {
        assert_true(ring.contains(at2(x, cy + dy)))
      }
      for x in [-r - 1.0e-6, r + 1.0e-6] {
        assert_false(ring.contains(at2(x, cy + dy)))
      }
    }
  }
}

///|
test "a field snaps inwards and a keep-out snaps outwards" {
  let lat = grid_lattice(Hexagon)
  let (x0, y0) = (-grid_r / 2.0, 0.0)
  let (x1, y1) = (4.0 * grid_h + grid_r / 2.0, 4.0 * grid_p)
  for grow in [0.0, 0.4] {
    let b = frame_box(x0 - grow, y0 - grow, x1 + grow, y1 + grow).snapped(
        lat, 0,
      ).bounds
    for pair in [(b.x0, x0), (b.y0, y0), (b.x1, x1), (b.y1, y1)] {
      assert_true(close2(pair.0, pair.1, by=1.0e-9))
    }
  }
  let hole = frame_box(10.0, 10.0, 12.0, 11.0).oriented(false)
  let b = hole.snapped(lat, 0).bounds
  assert_true(b.x0 <= 10.0 && b.x1 >= 12.0)
  assert_true(close2(b.y0, 9.3, by=1.0e-9) && close2(b.y1, 12.4, by=1.0e-9))
}

///|
fn snap_refusal(ring : GridLoop, lat : Lattice) -> String {
  try ring.snapped(lat, 0) catch {
    SnapRefused(why) => why
  } noraise {
    _ => "snapped"
  }
}

///|
test "a loop with only arcs or an edge off the lattice cannot snap" {
  let lat = grid_lattice(Hexagon)
  assert_eq(snap_refusal(round_ring(at2(0.0, 0.0), 3.0), lat), "has curves")
  let tilted = frame_ring([(0.0, 0.0), (10.0, 1.0), (9.0, 11.0), (-1.0, 10.0)])
  assert_eq(snap_refusal(tilted, lat), "edge off the lattice directions")
  assert_true(snap_refusal(frame_box(0.5, 0.5, 20.0, 2.5), lat) != "snapped")
}

///|
/// A field with a round notch in its left edge, over a lattice whose lines are at x = 6k.
fn notched_field() -> @values.Loop2 {
  let y = (7.1 * 7.1 - 36.0).sqrt()
  let a = @det.atan2(y, -6.0)
  let line = (a : (Double, Double), b : (Double, Double)) => {
    @values.Seg2::Line(a=at2(a.0, a.1), b=at2(b.0, b.1))
  }
  {
    segs: [
      line((-45.5, -24.5), (47.5, -24.5)),
      line((47.5, -24.5), (47.5, 24.5)),
      line((47.5, 24.5), (-45.5, 24.5)),
      line((-45.5, 24.5), (-45.5, y)),
      Arc(center=at2(-39.5, 0.0), radius=7.1, start=a, sweep=-2.0 * a),
      line((-45.5, -y), (-45.5, -24.5)),
    ],
  }
}

///|
test "an arc in the outer loop does not stop its straight edges snapping" {
  let spec = grid_of(Hexagon, size=10.0, web=2.0, angle=half_turn / 2.0)
  let keepout : @values.Loop2 = {
    segs: [
      Cubic(
        p0=at2(6.0, 0.0),
        p1=at2(6.0, 6.0),
        p2=at2(14.0, 6.0),
        p3=at2(14.0, 0.0),
      ),
      Cubic(
        p0=at2(14.0, 0.0),
        p1=at2(14.0, -6.0),
        p2=at2(6.0, -6.0),
        p3=at2(6.0, 0.0),
      ),
    ],
  }
  for field in [[notched_field()], [notched_field(), keepout]] {
    let plan = spec.plan(field)
    let mut right = -@double.infinity
    for c in plan.cells {
      for q in c.corners() {
        right = fmax(right, q.x)
      }
    }
    assert_true(close2(right, 42.0))
    if field.length() == 1 {
      assert_eq(plan.warnings, [])
    } else {
      assert_true(plan.warnings.any(w => w.contains("followed")))
    }
  }
}

///|
test "loops that cross or overlap themselves are not simple" {
  let c = at2(0.0, 0.0)
  let arc = GridPiece::arc(c, 10.0, 0.0, half_turn / 8.0)
  let (s, co) = @det.sin_cos(half_turn / 32.0)
  let place = (r : Double) => at2(r * co, r * s)
  let ring = [
    arc,
    GridPiece::line(arc.end(), c),
    GridPiece::line(c, arc.start()),
    GridPiece::line(place(9.98), place(10.02)),
  ]
  assert_false(is_simple(ring))
  assert_true(
    piece_hits(ring[0], GridPiece::line(place(9.96), place(9.98))).is_empty(),
  )
  let half = GridPiece::arc(c, 10.0, -half_turn / 2.0, half_turn)
  assert_false(
    is_simple([
      half,
      GridPiece::arc(at2(10.0, 0.0), 10.0, half_turn / 2.0, half_turn),
    ]),
  )
  assert_false(
    is_simple([
      GridPiece::arc(c, 1.0, -half_turn / 2.0, half_turn),
      GridPiece::line(at2(-1.0e9, 0.0), at2(1.0e9, 0.0)),
    ]),
  )
  assert_false(
    is_simple(
      frame_ring([(0.0, 0.0), (4.0, 4.0), (0.0, 4.0), (2.0, 2.0), (3.0, 0.0)]).pieces,
    ),
  )
  assert_true(is_simple(frame_box(0.0, 0.0, 4.0, 4.0).pieces))
  // Two arcs of one circle: end to end they only touch, overlapping they share a stretch.
  let upper = GridPiece::arc(c, 5.0, 0.0, half_turn)
  assert_true(is_simple([upper, GridPiece::arc(c, 5.0, half_turn, half_turn)]))
  assert_false(
    is_simple([upper, GridPiece::arc(c, 5.0, half_turn / 2.0, half_turn)]),
  )
  assert_false(
    is_simple([upper, GridPiece::arc(c, 5.0, 1.5 * half_turn, -half_turn)]),
  )
  // A long segment meets a small circle where it crosses it.
  let long = (x : Double) => {
    circle_segment_points(c, 1.0, at2(-1.0e9, 0.0), at2(x, 0.0))
  }
  guard! long(1.0e9) is [first, second]
  assert_true(apart2(first, at2(-1.0, 0.0)) < 1.0e-6)
  assert_true(apart2(second, at2(1.0, 0.0)) < 1.0e-6)
  assert_eq((long(-2.0).length(), long(0.0).length()), (0, 1))
}

///|
test "a snap inset moves each straight field edge in by whole lattice lines" {
  let lat = grid_lattice(Hexagon)
  let ring = frame_box(0.3, 0.2, 60.1, 50.7)
  let step = grid_p / 2.0
  for n in 0..<4 {
    let b = ring.snapped(lat, n).bounds
    assert_true(close2(b.y0, step * (1.0 + n.to_double()), by=1.0e-9))
    assert_true(close2(b.y1, step * (16.0 - n.to_double()), by=1.0e-9))
  }
  let field = [grid_rect(0.3, 0.2, 60.1, 50.7)]
  assert_eq(grid_refusal(grid_of(Hexagon, snap_inset=1), field), "planned")
  for clip in [CellClip::Free, Whole] {
    assert_true(
      grid_refusal(grid_of(Hexagon, clip~, snap_inset=1), field) != "planned",
    )
  }
  assert_true(
    grid_refusal(grid_of(Hexagon, snap_inset=1001), field) != "planned",
  )
  // An inset that eats the whole field keeps it as drawn, with a warning.
  assert_false(
    grid_of(Hexagon, snap_inset=1000).plan(field).warnings.is_empty(),
  )
}

///|
test "a tiny step on a very long edge is not merged away" {
  let ring = (pts : Array[(Double, Double)]) => {
    pts.mapi((k, a) => {
      let b = pts[(k + 1) % pts.length()]
      (at2(a.0, a.1), at2(b.0, b.1))
    })
  }
  assert_eq(
    merge_collinear(
      ring([
        (0.0, 0.0),
        (2.5e7, 0.01),
        (5.0e7, 0.0),
        (5.0e7, 100.0),
        (0.0, 100.0),
      ]),
    ).length(),
    5,
  )
  assert_eq(
    merge_collinear(
      ring([(0.0, 0.0), (25.0, 0.0), (50.0, 0.0), (50.0, 10.0), (0.0, 10.0)]),
    ).length(),
    4,
  )
}

///|
test "a field on or near lattice lines gets the documented cells" {
  for grow in [0.0, 0.5] {
    let plan = grid_of(Hexagon).plan([aligned_field(grow~)])
    assert_eq(plan.counts(), (11, 12))
    assert_true(close2(plan.open_area(), aligned_area))
    assert_eq(plan.warnings, [])
  }
  let whole = grid_of(Hexagon, clip=Whole).plan([aligned_field()])
  assert_eq(whole.counts(), (11, 0))
  let free = grid_of(Hexagon, clip=Free).plan([aligned_field()])
  assert_eq(free.counts().0, 11)
  assert_true(free.counts().1 >= 12)
  assert_true(close2(free.open_area(), aligned_area))
}

///|
test "a rotated grid over a rotated field gets the cells of the unrotated one" {
  let anchor = at2(2.0, -3.0)
  for angle in [half_turn / 6.0, 0.7, -2.0] {
    let field : @values.Loop2 = {
      segs: aligned_field().segs.map(seg => {
        match seg {
          Line(a~, b~) =>
            @values.Seg2::Line(
              a=turned2(a, angle) + anchor,
              b=turned2(b, angle) + anchor,
            )
          other => other
        }
      }),
    }
    let plan = grid_of(Hexagon, angle~, anchor~).plan([field])
    assert_eq(plan.counts(), (11, 12))
    assert_true(close2(plan.open_area(), aligned_area))
  }
}

///|
test "a stepped edge gets the cells of the plain one it snaps to" {
  let spec = grid_of(Hexagon)
  let field = grid_rect(-30.0, -20.0, 30.0, 20.0)
  let stepped = grid_ring([
    (-6.0, 0.0),
    (6.0, 0.0),
    (6.0, 8.0),
    (-6.3, 8.0),
    (-6.3, 4.0),
    (-6.0, 4.0),
  ])
  let a = spec.plan([field, stepped])
  let b = spec.plan([field, grid_rect(-6.3, 0.0, 6.0, 8.0)])
  assert_eq(
    (a.warnings.length(), a.counts(), b.counts()),
    (0, (43, 27), (43, 27)),
  )
  assert_true(close2(a.open_area(), b.open_area(), by=1.0e-9))
  // So does a straight side of many pieces.
  let pts = Array::makei(20000, k => (600.0 * k.to_double() / 20000.0, 0.0))
  pts.append([(600.0, 0.0), (600.0, 60.0), (0.0, 60.0)])
  let many = spec.plan([grid_ring(pts)])
  let plain = spec.plan([grid_rect(0.0, 0.0, 600.0, 60.0)])
  assert_eq(many.counts(), plain.counts())
  assert_true(close2(many.open_area(), plain.open_area()))
}

///|
test "a round keep-out leaves the cells around it as single chord pieces" {
  let plan = grid_of(Hexagon).plan([
    grid_rect(-20.0, -20.0, 40.0, 40.0),
    grid_circle(10.0, 10.0, 6.0),
  ])
  for c in plan.cells {
    for q in c.corners() {
      assert_true(apart2(q, at2(10.0, 10.0)) >= 6.0 - 1.0e-6)
    }
  }
  assert_true(plan.counts().1 > 0)
}

///|
test "a circular field off a lattice row by float noise keeps that row" {
  for row in [0.0, 3.1] {
    let spec = grid_of(Hexagon)
    let expected = spec.plan([grid_circle(0.0, row, 26.4)])
    for d in [1.0e-15, -1.0e-15, 3.552713678800501e-15, 1.0e-13, -1.0e-12] {
      let plan = spec.plan([grid_circle(0.0, row + d, 26.4)])
      assert_eq(plan.counts(), expected.counts())
      assert_true(close2(plan.open_area(), expected.open_area()))
    }
  }
}

///|
test "a keep-out can be clipped by another mode than the field" {
  let field = [grid_rect(0.3, 0.2, 43.1, 40.7), grid_circle(21.0, 20.0, 4.3)]
  let snap = grid_of(Hexagon).plan(field)
  let same = grid_of(Hexagon, keepout_clip=Snap).plan(field)
  assert_eq(snap.counts(), same.counts())
  let mixed = grid_of(Hexagon, keepout_clip=Free).plan(field)
  let lat = grid_lattice(Hexagon)
  let far = (p : CellGridPlan) => {
    p.cells
    .filter(c => {
      apart2(lat.center(c.i, c.j), at2(21.0, 20.0)) > 4.3 + 2.0 * grid_p
    })
    .map(c => (c.i, c.j))
  }
  assert_eq(far(mixed), far(snap))
  assert_true(mixed.open_area() > snap.open_area())
  let whole = grid_of(Hexagon, keepout_clip=Whole).plan(field)
  assert_true(whole.open_area() <= snap.open_area() + 1.0e-9)
}

///|
test "square cells are whole, halved or dropped by the sides they snap to" {
  let a = 2.5
  let p = grid_p
  let counts = (ring : @values.Loop2) => grid_of(Square).plan([ring]).counts()
  assert_eq(counts(grid_rect(-a, -a, 3.0 * p + a, 2.0 * p + a)), (12, 0))
  assert_eq(
    counts(grid_rect(-a + 0.3, -a - 0.4, 3.0 * p + a + 0.5, 2.0 * p + a)),
    (9, 0),
  )
  assert_eq(
    counts(grid_rect(-a - 0.5, -a, 3.0 * p + a + 0.5, 2.0 * p + a)),
    (12, 0),
  )
  assert_eq(
    counts(grid_ring([(-a, -a), (3.0 * p + a, -a), (3.0 * p + a, 3.0 * p + a)])),
    (6, 4),
  )
  let around = grid_of(Square).plan([
    grid_rect(-a, -a, 5.0 * p + a, 5.0 * p + a),
    grid_rect(2.0 * p - 0.2, 2.0 * p - 0.2, 2.0 * p + 0.2, 2.0 * p + 0.2),
  ])
  assert_eq(around.counts().0, 35)
}

///|
test "whole cells of every polygonal lattice are the cells with every corner in a rectangle" {
  for
    shape in [
      (CellShape::Hexagon, false, 8),
      (Square, false, 8),
      (Triangle, false, 8),
      (Polygon, false, 5),
      (Polygon, true, 8),
    ] {
    let (shape, square, sides) = shape
    let lat = Lattice::new(shape, grid_s, grid_w, square, sides)
    for box in [(-13.1, -7.4, 21.7, 30.3), (-0.6, -19.2, 29.9, 4.1)] {
      let (x0, y0, x1, y1) = box
      let plan = grid_of(shape, square~, sides~, clip=Whole).plan([
        grid_rect(x0, y0, x1, y1),
      ])
      let mut expected = 0
      for i in -30L..<31L {
        for j in -30L..<31L {
          if lat
            .cell(i, j)
            .all(q => {
              q.x >= x0 - 1.0e-9 &&
              q.x <= x1 + 1.0e-9 &&
              q.y >= y0 - 1.0e-9 &&
              q.y <= y1 + 1.0e-9
            }) {
            expected += 1
            assert_true(plan.cell(i, j) is Some(_))
          }
        }
      }
      assert_eq(plan.cells.length(), expected)
    }
  }
}

///|
test "circles are counted whole on either grid and snap acts as whole for them" {
  let (x0, y0, x1, y1) = (-11.3, -7.9, 40.6, 31.7)
  let field = [grid_rect(x0, y0, x1, y1)]
  for square in [false, true] {
    let lat = Lattice::new(Circle, grid_s, grid_w, square, 8)
    let mut expected = 0
    for at in lat.cells_in({ x0, y0, x1, y1, }) {
      let c = lat.center(at.0, at.1)
      if fmin(fmin(c.x - x0, x1 - c.x), fmin(c.y - y0, y1 - c.y)) > 2.5 {
        expected += 1
      }
    }
    for clip in [CellClip::Whole, Snap] {
      assert_eq(
        grid_of(Circle, square~, clip~).plan(field).counts(),
        (expected, 0),
      )
    }
    let free = grid_of(Circle, square~, clip=Free).plan(field)
    assert_eq(free.counts().0, expected)
    assert_true(free.counts().1 > 0)
  }
}

///|
test "free clipping is exact" {
  let edge = [grid_rect(-100.0, -100.0, 1.0, 100.0)]
  guard! grid_of(Hexagon, clip=Free).plan(edge).cell(0, 0) is Some(cell)
  let left = clip_halfplane(
    grid_lattice(Hexagon).cell(0, 0),
    at2(-1.0, 0.0),
    -1.0,
  )
  assert_true(close2(cell.area, poly_area(left), by=1.0e-9))
  assert_eq((cell.whole, cell.loops.length()), (false, 1))
  // A circle cut by a straight edge: the exact segment.
  guard! grid_of(Circle, clip=Free).plan(edge).cell(0, 0) is Some(cell)
  let expected = 6.25 * @det.acos(-1.0 / 2.5) + (6.25 - 1.0).sqrt()
  assert_true(close2(cell.area, expected, by=1.0e-9))
  // A keep-out inside one cell leaves a hole in it.
  let plan = grid_of(Hexagon, clip=Free).plan([
    grid_rect(-40.0, -40.0, 40.0, 40.0),
    grid_circle(0.5, 0.3, 1.0),
  ])
  guard! plan.cell(0, 0) is Some(cell)
  assert_eq(cell.loops.length(), 2)
  assert_true(close2(cell.area, hexagon_area - half_turn, by=1.0e-9))
  guard! cell.regions() is [region]
  assert_eq(region.holes.length(), 1)
  for c in plan.cells {
    let mut loops = 0
    for r in c.regions() {
      loops += 1 + r.holes.length()
    }
    assert_eq(loops, c.loops.length())
  }
}

///|
test "free open area of a rectangle matches clipping every cell to it" {
  let (x0, y0, x1, y1) = (-8.13, -7.31, 31.27, 26.93)
  for
    shape in [(CellShape::Hexagon, 8), (Square, 8), (Triangle, 8), (Polygon, 6)] {
    let (shape, sides) = shape
    let lat = Lattice::new(shape, grid_s, grid_w, false, sides)
    let mut expected = 0.0
    for i in -20L..<21L {
      for j in -20L..<21L {
        let mut poly = lat.cell(i, j)
        for
          side in [
            (at2(1.0, 0.0), x0),
            (at2(-1.0, 0.0), -x1),
            (at2(0.0, 1.0), y0),
            (at2(0.0, -1.0), -y1),
          ] {
          poly = clip_halfplane(poly, side.0, side.1)
        }
        if poly.length() >= 3 {
          expected += poly_area(poly)
        }
      }
    }
    let got = grid_of(shape, sides~, clip=Free)
      .plan([grid_rect(x0, y0, x1, y1)])
      .open_area()
    assert_true(close2(got, expected, by=1.0e-6 * expected))
  }
}

///|
test "a hole of an island belongs to the island not to the outer loop around it" {
  let ring = (a : Double, back : Bool) => {
    if back {
      grid_ring([(-a, a), (a, a), (a, -a), (-a, -a)])
    } else {
      grid_rect(-a, -a, a, a)
    }
  }
  let cell : GridCell = {
    i: 0,
    j: 0,
    whole: false,
    loops: [
      ring(10.0, false),
      ring(8.0, true),
      ring(6.0, false),
      ring(1.0, true),
    ],
    area: 0.0,
  }
  let sizes = cell
    .regions()
    .map(r => {
      let first = @profile.Seg2Geom::point_at(r.outer.segs[0], 0.0)
      (first.x.abs(), r.holes.length())
    })
  assert_eq(sizes, [(10.0, 1), (6.0, 1)])
}

///|
test "fields that hold or reach no sane number of cells are empty or refused" {
  let spec = grid_of(Hexagon)
  assert_eq(spec.plan([]).cells.length(), 0)
  for clip in [CellClip::Whole, Snap] {
    let plan = grid_of(Hexagon, clip~).plan([grid_rect(0.2, 0.2, 1.0, 1.0)])
    assert_eq(plan.cells.length(), 0)
  }
  for shape in [CellShape::Hexagon, Square, Triangle, Circle, Voronoi] {
    for size in [1.0e5, 1.0e9] {
      let said = grid_refusal(grid_of(shape), [grid_rect(0.0, 0.0, size, size)])
      assert_true(said.contains("lattice cells, more than the 100000 allowed"))
    }
  }
  let plan = spec.plan([grid_rect(0.0, 0.0, 1000.0, 1000.0)])
  assert_true(plan.cells.length() > 25000)
}

///|
test "loops that are no field are refused" {
  let nan = @double.not_a_number
  let line = (a : (Double, Double), b : (Double, Double)) => {
    @values.Seg2::Line(a=at2(a.0, a.1), b=at2(b.0, b.1))
  }
  let field : Array[@values.Loop2] = [
    { segs: [], },
    { segs: [line((0.0, 0.0), (10.0, 0.0)), line((10.0, 0.0), (10.0, 10.0))], },
    grid_rect(0.0, 0.0, nan, 10.0),
    grid_rect(0.0, 0.0, @double.infinity, 10.0),
    grid_rect(0.0, 0.0, 1.0e300, 10.0),
    { segs: [Arc(center=at2(0.0, 0.0), radius=-1.0, start=0.0, sweep=7.0)], },
  ]
  for ring in field {
    let said = grid_refusal(grid_of(Hexagon), [ring])
    assert_true(said.contains("cell grid: the field: loop 0: "))
  }
}

///|
test "degenerate, overlapping and self-crossing loops never crash any mode" {
  let fields = [
    [
      grid_rect(0.0, 0.0, 30.0, 0.0),
      grid_ring([(5.0, 5.0), (5.0, 5.0), (5.0, 5.0)]),
      grid_rect(0.0, 0.0, 30.0, 30.0),
    ],
    [grid_rect(0.0, 0.0, 30.0, 0.0)],
    [grid_ring([(0.0, 0.0), (30.0, 30.0), (30.0, 0.0), (0.0, 30.0)])],
    [
      grid_rect(0.0, 0.0, 40.0, 40.0),
      grid_circle(15.0, 15.0, 8.0),
      grid_circle(20.0, 18.0, 8.0),
      grid_rect(10.0, 10.0, 25.0, 25.0),
    ],
  ]
  for k, field in fields {
    for
      shape in [CellShape::Hexagon, Square, Triangle, Circle, Polygon, Voronoi] {
      for clip in [CellClip::Whole, Snap, Free] {
        let said = grid_refusal(grid_of(shape, clip~), field)
        assert_true(k < 2 || said == "planned")
      }
    }
  }
}

///|
test "a field with a spline edge is followed closely and never snapped" {
  let field : Array[@values.Loop2] = [
    {
      segs: [
        Line(a=at2(0.0, 0.0), b=at2(40.0, 0.0)),
        Cubic(
          p0=at2(40.0, 0.0),
          p1=at2(55.0, 12.0),
          p2=at2(55.0, 28.0),
          p3=at2(40.0, 40.0),
        ),
        Line(a=at2(40.0, 40.0), b=at2(0.0, 40.0)),
        Line(a=at2(0.0, 40.0), b=at2(0.0, 0.0)),
      ],
    },
  ]
  let areas = [CellClip::Whole, Snap, Free].map(clip => {
    let plan = grid_of(Hexagon, clip~).plan(field)
    assert_true(plan.counts().0 > 10)
    assert_true(plan.warnings.any(w => w.contains("followed")))
    assert_true(plan.cells.any(c => c.corners().any(q => q.x > 40.0)))
    plan.open_area()
  })
  assert_true(areas[2] >= areas[0])
  let big = 1.0e7
  let wild : @values.Loop2 = {
    segs: [
      Cubic(
        p0=at2(0.0, 0.0),
        p1=at2(big, big),
        p2=at2(-big, big),
        p3=at2(10.0, 0.0),
      ),
      Line(a=at2(10.0, 0.0), b=at2(0.0, 0.0)),
    ],
  }
  assert_true(grid_refusal(grid_of(Hexagon), [wild]).contains("too complex"))
}

///|
/// A circle about the origin as four rational quadratic arcs (exact).
fn conic_ring(r : Double) -> @values.Loop2 {
  let w = 0.7071067811865476
  let q = (a : (Double, Double), apex : (Double, Double), b : (Double, Double)) => {
    @values.Seg2::Conic(
      a=at2(a.0 * r, a.1 * r),
      apex=at2(apex.0 * r, apex.1 * r),
      b=at2(b.0 * r, b.1 * r),
      w~,
    )
  }
  {
    segs: [
      q((1.0, 0.0), (1.0, 1.0), (0.0, 1.0)),
      q((0.0, 1.0), (-1.0, 1.0), (-1.0, 0.0)),
      q((-1.0, 0.0), (-1.0, -1.0), (0.0, -1.0)),
      q((0.0, -1.0), (1.0, -1.0), (1.0, 0.0)),
    ],
  }
}

///|
test "a round cell is tested as its true circle not the polygon round it" {
  let spec = grid_of(Circle, web=1.0, clip=Whole)
  for ring in [grid_circle(0.0, 0.0, 2.501), conic_ring(2.504)] {
    let plan = spec.plan([ring])
    assert_true(plan.cell(0, 0) is Some(_) && plan.cells.length() == 1)
  }
  for ring in [grid_circle(0.0, 0.0, 2.499), conic_ring(2.499)] {
    assert_eq(spec.plan([ring]).cells.length(), 0)
  }
}

///|
test "a margin drops the cells nearer than it and zero is whole" {
  let has = (r : Double, margin : Double, i : Int64, j : Int64) => {
    grid_of(Square, size=10.0, web=2.0, clip=Whole, margin~)
    .plan([grid_rect(-60.0, -60.0, 60.0, 60.0), grid_circle(0.0, 0.0, r)])
    .cell(i, j)
    is Some(_)
  }
  // Cell (1, 0) spans 7 to 17 in x.
  assert_true(has(6.99, 0.0, 1, 0) && !has(6.99, 0.0, 0, 0))
  assert_false(has(7.01, 0.0, 1, 0))
  assert_true(has(6.4, 0.0, 1, 0) && has(6.4, 0.5, 1, 0))
  assert_false(has(6.4, 0.7, 1, 0) || has(6.4, 0.7, 0, 1))
  assert_true(has(6.4, 6.9, 4, 1))
  assert_false(has(6.4, 7.1, 4, 1))
  let field = [grid_rect(-20.0, -20.0, 20.0, 20.0)]
  for margin in [-1.0, @double.not_a_number, @double.infinity, 2.0e9] {
    let said = grid_refusal(grid_of(Square, clip=Whole, margin~), field)
    assert_true(said.contains("the margin must be"))
  }
  for clip in [CellClip::Snap, Free] {
    let said = grid_refusal(grid_of(Square, clip~, margin=1.0), field)
    assert_true(said.contains("a margin needs"))
  }
}

///|
test "a curve dipping between samples drops the cell it reaches" {
  let span = 0.25
  let x = (t : Double) => 1.0e6 * (t - 0.002) * (t - 0.006) * (t + 0.0015)
  let dx = (t : Double) => {
    1.0e6 *
    (
      (t - 0.006) * (t + 0.0015) +
      (t - 0.002) * (t + 0.0015) +
      (t - 0.002) * (t - 0.006)
    )
  }
  let (e0, e1) = (at2(x(0.0), 0.0), at2(x(span), span))
  let (t0, t1) = (at2(span * dx(0.0), span), at2(span * dx(span), span))
  guard! GridEdge::of(
      Cubic(p0=e0, p1=e0 + t0.over(3.0), p2=e1 - t1.over(3.0), p3=e1),
    )
    is Some(edge)
  let field = ExactField::new([edge], 1.0)
  for r in [0.0004, 0.0003] {
    assert_true(field.meets(Circle(at2(-0.005, 0.002), r), 0.0))
  }
  assert_false(field.meets(Circle(at2(-1.0, 0.002), 0.1), 0.0))
  assert_true(field.meets(Circle(at2(-1.0, 0.002), 0.1), 0.9))
}

///|
test "a segment far from the origin keeps its clearance from an arc" {
  let arc = (sweep : Double) => {
    GridEdge::of(Arc(center=at2(0.0, 0.0), radius=1.0, start=0.0, sweep~))
  }
  guard! arc(@values.TAU) is Some(full)
  guard! arc(half_turn / 2.0) is Some(quarter)
  for degrees in [0.0, 30.0, 45.0, 60.0, 90.0, 135.0, 225.0] {
    let t = degrees * half_turn / 180.0
    let (u, n) = (unit2(t).scale(2.5e8), unit2(t + half_turn / 2.0))
    let (a, b) = (n.scale(2.0) - u, n.scale(2.0) + u)
    assert_false(full.within_segment(a, b, 0.9))
    assert_true(full.within_segment(a, b, 1.01))
    assert_true(full.within_segment(n.scale(0.5) - u, n.scale(0.5) + u, 0.9))
  }
  let (a, b) = (at2(-2.5e8, -0.5), at2(2.5e8, -0.5))
  assert_false(quarter.within_segment(a, b, 0.49))
  assert_true(quarter.within_segment(a, b, 0.51))
}

///|
test "conic chords stay within the chord bound of the curve for every weight" {
  let tol = 1.0e-3
  let (a, b) = (at2(0.0, 0.0), at2(10.0, 0.0))
  for w in [1.0e-12, 1.0e-6, 0.05, 1.0, 300.0, 1.0e6, 1.0e12] {
    for apex in [at2(5.0, 8.0), at2(5.0, -3.0), at2(9.0, 1.0), at2(-40.0, 25.0)] {
      guard! flatten_curve(Conic(a~, apex~, b~, w~), tol) is Some(chords)
      let from = (p : @values.Vec2) => {
        let mut best = @double.infinity
        for k in 0..<(chords.length() - 1) {
          best = fmin(best, to_segment(p, chords[k], chords[k + 1]))
        }
        best
      }
      let check = (s : Double, t : Double) => {
        let (ka, kb, kw) = (s * s, t * t, 2.0 * w * s * t)
        let p = (a.scale(ka) + apex.scale(kw) + b.scale(kb)).over(ka + kw + kb)
        from(p) <= tol
      }
      for i in 0..<=400 {
        let t = i.to_double() / 400.0
        assert_true(check(1.0 - t, t))
      }
      for k in 0..<200 {
        let e = @det.powf(10.0, -k.to_double() / 8.0) * 0.5
        assert_true(check(1.0 - e, e) && check(e, 1.0 - e))
      }
    }
  }
  let big = @values.Seg2::Conic(
    a~,
    apex=at2(5.0e5, 1.0e6),
    b=at2(1.0e6, 0.0),
    w=1.0,
  )
  assert_true(flatten_curve(big, tol) is None)
  for w in [0.0, -1.0, @double.not_a_number, @double.infinity] {
    assert_true(
      flatten_curve(Conic(a~, apex=at2(5.0, 8.0), b~, w~), tol) is None,
    )
  }
}

///|
test "a star of long spikes is measured as every edge is" {
  let spikes = 2000
  let corner = (k : Int32) => {
    unit2(@values.TAU * k.to_double() / (2 * spikes).to_double()).scale(
      if k % 2 == 0 {
        2000.0
      } else {
        1.0
      },
    )
  }
  let edges = []
  for k in 0..<(2 * spikes) {
    guard! GridEdge::of(Line(a=corner(k), b=corner(k + 1))) is Some(edge)
    edges.push(edge)
  }
  let field = ExactField::new(edges, 1.0)
  let mut entries = 0
  for list in field.buckets {
    entries += list.length()
  }
  assert_true(entries <= 4000000)
  for i in -10..<11 {
    for j in -10..<11 {
      let c = at2(i.to_double() * 190.0 + 0.5, j.to_double() * 190.0 + 0.25)
      let every = edges.any(e => e.within_point(c, 3.0 - GRID_EPS))
      assert_eq(field.meets(Circle(c, 3.0), 0.0), every)
    }
  }
}

///|
fn voronoi_of(
  seed : UInt64,
  irregularity : Double,
  clip : CellClip,
  keepout_clip? : CellClip,
  corner_radius~ : Double = 0.0,
) -> CellGridSpec {
  grid_of(Voronoi, seed~, irregularity~, clip~, keepout_clip?, corner_radius~)
}

///|
/// The cells by all they are.
fn CellGridPlan::told(self : CellGridPlan) -> Array[String] {
  self.cells.map(c => {
    let pts = c.corners().map(p => "\{p.x},\{p.y}").join(" ")
    "\{c.i} \{c.j} \{c.whole} \{c.area} \{pts}"
  })
}

///|
test "a voronoi grid follows its seed and without irregularity is the hexagon grid" {
  let field = [grid_rect(0.0, 0.0, 60.0, 40.0)]
  let told = (seed : UInt64) => voronoi_of(seed, 0.8, Free).plan(field).told()
  assert_eq(told(7), told(7))
  assert_true(told(7) != told(8))
  let field = [grid_rect(-3.0, -2.0, 47.0, 41.0)]
  for clip in [CellClip::Whole, Free] {
    let hexagons = grid_of(Hexagon, clip~).plan(field)
    let plan = voronoi_of(3, 0.0, clip).plan(field)
    assert_eq(plan.cells.length(), hexagons.cells.length())
    for c in hexagons.cells {
      guard! plan.cell(c.i, c.j) is Some(v)
      assert_true(close2(v.area, c.area))
    }
  }
}

///|
test "voronoi cells are convex inside the field and a web apart" {
  for seed in [0UL, 1, 42] {
    for irregularity in [0.3, 1.0] {
      let plan = voronoi_of(seed, irregularity, Free).plan([
        grid_rect(0.0, 0.0, 30.0, 25.0),
      ])
      assert_true(plan.cells.length() > 10)
      let cells = plan.cells.map(c => c.corners())
      for k, pts in cells {
        assert_true(close2(poly_area(pts), plan.cells[k].area))
        let n = pts.length()
        for i, a in pts {
          let (b, c) = (pts[(i + 1) % n], pts[(i + 2) % n])
          assert_true((b - a).cross(c - b) > -1.0e-6)
          assert_true(a.x > -1.0e-6 && a.x < 30.0 + 1.0e-6)
          assert_true(a.y > -1.0e-6 && a.y < 25.0 + 1.0e-6)
        }
        for other in cells[k + 1:] {
          assert_true(least_gap(pts, other) >= grid_w - 1.0e-6)
        }
      }
    }
  }
}

///|
/// `n + 1` points along each piece of a cell's outline.
fn GridCell::along(self : GridCell, n : Int32) -> Array[@values.Vec2] {
  let out = []
  for l in self.loops {
    for s in l.segs {
      for k in 0..<=n {
        out.push(@profile.Seg2Geom::point_at(s, k.to_double() / n.to_double()))
      }
    }
  }
  out
}

///|
/// The least distance from a cell to the loops.
fn GridCell::rim(self : GridCell, loops : Array[@values.Loop2]) -> Double {
  let pieces = []
  for l in loops {
    for s in l.segs {
      match s {
        Line(a~, b~) => pieces.push(GridPiece::line(a, b))
        Arc(center~, radius~, start~, sweep~) =>
          pieces.push(GridPiece::arc(center, radius, start, sweep))
        _ => ()
      }
    }
  }
  let mut best = @double.infinity
  for p in self.along(32) {
    for piece in pieces {
      best = fmin(best, piece.distance(p))
    }
  }
  best
}

///|
test "a filled voronoi grid keeps a rim of one web" {
  let field = [grid_rect(0.0, 0.0, 40.0, 30.0)]
  for case in [(9UL, 0.5), (0, 0.7), (3, 1.0), (5, 0.0)] {
    let (seed, irregularity) = case
    let snap = voronoi_of(seed, irregularity, Snap).plan(field)
    let whole = voronoi_of(seed, irregularity, Whole).plan(field)
    let free = voronoi_of(seed, irregularity, Free).plan(field)
    assert_eq(snap.warnings, [])
    assert_true(
      snap.open_area() > whole.open_area() &&
      snap.open_area() < free.open_area(),
    )
    let mut on_rim = 0
    for c in snap.cells {
      let rim = c.rim(field)
      assert_true(rim >= grid_w - 1.0e-6)
      if rim <= grid_w + 1.0e-6 {
        on_rim += 1
      }
    }
    assert_eq(on_rim, snap.counts().1)
  }
  let holed = [field[0], grid_circle(20.0, 15.0, 4.0)]
  let turned = grid_of(
    Voronoi,
    seed=9,
    irregularity=0.5,
    angle=0.4,
    anchor=at2(3.3, -1.7),
  ).plan(holed)
  assert_eq(turned.warnings, [])
  assert_true(turned.cells.all(c => c.rim(holed) >= grid_w - 1.0e-6))
}

///|
test "a voronoi field and its keep-out fill or trim each as asked" {
  let field = [grid_rect(0.0, 0.0, 40.0, 30.0), grid_circle(20.0, 15.0, 4.0)]
  let least = (clip : CellClip, keepout_clip : CellClip) => {
    let plan = voronoi_of(9, 0.5, clip, keepout_clip~).plan(field)
    assert_eq(plan.warnings, [])
    let mut outer = @double.infinity
    let mut hole = @double.infinity
    for c in plan.cells {
      outer = fmin(outer, c.rim([field[0]]))
      hole = fmin(hole, c.rim([field[1]]))
    }
    (outer, hole)
  }
  let (outer, hole) = least(Snap, Free)
  assert_true(close2(outer, grid_w) && hole < 1.0e-6)
  let (outer, hole) = least(Free, Snap)
  assert_true(outer < 1.0e-6 && close2(hole, grid_w))
  assert_true(close2(least(Snap, Whole).0, grid_w))
  assert_true(close2(least(Whole, Snap).1, grid_w))
}

///|
test "a voronoi grid keeps whole cells when the outline cannot move in by the web" {
  let fields = [
    // A chamfer whose moved line runs backwards.
    [
      grid_ring([
        (0.0, 0.0),
        (40.0, 0.0),
        (40.0, 29.5),
        (39.5, 30.0),
        (0.0, 30.0),
      ]),
    ],
    [grid_rect(0.0, 0.0, 40.0, 30.0), grid_circle(60.0, 15.0, 1.0)],
    [grid_rect(0.0, 0.0, 40.0, 30.0), grid_rect(50.0, 0.0, 52.0, 30.0)],
  ]
  for field in fields {
    let snap = voronoi_of(4, 0.6, Snap).plan(field)
    let whole = voronoi_of(4, 0.6, Whole).plan(field)
    guard! snap.warnings is [only]
    assert_true(only.contains("could not be moved in by the web"))
    assert_eq(snap.told(), whole.told())
  }
}

///|
test "a voronoi keep-out too near the outline keeps its cells whole and the rest filled" {
  let field = [grid_rect(0.0, 0.0, 60.0, 40.0), grid_circle(6.0, 20.0, 4.5)]
  for case in [(9UL, 0.5), (0, 0.7), (3, 1.0)] {
    let plan = voronoi_of(case.0, case.1, Snap).plan(field)
    guard! plan.warnings is [first, ..]
    assert_true(first.contains("a keep-out could not be moved out"))
    assert_true(plan.counts().1 > 0)
    let mut right = false
    for c in plan.cells {
      assert_true(c.rim(field) >= grid_w - 1.0e-6)
      right = right || c.along(32).any(p => p.x >= 60.0 - 1.5 * grid_w)
    }
    assert_true(right)
  }
}

///|
test "voronoi corners are rounded, those the rim cuts too, and tight ones are told" {
  let field = [grid_rect(0.0, 0.0, 40.0, 30.0)]
  let sharp = voronoi_of(5, 0.6, Whole).plan(field)
  let round = voronoi_of(5, 0.6, Whole, corner_radius=0.5).plan(field)
  for s in sharp.cells {
    guard! round.cell(s.i, s.j) is Some(r)
    assert_true(r.area < s.area && r.area > 0.0)
    guard! r.loops is [ring]
    assert_true(@profile.Loop2Geom::is_closed(ring, GRID_OPEN_TOL))
    assert_true(close2(@profile.Loop2Geom::signed_area(ring), r.area))
  }
  let snap = voronoi_of(9, 0.5, Snap, corner_radius=1.0).plan(field)
  assert_true(snap.counts().1 > 0)
  for c in snap.cells {
    guard! c.loops is [ring]
    let arcs = ring.segs.filter(s => s is Arc(..)).length()
    assert_eq(2 * arcs, ring.segs.length())
  }
  let strip : Array[@values.Loop2] = [
    grid_rect(0.0, 0.0, 40.0, 10.0),
    {
      segs: [
        Arc(center=at2(20.0, 5.0), radius=3.0, start=0.0, sweep=@values.TAU),
      ],
    },
  ]
  let plan = voronoi_of(0, 0.5, Free, keepout_clip=Snap, corner_radius=1.0).plan(
    strip,
  )
  assert_true(plan.warnings.any(w => w.has_prefix("10 corners are sharp")))
}

///|
test "voronoi parameters out of range are refused" {
  let field = [grid_rect(0.0, 0.0, 20.0, 20.0)]
  for irregularity in [-0.1, 1.5, @double.not_a_number, @double.infinity] {
    let said = grid_refusal(voronoi_of(0, irregularity, Free), field)
    assert_true(said.contains("irregularity"))
  }
  for corner_radius in [-0.5, @double.not_a_number] {
    let said = grid_refusal(voronoi_of(0, 0.5, Free, corner_radius~), field)
    assert_true(said.contains("corner radius"))
  }
  let inset = grid_of(Voronoi, snap_inset=1)
  assert_true(grid_refusal(inset, field).contains("a snap inset is not for"))
}

///|
fn cell_of(
  profile : @values.Loop2,
  pitch_x : Double,
  pitch_y : Double,
  origin? : @values.Vec2,
  stagger~ : Double = 0.0,
  cell_angle~ : Double = 0.0,
  flip~ : Bool = false,
) -> SketchCell {
  { profile, origin, pitch_x, pitch_y, stagger, cell_angle, flip, }
}

///|
/// An L of lines with a half-circle cap on its stem, its origin at its zero.
fn capped_l(
  pitch_x : Double,
  pitch_y : Double,
  stagger~ : Double = 0.0,
  flip~ : Bool = false,
) -> SketchCell {
  let line = (a : (Double, Double), b : (Double, Double)) => {
    @values.Seg2::Line(a=at2(a.0, a.1), b=at2(b.0, b.1))
  }
  cell_of(
    {
      segs: [
        line((0.0, 0.0), (10.0, 0.0)),
        line((10.0, 0.0), (10.0, 4.0)),
        line((10.0, 4.0), (4.0, 4.0)),
        line((4.0, 4.0), (4.0, 10.0)),
        Arc(center=at2(2.0, 10.0), radius=2.0, start=0.0, sweep=half_turn),
        line((0.0, 10.0), (0.0, 0.0)),
      ],
    },
    pitch_x,
    pitch_y,
    origin=at2(0.0, 0.0),
    stagger~,
    flip~,
  )
}

///|
let capped_l_area : Double = 64.0 + 2.0 * half_turn

///|
/// A square cell of side 10 on pitch 12.
fn square_cell() -> SketchCell {
  cell_of(grid_rect(0.0, 0.0, 10.0, 10.0), 12.0, 12.0)
}

///|
fn sketched_of(
  clip : CellClip,
  keepout_clip? : CellClip,
  web~ : Double = 2.0,
  anchor~ : @values.Vec2 = at2(5.0, 5.0),
  angle~ : Double = 0.0,
  margin~ : Double = 0.0,
) -> CellGridSpec {
  grid_of(Hexagon, clip~, keepout_clip?, web~, anchor~, angle~, margin~)
}

///|
test "sketched square cells are kept whole or trimmed by the field and its keep-outs" {
  let field = [grid_rect(0.0, 0.0, 100.0, 100.0)]
  let holed = [field[0], grid_rect(40.0, 40.0, 60.0, 60.0)]
  let check = (
    field : Array[@values.Loop2],
    spec : CellGridSpec,
    counts : (Int32, Int32),
    area : Double,
  ) => {
    let plan = spec.plan_sketched(field, square_cell())
    assert_eq(plan.counts(), counts)
    assert_true(close2(plan.open_area(), area))
  }
  check(field, sketched_of(Whole), (64, 0), 6400.0)
  check(field, sketched_of(Free), (64, 17), 7056.0)
  check(holed, sketched_of(Whole), (60, 0), 6000.0)
  check(holed, sketched_of(Free), (60, 20), 6800.0)
  check(holed, sketched_of(Whole, keepout_clip=Free), (60, 3), 6144.0)
  check(field, sketched_of(Whole, margin=3.0), (49, 0), 4900.0)
  check(holed, sketched_of(Whole, margin=3.0), (40, 0), 4000.0)
  let round = [grid_circle(50.0, 50.0, 30.0)]
  check(round, sketched_of(Whole, anchor=at2(50.0, 50.0)), (13, 0), 1300.0)
}

///|
test "a notch a keep-out takes from a large cell drops it" {
  let side = 1.0e5
  let field = [
    grid_rect(-10.0, -10.0, 2.0 * side + 12.0, 2.0 * side + 12.0),
    grid_rect(side - 1.0, 4.9e4, side + 1.0, 4.9e4 + 2.0),
    grid_rect(2.0 * side + 1.0, 1.5e5, 2.0 * side + 3.0, 1.5e5 + 0.1),
  ]
  let cell = cell_of(grid_rect(0.0, 0.0, side, side), side + 2.0, side + 2.0)
  let plan = sketched_of(Whole, anchor=at2(side / 2.0, side / 2.0)).plan_sketched(
    field, cell,
  )
  let kept = plan.cells.map(c => (c.i, c.j))
  assert_true(
    kept.length() == 2 && kept.contains((0, 1)) && kept.contains((1, 0)),
  )
}

///|
test "a clipped piece is the cell's own only on one outline piece of its kind" {
  let one = (p : GridPiece, outline : Array[GridPiece]) => {
    cell_unchanged([([p], 1.0)], outline, 1.0)
  }
  let quarter = half_turn / 2.0
  let part = (from : Double, sweep : Double) => {
    GridPiece::arc(at2(0.0, 0.0), 10.0, from, sweep)
  }
  let outline = [part(0.0, 3.0 * quarter)]
  assert_true(one(part(0.0, quarter), outline))
  assert_true(one(part(half_turn, quarter), outline))
  assert_true(one(part(0.0, 3.0 * quarter), outline))
  assert_true(one(part(-1.0e-9, quarter), outline))
  assert_false(one(part(3.0 * quarter, quarter), outline))
  let square = [
    GridPiece::line(at2(0.0, 0.0), at2(10.0, 0.0)),
    GridPiece::line(at2(10.0, 0.0), at2(10.0, 10.0)),
  ]
  assert_true(one(GridPiece::line(at2(2.0, 0.0), at2(9.0, 1.0e-7)), square))
  assert_false(one(GridPiece::line(at2(5.0, 0.0), at2(10.0, 5.0)), square))
  assert_false(one(part(0.0, quarter), square))
}

///|
test "sketched cells are staggered, turned and mirrored about their origins" {
  let field = [grid_rect(0.0, 0.0, 100.0, 100.0)]
  let square = (stagger : Double) => {
    cell_of(grid_rect(0.0, 0.0, 10.0, 10.0), 12.0, 12.0, stagger~)
  }
  assert_eq(
    sketched_of(Whole).plan_sketched(field, square(0.5)).counts(),
    (64, 0),
  )
  assert_eq(
    sketched_of(Whole, anchor=at2(5.5, 5.0))
    .plan_sketched(field, square(0.3))
    .counts(),
    (60, 0),
  )
  let zero = at2(0.0, 0.0)
  for case in [(0.0, 42), (0.5, 39)] {
    let plan = sketched_of(Whole, anchor=zero).plan_sketched(
      field,
      capped_l(14.0, 16.0, stagger=case.0),
    )
    assert_eq(plan.counts(), (case.1, 0))
    assert_true(close2(plan.open_area(), case.1.to_double() * capped_l_area))
  }
  let turned = sketched_of(Whole, anchor=at2(50.0, 50.0)).plan_sketched(
    field,
    cell_of(
      grid_rect(0.0, 0.0, 10.0, 10.0),
      20.0,
      20.0,
      cell_angle=half_turn / 6.0,
    ),
  )
  assert_eq(turned.counts(), (25, 0))
  guard! turned.cell(0, 0) is Some(middle)
  for p in middle.corners() {
    assert_true(close2(apart2(p, at2(50.0, 50.0)), 5.0 * SQRT_2))
  }
  let mirrored = sketched_of(Whole, anchor=zero).plan_sketched(
    [grid_rect(-50.0, -50.0, 150.0, 150.0)],
    capped_l(22.0, 16.0, flip=true),
  )
  for case in [(0L, 0L, 0.0), (1, 0, 12.0), (0, 1, -10.0), (1, 1, 22.0)] {
    guard! mirrored.cell(case.0, case.1) is Some(cell)
    let mut lo = @double.infinity
    for p in cell.corners() {
      lo = fmin(lo, p.x)
    }
    assert_true(close2(lo, case.2))
    assert_true(cell.loops.all(l => @profile.Loop2Geom::signed_area(l) > 0.0))
  }
}

///|
test "the default origin is the centroid of the outline with its arcs" {
  let area = capped_l_area
  let pi = half_turn
  let cx = (40.0 * 5.0 + 24.0 * 2.0 + 2.0 * pi * 2.0) / area
  let cy = (40.0 * 2.0 + 24.0 * 7.0 + 2.0 * pi * (10.0 + 8.0 / (3.0 * pi))) /
    area
  let cell = cell_of(capped_l(14.0, 16.0).profile, 14.0, 16.0)
  let plan = sketched_of(Whole, anchor=at2(50.0, 50.0)).plan_sketched(
    [grid_rect(0.0, 0.0, 100.0, 100.0)],
    cell,
  )
  guard! plan.cell(0, 0) is Some(first)
  guard! first.corners() is [start, ..]
  assert_true(close2(start.x, 50.0 - cx) && close2(start.y, 50.0 - cy))
  // A very shallow arc still moves it by its cap.
  let (r, t) = (5.0e8, 8.0e-5)
  let arc = @values.Seg2::Arc(
    center=at2(2.0e4, 1000.0 - r * @det.cos(t / 2.0)),
    radius=r,
    start=pi / 2.0 - t / 2.0,
    sweep=t,
  )
  let (from, to) = (
    @profile.Seg2Geom::point_at(arc, 0.0),
    @profile.Seg2Geom::point_at(arc, 1.0),
  )
  let shallow = cell_of(
    {
      segs: [
        Line(a=at2(0.0, 0.0), b=at2(4.0e4, 0.0)),
        Line(a=at2(4.0e4, 0.0), b=from),
        arc,
        Line(a=to, b=at2(0.0, 0.0)),
      ],
    },
    5.0e4,
    1100.0,
  )
  let cap = r * r * t * t * t / 12.0
  let cy = (4.0e7 * 500.0 + cap * (1000.0 + 0.2 * r * (t / 2.0) * (t / 2.0))) /
    (4.0e7 + cap)
  let plan = sketched_of(Whole, anchor=at2(0.0, 0.0)).plan_sketched(
    [grid_rect(-3.0e4, -2.0e3, 3.0e4, 2.0e3)],
    shallow,
  )
  guard! plan.cell(0, 0) is Some(first)
  guard! first.corners() is [start, ..]
  assert_true(
    close2(start.x, -2.0e4, by=1.0e-5) && close2(start.y, -cy, by=1.0e-5),
  )
}

///|
test "sketched cells that overlap or come nearer than the web are refused" {
  let field = [grid_rect(0.0, 0.0, 100.0, 100.0)]
  let said = (cell : SketchCell, web : Double) => {
    grid_refusal(sketched_of(Whole, web~, anchor=at2(0.0, 0.0)), field, cell~)
  }
  assert_true(said(capped_l(8.0, 16.0), 2.0).contains("overlaps its neighbour"))
  assert_true(said(capped_l(5.0, 5.0), 2.0).contains("is larger than the"))
  for
    cell in [
      capped_l(19.0, 16.0, flip=true),
      capped_l(14.0, 6.0, stagger=0.5),
      cell_of(grid_rect(0.0, 0.0, 10.0, 10.0), 12.0, 9.0),
    ] {
    assert_true(said(cell, 2.0).contains("cell grid: the layout: "))
  }
  assert_eq(said(capped_l(14.0, 16.0), 3.9), "planned")
  assert_true(
    said(capped_l(14.0, 16.0), 4.5).contains(
      "a cell comes within 4.000000 mm of its neighbour",
    ),
  )
  // Cells that share an edge exactly do not overlap.
  let tiled = sketched_of(Whole, web=0.0).plan_sketched(
    field,
    cell_of(grid_rect(0.0, 0.0, 10.0, 10.0), 10.0, 10.0),
  )
  assert_eq(tiled.counts(), (100, 0))
}

///|
test "neighbours are counted in the disc of the reach without the cell itself" {
  let strip = (height : Double, pitch_y : Double) => {
    cell_of(grid_rect(0.0, 0.0, 0.5, height), 1.0, pitch_y)
  }
  let spec = sketched_of(Whole, web=0.5, anchor=at2(0.25, 499.9))
  let field = [grid_rect(0.0, 0.0, 10.0, 1000.0)]
  assert_eq(spec.plan_sketched(field, strip(999.8, 1001.0)).counts(), (10, 0))
  assert_true(
    grid_refusal(spec, field, cell=strip(1000.8, 2000.0)).contains(
      "neighbouring cells",
    ),
  )
  let far = cell_of(
    grid_rect(0.0, 0.0, 10.0, 10.0),
    12.0,
    12.0,
    origin=at2(-130.0, 0.0),
  )
  let plan = sketched_of(Whole).plan_sketched(
    [grid_rect(0.0, 0.0, 100.0, 100.0)],
    far,
  )
  assert_eq(plan.counts(), (64, 0))
}

///|
test "hostile sketched cells are refused" {
  let field = [grid_rect(0.0, 0.0, 100.0, 100.0)]
  let nan = @double.not_a_number
  let inf = @double.infinity
  let good = square_cell()
  let ring = (n : Int32) => {
    grid_ring(
      Array::makei(n, k => {
        let p = unit2(k.to_double() / n.to_double() * @values.TAU).scale(3.9)
        (p.x, p.y)
      }),
    )
  }
  let cells : Array[SketchCell] = [
    { ..good, pitch_x: nan, },
    { ..good, pitch_y: nan, },
    { ..good, pitch_x: 0.0, },
    { ..good, pitch_y: inf, },
    { ..good, pitch_x: -12.0, },
    { ..good, pitch_x: 1.0e12, },
    { ..good, stagger: nan, },
    { ..good, stagger: 1.5, },
    { ..good, stagger: -0.1, },
    { ..good, cell_angle: nan, },
    { ..good, cell_angle: 1.0e30, },
    { ..good, origin: Some(at2(nan, 0.0)), },
    { ..good, origin: Some(at2(1.0e12, 0.0)), },
    { ..good, profile: { segs: [], }, },
    { ..good, profile: { segs: good.profile.segs[:3].to_owned(), }, },
    {
      ..good,
      profile: grid_ring([(0.0, 0.0), (10.0, 10.0), (10.0, 0.0), (0.0, 10.0)]),
    },
    { ..good, profile: grid_ring([(0.0, 0.0), (10.0, 0.0)]), },
    { ..good, profile: grid_ring([(0.0, 0.0), (nan, 0.0), (10.0, 10.0)]), },
    { ..good, profile: grid_rect(0.0, 0.0, 1.0e10, 1.0e10), },
    { ..good, profile: grid_rect(0.0, 0.0, 3.0e6, 3.0e6), },
    { ..good, profile: conic_ring(3.0), },
    { ..good, profile: ring(300), },
  ]
  for cell in cells {
    assert_true(
      grid_refusal(sketched_of(Whole), field, cell~).contains("cell grid: the "),
    )
  }
  for
    spec in [
      sketched_of(Whole, web=nan),
      sketched_of(Whole, web=-1.0),
      sketched_of(Whole, web=1.0e12),
      sketched_of(Whole, angle=nan),
      sketched_of(Whole, anchor=at2(inf, 0.0)),
      sketched_of(Whole, margin=-1.0),
      sketched_of(Snap),
      sketched_of(Free, keepout_clip=Snap),
    ] {
    assert_true(grid_refusal(spec, field, cell=good) != "planned")
  }
  // A cell of many pieces gets fewer cells.
  let said = grid_refusal(
    sketched_of(Whole),
    [grid_rect(0.0, 0.0, 1740.0, 1740.0)],
    cell=cell_of(ring(256), 10.0, 10.0),
  )
  assert_true(said.contains("more than the 25000 allowed"))
}
