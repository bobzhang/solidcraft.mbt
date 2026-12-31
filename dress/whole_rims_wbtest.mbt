// New in this port, not ported: rims that the record has in several arcs. The bodies are those of
// the whole rims, which the original's app makes of the arcs too.

///|
/// The body with its closed edge at `p` cut in three; the first arc written from another start.
fn rim_in_arcs(body : @brep.Brep, p : @values.Vec3) -> @brep.Brep raise {
  let draft = Draft::hollow(body)
  guard place_of(draft.edges, e => {
      e.ends.0 == e.ends.1 &&
      (e.nearest(p) catch { _ => @double.infinity }) < 1.0e-5
    })
    is Some(k) else {
    fail("no rim")
  }
  let (t0, t1) = draft.edges[k].interval
  let last = draft.split(k, t0 + 0.7 * (t1 - t0))
  ignore(draft.split(k, t0 + 0.3 * (t1 - t0)))
  let e = draft.edges[last]
  guard e.curve is Circle(frame~, radius~) else { fail("no circle") }
  let turned : @brep.Curve = Circle(
    frame={ ..frame, x_axis: -frame.y_axis, y_axis: frame.x_axis, },
    radius~,
  )
  draft.edges[last] = { ..e, curve: turned, }
  draft.finish().body
}

///|
test "blends of a rim in arcs are those of the whole rim" {
  let up = v3(0.0, 0.0, 1.0)
  let cone = @primitives.make_cone(v3(0.0, 0.0, 0.0), up, 5.0, 2.0, 4.0).brep
  let post = @primitives.make_cylinder(v3(0.0, 0.0, 0.0), up, 5.0, 4.0).brep
  for row in [(cone, 5.0, 0.0), (cone, 2.0, 4.0), (post, 5.0, 4.0)] {
    let (body, r, z) = row
    let p = v3(r * 0.6, r * 0.8, z)
    let picks = EdgePicks::at([p])
    let arcs = rim_in_arcs(body, p)
    assert_eq(arcs.edges.length(), body.edges.length() + 2)
    let whole = chamfer(body, picks, 0.3, tangent_chain=true)
    let made = chamfer(arcs, picks, 0.3, tangent_chain=true)
    let ((v, a), (w, b)) = (measure(whole.body), measure(made.body))
    assert_true(close(w, v, 1.0e-9))
    assert_true(close(b, a, 1.0e-8))
    // every face of the operand keeps its number, the band is that of one of the arcs
    let blends = made.faces.filter(f => f is Blend(..))
    assert_true(blends.length() >= 1)
    for f in blends {
      guard f is Blend(edge~, ..) else { continue }
      assert_true(Draft::hollow(arcs).edges[edge].nearest(p) < 10.0)
      assert_true(Draft::hollow(arcs).edges[edge].curve is Circle(..))
    }
    for f in made.faces {
      if f is Operand(i) {
        assert_true(i >= 0 && i < arcs.faces.length())
      }
    }
  }
}

///|
test "a straight piece in a higher degree is the same at every parameter" {
  let h = (x : Double, y : Double) => {
    let p : @geom.HPoint = { x, y, z: 0.0, w: 1.0, }
    p
  }
  let line = ([1.0, 1.0, 3.0, 3.0], [h(0.0, 5.0), h(8.0, 5.0)])
  let cubic = (Array::make(8, 0.0), Array::make(4, h(0.0, 0.0)))
  let (knots, net) = as_high_as(line, cubic)
  let c : @brep.Curve2 = RationalSpline(
    knots~,
    homogeneous=net.map(p => v3(p.x, p.y, p.w)),
  )
  for t in [1.0, 1.3, 2.0, 2.9, 3.0] {
    let (p, _) = pcurve_at(c, t)
    assert_true((p.x - 4.0 * (t - 1.0)).abs() < 1.0e-12)
    assert_true((p.y - 5.0).abs() < 1.0e-12)
  }
}

///|
test "a cavity as wide as the body touches its wall" {
  let up = v3(0.0, 0.0, 1.0)
  let box = @primitives.make_box(v3(0.0, 0.0, 0.0), v3(30.0, 24.0, 12.0)).brep
  for row in [(5.0, true), (5.1, false)] {
    let (x, touching) = row
    let cone = @primitives.make_cone(v3(x, 18.0, 4.0), up, 5.0, 1.0, 6.0).brep
    let draft = Draft::reading(combined(box, cone, Difference).0)
    let mut any = false
    for i, e in draft.edges {
      if e.curve is Circle(radius=5.0, ..) && draft.touches_another_shell(i) {
        any = true
      }
    }
    assert_eq(any, touching)
  }
}

///|
test "without the chain an arc goes on over the seam, not over a tool's vertex" {
  let up = v3(0.0, 0.0, 1.0)
  let post = @primitives.make_cylinder(v3(0.0, 0.0, 0.0), up, 5.0, 4.0).brep
  let p = v3(3.0, 4.0, 4.0)
  let picks = EdgePicks::at([p])
  // one vertex besides the seam's: blended all round
  let draft = Draft::hollow(post)
  guard place_of(draft.edges, e => {
      e.ends.0 == e.ends.1 &&
      (e.nearest(p) catch { _ => @double.infinity }) < 1.0e-5
    })
    is Some(k) else {
    fail("no rim")
  }
  let (t0, t1) = draft.edges[k].interval
  ignore(draft.split(k, t0 + 0.4 * (t1 - t0)))
  let one = draft.finish().body
  let whole = measure(chamfer(post, picks, 0.3, tangent_chain=false).body)
  let made = measure(chamfer(one, picks, 0.3, tangent_chain=false).body)
  assert_true(close(made.0, whole.0, 1.0e-9))
  // two of them: the app blends the arc between them, which isn't covered
  let two = rim_in_arcs(post, p)
  let refused = try chamfer(two, picks, 0.3, tangent_chain=false) catch {
    NotCovered(_) => true
    _ => false
  } noraise {
    _ => false
  }
  assert_true(refused)
}
