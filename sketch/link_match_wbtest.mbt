// Ported from `crates/sketch/src/link_identity_tests.rs` and `link_loops_tests.rs`: how circles, points and
// loops of two readings are paired.

///|
/// Circles by number, radius and whether they are held.
fn rings(l : Array[(Double, Bool)]) -> Array[Ring] {
  Array::makei(l.length(), id => { id, r: l[id].0, held: l[id].1, })
}

///|
fn check_pairs(
  old : Array[(Double, Bool)],
  new : Array[Double],
  want : Array[(Int32, Int32)]?,
) -> Unit raise {
  assert_eq(pair_by_radius(rings(old), rings(new.map(r => (r, false)))), want)
}

///|
test "circles are paired as every best pairing has them" {
  check_pairs([(5.0, true), (9.0, true)], [5.0, 8.0, 10.0], Some([(0, 0)]))
  check_pairs(
    [(3.0, false), (4.0, false)],
    [1.0, 4.0, 6.0],
    Some([(0, 0), (1, 1)]),
  )
  check_pairs([(3.0, false)], [2.0, 4.0], Some([]))
  check_pairs([(18.95, false), (19.0, true)], [18.97], Some([(1, 0)]))
  check_pairs([(10.0, false), (8.0, false)], [6.0, 8.0], Some([(1, 0), (0, 1)]))
}

///|
test "circles that can't be told apart aren't paired" {
  check_pairs([(3.0, false), (3.0, false)], [3.0], Some([]))
  check_pairs(
    [(@double.not_a_number, false), (3.0, false)],
    [3.0],
    Some([(1, 0)]),
  )
  check_pairs(
    [(8.0, false), (8.0, false), (10.0, true)],
    [8.2, 8.2, 10.3],
    Some([(2, 2)]),
  )
  check_pairs([(@double.infinity, false)], [3.0, 4.0], Some([]))
  check_pairs([], [3.0], Some([]))
  check_pairs([(3.0, false)], [], Some([]))
  let many = Array::makei(MAX_FAMILY + 1, i => 1.0 + i.to_double())
  check_pairs([(3.0, false)], many, None)
}

///|
test "directions that leave a point are matched one to one" {
  let v = (x : Double, y : Double) => @values.vec2(x, y)
  let (right, left, up) = (v(1.0, 0.0), v(-1.0, 0.0), v(0.0, 1.0))
  let near_right = v(0.995, 0.0998)
  assert_true(same_leaving([right, up], [up, right]))
  assert_true(same_leaving([right, near_right], [near_right, right]))
  assert_true(!same_leaving([right, near_right], [right, left]))
  assert_true(!same_leaving([right, up], [right, up, left]))
  assert_true(same_leaving([], []))
}

///|
test "pieces of a face are paired where they lie closest" {
  let v = (x : Double, y : Double) => @values.vec2(x, y)
  let held = [v(0.0, 0.0), v(10.0, 0.0), v(0.0, 7.0), v(9.0, 9.0)]
  let shift = v(100.0, -3.0)
  let fresh = [held[2], held[0], held[3], held[1]].map(p => p + shift)
  assert_eq(pair_by_place(held, fresh), [1, 3, 0, 2])
  assert_eq(pair_by_place([v(1.0, 1.0)], [v(5.0, 5.0)]), [0])
  let many = Array::makei(7, i => v(i.to_double(), 0.0))
  assert_eq(pair_by_place(many, many.rev()), Array::makei(7, i => i))
}

///|
test "arcs that aren't one whole circle are no circle cut elsewhere" {
  let v = (x : Double, y : Double) => @values.vec2(x, y)
  let o = v(0.0, 0.0)
  let p = [v(2.0, 0.0), v(0.0, 2.0), v(-2.0, 0.0), v(0.0, -2.0)]
  let held = Array::makei(4, i => (o, p[i], p[(i + 1) % 4]))
  let seam = v(1.2, 1.6)
  let fresh = [(o, p[2], seam), (o, seam, p[2])]
  assert_true(same_closed_arc_circle(held, fresh))
  assert_true(!same_closed_arc_circle(held, [fresh[0]]))
  assert_true(!same_closed_arc_circle(held, [fresh[0], fresh[0]]))
  let larger = fresh.map(a => (a.0, a.1.scale(2.0), a.2.scale(2.0)))
  assert_true(!same_closed_arc_circle(held, larger))
}

///|
/// Every kind of curve on a coarse grid, so that points are shared, repeated and dropped.
fn random_geom(rnd : Lcg, n : Int32) -> Array[LinkGeom] {
  let v = (x : Double, y : Double) => @values.vec2(x, y)
  let p = () => v((rnd.next() * 8.0).floor(), (rnd.next() * 8.0).floor())
  Array::makei(n, _ => {
    match (rnd.next() * 9.0).to_int() {
      0 => LinkGeom::Line(p(), p())
      1 => Circle(p(), 1.0 + rnd.next())
      2 => {
        let c = p()
        Arc(c~, a=c + v(2.0, 0.0), b=c + v(0.0, 2.0))
      }
      3 => Conic(a=p(), apex=p() + v(0.5, 0.5), b=p(), rho=0.5)
      4 => Ellipse(c=p(), major=p() + v(0.25, 0.0), minor=0.5)
      5 =>
        Spline(
          pts=Array::makei(2 + (rnd.next() * 4.0).to_int(), _ => {
            p() + v(rnd.next(), rnd.next())
          }),
          control=false,
          degree=3,
          periodic=false,
          nurbs=None,
        )
      6 => Point(p())
      7 => Line(v(@double.not_a_number, 0.0), p())
      _ => Line(v(0.0, 0.0), v(1.0, 0.0))
    }
  })
}

///|
test "a link's points are numbered as they are first used" {
  let rnd : Lcg = { state: 28652UL, }
  let mut layouts = 0
  for round in 0..<300 {
    let geom = random_geom(rnd, 1 + round % 40)
    for kind in ([Project, Intersect] : Array[LinkKind]) {
      let lay = link_layout(geom, kind) catch { _ => continue }
      let (order, place) = lay.first_uses()
      let want : Array[Int32] = []
      for c in lay.curves {
        for p in c.points() {
          if !want.contains(p) {
            want.push(p)
          }
        }
      }
      for p in lay.lone {
        if !want.contains(p) {
          want.push(p)
        }
      }
      assert_eq(order, want)
      for p, k in place {
        assert_eq(want.search(p).unwrap_or(-1), k)
      }
      // The sketch gets them in that order.
      let sk = Sketch::new()
      let made = sk.build_link("j1", lay)
      assert_eq(order.map(p => made[p]), sk.link_points("j1"))
      assert_eq(sk.link_curves("j1").length(), lay.curves.length())
      layouts += 1
    }
  }
  assert_true(layouts > 500)
}

///|
test "a link that has too many points is refused" {
  let sk = Sketch::new()
  let batch = sk.batch()
  for _ in 4..<max_points() {
    batch.add_point(@values.vec2(0.0, 0.0)) |> ignore
  }
  let v = (x : Double, y : Double) => @values.vec2(x, y)
  let corners = [v(-1.0, -1.0), v(1.0, -1.0), v(1.0, 1.0), v(-1.0, 1.0)]
  let geom = Array::makei(4, i => {
    LinkGeom::Line(corners[i], corners[(i + 1) % 4])
  })
  let refused = try sk.build_link("j1", link_layout(geom, Project)) catch {
    TooLarge => true
    _ => false
  } noraise {
    _ => false
  }
  assert_true(refused)
  assert_eq((sk.points.length(), sk.curves.length()), (max_points(), 2))
}

///|
/// Curves over points: loops on a grid.
priv struct Scene {
  curves : Array[LCurve]
  pts : Array[@values.Vec2]
}

///|
/// A square or a circle in each cell, in a large square where `nested`; `noise` moves them a little.
fn scene(
  circles : Array[Bool],
  nested : Bool,
  noise : Double,
  rnd : Lcg,
) -> Scene {
  let g = circles.length().to_double().sqrt().ceil().to_int()
  let out : Scene = { curves: [], pts: [], }
  let square = (x : Double, y : Double, h : Double) => {
    let base = out.pts.length()
    for corner in [(-h, -h), (h, -h), (h, h), (-h, h)] {
      out.pts.push(@values.vec2(x + corner.0, y + corner.1))
    }
    for k in 0..<4 {
      out.curves.push(Line(base + k, base + (k + 1) % 4))
    }
  }
  if nested {
    let half = g.to_double() * 5.0
    square(half, half, half + 5.0)
  }
  for k, circle in circles {
    let x = (k % g).to_double() * 10.0 + 5.0 + noise * rnd.range(-1.0, 1.0)
    let y = (k / g).to_double() * 10.0 + 5.0 + noise * rnd.range(-1.0, 1.0)
    let h = 3.0 + noise * rnd.range(-1.0, 1.0)
    if circle {
      out.curves.push(Circle(out.pts.length(), h))
      out.pts.push(@values.vec2(x, y))
    } else {
      square(x, y, h)
    }
  }
  out
}

///|
/// The curves of each loop, where they are in the list.
fn Scene::blocks(self : Scene) -> Array[Array[Int32]] {
  let out = []
  let mut at = 0
  while at < self.curves.length() {
    let n = if self.curves[at] is Circle(_, _) { 1 } else { 4 }
    out.push(Array::makei(n, k => at + k))
    at += n
  }
  out
}

///|
/// The same loops, those of one length in other places: the block at each place is block `order` of it.
fn Scene::reordered(self : Scene, order : Array[Int32]) -> Scene {
  let blocks = self.blocks()
  let curves = self.curves.copy()
  for slot, from in order {
    if blocks[slot].length() == blocks[from].length() {
      for k, at in blocks[slot] {
        curves[at] = self.curves[blocks[from][k]]
      }
    }
  }
  { ..self, curves, }
}

///|
fn Scene::shuffled(self : Scene, rnd : Lcg) -> Scene {
  let blocks = self.blocks()
  let order = Array::makei(blocks.length(), i => i)
  for i = order.length() - 1; i > 0; i = i - 1 {
    let j = (rnd.next() * (i + 1).to_double()).to_int()
    if blocks[order[i]].length() == blocks[order[j]].length() {
      order.swap(i, j)
    }
  }
  self.reordered(order)
}

///|
fn roles_of(old : Scene, fresh : Scene, named : Bool) -> Roles? {
  loop_roles(old.curves, old.pts, fresh.curves, fresh.pts, named)
}

///|
/// The loop of `fresh` that each point of `old` is on, worked out plainly for these scenes: by name the
/// loop with the same curves, which has to be of the same kind.
fn plain_roles(old : Scene, fresh : Scene) -> Array[Array[@values.Vec2]]? {
  let blocks = fresh.blocks()
  let out = Array::make(old.pts.length(), [])
  for block in old.blocks() {
    guard blocks.contains(block) else { return None }
    let corners = []
    for c in block {
      for p in fresh.curves[c].points() {
        if !corners.contains(fresh.pts[p]) {
          corners.push(fresh.pts[p])
        }
      }
    }
    for c in block {
      if old.curves[c].shape() != fresh.curves[c].shape() {
        return None
      }
      for p in old.curves[c].points() {
        out[p] = corners
      }
    }
  }
  Some(out)
}

///|
test "loops keep to their curves by name, and to their places without" {
  let rnd : Lcg = { state: 20240607UL, }
  let mut told = 0
  let mut refused = 0
  for case in 0..<120 {
    let circles = Array::makei(1 + (rnd.next() * 30.0).to_int(), _ => {
      rnd.next() < 0.3
    })
    let nested = rnd.next() < 0.4
    let old = scene(circles, nested, 0.0, rnd)
    let now = scene(circles, nested, [0.0, 0.01, 0.2][case % 3], rnd)
    let last = now.curves.length() - 1
    let fresh = match case % 4 {
      0 => now
      1 => now.shuffled(rnd)
      2 => {
        let n = now.blocks().length()
        now.reordered(Array::makei(n, i => n - 1 - i))
      }
      _ => {
        // A curve of one loop changes places with one of another: no loop keeps its curves.
        let now = now.shuffled(rnd)
        now.curves.swap(0, last)
        now
      }
    }
    // By place: where a reading isn't refused, each point's loop is the one in its cell.
    if roles_of(old, fresh, false) is Some(roles) {
      told += 1
      for p, on in roles.old {
        guard on is [loop_] else { fail("one loop") }
        let mut nearest = @double.infinity
        for q, there in roles.fresh {
          if there == [loop_] {
            nearest = fmin(nearest, old.pts[p].dist(fresh.pts[q]))
          }
        }
        assert_true(nearest < 1.0)
      }
    } else {
      refused += 1
    }
    let named = roles_of(old, fresh, true)
    // The outer square changes places with a hole: refused, since it isn't as deep.
    let same_depth = !nested ||
      fresh.curves[0].points()[0] == old.curves[0].points()[0]
    match (named, plain_roles(old, fresh)) {
      (Some(roles), Some(want)) => {
        told += 1
        assert_true(same_depth)
        for p, corners in want {
          let on = roles.old[p]
          let there = []
          for q, l in roles.fresh {
            if l == on {
              there.push(fresh.pts[q])
            }
          }
          assert_true(
            there.length() == corners.length() &&
            there.all(q => corners.contains(q)),
          )
        }
      }
      (None, Some(_)) => {
        refused += 1
        assert_true(!same_depth || case % 4 == 3)
      }
      (Some(_), None) => fail("loops that aren't the same")
      (None, None) => refused += 1
    }
  }
  assert_true(told > 10 && refused > 10)
}

///|
test "loops of odd outlines are refused, not guessed" {
  let rnd : Lcg = { state: 7UL, }
  let base = scene([false, true, false, false], true, 0.0, rnd)
  let empty : Scene = { curves: [], pts: [], }
  roles_of(empty, empty, true) |> ignore
  let one = scene([false], false, 0.0, rnd)
  assert_true(roles_of(one, one, true) is Some(_))
  let flat = scene([false, true, false, false], false, 0.0, rnd)
  for named in [true, false] {
    assert_true(roles_of(base, flat, named) is None)
    assert_true(roles_of(base, one, named) is None)
  }
  let twin = { ..base, curves: [..base.curves, ..base.curves], }
  assert_true(roles_of(twin, twin, true) is None)
  for
    bad in [
      @double.not_a_number, @double.infinity, @double.neg_infinity, 1.0e300, 0.0,
    ] {
    let moved = scene([false, true, false, false], true, 0.0, rnd)
    for i in 6..<moved.pts.length() {
      moved.pts[i] = @values.vec2(bad, moved.pts[i].y)
    }
    for named in [true, false] {
      assert_true(roles_of(base, moved, named) is None)
      assert_true(roles_of(moved, moved, named) is None)
    }
  }
  // More pairs of curves than are looked at.
  let big = scene(Array::make(400, false), false, 0.0, rnd)
  assert_true(roles_of(big, big, true) is None)
}
