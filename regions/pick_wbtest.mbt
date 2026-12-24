// Ported from the unit tests of `crates/sketch/src/profiles.rs`: the profile under a point,
// from boxes and loops sampled once.

///|
fn region_contains(r : @values.Region2, p : @values.Vec2) -> Bool {
  @profile.Region2Geom::contains(r, p)
}

///|
/// The profile under a point, from each profile's box and loops sampled once, is the one
/// testing every region afresh found (the code before), over a sketch of circles in a
/// plate, lines through them and arcs; asked twice, so the second answers from the samples.
/// The original also has the text "B8" in it: here two boxes with round counters.
test "profile_at_point_from_the_sampled_loops_matches_the_regions" {
  let sk = @sketch.Sketch::new()
  rectangle(sk, -5.0, -5.0, 105.0, 85.0)
  for x in [10.0, 22.0] {
    rectangle(sk, x, 62.0, x + 9.0, 74.0)
    ignore(sk.add_circle(v(x + 4.5, 65.0), 2.0))
    ignore(sk.add_circle(v(x + 4.5, 71.0), 2.0))
  }
  for i in 0..<8 {
    for j in 0..<5 {
      ignore(
        sk.add_circle(
          v(8.0 + 12.0 * i.to_double(), 6.0 + 11.0 * j.to_double()),
          4.0,
        ),
      )
    }
  }
  for j in 0..<3 {
    let y = 6.0 + 22.0 * j.to_double()
    ignore(sk.add_line(v(-5.0, y), v(105.0, y)))
  }
  ignore(sk.add_arc(v(80.0, 70.0), v(90.0, 70.0), v(70.0, 70.0)))
  ignore(sk.add_line(v(70.0, 70.0), v(90.0, 70.0)))
  let profiles = find_profiles(sk)
  assert_true(profiles.length() > 60)
  let mut found = 0
  for _ in 0..<2 {
    for j in 0..<=91 {
      for i in 0..<=127 {
        let p = v(
          -10.0 + 120.0 * i.to_double() / 127.0,
          -10.0 + 100.0 * j.to_double() / 91.0,
        )
        let mut want : Int32? = None
        for k, q in profiles {
          let inside = region_contains(q.region, p)
          assert_eq(q.contains(p), inside)
          if inside &&
            (
              want is None ||
              (want is Some(w) && total_cmp(q.area, profiles[w].area) < 0)
            ) {
            want = Some(k)
          }
        }
        assert_eq(profile_at_point(profiles, p), want)
        if want is Some(_) {
          found += 1
        }
      }
    }
  }
  assert_true(found > 15_000)
}

///|
/// The box test before sampling, and the outline sampled once, answer exactly what testing
/// every loop's polyline answers (`Region2Geom::contains`), on regions of every segment kind:
/// a grid over and around each, points a hair outside its box and its own polyline corners.
test "outline_and_hull_box_answer_as_the_polylines" {
  let square = (x : Double, y : Double, size : Double) => {
    rect_loop(x, y, x + size, y + size)
  }
  let in_loop = (l : @values.Loop2, p : @values.Vec2) => {
    l.polyline(CONTAINS_TOL).contains(p)
  }
  let old = (r : @values.Region2, p : @values.Vec2) => {
    in_loop(r.outer, p) && !r.holes.any(h => in_loop(h, p))
  }
  let (a, b, c, d) = (v(0.0, 0.0), v(30.0, 0.0), v(30.0, 20.0), v(0.0, 20.0))
  let curvy : @values.Loop2 = {
    segs: [
      Cubic(p0=a, p1=v(10.0, -8.0), p2=v(20.0, 8.0), p3=b),
      Conic(a=b, apex=v(40.0, 10.0), b=c, w=0.7),
      Bezier([c, v(22.0, 30.0), v(15.0, 12.0), v(8.0, 30.0), d]),
      Arc(center=v(0.0, 10.0), radius=10.0, start=PI / 2.0, sweep=PI),
    ],
  }
  let holes = Array::makei(5, k => {
    @values.Loop2::circle(v(4.0 + 5.0 * k.to_double(), 8.0), 1.5).reversed()
  })
  holes.push(square(10.0, 13.0, 4.0).reversed())
  let regions : Array[@values.Region2] = [
    { outer: curvy, holes, },
    {
      outer: @values.Loop2::circle(v(-3.0, 2.0), 7.5),
      holes: [@values.Loop2::circle(v(-3.0, 2.0), 3.0).reversed()],
    },
    solid({ segs: [Conic(a~, apex=v(5.0, 9.0), b~, w=-0.4), Line(a=b, b=a)], }),
    solid(square(1.0e6, -1.0e6, 1.0e-3)),
    solid({ segs: [], }),
  ]
  // A negative weight leaves the control triangle.
  assert_true(hull_box(regions[2].outer) is None)
  let mut inside = 0
  for r in regions {
    let outline = RegionOutline::new(r)
    let hull_of = hull_box(r.outer)
    let around = hull_of.unwrap_or({
      min: @values.vec2_zero,
      max: @values.vec2_zero,
    })
    let lo = around.min - v(5.0, 5.0)
    let hi = around.max + v(5.0, 5.0)
    let points = []
    for j in 0..<=97 {
      for i in 0..<=113 {
        points.push(
          v(
            lo.x + (hi.x - lo.x) * i.to_double() / 113.0,
            lo.y + (hi.y - lo.y) * j.to_double() / 97.0,
          ),
        )
      }
    }
    for l in r.loops() {
      let ring = l.polyline(CONTAINS_TOL)
      let bounds = hull(ring.items)
      let middle = (bounds.min + bounds.max).scale(0.5)
      for e in [0.0, 1.0e-12, 1.0e-6] {
        points.append([
          v(bounds.min.x - e, middle.y),
          v(bounds.max.x + e, middle.y),
          v(middle.x, bounds.min.y - e),
          v(middle.x, bounds.max.y + e),
        ])
      }
      points.append(ring.items)
    }
    points.append([
      v(@double.not_a_number, 1.0),
      v(1.0, @double.not_a_number),
      v(@double.infinity, 1.0),
      v(-@double.infinity, 1.0),
    ])
    for p in points {
      let want = old(r, p)
      assert_eq(region_contains(r, p), want)
      assert_eq(outline.contains(p), want)
      if hull_of is Some(h) && clearly_excludes(h, p) {
        assert_true(!want)
      }
      if want {
        inside += 1
      }
    }
  }
  assert_true(inside > 3000)
}
