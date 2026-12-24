// Moves, copies, scales and patterns, ported from
// `crates/engine/src/cmd/sketch_modify_tests.rs`.

///|
fn all_ids(sk : @sketch.Sketch) -> Array[String] {
  sk.curves.map(c => c.id)
}

///|
fn moved(
  sk : @sketch.Sketch,
  ids : Array[String],
  by~ : @values.Vec2 = v(0.0, 0.0),
  angle~ : Double = 0.0,
  center~ : @values.Vec2 = v(0.0, 0.0),
) -> @sketchedit.Moved raise {
  let (out, report) = @sketchedit.edit(sk, sk => {
    @sketchedit.move_entities(sk, ids, by, angle=angle * PI / 180.0, center~)
  })
  assert_true(report.ok())
  out
}

///|
fn rotated(
  p : @values.Vec2,
  degrees : Double,
  c~ : @values.Vec2 = v(0.0, 0.0),
) -> @values.Vec2 {
  let t = degrees * PI / 180.0
  let d = p - c
  c +
  v(
    d.x * @det.cos(t) - d.y * @det.sin(t),
    d.x * @det.sin(t) + d.y * @det.cos(t),
  )
}

///|
test "move_rotation_turns_axis_constraints" {
  for
    turn in [
      (90.0, Some(true)),
      (-90.0, Some(true)),
      (450.0, Some(true)),
      (180.0, Some(false)),
      (30.0, None),
    ] {
    let (angle, swap) = turn
    for dims in ["none", "length", "level"] {
      let sk = @sketch.Sketch::new()
      let sides = rectangle(sk, v(0.0, 0.0), v(40.0, 10.0))
      match dims {
        "length" => {
          ignore(hold(sk, Length(l=sides[0], value=40.0)))
          ignore(hold(sk, Length(l=sides[1], value=10.0)))
        }
        "level" => {
          let (p, q) = ends(sk, sides[0])
          ignore(hold(sk, DistanceX(p~, q~, value=40.0)))
          let (p, q) = ends(sk, sides[1])
          ignore(hold(sk, DistanceY(p~, q~, value=10.0)))
        }
        _ => ()
      }
      let before = sk.copy()
      moved(sk, all_ids(sk), angle~) |> ignore
      for i, p in before.points {
        assert_true(near(at(sk, i), rotated(p.pos, angle)))
      }
      for i, l in sides {
        let axes = sk.constraints.filter_map(c => {
          match c.kind {
            Horizontal(l=m) if m == l => Some(true)
            Vertical(l=m) if m == l => Some(false)
            _ => None
          }
        })
        assert_eq(
          axes,
          match swap {
            Some(swap) => [(i % 2 == 0) != swap]
            None => []
          },
        )
      }
      let measured = sk.constraints.filter_map(c => {
        match c.kind {
          Length(value~, ..) => Some(("length", value))
          DistanceX(value~, ..) => Some(("x", value))
          DistanceY(value~, ..) => Some(("y", value))
          _ => None
        }
      })
      assert_eq(
        measured,
        match (dims, swap) {
          ("none", _) => []
          ("length", _) => [("length", 40.0), ("length", 10.0)]
          (_, Some(true)) => [("y", 40.0), ("x", 10.0)]
          (_, Some(false)) => [("x", 40.0), ("y", 10.0)]
          (_, None) => []
        },
      )
    }
  }
}

///|
test "a rotated copy is unconstrained and leaves the original as it was" {
  let sk = @sketch.Sketch::new()
  rectangle(sk, v(0.0, 0.0), v(40.0, 10.0)) |> ignore
  let before = sk.copy()
  let (made, report) = @sketchedit.edit(sk, sk => {
    @sketchedit.copy_entities(sk, all_ids(sk), v(0.0, 0.0), angle=PI / 2.0)
  })
  assert_true(report.ok())
  assert_eq(made.length(), 4)
  for i, id in made {
    let (a, b) = places(sk, index(sk, id))
    let (p, q) = places(before, i)
    assert_true(near(a, rotated(p, 90.0)) && near(b, rotated(q, 90.0)))
  }
  assert_eq(sk.constraints, before.constraints)
  assert_true(before.points.mapi((i, p) => near(p.pos, at(sk, i))).all(x => x))
}

///|
test "move_rotation_turns_line_angle_dimension" {
  let sk = @sketch.Sketch::new()
  let l = line(sk, v(0.0, 0.0), rotated(v(20.0, 0.0), 30.0))
  let id = hold(sk, LineAngle(l~, value=PI / 6.0))
  let out = moved(sk, ["l1"], angle=90.0)
  guard! out.angles is [(name, value)]
  assert_eq(name, id)
  assert_true(close(value, 120.0 * PI / 180.0))
  let (a, b) = places(sk, l)
  assert_true(near(b - a, rotated(v(20.0, 0.0), 120.0)))
}

///|
test "moving_shapes_held_to_the_origin_moves_them_whole" {
  let sk = @sketch.Sketch::new()
  rectangle(sk, v(0.0, 0.0), v(20.0, -30.0)) |> ignore
  let tie = hold(sk, Coincident(p=0, q=1))
  sk.add_circle(v(-5.0, 20.0), 12.0) |> ignore
  let before = sk.copy()
  let out = moved(sk, all_ids(sk), by=v(15.5, 0.0))
  assert_eq(out.released, [tie])
  for i in 1..<sk.points.length() {
    assert_true(near(at(sk, i), at(before, i) + v(15.5, 0.0)))
  }
  assert_eq(sk.constraints.length(), before.constraints.length() - 1)
}

///|
test "a_far_away_point_does_not_keep_a_constraint_the_move_broke" {
  let sk = @sketch.Sketch::new()
  let stays = line(sk, v(5.0, 5.0), v(15.0, 5.0))
  let goes = line(sk, v(30.0, 5.0), v(30.0, 20.0))
  let level = hold(
    sk,
    HorizontalPoints(p=ends(sk, goes).0, q=ends(sk, stays).1),
  )
  sk.add_point(v(1.0e8, 0.0)) |> ignore
  assert_eq(moved(sk, ["l2"], by=v(0.0, 1.0)).released, [level])
}

///|
test "a_rectangle_turned_off_the_axes_stays_a_rectangle" {
  let sk = @sketch.Sketch::new()
  let sides = rectangle(sk, v(1.0, 1.0), v(21.0, 15.0))
  assert_eq(dof(sk), 4)
  let out = moved(sk, all_ids(sk), angle=30.0, center=v(1.0, 1.0))
  assert_eq(out.added.length(), 3)
  assert_eq(how_many(sk, k => k is Parallel(..)), 2)
  assert_eq(how_many(sk, k => k is Perpendicular(..)), 1)
  assert_eq(how_many(sk, k => k is (Horizontal(..) | Vertical(..))), 0)
  assert_eq(dof(sk), 5)
  let corner = ends(sk, sides[0]).0
  pull(sk, corner, at(sk, corner) + v(-3.0, 2.0))
  let d = sides.map(l => {
    let (a, b) = places(sk, l)
    b - a
  })
  for i in 0..<4 {
    assert_true(d[i].dot(d[(i + 1) % 4]).abs() < 1.0e-6)
    assert_true(d[i].len() > 1.0e-6)
  }
}

///|
test "a_lone_horizontal_line_turned_loses_its_horizontal_and_gains_nothing" {
  let sk = @sketch.Sketch::new()
  let l = line(sk, v(0.0, 0.0), v(20.0, 0.0))
  hold(sk, Horizontal(l~)) |> ignore
  let out = moved(sk, ["l1"], angle=30.0)
  assert_true(out.added.is_empty() && sk.constraints.is_empty())
}

///|
test "the_move_of_a_projected_or_fixed_point_says_which_one_it_is" {
  let sk = @sketch.Sketch::new()
  assert_eq(
    why(sk, sk => ignore(@sketchedit.move_entities(sk, ["origin"], v(6.0, 0.0)))),
    "point `origin` is fixed and cannot move",
  )
}

///|
test "rotation_turns_a_rounded_square_whole" {
  for angle in [45.0, 30.0] {
    let sk = @sketch.Sketch::new()
    let sides = rectangle(sk, v(0.0, 0.0), v(20.0, 20.0)).map(l => {
      sk.curves[l].id
    })
    let corners : Array[@sketchedit.Corner] = []
    for i in 0..<4 {
      corners.push(Between(sides[i], sides[(i + 1) % 4]))
    }
    let made = @sketchedit.edit(sk, sk => @sketchedit.fillet(sk, corners, 3.0)).0
    let centre = (id : String) => {
      match sk.curves[index(sk, id)].kind {
        Arc(c~, ..) => c
        _ => -1
      }
    }
    let l = sk.add_line_pts(centre(made.curves[0]), centre(made.curves[2]))
    sk.curves[l].construction = true
    let middle = sk.add_point(v(10.0, 10.0))
    hold(sk, Midpoint(p=middle, l~)) |> ignore
    let before = sk.copy()
    moved(sk, all_ids(sk), angle~, center=v(10.0, 10.0)) |> ignore
    for p in before.points {
      if p.id != "origin" && sk.point_index(p.id) is Some(q) {
        assert_true(near(at(sk, q), rotated(p.pos, angle, c=v(10.0, 10.0))))
      }
    }
  }
}

///|
test "scale_scales_the_dimensions_it_takes_with_it" {
  for base in [v(0.0, 0.0), v(20.0, 10.0)] {
    let sk = @sketch.Sketch::new()
    let sides = rectangle(sk, v(0.0, 0.0), v(40.0, 20.0)).map(l => {
      sk.curves[l].id
    })
    let corners : Array[@sketchedit.Corner] = []
    for i in 0..<4 {
      corners.push(Between(sides[i], sides[(i + 1) % 4]))
    }
    ignore(@sketchedit.edit(sk, sk => @sketchedit.fillet(sk, corners, 5.0)))
    let (out, report) = @sketchedit.edit(sk, sk => {
      @sketchedit.scale_entities(sk, all_ids(sk), 2.0, base~)
    })
    assert_true(report.ok())
    assert_true(!out.dimensions.is_empty())
    let area = 80.0 * 40.0 - (4.0 - PI) * 100.0
    assert_true((areas(sk)[0] - area).abs() < 1.0e-6)
    let (a, b) = places(sk, index(sk, sides[0]))
    let to = (p : @values.Vec2) => base + (p - base).scale(2.0)
    assert_true(near(a, to(v(5.0, 0.0))) && near(b, to(v(35.0, 0.0))))
  }
}

///|
test "offset_chain_mirror_patterns_move_scale: the patterns, the move and the scale" {
  let sk = @sketch.Sketch::new()
  sk.add_circle(v(140.0, 0.0), 10.0) |> ignore
  let middle = sk.add_point(v(120.0, 0.0))
  let (_, report) = @sketchedit.edit(sk, sk => {
    @sketchedit.circular_pattern(sk, ["c1"], middle, 4)
  })
  assert_true(report.ok())
  assert_eq(sk.curves.length(), 4)
  let centre = (i : Int32) => sk.center(i).unwrap_or(v(0.0, 0.0))
  assert_true(near(centre(1), v(120.0, 20.0)))
  let small = sk.add_circle(v(0.0, 100.0), 1.0)
  let id = sk.curves[small].id
  let (out, report) = @sketchedit.edit(sk, sk => {
    @sketchedit.rectangular_pattern(sk, [id], 3, 5.0, count2=2, spacing2=4.0)
  })
  assert_true(report.ok())
  assert_eq(out.1.length(), 2)
  assert_eq(sk.curves.length(), 10)
  assert_eq(sk.curves.filter(c => c.kind is Circle(r=1.0, ..)).length(), 6)
  moved(sk, [id], by=v(0.0, 10.0)) |> ignore
  ignore(
    @sketchedit.edit(sk, sk => {
      @sketchedit.scale_entities(sk, [id], 3.0, base=v(0.0, 110.0))
    }),
  )
  assert_true(near(centre(small), v(0.0, 110.0)))
  assert_true(close(sk.radius(small).unwrap_or(0.0), 3.0))
  let made = @sketchedit.edit(sk, sk => {
      @sketchedit.copy_entities(sk, [id], v(0.0, 0.0), angle=PI / 2.0)
    }).0
  assert_true(near(centre(index(sk, made[0])), v(-110.0, 0.0)))
}
