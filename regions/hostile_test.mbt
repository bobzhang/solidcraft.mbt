// Not from the original: sketches changed behind the adders' checks, with points that are not
// finite or huge, indices past the end, and curves of no size, are searched without a panic.

///|
fn hostile_sketch() -> @sketch.Sketch raise {
  let sk = @sketch.Sketch::new()
  ignore(polygon(sk, box_of(0.0, 0.0, 10.0, 10.0)))
  ignore(sk.add_circle(v(5.0, 5.0), 3.0))
  ignore(sk.add_arc(v(5.0, 5.0), v(9.0, 5.0), v(5.0, 9.0)))
  let p = (x, y) => sk.add_point(v(x, y))
  ignore(
    sk.add_curve(
      @sketch.CurveKind::spline(
        [p(-1.0, 2.0), p(3.0, 12.0), p(8.0, -4.0), p(11.0, 6.0)],
        control=true,
        degree=3,
      ),
    ),
  )
  ignore(
    sk.add_curve(
      @sketch.CurveKind::spline(
        [p(-1.0, 3.0), p(4.0, 6.0), p(11.0, 2.0)],
        control=false,
        degree=3,
      ),
    ),
  )
  ignore(sk.add_curve(Ellipse(c=p(4.0, 4.0), m=p(9.0, 4.0), r=2.0)))
  ignore(
    sk.add_curve(
      Conic(a=p(0.0, 7.0), b=p(10.0, 7.0), apex=p(5.0, 12.0), rho=0.4),
    ),
  )
  sk
}

///|
fn use_every_search(sk : @sketch.Sketch) -> Unit {
  let ps = @regions.find_profiles(sk)
  ignore(@regions.enclosed_gaps(sk, ps))
  ignore(@regions.crossing_loops(sk))
  let regions = ps.map(p => p.region)
  ignore(
    @regions.with_slivers_between(regions, @regions.merge_regions(regions)),
  )
  ignore(@regions.profile_at_point(ps, v(5.0, 5.0)))
  ignore(@regions.nearest_curve_intersection(sk, v(5.0, 5.0), 3.0))
  for ci, c in sk.curves {
    ignore(
      @regions.intersect_curve_with_line(
        sk,
        ci,
        v(0.0, 5.0),
        v(1.0, 0.1),
        v(5.0, 5.0),
        20.0,
      ),
    )
    ignore(
      @regions.find_tangent_drag(
        sk,
        c.id,
        v(5.0, 5.0),
        v(0.1, 0.1),
        [],
        curve_tol=5.0,
        cursor_tol=20.0,
      ),
    )
  }
  ignore(@regions.infer_line_direction(sk, v(0.0, 0.0), v(5.0, 5.0), 1.0))
  ignore(@regions.infer_line_extension(sk, v(0.0, 0.0), v(5.0, 5.0), 1.0))
}

///|
test "hostile_sketches_never_panic" {
  let inf = @double.infinity
  let bad = [
    v(@double.not_a_number, 0.0),
    v(inf, -inf),
    v(1.0e300, 1.0e300),
    v(1.0e9, -1.0e9),
    v(1.0e-320, 0.0),
    v(0.0, 0.0),
  ]
  let count = hostile_sketch().points.length()
  for i in 1..<count {
    for at in bad {
      let sk = hostile_sketch()
      sk.points[i].pos = at
      use_every_search(sk)
    }
  }
  for n in [-1, 1000, 0] {
    let kinds : Array[@sketch.CurveKind] = [
      Line(a=n, b=1),
      Line(a=n, b=n),
      Circle(c=n, r=inf),
      Circle(c=1, r=@double.not_a_number),
      Circle(c=1, r=-1.0),
      Circle(c=1, r=0.0),
      Arc(c=n, a=1, b=n),
      Ellipse(c=1, m=n, r=0.0),
      @sketch.CurveKind::spline([], control=true, degree=3),
      @sketch.CurveKind::spline([1, n, 2], control=true, degree=0),
      @sketch.CurveKind::spline([1, 1, 1, 1], control=false, degree=3),
      Conic(a=1, b=2, apex=n, rho=5.0),
    ]
    for kind in kinds {
      let sk = hostile_sketch()
      sk.curves[4].kind = kind
      use_every_search(sk)
    }
  }
}
