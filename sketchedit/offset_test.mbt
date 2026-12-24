// Offsets of curves and chains, ported from `crates/engine/src/cmd/sketch_modify_tests.rs`.

///|
fn off(
  sk : @sketch.Sketch,
  ids : Array[String],
  d : Double,
  side? : @values.Vec2,
  chain? : Bool,
  symmetric? : Bool,
  second? : Double,
  instances? : Int32,
  construction? : Bool,
) -> Array[@sketchedit.OffsetSide] raise {
  let (out, report) = @sketchedit.edit(sk, strict=true, sk => {
    @sketchedit.offset(
      sk,
      ids,
      d,
      side?,
      chain?,
      symmetric?,
      second?,
      instances?,
      construction?,
    )
  })
  assert_true(report.ok())
  out
}

///|
fn off_refused(
  sk : @sketch.Sketch,
  ids : Array[String],
  d : Double,
  side? : @values.Vec2,
  symmetric? : Bool,
  second? : Double,
  instances? : Int32,
) -> String raise {
  why(sk, sk => {
    ignore(
      @sketchedit.offset(sk, ids, d, side?, symmetric?, second?, instances?),
    )
  })
}

///|
/// The box round curves: of their ends, and of the arcs' reach where they pass an axis.
fn box_of(
  sk : @sketch.Sketch,
  ids : Array[String],
) -> (Double, Double, Double, Double) {
  let (xs, ys) = ([], [])
  for id in ids {
    let i = index(sk, id)
    let (a, b) = places(sk, i)
    let reach = [a, b]
    if shape(sk, i) is Round(c~, r~, ..) {
      for u in [v(r, 0.0), v(0.0, r), v(-r, 0.0), v(0.0, -r)] {
        if shape(sk, i).param_on(c + u, 1.0e-9) is Some(_) {
          reach.push(c + u)
        }
      }
    }
    for p in reach {
      xs.push(p.x)
      ys.push(p.y)
    }
  }
  xs.sort()
  ys.sort()
  let n = xs.length()
  (xs[0], ys[0], xs[n - 1], ys[n - 1])
}

///|
fn box_is(
  sk : @sketch.Sketch,
  ids : Array[String],
  a : @values.Vec2,
  b : @values.Vec2,
) -> Bool {
  let (x0, y0, x1, y1) = box_of(sk, ids)
  close(x0, a.x) && close(y0, a.y) && close(x1, b.x) && close(y1, b.y)
}

///|
/// Every end of these curves is shared by exactly two of them.
fn assert_closed(sk : @sketch.Sketch, ids : Array[String]) -> Unit raise {
  let uses = Map([])
  for id in ids {
    let (a, b) = ends(sk, index(sk, id))
    assert_true(a != b && a >= 0)
    for p in [a, b] {
      uses[p] = uses.get(p).unwrap_or(0) + 1
    }
  }
  for _, n in uses {
    assert_eq(n, 2)
  }
}

///|
fn radii(sk : @sketch.Sketch, ids : Array[String]) -> Array[Double] {
  let out = []
  for id in ids {
    let i = index(sk, id)
    if !(sk.curves[i].kind is Line(..)) && sk.radius(i) is Some(r) {
      out.push(r)
    }
  }
  out.sort()
  out
}

///|
fn made(sides : Array[@sketchedit.OffsetSide]) -> Array[String] {
  let out = []
  for s in sides {
    out.append(s.curves)
  }
  out
}

///|
fn plate() -> @sketch.Sketch raise {
  let sk = @sketch.Sketch::new()
  ignore(rectangle(sk, v(0.0, 0.0), v(40.0, 30.0)))
  sk
}

///|
/// The driving dimensions of an offset.
fn dimensions(sides : Array[@sketchedit.OffsetSide]) -> Array[String] {
  sides.map(s => s.constraints[s.constraints.length() - 1])
}

///|
/// An arch: a 20 × 20 rectangle with an arc across its top line. The ids of the arc and of the
/// top, right, bottom and left lines.
fn arch() -> (@sketch.Sketch, Array[String]) raise {
  let sk = @sketch.Sketch::new()
  let l = rectangle(sk, v(-10.0, -20.0), v(10.0, 0.0))
  // Through (0, 6.2): 100 + c² = (6.2 - c)².
  let c = (6.2 * 6.2 - 100.0) / 12.4
  let (right, left) = ends(sk, l[2])
  let arc = sk.add_arc(v(0.0, c), v(10.0, 0.0), v(-10.0, 0.0), a=right, b=left)
  (sk, [arc, l[2], l[1], l[0], l[3]].map(i => sk.curves[i].id))
}

///|
/// The sources of the one chain an offset of `picks` follows, and whether it is closed.
fn arch_offset(picks : Array[Int32]) -> (Array[String], Bool) raise {
  let (sk, l) = arch()
  let sides = off(sk, picks.map(i => l[i]), 1.0)
  assert_eq(sides.length(), 1)
  guard! sk.offsets is [chain]
  assert_eq(made(sides).length(), chain.sources.length())
  if chain.closed {
    assert_closed(sk, made(sides))
  }
  let sources = chain.sources.map(s => s.0)
  sources.sort()
  (sources, chain.closed)
}

///|
test "offset_chain_through_a_corner_of_three_curves_follows_the_picked_one_and_closes_the_picked_shape" {
  let (_, l) = arch()
  let sorted = (list : Array[Int32]) => {
    let out = list.map(i => l[i])
    out.sort()
    out
  }
  let (arc, top, right, bottom, left) = (0, 1, 2, 3, 4)
  let square = sorted([top, right, bottom, left])
  let outline = sorted([arc, right, bottom, left])
  assert_eq(arch_offset([arc]), (sorted([arc]), false))
  assert_eq(arch_offset([top]), (sorted([top]), false))
  assert_eq(arch_offset([left]), (sorted([left, bottom, right]), false))
  assert_eq(arch_offset([left, top]), (square, true))
  assert_eq(arch_offset([arc, right]), (outline, true))
  assert_eq(arch_offset([arc, right, bottom, left]), (outline, true))
  assert_eq(arch_offset([left, top, arc]), (square, true))
  assert_eq(arch_offset([arc, right, bottom, left, top]), (outline, true))
  assert_eq(arch_offset([arc, right, top]), (outline, true))
  assert_eq(arch_offset([arc, left, top]), (outline, true))
}

///|
test "offset_leaves_out_only_a_curve_on_a_corner_of_a_shape_the_picks_close" {
  let (sk, l) = arch()
  let (arc, top, right, bottom, left) = (l[0], l[1], l[2], l[3], l[4])
  let apart = rectangle(sk, v(30.0, -20.0), v(50.0, 0.0)).map(i => {
    sk.curves[i].id
  })
  let circle = sk.curves[sk.add_circle(v(40.0, 20.0), 5.0)].id
  let (a, b) = (
    sk.resolve_point("\{top}.end").unwrap_or(0),
    sk.resolve_point("\{bottom}.end").unwrap_or(0),
  )
  let d = sk.add_line_pts(a, b, id="diagonal")
  sk.curves[d].construction = true
  let out = (picks, id, chain) => {
    @sketchedit.offset_leaves_out(sk, picks, id, chain~)
  }
  for id in l {
    assert_true(!out([], id, true))
    assert_true(!out([left], id, true))
  }
  assert_true(out([left, top], arc, true))
  assert_true(out([arc, right], top, true))
  for id in [left, top, right, bottom, ..apart, circle, "diagonal"] {
    assert_true(!out([left, top], id, true))
  }
  assert_true(!out([circle], arc, true))
  assert_true(out([apart[0], circle, left, top], arc, true))
  assert_true(out([left, top, apart[0], circle], arc, true))
  assert_true(!out([arc, right], top, false))
  assert_true(out([left, top, right, bottom], arc, false))
  assert_true(!out([left, top, right, bottom], apart[0], false))
  assert_true(!out(["nope"], arc, true))
  assert_true(!out([left, top], "nope", true))
}

///|
test "offset_keeps_a_picked_construction_line_that_ends_on_a_corner_of_a_closed_shape" {
  let sk = @sketch.Sketch::new()
  let l = rectangle(sk, v(-10.0, -10.0), v(10.0, 10.0))
  let d = sk.add_line_pts(ends(sk, l[0]).0, ends(sk, l[2]).0, id="diagonal")
  sk.curves[d].construction = true
  ignore(off(sk, ["l1", "diagonal"], 1.0))
  assert_eq(sk.offsets.map(o => (o.sources.length(), o.closed)), [
    (4, true),
    (1, false),
  ])
}

///|
test "offset_with_construction_makes_construction_curves_that_stay_after_a_distance_change" {
  let sk = @sketch.Sketch::new()
  ignore(rectangle(sk, v(-10.0, -10.0), v(10.0, 10.0)))
  let sides = off(sk, ["l1"], 2.0, second=3.0, instances=2, construction=true)
  let curves = made(sides)
  assert_eq(curves.length(), 16)
  let all = () => curves.all(id => sk.curves[index(sk, id)].construction)
  assert_true(all())
  assert_true(!sk.curves[0].construction)
  assert_true(areas(sk) is [a] && close(a, 400.0))
  let first = []
  for i, s in sides {
    if !s.second {
      first.push(dimensions(sides)[i])
    }
  }
  assert_eq(first.length(), 2)
  drive(sk, first, 1.0)
  assert_true(all() && areas(sk) is [_])
}

///|
test "construction_offset_corner_arcs_that_come_back_are_construction" {
  let sk = @sketch.Sketch::new()
  ignore(rectangle(sk, v(-10.0, -10.0), v(10.0, 10.0)))
  ignore(
    round_all(
      sk,
      [At("l1.start"), At("l1.end"), At("l2.end"), At("l3.end")],
      2.0,
    ),
  )
  let sides = off(sk, ["l1"], 3.0, side=v(0.0, 0.0), construction=true)
  let live = () => {
    let out = []
    for o in sk.offsets {
      if o.topology is Some(t) {
        for r in t.roles {
          if !r.retired {
            let c = sk.curves[index(sk, r.output)]
            out.push((c.kind is Arc(..), c.construction))
          }
        }
      }
    }
    out
  }
  assert_true(live().all(x => !x.0 && x.1) && !live().is_empty())
  drive(sk, dimensions(sides), 1.0)
  assert_eq(live().filter(x => x.0).length(), 4)
  assert_true(live().all(x => x.1))
}

///|
test "offset_of_lines_drawn_one_by_one_stays_a_closed_shape" {
  // Also `offset_of_separately_drawn_fillet_and_chamfer_stays_closed`: with rounded corners the
  // same outline.
  for rounded in [false, true] {
    let sk = @sketch.Sketch::new()
    let l = [
      line(sk, v(0.0, 0.0), v(20.0, 0.0)),
      line(sk, v(20.0, 0.0), v(20.0, 10.0)),
      line(sk, v(0.0, 10.0), v(20.0, 10.0)),
      line(sk, v(0.0, 0.0), v(0.0, 10.0)),
    ]
    let e = i => ends(sk, l[i])
    let join = (p, q) => ignore(hold(sk, Coincident(p~, q~)))
    join(e(1).0, e(0).1)
    join(e(2).1, e(1).1)
    join(e(3).0, e(0).0)
    join(e(3).1, e(2).0)
    if !rounded {
      let sides = off(sk, ["l1", "l2", "l3", "l4"], 2.0)
      assert_eq(made(sides).length(), 4)
      assert_closed(sk, made(sides))
      assert_true(box_is(sk, made(sides), v(2.0, 2.0), v(18.0, 8.0)))
      continue
    }
    ignore(round_all(sk, [Between("l1", "l2")], 2.0))
    ignore(cut_all(sk, [Between("l3", "l4")], 1.0, Equal))
    let sides = off(sk, sk.curves.map(c => c.id), 1.0)
    assert_eq((sides.length(), made(sides).length()), (1, 6))
    assert_closed(sk, made(sides))
    assert_true(radii(sk, made(sides)) is [r] && close(r, 1.0))
  }
}

///|
test "offset_chain_mirror_patterns_move_scale: the offsets" {
  let sk = plate()
  let sides = off(sk, ["l1"], 2.0, side=v(20.0, -10.0))
  assert_eq(made(sides).length(), 4)
  let total = areas(sk).fold(init=0.0, (s, a) => s + a)
  assert_true(close(total, 44.0 * 34.0))
  let c = sk.curves[sk.add_circle(v(100.0, 0.0), 10.0)].id
  let sides = off(sk, [c], 3.0, side=v(100.0, 0.0))
  assert_true(radii(sk, made(sides)) is [r] && close(r, 7.0))
}

///|
test "offset_symmetric_puts_the_same_distance_on_both_sides_of_a_chain" {
  let sk = plate()
  let sides = off(sk, ["l1"], 5.0, symmetric=true)
  guard! sides is [a, b]
  assert_true(a.curves.length() == 4 && b.curves.length() == 4)
  let (inner, outer) = if a.distance > 0.0 { (a, b) } else { (b, a) }
  assert_true(box_is(sk, inner.curves, v(5.0, 5.0), v(35.0, 25.0)))
  assert_true(box_is(sk, outer.curves, v(-5.0, -5.0), v(45.0, 35.0)))
  assert_true(close(a.distance, -b.distance) && close(a.distance.abs(), 5.0))
  assert_eq(a.constraints.length() + b.constraints.length(), 10)
  assert_eq(how_many(sk, k => k is Parallel(..)), 8)
  assert_eq(how_many(sk, k => k is OffsetDistance(..)), 2)
}

///|
test "offset_two_sides_takes_an_independent_distance_the_other_way" {
  let sk = plate()
  let sides = off(sk, ["l1"], 5.0, second=3.0, side=v(20.0, 15.0))
  guard! sides is [a, b]
  assert_true(box_is(sk, a.curves, v(5.0, 5.0), v(35.0, 25.0)))
  assert_true(box_is(sk, b.curves, v(-3.0, -3.0), v(43.0, 33.0)))
  assert_true(!a.second && b.second)
  // `offset_two_sides_of_one_curve_follows_the_sign_of_the_distance`
  let sk = plate()
  guard! off(sk, ["l1"], -5.0, second=3.0, chain=false) is [a, b]
  assert_true(box_is(sk, a.curves, v(0.0, -5.0), v(40.0, -5.0)))
  assert_true(box_is(sk, b.curves, v(0.0, 3.0), v(40.0, 3.0)))
}

///|
test "offset_instances_stack_one_behind_another_at_the_same_distance" {
  let sk = plate()
  let sides = off(sk, ["l1"], 5.0, side=v(20.0, -10.0), instances=3)
  assert_eq(sides.map(s => s.instance), [1, 2, 3])
  let rings = (step : Double) => {
    for i, side in sides {
      let out = step * (i + 1).to_double()
      assert_true(
        box_is(sk, side.curves, v(-out, -out), v(40.0 + out, 30.0 + out)),
      )
    }
  }
  rings(5.0)
  drive(sk, dimensions(sides), 8.0)
  rings(8.0)
  // `offset_instances_go_the_way_the_first_one_went`
  let sk = plate()
  guard! off(sk, ["l1"], 5.0, side=v(20.0, 15.0), instances=2) is [a, b]
  assert_true(box_is(sk, a.curves, v(5.0, 5.0), v(35.0, 25.0)))
  assert_true(box_is(sk, b.curves, v(10.0, 10.0), v(30.0, 20.0)))
  // `offset_instances_stop_where_the_shape_runs_out`
  let sk = plate()
  assert_true(
    off_refused(sk, ["l1"], 5.0, side=v(20.0, 15.0), instances=3).contains(
      "instance 3 of 3",
    ),
  )
  // `offset_instances_follow_each_side_of_a_symmetric_offset`
  let sides = off(sk, ["l1"], 5.0, symmetric=true, instances=2)
  let lows = sides.map(s => box_of(sk, s.curves).0)
  lows.sort()
  assert_true(
    close(lows[0], -10.0) &&
    close(lows[1], -5.0) &&
    close(lows[2], 5.0) &&
    close(lows[3], 10.0),
  )
  // `offset_instances_count_must_be_a_whole_number_within_the_cap`
  for n in [0, -1, 101] {
    ignore(off_refused(plate(), ["l1"], 1.0, instances=n))
  }
}

///|
/// A slot of lines and arcs, 20 between its centres, from the lower line round.
fn plain_slot(r : Double) -> @sketch.Sketch raise {
  let sk = @sketch.Sketch::new()
  let p = [v(-10.0, -r), v(10.0, -r), v(10.0, r), v(-10.0, r)].map(p => {
    sk.add_point(p)
  })
  let place = i => at(sk, p[i])
  ignore(sk.add_line_pts(p[0], p[1]))
  ignore(sk.add_arc(v(10.0, 0.0), place(1), place(2), a=p[1], b=p[2]))
  ignore(sk.add_line_pts(p[2], p[3]))
  ignore(sk.add_arc(v(-10.0, 0.0), place(3), place(0), a=p[3], b=p[0]))
  sk
}

///|
test "offset_instances_from_an_arc_stop_where_the_arc_runs_out" {
  let sk = plain_slot(5.0)
  assert_true(
    off_refused(sk, ["a1"], 2.0, side=v(10.0, 0.0), instances=3).contains(
      "instance 3 of 3",
    ),
  )
  let sides = off(sk, ["a1"], 2.0, side=v(10.0, 0.0), instances=2)
  assert_true(radii(sk, sides[0].curves).all(r => close(r, 3.0)))
  assert_true(radii(sk, sides[1].curves).all(r => close(r, 1.0)))
  // `offset_side_is_read_off_the_picked_curve`
  let sk = plain_slot(2.0005)
  assert_true(
    off_refused(sk, ["a1"], 2.0, side=v(10.0, 0.0), instances=2).contains(
      "instance 2 of 2",
    ),
  )
  let sk = @sketch.Sketch::new()
  ignore(line(sk, v(0.0, 1.0e8), v(20.0, 1.0e8)))
  let sides = off(sk, ["l1"], 0.000001, side=v(10.0, 99999999.0))
  assert_true(places(sk, index(sk, sides[0].curves[0])).0.y < 1.0e8)
}

///|
test "offset_side_of_a_chain_starting_with_a_fillet_arc_means_the_outline_not_the_arc_circle" {
  let sk = plate()
  ignore(
    round_all(
      sk,
      [At("l1.end"), At("l2.end"), At("l3.end"), At("l1.start")],
      3.0,
    ),
  )
  let inward = off(sk, ["a1"], 2.0, side=v(20.0, 15.0))
  assert_true(box_is(sk, made(inward), v(2.0, 2.0), v(38.0, 28.0)))
  let outward = off(sk, ["a1"], 2.0, side=v(100.0, 100.0))
  assert_true(box_is(sk, made(outward), v(-2.0, -2.0), v(42.0, 32.0)))
  // `offset_side_of_an_open_chain_is_read_off_the_nearest_piece`
  let sk = @sketch.Sketch::new()
  ignore(chain(sk, [v(0.0, 20.0), v(0.0, 0.0), v(20.0, 0.0)]))
  ignore(round_all(sk, [At("l1.end")], 5.0))
  let inward = off(sk, ["a1"], 2.0, side=v(11.0, 11.0))
  assert_true(box_is(sk, made(inward), v(2.0, 2.0), v(20.0, 20.0)))
  let outward = off(sk, ["a1"], 2.0, side=v(-3.0, -3.0))
  assert_true(box_is(sk, made(outward), v(-2.0, -2.0), v(20.0, 20.0)))
}

///|
test "offset_instances_into_a_circle_run_out_at_the_centre" {
  let sk = @sketch.Sketch::new()
  ignore(sk.add_circle(v(0.0, 0.0), 10.0))
  let of = (sides : Array[@sketchedit.OffsetSide]) => {
    sides.map(s => sk.radius(index(sk, s.curves[0])).unwrap_or(0.0))
  }
  let got = of(off(sk, ["c1"], 3.0, side=v(0.0, 0.0), instances=3))
  assert_true(close(got[0], 7.0) && close(got[1], 4.0) && close(got[2], 1.0))
  assert_eq(
    off_refused(sk, ["c1"], 3.0, side=v(0.0, 0.0), instances=4),
    "instance 4 of 4: the offset circle would have no size",
  )
  let got = of(off(sk, ["c1"], 3.0, side=v(40.0, 0.0), instances=3))
  assert_true(close(got[0], 13.0) && close(got[1], 16.0) && close(got[2], 19.0))
  // `offset_of_a_circle_inward_by_its_radius_or_more_is_refused_not_silent`
  let sk = @sketch.Sketch::new()
  ignore(sk.add_circle(v(0.0, 0.0), 2.0))
  for d in [4.0, 2.0] {
    assert_eq(
      off_refused(sk, ["c1"], d, side=v(0.0, 0.0)),
      "the offset circle would have no size",
    )
  }
  assert_true(
    radii(sk, made(off(sk, ["c1"], 1.9, side=v(0.0, 0.0)))) is [r] &&
    close(r, 0.1),
  )
  // `offset_both_sides_of_a_circle_are_concentric`
  let sk = @sketch.Sketch::new()
  ignore(sk.add_circle(v(0.0, 0.0), 10.0))
  let r = radii(sk, made(off(sk, ["c1"], 3.0, symmetric=true)))
  assert_true(close(r[0], 7.0) && close(r[1], 13.0))
  ignore(off_refused(sk, ["c1"], 10.0, symmetric=true))
  // `an_offset_circle_takes_its_radius_from_the_source`
  let sk = @sketch.Sketch::new()
  let c = sk.add_circle(v(0.0, 0.0), 25.0, c=0)
  let d = hold(sk, Diameter(c~, value=50.0))
  let sides = off(sk, ["c1"], 5.0, side=v(40.0, 0.0))
  assert_eq(dof(sk), 0)
  drive(sk, [d], 60.0)
  assert_true(radii(sk, made(sides)) is [r] && close(r, 35.0))
}

///|
test "offset_both_sides_of_a_rounded_boundary_keep_separate_associations" {
  let sk = @sketch.Sketch::new()
  ignore(rectangle(sk, v(-38.0, -33.0), v(38.0, 33.0)))
  ignore(
    round_all(
      sk,
      [At("l1.start"), At("l1.end"), At("l2.end"), At("l3.end")],
      1.0,
    ),
  )
  guard! off(sk, ["l1"], 0.2, symmetric=true) is [a, b]
  assert_true(a.association is Some(_) && a.association != b.association)
  let (small, large) = if radii(sk, a.curves)[0] < 1.0 {
    (a, b)
  } else {
    (b, a)
  }
  assert_eq((small.curves.length(), large.curves.length()), (8, 8))
  assert_true(radii(sk, small.curves).all(r => close(r, 0.8)))
  assert_true(radii(sk, large.curves).all(r => close(r, 1.2)))
  assert_true(box_is(sk, small.curves, v(-37.8, -32.8), v(37.8, 32.8)))
  assert_true(box_is(sk, large.curves, v(-38.2, -33.2), v(38.2, 33.2)))
}

///|
test "offset_refuses_the_combinations_that_would_be_guesswork" {
  let sk = plate()
  let has = (why : String, part : String) => assert_true(why.contains(part))
  has(
    off_refused(sk, ["l1"], 5.0, symmetric=true, side=v(20.0, 15.0)),
    "no side left to pick",
  )
  has(
    off_refused(sk, ["l1"], 5.0, symmetric=true, second=3.0),
    "`distance2` or `symmetric`",
  )
  for d in [-3.0, 0.0] {
    has(
      off_refused(sk, ["l1"], 5.0, second=d),
      "`distance2` must be a positive length",
    )
  }
  for d in [0.0, @double.not_a_number, @double.infinity] {
    has(
      off_refused(sk, ["l1"], d),
      "`distance` must be a finite nonzero length",
    )
  }
  has(
    off_refused(sk, ["l1"], 20.0, symmetric=true),
    "larger than the shape allows",
  )
  has(off_refused(sk, ["nope"], 5.0), "unknown curve `nope`")
  has(off_refused(sk, [], 5.0), "must list")
}

///|
/// A 62 × 48 rectangle with one corner cut off by 0.8 mm.
fn cut_corner_plate() -> @sketch.Sketch raise {
  let sk = @sketch.Sketch::new()
  ignore(
    chain(
      sk,
      [v(0.0, 0.0), v(62.0, 0.0), v(62.0, 47.2), v(61.2, 48.0), v(0.0, 48.0)],
      closed=true,
    ),
  )
  sk
}

///|
test "offset_leaves_out_a_short_line_its_neighbours_run_over" {
  for first in ["l1", "l3"] {
    let sk = cut_corner_plate()
    let sides = off(sk, [first], 4.5, side=v(47.0, 6.0))
    assert_eq(made(sides).length(), 4)
    assert_closed(sk, made(sides))
    assert_true(box_is(sk, made(sides), v(4.5, 4.5), v(57.5, 43.5)))
    // 4 mm still runs the cut over; 0.3 mm does not, and is refused.
    drive(sk, dimensions(sides), 4.0)
    assert_true(box_is(sk, made(sides), v(4.0, 4.0), v(58.0, 44.0)))
    let small = sk.copy()
    let before = small.driving_values()
    for c in small.constraints {
      if dimensions(sides).contains(c.id) {
        c.set_value(0.3)
      }
    }
    let why = try {
      ignore(@sketchedit.resolve(small, before~))
      ""
    } catch {
      Refused(why) => why
    }
    assert_true(why.contains("left out has room for a copy now"))
  }
  let sk = cut_corner_plate()
  assert_eq(made(off(sk, ["l1"], 0.3, side=v(47.0, 6.0))).length(), 5)
  let sk = cut_corner_plate()
  assert_true(
    off_refused(sk, ["l1"], 30.0, side=v(47.0, 6.0)).contains(
      "larger than the shape allows",
    ),
  )
}

///|
test "offset_refuses_an_outline_that_would_loop_over_itself: a bow tie and a dumbbell" {
  let sk = @sketch.Sketch::new()
  ignore(
    chain(
      sk,
      [v(0.0, 0.0), v(20.0, 20.0), v(20.0, 0.0), v(0.0, 20.0)],
      closed=true,
    ),
  )
  assert_eq(made(off(sk, ["l1"], 1.0, side=v(10.0, -5.0))).length(), 4)
  let sk = @sketch.Sketch::new()
  ignore(
    chain(
      sk,
      [v(0.0, 0.0), v(10.0, 10.0), v(20.0, 20.0), v(20.0, 0.0), v(0.0, 20.0)],
      closed=true,
    ),
  )
  assert_eq(made(off(sk, ["l1"], 1.0, side=v(10.0, -5.0))).length(), 5)
  let dumbbell = [
    (0.0, 0.0),
    (4.0, 0.0),
    (4.0, 1.0),
    (8.0, 1.0),
    (8.0, 0.0),
    (12.0, 0.0),
    (12.0, 4.0),
    (8.0, 4.0),
    (8.0, 3.0),
    (4.0, 3.0),
    (4.0, 4.0),
    (0.0, 4.0),
  ].map(p => v(p.0, p.1))
  let sk = @sketch.Sketch::new()
  ignore(chain(sk, dumbbell, closed=true))
  ignore(off_refused(sk, ["l1"], 1.0, side=v(2.0, 2.0)))
  assert_eq(made(off(sk, ["l1"], 0.9, side=v(2.0, 2.0))).length(), 12)
}

///|
/// Where two circles of these radii, `apart` between centres on the x axis, cross above it.
fn lobe_corner(big : Double, small : Double, apart : Double) -> @values.Vec2 {
  let x = (big * big - small * small + apart * apart) / (2.0 * apart)
  v(x, (big * big - x * x).sqrt())
}

///|
test "offset_corners_trim_the_overlap_and_extend_the_gap" {
  let (big, small, apart) = (27.5, 12.5, 27.95)
  let c = lobe_corner(big, small, apart)
  let (tr, tl, bl, br) = (c, v(-c.x, c.y), v(-c.x, -c.y), v(c.x, -c.y))
  let sk = @sketch.Sketch::new()
  // Every end a point of its own.
  ignore(sk.add_arc(v(0.0, 0.0), tr, tl, id="top"))
  ignore(sk.add_arc(v(-apart, 0.0), tl, bl, id="left"))
  ignore(sk.add_arc(v(0.0, 0.0), bl, br, id="bottom"))
  ignore(sk.add_arc(v(apart, 0.0), br, tr, id="right"))
  let alone = sk.copy()
  let sides = off(alone, ["top"], -3.0, chain=false)
  let (_, end) = places(alone, index(alone, made(sides)[0]))
  assert_true(end.dist(tl.scale((big + 3.0) / big)) < 1.0e-4)
  let sides = off(sk, ["top"], -3.0)
  assert_eq(made(sides).length(), 4)
  guard! sk.offsets is [record]
  assert_true(record.closed)
  assert_eq(record.sources, [
    ("top", true),
    ("left", true),
    ("bottom", true),
    ("right", true),
  ])
  let m = lobe_corner(big + 3.0, small + 3.0, apart)
  let want = [
    (v(m.x, m.y), v(-m.x, m.y)),
    (v(-m.x, m.y), v(-m.x, -m.y)),
    (v(-m.x, -m.y), v(m.x, -m.y)),
    (v(m.x, -m.y), v(m.x, m.y)),
  ]
  for i, id in record.outputs {
    let (a, b) = places(sk, index(sk, id))
    assert_true(near(a, want[i].0) && near(b, want[i].1))
  }
}

///|
test "break offset" {
  // `offset_driver_delete_and_break_remove_annotation_and_preserve_geometry`, by this package's
  // own call: the curves stay, free of their source.
  let sk = plate()
  let sides = off(sk, ["l1"], 2.0, side=v(20.0, -10.0))
  let ids = made(sides)
  let (out, _) = @sketchedit.edit(sk, sk => @sketchedit.break_offset(sk, ids[0]))
  assert_eq(out, ids)
  assert_true(sk.offsets.is_empty())
  assert_eq(how_many(sk, k => k is OffsetDistance(..)), 0)
  assert_true(box_is(sk, ids, v(-2.0, -2.0), v(42.0, 32.0)))
  assert_eq(
    why(sk, sk => ignore(@sketchedit.break_offset(sk, "l1"))),
    "curve is not an offset output",
  )
}

///|
/// A 40 × 30 plate with a line that ends on its round corner: held on it, and tangent.
test "a tangent line goes to the side of the curve it ends on" {
  // From the rule of `tangent_matched_distance`: the line touches the circle at (0, 10) and is
  // drawn against the way the arc runs, so its own left is the arc's right.
  for flip in [false, true] {
    let sk = @sketch.Sketch::new()
    let arc = sk.add_arc(v(0.0, 0.0), v(10.0, 0.0), v(-10.0, 0.0), id="arc")
    let (a, b) = if flip {
      (v(0.0, 10.0), v(30.0, 10.0))
    } else {
      (v(30.0, 10.0), v(0.0, 10.0))
    }
    let l = sk.add_line(a, b, id="spur")
    let (p, q) = ends(sk, l)
    ignore(hold(sk, PointOnCurve(p=if flip { p } else { q }, c=arc)))
    ignore(hold(sk, Tangent(a=l, b=arc)))
    let sides = off(sk, ["arc", "spur"], 2.0)
    // Left of the anticlockwise arc is inside it: the line goes below too.
    let r = sk.radius(index(sk, sides[0].curves[0])).unwrap_or(0.0)
    assert_true(close(r, 8.0))
    let (x, y) = places(sk, index(sk, sides[1].curves[0]))
    assert_true(close(x.y, 8.0) && close(y.y, 8.0))
  }
}

///|
test "offset of a spline follows its source" {
  let sk = @sketch.Sketch::new()
  let pts = [v(0.0, 0.0), v(10.0, 3.0), v(20.0, 0.0), v(30.0, 4.0)].map(p => {
    sk.add_point(p)
  })
  let s = sk.add_curve(
    Spline(pts~, control=false, degree=3, periodic=false, nurbs=None, handles=[]),
  )
  let sides = off(sk, [sk.curves[s].id], 1.0, side=v(10.0, 10.0))
  assert_eq(sides.length(), 1)
  // Every point of the offset is 1 from the source.
  let source = sk.polyline(s)
  for p in sk.polyline(index(sk, sides[0].curves[0])) {
    let mut d = 1.0e9
    for i in 1..<source.length() {
      let (a, b) = (source[i - 1], source[i])
      let t = ((p - a).dot(b - a) / (b - a).dot(b - a)).max(0.0).min(1.0)
      d = d.min(p.dist(a + (b - a).scale(t)))
    }
    assert_true((d - 1.0).abs() < 2.0e-2)
  }
}
