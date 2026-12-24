// What a picked face or edge is, and the nearest point of its curve or surface. The numbers
// told of an item, and between which of its points two items are measured, follow
// crates/engine/src/cmd/measure_shape.rs; the search for the nearest points is new.

///|
const PI : Double = 3.141592653589793

///|
/// A face or an edge of a body, by its place in the record.
#derive(Eq, @debug.Debug)
pub(all) enum Pick {
  Face(Int32)
  Edge(Int32)
}

///|
/// Why an item can't be measured.
pub(all) suberror MeasureError {
  MeasureError(String)
}

///|
/// The exact shape of an item, where it has one of these. A direction has length one.
priv enum Shape {
  Flat(point~ : @values.Vec3, normal~ : @values.Vec3)
  Straight(start~ : @values.Vec3, end~ : @values.Vec3)
  /// From the angle `from` over `turn`, counted from `x` towards `y`.
  Arc(
    centre~ : @values.Vec3,
    x~ : @values.Vec3,
    y~ : @values.Vec3,
    radius~ : Double,
    from~ : Double,
    turn~ : Double,
  )
  Round(base~ : @values.Vec3, axis~ : @values.Vec3, radius~ : Double)
  /// Its radius grows by `slope` for each length along the axis.
  Tapered(
    base~ : @values.Vec3,
    axis~ : @values.Vec3,
    radius~ : Double,
    slope~ : Double,
  )
  Ball(centre~ : @values.Vec3, radius~ : Double)
  Ring(
    centre~ : @values.Vec3,
    axis~ : @values.Vec3,
    major~ : Double,
    minor~ : Double,
  )
  Free
}

///|
fn dot(a : @values.Vec3, b : @values.Vec3) -> Double {
  a.x * b.x + a.y * b.y + a.z * b.z
}

///|
fn cross(a : @values.Vec3, b : @values.Vec3) -> @values.Vec3 {
  @values.vec3(
    a.y * b.z - a.z * b.y,
    a.z * b.x - a.x * b.z,
    a.x * b.y - a.y * b.x,
  )
}

///|
fn length(v : @values.Vec3) -> Double {
  dot(v, v).sqrt()
}

///|
fn unit(v : @values.Vec3) -> @values.Vec3 {
  let l = length(v)
  if l > 0.0 {
    v.scale(1.0 / l)
  } else {
    @values.vec3_z
  }
}

///|
/// A direction across `v`.
fn across(v : @values.Vec3) -> @values.Vec3 {
  let other = if v.x.abs() < 0.6 { @values.vec3_x } else { @values.vec3_y }
  unit(cross(v, other))
}

///|
fn axis_of(frame : @brep.Frame) -> @values.Vec3 {
  unit(cross(frame.x_axis, frame.y_axis))
}

///|
/// The shape of an edge, and the points it was followed by.
fn edge_shape(
  brep : @brep.Brep,
  index : Int32,
  line : Array[@values.Vec3],
) -> Shape {
  let edge = brep.edges[index]
  match edge.curve {
    Line(..) =>
      Straight(
        start=brep.vertices[edge.vertices.0].point,
        end=brep.vertices[edge.vertices.1].point,
      )
    Circle(frame~, radius~) =>
      arc_along(
        frame.origin,
        unit(frame.x_axis),
        unit(frame.y_axis),
        radius,
        line,
        edge.vertices.0 == edge.vertices.1,
      )
    _ => recognised(line, edge.vertices.0 == edge.vertices.1)
  }
}

///|
/// The part of a circle that an edge is, the way the edge goes: a record's interval may be of
/// its spline form.
fn arc_along(
  centre : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
  radius : Double,
  line : Array[@values.Vec3],
  closed : Bool,
) -> Shape {
  let angle = (p : @values.Vec3) => {
    let v = p - centre
    @det.atan2(dot(v, y), dot(v, x))
  }
  let mut turn = 0.0
  for i in 1..<line.length() {
    let mut step = angle(line[i]) - angle(line[i - 1])
    if step > PI {
      step -= 2.0 * PI
    } else if step < -PI {
      step += 2.0 * PI
    }
    turn += step
  }
  if closed {
    turn = if turn < 0.0 { -2.0 * PI } else { 2.0 * PI }
  }
  let from = angle(line[0])
  if turn < 0.0 {
    Arc(centre~, x~, y=-y, radius~, from=-from, turn=-turn)
  } else {
    Arc(centre~, x~, y~, radius~, from~, turn~)
  }
}

///|
/// The line or circle that a spline follows, by points of it: turned bodies have their
/// circles as splines.
fn recognised(line : Array[@values.Vec3], closed : Bool) -> Shape {
  let n = line.length()
  if n < 3 {
    return Free
  }
  let a = line[0]
  // Three points well apart: on a closed curve not both its ends.
  let (b, c) = if closed {
    (line[n / 3], line[2 * n / 3])
  } else {
    (line[n / 2], line[n - 1])
  }
  let (u, v) = (b - a, c - a)
  let normal = cross(u, v)
  let nn = dot(normal, normal)
  let size = length(u) + length(v)
  let near = 1.0e-9 * size
  if nn.sqrt() <= 1.0e-9 * size * size {
    let way = unit(v)
    let straight = !closed &&
      line.iter().all(p => length(cross(p - a, way)) <= near)
    return if straight { Straight(start=a, end=c) } else { Free }
  }
  let centre = a +
    (cross(normal, u).scale(dot(v, v)) + cross(v, normal).scale(dot(u, u))).scale(
      0.5 / nn,
    )
  let radius = length(a - centre)
  let axis = unit(normal)
  let round = line
    .iter()
    .all(p => {
      let w = p - centre
      (length(w) - radius).abs() <= near && dot(w, axis).abs() <= near
    })
  // Four points at least, or any three would do.
  if !round || n < 4 {
    return Free
  }
  let x = unit(a - centre)
  arc_along(centre, x, cross(axis, x), radius, line, closed)
}

///|
fn face_shape(surface : @brep.Surface) -> Shape {
  match surface {
    Plane(origin~, u_axis~, v_axis~) =>
      Flat(point=origin, normal=unit(cross(u_axis, v_axis)))
    PlaneThrough(origin~, u_point~, v_point~) =>
      Flat(point=origin, normal=unit(cross(u_point - origin, v_point - origin)))
    Cylinder(frame~, radius~) =>
      Round(base=frame.origin, axis=axis_of(frame), radius~)
    Cone(frame~, radius_at_origin~, half_angle~) =>
      Tapered(
        base=frame.origin,
        axis=axis_of(frame),
        radius=radius_at_origin,
        slope=@det.tan(half_angle),
      )
    Sphere(frame~, radius~) => Ball(centre=frame.origin, radius~)
    BallPatch(center~, radius~) => Ball(centre=center, radius~)
    Torus(frame~, major_radius~, minor_radius~, ..) =>
      Ring(
        centre=frame.origin,
        axis=axis_of(frame),
        major=major_radius.abs(),
        minor=minor_radius.abs(),
      )
    _ => Free
  }
}

///|
/// The nearest point of the shape to `p`: of a face's whole surface, but of an edge only
/// between its ends. None where the shape is free, or `p` is as near to a whole circle of it.
fn Shape::nearest(self : Shape, p : @values.Vec3) -> @values.Vec3? {
  match self {
    Flat(point~, normal~) => Some(p - normal.scale(dot(p - point, normal)))
    Straight(start~, end~) => {
      let along = end - start
      let l = dot(along, along)
      let t = if l > 0.0 { dot(p - start, along) / l } else { 0.0 }
      Some(
        if t <= 0.0 {
          start
        } else if t >= 1.0 {
          end
        } else {
          start + along.scale(t)
        },
      )
    }
    Arc(centre~, x~, y~, radius~, from~, turn~) => {
      let v = p - centre
      let (a, b) = (dot(v, x), dot(v, y))
      if a == 0.0 && b == 0.0 {
        return None
      }
      let tau = 2.0 * PI
      let mut over = @det.atan2(b, a) - from
      over -= (over / tau).floor() * tau
      if over > turn {
        // Beyond both ends: at the nearer.
        over = if over - turn < tau - over { turn } else { 0.0 }
      }
      let t = from + over
      Some(centre + (x.scale(@det.cos(t)) + y.scale(@det.sin(t))).scale(radius))
    }
    Round(base~, axis~, radius~) => {
      let along = axis.scale(dot(p - base, axis))
      let out = p - base - along
      let l = length(out)
      if l == 0.0 {
        return None
      }
      Some(base + along + out.scale(radius / l))
    }
    Tapered(base~, axis~, radius~, slope~) => {
      let h = dot(p - base, axis)
      let out = p - base - axis.scale(h)
      let r = length(out)
      if r == 0.0 {
        return None
      }
      // In the plane through the axis the cone is the line r = radius + slope h.
      let t = (h + slope * (r - radius)) / (1.0 + slope * slope)
      let at = radius + slope * t
      if at < 0.0 {
        return None
      }
      Some(base + axis.scale(t) + out.scale(at / r))
    }
    Ball(centre~, radius~) => {
      let out = p - centre
      let l = length(out)
      if l == 0.0 {
        return None
      }
      Some(centre + out.scale(radius / l))
    }
    Ring(centre~, axis~, major~, minor~) => {
      let v = p - centre
      let out = v - axis.scale(dot(v, axis))
      let l = length(out)
      if l == 0.0 {
        return None
      }
      let middle = centre + out.scale(major / l)
      let w = p - middle
      let k = length(w)
      if k == 0.0 {
        return None
      }
      Some(middle + w.scale(minor / k))
    }
    Free => None
  }
}

///|
/// The directions the nearest point can go in, at `p` of the shape.
fn Shape::ways(self : Shape, p : @values.Vec3) -> Array[@values.Vec3] {
  let flat = normal => {
    let u = across(normal)
    [u, cross(normal, u)]
  }
  match self {
    Flat(normal~, ..) => flat(normal)
    Straight(start~, end~) => [unit(end - start)]
    Arc(centre~, x~, y~, ..) => {
      let v = p - centre
      [unit(y.scale(dot(v, x)) - x.scale(dot(v, y)))]
    }
    Round(base~, axis~, ..) => {
      let v = p - base
      [axis, unit(cross(axis, v))]
    }
    Tapered(base~, axis~, slope~, ..) => {
      let v = p - base
      let out = unit(v - axis.scale(dot(v, axis)))
      [unit(axis + out.scale(slope)), cross(axis, out)]
    }
    Ball(centre~, ..) => flat(unit(p - centre))
    Ring(centre~, axis~, major~, ..) => {
      let v = p - centre
      let out = unit(v - axis.scale(dot(v, axis)))
      let round = cross(axis, out)
      [round, unit(cross(round, v - out.scale(major)))]
    }
    Free => []
  }
}

///|
/// Whether its display mesh is the shape itself.
fn Shape::is_straight(self : Shape) -> Bool {
  self is (Flat(..) | Straight(..))
}
