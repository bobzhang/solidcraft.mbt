// Copies of parts of a sketch, ported from
// `crates/engine/tests/unit/cmd/sketch_clipboard_tests.rs`.

///|
/// A dimensioned rectangle with a corner at the origin, and a circle with a diameter.
fn drawing() -> (@sketch.Sketch, Array[String], String) raise {
  let sk = @sketch.Sketch::new()
  let sides = rectangle(sk, v(0.0, 0.0), v(20.0, 10.0))
  ignore(hold(sk, Coincident(p=ends(sk, sides[0]).0, q=0)))
  ignore(hold(sk, Length(l=sides[0], value=20.0)))
  ignore(hold(sk, Length(l=sides[1], value=10.0)))
  let round = sk.add_circle(v(40.0, 5.0), 3.0)
  ignore(hold(sk, Diameter(c=round, value=6.0)))
  (sk, sides.map(i => sk.curves[i].id), sk.curves[round].id)
}

///|
fn pasted(
  sk : @sketch.Sketch,
  from : @sketch.Sketch,
  ids : Array[String],
  by : @values.Vec2,
  kin? : @sketchedit.Kin,
) -> @sketchedit.Pasted raise {
  let (out, report) = @sketchedit.edit(sk, sk => {
    @sketchedit.paste(sk, from, ids, by, kin?)
  })
  assert_true(report.ok())
  out
}

///|
fn place(sk : @sketch.Sketch, id : String) -> Array[@values.Vec2] {
  guard sk.curve_index(id) is Some(c) else { [] }
  sk.curves[c].kind.point_ids().map(p => sk.points[p].pos)
}

///|
test "copy_paste_keeps_internal_constraints_and_dimensions_and_drops_outside_ones" {
  let (sk, sides, round) = drawing()
  let ids = [..sides, round]
  let taken = @sketchedit.copied(sk, ids)
  assert_eq(taken.curves, 5)
  assert_true(near(taken.center, v(21.5, 5.0)))
  assert_true(close(taken.extent, 43.0))
  let before = sk.copy()
  let out = pasted(sk, sk.copy(), ids, v(100.0, 50.0) - taken.center)
  for id in ids {
    assert_eq(place(sk, id), place(before, id))
  }
  assert_eq(out.curves.length(), 5)
  assert_true(near(place(sk, out.curves[0])[0], v(78.5, 45.0)))
  let new = sk.constraints.filter(c => {
    !before.constraints.any(b => b.id == c.id)
  })
  assert_eq(new.length(), before.constraints.length() - 1)
  assert_false(new.any(c => c.kind.indices().0.contains(0)))
  assert_eq(new.filter(c => c.kind.value() is Some(_)).length(), 3)
  assert_eq(out.constraints.map(c => c.1), new.map(c => c.id))
}

///|
test "paste_without_a_position_steps_away_from_the_original_each_time" {
  for
    pair in [
      (0.0, 1.0),
      (10.0, 1.0),
      (20.0, 2.0),
      (21.0, 5.0),
      (60.0, 10.0),
      (100.0, 10.0),
      (101.0, 20.0),
      (4500.0, 500.0),
    ] {
    assert_eq(@sketchedit.paste_step(pair.0), pair.1)
  }
}

///|
test "a_paste_into_another_sketch_keeps_the_places" {
  let (from, sides, round) = drawing()
  let sk = @sketch.Sketch::new()
  let out = pasted(sk, from, [..sides, round], v(0.0, 0.0))
  assert_eq(place(sk, out.curves[0]), [v(0.0, 0.0), v(20.0, 0.0)])
  assert_eq(sk.constraints.filter(c => c.kind.value() is Some(_)).length(), 3)
  assert_false(sk.constraints.any(c => c.kind.indices().0.contains(0)))
}

///|
test "copy_refuses_politely" {
  let (sk, _, _) = drawing()
  for ids in [[], ["nope"]] {
    let refused = try {
      @sketchedit.copied(sk, ids) |> ignore
      false
    } catch {
      _ => true
    }
    assert_true(refused)
  }
}

///|
test "external_equal_holds_in_the_same_sketch_only" {
  let sk = @sketch.Sketch::new()
  let a = sk.add_circle(v(0.0, 0.0), 3.0)
  let b = sk.add_circle(v(20.0, 0.0), 3.0)
  ignore(hold(sk, Equal(a~, b~)))
  let from = sk.copy()
  let id = sk.curves[a].id
  pasted(sk, from, [id], v(0.0, 20.0), kin=SameSketch) |> ignore
  assert_eq(sk.constraints.length(), 2)
  assert_true(sk.constraints[1].kind is Equal(a=2, b=1))
  let other = @sketch.Sketch::new()
  pasted(other, from, [id], v(0.0, 0.0)) |> ignore
  assert_eq(other.constraints.length(), 0)
}

///|
test "copied_spline_keeps_its_guides" {
  let sk = @sketch.Sketch::new()
  let points = [v(0.0, 0.0), v(5.0, 6.0), v(12.0, 4.0), v(20.0, 0.0)].map(p => {
    sk.add_point(p)
  })
  let s = sk.add_curve(
    Spline(pts=points, control=false, degree=3, periodic=false, nurbs=None, handles=[]),
  )
  sk.add_spline_handles(s)
  let id = sk.curves[s].id
  let guides = sk.curves.filter(c => c.spline_handle_of == Some(id)).length()
  assert_true(guides > 0)
  let out = pasted(sk, sk.copy(), [id], v(0.0, 30.0))
  assert_eq(out.curves.length(), guides + 1)
  let copy = out.curves[0]
  assert_eq(
    sk.curves.filter(c => c.spline_handle_of == Some(copy)).length(),
    guides,
  )
  // A guide alone is a construction line like any other.
  guard! sk.curves.iter().find_first(c => c.spline_handle_of == Some(id))
    is Some(guide)
  let out = pasted(sk, sk.copy(), [guide.id], v(0.0, 60.0))
  guard! sk.curve_index(out.curves[0]) is Some(c)
  assert_true(sk.curves[c].spline_handle_of is None)
  assert_true(sk.curves[c].construction)
}

///|
test "a_pasted_offset_stays_its_distance_from_its_pasted_source" {
  let sk = @sketch.Sketch::new()
  let l = line(sk, v(0.0, 0.0), v(20.0, 0.0))
  let id = sk.curves[l].id
  let made = @sketchedit.edit(sk, sk => {
    @sketchedit.offset(sk, [id], 3.0, side=v(10.0, 5.0))
  })
  assert_true(made.1.ok())
  let ids = all_ids(sk)
  assert_eq(ids.length(), 2)
  let offsets = sk.offsets.length() + sk.freeform_offsets.length()
  let from = sk.copy()
  let out = pasted(sk, from, ids, v(0.0, 40.0))
  assert_eq(sk.offsets.length() + sk.freeform_offsets.length(), 2 * offsets)
  assert_eq(place(sk, out.curves[1])[0].y, 43.0)
  guard! sk.constraints.filter(c => c.kind is OffsetDistance(..)).last()
    is Some(size)
  let before = sk.driving_values()
  size.set_value(5.0)
  assert_true(@sketchedit.resolve(sk, before~).ok())
  assert_true(close(place(sk, out.curves[1])[0].y, 45.0))
  assert_true(close(place(sk, ids[1])[0].y, 3.0))
  // Copied without its source it is only a line.
  let alone = @sketch.Sketch::new()
  pasted(alone, from, [ids[1]], v(0.0, 0.0)) |> ignore
  assert_eq(alone.offsets.length(), 0)
  assert_eq(alone.constraints.length(), 0)
}

///|
test "a_text_comes_as_a_text" {
  let sk = @sketch.Sketch::new()
  @sketchedit.project(
    sk,
    {
      "kind": "text",
      "source": {
        "type": "text",
        "text": "I",
        "at": [0, 20],
        "height": 5,
        "angle": 0,
        "exprs": { "x": "w", "height": "h" },
      },
    },
    [Straight(v(0.0, 20.0), v(0.0, 25.0)), Straight(v(0.0, 25.0), v(1.0, 25.0))],
    [],
  )
  |> ignore
  let sources = (sk : @sketch.Sketch) => {
    guard sk.to_json() is Object({ "links": Array(links), .. }) else { [] }
    links.filter_map(l => {
      if l is Object({ "source": s, .. }) {
        Some(s)
      } else {
        None
      }
    })
  }
  let from = sk.copy()
  // One of its curves stands for all.
  let out = pasted(sk, from, [sk.curves[0].id], v(0.0, 100.0))
  assert_eq(out.curves.length(), 2)
  assert_eq(place(sk, out.curves[0])[0], v(0.0, 120.0))
  guard! sources(sk)[1] is Object({ "at": at, "exprs": exprs, .. })
  assert_eq(at, [0, 120])
  assert_eq(exprs, { "height": "h" })
  let other = @sketch.Sketch::new()
  pasted(other, from, [sk.curves[0].id], v(0.0, 0.0), kin=OtherDesign) |> ignore
  guard! sources(other)[0] is Object(source)
  assert_false(source.contains("exprs"))
}

///|
test "a_group_copied_whole_is_a_group" {
  let (sk, sides, round) = drawing()
  sk.make_group(sides, Fixed) |> ignore
  let from = sk.copy()
  pasted(sk, from, sides, v(0.0, 50.0)) |> ignore
  assert_eq(sk.groups.length(), 2)
  assert_eq(sk.groups[1].held.length(), 6)
  let part = @sketch.Sketch::new()
  pasted(part, from, [sides[0], round], v(0.0, 0.0)) |> ignore
  assert_eq(part.groups.length(), 0)
}

///|
test "a_sketch_takes_the_contents_of_another" {
  let (from, _, _) = drawing()
  ignore(hold(from, Fix(p=5)))
  let sk = @sketch.Sketch::new()
  line(sk, v(0.0, 0.0), v(1.0, 1.0)) |> ignore
  let old = all_ids(sk)
  let (out, report) = @sketchedit.edit(sk, sk => {
    @sketchedit.replace_contents(sk, from)
  })
  assert_true(report.ok())
  assert_eq(out.curves.length(), 5)
  assert_eq(sk.curves.length(), 5)
  assert_eq(sk.constraints.length(), from.constraints.length())
  assert_true(sk.constraints.any(c => c.kind.indices().0.contains(0)))
  assert_eq(sk.points.filter(p => p.id == "origin").length(), 1)
  assert_false(out.curves.contains(old[0]))
  // An empty one leaves it empty.
  @sketchedit.replace_contents(sk, @sketch.Sketch::new()) |> ignore
  assert_eq(sk.curves.length(), 0)
  assert_eq(sk.points.length(), 1)
}
