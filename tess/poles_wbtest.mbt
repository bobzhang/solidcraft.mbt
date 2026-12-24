// The bodies of `solidcore-tess/tests/pole_faces/mod.rs` (faces with a pole of higher order,
// where S_u × S_v and its first-order limit vanish), and what of `tests/pole.rs` applies. The
// original takes the exact limit normal there (to 1e-12); this port the normal a millionth of
// the way into the face, which these tests hold only to a thousandth of a radian.

///|
/// The bodies' scale (mm).
const POLE_SCALE : Double = 10.0

///|
/// The quarter circle's rational quadratic weight in the middle: cos 45°.
const MID : Double = 0.7071067811865476

///|
/// A curve in space, its ends' vertices, and its uses: the face, whether forward, and its
/// ends in that face's (u, v).
priv struct PoleEdge {
  curve : @brep.Curve
  vertices : (Int32, Int32)
}

///|
/// An open shell of the faces `surfaces`, each with a loop of (edge, forward, from, to).
fn pole_body(
  surfaces : Array[@brep.Surface],
  loops : Array[Array[(Int32, Bool, (Double, Double), (Double, Double))]],
  edges : Array[PoleEdge],
  vertices : Array[@values.Vec3],
) -> @brep.Brep {
  let edges = edges.map(e => @brep.Edge::{
    curve: e.curve,
    nurbs: None,
    interval: (0.0, 1.0),
    vertices: e.vertices,
    tolerance: 1.0e-7,
    uses: [],
  })
  let faces = surfaces.mapi((face, surface) => {
    let uses = loops[face].mapi((position, use_) => {
      let (edge, forward, from, to) = use_
      edges[edge].uses.push({ face, loop_: 0, position, upper: !forward, })
      @brep.OrientedEdge::{
        edge,
        forward,
        pcurve: Spline(knots=[0.0, 0.0, 1.0, 1.0], points=points([from, to])),
      }
    })
    @brep.Face::{
      surface,
      nurbs: None,
      domain: ((0.0, 1.0), (0.0, 1.0)),
      loops: [Edges(edges=uses)],
    }
  })
  {
    version: @brep.VERSION,
    tolerance: 1.0e-6,
    regions: [{ shells: [0], void_: false, }],
    shells: [
      Faces(
        faces=faces.mapi((face, _) => @brep.OrientedFace::{
          face,
          forward: true,
        }),
        wires=[],
      ),
    ],
    faces,
    edges,
    vertices: vertices.map(point => @brep.Vertex::{ point, tolerance: 1.0e-7, }),
  }
}

///|
/// The corners and tangent corners of the unit circle from angle 0, with their weights in z.
fn circle_control(k : Int32) -> @values.Vec3 {
  [
    v3(1.0, 0.0, 1.0),
    v3(1.0, 1.0, MID),
    v3(0.0, 1.0, 1.0),
    v3(-1.0, 1.0, MID),
    v3(-1.0, 0.0, 1.0),
    v3(-1.0, -1.0, MID),
    v3(0.0, -1.0, 1.0),
    v3(1.0, -1.0, MID),
  ][k % 8]
}

///|
let quadratic : Array[Double] = [0.0, 0.0, 0.0, 1.0, 1.0, 1.0]

///|
/// The profile `ctrl` (x and z of its points) turned over the arc's control points
/// `from..=from + n`.
fn turned_profile(
  ctrl : Array[(Double, Double)],
  v_knots : Array[Double],
  from : Int32,
  n : Int32,
) -> @brep.Surface {
  RationalSpline(
    u_knots=quadratic,
    v_knots~,
    homogeneous=ctrl.map(p => {
      Array::makei(n + 1, k => {
        let a = circle_control(from + k)
        @geom.HPoint::{
          x: a.z * p.0 * a.x,
          y: a.z * p.0 * a.y,
          z: a.z * p.1,
          w: a.z,
        }
      })
    }),
  )
}

///|
/// The profile at the corner `k` of the turn, from the apex to the rim's vertex `to`.
fn meridian(ctrl : Array[(Double, Double)], k : Int32, to : Int32) -> PoleEdge {
  let a = circle_control(k)
  {
    curve: Spline(
      knots=quadratic,
      points=ctrl.map(p => v3(p.0 * a.x, p.0 * a.y, p.1)),
    ),
    vertices: (0, to),
  }
}

///|
/// The rim from the corner `from` over whole quarters, on `knots`.
fn rim(
  knots : Array[Double],
  from : Int32,
  n : Int32,
  vertices : (Int32, Int32),
) -> PoleEdge {
  {
    curve: RationalSpline(
      knots~,
      homogeneous=Array::makei(n + 1, k => {
        let a = circle_control(from + k)
        let r = a.z * POLE_SCALE
        @geom.HPoint::{ x: r * a.x, y: r * a.y, z: r, w: a.z, }
      }),
    ),
    vertices,
  }
}

///|
/// The profile turned over [0, π/2] and [π/2, π], a face each.
fn revolution(ctrl : Array[(Double, Double)]) -> @brep.Brep {
  let (o, a, b, c) = ((0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0))
  let l = POLE_SCALE
  pole_body(
    [
      turned_profile(ctrl, quadratic, 0, 2),
      turned_profile(ctrl, quadratic, 2, 2),
    ],
    [
      [(0, true, o, a), (1, true, a, b), (2, false, c, b)],
      [(2, true, o, a), (3, true, a, b), (4, false, c, b)],
    ],
    [
      meridian(ctrl, 0, 1),
      rim(quadratic, 0, 2, (1, 2)),
      meridian(ctrl, 2, 2),
      rim(quadratic, 2, 2, (2, 3)),
      meridian(ctrl, 4, 3),
    ],
    [v3(0.0, 0.0, 0.0), v3(l, 0.0, l), v3(0.0, l, l), v3(-l, 0.0, l)],
  )
}

///|
/// The 45° cone r = z, parameterised so its apex is of third order.
let cone_profile : Array[(Double, Double)] = [
  (0.0, 0.0),
  (0.0, 0.0),
  (POLE_SCALE, POLE_SCALE),
]

///|
/// The cone on one spline closed along v, in two half faces, the first across the interval's
/// end.
fn closed_cone() -> @brep.Brep {
  let l = POLE_SCALE
  let turn = [0.0, 0.0, 0.0, 0.25, 0.25, 0.5, 0.5, 0.75, 0.75, 1.0, 1.0, 1.0]
  let surface = turned_profile(cone_profile, turn, 0, 8)
  pole_body(
    [surface, surface],
    [
      [
        (0, true, (0.0, 0.75), (1.0, 0.75)),
        (1, true, (1.0, 0.75), (1.0, 1.0)),
        (2, true, (1.0, 0.0), (1.0, 0.25)),
        (3, false, (0.0, 0.25), (1.0, 0.25)),
      ],
      [
        (3, true, (0.0, 0.25), (1.0, 0.25)),
        (4, true, (1.0, 0.25), (1.0, 0.75)),
        (0, false, (0.0, 0.75), (1.0, 0.75)),
      ],
    ],
    [
      meridian(cone_profile, 6, 1),
      rim(quadratic, 6, 2, (1, 2)),
      rim(quadratic, 0, 2, (2, 3)),
      meridian(cone_profile, 2, 3),
      rim([0.0, 0.0, 0.0, 0.5, 0.5, 1.0, 1.0, 1.0], 2, 4, (3, 1)),
    ],
    [v3(0.0, 0.0, 0.0), v3(0.0, -l, l), v3(l, 0.0, l), v3(0.0, l, l)],
  )
}

///|
/// The original's display tolerance for these bodies.
fn pole_spec() -> Spec {
  display_chord(DisplayQuality::Normal.chord(POLE_SCALE * 3.0.sqrt()))
}

///|
/// How many triangles meet the apex, and the farthest any of their normals there is from the
/// exact limit: `radial` along the outward radius midway between the other corners and `up`
/// along z.
fn apex_normals(m : BodyMesh, radial : Double, up : Double) -> (Int32, Double) {
  let mut count = 0
  let mut worst = 0.0
  for i, t in m.triangles {
    let corners = [t.0, t.1, t.2].map(k => m.positions[k])
    for k, p in corners {
      if p.len() > 1.0e-12 {
        continue
      }
      let mut mid = @values.vec3_zero
      for q in corners {
        let r = v3(q.x, q.y, 0.0)
        if r.normalized() is Some(r) {
          mid = mid + r
        }
      }
      guard mid.normalized() is Some(r) else { continue }
      let want = r.scale(radial) + v3(0.0, 0.0, up)
      count += 1
      worst = worst.fmax(m.normals[3 * i + k].dist(want))
    }
  }
  (count, worst)
}

///|
/// The cone whose apex is of third order (both first derivatives vanish there) is planned like
/// the other faces, 560 triangles a quarter, and meshed whole.
test "the_cone_apex_of_third_order_is_meshed_on_its_560_triangles" {
  let b = revolution(cone_profile)
  b.validate()
  let m = tessellate(b, pole_spec())
  for face in 0..<2 {
    assert_eq(m.face_of_triangle.filter(f => f == face).length(), 560)
  }
}

///|
/// The limits at the apex of the cone and of the profile r = z² / L, on two quarters and, for
/// the cone, across a closed spline's end.
test "normals at a pole of higher order are its limits" {
  let tangent = [(0.0, 0.0), (0.0, 0.5 * POLE_SCALE), (POLE_SCALE, POLE_SCALE)]
  // Midway between a triangle's corners in the turn's parameter isn't midway in its angle, so
  // the limit is of a nearby meridian: the angle between them, not the step, bounds this.
  for
    item in [
      (revolution(tangent), -1.0, 0.0),
      (revolution(cone_profile), -MID, MID),
      (closed_cone(), -MID, MID),
    ] {
    let (b, radial, up) = item
    b.validate()
    let m = tessellate(b, pole_spec())
    assert_true(check_mesh(m).shaded)
    let (count, worst) = apex_normals(m, radial, up)
    assert_true(count > 0)
    assert_true(worst < 1.0e-3)
  }
}

///|
/// An ordinary cone (#24803): every triangle at the apex has its own normal, the cone's midway
/// between the triangle's other corners. (The original's `a_cone_apex_has_the_limit_normal_…`, on the app's cone, whose other corners carry the exact normals.)
test "a cone's apex has the normal of each of its triangles" {
  let mut packed = ""
  for s in samples {
    if s.name == "own2_p_cone" {
      packed = s.packed
    }
  }
  let b = record(packed)
  let mut cone = 0
  while !(b.faces[cone].surface is Cone(..)) {
    cone += 1
  }
  guard! b.faces[cone].surface is Cone(frame~, radius_at_origin~, half_angle~)
  let axis = frame.x_axis.cross(frame.y_axis)
  let apex = frame.origin - axis.scale(radius_at_origin / @det.tan(half_angle))
  let m = tessellate(b, Display(Normal))
  let mut count = 0
  for i, t in m.triangles {
    let ps = [t.0, t.1, t.2].map(k => m.positions[k])
    for k in 0..<3 {
      if m.face_of_triangle[i] != cone || ps[k].dist(apex) > 1.0e-9 {
        continue
      }
      let others = m.normals[3 * i + (k + 1) % 3] +
        m.normals[3 * i + (k + 2) % 3]
      let off = m.normals[3 * i + k].dist(others.normalized().unwrap())
      assert_true(off < 0.5 * PI / 180.0)
      count += 1
    }
  }
  assert_true(count > 8)
}

///|
test "a small patch is a pole where a line of it is shorter than the reach" {
  // 4 × 3 control points; the side v = 0 is a millionth of a millimetre long, no single point.
  let rows = Array::makei(4, i => {
    Array::makei(3, j => {
      let wide = if j == 0 { 1.0e-6 } else { 5.0 * j.to_double() }
      @geom.HPoint::{
        x: wide * i.to_double() / 3.0,
        y: j.to_double(),
        z: 0.0,
        w: 1.0,
      }
    })
  })
  let cubic = [0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 1.0]
  let s = EvalSurface::Nurbs(NurbsForm::of(cubic, quadratic, rows).unwrap())
  assert_true(s.pole({ x: 0.3, y: 0.0, }, 0, 1.0e-5))
  assert_false(s.pole({ x: 0.3, y: 0.0, }, 0, 1.0e-7))
  assert_false(s.pole({ x: 0.3, y: 0.0, }, 1, 1.0e-5))
  assert_false(s.pole({ x: 0.3, y: 0.5, }, 0, 1.0e-5))
}
