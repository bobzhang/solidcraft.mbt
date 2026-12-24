// Tests of the private parts of offsets. `crosses_itself` swept over the pieces' boxes,
// against the all-pairs original kept below: ported from
// `crates/sketch/src/offset_crossing_tests.rs`. The last two are parts of
// `crates/sketch/src/offset_topology_tests.rs`.

///|
priv struct OffsetLcg {
  mut state : UInt64
}

///|
fn OffsetLcg::next(self : OffsetLcg) -> Double {
  self.state = self.state * 6364136223846793005UL + 1442695040888963407UL
  (self.state >> 11).to_double() / 9007199254740992.0
}

///|
fn OffsetLcg::range(self : OffsetLcg, lo : Double, hi : Double) -> Double {
  lo + self.next() * (hi - lo)
}

///|
/// The original, every pair tested; with the pairs whose boxes overlap that it visited.
fn crosses_itself_old(outline : Array[Piece], touching : Bool) -> (Bool, Int32) {
  let n = outline.length()
  let mut boxed = 0
  if n < 2 || n > 1000 {
    return (false, 0)
  }
  let (tol, near) = crossing_tolerances(outline)
  for i in 0..<n {
    for j in (i + 1)..<n {
      let (x, y) = (outline[i], outline[j])
      if x.bounds().apart(y.bounds(), tol) {
        continue
      }
      boxed += 1
      let neighbours = j == i + 1 || (i == 0 && j == n - 1)
      if x.crosses(y, tol, near, touching && !neighbours) {
        return (true, boxed)
      }
    }
  }
  (false, boxed)
}

///|
fn line_piece(a : @values.Vec2, b : @values.Vec2) -> Piece {
  { shape: Line(a~, b~), a, b, ccw: None, }
}

///|
fn arc_piece(
  c : @values.Vec2,
  r : Double,
  start : Double,
  sweep : Double,
) -> Piece {
  let at = (t : Double) => {
    @values.vec2(c.x + r * @det.cos(t), c.y + r * @det.sin(t))
  }
  {
    shape: Round(c~, r~, start~, sweep~),
    a: at(start),
    b: at(start + sweep),
    ccw: Some(sweep >= 0.0),
  }
}

///|
fn polygon(points : Array[@values.Vec2]) -> Array[Piece] {
  points.mapi((i, p) => line_piece(p, points[(i + 1) % points.length()]))
}

///|
/// Both answers, the same on `touching` either way. The pairs the sweep lists, those of
/// them whose boxes overlap, and as many as overlap at all.
fn both(outline : Array[Piece]) -> (Int32, Int32, Int32) raise {
  let mut boxed_old = 0
  for touching in [false, true] {
    let (old, boxed) = crosses_itself_old(outline, touching)
    boxed_old = boxed
    assert_eq(
      crosses_itself(outline, touching),
      old,
      msg="touching \{touching}",
    )
    if touching && old {
      // An answer found early stops both: only a full pass has counts to compare.
      return (0, 0, 0)
    }
  }
  if outline.length() < 2 || outline.length() > 1000 {
    return (0, 0, 0)
  }
  let (tol, _) = crossing_tolerances(outline)
  let boxes = outline.map(p => p.bounds())
  let mut pairs = 0
  let mut boxed = 0
  for i, partners in sweep_partners(boxes, tol) {
    pairs += partners.length()
    for j in partners {
      if !boxes[i].apart(boxes[j], tol) {
        boxed += 1
      }
    }
  }
  assert_eq(boxed, boxed_old)
  (pairs, boxed, boxed_old)
}

///|
test "random polygons and arcs agree" {
  let rng : OffsetLcg = { state: 0x5eed0ff5UL, }
  for case in 0..<600 {
    let n = 2 + (rng.next() * 14.0).to_int()
    // Some on a coarse grid so that ends, overlaps and boxes meet exactly.
    let grid = case % 3 == 0
    let points = Array::makei(n, _ => {
      let x = rng.range(-10.0, 10.0)
      let y = rng.range(-10.0, 10.0)
      if grid {
        @values.vec2(x.round(), y.round())
      } else {
        @values.vec2(x, y)
      }
    })
    let outline = polygon(points)
    if case % 2 == 0 {
      for k in 0..<outline.length() {
        if rng.next() < 0.3 {
          let x = rng.range(-8.0, 8.0)
          let y = rng.range(-8.0, 8.0)
          let r = rng.range(0.1, 6.0)
          let start = rng.range(0.0, 6.0)
          let sweep = rng.range(-6.0, 6.0)
          outline[k] = arc_piece(@values.vec2(x, y), r, start, sweep)
        }
      }
    }
    both(outline) |> ignore
  }
}

///|
/// A point of a ring at the share `i / n` of a turn.
fn on_ring(i : Int32, n : Int32, r : (Double) -> Double) -> @values.Vec2 {
  let t = i.to_double() / n.to_double() * @values.TAU
  @values.vec2(r(t) * @det.cos(t), r(t) * @det.sin(t))
}

///|
test "simple rings agree and are not crossing" {
  for n in [3, 4, 7, 50, 999, 1000] {
    let outline = polygon(Array::makei(n, i => on_ring(i, n, _ => 50.0)))
    assert_false(crosses_itself(outline, true))
    both(outline) |> ignore
  }
}

///|
test "edge cases agree" {
  let v = @values.vec2
  let line = line_piece
  let arc = arc_piece
  let square = [v(0.0, 0.0), v(4.0, 0.0), v(4.0, 4.0), v(0.0, 4.0)]
  let cases = [
    polygon([v(0.0, 0.0), v(4.0, 4.0), v(4.0, 0.0), v(0.0, 4.0)]),
    // Two lines along one another.
    [
      line(v(0.0, 0.0), v(4.0, 0.0)),
      line(v(2.0, 0.0), v(6.0, 0.0)),
      line(v(6.0, 0.0), v(6.0, 3.0)),
      line(v(6.0, 3.0), v(0.0, 0.0)),
    ],
    // Duplicated and zero-length pieces.
    [
      line(v(0.0, 0.0), v(4.0, 0.0)),
      line(v(0.0, 0.0), v(4.0, 0.0)),
      line(v(4.0, 0.0), v(4.0, 0.0)),
      line(v(4.0, 0.0), v(0.0, 0.0)),
    ],
    polygon([v(1.0, 1.0), v(1.0, 1.0), v(1.0, 1.0)]),
    polygon(square),
    // A full circle with its own arcs.
    [
      arc(v(0.0, 0.0), 3.0, 0.0, @values.TAU),
      arc(v(0.0, 0.0), 3.0, 0.0, @values.TAU),
    ],
    [
      arc(v(0.0, 0.0), 3.0, 0.0, 3.0),
      arc(v(2.0, 0.0), 3.0, 2.0, 3.0),
      line(v(5.0, 5.0), v(-5.0, -5.0)),
    ],
    // An arc whose box is much larger than its ends.
    [arc(v(0.0, 0.0), 10.0, 0.0, 3.0), line(v(-9.0, 5.0), v(9.0, 5.0))],
  ]
  // Boxes a hair either side of the tolerance (about 1e-9 of the extent 20) from
  // touching.
  for gap in [0.0, 1.0e-12, 1.0e-10, 2.0e-8, 1.9e-8, 2.1e-8, 1.0e-6, 1.0e-3] {
    cases.push([
      line(v(0.0, 0.0), v(10.0, 0.0)),
      line(v(10.0 + gap, 1.0), v(20.0, 1.0)),
      line(v(20.0, 1.0), v(20.0, 5.0)),
      line(v(20.0, 5.0), v(0.0, 0.0)),
    ])
  }
  // Non-finite and huge coordinates fall back to every pair.
  for
    bad in [
      @double.not_a_number, @double.infinity, @double.neg_infinity, 1.0e300, -1.0e300,
      @double.max_value, 1.0e-300,
    ] {
    for at in 0..<4 {
      let pts = square.copy()
      pts[at] = v(bad, pts[at].y)
      cases.push(polygon(pts))
      let pts = square.copy()
      pts[at] = v(pts[at].x, bad)
      cases.push(polygon(pts))
    }
    let rest = [line(v(0.0, 0.0), v(1.0, 1.0)), line(v(1.0, 1.0), v(2.0, 0.0))]
    cases.push([arc(v(0.0, 0.0), bad, 0.0, 3.0), ..rest])
    cases.push([arc(v(bad, 0.0), 1.0, 0.0, 3.0), ..rest])
  }
  cases.push([
    arc(v(0.0, 0.0), -2.0, 0.0, 3.0),
    line(v(0.0, 0.0), v(1.0, 1.0)),
    line(v(1.0, 1.0), v(2.0, 0.0)),
  ])
  for case in cases {
    both(case) |> ignore
  }
}

///|
test "the piece limits are kept" {
  for n in [0, 1, 2, 3, 1000, 1001, 1200] {
    let outline = polygon(
      Array::makei(n, i => @values.vec2(i.to_double(), (i * i % 7).to_double())),
    )
    both(outline) |> ignore
    if n < 2 || n > 1000 {
      assert_false(crosses_itself(outline, true))
    }
  }
}

///|
/// On a wavy ring, like a gear or a lettering outline.
test "the sweep visits far fewer pairs" {
  let outline = polygon(
    Array::makei(1000, i => {
      on_ring(i, 1000, t => 40.0 + 6.0 * @det.sin(12.0 * t))
    }),
  )
  let (pairs, boxed, boxed_old) = both(outline)
  assert_eq(boxed, boxed_old)
  assert_true(pairs > 0 && pairs * 20 < 1000 * 999 / 2, msg="\{pairs}")
}

///|
test "an exhausted identity counter refuses, and taken ids are passed over" {
  let sk = Sketch::new()
  sk.counters["o"] = 0xffffffffffffffffUL
  let before = sk.copy()
  let refused = try sk.fresh("o") catch {
    _ => true
  } noraise {
    _ => false
  }
  assert_true(refused && sk == before)
  let wide = Sketch::new()
  for i in 1..<=2048 {
    wide.add_point(@values.vec2(i.to_double(), 1.0), id="o\{i}") |> ignore
  }
  assert_eq(wide.fresh("o"), "o2049")
}

///|
test "a driven polygon offset reads the sources its ids name" {
  let n = 520
  let sk = Sketch::new()
  let at = (i : Int32) => on_ring(i, n, _ => 30.0)
  let nodes = []
  for i in 0..<n {
    nodes.push(sk.add_point(at(i)))
  }
  let sources = []
  let outputs = []
  for i in 0..<n {
    sk.add_line_pts(nodes[i], nodes[(i + 1) % n], id="edge\{i}") |> ignore
    sources.push(("edge\{i}", true))
  }
  for i in 0..<n {
    let (p, q) = (sk.add_point(at(i)), sk.add_point(at(i + 1)))
    sk.add_line_pts(p, q, id="out\{i}") |> ignore
    outputs.push("out\{i}")
  }
  sk.offsets.push({
    sources,
    outputs,
    distance: 2.0,
    closed: true,
    free_ends: false,
    topology: None,
  })
  sk.refresh_offsets()
  sk.add_constraint(OffsetDistance(output="out0", value=2.0, reverse=false))
  |> ignore
  sk.constraints[0].driven = true
  guard! sk.driven_offsets() is [(0, driven)]
  assert_eq(
    driven.reads().1,
    sources.map(s => sk.curve_index(s.0).unwrap_or(-1)),
  )
  sk.refresh_offsets()
}
