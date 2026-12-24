// Shapes drawn as one: regular polygons, straight slots, the centre rectangle and the ellipse
// with its axes, from `crates/engine/src/cmd/sketch.rs` and `sketch_create.rs`.

///|
/// A regular polygon: its sides, the constraints, and the construction circle that carries its
/// size (through the corners, or touching the sides).
pub struct Polygon {
  curves : Array[String]
  constraints : Array[String]
  support_circle : String
}

///|
fn sides_count(n : Int32) -> Unit raise Refused {
  if n < 3 || n > 200 {
    raise Refused("sides must be an integer from 3 to 200")
  }
}

///|
fn set_construction(sk : @sketch.Sketch, ci : Int32) -> Unit {
  if sk.curves.get(ci) is Some(c) {
    c.construction = true
  }
}

///|
/// The closed run of lines through corners, and the corners' points.
fn polygon_lines(
  sk : @sketch.Sketch,
  corners : Array[@values.Vec2],
) -> (Array[Int32], Array[Int32]) raise Refused {
  let points = corners.map(at => new_point(sk, at))
  let n = points.length()
  let lines = Array::makei(n, i => {
    asked(() => sk.add_line_pts(points[i], points[(i + 1) % n]))
  })
  (lines, points)
}

///|
/// A polygon with its corners on a circle of `r_vertex` round `center`, the first at `start`.
fn draw_polygon(
  sk : @sketch.Sketch,
  center : @values.Vec2,
  r_vertex : Double,
  start : Double,
  n : Int32,
  inscribed : Bool,
) -> Polygon raise Refused {
  let corners = Array::makei(n, i => {
    center +
    @geom.from_angle(start + TAU * i.to_double() / n.to_double()).scale(
      r_vertex,
    )
  })
  let (lines, points) = polygon_lines(sk, corners)
  let constraints = []
  for i in 1..<n {
    constraints.push(add_c(sk, Equal(a=lines[i - 1], b=lines[i])))
  }
  // The construction circle ties the polygon to its centre.
  let rc = if inscribed {
    r_vertex
  } else {
    r_vertex * @det.cos(PI / n.to_double())
  }
  let circle = asked(() => sk.add_circle(center, rc))
  set_construction(sk, circle)
  if inscribed {
    for p in points {
      constraints.push(add_c(sk, PointOnCurve(p~, c=circle)))
    }
  } else {
    // Equal sides tangent to one circle do not make a polygon regular: every other corner stays
    // free. The corners on a second circle do, and one side then sets the first one's size.
    let corner = asked(() => sk.add_circle(center, r_vertex))
    set_construction(sk, corner)
    constraints.push(add_c(sk, Concentric(a=circle, b=corner)))
    for p in points {
      constraints.push(add_c(sk, PointOnCurve(p~, c=corner)))
    }
    constraints.push(add_c(sk, Tangent(a=lines[0], b=circle)))
  }
  {
    curves: ids_of(sk, lines),
    constraints,
    support_circle: curve_id(sk, circle),
  }
}

///|
/// A regular polygon of `sides` sides round `center`. Its corners are `radius` away, or with
/// `outside` its sides are: it stands round the circle. `angle` (radians) is the way to a
/// corner; with `outside` to the middle of a side.
pub fn polygon(
  sk : @sketch.Sketch,
  center : @values.Vec2,
  radius : Double,
  angle : Double,
  sides : Int32,
  outside~ : Bool = false,
) -> Polygon raise Refused {
  sides_count(sides)
  if !(radius > 1.0e-9 && radius < 1.0e9) {
    raise Refused("`radius` must be positive")
  }
  let half = PI / sides.to_double()
  if outside {
    draw_polygon(
      sk,
      center,
      radius / @det.cos(half),
      angle + half,
      sides,
      false,
    )
  } else {
    draw_polygon(sk, center, radius, angle, sides, true)
  }
}

///|
/// A regular polygon with one side from `a` to `b`, the rest to its left.
pub fn polygon_on_edge(
  sk : @sketch.Sketch,
  a : @values.Vec2,
  b : @values.Vec2,
  sides : Int32,
) -> Polygon raise Refused {
  sides_count(sides)
  let e = a.dist(b)
  if e < 1.0e-9 {
    raise Refused("the points must differ")
  }
  let half = PI / sides.to_double()
  let rv = e / (2.0 * @det.sin(half))
  let apothem = rv * @det.cos(half)
  let mid = (a + b).scale(0.5)
  let dir = (b - a).normalized().unwrap_or(@values.vec2_x)
  let center = mid + dir.perp().scale(apothem)
  draw_polygon(sk, center, rv, (a - center).angle(), sides, true)
}

///|
/// A straight slot: its first line, the round end at `c1`, the second line, the round end at
/// `c0`; the constraints; the construction line between the centres, and the point at its middle.
pub struct Slot {
  curves : Array[String]
  constraints : Array[String]
  centre_line : String
  middle : String
}

///|
fn arc_centre(sk : @sketch.Sketch, a : Int32) -> Int32 raise Refused {
  guard kind_of(sk, a) is Some(Arc(c~, ..)) else {
    raise Refused("the slot caps lost their centres")
  }
  c
}

///|
fn slot_width(w : Double) -> Unit raise Refused {
  if w >= 1.0e9 {
    raise Refused("`width` must be less than 1e9")
  }
  if !(w > 1.0e-9) {
    raise Refused("`width` must be positive")
  }
}

///|
/// A straight slot of this width between two round ends centred at `c0` and `c1`.
pub fn slot(
  sk : @sketch.Sketch,
  c0 : @values.Vec2,
  c1 : @values.Vec2,
  width : Double,
) -> Slot raise Refused {
  slot_width(width)
  let h = width / 2.0
  guard (c1 - c0).normalized() is Some(d) else {
    raise Refused("the slot ends must differ")
  }
  let n = d.perp().scale(h)
  let p0 = new_point(sk, c0 - n)
  let p1 = new_point(sk, c1 - n)
  let p2 = new_point(sk, c1 + n)
  let p3 = new_point(sk, c0 + n)
  let l1 = asked(() => sk.add_line_pts(p0, p1))
  let a1 = asked(() => sk.add_arc(c1, c1 - n, c1 + n, a=p1, b=p2))
  let l2 = asked(() => sk.add_line_pts(p2, p3))
  let a0 = asked(() => sk.add_arc(c0, c0 + n, c0 - n, a=p3, b=p0))
  let constraints = [
    add_c(sk, Tangent(a=l1, b=a1)),
    add_c(sk, Tangent(a=l2, b=a1)),
    add_c(sk, Tangent(a=l1, b=a0)),
    add_c(sk, Tangent(a=l2, b=a0)),
    add_c(sk, Equal(a=a0, b=a1)),
  ]
  let (k0, k1) = (arc_centre(sk, a0), arc_centre(sk, a1))
  let axis = asked(() => sk.add_line_pts(k0, k1))
  set_construction(sk, axis)
  let mid = new_point(sk, (c0 + c1).scale(0.5))
  constraints.push(add_c(sk, Midpoint(p=mid, l=axis)))
  {
    curves: ids_of(sk, [l1, a1, l2, a0]),
    constraints,
    centre_line: curve_id(sk, axis),
    middle: point_id(sk, mid),
  }
}

///|
/// A straight slot given by the two ends of its whole length.
pub fn slot_overall(
  sk : @sketch.Sketch,
  a : @values.Vec2,
  b : @values.Vec2,
  width : Double,
) -> Slot raise Refused {
  slot_width(width)
  guard (b - a).normalized() is Some(d) else {
    raise Refused("the slot ends must differ")
  }
  if a.dist(b) <= width {
    raise Refused("the slot must be longer than it is wide")
  }
  slot(sk, a + d.scale(width / 2.0), b - d.scale(width / 2.0), width)
}

///|
/// An ellipse round `center` with the end of its major axis at `major` and this minor radius:
/// its id. Its axes come with it, as construction lines the centre halves.
pub fn ellipse(
  sk : @sketch.Sketch,
  center : @values.Vec2,
  major : @values.Vec2,
  minor_radius : Double,
) -> String raise Refused {
  guard (major - center).normalized() is Some(u) else {
    raise Refused("the major axis end must differ from the centre")
  }
  let r = minor_radius
  if !(r > 1.0e-9 && r < 1.0e8) {
    raise Refused(
      if r > 0.0 && !r.is_inf() {
        "the minor radius must be between 1e-9 and 1e8 (more than 1e-9, less than 1e8)"
      } else {
        "the minor radius must be positive"
      },
    )
  }
  let ci = new_point(sk, center)
  let mi = new_point(sk, major)
  let e = asked(() => sk.add_curve(Ellipse(c=ci, m=mi, r~)))
  let n = u.perp().scale(r)
  let m2 = new_point(sk, center.scale(2.0) - major)
  let n1 = new_point(sk, center + n)
  let n2 = new_point(sk, center - n)
  let long = asked(() => sk.add_line_pts(m2, mi))
  let short = asked(() => sk.add_line_pts(n2, n1))
  set_construction(sk, long)
  set_construction(sk, short)
  put_c(sk, Midpoint(p=ci, l=long))
  put_c(sk, Midpoint(p=ci, l=short))
  put_c(sk, Perpendicular(a=short, b=long))
  put_c(sk, PointOnCurve(p=n1, c=e))
  curve_id(sk, e)
}

///|
/// The minor radius of the ellipse round `center` with a major end at `major` that passes
/// through `q`.
pub fn minor_radius_through(
  center : @values.Vec2,
  major : @values.Vec2,
  q : @values.Vec2,
) -> Double raise Refused {
  guard (major - center).normalized() is Some(u) else {
    raise Refused("the major axis end must differ from the centre")
  }
  let d = q - center
  let x = d.dot(u) / center.dist(major)
  let k = 1.0 - x * x
  if k <= 1.0e-12 {
    raise Refused("the minor point must lie within the major axis span")
  }
  d.cross(u).abs() / k.sqrt()
}
