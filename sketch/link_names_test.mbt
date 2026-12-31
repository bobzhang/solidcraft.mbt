// Ported from `crates/sketch/src/link_identity_tests.rs`: links whose curves have the names of the edges
// they come from, and what holds on to a link that is made again.

///|
/// The section of a hollow bar whose outer corners are round about the inner ones.
fn hollow(half : Double, wall : Double) -> Array[LinkGeom] {
  let out = half + wall
  let k = [
    vec2(-half, half),
    vec2(-half, -half),
    vec2(half, -half),
    vec2(half, half),
  ]
  [
    Arc(c=k[0], a=vec2(-half, out), b=vec2(-out, half)),
    Line(vec2(-out, half), vec2(-out, -half)),
    Arc(c=k[1], a=vec2(-out, -half), b=vec2(-half, -out)),
    Line(vec2(-half, out), vec2(half, out)),
    Line(vec2(-half, -out), vec2(half, -out)),
    Arc(c=k[3], a=vec2(out, half), b=vec2(half, out)),
    Arc(c=k[2], a=vec2(half, -out), b=vec2(out, -half)),
    Line(vec2(out, half), vec2(out, -half)),
    Line(k[0], k[1]),
    Line(k[0], k[3]),
    Line(k[1], k[2]),
    Line(k[3], k[2]),
  ]
}

///|
test "a face read by the names of its edges keeps its curves in any order" {
  let names = [
    "F1:side:a|F1:top", "F1:side:b|F1:top", "F1:side:c|F1:top", "F1:side:d|F1:top",
  ]
  let shear = (p : Vec2) => vec2(p.x + 3.0 * p.y, p.y)
  let sheared = box_of(10.0).map(g => put(g, shear))
  let fresh = [..sheared[1:], sheared[0]]
  let fresh_names = [..names[1:], names[0]]
  let sk = Sketch::new()
  let link = link_to(sk, box_of(10.0), names~)
  assert_eq(edge_names(sk, link), names)
  let corner = spot_at(sk, link, vec2(10.0, 10.0))
  let free = sk.add_point(vec2(10.0, 10.0))
  sk.add_constraint(Coincident(p=free, q=corner)) |> ignore
  let old = sk.copy()
  check_moved(sk, link, fresh, names=fresh_names)
  assert_eq(edge_names(sk, link), names)
  assert_eq(sk.points[corner].pos, shear(vec2(10.0, 10.0)))
  assert_eq(sk.constraints.length(), 1)
  assert_true(sk.solve().ok())
  check_near(sk.points[free].pos, shear(vec2(10.0, 10.0)), within=1.0e-7)
  // Without the names kept, it is read by where it is.
  old.name_link_curves(link, [], [])
  let plain = old.copy()
  let said = (sk : Sketch, names : Array[String]) => {
    try sk.update_link(link, fresh, names~) catch {
      e => @debug.to_string(e)
    } noraise {
      u => u.rebuilt.to_string()
    }
  }
  assert_eq(said(old, fresh_names), said(plain, []))
  for name in ["points", "curves", "constraints"] {
    assert_eq(part_of(old, name), part_of(plain, name))
  }
}

///|
test "a named face keeps its ids however much its hole grows" {
  let names = Array::makei(12, i => "F2:side:l11|e\{i}")
  let sk = Sketch::new()
  let link = link_to(sk, hollow(12.5, 2.0), names~)
  let corner = spot_at(sk, link, vec2(12.5, 12.5))
  let free = sk.add_point(vec2(12.5, 12.5))
  sk.add_constraint(Coincident(p=free, q=corner)) |> ignore
  let unnamed = sk.copy()
  unnamed.name_link_curves(link, [], [])
  for half in [30.0, 75.0, 5.0, 75.0] {
    check_moved(sk, link, hollow(half, 2.0).rev(), names=names.rev())
    assert_eq(edge_names(sk, link), names)
    check_near(sk.points[corner].pos, vec2(half, half))
    assert_true(sk.solve().ok())
    check_near(sk.points[free].pos, vec2(half, half), within=1.0e-7)
  }
  check_refused(unnamed, link, hollow(30.0, 2.0))
}

///|
test "names don't make a hole of an outline" {
  let names = Array::makei(8, i => "F1:face|e\{i}")
  let sk = Sketch::new()
  let link = link_to(sk, frame_of(true, 10.0, 9.9), names~)
  check_moved(
    sk,
    link,
    frame_of(false, 10.0, 2.0),
    names=[..names[4:], ..names[:4]],
  )
  check_refused(sk, link, frame_of(false, 12.0, 4.0), names~)
  // Turned half round, each edge is still its own.
  let sk = Sketch::new()
  let link = link_to(sk, frame_of(true, 10.0, 9.9), names~)
  let turned = frame_of(true, 12.0, 2.0).map(g => put(g, p => -p))
  check_moved(sk, link, turned, names~)
  assert_eq(edge_names(sk, link), names)
  assert_true(sk.curve_link_geom(sk.link_curves(link)[0]) == Some(turned[0]))
}

///|
fn two_holes(a : Vec2, b : Vec2, size~ : Double = 10.0) -> Array[LinkGeom] {
  [..box_of(size), LinkGeom::Circle(a, 1.0), Circle(b, 1.0)]
}

///|
let right : Vec2 = vec2(3.0, 0.0)

///|
let high : Vec2 = vec2(0.0, 3.0)

///|
test "named holes that turn are told by their names" {
  let names = ["o0", "o1", "o2", "o3", "h_left", "h_right"]
  let sk = Sketch::new()
  let link = link_to(sk, two_holes(-right, right), names~)
  let now = two_holes(-high, high)
  check_moved(sk, link, now, names~)
  assert_true(sk.link_geometry(link)[4:].to_owned() == now[4:].to_owned())
}

///|
fn chamfered(s : Double, cut : Double) -> Array[LinkGeom] {
  let c = s - cut
  closed([
    vec2(-c, -s),
    vec2(c, -s),
    vec2(s, -c),
    vec2(s, c),
    vec2(c, s),
    vec2(-c, s),
    vec2(-s, c),
    vec2(-s, -c),
  ])
}

///|
fn curve_that_is(sk : Sketch, link : String, geom : LinkGeom) -> Int32 raise {
  for c in sk.link_curves(link) {
    if sk.curve_link_geom(c) == Some(geom) {
      return c
    }
  }
  fail("no such curve")
}

///|
test "a face made again keeps constraints on the edges that are left" {
  let sk = Sketch::new()
  let link = link_to(sk, box_of(10.0))
  let top = curve_that_is(sk, link, Line(vec2(10.0, 10.0), vec2(-10.0, 10.0)))
  let top_id = sk.curves[top].id
  let corner = spot_at(sk, link, vec2(10.0, -10.0))
  let on_edge = sk.add_point(vec2(3.0, 10.0))
  let at_corner = sk.add_point(vec2(10.0, -10.0))
  let on_edge_id = sk.points[on_edge].id
  let kept = sk.add_constraint(PointOnCurve(p=on_edge, c=top))
  let lost = sk.add_constraint(Coincident(p=at_corner, q=corner))
  let update = sk.update_link(link, chamfered(10.0, 2.0))
  assert_true(update == { rebuilt: true, dropped: [lost], })
  let top = sk.curve_index(top_id).unwrap()
  assert_true(
    sk.curve_link_geom(top) == Some(Line(vec2(8.0, 10.0), vec2(-8.0, 10.0))),
  )
  let on_edge = sk.point_index(on_edge_id).unwrap()
  assert_true(
    sk.constraints.any(k => {
      k.id == kept && k.kind == PointOnCurve(p=on_edge, c=top)
    }),
  )
  assert_true(sk.solve().ok())
}

///|
test "pieces of an edge that goes are free" {
  let sk = Sketch::new()
  let link = link_to(sk, chamfered(10.0, 2.0))
  let source = curve_that_is(sk, link, Line(vec2(10.0, 8.0), vec2(8.0, 10.0)))
  let source_id = sk.curves[source].id
  let piece = sk.add_line(vec2(10.0, 8.0), vec2(9.0, 9.0))
  let piece_id = sk.curves[piece].id
  sk.curves[piece].cut_from = Some(source_id)
  assert_true(sk.update_link(link, box_of(10.0)).rebuilt)
  assert_true(sk.curve_index(source_id) is None)
  assert_true(sk.curves[sk.curve_index(piece_id).unwrap()].cut_from is None)
}

///|
test "neither end of a small chamfer is the corner it cut" {
  let sk = Sketch::new()
  let link = link_to(sk, box_of(500.0))
  let (corner, other) = (vec2(500.0, 500.0), vec2(-500.0, 500.0))
  let id_at = (at : Vec2) => sk.points[spot_at(sk, link, at)].id
  let corner_id = id_at(corner)
  let other_id = id_at(other)
  let hold = (at : Vec2) => {
    let p = sk.add_point(at)
    sk.add_constraint(Coincident(p~, q=spot_at(sk, link, at)))
  }
  let on_corner = hold(corner)
  let on_other = hold(other)
  let (a, b) = (vec2(500.0, 499.5), vec2(499.5, 500.0))
  let update = sk.update_link(
    link,
    closed([vec2(-500.0, -500.0), vec2(500.0, -500.0), a, b, other]),
  )
  assert_true(update.rebuilt)
  assert_true(id_at(a) != corner_id && id_at(b) != corner_id)
  assert_true(update.dropped.contains(on_corner))
  assert_eq(id_at(other), other_id)
  assert_true(!update.dropped.contains(on_other))
  assert_true(sk.constraints.any(k => k.id == on_other))
}

///|
test "arcs about one centre keep their ids when it is read as two" {
  let r3 = 5.0 * 3.0.sqrt()
  let s = 5.0 * half_root
  let boundary = (inner : Vec2) => {
    let l : Array[LinkGeom] = [
      Arc(c=origin, a=vec2(r3, -5.0), b=vec2(-r3, -5.0)),
      Line(vec2(-r3, -5.0), vec2(r3, -5.0)),
      Arc(c=inner, a=vec2(s, -s), b=vec2(-s, -s)),
      Line(vec2(-s, -s), vec2(s, -s)),
    ]
    l
  }
  let sk = Sketch::new()
  let link = link_to(sk, boundary(origin))
  assert_eq(sk.link_points(link).length(), 5)
  let ids = ids_of(sk, link)
  let off = vec2(0.0, 5.0e-7)
  assert_true(sk.update_link(link, boundary(off)).rebuilt)
  assert_eq(sk.link_points(link).length(), 6)
  for id in ids {
    assert_eq(sk.curves[sk.curve_index(id).unwrap()].link, Some(link))
  }
  guard sk.curve_link_geom(sk.curve_index(ids[2]).unwrap()) is Some(Arc(c~, ..)) else {
    fail("an arc")
  }
  check_near(c, off, within=1.0e-12)
}

///|
test "a face whose edge pieces are numbered afresh keeps its ids" {
  // Two splines and two arcs that close one loop, with a rounding `e` in the last digits, the first
  // spline's start `gap` off the arc's end and a point of it `far` off.
  let spline = (pts : Array[Vec2], k : Double) => {
    let inner = pts.length() - 3
    let knots = [0.0, 0.0, 0.0]
    for i in 1..<=inner {
      knots.push(k * i.to_double() / (inner + 1).to_double())
    }
    knots.append([k, k, k])
    LinkGeom::Spline(
      pts~,
      control=true,
      degree=2,
      periodic=false,
      nurbs=Some({ knots, weights: [], }),
    )
  }
  let v = (x : Double, y : Double) => vec2(x, y)
  let read = (e : Double, gap : Double, far : Double) => {
    [
      spline(
        [
          v(1.0, gap),
          v(1.4, 0.6 + e),
          v(1.5 + e + far, 1.5),
          v(0.6, 1.4),
          v(0.0, 1.0),
        ],
        30.0 + e,
      ),
      Arc(c=origin, a=v(0.0, -1.0), b=v(1.0, 0.0)),
      spline(
        [v(-1.0, 0.0), v(-1.4, -0.8), v(-0.8, -1.4 - e), v(0.0, -1.0)],
        20.0 - e,
      ),
      Arc(c=origin, a=v(0.0, 1.0), b=v(-1.0, 0.0)),
    ]
  }
  let names = (a : Int32, b : Int32) => {
    ["rim#\{a}", "rim#2", "rim#\{b}", "rim#4"]
  }
  let sk = Sketch::new()
  let link = link_to(sk, read(0.0, 0.0, 0.0))
  check_moved(sk, link, read(0.0, 0.0, 0.0), names=names(1, 3))
  // A point of each curve by the curve's id.
  let spots = () => {
    let out : Map[String, Vec2] = Map([])
    for c in sk.link_curves(link) {
      out[sk.curves[c].id] = match sk.curve_link_geom(c) {
        Some(Spline(pts~, ..)) => pts[2]
        Some(Arc(a~, ..)) => a
        _ => origin
      }
    }
    out
  }
  let saved = spots()
  let check_same = () => {
    let now = spots()
    assert_eq(now.length(), saved.length())
    for id, at in saved {
      check_near(now[id], at, within=1.0e-6)
    }
  }
  assert_eq(edge_names(sk, link), names(1, 3))
  check_moved(sk, link, read(1.0e-12, 0.0, 0.0), names=names(3, 1))
  check_same()
  assert_eq(edge_names(sk, link), names(3, 1))
  sk.update_link(link, read(1.0e-12, 1.0e-14, 0.0), names=names(1, 3)) |> ignore
  check_same()
  let ids = ids_of(sk, link)
  let first = saved
    .iter()
    .filter(x => apart(x.1, v(1.5, 1.5)) < 1.0e-6)
    .map(x => x.0)
    .collect()
  assert_eq(
    edge_names(sk, link)[ids.search_by(id => first.contains(id)).unwrap()],
    "rim#1",
  )
  // A spline that did move is moved.
  sk.update_link(link, read(0.0, 0.0, 0.1), names=names(3, 1)) |> ignore
  let mut found = false
  for g in sk.link_geometry(link) {
    if g is Spline(pts~, ..) && apart(pts[0], v(1.0, 0.0)) < 1.0e-9 {
      check_near(pts[2], v(1.6, 1.5))
      found = true
    }
  }
  assert_true(found)
}

///|
test "an arc saved as two keeps them when it is read whole" {
  let start = vec2(5.0, 0.0)
  let join = vec2(-5.0, 0.0)
  let end = vec2(0.0, -5.0)
  let sk = Sketch::new()
  let link = link_to(sk, [
    Arc(c=origin, a=start, b=join),
    Arc(c=origin, a=join, b=end),
    Line(end, start),
  ])
  let other = sk.copy()
  let ids = ids_of(sk, link)
  sk.update_link(link, [Arc(c=origin, a=start, b=end), Line(end, start)])
  |> ignore
  assert_eq(ids_of(sk, link), ids)
  let quarter = 1.5707963267948966
  let area = (sk : Sketch) => {
    guard @regions.find_profiles(sk) is [profile] else { fail("one profile") }
    profile.area
  }
  assert_true((area(sk) - 12.5 * (3.0 * quarter + 1.0)).abs() < 1.0e-9)
  // With its ends the other way round it is the other arc, and the split isn't on it.
  other.update_link(link, [Arc(c=origin, a=end, b=start), Line(start, end)])
  |> ignore
  assert_eq(ids_of(other, link).length(), 2)
  assert_true((area(other) - 12.5 * (quarter - 1.0)).abs() < 1.0e-9)
}

///|
test "a long chain that moved keeps its curves and points" {
  let chain = (by : Vec2) => {
    Array::makei(4000, k => {
      let x = k.to_double()
      LinkGeom::Conic(
        a=vec2(x, 0.0) + by,
        apex=vec2(x + 0.5, 0.5) + by,
        b=vec2(x + 1.0, 0.0) + by,
        rho=0.5,
      )
    })
  }
  let sk = Sketch::new()
  sk.add_point(vec2(-5.0, -5.0)) |> ignore
  let link = link_to(sk, chain(origin), source=of_edge)
  link_to(sk, box_of(50.0), source=of_edge) |> ignore
  assert_eq(sk.link_points(link).length(), 8001)
  let fresh = chain(vec2(0.25, 0.75))
  check_moved(sk, link, fresh)
  assert_true(sk.link_geometry(link) == fresh)
}

///|
test "a link is made again only where nothing holds it" {
  let held = frame_of(true, 10.0, 9.9)
  let fresh = frame_of(false, 10.0, 2.0)
  let sk = Sketch::new()
  let link = link_to(sk, held)
  assert_true(sk.renew_link(link, fresh).rebuilt)
  assert_true(!is_lost(sk, link))
  assert_true(sk.link_geometry(link) == fresh)
  for hold in ["construction", "text path", "point"] {
    let sk = Sketch::new()
    let link = link_to(sk, held)
    let first = sk.link_curves(link)[0]
    match hold {
      "construction" => sk.curves[first].construction = true
      "text path" => {
        let text = sk.add_link({
          "kind": "text",
          "source": {
            "type": "text",
            "text": "O",
            "at": [0, 0],
            "height": 1,
            "angle": 0,
            "style": { "path": Json::string(sk.curves[first].id) },
          },
        })
        sk.draw_link(text, [Circle(vec2(30.0, 0.0), 0.5)])
      }
      _ => {
        let p = sk.add_point(vec2(10.0, 10.0))
        sk.add_constraint(PointOnCurve(p~, c=first)) |> ignore
      }
    }
    let before = sk.to_json().stringify()
    let refused = try sk.renew_link(link, fresh) catch {
      _ => true
    } noraise {
      _ => false
    }
    assert_true(refused)
    assert_eq(sk.to_json().stringify(), before)
  }
}
