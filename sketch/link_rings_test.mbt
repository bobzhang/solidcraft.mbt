// Ported from `crates/sketch/src/link_identity_tests.rs`: circles about one centre, faces of which only some
// edges have a name, and outlines cut elsewhere.

///|
let of_layer : Json = { "type": "body", "body": "Layer" }

///|
let one_more : LinkGeom = Point(vec2(40.0, 0.0))

///|
/// Circles about centres on the x axis.
fn rounds(l : Array[(Double, Double)]) -> Array[LinkGeom] {
  l.map(x => LinkGeom::Circle(vec2(x.0, 0.0), x.1))
}

///|
/// Two circles of a section, construction lines, each with an arc of the sketch's own on it.
fn layer_section(
  sk : Sketch,
  geom : Array[LinkGeom],
) -> (String, Array[String]) raise {
  let link = link_to(sk, geom, source=of_layer, kind="intersect")
  let circles = sk.link_curves(link)
  assert_eq(circles.length(), 2)
  for k, c in circles {
    sk.curves[c].construction = true
    guard sk.curves[c].kind is Circle(r~, ..) else { fail("a circle") }
    let id = ["on_first", "on_second"][k]
    let arc = sk.add_arc(origin, vec2(0.6, r), vec2(-0.6, r), id~)
    sk.add_constraint(Concentric(a=c, b=arc)) |> ignore
    sk.add_constraint(Equal(a=c, b=arc)) |> ignore
  }
  (link, ids_of(sk, link))
}

///|
/// The link is made again and nothing is dropped: each circle has its id, the radius given, and the arc
/// on it.
fn check_section(
  sk : Sketch,
  link : String,
  geom : Array[LinkGeom],
  ids : Array[String],
  radii : Array[Double],
) -> Unit raise {
  assert_true(sk.update_link(link, geom) == { rebuilt: true, dropped: [], })
  assert_eq(sk.constraints.length(), 4)
  for k, id in ids {
    let c = sk.curve_index(id).unwrap()
    assert_true(sk.curves[c].kind is Circle(r~, ..) && r == radii[k])
    assert_true(sk.curves[c].construction)
    let arc = sk.curve_index(["on_first", "on_second"][k]).unwrap()
    assert_true(
      sk.constraints.any(k => k.kind == Concentric(a=c, b=arc)) &&
      sk.constraints.any(k => k.kind == Equal(a=c, b=arc)),
    )
  }
}

///|
test "circles about one centre stay the same ones when the section is read again" {
  // What was, what is now, and the radii now of the circles in the order they were.
  let cases : Array[
    (Array[(Double, Double)], Array[(Double, Double)], Bool, Array[Double]),
  ] = [
    // Their centre becomes two, also beside other geometry.
    (
      [(0.0, 19.0), (0.0, 17.5)],
      [(3.7e-6, 17.54), (1.4e-5, 18.94)],
      false,
      [18.94, 17.54],
    ),
    (
      [(0.0, 19.0), (0.0, 17.5)],
      [(3.7e-6, 17.54), (1.4e-5, 18.94)],
      true,
      [18.94, 17.54],
    ),
    // Two become one, off the origin too, and as the section moves.
    (
      [(1.4e-5, 18.94), (3.7e-6, 17.54)],
      [(0.0, 17.5), (0.0, 19.0)],
      false,
      [19.0, 17.5],
    ),
    (
      [(100.000014, 18.94), (100.0000037, 17.54)],
      [(100.0, 17.5), (100.0, 19.0)],
      false,
      [19.0, 17.5],
    ),
    (
      [(1.4e-5, 18.94), (3.7e-6, 17.54)],
      [(5.0, 17.5), (5.0, 19.0)],
      false,
      [19.0, 17.5],
    ),
    // Both shrink by more than half of what is between them.
    (
      [(0.0, 28.35), (0.0, 26.69)],
      [(0.0, 27.09), (0.0, 25.51)],
      true,
      [27.09, 25.51],
    ),
    // A new bore among them.
    (
      [(0.0, 28.35), (0.0, 26.69)],
      [(0.0, 27.09), (0.0, 25.51), (0.0, 5.0)],
      false,
      [27.09, 25.51],
    ),
    // A hole beside the centre of a large circle isn't about it.
    ([(0.0, 1.0e6), (5.0, 1.0)], [(5.0, 1.5), (0.0, 1.1e6)], true, [1.1e6, 1.5]),
  ]
  for x in cases {
    let (was, now, more, radii) = x
    let sk = Sketch::new()
    let (link, ids) = layer_section(sk, rounds(was))
    let now = rounds(now)
    if more {
      now.push(one_more)
    }
    check_section(sk, link, now, ids, radii)
  }
}

///|
test "circles get the same ids in place and made again" {
  let before = rounds([(0.0, 10.0), (0.0, 8.0)])
  let after = rounds([(0.0, 8.0), (0.0, 6.0)])
  let sk = Sketch::new()
  let (link, ids) = layer_section(sk, before)
  check_moved(sk, link, after)
  let again = Sketch::new()
  assert_eq(layer_section(again, before), (link, ids))
  check_section(again, link, [..after, one_more], ids, [8.0, 6.0])
  for k, r in [8.0, 6.0] {
    let c = sk.curve_index(ids[k]).unwrap()
    assert_true(sk.curves[c].kind is Circle(r=now, ..) && now == r)
  }
}

///|
test "of two circles about one centre the nearest is left" {
  let sk = Sketch::new()
  let (link, ids) = layer_section(sk, rounds([(0.0, 4.0), (0.0, 3.0)]))
  let gone = sk.constraints[2:].iter().map(k => k.id).collect()
  let update = sk.update_link(link, [..rounds([(0.0, 4.0)]), one_more])
  assert_eq(update.dropped, gone)
  let four = sk.curve_index(ids[0]).unwrap()
  assert_true(sk.curves[four].kind is Circle(r=4.0, ..))
  assert_true(sk.curve_index(ids[1]) is None)

  let sk = Sketch::new()
  let (link, ids) = layer_section(sk, rounds([(0.0, 19.0), (0.0, 17.5)]))
  let gone = sk.constraints[:2].iter().map(k => k.id).collect()
  let update = sk.update_link(link, rounds([(3.7e-6, 17.54)]))
  assert_eq(update.dropped, gone)
  assert_eq(ids_of(sk, link), [ids[1]])
  let left = sk.curve_index(ids[1]).unwrap()
  assert_true(sk.curves[left].kind is Circle(r=17.54, ..))
  let arc = sk.curve_index("on_second").unwrap()
  assert_eq(sk.constraints.length(), 2)
  assert_true(
    sk.constraints.all(k => {
      k.kind == Concentric(a=left, b=arc) || k.kind == Equal(a=left, b=arc)
    }),
  )
}

///|
/// Two circles of a section about the origin, with an arc of the sketch's own about the first.
fn one_held(a : Double, b : Double) -> (Sketch, String) raise {
  let sk = Sketch::new()
  let link = link_to(
    sk,
    rounds([(0.0, a), (0.0, b)]),
    source=of_layer,
    kind="intersect",
  )
  let arc = sk.add_arc(origin, vec2(0.6, a), vec2(-0.6, a), id="on_held")
  sk.add_constraint(Concentric(a=sk.link_curves(link)[0], b=arc)) |> ignore
  (sk, link)
}

///|
test "a held circle goes before a free one, unless they can't be told" {
  let (sk, link) = one_held(19.0, 18.95)
  let ids = ids_of(sk, link)
  let update = sk.update_link(link, rounds([(0.0, 18.97)]))
  assert_true(update.dropped.is_empty())
  let c = sk.curve_index(ids[0]).unwrap()
  assert_true(sk.curves[c].kind is Circle(r=18.97, ..))

  let (sk, link) = one_held(3.0, 3.0 + 1.0e-8)
  let ids = ids_of(sk, link)
  assert_eq(ids.length(), 2)
  let update = sk.update_link(link, [..rounds([(0.0, 3.1)]), one_more])
  assert_true(update.rebuilt)
  assert_true(ids.all(id => sk.curve_index(id) is None))
}

///|
test "circles about one centre keep their line type" {
  let sk = Sketch::new()
  let link = link_to(
    sk,
    rounds([(0.0, 10.0), (0.0, 8.0)]),
    source=of_layer,
    kind="intersect",
  )
  sk.curves[sk.link_curves(link)[1]].construction = true
  let ids = ids_of(sk, link)
  let now = [..rounds([(0.0, 8.0), (0.0, 6.0)]), one_more]
  assert_true(sk.update_link(link, now).rebuilt)
  for k, want in [(8.0, false), (6.0, true)] {
    let c = sk.curves[sk.curve_index(ids[k]).unwrap()]
    assert_true(c.kind is Circle(r~, ..) && r == want.0)
    assert_eq(c.construction, want.1)
  }
}

///|
test "a link of many held holes that is made again drops nothing" {
  let holes = Array::makei(1500, i => {
    LinkGeom::Circle(
      vec2((i % 50).to_double() * 3.0, (i / 50).to_double() * 3.0),
      1.0,
    )
  })
  let sk = Sketch::new()
  let link = link_to(sk, holes, source=of_layer, kind="intersect")
  let circles = sk.link_curves(link)
  assert_eq(circles.length(), 1500)
  for k in 0..<750 {
    sk.add_constraint(Equal(a=circles[2 * k], b=circles[2 * k + 1])) |> ignore
  }
  let ids = ids_of(sk, link)
  let now = [..holes, LinkGeom::Point(vec2(1.5, 1.5))]
  assert_true(sk.update_link(link, now) == { rebuilt: true, dropped: [], })
  assert_true(ids.all(id => sk.curve_index(id) is Some(_)))
}

///|
/// A quarter of a ring with two rounded corners that have no name.
fn quarter_ring(
  inner : Double,
  outer : Double,
  flip : Bool,
) -> (Array[LinkGeom], Array[String]) {
  let r = 4.0
  let v = (x : Double, y : Double) => vec2(x, y)
  let bottom = v((inner + outer - r) * 0.5, 0.0)
  let top = v(0.0, (inner + outer - r) * 0.5)
  let geom : Array[LinkGeom] = [
    Arc(c=origin, a=v(outer, 10.0), b=v(10.0, outer)),
    Arc(c=origin, a=v(inner, 0.0), b=v(0.0, inner)),
    Arc(c=v(outer - r, r), a=v(outer - r, 0.0), b=v(outer, r)),
    Arc(c=v(r, outer - r), a=v(r, outer), b=v(0.0, outer - r)),
    if flip {
      Line(bottom, v(inner, 0.0))
    } else {
      Line(v(inner, 0.0), bottom)
    },
    Line(bottom, v(outer - r, 0.0)),
    Line(v(outer, r), v(outer, 10.0)),
    Line(v(10.0, outer), v(r, outer)),
    Line(v(0.0, outer - r), top),
    Line(top, v(0.0, inner)),
  ]
  let name = (id : String) => "F8:side:\{id}|F8:top"
  (
    geom,
    [
      name("a1"),
      name("a2"),
      "",
      "",
      ..["l1", "l2", "l3", "l4", "l5", "l6"].map(name),
    ],
  )
}

///|
/// A quarter of a ring with points of the sketch's own on both its large arcs.
fn held_quarter() -> (Sketch, String, Array[(String, Bool)]) raise {
  let (geom, names) = quarter_ring(60.0, 80.0, false)
  let sk = Sketch::new()
  let link = link_to(sk, geom, names~)
  let curves = sk.link_curves(link)
  let held = []
  for angle in [0.5, 1.0] {
    for k in 0..<2 {
      let r = if k == 0 { @det.hypot(80.0, 10.0) } else { 60.0 }
      let p = sk.add_point(vec2(r * @det.cos(angle), r * @det.sin(angle)))
      sk.add_constraint(PointOnCurve(p~, c=curves[k])) |> ignore
      held.push((sk.points[p].id, k == 0))
    }
  }
  (sk, link, held)
}

///|
test "a face with a few edges without a name keeps its ids as it is resized" {
  let (sk, link, held) = held_quarter()
  let names = edge_names(sk, link)
  let (geom, fresh) = quarter_ring(25.0, 45.0, true)
  check_moved(
    sk,
    link,
    [..geom[3:], ..geom[:3]],
    names=[..fresh[3:], ..fresh[:3]],
  )
  assert_eq(edge_names(sk, link), names)
  assert_eq(sk.constraints.length(), 4)
  assert_true(sk.solve().ok())
  for x in held {
    let (id, outer) = x
    let p = sk.points[sk.point_index(id).unwrap()].pos
    let r = if outer { @det.hypot(45.0, 10.0) } else { 25.0 }
    assert_true((apart(p, origin) - r).abs() < 1.0e-6)
  }
}

///|
test "arcs with a name keep it as another edge is split" {
  let (sk, link, _) = held_quarter()
  let ids = ids_of(sk, link)
  let (geom, names) = quarter_ring(25.0, 45.0, false)
  guard geom[5] is Line(a, b) else { fail("a line") }
  let middle = vec2((a.x + b.x) / 2.0, 0.0)
  geom[5] = Line(a, middle)
  geom.push(Line(middle, b))
  names[5] = "F8:side:l2a|F8:top"
  names.push("F8:side:l2b|F8:top")
  let update = sk.update_link(link, geom, names~)
  assert_true(update == { rebuilt: true, dropped: [], })
  assert_true(sk.curve_index(ids[0]) is Some(_))
  assert_true(sk.curve_index(ids[1]) is Some(_))
  assert_eq(sk.constraints.length(), 4)
  assert_true(sk.solve().ok())
}

///|
test "holes without a name are told only by staying where they are" {
  let names = ["o0", "o1", "o2", "o3", "", ""]
  let sk = Sketch::new()
  let link = link_to(sk, two_holes(-right, right), names~)
  let still = sk.copy()
  check_refused(sk, link, two_holes(-high, high), names~)
  check_moved(still, link, two_holes(-right, right, size=25.0), names~)
  // Far from the origin, a move of 0.9 mm isn't staying.
  let far = (shift : Double, half : Double) => {
    let x = 1000000.0
    [
      ..box_at(x - half, -half, x + half, half),
      LinkGeom::Circle(vec2(x - 0.25 + shift, 0.0), 0.1),
      Circle(vec2(x + 0.25 + shift, 0.0), 0.1),
    ]
  }
  let sk = Sketch::new()
  let link = link_to(sk, far(0.0, 2.0), names~)
  check_refused(sk, link, far(0.9, 4.0), names~)
}

///|
test "two round ends without a name are told by which end of an arc they meet" {
  let slot = (inner : Double, outer : Double) => {
    let mid = 0.5 * (inner + outer)
    let l : Array[LinkGeom] = [
      Arc(c=origin, a=vec2(outer, 0.0), b=vec2(0.0, outer)),
      Arc(c=origin, a=vec2(inner, 0.0), b=vec2(0.0, inner)),
      Arc(c=vec2(mid, 0.0), a=vec2(inner, 0.0), b=vec2(outer, 0.0)),
      Arc(c=vec2(0.0, mid), a=vec2(0.0, outer), b=vec2(0.0, inner)),
    ]
    l
  }
  let names = ["F8:side:a1|F8:top", "F8:side:a2|F8:top", "", ""]
  let sk = Sketch::new()
  let link = link_to(sk, slot(60.0, 80.0), names~)
  check_moved(sk, link, slot(20.0, 40.0).rev(), names=names.rev())
}

///|
test "a named circle takes what is on it along" {
  let sk = Sketch::new()
  let link = link_to(sk, [Circle(origin, 5.0)], names=["hole-A"])
  let c = sk.link_curves(link)[0]
  let id = sk.curves[c].id
  let rider = sk.add_point(vec2(5.0, 0.0))
  sk.add_constraint(PointOnCurve(p=rider, c~)) |> ignore
  let update = sk.update_link(
    link,
    [Circle(origin, 5.0), Circle(vec2(30.0, 0.0), 5.0)],
    names=["hole-B", "hole-A"],
  )
  assert_true(update == { rebuilt: true, dropped: [], })
  let now = sk.curve_index(id).unwrap()
  guard sk.curve_link_geom(now) is Some(Circle(at, _)) else { fail("a circle") }
  check_near(at, vec2(30.0, 0.0))
  assert_true(
    sk.constraints.any(k => k.kind is PointOnCurve(c~, ..) && c == now),
  )
}

///|
test "an offset of a line whose way isn't known says so" {
  let sk = Sketch::new()
  let link = link_to(sk, [Line(origin, vec2(4.0, 0.0))], kind="intersect", names=[
    "edge-1",
  ])
  let source = ids_of(sk, link)[0]
  let out = sk.add_line(vec2(0.0, 1.0), vec2(4.0, 1.0))
  sk.offsets.push({
    sources: [(source, true)],
    outputs: [sk.curves[out].id],
    distance: 1.0,
    closed: false,
    free_ends: false,
    topology: None,
  })
  sk.refresh_offsets()
  sk.update_link(
    link,
    [
      Line(vec2(4.0, 10.0), vec2(0.0, 10.0)),
      Line(vec2(20.0, 0.0), vec2(24.0, 0.0)),
    ],
    names=["edge-1", "edge-2"],
  )
  |> ignore
  assert_true(sk.curve_index(source) is Some(_))
  let refused = try sk.refresh_offsets() catch {
    _ => true
  } noraise {
    _ => false
  }
  assert_true(refused)
}

///|
test "a spline read the other way round keeps what is on its ends" {
  let spline = (pts : Array[Vec2], degree : Int32) => {
    let l : Array[LinkGeom] = [
      Spline(pts~, control=true, degree~, periodic=false, nurbs=None),
    ]
    l
  }
  let end = vec2(10.0, 0.0)
  let sk = Sketch::new()
  let names = ["spl-1"]
  let link = link_to(sk, spline([origin, vec2(5.0, 1.0), end], 2), names~)
  guard sk.curves[sk.link_curves(link)[0]].kind is Spline(pts~, ..) else {
    fail("a spline")
  }
  let pin = sk.add_point(origin)
  sk.add_constraint(Coincident(p=pin, q=pts[0])) |> ignore
  let id = sk.points[pin].id
  let update = sk.update_link(
    link,
    spline([end, vec2(5.0, 2.0), origin], 1),
    names~,
  )
  assert_true(update.rebuilt)
  assert_true(sk.solve().ok())
  check_near(sk.points[sk.point_index(id).unwrap()].pos, origin, within=1.0e-6)
}

///|
test "a round face cut elsewhere keeps the arcs it was saved with" {
  let p = [vec2(2.0, 0.0), vec2(0.0, 2.0), vec2(-2.0, 0.0), vec2(0.0, -2.0)]
  let held = Array::makei(4, i => {
    LinkGeom::Arc(c=origin, a=p[i], b=p[(i + 1) % 4])
  })
  let sk = Sketch::new()
  let link = link_to(sk, held)
  let ids = ids_of(sk, link)
  let seam = vec2(1.2, 1.6)
  sk.update_link(link, [
    Arc(c=origin, a=p[2], b=seam),
    Arc(c=origin, a=seam, b=p[2]),
  ])
  |> ignore
  assert_eq(ids_of(sk, link), ids)
  assert_true(sk.link_geometry(link) == held)
  guard @regions.find_profiles(sk) is [profile] else { fail("one profile") }
  assert_true((profile.area - 12.566370614359172).abs() < 1.0e-10)
}

///|
test "chords that become an ellipse say what was on them" {
  let c = vec2(10.0, 0.0)
  let (a, b) = (50.0.sqrt(), 5.0)
  let at = (k : Int32) => {
    let t = k.to_double() * 6.283185307179586 / 20.0
    vec2(c.x + a * @det.cos(t), c.y + b * @det.sin(t))
  }
  let sk = Sketch::new()
  let chords = Array::makei(20, k => LinkGeom::Line(at(k), at(k + 1)))
  let link = link_to(sk, chords, kind="intersect")
  assert_eq(sk.link_curves(link).length(), 20)
  let first = curve_that_is(sk, link, chords[0])
  let middle = sk.add_point(
    vec2((at(0).x + at(1).x) / 2.0, (at(0).y + at(1).y) / 2.0),
  )
  let held = sk.add_constraint(PointOnCurve(p=middle, c=first))
  guard sk.curves[first].kind is Line(a=p, b=q) else { fail("a line") }
  let size = sk.add_constraint(Distance(p~, q~, value=apart(at(0), at(1))))
  let sk = Sketch::from_json(
    @json.parse(sk.to_json().stringify(), preserve_number_repr=true),
  )
  let update = sk.update_link(link, [
    Ellipse(c~, major=vec2(c.x + a, c.y), minor=b),
  ])
  assert_true(update == { rebuilt: true, dropped: [held, size], })
  assert_true(sk.constraints.is_empty())
  assert_true(sk.link_geometry(link) is [Ellipse(..)])
  assert_true(!is_lost(sk, link))
}
