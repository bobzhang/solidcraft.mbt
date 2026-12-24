// Convex offsets. Ported from `crates/sketch/src/offset_topology_tests.rs`. That a
// refusal leaves the sketch as it was is compared on the sketch itself.

///|
/// A rectangle with corners rounded to `radius`, all its points fixed, and its eight
/// curves in order.
fn rounded(radius : Double) -> (@sketch.Sketch, Array[(String, Bool)]) raise {
  let sk = @sketch.Sketch::new()
  let p = rounded_at(radius)
  let nodes = []
  for i, p in p {
    nodes.push(sk.add_point(p, id="source-p\{i}"))
  }
  let centres = [v(37.0, -32.0), v(37.0, 32.0), v(-37.0, 32.0), v(-37.0, -32.0)]
  let sources = []
  for i in 0..<8 {
    let id = "source-edge\{i}"
    let (a, b) = (nodes[i], nodes[(i + 1) % 8])
    if i % 2 == 0 {
      sk.add_line_pts(a, b, id~) |> ignore
    } else {
      sk.add_arc(centres[i / 2], p[i], p[(i + 1) % 8], a~, b~, id~) |> ignore
    }
    sources.push((id, true))
  }
  for point in sk.points {
    point.fixed = true
  }
  (sk, sources)
}

///|
fn rounded_at(r : Double) -> Array[@values.Vec2] {
  [
    v(-37.0, -32.0 - r),
    v(37.0, -32.0 - r),
    v(37.0 + r, -32.0),
    v(37.0 + r, 32.0),
    v(37.0, 32.0 + r),
    v(-37.0, 32.0 + r),
    v(-37.0 - r, 32.0),
    v(-37.0 - r, -32.0),
  ]
}

///|
fn resize(sk : @sketch.Sketch, r : Double) -> Unit {
  for i, at in rounded_at(r) {
    guard! sk.point_index("source-p\{i}") is Some(p)
    sk.points[p].pos = at
  }
}

///|
/// The area of the one profile the curves `ids` make on their own.
fn profile_area(sk : @sketch.Sketch, ids : Array[String]) -> Double {
  let only = sk.copy()
  only.curves.retain(c => ids.contains(c.id))
  guard! @regions.find_profiles(only) is [profile]
  profile.area
}

///|
fn topology(sk : @sketch.Sketch, i : Int32) -> @sketch.OffsetTopology raise {
  sk.offsets[i].topology.unwrap_or_error(Failure("offset \{i} has no topology"))
}

///|
fn curve_of(sk : @sketch.Sketch, id : String) -> @sketch.Curve {
  guard! sk.curve_index(id) is Some(i)
  sk.curves[i]
}

///|
fn first_arc(sk : @sketch.Sketch, ids : Array[String]) -> String raise {
  for id in ids {
    if curve_of(sk, id).kind is Arc(..) {
      return id
    }
  }
  fail("no arc among \{@debug.to_string(ids)}")
}

///|
/// Why `f` was refused, with the sketch left as it was.
fn refused_unchanged(
  sk : @sketch.Sketch,
  f : () -> Unit raise @sketch.SketchError,
) -> String raise {
  let before = sk.copy()
  let reason = try f() catch {
    e => @debug.to_string(e)
  } noraise {
    _ => fail("was not refused")
  }
  assert_true(sk == before, msg="a refusal changed the sketch: \{reason}")
  reason
}

///|
let rounded_inner_area : Double = 4.0 * 37.6 * 32.6 - (4.0 - PI) * 0.6 * 0.6

///|
test "convex extinction, material ring and identity resurrection" {
  let (sk, sources) = rounded(1.0)
  let source_points = sk.copy().points
  let outer = sk.add_convex_offset(sources, 0.2)
  let inner = sk.add_convex_offset(sources, 1.4)
  assert_eq(inner.curves.length(), 4)
  near(profile_area(sk, inner.curves), 4626.24, 1.0e-8)
  let ring = profile_area(sk, outer.curves) - profile_area(sk, inner.curves)
  near(ring, 332.570619298295, 1.0e-8)
  assert_true(sk.points[:source_points.length()].to_owned() == source_points)
  let roles = topology(sk, 1).roles
  let nodes = roles.map(r => (r.start, r.end))
  let reserved = roles.map(r => r.output)
  assert_true(
    sk.offset_boundary_for_reserved_curves(reserved) == Some(inner.association),
  )
  let sk = reopened(sk)
  sk.validate_offset_topologies()
  resize(sk, 2.0)
  sk.refresh_offsets()
  assert_eq(sk.offset_boundary(inner.association), reserved)
  assert_true(topology(sk, 1).roles.map(r => (r.start, r.end)) == nodes)
  assert_true(sk.offset_boundary_for_reserved_curves(inner.curves) is None)
  near(profile_area(sk, reserved), rounded_inner_area, 1.0e-8)
  resize(sk, 1.0)
  sk.refresh_offsets()
  assert_eq(sk.offset_boundary(inner.association), inner.curves)
}

///|
test "convex legacy upgrade preserves all reserved curve ids" {
  let (sk, sources) = rounded(2.0)
  let made = sk.add_convex_offset(sources, 1.4)
  let nodes = sk.points.length()
  sk.offsets[0].topology = None
  resize(sk, 1.0)
  sk.refresh_offsets()
  assert_eq(topology(sk, 0).roles.map(r => r.output), made.curves)
  assert_eq(sk.points.length(), nodes)
  assert_eq(sk.offsets[0].outputs.length(), 4)
  resize(sk, 2.0)
  sk.refresh_offsets()
  assert_eq(sk.offsets[0].outputs, made.curves)
}

///|
test "convex break detaches arc centres and preserves released geometry" {
  let (sk, sources) = rounded(2.0)
  let made = sk.add_convex_offset(sources, 1.4)
  assert_true(sk.break_offset_topology(made.association) is Some(_))
  let output_points = []
  let source_points = []
  for c in sk.curves {
    if made.curves.contains(c.id) {
      output_points.append(c.kind.point_ids())
    }
    if c.id.has_prefix("source-edge") {
      source_points.append(c.kind.point_ids())
    }
  }
  source_points.sort()
  source_points.dedup()
  assert_true(output_points.all(p => !source_points.contains(p)))
  let frozen = output_points.map(p => (p, at(sk, p)))
  for p in source_points {
    sk.points[p].pos = at(sk, p) + v(7.0, -3.0)
  }
  sk.refresh_offsets()
  for f in frozen {
    assert_true(at(sk, f.0) == f.1)
  }
  near(profile_area(sk, made.curves), rounded_inner_area, 1.0e-8)
}

///|
test "a clockwise convex boundary at the exact radius threshold is a real closed region" {
  let (sk, sources) = rounded(1.4)
  let sources = sources.rev().map(s => (s.0, false))
  let made = sk.add_convex_offset(sources, -1.4)
  assert_eq(made.curves.length(), 4)
  near(profile_area(sk, made.curves), 4.0 * 37.0 * 32.0, 1.0e-8)
}

///|
test "constraints on a convex offset's arc refuse its extinction whole" {
  let (sk, sources) = rounded(2.0)
  let made = sk.add_convex_offset(sources, 1.4)
  guard! sk.curve_index(first_arc(sk, made.curves)) is Some(index)
  sk.add_constraint(Radius(c=index, value=0.6)) |> ignore
  resize(sk, 1.0)
  assert_true(
    refused_unchanged(sk, () => sk.refresh_offsets()).contains("constraint"),
  )
}

///|
test "convex reserved identities are kept" {
  let (sk, sources) = rounded(1.0)
  sk.add_convex_offset(sources, 1.4) |> ignore
  guard! topology(sk, 0).roles.search_by(r => r.retired) is Some(i)
  let retired = topology(sk, 0).roles[i].output
  assert_true(
    refusal(() => sk.add_line(v(1.0, 2.0), v(2.0, 3.0), id=retired)) is Some(_),
  )
  topology(sk, 0).roles[0].start = "source-p0"
  refused_unchanged(sk, () => sk.validate_offset_topologies()) |> ignore
}

///|
test "convex retired arc flags survive extinction and resurrection" {
  let (sk, sources) = rounded(2.0)
  let made = sk.add_convex_offset(sources, 1.4)
  let arc = first_arc(sk, made.curves)
  let curve = curve_of(sk, arc)
  curve.construction = true
  curve.centerline = true
  curve.reversed = true
  curve.fixed = true
  resize(sk, 1.0)
  sk.refresh_offsets()
  assert_true(sk.curve_index(arc) is None)
  let sk = reopened(sk)
  sk.validate_offset_topologies()
  resize(sk, 2.0)
  sk.refresh_offsets()
  let curve = curve_of(sk, arc)
  assert_true(
    curve.construction && curve.centerline && curve.reversed && curve.fixed,
  )
}

///|
test "convex dependency preflight and a disappearing region are refused whole" {
  let (sk, sources) = rounded(1.0)
  refused_unchanged(sk, () => sk.add_convex_offset(sources, 40.0) |> ignore)
  |> ignore
  sk.add_convex_offset(sources, 1.4) |> ignore
  sk.offsets.push({
    sources: Array::make(262_144, ("unrelated", true)),
    outputs: [],
    distance: 1.0,
    closed: false,
    free_ends: false,
    topology: None,
  })
  let reason = refused_unchanged(sk, () => sk.validate_offset_topologies())
  assert_true(reason.contains("work limit"))
}

///|
test "convex rotated and translated support is independent of the world origin" {
  let (sk, sources) = rounded(1.0)
  let turn = 0.317
  let (c, s) = (@det.cos(turn), @det.sin(turn))
  let offset = v(1.0e6, -2.0e6)
  for p in sk.points {
    p.pos = v(p.pos.x * c - p.pos.y * s, p.pos.x * s + p.pos.y * c) + offset
  }
  let made = sk.add_convex_offset(sources, 1.4)
  for id in made.curves {
    guard! curve_of(sk, id).kind is Line(a~, b~)
    for i in 0..<=10 {
      let t = i.to_double() / 10.0
      let q = at(sk, a).scale(1.0 - t) + at(sk, b).scale(t) - offset
      let here = v(q.x * c + q.y * s, -q.x * s + q.y * c)
      assert_true(
        here.x.abs() <= 36.6 + 1.0e-8 && here.y.abs() <= 31.6 + 1.0e-8,
      )
    }
  }
}

///|
/// A closed polygon of `n` sides round (`x`, 0) and its offset by 2 inside, drawn on
/// the sources: a refresh places it. The outputs' ids.
fn polygon_offset(
  sk : @sketch.Sketch,
  name : String,
  n : Int32,
  x : Double,
) -> Array[String] raise {
  let corner = (i : Int32) => {
    let t = i.to_double() / n.to_double() * @values.TAU
    v(x + 30.0 * @det.cos(t), 30.0 * @det.sin(t))
  }
  let nodes = []
  for i in 0..<n {
    nodes.push(sk.add_point(corner(i), id="\{name}-p\{i}"))
  }
  let sources = Array::makei(n, i => ("\{name}-edge\{i}", true))
  let outputs = Array::makei(n, i => "\{name}-out\{i}")
  for i in 0..<n {
    sk.add_line_pts(nodes[i], nodes[(i + 1) % n], id=sources[i].0) |> ignore
  }
  for i, id in outputs {
    let p = sk.add_point(corner(i))
    let q = sk.add_point(corner(i + 1))
    sk.add_line_pts(p, q, id~) |> ignore
  }
  sk.offsets.push({
    sources,
    outputs: outputs.copy(),
    distance: 2.0,
    closed: true,
    free_ends: false,
    topology: None,
  })
  outputs
}

///|
/// Where each curve starts and ends; `None` for one that is not there.
fn ends_of(
  sk : @sketch.Sketch,
  ids : Array[String],
) -> Array[(@values.Vec2, @values.Vec2)?] {
  ids.map(id => {
    guard sk.curve_index(id) is Some(c) &&
      sk.curves[c].kind is (Line(a~, b~) | Arc(a~, b~, ..)) else {
      return None
    }
    Some((at(sk, a), at(sk, b)))
  })
}

///|
/// The rounded offset between the two polygons' drops its arcs and brings them back,
/// and so moves the second polygon's curves along the list.
test "polygon offsets beside a rounded one come out as alone" {
  let (sk, sources) = rounded(2.0)
  let a = polygon_offset(sk, "a", 40, 120.0)
  sk.add_convex_offset(sources, 1.4) |> ignore
  let b = polygon_offset(sk, "b", 40, 200.0)
  let (rounded_alone, sources) = rounded(2.0)
  rounded_alone.add_convex_offset(sources, 1.4) |> ignore
  let alone = @sketch.Sketch::new()
  polygon_offset(alone, "a", 40, 120.0) |> ignore
  polygon_offset(alone, "b", 40, 200.0) |> ignore
  alone.refresh_offsets()
  let polygons = [..a, ..b]
  let want = ends_of(alone, polygons)
  assert_true(want.all(e => e is Some(_)))
  let counts = []
  for r in [2.0, 1.0, 2.0] {
    resize(sk, r)
    resize(rounded_alone, r)
    sk.refresh_offsets()
    rounded_alone.refresh_offsets()
    counts.push(sk.curves.length())
    assert_true(ends_of(sk, polygons) == want, msg="radius \{r}")
    assert_true(
      ends_of(sk, topology(sk, 1).roles.map(r => r.output)) ==
      ends_of(
        rounded_alone,
        topology(rounded_alone, 0).roles.map(r => r.output),
      ),
      msg="radius \{r}",
    )
  }
  assert_eq(counts, [176, 172, 176])
  // A later curve of the same id is never the one read.
  let twins = sk.copy()
  for id in ["b-edge7", "b-out7"] {
    guard! twins.point_index("b-p7") is Some(c)
    let twin = curve_of(twins, id)
    twins.curves.push({ ..twin, kind: Circle(c~, r=1.0), })
  }
  twins.refresh_offsets()
  assert_true(ends_of(twins, polygons) == want)
  // An output gone is refused, and the sketch left as it was.
  let gone = sk.copy()
  gone.curves.retain(c => c.id != "b-out7")
  let reason = refused_unchanged(gone, () => gone.refresh_offsets())
  assert_true(reason.contains("an offset source vanished or changed shape"))
}
