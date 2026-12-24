// Sketches that have links to the model, as they are saved. Making a link and
// following it are not ported, so the linked geometry here is read, and moved by
// hand. Ported from `crates/sketch/src/link_side_tests.rs` and the link parts of
// `crates/sketch/src/tests.rs`.

///|
/// Give `points` and `curves` to a link "j1" of this kind, as the original draws them.
fn linked(
  sk : @sketch.Sketch,
  kind : String,
  points : Array[Int32],
  curves : Array[Int32],
) -> @sketch.Sketch raise {
  let json = saved(sk)
  for p in points {
    set_field(items(json, "points")[p], "link", "j1")
    set_field(items(json, "points")[p], "fixed", true)
  }
  for c in curves {
    set_field(items(json, "curves")[c], "link", "j1")
  }
  set_field(json, "links", [
    { "id": "j1", "kind": Json::string(kind), "source": { "type": "origin" } },
  ])
  let out = @sketch.Sketch::from_json(json)
  assert_eq(saved(out), json)
  out
}

///|
/// A linked line from (0, 50) to (80, 50): points 1 and 2.
fn rail() -> (@sketch.Sketch, Int32) raise {
  let sk = @sketch.Sketch::new()
  let l = sk.add_line(v(0.0, 50.0), v(80.0, 50.0))
  (linked(sk, "project", [1, 2], [l]), l)
}

///|
fn solves(sk : @sketch.Sketch) -> Unit raise {
  assert_true(sk.solve().ok())
}

///|
/// The stored sketch with its link where `place` puts it, solved.
fn moved(
  stored : @sketch.Sketch,
  kept : Bool,
  place : (@sketch.Sketch) -> Unit,
) -> @sketch.Sketch raise {
  let sk = stored.copy()
  place(sk)
  let reference = if kept { Some(stored.points.map(p => p.pos)) } else { None }
  let report = sk.solve_after_value_edit(stored.driving_values(), reference?)
  assert_true(report.keeps_orientation())
  sk
}

///|
fn assert_near(at : @values.Vec2, x : Double, y : Double) -> Unit raise {
  assert_true(dist(at, v(x, y)) < 1.0e-9, msg="(\{at.x}, \{at.y})")
}

///|
fn raise_rail(height : Double) -> (@sketch.Sketch) -> Unit {
  sk => {
    sk.points[1].pos = v(0.0, height)
    sk.points[2].pos = v(80.0, height)
  }
}

///|
test "a point dimensioned from a linked line keeps its side when the line moves past" {
  let (sk, l) = rail()
  let p = sk.add_point(v(40.0, 45.0))
  sk.add_constraint(DistanceX(p=0, q=p, value=40.0)) |> ignore
  sk.add_constraint(PointLineDistance(p~, l~, value=5.0)) |> ignore
  solves(sk)
  for height in [20.0, 6.0, 44.0, 400.0, 48.0] {
    let at = moved(sk, true, raise_rail(height)).points[p].pos
    assert_near(at, 40.0, height - 5.0)
  }
  assert_near(moved(sk, false, raise_rail(20.0)).points[p].pos, 40.0, 25.0)
}

///|
test "a dimension along an axis keeps its side of a linked point that moves past" {
  for upright in [true, false] {
    let turned = (x : Double, y : Double) => {
      if upright {
        v(x, y)
      } else {
        v(y, x)
      }
    }
    let sk = @sketch.Sketch::new()
    let q = sk.add_point(turned(80.0, 50.0))
    let sk = linked(sk, "project", [q], [])
    let p = sk.add_point(turned(40.0, 45.0))
    if upright {
      sk.add_constraint(DistanceX(p=0, q=p, value=40.0)) |> ignore
      sk.add_constraint(DistanceY(p=q, q=p, value=5.0)) |> ignore
    } else {
      sk.add_constraint(DistanceY(p=0, q=p, value=40.0)) |> ignore
      sk.add_constraint(DistanceX(p=q, q=p, value=5.0)) |> ignore
    }
    solves(sk)
    let to = (h : Double) => {
      (sk : @sketch.Sketch) => sk.points[q].pos = turned(80.0, h)
    }
    for height in [20.0, 6.0, 400.0] {
      let want = turned(40.0, height - 5.0)
      assert_near(moved(sk, true, to(height)).points[p].pos, want.x, want.y)
    }
    let want = turned(40.0, 25.0)
    assert_near(moved(sk, false, to(20.0)).points[p].pos, want.x, want.y)
  }
}

///|
/// A corner 50 from both ends of a linked line: below the line, or its mirror image above.
test "a corner dimensioned from two linked points keeps its turn when they move past" {
  let (sk, _) = rail()
  let p = sk.add_point(v(40.0, 20.0))
  for end in [1, 2] {
    sk.add_constraint(Distance(p=end, q=p, value=50.0)) |> ignore
  }
  solves(sk)
  assert_near(sk.points[p].pos, 40.0, 20.0)
  for height in [10.0, -200.0, 300.0] {
    let at = moved(sk, true, raise_rail(height)).points[p].pos
    assert_near(at, 40.0, height - 30.0)
  }
  assert_near(moved(sk, false, raise_rail(10.0)).points[p].pos, 40.0, 40.0)
}

///|
/// The circle also grows here, as a linked circle may.
test "a line tangent to a linked circle keeps its side when the circle moves far" {
  let sk = @sketch.Sketch::new()
  let c = sk.add_circle(v(0.0, 0.0), 3.0)
  let centre = 1
  let stored = linked(sk, "project", [centre], [c])
  let l = stored.add_line(v(-20.0, 3.0), v(20.0, 3.0))
  let (a, _) = ends(stored, l)
  stored.add_constraint(Horizontal(l~)) |> ignore
  stored.add_constraint(Tangent(a=l, b=c)) |> ignore
  stored.add_constraint(DistanceX(p=a, q=centre, value=20.0)) |> ignore
  stored.add_constraint(Length(l~, value=40.0)) |> ignore
  solves(stored)
  let height = (sk : @sketch.Sketch) => sk.points[a].pos.y
  assert_true((height(stored) - 3.0).abs() < 1.0e-9)
  let mirrored = stored.copy()
  mirrored.points[centre].pos = v(0.0, 100.0)
  for p in mirrored.points {
    if p.link is None && p.id != "origin" {
      p.pos = v(p.pos.x, p.pos.y + 94.0)
    }
  }
  solves(mirrored)
  assert_true((height(mirrored) - 97.0).abs() < 1.0e-9)
  assert_false(mirrored.flips_from_stored(stored).is_empty())
  for r in [3.0, 5.0] {
    for y in [100.0, -100.0, 2000.0] {
      let sk = stored.copy()
      sk.points[centre].pos = v(0.0, y)
      sk.curves[c] = { ..sk.curves[c], kind: Circle(c=centre, r~), }
      guard! sk.solve_after_link_move(stored, stored.driving_values())
        is Some(report)
      assert_true(report.keeps_orientation(), msg="\{r} \{y}")
      assert_true(
        (height(sk) - (y + r)).abs() < 1.0e-9,
        msg="\{r} \{y}: \{height(sk)}",
      )
      assert_true(sk.flips_from_stored(stored).is_empty())
    }
  }
  let still = stored.copy()
  assert_true(
    still.solve_after_link_move(stored, stored.driving_values()) is None,
  )
}

///|
/// The part of `links_update_in_place_rebuild_and_break` on what solving and deleting do.
test "a linked circle keeps its radius, and a link goes with its last curve" {
  let sk = @sketch.Sketch::new()
  let c = sk.add_circle(v(1.0, 1.0), 4.0)
  let free = sk.copy()
  assert_false(free.solve().curve_determined[c])
  let sk = linked(sk, "project", [1], [c])
  assert_true(sk.solve().curve_determined[c])
  assert_true(sk.link("j1") is Some({ kind: Project, .. }))
  assert_true(sk.is_linked_curve(c) && !sk.is_text_curve(c))
  sk.remove_curves([c])
  assert_true(sk.link("j1") is None && sk.links.is_empty())
}

///|
/// Text is drawn geometry that a link made.
test "the outline of a text is linked and drawn" {
  let sk = @sketch.Sketch::new()
  let c = sk.add_circle(v(0.0, 0.0), 4.0)
  let sk = linked(sk, "text", [1], [c])
  assert_true(sk.is_linked_curve(c) && sk.is_text_curve(c))
  assert_true(sk.link("j1") is Some({ kind: Text, .. }))
  assert_eq(@sketch.Sketch::open(sk.save()).sketch, sk)
}

///|
/// What is kept without being worked on is saved as it was read, unless what it belongs
/// to is deleted.
test "3D curves, formulas and links are kept as they were" {
  let sk = @sketch.Sketch::new()
  let pts = [v(0.0, 0.0), v(5.0, 3.0), v(9.0, 1.0)].map(p => sk.add_point(p))
  let s = sk.add_curve(
    Spline(pts~, control=false, degree=3, periodic=false, nurbs=None, handles=[]),
  )
  let json = saved(sk)
  set_field(json, "wires", [
    { "id": "w1", "link": "j1", "pts": [[0.0, 0.0, 1.0], [2.0, 0.0, 1.0]] },
  ])
  set_field(json, "links", [
    {
      "id": "j1",
      "kind": "include",
      "source": { "type": "sketch_curve", "sketch": 1, "curve": "l1" },
    },
  ])
  let read = @sketch.Sketch::from_json(json)
  assert_eq(read.wires.length(), 1)
  assert_eq(saved(read), json)
  read.remove_curves([s])
  // A 3D curve's link is not one that lost its curves.
  assert_eq(read.links.length(), 1)
  assert_eq(items(saved(read), "wires"), items(json, "wires"))
}
