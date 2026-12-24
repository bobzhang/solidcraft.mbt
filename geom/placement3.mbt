// `placement3.rs`: placing the points of a 3D wireframe read from a DXF: the object
// coordinate system of a 2D polyline, the file's units, and a scale, turn and offset
// in the XY plane. (Its `bounds` is `points_bounds` here.)

///|
/// A point of an entity drawn in its object coordinate system (OCS), in world
/// coordinates. `p` is the point as the file gives it (x and y from the vertex, z the
/// elevation) and `extrusion` the entity's extrusion direction (DXF groups 210, 220,
/// 230), with the arbitrary axis algorithm of the DXF reference. The default direction
/// (0, 0, 1) returns `p` unchanged. A zero or non-finite direction is taken as the
/// default.
pub fn ocs_to_world(p : @values.Vec3, extrusion : @values.Vec3) -> @values.Vec3 {
  let len = extrusion.len()
  if !(len.is_finite() && len > 1.0e-12) {
    return p
  }
  let az = extrusion.over(len)
  if az.x == 0.0 && az.y == 0.0 && az.z > 0.0 {
    return p
  }
  // X axis: world Y crossed with the normal when it points mostly along Z, else world
  // Z.
  let up = if az.x.abs() < 1.0 / 64.0 && az.y.abs() < 1.0 / 64.0 {
    @values.vec3_y
  } else {
    @values.vec3_z
  }
  let ax = up.cross(az)
  let ax = ax.over(ax.len())
  let ay = az.cross(ax)
  ax.scale(p.x) + ay.scale(p.y) + az.scale(p.z)
}

///|
/// How far a DXF ARC sweeps, in degrees: an end angle at or below the start angle
/// sweeps through 360.
fn sweep_degrees(start_deg : Double, end_deg : Double) -> Double {
  if end_deg > start_deg {
    end_deg - start_deg
  } else {
    end_deg - start_deg + 360.0
  }
}

///|
/// The start, a middle point and the end of a DXF ARC, in world coordinates. `center`
/// is in the entity's object coordinate system (its z is the elevation), the angles
/// are degrees counter-clockwise from the OCS X axis, and an end angle at or below the
/// start angle sweeps through 360.
pub fn arc_three_points(
  center : @values.Vec3,
  radius : Double,
  start_deg : Double,
  end_deg : Double,
  extrusion : @values.Vec3,
) -> (@values.Vec3, @values.Vec3, @values.Vec3) {
  let sweep = sweep_degrees(start_deg, end_deg)
  let at = (deg : Double) => {
    let (sin, cos) = @det.sin_cos(deg * (PI / 180.0))
    ocs_to_world(
      { x: center.x + radius * cos, y: center.y + radius * sin, z: center.z, },
      extrusion,
    )
  }
  (at(start_deg), at(start_deg + sweep * 0.5), at(start_deg + sweep))
}

///|
/// The arcs of a DXF ARC or CIRCLE as three-point arcs: one arc, or two half arcs when
/// the sweep is a full turn (a circle, or an ARC from an angle to itself or 360 degrees
/// on), because one arc cannot start and end at the same point. A CIRCLE is the full
/// turn: pass 0 and 0.
pub fn dxf_arc_pieces(
  center : @values.Vec3,
  radius : Double,
  start_deg : Double,
  end_deg : Double,
  extrusion : @values.Vec3,
) -> Array[(@values.Vec3, @values.Vec3, @values.Vec3)] {
  let arc = (from, to) => arc_three_points(center, radius, from, to, extrusion)
  if sweep_degrees(start_deg, end_deg) >= 360.0 - 1.0e-9 {
    [
      arc(start_deg, start_deg + 180.0),
      arc(start_deg + 180.0, start_deg + 360.0),
    ]
  } else {
    [arc(start_deg, end_deg)]
  }
}

///|
/// The point halfway along the arc of a polyline segment with a bulge, in world
/// coordinates. The segment runs from `from` to `to` in the object coordinate system
/// (same z). The bulge is the tangent of a quarter of the arc's included angle:
/// positive turns counter-clockwise, which bulges to the right of the direction of
/// travel. `None` when the segment has no length.
pub fn bulge_midpoint(
  from : @values.Vec3,
  to : @values.Vec3,
  bulge : Double,
  extrusion : @values.Vec3,
) -> @values.Vec3? {
  let dx = to.x - from.x
  let dy = to.y - from.y
  let chord = @det.sqrt(dx * dx + dy * dy)
  if chord.is_nan() || chord <= 1.0e-12 {
    return None
  }
  let sagitta = bulge * chord * 0.5
  let mid = @values.vec3(
    (from.x + to.x) * 0.5 + sagitta * dy / chord,
    (from.y + to.y) * 0.5 - sagitta * dx / chord,
    from.z,
  )
  Some(ocs_to_world(mid, extrusion))
}

///|
/// The circle through three points: its centre, its unit normal (the arc runs
/// counter-clockwise about it from the first point through the second to the third) and
/// its radius. `None` when the points coincide or are collinear, by the rule the 3D
/// sketch applies to the points of an arc.
fn circle_of(
  start : @values.Vec3,
  through : @values.Vec3,
  end : @values.Vec3,
) -> (@values.Vec3, @values.Vec3, Double)? {
  let b = through - start
  let c = end - start
  let bb = b.dot(b)
  let cc = c.dot(c)
  if bb < 1.0e-18 || cc < 1.0e-18 {
    return None
  }
  let n = b.cross(c)
  let nn = n.dot(n)
  if nn < 1.0e-18 * bb * cc || !nn.is_finite() {
    return None
  }
  let nb = n.cross(b)
  let cn = c.cross(n)
  let center = start + (nb.scale(cc) + cn.scale(bb)).scale(0.5 / nn)
  let normal = n.over(@det.sqrt(nn))
  let r = (start - center).len()
  // The radii a 3D sketch accepts for an arc: a nearly straight run has none, and is a
  // chord.
  if center.is_finite() && r > 1.0e-9 && r < 1.0e9 {
    Some((center, normal, r))
  } else {
    None
  }
}

///|
/// Whether three points define an arc a 3D sketch accepts: they differ, are not
/// collinear, and the circle through them has a radius above 1e-9 and below 1e9.
pub fn is_arc(
  start : @values.Vec3,
  through : @values.Vec3,
  end : @values.Vec3,
) -> Bool {
  circle_of(start, through, end) is Some(_)
}

///|
/// Points that bound the arc through three points: its two ends and the point of the
/// arc where each of X, Y and Z is largest or smallest, when that point lies on the
/// arc. The three given points alone do not enclose it: a 270 degree arc reaches
/// farther than they do.
pub fn arc_extremes(
  start : @values.Vec3,
  through : @values.Vec3,
  end : @values.Vec3,
) -> Array[@values.Vec3] {
  let out = [start, end]
  guard circle_of(start, through, end) is Some((c, n, _)) else {
    out.push(through)
    return out
  }
  let u = start - c
  let v = n.cross(u)
  let w = end - c
  let tau = @values.TAU
  let a = @det.atan2(u.cross(w).dot(n), u.dot(w))
  let sweep = if a <= 0.0 { a + tau } else { a }
  // A coordinate along the arc is `c + u cos t + v sin t`, so it turns where
  // tan t = v / u.
  for uv in [(u.x, v.x), (u.y, v.y), (u.z, v.z)] {
    let (ux, vx) = uv
    let t0 = @det.atan2(vx, ux)
    for half in [0.0, PI] {
      let mut t = t0 + half
      while t < 0.0 {
        t += tau
      }
      while t >= tau {
        t -= tau
      }
      if t < sweep {
        let (sin, cos) = @det.sin_cos(t)
        out.push(c + u.scale(cos) + v.scale(sin))
      }
    }
  }
  out
}

///|
/// Scale every point about the origin by `k`, in place.
pub fn scale_points(points : Array[@values.Vec3], k : Double) -> Unit {
  for i, p in points {
    points[i] = p.scale(k)
  }
}

///|
/// The box of the points as `(min, max)`, or `None` when there are none.
pub fn points_bounds(
  points : ArrayView[@values.Vec3],
) -> (@values.Vec3, @values.Vec3)? {
  guard points is [first, .. rest] else { return None }
  let mut lo = first
  let mut hi = first
  for p in rest {
    lo = lo.min(p)
    hi = hi.max(p)
  }
  Some((lo, hi))
}

///|
/// The XY box of the points as `(min, max)`, or `None` when there are none.
pub fn xy_bounds(
  points : ArrayView[@values.Vec3],
) -> (@values.Vec2, @values.Vec2)? {
  match points_bounds(points) {
    Some((lo, hi)) => Some(({ x: lo.x, y: lo.y, }, { x: hi.x, y: hi.y, }))
    None => None
  }
}

///|
/// Place points, in place: move `pivot` to the origin, turn by `angle` (radians,
/// counter-clockwise about Z), scale by `k` (Z too), then move by `offset`. A pivot
/// with Z 0 keeps the points' own heights (scaled); one at their middle height brings
/// that height to Z 0.
pub fn place_points(
  points : Array[@values.Vec3],
  pivot : @values.Vec3,
  k : Double,
  angle : Double,
  offset : @values.Vec3,
) -> Unit {
  let (sin, cos) = @det.sin_cos(angle)
  for i, p in points {
    let x = p.x - pivot.x
    let y = p.y - pivot.y
    points[i] = {
      x: (x * cos - y * sin) * k + offset.x,
      y: (x * sin + y * cos) * k + offset.y,
      z: (p.z - pivot.z) * k + offset.z,
    }
  }
}
