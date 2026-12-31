// The sheets that a Form's patches make: the whole patch as one face, on a plane when it is flat,
// and in charts of its own where a corner has both its sides in one line. Ported from
// `crates/kernel-solidcore/src/tspline.rs`, `surfaces.rs` (`tensor_sheet`), `fill/rechart.rs` and
// from `solidcore/crates/solidcore-kernel/src/eval/planar_tensor.rs`, `geom/form_fill/rechart.rs`.

///|
extend @values.Vec3 with @geom.Vec3Geom::{
  cross,
  dist,
  dist_to_segment,
  dot,
  length,
  normalized,
}

///|
/// A side of a face: its curve, the corners it joins, its trim, and which way the loop takes it.
priv struct Side {
  curve : @brep.Curve
  interval : (Double, Double)
  ends : (Int32, Int32)
  forward : Bool
  trim : (@values.Vec2, @values.Vec2)
}

///|
/// A body with one open face with one boundary.
fn one_face(
  surface : @brep.Surface,
  domain : ((Double, Double), (Double, Double)),
  corners : Array[@values.Vec3],
  tolerance : Double,
  sides : Array[Side],
) -> @brep.Brep {
  face_of(surface, domain, corners, tolerance, [sides])
}

///|
/// A body with one open face.
fn face_of(
  surface : @brep.Surface,
  domain : ((Double, Double), (Double, Double)),
  corners : Array[@values.Vec3],
  tolerance : Double,
  boundaries : Array[Array[Side]],
) -> @brep.Brep {
  let edges : Array[@brep.Edge] = []
  let loops = boundaries.mapi((loop_, sides) => {
    (
      Edges(
        edges=sides.mapi((position, s) => {
          let edge = edges.length()
          edges.push({
            curve: s.curve,
            nurbs: None,
            interval: s.interval,
            vertices: s.ends,
            tolerance,
            uses: [{ face: 0, loop_, position, upper: !s.forward, }],
          })
          let (a, b) = s.interval
          (
            {
              edge,
              forward: s.forward,
              pcurve: Spline(knots=[a, a, b, b], points=[s.trim.0, s.trim.1]),
            } : @brep.OrientedEdge)
        }),
      ) : @brep.Loop)
  })
  {
    version: @brep.VERSION,
    tolerance,
    regions: [{ shells: [0], void_: false, }],
    shells: [Faces(faces=[{ face: 0, forward: true, }], wires=[])],
    faces: [{ surface, nurbs: None, domain, loops, }],
    edges,
    vertices: corners.map(point => ({ point, tolerance, } : @brep.Vertex)),
  }
}

///|
fn plain(points : ArrayView[@geom.HPoint]) -> Bool {
  points.all(p => p.w == 1.0)
}

///|
fn curve_of(knots : Array[Double], points : Array[@geom.HPoint]) -> @brep.Curve {
  if plain(points) {
    Spline(knots~, points=points.map(p => p.xyz()))
  } else {
    RationalSpline(knots~, homogeneous=points)
  }
}

///|
fn surface_of(patch : @nurbs.NurbsSurface) -> @brep.Surface {
  let (nu, nv) = patch.count()
  let (u, v) = patch.knots()
  let u_knots = u.to_owned()
  let v_knots = v.to_owned()
  if plain(patch.homogeneous()) {
    Spline(
      u_knots~,
      v_knots~,
      points=Array::makei(nu, i => {
        Array::makei(nv, j => patch.point(i, j).xyz())
      }),
    )
  } else {
    RationalSpline(
      u_knots~,
      v_knots~,
      homogeneous=Array::makei(nu, i => Array::makei(nv, j => patch.point(i, j))),
    )
  }
}

///|
/// The whole of a patch, with its four sides as edges.
fn tensor_sheet(
  patch : @nurbs.NurbsSurface,
) -> @brep.Brep raise @forms.FormError {
  let (nu, nv) = patch.count()
  let (ku, kv) = patch.knots()
  let ((u0, u1), (v0, v1)) = patch.domain()
  let corners = []
  let mut low = @values.vec3(
    @double.infinity, @double.infinity, @double.infinity,
  )
  let mut high = low.scale(-1.0)
  for at in [(0, 0), (nu - 1, 0), (nu - 1, nv - 1), (0, nv - 1)] {
    guard patch.point(at.0, at.1).project() is Some(p) else {
      no("a corner of the surface has no position")
    }
    low = @values.vec3(
      @cmp.minimum(low.x, p.x),
      @cmp.minimum(low.y, p.y),
      @cmp.minimum(low.z, p.z),
    )
    high = @values.vec3(
      @cmp.maximum(high.x, p.x),
      @cmp.maximum(high.y, p.y),
      @cmp.maximum(high.z, p.z),
    )
    corners.push(p)
  }
  // A millionth of its size, at least the working tolerance.
  let tolerance = @cmp.maximum(low.dist(high) * 1.0e-6, 1.0e-5)
  let side = (
    along_u : Bool,
    line : Int32,
    ends : (Int32, Int32),
    a : (Double, Double),
    b : (Double, Double),
    forward : Bool,
  ) => {
    (
      {
        curve: curve_of(
          if along_u {
            ku.to_owned()
          } else {
            kv.to_owned()
          },
          if along_u {
            Array::makei(nu, i => patch.point(i, line))
          } else {
            Array::makei(nv, j => patch.point(line, j))
          },
        ),
        interval: if along_u {
          (u0, u1)
        } else {
          (v0, v1)
        },
        ends,
        forward,
        trim: (@values.vec2(a.0, a.1), @values.vec2(b.0, b.1)),
      } : Side)
  }
  one_face(surface_of(patch), patch.domain(), corners, tolerance, [
    side(true, 0, (0, 1), (u0, v0), (u1, v0), true),
    side(false, nu - 1, (1, 2), (u1, v0), (u1, v1), true),
    side(true, nv - 1, (3, 2), (u0, v1), (u1, v1), false),
    side(false, 0, (0, 3), (u0, v0), (u0, v1), false),
  ])
}

///|
/// The plane that a patch lies in: every point of its net is within rounding of it.
fn plane_of(
  patch : @nurbs.NurbsSurface,
) -> (@values.Vec3, @values.Vec3, @values.Vec3)? {
  let ((u0, u1), (v0, v1)) = patch.domain()
  guard patch.derivs(((u0 + u1) * 0.5, (v0 + v1) * 0.5))
    is Some((origin, du, dv)) else {
    return None
  }
  guard du.normalized() is Some(u) && dv.normalized() is Some(v) else {
    return None
  }
  guard u.cross(v).normalized() is Some(normal) else { return None }
  guard patch.point(0, 0).project() is Some(anchor) else { return None }
  let mut size = 0.0
  let mut off = (origin - anchor).dot(normal).abs()
  for p in patch.homogeneous() {
    guard p.w > 0.0 && p.project() is Some(p) else { return None }
    let from = p - anchor
    size = @cmp.maximum(size, from.length())
    off = @cmp.maximum(off, from.dot(normal).abs())
  }
  if size.is_finite() && off <= 64.0 * 2.220446049250313e-16 * size {
    Some((origin, u, normal.cross(u)))
  } else {
    None
  }
}

///|
/// A spline in the coordinates of a plane, with its own parameter.
fn on_plane_curve(
  curve : @brep.Curve,
  plane : (@values.Vec3, @values.Vec3, @values.Vec3),
) -> @brep.Curve2? {
  let (origin, u, v) = plane
  match curve {
    Spline(knots~, points~) =>
      Some(
        Spline(
          knots~,
          points=points.map(p => {
            let d = p - origin
            @values.vec2(d.dot(u), d.dot(v))
          }),
        ),
      )
    RationalSpline(knots~, homogeneous~) =>
      Some(
        RationalSpline(
          knots~,
          homogeneous=homogeneous.map(p => {
            let d = p.xyz() - origin.scale(p.w)
            @values.vec3(d.dot(u), d.dot(v), p.w)
          }),
        ),
      )
    _ => None
  }
}

///|
/// The face of `sheet` on the plane that its patch lies in, its trims the edges themselves.
fn on_plane(
  sheet : @brep.Brep,
  plane : (@values.Vec3, @values.Vec3, @values.Vec3),
) -> @brep.Brep raise @forms.FormError {
  let mut low = (@double.infinity, @double.infinity)
  let mut high = (@double.neg_infinity, @double.neg_infinity)
  let add = (x : Double, y : Double) => {
    low = (@cmp.minimum(low.0, x), @cmp.minimum(low.1, y))
    high = (@cmp.maximum(high.0, x), @cmp.maximum(high.1, y))
  }
  let face = sheet.faces[0]
  let loops = []
  for l in face.loops {
    guard l is Edges(edges~) else { no("a patch without edges") }
    loops.push(
      (
        Edges(
          edges=edges.map(e => {
            let pcurve = match
              on_plane_curve(sheet.edges[e.edge].curve, plane) {
              Some(p) => p
              None => e.pcurve
            }
            match pcurve {
              Spline(points~, ..) => points.each(p => add(p.x, p.y))
              RationalSpline(homogeneous~, ..) =>
                homogeneous.each(p => add(p.x / p.z, p.y / p.z))
            }
            { ..e, pcurve, }
          }),
        ) : @brep.Loop),
    )
  }
  if !(low.0 < high.0 && low.1 < high.1) {
    no("a flat patch without an area")
  }
  let surface : @brep.Surface = Plane(
    origin=plane.0,
    u_axis=plane.1,
    v_axis=plane.2,
  )
  {
    ..sheet,
    faces: [
      {
        surface,
        nurbs: None,
        domain: ((low.0, high.0), (low.1, high.1)),
        loops,
      },
    ],
  }
}

///|
/// The first corner of (0, 0), (1, 0), (1, 1) and (0, 1) where both sides run in one line, within
/// half a degree.
fn singular_corner(patch : @nurbs.NurbsSurface) -> Int32? {
  let ((u0, u1), (v0, v1)) = patch.domain()
  let least = @det.sin(0.008726646259971648)
  for i, at in [(u0, v0), (u1, v0), (u1, v1), (u0, v1)] {
    let crosses = match patch.derivs(at) {
      Some((_, a, b)) =>
        match (a.normalized(), b.normalized()) {
          (Some(a), Some(b)) => a.cross(b).length() >= least
          _ => false
        }
      None => false
    }
    if !crosses {
      return Some(i)
    }
  }
  None
}

///|
/// A Bézier patch of `degree` on the triangle of three of its corners: u runs from the first corner,
/// which is the whole side u = 0, and v from the second to the third. The points are exact.
fn pole_chart(
  patch : @nurbs.NurbsSurface,
  corners : (Int32, Int32, Int32),
) -> @nurbs.NurbsSurface raise @forms.FormError {
  let (p, q) = patch.degree()
  if patch.count() != (p + 1, q + 1) || p + q > 16 {
    no("a chart at a corner needs one Bézier patch")
  }
  let place = (corner : Int32) => {
    match corner % 4 {
      0 => (0.0, 0.0)
      1 => (1.0, 0.0)
      2 => (1.0, 1.0)
      _ => (0.0, 1.0)
    }
  }
  let a = place(corners.0)
  let b = place(corners.1)
  let c = place(corners.2)
  let u = [a.0, b.0, a.0, c.0]
  let v = [a.1, b.1, a.1, c.1]
  let width = p + q + 1
  let zero : @geom.HPoint = { x: 0, y: 0, z: 0, w: 0, }
  let out = Array::make(width * width, zero)
  for j in 0..<=q {
    for i in 0..<=p {
      let mut part = [1.0]
      let mut degree = 0
      for way in [(i, p, u), (j, q, v)] {
        let (power, count, factor) = way
        for k in 0..<count {
          part = times_bilinear(
            part,
            degree,
            if k < power {
              factor
            } else {
              factor.map(x => 1.0 - x)
            },
          )
          degree += 1
        }
      }
      let scale = binomial(p, i) * binomial(q, j)
      let point = patch.point(i, j)
      for k, weight in part {
        let s = scale * weight
        let at = out[k]
        out[k] = {
          x: at.x + point.x * s,
          y: at.y + point.y * s,
          z: at.z + point.z * s,
          w: at.w + point.w * s,
        }
      }
    }
  }
  if plain(patch.homogeneous()) {
    for k, at in out {
      out[k] = { ..at, w: 1.0, }
    }
  }
  let pole = patch.point(
    if a.0 == 0.0 {
      0
    } else {
      p
    },
    if a.1 == 0.0 {
      0
    } else {
      q
    },
  )
  for j in 0..<width {
    out[width * j] = pole
  }
  let knots = Array::makei(2 * width, i => if i < width { 0.0 } else { 1.0 })
  @nurbs.NurbsSurface::from_homogeneous((p + q, p + q), (knots, knots), out) catch {
    e => no("subdivision pole chart: \{e}")
  }
}

///|
fn binomial(n : Int32, k : Int32) -> Double {
  let mut value = 1.0
  for i in 0..<k {
    value = value * (n - i).to_double() / (i + 1).to_double()
  }
  value
}

///|
/// A polynomial of `degree` in both directions times one that is linear in both, in Bernstein form.
fn times_bilinear(
  input : Array[Double],
  degree : Int32,
  factor : Array[Double],
) -> Array[Double] {
  let width = degree + 1
  let next = width + 1
  let out = Array::make(next * next, 0.0)
  for j in 0..<width {
    for i in 0..<width {
      for b in 0..<2 {
        for a in 0..<2 {
          let along_u = (if a == 0 { width - i } else { i + 1 }).to_double() /
            width.to_double()
          let along_v = (if b == 0 { width - j } else { j + 1 }).to_double() /
            width.to_double()
          out[i + a + next * (j + b)] += input[i + width * j] *
            factor[a + 2 * b] *
            along_u *
            along_v
        }
      }
    }
  }
  out
}

///|
/// The face on the triangle of three corners of a Bézier patch. The side that is one point has no
/// edge.
fn pole_sheet(
  patch : @nurbs.NurbsSurface,
  corners : (Int32, Int32, Int32),
) -> @brep.Brep raise @forms.FormError {
  let chart = pole_chart(patch, corners)
  let ((u0, u1), (v0, v1)) = patch.domain()
  let place = (corner : Int32) => {
    match corner % 4 {
      0 => (u0, v0)
      1 => (u1, v0)
      2 => (u1, v1)
      _ => (u0, v1)
    }
  }
  let at = [place(corners.0), place(corners.1), place(corners.2)]
  let (nu, nv) = patch.count()
  let points = []
  for corner in [corners.0, corners.1, corners.2] {
    let (i, j) = match corner % 4 {
      0 => (0, 0)
      1 => (nu - 1, 0)
      2 => (nu - 1, nv - 1)
      _ => (0, nv - 1)
    }
    guard patch.point(i, j).project() is Some(p) else {
      no("source corner cannot be evaluated")
    }
    points.push(p)
  }
  let sides : Array[Side] = []
  for
    i, trim in [
      ((0.0, 0.0), (1.0, 0.0)),
      ((1.0, 0.0), (1.0, 1.0)),
      ((1.0, 1.0), (0.0, 1.0)),
    ] {
    let (knots, controls) = patch.parameter_line(at[i], at[(i + 1) % 3]) catch {
      e => no("subdivision pole chart: \{e}")
    }
    sides.push({
      interval: (knots[0], knots[knots.length() - 1]),
      curve: curve_of(knots, controls),
      ends: (i, (i + 1) % 3),
      forward: true,
      trim: (@values.vec2(trim.0.0, trim.0.1), @values.vec2(trim.1.0, trim.1.1)),
    })
  }
  one_face(surface_of(chart), chart.domain(), points, 1.0e-5, sides)
}

///|
fn[T] no(why : String) -> T raise @forms.FormError {
  raise @forms.FormError(why)
}

///|
/// The ends of a range and the knots between them, each once.
fn breaks(knots : ArrayView[Double], range : (Double, Double)) -> Array[Double] {
  let (low, high) = range
  let out = [low, ..knots.filter(k => k > low && k < high), high]
  out.dedup()
  out
}

///|
/// The sheets that together are one patch.
fn patch_sheets(
  patch : @nurbs.NurbsSurface,
) -> Array[@brep.Brep] raise @forms.FormError {
  let whole = tensor_sheet(patch)
  if plane_of(patch) is Some(plane) {
    return [on_plane(whole, plane)]
  }
  if singular_corner(patch) is None {
    return [whole]
  }
  charted(patch, patch.domain())
}

///|
/// The sheets of a rectangle of a patch that has both its sides in one line at a corner: the
/// patch's spans one by one, with a chart of its own where a corner is such a one.
fn charted(
  patch : @nurbs.NurbsSurface,
  domain : ((Double, Double), (Double, Double)),
) -> Array[@brep.Brep] raise @forms.FormError {
  let (u, v) = patch.knots()
  let u = breaks(u, domain.0)
  let v = breaks(v, domain.1)
  if (u.length() - 1) * (v.length() - 1) > 256 {
    no("cannot rechart the subdivision surface: too many spans")
  }
  let sheets = []
  for i in 1..<u.length() {
    for j in 1..<v.length() {
      let cell = patch.restricted_chart(
        ((u[i - 1], v[j - 1]), (u[i], v[j - 1]), (u[i], v[j]), (u[i - 1], v[j])),
      ) catch {
        e => no("cannot rechart the subdivision surface: \{e}")
      }
      match singular_corner(cell) {
        None => sheets.push(tensor_sheet(cell))
        Some(k) => {
          sheets.push(pole_sheet(cell, (k, (k + 1) % 4, (k + 3) % 4)))
          sheets.push(pole_sheet(cell, ((k + 2) % 4, (k + 3) % 4, (k + 1) % 4)))
        }
      }
    }
  }
  sheets
}
