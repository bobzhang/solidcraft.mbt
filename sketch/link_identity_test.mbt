// Ported from `crates/sketch/src/link_identity_tests.rs`: which curves and points a link keeps when what
// it follows is read again.

///|
using @values {vec2, type Vec2}

///|
using @sketch {type Sketch, type LinkGeom}

///|
let origin : Vec2 = vec2(0.0, 0.0)

///|
let half_root : Double = 0.7071067811865476

///|
let of_face : Json = { "type": "face", "body": "Case", "at": [0, 0, 0] }

///|
let of_edge : Json = { "type": "edge", "body": "Body1", "at": [5, 0, 0] }

///|
fn link_to(
  sk : Sketch,
  geom : Array[LinkGeom],
  source~ : Json = of_face,
  kind~ : String = "project",
  names~ : Array[String] = [],
) -> String raise {
  let id = sk.add_link({ "kind": Json::string(kind), "source": source })
  sk.draw_link(id, geom)
  if !names.is_empty() {
    sk.name_link_curves(id, geom, names)
  }
  id
}

///|
fn ids_of(sk : Sketch, link : String) -> Array[String] {
  sk.link_curves(link).map(c => sk.curves[c].id)
}

///|
fn spots_of(sk : Sketch, link : String) -> Array[Vec2] {
  sk.link_points(link).map(p => sk.points[p].pos)
}

///|
fn part_of(sk : Sketch, name : String) -> String {
  match sk.to_json() {
    Object(o) => o.get(name).map(x => x.stringify()).unwrap_or("")
    _ => ""
  }
}

///|
fn is_lost(sk : Sketch, link : String) -> Bool {
  match sk.to_json() {
    Object({ "links": Array(links), .. }) =>
      links.any(l => {
        l is Object({ "id": String(id), "lost": True, .. }) && id == link
      })
    _ => false
  }
}

///|
fn edge_names(sk : Sketch, link : String) -> Array[String] {
  guard sk.to_json() is Object({ "links": Array(links), .. }) else { return [] }
  for l in links {
    if l is Object({ "id": String(id), "curve_edges": Array(names), .. }) &&
      id == link {
      return names.map(n => if n is String(n) { n } else { "?" })
    }
  }
  []
}

///|
/// The update is refused: the sketch's points and curves are as they were, and the link is lost.
fn check_refused(
  sk : Sketch,
  link : String,
  geom : Array[LinkGeom],
  names~ : Array[String] = [],
) -> Unit raise {
  let points = part_of(sk, "points")
  let curves = part_of(sk, "curves")
  let refused = try sk.update_link(link, geom, names~) catch {
    _ => true
  } noraise {
    _ => false
  }
  assert_true(refused)
  assert_eq(part_of(sk, "points"), points)
  assert_eq(part_of(sk, "curves"), curves)
  assert_true(is_lost(sk, link))
}

///|
/// The link moves in place: its curves keep their ids, and it isn't lost.
fn check_moved(
  sk : Sketch,
  link : String,
  geom : Array[LinkGeom],
  names~ : Array[String] = [],
) -> Unit raise {
  let ids = ids_of(sk, link)
  let points = sk.link_points(link)
  assert_true(
    sk.update_link(link, geom, names~) == { rebuilt: false, dropped: [], },
  )
  assert_eq(ids_of(sk, link), ids)
  assert_eq(sk.link_points(link), points)
  assert_true(!is_lost(sk, link))
}

///|
fn check_near(p : Vec2, q : Vec2, within~ : Double = 1.0e-9) -> Unit raise {
  if !(apart(p, q) < within) {
    fail("\{p.x}, \{p.y} isn't \{q.x}, \{q.y}")
  }
}

///|
fn closed(pts : Array[Vec2]) -> Array[LinkGeom] {
  Array::makei(pts.length(), i => {
    LinkGeom::Line(pts[i], pts[(i + 1) % pts.length()])
  })
}

///|
fn box_at(
  x0 : Double,
  y0 : Double,
  x1 : Double,
  y1 : Double,
) -> Array[LinkGeom] {
  closed([vec2(x0, y0), vec2(x1, y0), vec2(x1, y1), vec2(x0, y1)])
}

///|
fn box_of(size : Double) -> Array[LinkGeom] {
  box_at(-size, -size, size, size)
}

///|
fn frame_of(
  outer_first : Bool,
  outer : Double,
  inner : Double,
) -> Array[LinkGeom] {
  if outer_first {
    [..box_of(outer), ..box_of(inner)]
  } else {
    [..box_of(inner), ..box_of(outer)]
  }
}

///|
fn put(g : LinkGeom, to : (Vec2) -> Vec2) -> LinkGeom {
  match g {
    Line(a, b) => Line(to(a), to(b))
    Arc(c~, a~, b~) => Arc(c=to(c), a=to(a), b=to(b))
    other => other
  }
}

///|
fn put_by(geom : Array[LinkGeom], by : Vec2) -> Array[LinkGeom] {
  geom.map(g => put(g, p => p + by))
}

///|
fn halves(c : Vec2, to : Vec2) -> Array[LinkGeom] {
  [Arc(c~, a=c + to, b=c - to), Arc(c~, a=c - to, b=c + to)]
}

///|
fn spot_at(sk : Sketch, link : String, at : Vec2) -> Int32 raise {
  for p in sk.link_points(link) {
    if apart(sk.points[p].pos, at) < 1.0e-9 {
      return p
    }
  }
  fail("no point there")
}

///|
test "a projection of another kind keeps its id and its offset only as the same whole edge" {
  for reverse in [false, true] {
    for change in ["same", "other edge", "split", "trimmed", "unnamed"] {
      let sk = Sketch::new()
      let pts = [vec2(1.0, 0.0), vec2(1.0, 1.0), vec2(0.0, 1.0)]
      if reverse {
        pts.rev_in_place()
      }
      let saved : Array[LinkGeom] = [
        Spline(
          pts~,
          control=true,
          degree=2,
          periodic=false,
          nurbs=Some({
            knots: [0.0, 0.0, 0.0, 1.0, 1.0, 1.0],
            weights: [1.0, half_root, 1.0],
          }),
        ),
      ]
      let link = sk.add_link(
        if change == "unnamed" {
          { "kind": "project", "source": of_edge }
        } else {
          { "kind": "project", "source": of_edge, "edge_name": "cap-edge" }
        },
      )
      sk.draw_link(link, saved)
      let source = sk.curve_index("s1").unwrap()
      let made = sk.offset_freeform_chain([(source, true)], 0.2)
      sk.record_freeform_chain_offset([(source, true)], made, 0.2)
      let outputs = sk.freeform_chain_offsets[0].outputs.copy()
      let middle = vec2(half_root, half_root)
      let held = sk.add_point(middle)
      let held_id = sk.points[held].id
      sk.add_constraint(PointOnCurve(p=held, c=source)) |> ignore
      let (x, y) = (vec2(1.0, 0.0), vec2(0.0, 1.0))
      let (fresh, names) : (Array[LinkGeom], Array[String]) = match change {
        "split" =>
          (
            [Arc(c=origin, a=x, b=middle), Arc(c=origin, a=middle, b=y)],
            ["cap-edge", "cap-edge"],
          )
        "trimmed" => ([Arc(c=origin, a=x, b=middle)], ["cap-edge"])
        "other edge" => ([Arc(c=origin, a=x, b=y)], ["different-edge"])
        _ => ([Arc(c=origin, a=x, b=y)], ["cap-edge"])
      }
      sk.update_link(link, fresh, names~) |> ignore
      assert_eq(sk.freeform_chain_offsets.length(), 1)
      assert_eq(sk.freeform_chain_offsets[0].outputs, outputs)
      if change == "same" {
        let s1 = sk.curve_index("s1").unwrap()
        assert_true(sk.curves[s1].kind is Arc(..))
        assert_eq(sk.freeform_chain_offsets[0].sources, [("s1", !reverse)])
        let held = sk.point_index(held_id).unwrap()
        assert_true(
          sk.constraints.any(k => k.kind == PointOnCurve(p=held, c=s1)),
        )
        sk.refresh_offsets()
        assert_eq(sk.freeform_chain_offsets[0].outputs, outputs)
      } else {
        assert_true(sk.curve_index("s1") is None)
        let why = try sk.refresh_offsets() catch {
          e => @debug.to_string(e)
        } noraise {
          _ => ""
        }
        assert_true(why.contains("source vanished"))
      }
    }
  }
}

///|
test "a saved face keeps its ids when its loops come in another order" {
  let sk = Sketch::new()
  let link = link_to(sk, frame_of(false, 10.0, 8.0))
  guard sk.curves[sk.link_curves(link)[0]].kind is Line(a~, ..) else {
    fail("a line")
  }
  let free = sk.add_point(vec2(-8.0, -8.0))
  sk.add_constraint(Coincident(p=free, q=a)) |> ignore
  let sk = Sketch::from_json(
    @json.parse(sk.to_json().stringify(), preserve_number_repr=true),
  )
  let before = sk.to_json().stringify()
  assert_true(!sk.update_link(link, frame_of(true, 10.0, 8.0)).rebuilt)
  assert_eq(sk.to_json().stringify(), before)
  assert_true(sk.solve().ok())
  assert_eq(sk.points[free].pos, vec2(-8.0, -8.0))
}

///|
test "a face that was resized and reordered keeps its constraints" {
  let sk = Sketch::new()
  let link = link_to(sk, frame_of(false, 10.0, 8.0))
  let points = sk.link_points(link)
  let was = spots_of(sk, link)
  let free = sk.add_point(vec2(-8.0, -8.0))
  sk.add_constraint(Coincident(p=free, q=points[0])) |> ignore
  let to = (p : Vec2) => vec2(p.x * 2.0, p.y * 3.0)
  let fresh = frame_of(true, 10.0, 8.0).map(g => {
    match g {
      Line(a, b) => LinkGeom::Line(to(b), to(a))
      g => g
    }
  })
  check_moved(sk, link, fresh)
  assert_eq(spots_of(sk, link), was.map(to))
  assert_true(sk.solve().ok())
  check_near(sk.points[free].pos, vec2(-16.0, -24.0), within=1.0e-7)
}

///|
test "a face that can't be told keeps its last geometry and is lost" {
  let sk = Sketch::new()
  let link = link_to(sk, frame_of(true, 10.0, 9.9))
  check_refused(sk, link, frame_of(false, 10.0, 2.0))
}

///|
fn squares(n : Int32) -> Array[LinkGeom] {
  Array::makei(n, i => box_of((i + 1).to_double())).flatten()
}

///|
test "a large face in another order is refused, not searched" {
  let sk = Sketch::new()
  let geom = squares(129)
  let link = link_to(sk, geom)
  check_moved(sk, link, geom)
  let turned = Array::makei(129, i => box_of((129 - i).to_double())).flatten()
  check_refused(sk, link, turned)
}

///|
test "a large face follows a small move for its size" {
  for step in [(0.0, 1.0e-8), (1000.0, 1.0e-5), (100000.0, 1.0e-3)] {
    let (offset, delta) = step
    let sk = Sketch::new()
    let geom = put_by(squares(129), vec2(offset, offset))
    let link = link_to(sk, geom)
    let points = sk.link_points(link)
    let old = spots_of(sk, link)
    let free = sk.add_point(old[0])
    sk.add_constraint(Coincident(p=free, q=points[0])) |> ignore
    let constraints = part_of(sk, "constraints")
    let shift = vec2(delta, -delta)
    let fresh = put_by(geom, shift)
    check_moved(sk, link, fresh)
    assert_eq(part_of(sk, "constraints"), constraints)
    assert_eq(spots_of(sk, link), old.map(p => p + shift))
    if offset == 0.0 {
      check_refused(sk, link, put_by(fresh, vec2(1.0, 0.0)))
    }
  }
}

///|
test "a conic and an ellipse take their new numbers" {
  let sk = Sketch::new()
  let geom = (rho : Double, minor : Double) => {
    let l : Array[LinkGeom] = [
      Conic(a=vec2(1.0, 1.0), apex=vec2(2.0, 3.0), b=vec2(4.0, 1.0), rho~),
      Ellipse(c=vec2(10.0, 10.0), major=vec2(14.0, 10.0), minor~),
    ]
    l
  }
  let link = link_to(sk, geom(0.4, 2.0), source={ "type": "origin" })
  check_moved(sk, link, geom(0.6, 3.0))
  assert_true(sk.curves[0].kind is Conic(rho=0.6, ..))
  assert_true(sk.curves[1].kind is Ellipse(r=3.0, ..))
}

///|
test "many curves on few points are not matched" {
  let sk = Sketch::new()
  let arcs = (c : Vec2) => {
    Array::makei(513, _ => {
      LinkGeom::Arc(c~, a=c + vec2(1.0, 0.0), b=c + vec2(0.0, 1.0))
    })
  }
  let link = link_to(sk, arcs(vec2(1.0, 1.0)))
  assert_eq(sk.link_points(link).length(), 3)
  check_refused(sk, link, arcs(vec2(3.0, 3.0)))
}

///|
test "the circles of a round rim stay the inner and the outer one" {
  let sk = Sketch::new()
  let link = link_to(sk, [Circle(origin, 8.0), Circle(origin, 10.0)])
  check_moved(sk, link, [Circle(origin, 20.0), Circle(origin, 16.0)])
  assert_true(sk.curves[0].kind is Circle(r=16.0, ..))
  assert_true(sk.curves[1].kind is Circle(r=20.0, ..))
  check_refused(sk, link, [Circle(origin, 18.0), Circle(origin, 18.0)])
}

///|
test "an arc's centre is matched with a centre, however near an end is" {
  let sk = Sketch::new()
  let geometry = (half : Double, x : Double) => {
    [..box_of(half), ..halves(vec2(x, -16.5), vec2(3.0, 0.0))]
  }
  let link = link_to(sk, geometry(38.0, -26.5))
  check_moved(sk, link, geometry(43.0, -31.5))
  let mut arcs = 0
  for i in sk.link_curves(link) {
    if sk.curves[i].kind is Arc(c~, a~, b~) {
      arcs += 1
      let c = sk.points[c].pos
      assert_eq(c, vec2(-31.5, -16.5))
      assert_true((apart(sk.points[a].pos, c) - 3.0).abs() < 1.0e-9)
      assert_true((apart(sk.points[b].pos, c) - 3.0).abs() < 1.0e-9)
    }
  }
  assert_eq(arcs, 2)
}

///|
test "a loop in a loop is matched before a corner near by" {
  let around = (x : Double, y : Double) => box_at(-x, -y, x, y)
  let sk = Sketch::new()
  let link = link_to(sk, [..around(38.0, 28.0), ..around(40.0, 30.0)])
  let before = spots_of(sk, link)
  check_moved(sk, link, [..around(41.0, 36.0), ..around(38.0, 33.0)])
  let sign = (x : Double) => if x < 0.0 { -1.0 } else { 1.0 }
  assert_eq(
    spots_of(sk, link),
    before.map(p => {
      if p.x.abs() == 38.0 {
        vec2(p.x, sign(p.y) * 33.0)
      } else {
        vec2(sign(p.x) * 41.0, sign(p.y) * 36.0)
      }
    }),
  )
}

///|
test "a hole that stays is kept as its face grows" {
  let geometry = (width : Double) => {
    [
      ..box_at(0.0, 0.0, width, 30.0),
      ..halves(vec2(20.0, 15.0), vec2(5.0, 0.0)),
    ]
  }
  let sk = Sketch::new()
  let link = link_to(sk, geometry(40.0))
  let saved = sk.copy()
  check_moved(sk, link, geometry(50.0))
  for i in sk.link_curves(link) {
    if sk.curves[i].kind is Arc(..) {
      assert_true(sk.curves[i].kind == saved.curves[i].kind)
      for p in sk.curves[i].kind.point_ids() {
        assert_eq(sk.points[p].id, saved.points[p].id)
        assert_eq(sk.points[p].pos, saved.points[p].pos)
      }
    }
  }
}

///|
test "loops that touch or cross are refused" {
  let hole = (x : Double) => {
    let l : Array[LinkGeom] = [Circle(origin, 10.0), Circle(vec2(x, 0.0), 1.0)]
    l
  }
  for x in [9.0, 11.0] {
    let sk = Sketch::new()
    let link = link_to(sk, hole(0.0))
    check_refused(sk, link, hole(x))
  }
  // A small hole across a long edge, far away.
  let plate = (y : Double) => {
    [..box_at(-1.0e8, 1.0, 1.0e8, 10.0), LinkGeom::Circle(vec2(1.0e6, y), 2.0)]
  }
  let sk = Sketch::new()
  let link = link_to(sk, plate(5.0))
  check_refused(sk, link, plate(0.0))
  // A tiny circle across a huge one.
  let beside = (by : Double) => {
    let r = 1.0e8 + by
    let l : Array[LinkGeom] = [
      Circle(origin, 1.0e8),
      Circle(vec2(half_root * r, half_root * r), 2.0),
    ]
    l
  }
  let sk = Sketch::new()
  let link = link_to(sk, beside(10.0))
  check_refused(sk, link, beside(1.0))
  // Lines that cross at a corner of a huge loop.
  let sk = Sketch::new()
  let link = link_to(sk, box_of(10.0))
  check_refused(
    sk,
    link,
    closed([
      origin,
      vec2(0.04, 0.04),
      vec2(0.0, 0.04),
      vec2(0.04, 0.0),
      vec2(9.0e8, 0.0),
      vec2(9.0e8, 10.0),
      vec2(0.0, 10.0),
    ]),
  )
}

///|
/// A plate with a block on it and a pad, whose corners meet where `pad_x` is 30.
fn corner_face(pad_x : Double) -> Array[LinkGeom] {
  [
    ..box_at(0.0, 0.0, 50.0, 40.0),
    ..box_at(15.0, 10.0, 30.0, 25.0),
    ..box_at(pad_x, 25.0, pad_x + 6.0, 31.0),
  ]
}

///|
test "two holes of a face may meet at a corner" {
  let sk = Sketch::new()
  let link = link_to(sk, corner_face(30.0))
  assert_eq(sk.link_curves(link).length(), 12)
  assert_eq(sk.link_points(link).length(), 11)
  check_moved(sk, link, corner_face(30.0))
  check_refused(sk, link, corner_face(29.0))
  let holes : Array[Array[LinkGeom]] = [
    [Circle(vec2(40.0, 10.0), 2.0)],
    [Circle(vec2(5.0, 35.0), 2.0)],
    box_at(38.0, 10.0, 42.0, 14.0),
  ]
  for hole in holes {
    let geom = [..corner_face(30.0), ..hole]
    let sk = Sketch::new()
    let link = link_to(sk, geom)
    check_moved(sk, link, geom)
  }
}

///|
test "a face with loops that meet keeps its points through rounding" {
  let sk = Sketch::new()
  let link = link_to(sk, corner_face(30.0))
  let saved = spots_of(sk, link)
  let noise = vec2(3.0e-9, -2.0e-9)
  check_moved(sk, link, put_by(corner_face(30.0), noise))
  assert_eq(spots_of(sk, link), saved)
  let shift = vec2(5.0e-7, 0.0)
  check_moved(sk, link, put_by(corner_face(30.0), shift))
  for i, p in spots_of(sk, link) {
    check_near(p, saved[i] + shift, within=1.0e-12)
  }
  let holed = (r : Double) => {
    [..corner_face(30.0), LinkGeom::Circle(vec2(5.0, 35.0), r)]
  }
  let sk = Sketch::new()
  let link = link_to(sk, holed(2.0))
  let saved = spots_of(sk, link)
  check_moved(sk, link, holed(2.000002))
  assert_eq(spots_of(sk, link), saved)
  assert_true(sk.curves.any(c => c.kind is Circle(r=2.000002, ..)))
  // Loops that don't touch take what they are read as.
  let sk = Sketch::new()
  let link = link_to(sk, frame_of(true, 10.0, 8.0))
  let was = spots_of(sk, link)
  check_moved(sk, link, put_by(frame_of(true, 10.0, 8.0), noise))
  for i, p in spots_of(sk, link) {
    check_near(p, was[i] + noise, within=1.0e-12)
  }
}

///|
/// A rectangle with rounded corners.
fn round_box(x : Double, y : Double, r : Double) -> Array[LinkGeom] {
  let centres = [
    vec2(x - r, -y + r),
    vec2(x - r, y - r),
    vec2(-x + r, y - r),
    vec2(-x + r, -y + r),
  ]
  let ways = [vec2(0.0, -r), vec2(r, 0.0), vec2(0.0, r), vec2(-r, 0.0)]
  let out : Array[LinkGeom] = []
  for i, c in centres {
    let a = c + ways[i]
    out.push(Line(centres[(i + 3) % 4] + ways[i], a))
    out.push(Arc(c~, a~, b=c + ways[(i + 1) % 4]))
  }
  out
}

///|
test "rounded corners about one centre keep to their loops" {
  let sk = Sketch::new()
  let link = link_to(
    sk,
    [..round_box(38.0, 28.0, 2.0), ..round_box(40.0, 30.0, 4.0)],
  )
  check_moved(
    sk,
    link,
    [..round_box(41.0, 36.0, 4.0), ..round_box(38.0, 33.0, 1.0)],
  )
  let want = [..round_box(38.0, 33.0, 1.0), ..round_box(41.0, 36.0, 4.0)]
  for i, c in sk.link_curves(link) {
    match (sk.curve_link_geom(c), want[i]) {
      (Some(Line(a, b)), Line(p, q)) => {
        check_near(a, p, within=1.0e-10)
        check_near(b, q, within=1.0e-10)
      }
      (Some(Arc(c~, a~, b~)), Arc(c=o, a=p, b=q)) => {
        check_near(c, o, within=1.0e-10)
        check_near(a, p, within=1.0e-10)
        check_near(b, q, within=1.0e-10)
      }
      _ => fail("another kind of curve")
    }
  }
}

///|
test "two equal holes that turn can't be told" {
  let sk = Sketch::new()
  let at = (p : Vec2) => {
    let l : Array[LinkGeom] = [
      Circle(origin, 10.0),
      Circle(-p, 1.0),
      Circle(p, 1.0),
    ]
    l
  }
  let link = link_to(sk, at(vec2(2.0, 0.0)))
  check_refused(sk, link, at(vec2(0.0, 2.0)))
}

///|
test "a face seen from its edge is one line" {
  let sk = Sketch::new()
  let (a, b) = (vec2(40.0, 0.0), vec2(40.0, 30.0))
  let wall : Array[LinkGeom] = [Line(a, b), Line(b, b), Line(b, a), Line(a, a)]
  let link = link_to(sk, wall)
  assert_eq(sk.link_curves(link).length(), 1)
  check_moved(sk, link, wall)
  let notched : Array[LinkGeom] = []
  for y in [(0.0, 12.0), (8.0, 20.0), (18.0, 30.0), (5.0, 25.0)] {
    notched.push(Line(vec2(40.0, y.0), vec2(40.0, y.1)))
    notched.push(Line(vec2(40.0, y.1), vec2(40.0, y.0)))
  }
  check_moved(sk, link, notched)
  assert_eq(sk.link_curves(link).length(), 1)
  let ends = spots_of(sk, link)
  assert_true(ends.contains(a) && ends.contains(b))
  assert_true(sk.update_link(link, box_of(10.0)).rebuilt)
  assert_eq(sk.link_curves(link).length(), 4)
  assert_true(!is_lost(sk, link))
}

///|
test "a section across a hole keeps both pieces" {
  let section : Array[LinkGeom] = [
    Line(vec2(-22.0, 40.0), vec2(-10.0, 40.0)),
    Line(vec2(10.0, 40.0), vec2(22.0, 40.0)),
  ]
  let sk = Sketch::new()
  let link = link_to(sk, section, kind="intersect")
  assert_true(sk.link_geometry(link) == section)
  check_moved(sk, link, section)
  assert_true(sk.link_geometry(link) == section)
  let link = link_to(sk, section)
  guard sk.link_geometry(link) is [Line(a, b)] else { fail("one line") }
  assert_true([a, b].contains(vec2(-22.0, 40.0)))
  assert_true([a, b].contains(vec2(22.0, 40.0)))
}

///|
test "the curves of a link have ids by their kind" {
  let sk = Sketch::new()
  let link = link_to(
    sk,
    [
      Line(origin, vec2(10.0, 0.0)),
      Conic(a=vec2(10.0, 0.0), apex=vec2(15.0, 4.0), b=vec2(20.0, 0.0), rho=0.5),
    ],
    source={ "type": "origin" },
  )
  assert_eq(ids_of(sk, link), ["l1", "n1"])
}

///|
test "a face from its edge that was saved as two lines keeps the first one" {
  let (a, b) = (vec2(5.0, 5.0), vec2(15.0, 5.0))
  let sk = Sketch::new()
  let link = sk.add_link({ "kind": "project", "source": of_face })
  let pa = sk.add_point(a)
  let pb = sk.add_point(b)
  for l in [(pa, pb, "l1"), (pb, pa, "l2")] {
    let c = sk.add_line_pts(l.0, l.1, id=l.2)
    sk.curves[c].link = Some(link)
  }
  for p in [pa, pb] {
    sk.points[p].link = Some(link)
  }
  let out = sk.add_line(vec2(5.0, 3.0), vec2(15.0, 3.0))
  sk.offsets.push({
    sources: [("l1", true)],
    outputs: [sk.curves[out].id],
    distance: -2.0,
    closed: false,
    free_ends: false,
    topology: None,
  })
  sk.refresh_offsets()
  sk.update_link(link, [Line(a, vec2(17.0, 5.0))]) |> ignore
  assert_eq(ids_of(sk, link), ["l1"])
  sk.refresh_offsets()
  assert_eq(spots_of(sk, link)[1], vec2(17.0, 5.0))
}

///|
test "a circle drawn on a hole's centre outlives the hole" {
  let sk = Sketch::new()
  let face = (holes : Array[Vec2]) => {
    [..box_of(15.0), ..holes.map(c => LinkGeom::Circle(c, 2.1))]
  }
  let link = link_to(sk, face([origin]))
  let centre = spot_at(sk, link, origin)
  sk.add_curve(Circle(c=centre, r=5.25), id="c_mine") |> ignore
  // The point that the circle is about now.
  let centre_of_mine = () => {
    let c = sk.curves[sk.curve_index("c_mine").unwrap()]
    assert_true(c.link is None)
    guard c.kind is Circle(c~, r=5.25) else { fail("the circle") }
    check_near(sk.points[c].pos, origin)
    c
  }
  let (left, right) = (vec2(-10.0, 0.0), vec2(10.0, 0.0))
  assert_true(sk.update_link(link, face([origin, left, right])).rebuilt)
  assert_eq(sk.points[centre_of_mine()].link, Some(link))
  assert_eq(sk.link_curves(link).length(), 7)
  assert_true(sk.update_link(link, face([left, right])).rebuilt)
  let c = sk.points[centre_of_mine()]
  assert_true(c.link is None && !c.fixed)
}

///|
test "a face with a thin arm follows its body made smaller" {
  let holder = (d : Double) => {
    let r = d / 2.0
    let s = (10.0 - d) / 2.0
    let p = (x : Double, y : Double) => vec2(x, y)
    let hole = r - 2.0
    let l : Array[LinkGeom] = [
      Line(p(-r, 0.0), p(-r, -67.0 + s)),
      Line(p(-r, -67.0 + s), p(-3.0 + s, -67.0 + s)),
      Arc(c=origin, a=p(r, 0.0), b=p(-r, 0.0)),
      Line(p(-3.0 + s, -67.0 + s), p(-3.0 + s, -9.0 + s)),
      Line(p(-3.0 + s, -9.0 + s), p(55.0 + s, -9.0 + s)),
      Line(p(r, -7.0 + s), p(r, 0.0)),
      Line(p(55.0 + s, -7.0 + s), p(r, -7.0 + s)),
      Line(p(55.0 + s, -9.0 + s), p(55.0 + s, -7.0 + s)),
      Arc(c=origin, a=p(-hole, 0.0), b=p(hole, 0.0)),
      Arc(c=origin, a=p(hole, 0.0), b=p(-hole, 0.0)),
    ]
    l
  }
  let sk = Sketch::new()
  let link = link_to(sk, holder(10.0))
  let upper = spot_at(sk, link, vec2(55.0, -7.0))
  let lower = spot_at(sk, link, vec2(55.0, -9.0))
  let free = sk.add_point(vec2(55.0, -7.0))
  sk.add_constraint(Coincident(p=free, q=upper)) |> ignore
  check_moved(sk, link, holder(8.0))
  check_near(sk.points[upper].pos, vec2(56.0, -6.0))
  check_near(sk.points[lower].pos, vec2(56.0, -8.0))
  assert_true(sk.solve().ok())
  check_near(sk.points[free].pos, vec2(56.0, -6.0), within=1.0e-7)
}

///|
test "a section of a face is an open chain that follows" {
  let section = (size : Double) => {
    let l : Array[LinkGeom] = [
      Line(origin, vec2(size, 0.0)),
      Line(vec2(size, 0.0), vec2(size, size * 0.6)),
    ]
    l
  }
  let sk = Sketch::new()
  let link = link_to(sk, section(10.0), kind="intersect")
  check_moved(sk, link, section(10.0))
  let corner = spot_at(sk, link, vec2(10.0, 0.0))
  check_moved(sk, link, section(12.0))
  check_near(sk.points[corner].pos, vec2(12.0, 0.0))
}

///|
test "a link made again keeps its construction lines" {
  let sk = Sketch::new()
  let corners = [
    vec2(-20.0, -10.0),
    vec2(20.0, -10.0),
    vec2(20.0, 10.0),
    vec2(-20.0, 10.0),
  ]
  let link = link_to(
    sk,
    [..closed(corners), ..halves(origin, vec2(5.0, 0.0))],
    source=of_edge,
  )
  let outline = []
  for c in sk.link_curves(link) {
    if sk.curves[c].kind is Line(..) {
      sk.curves[c].construction = true
      outline.push(sk.curves[c].id)
    }
  }
  assert_eq(outline.length(), 4)
  let notched = [corners[0], vec2(0.0, -10.0), ..corners[1:]]
  let now = [..closed(notched), LinkGeom::Circle(origin, 5.0)]
  assert_true(sk.update_link(link, now).rebuilt)
  for id in outline {
    assert_true(sk.curves[sk.curve_index(id).unwrap()].construction)
  }
  let rim = sk.link_curves(link).filter(c => sk.curves[c].kind is Arc(..))
  assert_eq(rim.length(), 2)
  assert_true(rim.all(c => !sk.curves[c].construction))
}

///|
test "a circle saved as two halves keeps them, and what is on them" {
  let sk = Sketch::new()
  let west = vec2(-5.0, 0.0)
  let link = link_to(sk, halves(origin, vec2(5.0, 0.0)), source=of_edge)
  let ids = ids_of(sk, link)
  guard sk.link_curves(link) is [first, second] &&
    sk.curves[first].kind is Arc(b=split, ..) else {
    fail("two halves")
  }
  sk.add_constraint(Diameter(c=second, value=10.0)) |> ignore
  let start = sk.add_point(vec2(-20.0, 0.0))
  let line = sk.curves[sk.add_line_pts(start, split)].id
  sk.update_link(link, [Circle(origin, 5.0)]) |> ignore
  assert_eq(ids_of(sk, link), ids)
  let second = sk.curve_index(ids[1]).unwrap()
  assert_true(
    sk.constraints.any(k => k.kind is Diameter(c~, ..) && c == second),
  )
  guard sk.curves[sk.curve_index(line).unwrap()].kind is Line(b=end, ..) &&
    sk.curves[sk.curve_index(ids[0]).unwrap()].kind is Arc(b=split, ..) else {
    fail("a line and an arc")
  }
  assert_eq(end, split)
  assert_true(sk.solve().ok())
  check_near(sk.points[end].pos, west)
}

///|
test "halves that an offset follows stay halves" {
  let sk = Sketch::new()
  let link = link_to(sk, halves(origin, vec2(5.0, 0.0)), source=of_edge)
  let ids = ids_of(sk, link)
  let (east, west) = (vec2(4.0, 0.0), vec2(-4.0, 0.0))
  let upper = sk.add_arc(origin, east, west)
  guard sk.curves[upper].kind is Arc(c~, a~, b~) else { fail("an arc") }
  let lower = sk.add_arc(origin, west, east, c~, a=b, b=a)
  let outputs = [sk.curves[upper].id, sk.curves[lower].id]
  sk.offsets.push({
    sources: [(ids[0], true), (ids[1], true)],
    outputs,
    distance: 1.0,
    closed: true,
    free_ends: false,
    topology: None,
  })
  sk.refresh_offsets()
  sk.update_link(link, [Circle(origin, 6.0)]) |> ignore
  assert_eq(ids_of(sk, link), ids)
  sk.refresh_offsets()
  for id in outputs {
    guard sk.curve_link_geom(sk.curve_index(id).unwrap())
      is Some(Arc(c~, a~, ..)) else {
      fail("an arc")
    }
    assert_true((apart(c, a) - 5.0).abs() < 1.0e-9)
  }
}

///|
test "rims about one centre saved as halves keep their ids" {
  let sk = Sketch::new()
  let link = link_to(
    sk,
    [..halves(origin, vec2(10.0, 0.0)), ..halves(origin, vec2(4.0, 0.0))],
  )
  let ids = ids_of(sk, link)
  assert_eq(ids.length(), 4)
  sk.update_link(link, [Circle(origin, 4.0), Circle(origin, 10.0)]) |> ignore
  assert_eq(ids_of(sk, link), ids)
  let geom = sk.link_geometry(link)
  for i, r in [10.0, 10.0, 4.0, 4.0] {
    guard geom[i] is Arc(c~, a~, ..) else { fail("an arc") }
    assert_true((apart(c, a) - r).abs() < 1.0e-9)
  }
}

///|
test "a circle read a hair away takes the new reading" {
  let sk = Sketch::new()
  let link = link_to(
    sk,
    [Circle(vec2(25.962298020754407, 4.500001583499248), 1.6999986845754604)],
    source=of_edge,
  )
  let exact : Array[LinkGeom] = [Circle(vec2(25.96229670532913, 4.5), 1.7)]
  check_moved(sk, link, exact)
  assert_true(sk.link_geometry(link) == exact)
}

///|
test "a face made again keeps the ids of lines that did not move" {
  let p = [
    vec2(-96.0, 180.0),
    vec2(-96.0, -6.0),
    vec2(96.0, -6.0),
    vec2(96.0, 180.0),
  ]
  let (big, small) = (vec2(0.0, 90.0), vec2(-48.44, 41.56))
  let saved = [
    LinkGeom::Line(p[0], p[1]),
    Line(p[1], p[2]),
    Line(p[3], p[0]),
    Line(p[2], p[3]),
    ..halves(big, vec2(-57.0, 0.0)),
    ..halves(small, vec2(-1.6, 1.2)),
  ]
  let fresh = [
    LinkGeom::Line(p[1], p[0]),
    Line(p[1], p[2]),
    Line(p[0], p[3]),
    Line(p[2], p[3]),
    ..halves(big, vec2(57.0, 0.0)),
    ..halves(small, vec2(2.0, 0.0)),
  ]
  let sk = Sketch::new()
  let link = link_to(sk, saved)
  // Each curve's id with where it lies: a line's ends, an arc's centre.
  let placed = () => {
    let out = []
    for c in sk.link_curves(link) {
      let ends = match sk.curve_link_geom(c) {
        Some(Line(a, b)) => [(a.x, a.y), (b.x, b.y)]
        Some(Arc(c~, ..)) => [(c.x, c.y)]
        _ => []
      }
      ends.sort()
      out.push((sk.curves[c].id, ends))
    }
    out.sort()
    out
  }
  let before = placed()
  assert_true(sk.update_link(link, fresh).rebuilt)
  assert_true(!is_lost(sk, link))
  assert_eq(placed(), before)
  let picked = before.filter(l => l.1.length() == 2).map(l => l.0)
  assert_eq(picked.length(), 4)
  let profiles = @regions.find_profiles(sk)
  let outline = @regions.profile_by_curves(profiles, picked)
  if outline < 0 {
    fail("the picked profile")
  }
  assert_eq(profiles[outline].hole_curves.length(), 2)
}

///|
test "a held end of a round becomes the corner" {
  let (x, y) = (vec2(100.0, 0.0), vec2(0.0, 100.0))
  let corner = vec2(100.0, 100.0)
  let (a, b) = (vec2(100.0, 95.0), vec2(95.0, 100.0))
  let round : Array[LinkGeom] = [
    Line(origin, x),
    Line(x, a),
    Arc(c=vec2(95.0, 95.0), a~, b~),
    Line(b, y),
    Line(y, origin),
  ]
  let sk = Sketch::new()
  let link = link_to(sk, round)
  let end = spot_at(sk, link, a)
  let free = sk.add_point(vec2(150.0, 95.0))
  sk.add_curve(Line(a=end, b=free), id="l_mine") |> ignore
  assert_true(sk.update_link(link, closed([origin, x, corner, y])).rebuilt)
  guard sk.curves[sk.curve_index("l_mine").unwrap()].kind is Line(a~, ..) else {
    fail("the line")
  }
  assert_eq(sk.points[a].pos, corner)
  assert_eq(sk.points[a].link, Some(link))
}

///|
test "a circle that kept its radius keeps its id" {
  let rings = (radii : Array[Double]) => {
    [..box_of(10.0), ..radii.map(r => LinkGeom::Circle(origin, r))]
  }
  let sk = Sketch::new()
  let link = link_to(sk, rings([3.0, 4.0]))
  let four = () => {
    sk
    .link_curves(link)
    .filter(c => sk.curves[c].kind is Circle(r=4.0, ..))
    .map(c => sk.curves[c].id)
  }
  let was = four()
  assert_true(sk.update_link(link, rings([1.0, 4.0, 6.0])).rebuilt)
  assert_eq(was.length(), 1)
  assert_eq(four(), was)
}

///|
fn apart(p : Vec2, q : Vec2) -> Double {
  @det.hypot(p.x - q.x, p.y - q.y)
}
