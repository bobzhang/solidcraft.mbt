// The tests of `crates/sketch/src/freeform_offset/trim.rs`: trimmed offsets of splines
// and chains, the compact offset of an open spline, and the sweeps of the proof and of
// the clearance test against the full scans they replaced, kept below.

///|
fn add_spline(
  sk : Sketch,
  coords : Array[(Double, Double)],
  control~ : Bool = false,
  periodic~ : Bool = false,
) -> Int32 raise {
  let pts = coords.map(p => sk.add_point(v(p.0, p.1)))
  sk.add_curve(CurveKind::spline(pts, control~, periodic~))
}

///|
fn one_spline(
  coords : Array[(Double, Double)],
  control~ : Bool = false,
  periodic~ : Bool = false,
) -> (Sketch, Int32) raise {
  let sk = Sketch::new()
  let c = add_spline(sk, coords, control~, periodic~)
  (sk, c)
}

///|
/// The source sampled densely, apart from the code under test.
fn dense(segs : Array[@values.Seg2], n : Int32) -> Array[@values.Vec2] {
  let out = []
  for s in segs {
    for j in 0..<=n {
      out.push(s.point_at(j.to_double() / n.to_double()))
    }
  }
  out
}

///|
fn nearest_sample(samples : Array[@values.Vec2], p : @values.Vec2) -> Double {
  let mut best = @double.infinity
  for q in samples {
    let (x, y) = (q.x - p.x, q.y - p.y)
    let d = x * x + y * y
    if d < best {
      best = d
    }
  }
  best.sqrt()
}

///|
fn chain_pieces(
  sk : Sketch,
  order : Array[(Int32, Bool)],
) -> Array[@values.Seg2] {
  let out = []
  order.each(o => out.append(sk.exact_pieces(o.0)))
  out
}

///|
/// Every output curve stays the distance from the source, and when `closed` every
/// output end meets another one's.
fn check_offset(
  sk : Sketch,
  source : Array[@values.Seg2],
  curves : Array[Int32],
  distance : Double,
  closed~ : Bool,
) -> Unit raise {
  let samples = dense(source, 4000)
  let ends = []
  for c in curves {
    let segs = sk.exact_pieces(c)
    for seg in segs {
      for j in 0..<=16 {
        let p = seg.point_at(j.to_double() / 16.0)
        let found = nearest_sample(samples, p)
        if !((found - distance).abs() < OFFSET_TOLERANCE) {
          fail("distance \{found}, not \{distance}, at (\{p.x}, \{p.y})")
        }
      }
    }
    ends.push(segs[0].point_at(0.0))
    ends.push(segs[segs.length() - 1].point_at(1.0))
  }
  if closed {
    for e in ends {
      let met = ends.filter(o => o.dist(e) < 1.0e-9).length()
      if met < 2 {
        fail("an output end at (\{e.x}, \{e.y}) joins nothing")
      }
    }
  }
}

///|
fn unlinked(out : FreeformOffsetOutput) -> Array[Int32] raise {
  match out {
    Unlinked(curves) => curves
    Linked(c) => fail("curve \{c} is linked")
  }
}

///|
/// A cookie cutter's outline: a closed spline whose notch near (4.2, 36) bends with a
/// radius of about 0.3 mm.
let cookie_outline : Array[(Double, Double)] = [
  (0.0, 0.0),
  (-1.6, 12.8),
  (-7.4, 23.4),
  (-4.8, 26.6),
  (-8.6, 39.0),
  (2.8, 41.6),
  (4.2, 36.0),
  (11.8, 43.2),
  (17.2, 43.2),
  (37.2, 24.6),
  (38.6, 23.0),
  (35.8, 16.4),
  (35.8, 0.0),
  (24.2, 0.0),
  (9.6, 0.0),
  (0.0, 0.0),
]

///|
/// Two splines of 130 fit points each, the halves of an ellipse.
test "a chain with too many pieces names its count the limit and the remedy" {
  let sk = Sketch::new()
  let points = Array::makei(258, i => {
    let a = i.to_double() / 258.0 * @values.TAU
    sk.add_point(v(20.0 * @det.cos(a), 12.5 * @det.sin(a)))
  })
  let upper = sk.add_curve(CurveKind::spline(points[:130].to_owned()))
  let lower = sk.add_curve(CurveKind::spline([..points[129:], points[0]]))
  let order = [(upper, true), (lower, true)]
  let pieces = chain_pieces(sk, order).length()
  assert_true(sk.exact_pieces(upper).length() <= MAX_PIECES)
  assert_true(pieces > MAX_PIECES)
  let before = sk.copy()
  let error = why(() => sk.offset_freeform_chain(order, -0.5) |> ignore)
  for
    part in [
      "pick fewer curves",
      "only the selected curves",
      "\{pieces} pieces",
      "at most \{MAX_PIECES}",
      "sketch.spline.fit_tolerance",
      "Chain",
    ] {
    assert_true(error.contains(part))
  }
  assert_true(sk == before)
}

///|
test "trimmed offset of closed spline with tight notch" {
  let (sk, source) = one_spline(cookie_outline, periodic=true)
  let before = sk.copy()
  let curves = unlinked(sk.offset_freeform(source, true, 1.26))
  assert_true(sk.freeform_offsets.is_empty())
  assert_true(sk.points[:before.points.length()].to_owned() == before.points)
  let exact = sk.exact_pieces(source)
  check_offset(sk, exact, curves, 1.26, closed=true)
  // The corner left where the loop was cut is the full distance from the source.
  guard! sk.curves[curves[0]].kind is Spline(pts=[first, ..], ..)
  let corner = nearest_sample(dense(exact, 4000), sk.points[first].pos)
  assert_true((corner - 1.26).abs() < 1.0e-6)
}

///|
/// A closed clamped spline whose first and last control points coincide has a corner at
/// its seam: rounded where it is outer, trimmed where it is inner.
test "closed spline with a corner at its seam offsets both ways" {
  let base = Sketch::new()
  let pts = [
    (0.0, 0.0),
    (10.0, -15.0),
    (30.0, -20.0),
    (45.0, 0.0),
    (30.0, 20.0),
    (10.0, 15.0),
  ].map(p => base.add_point(v(p.0, p.1)))
  pts.push(pts[0])
  let nurbs : Nurbs = {
    knots: [0.0, 0.0, 0.0, 0.0, 0.25, 0.5, 0.75, 1.0, 1.0, 1.0, 1.0],
    weights: [],
  }
  let source = base.add_curve(CurveKind::spline(pts, control=true, nurbs~))
  let exact = base.exact_pieces(source)
  for distance in [2.0, -2.0] {
    let sk = base.copy()
    let curves = unlinked(sk.offset_freeform(source, true, distance))
    check_offset(sk, exact, curves, 2.0, closed=true)
  }
}

///|
let wavy : Array[(Double, Double)] = [
  (0.0, 0.0),
  (10.0, 5.0),
  (20.0, -3.0),
  (30.0, 4.0),
  (40.0, 0.0),
]

///|
fn held_points(sk : Sketch, c : Int32) -> Int32 {
  sk.curves[c].kind.point_ids().length()
}

///|
fn set_chain_distance(sk : Sketch, distance : Double) -> Unit {
  sk.freeform_chain_offsets[0] = { ..sk.freeform_chain_offsets[0], distance, }
}

///|
/// One compact spline over the source's own pieces, where the linked offset has a node
/// for every halved span. It moves in place when its distance changes.
test "a single open spline offsets to one compact spline" {
  for control in [false, true] {
    for d in [2.0, -2.0, 0.5] {
      let (sk, source) = one_spline(wavy, control~)
      let linked = sk.copy()
      let plain = linked.add_freeform_offset(source, true, d)
      let curves = unlinked(sk.offset_freeform(source, true, d))
      assert_eq(curves.length(), 1)
      assert_true(held_points(sk, curves[0]) < held_points(linked, plain))
      let exact = sk.exact_pieces(source)
      check_offset(sk, exact, curves, d.abs(), closed=false)
      let id = sk.curves[curves[0]].id
      sk.record_freeform_chain_offset([(source, true)], curves, d)
      set_chain_distance(sk, 0.75 * d)
      sk.refresh_freeform_chain_offsets()
      guard! sk.curve_index(id) is Some(again)
      check_offset(sk, exact, [again], 0.75 * d.abs(), closed=false)
    }
  }
}

///|
/// The wavy spline and its compact offset, kept with it: the sketch, the source and the
/// offset.
fn compact(d : Double) -> (Sketch, Int32, Int32) raise {
  let (sk, source) = one_spline(wavy)
  let curves = unlinked(sk.offset_freeform(source, true, d))
  sk.record_freeform_chain_offset([(source, true)], curves, d)
  (sk, source, curves[0])
}

///|
fn shape_places(sk : Sketch, c : Int32) -> Array[@values.Vec2] {
  sk.curves[c].kind.point_ids().map(p => sk.points[p].pos)
}

///|
/// What did not change is looked up, not fitted and proven again: also the first time
/// after the offset is made. A new distance or a moved source is fitted once.
test "a compact offset rebuilds from the cache while its source and distance stay" {
  // Other tests may have made these very offsets.
  fit_cache.entries.clear()
  let (sk, _, output) = compact(2.0)
  let made = shape_places(sk, output)
  let start = fit_cache.fits.val
  let fits = () => {
    sk.refresh_freeform_chain_offsets()
    fit_cache.fits.val - start
  }
  assert_eq((fits(), fits()), (0, 0))
  assert_eq(shape_places(sk, output), made)
  set_chain_distance(sk, 1.5)
  assert_eq((fits(), fits()), (1, 1))
  guard! sk.curves[0].kind is Spline(pts~, ..)
  sk.points[pts[2]].pos = v(20.0, -1.0)
  assert_eq(fits(), 2)
  let cached = shape_places(sk, output)
  assert_eq(fits(), 2)
  assert_eq(shape_places(sk, output), cached)
  // What is looked up is the fitted curve, point for point.
  fit_cache.entries.clear()
  assert_eq(fits(), 3)
  assert_eq(shape_places(sk, output), cached)
  check_offset(sk, sk.exact_pieces(0), [output], 1.5, closed=false)
}

///|
test "a point is beyond a cubic only when all of it is farther than the tolerance" {
  let cubic : Cubic = {
    p0: v(0.0, 0.0),
    p1: v(1.0, 2.0),
    p2: v(3.0, 2.0),
    p3: v(4.0, 0.0),
  }
  let top = cubic.seg().point_at(0.5)
  for
    c in [
      (0.0, 1.0e-3, false),
      (0.9e-3, 1.0e-3, false),
      (1.1e-3, 1.0e-3, true),
      (0.5, 1.0e-3, true),
      (-0.5, 0.4, true),
    ] {
    let (above, tolerance, clear) = c
    assert_eq(beyond(top + v(0.0, above), cubic, tolerance), clear)
  }
  assert_false(beyond(cubic.p3 + v(1.0e-4, 0.0), cubic, 1.0e-3))
  let side = cubic.seg().point_at(0.2)
  assert_false(beyond(side + v(-1.0e-4, 1.0e-4), cubic, 1.0e-3))
}

///|
test "a compact offset is an offset's curve and takes no tangent handles" {
  let (sk, source, output) = compact(2.0)
  assert_true(sk.curve_locked(output))
  assert_false(sk.curve_locked(source))
  sk.add_missing_spline_handles()
  assert_true(sk.curves[output].kind is Spline(handles=[], ..))
  assert_true(sk.curves[source].kind is Spline(handles=[_, ..], ..))
}

///|
test "a compact offset removed takes its own points" {
  let (sk, source, output) = compact(2.0)
  guard! sk.curves[output].kind.ends() is Some((_, end))
  sk.remove_points([end])
  assert_eq(sk.curves.length(), 1)
  assert_eq(held_points(sk, source), 5)
  // The origin and the source's own.
  assert_eq(sk.points.length(), 6)
}

///|
test "untrimmed offsets stay linked and inward is unchanged" {
  let (sk, source) = one_spline(cookie_outline, periodic=true)
  assert_true(sk.offset_freeform(source, true, -1.26) is Linked(_))
  assert_eq(sk.freeform_offsets.length(), 1)
}

///|
test "trimmed offset of open spline hairpin" {
  let (sk, source) = one_spline([
    (-25.0, -26.0),
    (2.6, 3.0),
    (10.9, 10.7),
    (-13.9, -3.8),
  ])
  let curves = unlinked(sk.offset_freeform(source, true, 0.6))
  check_offset(sk, sk.exact_pieces(source), curves, 0.6, closed=false)
}

///|
/// A closed chain of cubic Bézier curves, the way SVG outlines import: for each its two
/// handles and its end, from the end of the one before.
fn chain_of(
  beziers : Array[Array[(Double, Double)]],
) -> (Sketch, Array[(Int32, Bool)]) raise {
  let sk = Sketch::new()
  let add = (p : (Double, Double)) => sk.add_point(v(p.0, p.1))
  let last = beziers.length() - 1
  let first = add(beziers[last][2])
  let mut start = first
  let order = []
  for k, b in beziers {
    let (h0, h1) = (add(b[0]), add(b[1]))
    let end = if k == last { first } else { add(b[2]) }
    let kind = CurveKind::spline([start, h0, h1, end], control=true)
    order.push((sk.add_curve(kind), true))
    start = end
  }
  (sk, order)
}

///|
test "an offset of a smooth closed chain keeps its periodic fit" {
  let (sk, order) = chain_of([
    [(30.0, 8.0), (14.0, 16.0), (0.0, 16.0)],
    [(-12.0, 16.0), (-30.0, 10.0), (-30.0, 0.0)],
    [(-30.0, -9.0), (-14.0, -16.0), (0.0, -16.0)],
    [(16.0, -16.0), (30.0, -12.0), (30.0, 0.0)],
  ])
  let outputs = sk.offset_freeform_chain(order, -3.0)
  guard! outputs is [rim]
  sk.record_freeform_chain_offset(order, outputs, -3.0)
  let nodes = () => {
    guard! sk.curves[rim].kind is Spline(pts~, periodic=true, ..)
    guard! pts is [first, .. inner, last]
    assert_eq(first, last)
    assert_false(inner.contains(first))
    pts
  }
  let pts = nodes()
  // An older output, not periodic and with fewer nodes, is made again.
  sk.curves[rim].kind = CurveKind::spline([pts[0], ..pts[3:]])
  sk.refresh_freeform_chain_offsets()
  sk.validate_periodic_splines()
  nodes() |> ignore
}

///|
test "a single closed bezier piece can make a periodic offset" {
  let sk = Sketch::new()
  let pts = [(0.0, 0.0), (20.0, 0.0), (0.0, 40.0), (-20.0, 0.0)].map(p => {
    sk.add_point(v(p.0, p.1))
  })
  pts.push(pts[0])
  let source = sk.add_curve(CurveKind::spline(pts, control=true, degree=4))
  guard! sk.offset_freeform_chain([(source, true)], -1.0) is [rim]
  assert_true(sk.curves[rim].kind is Spline(periodic=true, ..))
}

///|
/// An outline like an imported SVG: real corners both ways, a joint with a tiny kink,
/// and a handle without length.
fn bezier_chain() -> (Sketch, Array[(Int32, Bool)]) raise {
  chain_of([
    [(10.0, -5.0), (20.0, -5.0), (30.0, 0.0)],
    [(35.0, 10.0), (35.0, 20.0), (30.0, 30.0)],
    // A few thousandths of a degree off the tangent it comes in with.
    [(25.0 + 0.0002, 40.0), (10.0, 40.0), (5.0, 35.0)],
    [(4.0, 31.0), (8.0, 20.0), (8.0, 20.0)],
    [(0.0, 15.0), (-5.0, 5.0), (0.0, 0.0)],
  ])
}

///|
test "chain offset rounds outer corners and trims inner ones" {
  for distance in [1.26, -1.26] {
    let (sk, order) = bezier_chain()
    let before = sk.copy()
    let source = chain_pieces(sk, order)
    let curves = sk.offset_freeform_chain(order, distance)
    assert_true(sk.points[:before.points.length()].to_owned() == before.points)
    check_offset(sk, source, curves, distance.abs(), closed=true)
    // An outer corner is rounded on each side.
    assert_true(curves.any(c => sk.curves[c].kind is Arc(..)))
  }
}

///|
/// A handle without length far off its curve's line curls the curve's end sharply, right
/// before a corner, on both sides.
test "sharply curling zero handle at a corner" {
  let beziers = [
    [(10.0, -5.0), (20.0, -5.0), (30.0, 0.0)],
    [(35.0, 10.0), (35.0, 20.0), (30.0, 30.0)],
    [(25.0, 40.0), (10.0, 40.0), (5.0, 35.0)],
    [(2.0, 32.0), (8.0, 20.0), (8.0, 20.0)],
    [(0.0, 15.0), (-5.0, 5.0), (0.0, 0.0)],
  ]
  for distance in [0.5, -0.5, 1.26, -1.26, 3.0, -3.0] {
    let (sk, order) = chain_of(beziers)
    let source = chain_pieces(sk, order)
    let curves = sk.offset_freeform_chain(order, distance)
    check_offset(sk, source, curves, distance.abs(), closed=true)
  }
}

///|
/// One hairpin piece whose offset folds near its open end without crossing back.
test "untrimmable fold reports the bend" {
  let (sk, source) = one_spline([(0.0, 0.0), (10.0, 0.0), (10.2, 0.4)])
  let before = sk.copy()
  if refusal_of(() => sk.offset_freeform(source, true, 5.0) |> ignore)
    is Some(error) {
    assert_true(error.text().contains("bend"))
    assert_true(sk == before)
  }
}

///|
/// The last two control points nearly meet, so the spline ends in a hook far smaller
/// than the distance. On its inner side the offset folds and runs back over the source
/// without crossing the rest: it is cut back where it stops being the distance away.
test "a hook at an open splines end is trimmed from its offset" {
  for last in [(19.996, 0.003), (19.9, 0.01), (19.0, 0.1)] {
    let (sk, source) = one_spline(
      [(0.0, 0.0), (10.0, 1.0), (20.0, 0.0), last],
      control=true,
    )
    let curves = match sk.offset_freeform(source, true, 0.5) {
      Unlinked(curves) => curves
      Linked(c) => [c]
    }
    check_offset(sk, sk.exact_pieces(source), curves, 0.5, closed=false)
    // Only the hook is trimmed.
    assert_true(
      curves.any(c => {
        sk
        .exact_pieces(c)
        .any(g => fmax(g.point_at(0.0).x, g.point_at(1.0).x) > 18.0)
      }),
    )
  }
}

///|
/// Control splines from a random walk, with a hook at the start, the end or both, to
/// either side: what is kept between the cuts is the distance from all of the source,
/// also where its other end comes back near.
test "a cut back offset keeps its distance from the whole spline" {
  let rng : OffsetLcg = { state: 0x2545f4914f6cdd1dUL, }
  let hook = (a : @values.Vec2, b, len, turn) => {
    let along = (b - a).normalized().unwrap_or(v(1.0, 0.0))
    a + rotate(along, turn).scale(len)
  }
  let mut cut = 0
  for case in 0..<48 {
    let count = 5 + (rng.next() * 5.0).to_int()
    let mut at = v(0.0, 0.0)
    let mut heading = rng.next() * @values.TAU
    let mut pts = [at]
    for _ in 1..<count {
      heading += (rng.next() - 0.5) * 2.6
      at = at + from_angle(heading).scale(3.0 + rng.next() * 4.0)
      pts.push(at)
    }
    if case % 3 != 1 {
      let len = 0.002 + rng.next() * 0.8
      pts = [hook(pts[0], pts[1], len, (rng.next() - 0.5) * 1.2), ..pts]
    }
    if case % 3 != 0 {
      let n = pts.length()
      let len = 0.002 + rng.next() * 0.8
      pts.push(hook(pts[n - 1], pts[n - 2], len, (rng.next() - 0.5) * 1.2))
    }
    let (sk, source) = one_spline(pts.map(p => (p.x, p.y)), control=true)
    let exact = dense(sk.exact_pieces(source), 1000)
    let size = 0.3 + rng.next() * 1.7
    for d in [size, -size] {
      let raw = PlainOffset::of_chain(sk, [(source, true)], d) catch {
        _ => continue
      }
      let us = raw.samples()
      let points = raw.points(us)
      let found = raw.crossings(us, points) catch { _ => continue }
      guard raw.free_ends(us, raw.sources(us), found) is Some((lo, hi)) else {
        continue
      }
      cut += 1
      for k in 0..<=200 {
        let q = raw.point(lo + (hi - lo) * k.to_double() / 200.0)
        assert_true(nearest_sample(exact, q) >= d.abs() - 0.004)
      }
    }
  }
  assert_true(cut >= 8)
}

///|
/// A gentle span, then one ending in a hook far tighter than the distance.
test "a fold refusal names the curve of the chain it is on" {
  let sk = Sketch::new()
  let p = [
    (0.0, 0.0),
    (10.0, 1.0),
    (20.0, 0.0),
    (30.0, 0.0),
    (40.0, 1.0),
    (50.0, 0.0),
    (49.996, 0.003),
  ].map(p => sk.add_point(v(p.0, p.1)))
  let gentle = sk.add_curve(CurveKind::spline(p[:4].to_owned(), control=true))
  let hooked = sk.add_curve(CurveKind::spline(p[3:].to_owned(), control=true))
  let order = [(gentle, true), (hooked, true)]
  let mut named = 0
  for d in [0.5, -0.5] {
    let raw = PlainOffset::of_chain(sk, order, d)
    let error = sk.explain_fold(order, raw, raw.samples(), Invalid("x")).text()
    if error.contains("tightest bend") {
      let curve = sk.curves[hooked].id
      assert_true(error.contains("on that side of \{curve} ("))
      named += 1
    }
  }
  // The hook folds the offset on its inner side only.
  assert_eq(named, 1)
}

///|
test "hostile offsets never panic" {
  let (sk, source) = one_spline(cookie_outline, periodic=true)
  let (chain, order) = bezier_chain()
  let reversed = order.rev().map(o => (o.0, !o.1))
  for
    d in [
      @double.not_a_number, @double.infinity, 0.0, 1.0e-12, 1.0e6, -1.0e6, 50.0,
      -50.0, 19.0, 1.26, -1.8, 1.8,
    ] {
    for forward in [true, false] {
      refusal_of(() => sk.copy().offset_freeform(source, forward, d) |> ignore)
      |> ignore
      let order = if forward { order } else { reversed }
      refusal_of(() => chain.copy().offset_freeform_chain(order, d) |> ignore)
      |> ignore
    }
  }
  why(() => chain.copy().offset_freeform_chain([], 1.0) |> ignore) |> ignore
}

///|
/// A spline and the line that closes it.
fn spline_and_line() -> (Sketch, Array[(Int32, Bool)]) raise {
  let (sk, spline) = one_spline([
    (-20.0, 0.0),
    (-10.0, 15.0),
    (10.0, 15.0),
    (20.0, 0.0),
  ])
  let pts = sk.curves[spline].kind.point_ids()
  let line = sk.add_line_pts(pts[3], pts[0])
  (sk, [(spline, true), (line, true)])
}

///|
test "a trimmed chain offset is rebuilt at its distance" {
  let (sk, order) = spline_and_line()
  let source = chain_pieces(sk, order)
  let curves = sk.offset_freeform_chain(order, 1.0)
  sk.record_freeform_chain_offset(order, curves, 1.0)
  let ids = curves.map(c => sk.curves[c].id)
  check_offset(sk, source, curves, 1.0, closed=true)
  set_chain_distance(sk, 2.0)
  sk.refresh_freeform_chain_offsets()
  assert_true(ids.all(id => sk.curve_index(id) is Some(_)))
  check_offset(sk, source, curves, 2.0, closed=true)
}

///|
/// A line, an arc tangent to it (a quarter turn about (20, 10)) and a spline, cornered
/// where the spline meets them.
fn line_arc_spline() -> (Sketch, Array[(Int32, Bool)]) raise {
  let sk = Sketch::new()
  let a = sk.add_point(v(0.0, 0.0))
  let b = sk.add_point(v(20.0, 0.0))
  let c = sk.add_point(v(20.0, 10.0))
  let e = sk.add_point(v(30.0, 10.0))
  let line = sk.add_line_pts(a, b)
  let arc = sk.add_curve(Arc(c~, a=b, b=e))
  let p = sk.add_point(v(25.0, 25.0))
  let q = sk.add_point(v(5.0, 22.0))
  let spline = sk.add_curve(CurveKind::spline([e, p, q, a]))
  (sk, [(line, true), (arc, true), (spline, true)])
}

///|
/// The kept stretches of the offset of a chain, fitted as offsets were made once.
fn legacy_fit(
  sk : Sketch,
  order : Array[(Int32, Bool)],
  distance : Double,
) -> Array[OutCurve] raise {
  let raw = PlainOffset::of_chain(sk, order, distance)
  let us = raw.samples()
  let crossings = raw.crossings(us, raw.points(us))
  let out = []
  for arc in raw.kept_curves(us, crossings, Legacy, []) {
    out.append(arc.outs)
  }
  out
}

///|
fn curves_that(
  sk : Sketch,
  curves : Array[Int32],
  f : (CurveKind) -> Bool,
) -> Array[Int32] {
  curves.filter(c => f(sk.curves[c].kind))
}

///|
test "a chain offset keeps lines lines and arcs arcs" {
  for distance in [1.0, -1.0] {
    let (sk, order) = line_arc_spline()
    let source = chain_pieces(sk, order)
    let mut before = 0
    for out in legacy_fit(sk, order, distance) {
      if out is Spline(nodes~, ..) && nodes.length() > before {
        before = nodes.length()
      }
    }
    let curves = sk.offset_freeform_chain(order, distance)
    check_offset(sk, source, curves, distance.abs(), closed=true)
    assert_eq(curves_that(sk, curves, k => k is Line(..)).length(), 1)
    // Any other arc is a corner's.
    let mut about = 0
    for c in curves {
      guard sk.curves[c].kind is Arc(c~, a~, b~) &&
        sk.points[c].pos.dist(v(20.0, 10.0)) < 1.0e-12 else {
        continue
      }
      about += 1
      for end in [a, b] {
        let r = sk.points[c].pos.dist(sk.points[end].pos)
        assert_true((r - (10.0 - distance)).abs() < 1.0e-9)
      }
    }
    assert_eq(about, 1)
    // One spline, with no more points than it once had.
    guard! curves_that(sk, curves, k => k is Spline(..)) is [spline]
    assert_true(held_points(sk, spline) <= before)
  }
}

///|
test "a bezier closed by a line offsets to one compact spline and a line" {
  for distance in [2.0, -2.0] {
    let (sk, bezier) = one_spline(
      [(0.0, 0.0), (10.0, 20.0), (30.0, 20.0), (40.0, 0.0)],
      control=true,
    )
    let pts = sk.curves[bezier].kind.point_ids()
    let line = sk.add_line_pts(pts[3], pts[0])
    let order = [(bezier, true), (line, true)]
    let source = chain_pieces(sk, order)
    let curves = sk.offset_freeform_chain(order, distance)
    check_offset(sk, source, curves, distance.abs(), closed=true)
    guard! curves_that(sk, curves, k => {
        k is Spline(control=true, degree=3, nurbs=Some(_), ..)
      })
      is [spline]
    assert_true(held_points(sk, spline) <= 16)
    assert_eq(curves_that(sk, curves, k => k is Line(..)).length(), 1)
  }
}

///|
/// A chain offset saved before lines kept their form holds a spline for the line's
/// offset: it gets that spline again, point for point, and a new distance moves it.
test "a saved chain offset with a spline for its line rebuilds as it was" {
  let (sk, order) = spline_and_line()
  let source = chain_pieces(sk, order)
  let curves = sk.offset_freeform_chain(order, 1.0)
  sk.record_freeform_chain_offset(order, curves, 1.0)
  let outs = legacy_fit(sk, order, 1.0)
  assert_eq(outs.length(), curves.length())
  let mut lines = 0
  for i, c in curves {
    let (a, b) = match sk.curves[c].kind {
      Line(a~, b~) => {
        lines += 1
        (a, b)
      }
      Spline(pts~, ..) => (pts[0], pts[pts.length() - 1])
      _ => continue
    }
    guard! outs[i] is Spline(nodes=[_, .. inner, _], ..)
    let pts = [a]
    for p in inner {
      pts.push(sk.add_point(p))
    }
    pts.push(b)
    sk.curves[c].kind = CurveKind::spline(pts)
  }
  assert_eq(lines, 1)
  let saved = sk.copy()
  sk.refresh_freeform_chain_offsets()
  for i, c in sk.curves {
    assert_eq(c.kind, saved.curves[i].kind)
  }
  for i, p in sk.points {
    assert_true(p.pos.dist(saved.points[i].pos) < 1.0e-12)
  }
  set_chain_distance(sk, 2.0)
  sk.refresh_freeform_chain_offsets()
  check_offset(sk, source, curves, 2.0, closed=true)
}

///|
/// `pairs_apart` as it was: every pair, in order.
fn old_pairs_apart(
  prims : Array[Prim],
  work : PairWork,
) -> Unit raise SketchError {
  for i in 0..<prims.length() {
    for j in (i + 1)..<prims.length() {
      if !apart(prims[i], prims[j], work) {
        raise if work.left == 0 {
          pair_limit()
        } else {
          Invalid("trimmed offset self-intersection or ambiguous close contact")
        }
      }
    }
  }
}

///|
/// How a scan ends within `budget`, and how many times it called `apart`.
fn scan(
  f : (Array[Prim], PairWork) -> Unit raise SketchError,
  prims : Array[Prim],
  budget : Int32,
) -> (SketchError?, Int32) {
  let work : PairWork = { left: budget, calls: Ref(0), }
  let refused = refusal_of(() => f(prims, work))
  (refused, work.calls.val)
}

///|
fn swept(prims : Array[Prim], work : PairWork) -> Unit raise SketchError {
  pairs_apart(prims, work)
}

///|
/// `n` pieces end to end round a circle on shared nodes: cubics, and every third one an
/// arc.
fn prim_ring(n : Int32, r : Double) -> Array[Prim] {
  let step = @values.TAU / n.to_double()
  let node = k => from_angle((k % n).to_double() * step).scale(r)
  let handle = 4.0 / 3.0 * @det.tan(step / 4.0) * r
  Array::makei(n, k => {
    let a = k.to_double() * step
    let b = (k + 1).to_double() * step
    let (p0, p1) = (node(k), node(k + 1))
    if k % 3 == 2 {
      Arc(center=v(0.0, 0.0), radius=r, start=a, sweep=step, p0~, p1~)
    } else {
      Cubic({
        p0,
        p1: p0 + from_angle(a).perp().scale(handle),
        p2: p1 - from_angle(b).perp().scale(handle),
        p3: p1,
      })
    }
  })
}

///|
/// The sweep against the full scan on rings (some with a handle pulled across the
/// neighbours), scattered pieces and hostile ones, at budgets from none to past what the
/// scan needs: the same end every time, and never more calls of `apart`.
test "pairs apart matches the full scan" {
  let rng : XorShift = { state: 0x286530009E3779B9UL, }
  let line = (a : @values.Vec2, b) => {
    Prim::Cubic({
      p0: a,
      p1: a.lerp(b, 1.0 / 3.0),
      p2: a.lerp(b, 2.0 / 3.0),
      p3: b,
    })
  }
  let mut fine = 0
  let mut contacts = 0
  let mut limits = 0
  for case in 0..<160 {
    let n = 6 + case % 30
    let prims = if case % 2 == 0 {
      prim_ring(n, 10.0 + 40.0 * rng.unit())
    } else {
      Array::makei(n, _ => {
        let x = 60.0 * rng.unit()
        let p0 = v(x, 60.0 * rng.unit())
        let s = 20.0 * rng.unit()
        let near = () => {
          let x = s * rng.unit()
          p0 + v(x, s * (rng.unit() - 0.5))
        }
        let p1 = near()
        let p2 = near()
        Cubic({ p0, p1, p2, p3: near(), })
      })
    }
    if case % 4 == 2 && prims[0] is Cubic(c) {
      prims[0] = Cubic({ ..c, p1: c.p1.scale(1.0 + rng.unit()), })
    }
    let at = (rng.unit() * n.to_double()).to_int()
    let x = 60.0 * rng.unit()
    let p = v(x, 60.0 * rng.unit())
    match case % 7 {
      1 => {
        prims.insert(at, line(p + v(1.0, 0.0), p + v(2.0, 1.0)))
        prims.insert(at, line(p, p + v(1.0, 1.0)))
      }
      2 => prims.insert(at, prims[0])
      3 => prims.insert(at, Cubic({ p0: p, p1: p, p2: p, p3: p, }))
      4 =>
        prims.insert(
          at,
          Cubic({
            p0: p,
            p1: v(@double.not_a_number, p.y),
            p2: p + v(1.0, 0.0),
            p3: p + v(2.0, 0.0),
          }),
        )
      5 => prims.insert(at, line(p, v(@double.infinity, p.y)))
      _ => ()
    }
    let pairs = prims.length() * (prims.length() - 1) / 2
    let (_, needed) = scan(old_pairs_apart, prims, MAX_PAIR_WORK)
    let budgets = [0, 1, pairs - 1, needed, MAX_PAIR_WORK]
    let step = if needed > pairs + 40 { (needed - pairs) / 40 } else { 1 }
    for b = pairs; b <= needed + 1; b = b + step {
      budgets.push(b)
    }
    for budget in budgets {
      let (old, old_calls) = scan(old_pairs_apart, prims, budget)
      let (new, new_calls) = scan(swept, prims, budget)
      assert_true(new == old)
      assert_true(new_calls <= old_calls)
      match old {
        None => fine += 1
        Some(error) =>
          if error.text().contains("work limit") {
            limits += 1
          } else {
            contacts += 1
          }
      }
    }
  }
  assert_true(fine > 0 && contacts > 0 && limits > 0)
}

///|
/// The full scan of 1200 pieces compares all 719 400 pairs.
test "pairs apart compares only pieces whose boxes overlap" {
  let prims = prim_ring(1200, 100.0)
  let (old, old_calls) = scan(old_pairs_apart, prims, MAX_PAIR_WORK)
  let (new, new_calls) = scan(swept, prims, MAX_PAIR_WORK)
  assert_true(old is None && new is None)
  assert_true(new_calls * 100 <= old_calls)
}

///|
/// The clearance test's scan as it was: every sample measured, and the spacing and the
/// piece flags found again, on every test.
fn old_candidates(
  raw : PlainOffset,
  us : Array[Double],
  src : Array[@values.Vec2],
  q : @values.Vec2,
) -> Array[Int32]? raise {
  let limit = raw.near_limit()
  let dist = src.map(p => p.dist(q))
  if dist.any(d => d < limit) {
    return None
  }
  let mut spacing = 0.0
  for i in 1..<src.length() {
    spacing = fmax(spacing, src[i - 1].dist(src[i]))
  }
  let at = i => dist.get(i).unwrap_or(@double.infinity)
  let found = []
  for i in 0..<dist.length() {
    let before = if i == 0 { @double.infinity } else { at(i - 1) }
    if raw.is_seg(raw.locate(us[i]).0) &&
      at(i) <= before &&
      at(i) <= at(i + 1) &&
      at(i) < raw.d.abs() + spacing {
      found.push(i)
    }
  }
  found.sort_by((a, b) => {
    match total_cmp(at(a), at(b)) {
      0 => a.compare(b)
      c => c
    }
  })
  found.truncate(64)
  Some(found)
}

///|
fn sampled(
  sk : Sketch,
  order : Array[(Int32, Bool)],
  distance : Double,
) -> (PlainOffset, Array[Double], Array[@values.Vec2]) raise {
  let raw = PlainOffset::of_chain(sk, order, distance)
  let us = raw.samples()
  (raw, us, raw.sources(us))
}

///|
/// The scan by boxes against the old one at each of `probes`.
fn same_candidates(
  raw : PlainOffset,
  us : Array[Double],
  src : Array[@values.Vec2],
  probes : Array[@values.Vec2],
) -> Unit raise {
  let near = Nearness::of(raw, us, src)
  for q in probes {
    assert_eq(
      near.candidates(src, q, raw.near_limit()),
      old_candidates(raw, us, src, q),
    )
  }
}

///|
/// Random points on the offset and about the source, and points exactly the limit, the
/// distance, the reach or a box's side away.
test "candidates match the full scan" {
  let (cookie, source) = one_spline(cookie_outline, periodic=true)
  let (chain, order) = line_arc_spline()
  let rng : OffsetLcg = { state: 28654UL, }
  for
    case in [
      (cookie, [(source, true)], 1.26),
      (chain, order, 1.0),
      (chain, order, -1.0),
    ] {
    let (sk, order, distance) = case
    let (raw, us, src) = sampled(sk, order, distance)
    let near = Nearness::of(raw, us, src)
    assert_false(near.boxes.is_empty())
    let probes = []
    for _ in 0..<200 {
      probes.push(raw.point(rng.next() * raw.span()))
      let p = src[(rng.next() * src.length().to_double()).to_int()]
      let x = rng.next() - 0.5
      let off = v(x, rng.next() - 0.5)
      probes.push(p + off.scale(4.0 * distance.abs()))
    }
    for k in [0, src.length() / 3, src.length() - 1] {
      for r in [raw.near_limit(), distance.abs(), near.reach] {
        probes.push(src[k] + v(r, 0.0))
        probes.push(src[k] - v(0.0, r))
      }
    }
    for i = 0; i < near.boxes.length(); i = i + 7 {
      let b = near.boxes[i]
      probes.push(b.max)
      probes.push(b.min)
      probes.push(v(b.max.x + 1.0e-12, b.min.y))
      probes.push(v(b.min.x, b.max.y + 1.0e-12))
    }
    same_candidates(raw, us, src, probes)
  }
}

///|
/// Ties past the cap, doubled samples, one point again and again, and numbers that are
/// not finite or huge.
test "candidates match at ties the cap and odd values" {
  let (cookie, source) = one_spline(cookie_outline, periodic=true)
  let (raw, us, _) = sampled(cookie, [(source, true)], 1.26)
  let q = v(10.0, 10.0)
  // Every other one the distance away: 100 equal minima.
  let ring = Array::makei(200, k => {
    q +
    from_angle(k.to_double() * @values.TAU / 200.0).scale(
      if k % 2 == 0 {
        1.26
      } else {
        1.3
      },
    )
  })
  let near = Nearness::of(raw, us[:200].to_owned(), ring)
  guard! near.candidates(ring, q, raw.near_limit()) is Some(capped)
  assert_eq(capped.length(), 64)
  let doubled = []
  for p in ring {
    doubled.push(p)
    doubled.push(p)
  }
  let odd = ring.copy()
  odd[5] = v(@double.not_a_number, 0.0)
  odd[50] = v(@double.infinity, 3.0)
  let huge = ring.map(p => p.scale(1.0e200))
  let one = Array::make(100, q)
  let probes = [
    q,
    q + v(1.26, 0.0),
    v(@double.not_a_number, 1.0),
    v(@double.infinity, 0.0),
    q.scale(1.0e200),
  ]
  for src in [ring, doubled, odd, huge, one] {
    same_candidates(raw, us[:src.length()].to_owned(), src, probes)
  }
}

///|
/// Two hundred tests along the offset measure a small share of the samples.
test "a test measures only the samples near it" {
  let (cookie, source) = one_spline(cookie_outline, periodic=true)
  let (raw, us, src) = sampled(cookie, [(source, true)], 1.26)
  let near = Nearness::of(raw, us, src)
  let measured = Ref(0)
  for k in 0..<200 {
    let q = raw.point(k.to_double() * raw.span() / 200.0)
    near.candidates(src, q, raw.near_limit(), measured~) |> ignore
  }
  assert_true(measured.val * 10 < 200 * src.length())
}
