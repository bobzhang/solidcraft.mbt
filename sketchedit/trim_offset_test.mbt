// Trims of curves that have an offset, and of offsets, ported from
// `crates/engine/src/cmd/sketch_modify_tests.rs`.

///|
fn set_construction(sk : @sketch.Sketch, id : String) -> Unit {
  sk.curves[index(sk, id)].construction = true
}

///|
fn cut(
  sk : @sketch.Sketch,
  id : String,
  p : @values.Vec2,
) -> @sketchedit.Trimmed raise {
  let (out, report) = @sketchedit.edit(sk, sk => {
    @sketchedit.trim(sk, index(sk, id), p)
  })
  assert_true(report.ok())
  out
}

///|
fn drawn_line(
  sk : @sketch.Sketch,
  a : @values.Vec2,
  b : @values.Vec2,
  id : String,
) -> Unit raise {
  ignore(sk.add_line(a, b, id~))
}

///|
test "trim_source_and_two_offsets_independently_in_any_order" {
  for
    order in [[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0]] {
    let sk = @sketch.Sketch::new()
    drawn_line(sk, v(0.0, 0.0), v(40.0, 40.0), "source")
    set_construction(sk, "source")
    let sides = off(sk, ["source"], 2.0, symmetric=true, chain=false)
    let curves = ["source", ..made(sides)]
    assert_eq(curves.length(), 3)
    drawn_line(sk, v(-20.0, 20.0), v(60.0, 20.0), "cutter")
    for picked in order {
      let before = curves.map(id => places(sk, index(sk, id)))
      let (a, b) = before[picked]
      ignore(cut(sk, curves[picked], a + v(1.0, 1.0)))
      for i, id in curves {
        let (p, q) = places(sk, index(sk, id))
        if i == picked {
          assert_true(near(p, v(20.0 + (a.x - a.y), 20.0)) && near(q, b))
        } else {
          assert_true(near(p, before[i].0) && near(q, before[i].1))
        }
      }
    }
  }
}

///|
test "trimming_one_offset_line_keeps_its_source_sibling_and_other_offsets" {
  let sk = @sketch.Sketch::new()
  drawn_line(sk, v(0.0, 0.0), v(40.0, 40.0), "source")
  let (a, b) = ends(sk, 0)
  ignore(hold(sk, Fix(p=a)))
  ignore(hold(sk, Fix(p=b)))
  let outputs = made(off(sk, ["source"], 2.0, symmetric=true, chain=false))
  drawn_line(sk, v(-20.0, 20.0), v(60.0, 20.0), "cutter")
  drawn_line(sk, v(100.0, 100.0), v(120.0, 100.0), "other")
  let apart = made(off(sk, ["other"], 3.0, chain=false))[0]
  let kept = ["source", outputs[1], "other", apart]
  let before = kept.map(id => places(sk, index(sk, id)))
  let (a, _) = places(sk, index(sk, outputs[0]))
  ignore(cut(sk, outputs[0], a + v(1.0, 1.0)))
  assert_true(close(places(sk, index(sk, outputs[0])).0.y, 20.0))
  for i, id in kept {
    let (p, q) = places(sk, index(sk, id))
    assert_true(near(p, before[i].0) && near(q, before[i].1))
  }
  assert_eq(sk.offset_distance(outputs[1]), Some(-2.0))
  assert_eq(sk.offset_distance(apart), Some(3.0))
}

///|
test "trim_whole_source_keeps_its_offsets_and_unrelated_associations" {
  let sk = @sketch.Sketch::new()
  drawn_line(sk, v(0.0, 0.0), v(40.0, 40.0), "source")
  let outputs = made(off(sk, ["source"], 2.0, symmetric=true, chain=false))
  drawn_line(sk, v(100.0, 100.0), v(120.0, 100.0), "unrelated")
  let other = made(off(sk, ["unrelated"], 3.0, chain=false))[0]
  let before = outputs.map(id => places(sk, index(sk, id)))
  assert_true(cut(sk, "source", v(10.0, 10.0)).deleted)
  assert_eq(index(sk, "source"), -1)
  assert_eq(sk.offsets.length(), 1)
  for i, id in outputs {
    assert_eq(places(sk, index(sk, id)), before[i])
  }
  assert_eq(sk.offset_distance(other), Some(3.0))
}

///|
test "trim_cuts_a_circle_or_arc_with_an_offset_and_keeps_the_gap_driving" {
  for circle in [true, false] {
    for copy_first in [false, true] {
      let sk = @sketch.Sketch::new()
      let source = if circle {
        ignore(sk.add_circle(v(0.0, 0.0), 10.0))
        "c1"
      } else {
        ignore(sk.add_arc(v(0.0, 0.0), v(10.0, 0.0), v(-10.0, 0.0)))
        "a1"
      }
      let y = if circle { 0.0 } else { 5.0 }
      let sides = off(sk, [source], 2.0, side=v(0.0, 30.0), chain=false)
      let copy = made(sides)[0]
      let r = id => sk.radius(index(sk, id)).unwrap_or(0.0)
      assert_true(close(r(copy), 12.0))
      drawn_line(sk, v(-20.0, y), v(20.0, y), "cutter")
      let picks = if circle {
        [(source, v(0.0, -10.0)), (copy, v(0.0, -12.0))]
      } else {
        [(source, v(9.659, 2.588)), (copy, v(11.818, 2.084))]
      }
      if copy_first {
        picks.rev_in_place()
      }
      for n, pick in picks {
        let out = cut(sk, pick.0, pick.1)
        if n == 0 {
          assert_eq(out.released, [copy])
          assert_true(sk.offsets.is_empty())
        }
        assert_true(close(r(copy) - r(source), 2.0))
      }
      for id in [source, copy] {
        let i = index(sk, id)
        assert_true(sk.curves[i].kind is Arc(..))
        assert_true(near(sk.center(i).unwrap_or(v(9.0, 9.0)), v(0.0, 0.0)))
      }
      // The dimension still drives the gap.
      let gap = sk.constraints.filter(c => {
        !c.driven && c.kind.value() is Some(d) && close(d.abs(), 2.0)
      })
      assert_eq(gap.length(), 1)
      drive(
        sk,
        [gap[0].id],
        if gap[0].kind.value() is Some(d) && d < 0.0 {
          -3.0
        } else {
          3.0
        },
      )
      assert_true(close(r(copy) - r(source), 3.0))
    }
  }
}

///|
/// Half a circle and a line from its end, with their offset 3.5 inside: it has a corner round.
fn open_corner() -> (@sketch.Sketch, Array[String]) raise {
  let sk = @sketch.Sketch::new()
  let a = sk.add_arc(v(0.0, 0.0), v(5.0, 0.0), v(-5.0, 0.0))
  ignore(sk.add_line_pts(ends(sk, a).1, sk.add_point(v(-20.0, 0.0))))
  let out = made(off(sk, ["a1"], 3.5, side=v(0.0, 0.0)))
  assert_true(sk.offsets[0].outputs.length() > sk.offsets[0].sources.length())
  out.sort()
  (sk, out)
}

///|
fn sorted(list : Array[String]) -> Array[String] {
  let out = list.copy()
  out.sort()
  out
}

///|
test "trim_releases_corner_round_offset_when_source_goes_or_corner_detaches" {
  for pick in [("l1", v(-12.0, 0.0)), ("a1", v(0.0, 5.0))] {
    let (sk, out) = open_corner()
    let before = out.map(id => shape(sk, index(sk, id)))
    let trimmed = cut(sk, pick.0, pick.1)
    assert_true(trimmed.deleted)
    assert_eq(sorted(trimmed.released), out)
    assert_true(sk.offsets.is_empty() && index(sk, pick.0) == -1)
    for i, id in out {
      assert_eq(shape(sk, index(sk, id)), before[i])
    }
  }
  for
    case in [
      (v(-12.0, -10.0), v(-12.0, 10.0), "l1", v(-8.0, 0.0)),
      (v(0.0, 0.0), v(0.0, 10.0), "a1", v(-3.5, 3.5)),
    ] {
    let (sk, out) = open_corner()
    drawn_line(sk, case.0, case.1, "cutter")
    let trimmed = cut(sk, case.2, case.3)
    assert_true(!trimmed.deleted)
    assert_eq(sorted(trimmed.released), out)
    assert_true(sk.offsets.is_empty())
  }
  // Trimming the far free end keeps the offset.
  let (sk, _) = open_corner()
  drawn_line(sk, v(-12.0, -10.0), v(-12.0, 10.0), "cutter")
  let trimmed = cut(sk, "l1", v(-16.0, 0.0))
  assert_true(!trimmed.deleted && trimmed.released.is_empty())
  assert_eq(sk.offsets.length(), 1)
}

///|
test "trim_cuts_a_piece_of_an_offset_copy_made_from_several_curves" {
  let sk = @sketch.Sketch::new()
  ignore(chain(sk, [v(0.0, 0.0), v(20.0, 0.0), v(20.0, 20.0)]))
  for p in 1..<=3 {
    ignore(hold(sk, Fix(p~)))
  }
  let sides = off(sk, ["l1", "l2"], 3.0, side=v(10.0, 10.0))
  assert_eq(made(sides), ["l3", "l4"])
  drawn_line(sk, v(10.0, -10.0), v(10.0, 10.0), "cutter")
  let out = cut(sk, "l3", v(5.0, 3.0))
  assert_eq(sorted(out.released), ["l3", "l4"])
  assert_true(sk.offsets.is_empty())
  assert_true(box_is(sk, ["l3"], v(10.0, 3.0), v(17.0, 3.0)))
  assert_true(box_is(sk, ["l4"], v(17.0, 3.0), v(17.0, 20.0)))
  assert_true(box_is(sk, ["l1", "l2"], v(0.0, 0.0), v(20.0, 20.0)))
  // What was the offset's dimension still sets how far the copy stands from the L.
  for side in [1.0, -1.0] {
    let gap = sk.constraints.filter(c => {
      !c.driven && c.kind.value() is Some(d) && close(d, 3.0 * side)
    })
    if !gap.is_empty() {
      drive(sk, gap.map(c => c.id), 4.0 * side)
    }
  }
  assert_true(close(places(sk, index(sk, "l3")).0.y, 4.0))
  assert_true(close(places(sk, index(sk, "l4")).0.x, 16.0))
}

///|
test "trim_topology_offset_copy_and_source_releases_association_and_cuts" {
  for source in [false, true] {
    let sk = @sketch.Sketch::new()
    let (l, _, _) = center_rectangle(sk, v(0.0, 0.0), v(10.0, 10.0))
    let ids = l.map(i => sk.curves[i].id)
    let copies = made(off(sk, ids, 2.0, side=v(20.0, 0.0)))
    drawn_line(sk, v(-20.0, 0.0), v(20.0, 0.0), "cutter")
    ignore(
      if source {
        cut(sk, ids[1], v(10.0, 5.0))
      } else {
        cut(sk, copies[1], v(12.0, 5.0))
      },
    )
    assert_true(sk.offsets.is_empty())
  }
}
