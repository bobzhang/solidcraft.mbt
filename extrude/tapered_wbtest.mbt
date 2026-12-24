///|
fn p2(x : Double, y : Double) -> Vec2 {
  { x, y, }
}

///|
fn drawn(points : Array[Vec2]) -> @values.Loop2 {
  let n = points.length()
  { segs: points.mapi((i, a) => Line(a~, b=points[(i + 1) % n])), }
}

///|
/// Every trim lies on its edge, on its face, and every edge ends at its vertices.
fn check_joined(body : Extruded) -> Unit raise {
  let brep = body.brep
  for face in brep.faces {
    for item in face.loops {
      guard item is Edges(edges~) else { fail("a loop of no edges") }
      for one in edges {
        let edge = brep.edges[one.edge]
        let on_curve = (t : Double) => {
          match (edge.curve, edge.nurbs) {
            (Line(start~, end~), _) => start + (end - start).scale(t)
            (_, Some(RationalSpline(knots~, homogeneous~))) =>
              Nurb::{ degree: 2, knots, points: homogeneous, rational: true, }.eval(
                t,
              )
            _ => @values.vec3_zero
          }
        }
        let on_trim = (t : Double) => {
          match one.pcurve {
            Spline(knots~, points~) => {
              let f = (t - knots[0]) / (knots[knots.length() - 1] - knots[0])
              p2(
                points[0].x + (points[1].x - points[0].x) * f,
                points[0].y + (points[1].y - points[0].y) * f,
              )
            }
            RationalSpline(knots~, homogeneous~) => {
              let at = Nurb::{
                degree: 2,
                knots,
                points: homogeneous.map(q => {
                  ({ x: q.x, y: q.y, z: 0.0, w: q.z, } : HPoint)
                }),
                rational: true,
              }.eval(t)
              p2(at.x, at.y)
            }
          }
        }
        let (a, b) = edge.interval
        for k in 0..<5 {
          let t = a + (b - a) * k.to_double() / 4.0
          let p = on_curve(t)
          match face.surface {
            Plane(origin~, u_axis~, v_axis~) => {
              let uv = on_trim(t)
              let s = origin + u_axis.scale(uv.x) + v_axis.scale(uv.y)
              assert_true(distance(s, p) < 1.0e-9)
              assert_true(
                uv.x >= -1.0e-9 &&
                uv.y >= -1.0e-9 &&
                uv.x <= face.domain.0.1 + 1.0e-9 &&
                uv.y <= face.domain.1.1 + 1.0e-9,
              )
            }
            Cone(frame~, radius_at_origin~, half_angle~) => {
              let r = p - frame.origin
              let z = r.dot(frame.x_axis.cross(frame.y_axis))
              let (x, y) = (r.dot(frame.x_axis), r.dot(frame.y_axis))
              let wide = radius_at_origin + z * @det.tan(half_angle)
              assert_true(((x * x + y * y).sqrt() - wide).abs() < 1.0e-9)
            }
            _ => fail("a wall neither flat nor a cone")
          }
        }
        assert_true(
          distance(on_curve(a), brep.vertices[edge.vertices.0].point) < 1.0e-9,
        )
        assert_true(
          distance(on_curve(b), brep.vertices[edge.vertices.1].point) < 1.0e-9,
        )
      }
    }
  }
  brep.validate_built()
}

///|
test "a leaning box" {
  let region : Region2 = {
    outer: drawn([p2(0, 0), p2(100, 0), p2(100, 70), p2(0, 70)]),
    holes: [drawn([p2(20, 20), p2(20, 40), p2(50, 40), p2(50, 20)])],
  }
  let slope = @det.tan(5.0 * (PI / 180.0))
  guard extrude_tapered(@values.plane_xy, region, 0.0, 10.0, slope)
    is Some(made) else {
    fail("not made")
  }
  check_joined(made)
  // The outline grows, the hole shrinks: material leans out on every side.
  let xs = made.brep.vertices.map(v => v.point.x)
  assert_eq(xs.length(), 16)
  let far = 100.0 + 10.0 * slope
  assert_true(xs.any(x => (x - far).abs() < 1.0e-12))
  assert_true(xs.any(x => (x - (20.0 + 10.0 * slope)).abs() < 1.0e-12))
}

///|
test "a leaning plate with round corners and a round hole" {
  let quarter = PI / 2.0
  let arc = (x, y, start) => {
    @values.Seg2::Arc(center=p2(x, y), radius=2.0, start~, sweep=quarter)
  }
  let region : Region2 = {
    outer: {
      segs: [
        Line(a=p2(2, 0), b=p2(18, 0)),
        arc(18.0, 2.0, -quarter),
        Line(a=p2(20, 2), b=p2(20, 8)),
        arc(18.0, 8.0, 0.0),
        Line(a=p2(18, 10), b=p2(2, 10)),
        arc(2.0, 8.0, quarter),
        Line(a=p2(0, 8), b=p2(0, 2)),
        arc(2.0, 2.0, PI),
      ],
    },
    holes: [
      { segs: [Arc(center=p2(10, 5), radius=3.0, start=0.0, sweep=-2.0 * PI)], },
    ],
  }
  for
    sweep in [
      (0.0, 5.0, 0.1),
      (0.0, 5.0, -0.1),
      (-5.0, 0.0, 0.1),
      (-4.0, 3.0, 0.2),
    ] {
    let (lo, hi, slope) = sweep
    guard extrude_tapered(@values.plane_xy, region, lo, hi, slope) is Some(made) else {
      fail("not made")
    }
    check_joined(made)
  }
  // The corners would be gone.
  assert_true(extrude_tapered(@values.plane_xy, region, 0.0, 5.0, -0.5) is None)
}

///|
/// The volume and area the web app 0.70.0 gives for a leaning region.
fn as_the_app(
  region : Region2,
  sweep : (Double, Double, Double),
  volume : Double,
  counts : (Int32, Int32, Int32),
) -> Unit raise {
  let (lo, hi, slope) = sweep
  guard extrude_tapered(@values.plane_xy, region, lo, hi, slope) is Some(made) else {
    fail("not made")
  }
  let brep = made.brep
  brep.validate_built()
  assert_eq(
    (brep.faces.length(), brep.edges.length(), brep.vertices.length()),
    counts,
  )
  // Of the flat ones the volume follows from the corners.
  if brep.faces.all(f => f.surface is Plane(..)) {
    let mut six = 0.0
    for face in brep.faces {
      for l in face.loops {
        guard l is Edges(edges~) else { continue }
        let at = edges.map(u => {
          let (from, to) = brep.edges[u.edge].vertices
          brep.vertices[if u.forward { from } else { to }].point
        })
        for k in 1..<(at.length() - 1) {
          six += at[0].dot(at[k].cross(at[k + 1]))
        }
      }
    }
    assert_true(
      (six / 6.0 - volume).abs() < 1.0e-9 * volume,
      msg="\{six / 6.0}",
    )
  }
}

///|
/// A plate with a notch in one side.
let notched : Region2 = {
  outer: drawn([
    p2(0, 0),
    p2(10, 0),
    p2(10, 4),
    p2(6, 4),
    p2(5, 1),
    p2(4, 4),
    p2(0, 4),
  ]),
  holes: [],
}

///|
test "sides that run out on the way" {
  as_the_app(
    notched,
    (0.0, 1.0, @det.tan(-PI / 4.0)),
    22.4957250717,
    (10, 24, 16),
  )
  as_the_app(
    notched,
    (0.0, 1.0, @det.tan(PI / 4.0)),
    53.9761171402,
    (9, 21, 14),
  )
}

///|
test "an arc that meets its chord at a corner" {
  let half : Region2 = {
    outer: {
      segs: [
        Line(a=p2(-8, 0), b=p2(8, 0)),
        Arc(center=p2(0, 0), radius=8.0, start=0.0, sweep=PI),
      ],
    },
    holes: [],
  }
  for degrees in [-20.0, 20.0] {
    as_the_app(half, (0.0, 3.0, @det.tan(degrees * PI / 180.0)), 0.0, (4, 6, 4))
  }
}

///|
test "corners that arcs would close" {
  let square : Region2 = {
    outer: drawn([p2(0, 0), p2(4, 0), p2(4, 4), p2(0, 4)]),
    holes: [],
  }
  assert_true(
    extrude_tapered(@values.plane_xy, square, 0.0, 1.0, 0.1, corners=Round)
    is None,
  )
}
