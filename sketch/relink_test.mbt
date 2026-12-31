// A link given another source, and how far a frozen link has fallen behind. From `repair_link` and
// `link_drift` of `crates/engine/src/cmd/sketch_links.rs` and their tests in `sketch_link_manage_tests.rs`.

///|
/// A sketch that has nothing but a link to `geom`, with what a new link knows of its source.
fn picked(
  geom : Array[LinkGeom],
  known : Map[String, Json],
) -> (Sketch, String) raise {
  let sk = Sketch::new()
  let known = known.copy()
  known["kind"] = "project"
  let id = sk.add_link(known)
  sk.draw_link(id, geom)
  (sk, id)
}

///|
/// The line of the link that runs up at `x`.
fn upright_at(sk : Sketch, link : String, x : Double) -> String? {
  for c in sk.link_curves(link) {
    if sk.curves[c].kind is Line(a~, b~) &&
      (sk.points[a].pos.x - x).abs() < 1.0e-9 &&
      (sk.points[b].pos.x - x).abs() < 1.0e-9 {
      return Some(sk.curves[c].id)
    }
  }
  None
}

///|
fn link_record(sk : Sketch, id : String) -> Json raise {
  guard sk.to_json() is Object({ "links": Array(links), .. }) else {
    fail("links")
  }
  links.filter(link => link is Object({ "id": String(own), .. }) && own == id)[0]
}

///|
/// The outlines have the same curves but can't be told to be the same boundary. Picked on purpose, the new one
/// is taken all the same, and a dimension to the left side stays on the left side.
test "a face is repaired onto one whose hole has other proportions" {
  let sk = Sketch::new()
  let link = link_to(
    sk,
    [..box_at(0.0, 0.0, 40.0, 40.0), Circle(vec2(20.0, 20.0), 5.0)],
  )
  guard! upright_at(sk, link, 0.0) is Some(left)
  guard! sk.curve_index(left) is Some(l)
  let ring = sk.add_circle(vec2(4.0, 34.0), 1.0)
  guard! sk.curves[ring].kind is Circle(c=p, ..)
  sk.add_constraint(PointLineDistance(p~, l~, value=4.0)) |> ignore
  let source : Json = { "type": "face", "body": "Large", "at": [102, 2, 20] }
  let (fresh, other) = picked(
    [..box_at(100.0, 0.0, 140.0, 40.0), Circle(vec2(120.0, 20.0), 15.0)],
    { "source": source, "face_name": "F14:+z" },
  )
  let update = sk.relink(link, fresh, other)
  assert_eq(update.dropped, [])
  assert_eq(upright_at(sk, link, 100.0), Some(left))
  assert_eq(link_record(sk, link), {
    "id": Json::string(link),
    "kind": "project",
    "source": source,
    "face_name": "F14:+z",
  })
}

///|
/// The second frame's hole is exactly as large as the first one's outline and at the same place.
test "a face repaired onto a larger frame keeps its outer sides outside" {
  let frame = (outer : Double, inner : Double) => {
    [
      ..box_at(-outer, -outer, outer, outer),
      ..box_at(-inner, -inner, inner, inner),
    ]
  }
  let sk = Sketch::new()
  let link = link_to(sk, frame(10.0, 2.0))
  guard! upright_at(sk, link, -10.0) is Some(left)
  guard! upright_at(sk, link, -2.0) is Some(hole)
  guard! (sk.curve_index(left), sk.curve_index(hole)) is (Some(l), Some(b))
  let p = sk.add_point(vec2(-6.0, 5.0))
  sk.add_constraint(PointLineDistance(p~, l~, value=4.0)) |> ignore
  // A line held parallel to the hole's left side, which is too far from where it was to be matched.
  let own = sk.add_line(vec2(-30.0, 0.0), vec2(-30.0, 5.0))
  let held = sk.add_constraint(Parallel(a=own, b~))
  let (fresh, other) = picked(frame(20.0, 10.0), { "source": of_face })
  let update = sk.relink(link, fresh, other)
  assert_eq(update.dropped, [held])
  assert_eq(upright_at(sk, link, -20.0), Some(left))
  assert_true(upright_at(sk, link, -10.0) != Some(left))
}

///|
test "a repaired link follows again, whole" {
  let sk = Sketch::new()
  let id = sk.add_link({
    "kind": "project",
    "source": of_face,
    "face_name": "F1:+z",
    "lost": true,
    "frozen": true,
    "auto_face": true,
    "omit_edges": ["F1:+z|F1:-x"],
  })
  sk.draw_link(id, box_of(10.0))
  let ids = ids_of(sk, id)
  let (fresh, other) = picked([Circle(origin, 3.0)], { "source": of_edge })
  let moved = sk.copy()
  assert_true(moved.relink(id, fresh, other).rebuilt)
  assert_eq(moved.link_curves(id).length(), 1)
  assert_eq(link_record(moved, id), {
    "id": Json::string(id),
    "kind": "project",
    "source": of_edge,
  })
  // The same outline elsewhere keeps its curves.
  let (fresh, other) = picked(box_at(50.0, 0.0, 70.0, 20.0), {
    "source": of_face,
  })
  let moved = sk.copy()
  assert_true(!moved.relink(id, fresh, other).rebuilt)
  assert_eq(ids_of(moved, id), ids)
  // What isn't there, and an outline that gave nothing, leave the sketch as it was.
  let was = sk.to_json()
  let (none, nothing) = picked([], { "source": of_face })
  for ask in [("j9", fresh, other), (id, fresh, "j9"), (id, none, nothing)] {
    let refused = try sk.relink(ask.0, ask.1, ask.2) catch {
      _ => true
    } noraise {
      _ => false
    }
    assert_true(refused)
    assert_eq(sk.to_json(), was)
  }
}

///|
test "how far a frozen link has fallen behind" {
  let sk = Sketch::new()
  let link = link_to(sk, box_of(10.0))
  let ids = ids_of(sk, link)
  assert_eq(sk.link_curves_differing(sk, link), [])
  // One side moved: it, and the two that end on it.
  let now = sk.copy()
  now.update_link(link, box_at(-10.0, -10.0, 12.0, 10.0)) |> ignore
  let behind = sk.link_curves_differing(now, link)
  let same = ids.filter(id => !behind.contains(id))
  assert_eq(behind.length(), 3)
  assert_eq(Some(same), upright_at(sk, link, -10.0).map(id => [id]))
  // Another outline has none of its curves any more.
  let now = sk.copy()
  now.relink(link, picked([Circle(origin, 3.0)], { "source": of_face }).0, "j1")
  |> ignore
  assert_eq(sk.link_curves_differing(now, link), ids)
  assert_eq(sk.link_curves_differing(sk, "j9"), [])
}
