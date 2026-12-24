// The tests of `crates/sketch/src/freeform_offset.rs`: the linked offset of one curve and
// its certificate. The offset half of `periodic.rs`'s
// `periodic_link_projection_keeps_mode_and_break_geometry` is here too.

///|
/// How far the nearest point of a curve in pieces is from `p`.
fn pieces_distance(pieces : Array[@values.Seg2], p : @values.Vec2) -> Double {
  let mut best = @double.infinity
  for s in pieces {
    best = fmin(best, s.point_at(s.closest_param(p)).dist(p))
  }
  best
}

///|
fn point_ids_of(sk : Sketch, c : Int32) -> Array[String] {
  sk.curves[c].kind.point_ids().map(p => sk.points[p].id)
}

///|
/// Every `n`th one, from the first.
fn[T] every(all : Array[T], n : Int32) -> Array[T] {
  let out = []
  for i = 0; i < all.length(); i = i + n {
    out.push(all[i])
  }
  out
}

///|
/// A sketch saved, opened and refreshed is the same sketch.
fn refresh_changes_nothing(sk : Sketch) -> Unit raise {
  let again = Sketch::open(sk.save()).sketch
  assert_true(again == sk)
  again.refresh_offsets()
  assert_true(again == sk)
}

///|
fn area_of(pieces : Array[@values.Seg2]) -> Double {
  let mut area = 0.0
  for s in pieces {
    area += @profile.Seg2Geom::area_term(s)
  }
  area
}

///|
/// The perimeter of the ellipse with half axes 10 and 5 by Simpson's rule on its speed.
fn ellipse_perimeter() -> Double {
  let n = 4096
  let h = @values.TAU / n.to_double()
  let mut sum = 0.0
  for i in 0..<=n {
    let t = i.to_double() * h
    let (s, c) = (@det.sin(t), @det.cos(t))
    let speed = (100.0 * (s * s) + 25.0 * (c * c)).sqrt()
    let weight = if i == 0 || i == n {
      1.0
    } else if i % 2 == 0 {
      2.0
    } else {
      4.0
    }
    sum += speed * weight
  }
  sum * h / 3.0
}

///|
fn ellipse_sketch(major : Double) -> (Sketch, Int32) raise {
  let sk = Sketch::new()
  let c = sk.add_point(v(0.0, 0.0))
  let m = sk.add_point(v(major, 0.0))
  let source = sk.add_curve(Ellipse(c~, m~, r=5.0))
  (sk, source)
}

///|
test "certified offset of an irregular closed spline at the node limit" {
  let (original, source) = one_spline(
    [
      (-17.0, 15.0),
      (0.0, 8.0),
      (17.0, 13.0),
      (15.0, 0.0),
      (5.0, -7.0),
      (-1.0, -14.0),
      (-9.0, -1.0),
      (-21.0, -1.0),
      (-17.0, 15.0),
    ],
    periodic=true,
  )
  for case in [(true, 2.0), (false, -2.0)] {
    let (forward, distance) = case
    let sk = original.copy()
    let output = sk.add_freeform_offset(source, forward, distance)
    assert_eq(sk.freeform_offsets[0].divisions, 32)
    assert_true(
      sk.points[:original.points.length()].to_owned() == original.points,
    )
    assert_true(sk.curves[source] == original.curves[source])
    let exact = sk.exact_pieces(source)
    let fitted = sk.exact_pieces(output)
    assert_eq(
      fitted[0].point_at(0.0),
      fitted[fitted.length() - 1].point_at(1.0),
    )
    let mut max_error = 0.0
    for i, piece in exact {
      for j in 0..<=128 {
        let t = j.to_double() / 128.0
        guard! piece.derivative(t).normalized() is Some(along)
        let want = piece.point_at(t) + along.perp().scale(2.0)
        let span = i * 32 + (if j / 4 < 31 { j / 4 } else { 31 })
        let span = if forward { span } else { fitted.length() - 1 - span }
        max_error = fmax(max_error, pieces_distance([fitted[span]], want))
      }
    }
    assert_true(max_error < OFFSET_TOLERANCE)
    for curve in fitted {
      for j in 0..<=8 {
        let p = curve.point_at(j.to_double() / 8.0)
        assert_true((pieces_distance(exact, p) - 2.0).abs() < OFFSET_TOLERANCE)
      }
    }
    refresh_changes_nothing(sk)
  }
}

///|
/// Turning the fifth handle of a closed spline makes one span of its offset fail. Both
/// ways round name the span of the source at that handle, not a part of one, nor one
/// counted from the other end.
test "a refused offset names the spline and the source span" {
  let ring = [
    (60.0, 0.0),
    (49.0, 24.0),
    (19.0, 38.0),
    (-19.0, 38.0),
    (-49.0, 24.0),
    (-60.0, 0.0),
    (-49.0, -24.0),
    (-19.0, -38.0),
    (19.0, -38.0),
    (49.0, -24.0),
  ]
  let sk = Sketch::new()
  let pts = ring.map(p => sk.add_point(v(p.0, p.1)))
  pts.push(pts[0])
  let source = sk.add_curve(CurveKind::spline(pts, periodic=true))
  sk.add_spline_handles(source)
  let positions = [
    (60.0, 8.0),
    (42.17, 30.33),
    (7.67, 40.33),
    (-30.33, 35.67),
    (-55.83, 17.67),
    (-60.0, -8.0),
    (-42.17, -30.33),
    (-7.67, -40.33),
    (30.33, -35.67),
    (55.83, -17.67),
  ]
  guard! sk.curves[source].kind is Spline(handles~, ..)
  assert_true(handles.length() >= 10)
  for i, p in positions {
    sk.points[handles[i]].pos = v(p.0, p.1)
  }
  sk.copy().offset_freeform(source, true, -2.0) |> ignore
  sk.points[handles[4]].pos = v(-59.0, 24.0)
  let before = sk.copy()
  for case in [(true, -2.0), (false, 2.0)] {
    let (forward, distance) = case
    let error = why(() => {
      sk.offset_freeform(source, forward, distance) |> ignore
    })
    assert_true(sk == before)
    assert_true(error.contains("endpoint error certificate"))
    assert_true(
      error.contains("span 4 of `s1` (from `p4` to `p5`)") ||
      error.contains("span 5 of `s1` (from `p5` to `p6`)"),
    )
  }
}

///|
test "certified offset of a spline with too many pieces names the limit" {
  let sk = Sketch::new()
  let pts = Array::makei(300, i => {
    let a = i.to_double() / 300.0 * @values.TAU
    sk.add_point(v(50.0 * @det.cos(a), 30.0 * @det.sin(a)))
  })
  pts.push(pts[0])
  let source = sk.add_curve(CurveKind::spline(pts, periodic=true))
  let pieces = sk.exact_pieces(source).length()
  assert_true(pieces > MAX_PIECES)
  let original = sk.copy()
  for distance in [1.0, 12.0] {
    let error = why(() => {
      sk.add_freeform_offset(source, true, distance) |> ignore
    })
    assert_true(error.contains("\{pieces} pieces"))
    assert_true(error.contains("at most \{MAX_PIECES}"))
    assert_true(sk == original)
  }
}

///|
test "geometric certificate aligns speed but keeps error regularity and work limits" {
  let source = Homogeneous::of(Line(a=v(0.0, 0.0), b=v(1.0, 0.0)))
  // The same straight line, walked at another speed.
  let cubic : Cubic = {
    p0: v(0.0, 2.0),
    p1: v(0.1, 2.0),
    p2: v(0.2, 2.0),
    p3: v(1.0, 2.0),
  }
  let budget = Ref(65536)
  let refused = (h, c, align_midpoints, work) => {
    refusal_of(() => {
      certify(
        h,
        c,
        2.0,
        { tolerance: OFFSET_TOLERANCE, align_midpoints, },
        work,
      )
    })
    is Some(_)
  }
  assert_true(refused(source, cubic, false, budget))
  assert_false(refused(source, cubic, true, budget))
  assert_true(refused(source, cubic, true, Ref(0)))
  let bowed = {
    ..cubic,
    p1: cubic.p1 + v(0.0, 1.0),
    p2: cubic.p2 + v(0.0, 1.0),
  }
  assert_true(refused(source, bowed, true, budget))
  let stationary = Homogeneous::of(Line(a=v(0.0, 0.0), b=v(0.0, 0.0)))
  assert_true(refused(stationary, cubic, true, budget))
}

///|
/// The largest distance, sampled densely, between the offset of `source` and the cubics
/// through its exact normal points at `divisions` even spans for each piece: what the
/// nodes give at that density, measured apart from the certificate.
fn sampled_fit_error(
  sk : Sketch,
  source : Int32,
  d : Double,
  divisions : Int32,
  periodic : Bool,
) -> Double raise {
  let pieces = sk.exact_pieces(source)
  let nodes = [normal_point(pieces[0], 0.0, d)]
  for piece in pieces {
    for i in 1..<=divisions {
      nodes.push(normal_point(piece, i.to_double() / divisions.to_double(), d))
    }
  }
  if periodic {
    nodes[nodes.length() - 1] = nodes[0]
  }
  let mut worst = 0.0
  for c in fit_cubics(nodes, periodic) {
    let cubic = c.seg()
    for j in 0..<=64 {
      let found = pieces_distance(pieces, cubic.point_at(j.to_double() / 64.0))
      worst = fmax(worst, (found - d.abs()).abs())
    }
  }
  worst
}

///|
/// The offset stops at the first power of two of even parts whose fit stays within the
/// tolerance: half as many would not.
test "a smooth spline offset takes no more nodes than its tolerance needs" {
  let open = [
    (0.0, 0.0),
    (30.0, 20.0),
    (60.0, -5.0),
    (95.0, 15.0),
    (125.0, 0.0),
    (150.0, 25.0),
  ]
  let closed = [
    (0.0, 0.0),
    (45.0, -15.0),
    (90.0, 6.0),
    (105.0, 54.0),
    (60.0, 84.0),
    (15.0, 66.0),
    (-12.0, 30.0),
  ]
  for case in [(open, false), (closed, true)] {
    let (coords, periodic) = case
    for distance in [3.0, -3.0, 8.0, 0.5] {
      let sk = Sketch::new()
      let pts = coords.map(p => sk.add_point(v(p.0, p.1)))
      if periodic {
        pts.push(pts[0])
      }
      let source = sk.add_curve(CurveKind::spline(pts, periodic~))
      let output = sk.add_freeform_offset(source, true, distance)
      let { pieces, divisions, .. } = sk.freeform_offsets[0]
      assert_eq(held_points(sk, output), pieces * divisions + 1)
      let error = n => sampled_fit_error(sk, source, distance, n, periodic)
      assert_true(error(divisions) < OFFSET_TOLERANCE)
      if divisions > 1 {
        assert_true(error(divisions / 2) > OFFSET_TOLERANCE)
      }
    }
  }
}

///|
/// Every span of a linked offset holds the exact offset's points of its part of the
/// source. The certificate proves how far the span is from them, not that it runs at the
/// source's speed.
fn check_spans(
  sk : Sketch,
  record : FreeformOffset,
  ts : Array[Double],
) -> Unit raise {
  guard! sk.curve_index(record.source) is Some(source)
  guard! sk.curve_index(record.output) is Some(output)
  let curve = sk.exact_pieces(output)
  for i, piece in sk.exact_pieces(source) {
    for j in 0..<record.divisions {
      for t in ts {
        let at = (j.to_double() + t) / record.divisions.to_double()
        let want = normal_point(piece, at, record.distance)
        let span = curve[i * record.divisions + j]
        assert_true(pieces_distance([span], want) <= OFFSET_TOLERANCE)
      }
    }
  }
}

///|
let span_params : Array[Double] = [0.0, 0.13, 0.41, 0.79, 1.0]

///|
test "certified offset of an ellipse refreshes exact normals and identity" {
  let (sk, source) = ellipse_sketch(10.0)
  let output = sk.add_freeform_offset(source, true, -1.0)
  let record = sk.freeform_offsets[0]
  let ids = point_ids_of(sk, output)
  check_spans(sk, record, span_params)
  // Steiner's formula for a convex outline grown by 1 mm.
  let expected = 50.0 * PI + ellipse_perimeter() + PI
  assert_true((area_of(sk.exact_pieces(output)) - expected).abs() < 0.15)
  guard! sk.curves[source].kind is Ellipse(m~, ..)
  sk.points[m].pos = v(12.0, 0.0)
  sk.refresh_offsets()
  let now = sk.freeform_offsets[0]
  assert_true(now.divisions >= record.divisions)
  assert_eq(
    every(point_ids_of(sk, output), now.divisions / record.divisions),
    ids,
  )
  check_spans(sk, now, span_params)
  let first = sk.exact_pieces(output)[0].point_at(0.0)
  assert_true(first.dist(v(13.0, 0.0)) < 1.0e-10)
  refresh_changes_nothing(sk)
}

///|
/// At (10, 0) the ellipse bends with a radius of 2.5: an offset of 3 inwards folds.
test "certified offset refuses a cusp and hostile records atomically" {
  let (sk, source) = ellipse_sketch(10.0)
  let before = sk.copy()
  why(() => sk.add_freeform_offset(source, true, 3.0) |> ignore) |> ignore
  assert_true(sk == before)
  let output = sk.add_freeform_offset(source, true, -1.0)
  let refused_whole = (sk : Sketch) => {
    let before = sk.copy()
    why(() => sk.refresh_offsets()) |> ignore
    assert_true(sk == before)
  }
  let record = sk.freeform_offsets[0]
  for divisions in [0, 3, 2147483647] {
    let hostile = sk.copy()
    hostile.freeform_offsets[0] = { ..record, divisions, }
    refused_whole(hostile)
  }
  let cyclic = sk.copy()
  cyclic.freeform_offsets[0] = { ..record, source: record.output, }
  refused_whole(cyclic)
  let aliased = sk.copy()
  guard! aliased.curves[output].kind is Spline(pts~, ..)
  pts[0] = sk.curves[source].kind.point_ids()[0]
  why(() => aliased.validate_freeform_offsets()) |> ignore
  refused_whole(aliased)
}

///|
test "certified offset of an offset keeps its points as the first one refines" {
  let sk = Sketch::new()
  let start = sk.add_point(v(10.0, 0.0))
  let apex = sk.add_point(v(10.0, 5.0))
  let end = sk.add_point(v(0.0, 5.0))
  let w = 0.7071067811865476
  let source = sk.add_curve(Conic(a=start, b=end, apex~, rho=w / (1.0 + w)))
  let a = sk.add_freeform_offset(source, true, -1.0)
  let b = sk.add_freeform_offset(a, true, -1.0)
  let ids = [a, b].map(c => point_ids_of(sk, c))
  let old = sk.freeform_offsets.copy()
  for major in [12.0, 16.0, 20.0, 24.0] {
    sk.points[start].pos = v(major, 0.0)
    sk.points[apex].pos = v(major, 5.0)
    sk.refresh_offsets()
    if sk.freeform_offsets[0].divisions > old[0].divisions {
      break
    }
  }
  assert_true(sk.freeform_offsets[0].divisions > old[0].divisions)
  for i, c in [a, b] {
    let now = sk.freeform_offsets[i]
    let factor = now.pieces * now.divisions / (old[i].pieces * old[i].divisions)
    assert_eq(every(point_ids_of(sk, c), factor), ids[i])
    check_spans(sk, now, [0.371])
  }
  refresh_changes_nothing(sk)
}

///|
/// An offset as they were saved once, a natural spline with a seam.
test "certified offset of a closed offset refuses a natural spline's seam" {
  let (sk, source) = ellipse_sketch(10.0)
  let first = sk.add_freeform_offset(source, true, -1.0)
  guard! sk.curves[first].kind is Spline(pts~, ..)
  sk.curves[first].kind = CurveKind::spline(pts)
  sk.freeform_offsets[0] = { ..sk.freeform_offsets[0], certificate: 1, }
  sk.refresh_offsets()
  let before = sk.copy()
  let error = why(() => sk.add_freeform_offset(first, true, -0.5) |> ignore)
  assert_true(error.contains("nonsmooth seam"))
  assert_true(sk == before)
}

///|
/// The profiles of this sketch are counted in `regions/offset_test.mbt`.
test "certified offsets of closed curves have smooth seams and stable points" {
  let (sk, source) = ellipse_sketch(10.0)
  let own = sk.curves[source].kind.point_ids()
  let places = own.map(p => { ..sk.points[p], })
  let a = sk.add_freeform_offset(source, true, -1.0)
  let b = sk.add_freeform_offset(a, true, -0.5)
  assert_true(own.map(p => sk.points[p]) == places)
  let old = sk.freeform_offsets.copy()
  let ids = [a, b].map(c => point_ids_of(sk, c))
  let verify = () => {
    for i, output in [a, b] {
      let record = sk.freeform_offsets[i]
      assert_eq(record.output, sk.curves[output].id)
      assert_eq(record.certificate, 2)
      let p = shape_places(sk, output)
      let cubics = fit_cubics(p, true)
      let (first, last) = (cubics[0], cubics[cubics.length() - 1])
      let n = p.length()
      let (h0, h1) = (p[0].dist(p[1]), p[n - 2].dist(p[n - 1]))
      assert_eq(first.p0, last.p3)
      let slope0 = (first.p1 - first.p0).scale(1.0 / h0)
      let slope1 = (last.p3 - last.p2).scale(1.0 / h1)
      assert_true(slope0.dist(slope1) < 1.0e-10)
      let bend0 = (first.p2 - first.p1.scale(2.0) + first.p0).scale(
        1.0 / (h0 * h0),
      )
      let bend1 = (last.p3 - last.p2.scale(2.0) + last.p1).scale(
        1.0 / (h1 * h1),
      )
      assert_true(bend0.dist(bend1) < 1.0e-9)
      check_spans(sk, record, span_params)
    }
    // The first offset against the ellipse's own gradient.
    let record = sk.freeform_offsets[0]
    let major = sk.points[own[1]].pos.x
    let curve = sk.exact_pieces(a)
    for i, piece in sk.exact_pieces(source) {
      for j in 0..<record.divisions {
        for t in span_params {
          let base = piece.point_at(
            (j.to_double() + t) / record.divisions.to_double(),
          )
          guard! v(base.x / (major * major), base.y / 25.0).normalized()
            is Some(normal)
          let span = curve[i * record.divisions + j]
          assert_true(
            pieces_distance([span], base + normal) <= OFFSET_TOLERANCE,
          )
        }
      }
    }
  }
  verify()
  // Both together grow the ellipse by 1.5 mm.
  let expected = 50.0 * PI + 1.5 * ellipse_perimeter() + 2.25 * PI
  assert_true((area_of(sk.exact_pieces(b)) - expected).abs() < 0.03)
  sk.points[own[1]].pos = v(12.0, 0.0)
  sk.refresh_offsets()
  verify()
  for i, c in [a, b] {
    let now = sk.freeform_offsets[i]
    let factor = now.pieces * now.divisions / (old[i].pieces * old[i].divisions)
    assert_eq(every(point_ids_of(sk, c), factor), ids[i])
  }
  sk.validate_periodic_splines()
  refresh_changes_nothing(sk)
}

///|
test "certified offsets of a circle either way have the circle's normals" {
  for forward in [true, false] {
    let (sk, source) = ellipse_sketch(5.0)
    let distance = if forward { -1.0 } else { 1.0 }
    let a = sk.add_freeform_offset(source, forward, distance)
    let b = sk.add_freeform_offset(a, true, distance * 0.5)
    for case in [(a, 6.0), (b, 6.5)] {
      let (output, radius) = case
      let pieces = sk.exact_pieces(output)
      for curve in pieces {
        for t in span_params {
          let r = curve.point_at(t).len()
          assert_true((r - radius).abs() <= 2.0 * OFFSET_TOLERANCE)
        }
      }
      let area = area_of(pieces).abs()
      assert_true((area - PI * radius * radius).abs() < 0.03)
    }
    sk.refresh_offsets()
    sk.validate_periodic_splines()
  }
}

///|
test "an offset of a closed spline that doubles back is refused" {
  let (sk, curve) = one_spline(
    [(0.0, 0.0), (1.0, 0.0), (0.0, 0.0), (0.0, 1.0), (0.0, 0.0)],
    periodic=true,
  )
  let before = sk.copy()
  why(() => sk.add_freeform_offset(curve, true, 0.1) |> ignore) |> ignore
  assert_true(sk == before)
}

///|
/// Not in the original's file: a distance dimension drives both kinds of free-form
/// offset, a second or a driven one is refused, the points are pinned, and an offset
/// whose curve is removed lets them go.
test "dimensions pins and removal of free-form offsets" {
  let (sk, source, output) = compact(2.0)
  let linked = sk.add_freeform_offset(source, true, -1.0)
  for c in [output, linked] {
    let id = sk.curves[c].id
    let k = sk.constraints.length()
    sk.add_constraint(OffsetDistance(output=id, value=1.5, reverse=c == linked))
    |> ignore
    sk.refresh_offsets()
    let d = if c == linked { -1.5 } else { 1.5 }
    assert_eq(sk.offset_distance(id), Some(d))
    check_offset(sk, sk.exact_pieces(source), [c], 1.5, closed=false)
    guard! sk.offset_dimension_points(id) is Some((p, q))
    assert_true((p.dist(q) - 1.5).abs() < 1.0e-12)
    let node = sk.curves[c].kind.point_ids()[1]
    assert_eq(sk.offset_pinned_point_curve(node), Some(id))
    let pinned = Array::make(sk.points.length(), false)
    sk.mark_offset_pinned_points(pinned)
    assert_true(pinned[node])
    assert_false(pinned[sk.curves[source].kind.point_ids()[1]])
    let twice = sk.copy()
    let again = { ..twice.constraints[k], id: "again", }
    twice.constraints.push(again)
    assert_true(
      why(() => twice.refresh_offsets()).contains("exactly one distance"),
    )
    let driven = sk.copy()
    driven.constraints[k].driven = true
    assert_true(why(() => driven.refresh_offsets()).contains("driven distance"))
  }
  // The chain offset is over with its source; its curves stay, and free.
  let kept = sk.copy()
  kept.prune_offsets_for_removed_curves([source])
  assert_true(kept.freeform_chain_offsets.is_empty())
  assert_eq(kept.freeform_offsets.length(), 1)
  assert_false(kept.points[kept.curves[output].kind.point_ids()[1]].fixed)
  sk.prune_offsets_for_removed_curves([linked])
  assert_true(sk.freeform_offsets.is_empty())
  assert_eq(sk.freeform_chain_offsets.length(), 1)
}
