// Fillets keep their side when a corner moves, from
// `crates/sketch/src/tests.rs`.

///|
priv struct Corner {
  sk : @sketch.Sketch
  l1 : Int32
  arc : Int32
  l2 : Int32
  far2 : Int32
}

///|
/// `l1` from (10, 10) to (35, 10), the arc round (35, 15) to (40, 15), `l2` up to
/// (40, 30); horizontal, vertical, radius 5, tangent at both ends.
fn filleted_corner() -> Corner raise {
  let sk = @sketch.Sketch::new()
  let l1 = sk.add_line(v(10.0, 10.0), v(35.0, 10.0))
  let arc = sk.add_arc(
    v(35.0, 15.0),
    v(35.0, 10.0),
    v(40.0, 15.0),
    a=ends(sk, l1).1,
  )
  let l2 = sk.add_line(v(40.0, 15.0), v(40.0, 30.0), a=ends(sk, arc).1)
  hold_all(sk, [
    Horizontal(l=l1),
    Vertical(l=l2),
    Radius(c=arc, value=5.0),
    Tangent(a=l1, b=arc),
    Tangent(a=l2, b=arc),
  ])
  |> ignore
  solved(sk) |> ignore
  { sk, l1, arc, l2, far2: ends(sk, l2).1, }
}

///|
/// A corner of 135° with all its points fixed.
fn shallow_corner() -> Corner raise {
  let s = 0.5.sqrt()
  let sk = @sketch.Sketch::new()
  let l1 = sk.add_line(v(10.0, 10.0), v(35.0, 10.0))
  let end = v(35.0 + 5.0 * s, 15.0 - 5.0 * s)
  let arc = sk.add_arc(v(35.0, 15.0), v(35.0, 10.0), end, a=ends(sk, l1).1)
  let l2 = sk.add_line(end, end + v(10.0, 10.0), a=ends(sk, arc).1)
  hold_all(sk, [
    Radius(c=arc, value=5.0),
    Tangent(a=l1, b=arc),
    Tangent(a=l2, b=arc),
  ])
  |> ignore
  for p in sk.points {
    p.fixed = true
  }
  { sk, l1, arc, l2, far2: ends(sk, l2).1, }
}

///|
/// The arc's counter-clockwise sweep from its stored start to its end, degrees.
fn Corner::sweep(self : Corner) -> Double raise {
  let c = center(self.sk, self.arc)
  let (a, b) = line_pts(self.sk, self.arc)
  let mut sweep = angle(b - c) - angle(a - c)
  if sweep < 0.0 {
    sweep += 2.0 * PI
  }
  sweep * (180.0 / PI)
}

///|
/// Each line leaves the arc along the arc's travel, not back through it.
fn Corner::smooth(self : Corner) -> Bool raise {
  let { sk, l1, arc, l2, .. } = self
  let c = center(sk, arc)
  let (a, b) = ends(sk, arc)
  for l in [l1, l2] {
    let (la, lb) = ends(sk, l)
    let (p, far) = if la == a || la == b { (la, lb) } else { (lb, la) }
    let outward = if p == b { 1.0 } else { -1.0 }
    if !(dot(perp(at(sk, p) - c), at(sk, far) - at(sk, p)) * outward > 1.0e-6) {
      return false
    }
  }
  true
}

///|
fn mirrored_in_x(p : @values.Vec2, about : Double) -> @values.Vec2 {
  v(about - p.x, p.y)
}

///|
test "a fillet follows its corner when the corner mirrors" {
  let corner = filleted_corner()
  let { sk, l1, arc, l2, far2, } = corner
  let q = sk.add_point(v(40.0, -20.0))
  sk.points[q].fixed = true
  sk.add_constraint(Coincident(p=far2, q~)) |> ignore
  solved(sk) |> ignore
  near(corner.sweep(), 90.0, 1.0e-6)
  assert_true(corner.smooth())
  near2(center(sk, arc), v(35.0, 5.0), 1.0e-6)
  near2(line_pts(sk, l1).1, v(35.0, 10.0), 1.0e-6)
  near2(line_pts(sk, l2).0, v(40.0, 5.0), 1.0e-6)
  // Dragged back up, it mirrors again.
  sk.constraints.retain(c => !(c.kind is Coincident(..)))
  let reference = positions(sk)
  sk.points[far2].pos = v(40.0, 30.0)
  let rep = sk.solve_with(hold={ points: [far2], radii: [], }, reference~)
  assert_true(rep.ok(), msg=@debug.to_string(rep))
  near(corner.sweep(), 90.0, 1.0e-6)
  assert_true(corner.smooth())
  near2(center(sk, arc), v(35.0, 15.0), 1.0e-6)
}

///|
/// The middle of the arc is at the other end of the circle once its ends swap:
/// the point follows it or the solve fails.
test "a midpoint on a fillet stays satisfied when the corner mirrors" {
  let { sk, arc, far2, .. } = filleted_corner()
  let m = sk.add_point(v(38.0, 12.0))
  sk.add_constraint(Midpoint(p=m, l=arc)) |> ignore
  let ci = sk.constraints.length() - 1
  let q = sk.add_point(v(40.0, -20.0))
  sk.points[q].fixed = true
  sk.add_constraint(Coincident(p=far2, q~)) |> ignore
  let rep = sk.solve()
  let residual = sk.constraint_residual(ci).unwrap()
  assert_true(!rep.ok() || residual < 1.0e-6, msg="\{residual} off")
}

///|
test "a midpoint on a fillet stays satisfied when the solve swaps its ends" {
  let { sk, arc, .. } = shallow_corner()
  let m = sk.add_point(v(37.0, 11.0))
  sk.add_constraint(Midpoint(p=m, l=arc)) |> ignore
  let ci = sk.constraints.length() - 1
  solved(sk) |> ignore
  let reference = positions(sk).map(p => mirrored_in_x(p, 80.0))
  let rep = sk.solve_with(reference~)
  let residual = sk.constraint_residual(ci).unwrap()
  assert_true(!rep.ok() || residual < 1.0e-6, msg="\{residual} off")
}

///|
/// The second line turns about the corner until the lines are collinear. Past
/// that the only arc left is the loop the other way round, which is refused.
test "a fillet folded through flat is refused like a fold" {
  let corner = filleted_corner()
  let { sk, far2, .. } = corner
  sk.constraints.retain(c => !(c.kind is (Horizontal(..) | Vertical(..))))
  let mut refused_at = 0
  for step in 1..<=16 {
    let t = step.to_double() / 16.0 * PI
    let reference = positions(sk)
    sk.points[far2].pos = v(40.0, 10.0) + from_angle(HALF_PI - t).scale(15.0)
    let rep = sk.solve_with(hold={ points: [far2], radii: [], }, reference~)
    if !rep.ok() {
      assert_false(rep.folded.is_empty())
      for i, p in sk.points {
        if i != far2 {
          assert_eq(p.pos, reference[i])
        }
      }
      refused_at = step
      break
    }
    let sweep = corner.sweep()
    assert_true(sweep < 90.0 + 1.0e-6, msg="step \{step}: sweep \{sweep}")
    assert_true(corner.smooth(), msg="step \{step}: sweep \{sweep}")
  }
  assert_true(
    refused_at >= 7 && refused_at <= 9,
    msg="refused at \{refused_at}",
  )
}

///|
/// A corner the solve leaves where it is keeps its arc, even when the reference
/// shows it the other way round.
test "a fillet left in place keeps its short arc against a mirrored reference" {
  let corner = shallow_corner()
  let sk = corner.sk
  solved(sk) |> ignore
  near(corner.sweep(), 45.0, 1.0e-6)
  let reference = positions(sk).map(p => mirrored_in_x(p, 80.0))
  let rep = sk.solve_with(reference~)
  assert_true(rep.ok(), msg=@debug.to_string(rep))
  near(corner.sweep(), 45.0, 1.0e-6)
  assert_true(corner.smooth())
}

///|
/// The round end of a drop shape, really mirrored with its arc's ends as they
/// were: its lines already leave the long arc, so nothing is swapped.
test "a mirrored fillet over three quarters of a turn stays the arc its lines leave" {
  let sk = @sketch.Sketch::new()
  let fa = -HALF_PI
  let fb = -HALF_PI + deg(300.0)
  let pa = from_angle(fa).scale(5.0)
  let pb = from_angle(fb).scale(5.0)
  let da = v(-@det.sin(fa), @det.cos(fa))
  let db = v(-@det.sin(fb), @det.cos(fb))
  let l1 = sk.add_line(pa - da.scale(10.0), pa)
  let arc = sk.add_arc(v(0.0, 0.0), pa, pb, a=ends(sk, l1).1)
  let l2 = sk.add_line(pb, pb + db.scale(10.0), a=ends(sk, arc).1)
  hold_all(sk, [
    Radius(c=arc, value=5.0),
    Tangent(a=l1, b=arc),
    Tangent(a=l2, b=arc),
  ])
  |> ignore
  let corner = { sk, l1, arc, l2, far2: 0, }
  assert_true(corner.smooth())
  let reference = positions(sk)
  for p in sk.points {
    p.pos = mirrored_in_x(p.pos, 0.0)
    p.fixed = true
  }
  let rep = sk.solve_with(reference~)
  assert_true(rep.ok(), msg=@debug.to_string(rep))
  near(corner.sweep(), 300.0, 1.0e-6)
  assert_true(corner.smooth())
}
