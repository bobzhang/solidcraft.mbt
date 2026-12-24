// Ported from crates/kernel-solidcore/src/loft_centerline.rs (`loft_along_centerline`) and
// solidcore-sweep: sweep/loft_rails/centerline.rs, sweep/stations.rs (`Path::plane_crossings`,
// `fractions`, `locate`) for centerlines of lines and arcs: a loft whose stations between its
// sections are the plain loft there, carried along the centerline by its rotation-minimizing
// frame.

///|
/// One piece of a centerline: where it starts and its unit direction there, the axis it turns
/// about (`None` for a line), its length and how far along the centerline it starts.
priv struct CentreLeg {
  start : @values.Vec3
  end : @values.Vec3
  along : @values.Vec3
  turn : Turn3?
  length : Double
  from : Double
}

///|
/// The circle of an arc: its centre, unit axis, radius vector at the start and angle (> 0).
priv struct Turn3 {
  center : @values.Vec3
  axis : @values.Vec3
  radial : @values.Vec3
  angle : Double
}

///|
/// The centerline's point at a place, and the rotation its frame has turned through since the
/// start (what it takes the axes to).
priv struct Carried {
  point : @values.Vec3
  x : @values.Vec3
  y : @values.Vec3
  z : @values.Vec3
}

///|
fn Carried::out(self : Carried, v : @values.Vec3) -> @values.Vec3 {
  self.x.scale(v.x) + self.y.scale(v.y) + self.z.scale(v.z)
}

///|
fn Carried::back(self : Carried, v : @values.Vec3) -> @values.Vec3 {
  v3(self.x.dot(v), self.y.dot(v), self.z.dot(v))
}

///|
let zero3 : @values.Vec3 = v3(0.0, 0.0, 0.0)

///|
/// The centerline as legs that run on smoothly.
fn smooth_legs(
  path : Array[@geom.PathSpan],
) -> (Array[CentreLeg], Double) raise LoftError {
  if path.is_empty() || path.length() > 1000 {
    raise Invalid("a loft's centerline needs 1…1000 curves")
  }
  let out : Array[CentreLeg] = []
  let mut from = 0.0
  let mut before : (@values.Vec3, @values.Vec3)? = None
  for s in path {
    let leg : CentreLeg = match s {
      Line(a~, b~) => {
        guard @geom.vector_unit(b - a) is Some(along) &&
          a.is_finite() &&
          b.is_finite() else {
          raise Invalid("a centerline's line with no length")
        }
        { start: a, end: b, along, turn: None, length: distance(a, b), from, }
      }
      Arc(a~, center~, axis~, angle~) => {
        let (axis, angle) = if angle < 0.0 {
          (axis.scale(-1.0), -angle)
        } else {
          (axis, angle)
        }
        guard @geom.vector_unit(axis) is Some(k) &&
          a.is_finite() &&
          center.is_finite() &&
          angle > 0.0 &&
          angle <= TAU + 1.0e-9 else {
          raise Invalid("a centerline's arc without an axis or an angle")
        }
        let r = a - center
        let radial = r - k.scale(r.dot(k))
        let center = a - radial
        guard @geom.vector_unit(k.cross(radial)) is Some(along) else {
          raise Invalid("a centerline's arc without a radius")
        }
        {
          start: a,
          end: @geom.rotate_about(a, center, k, angle),
          along,
          turn: Some({ center, axis: k, radial, angle, }),
          length: radial.len() * angle,
          from,
        }
      }
      _ => raise Unsupported("a loft along a centerline with splines")
    }
    if before is Some((end, along)) {
      if distance(end, leg.start) > 1.0e-9 * (1.0 + end.len()) {
        raise Invalid("a path whose pieces do not meet end to start")
      }
      if (leg.along - along).len() > 1.0e-8 {
        raise Unsupported(
          "a centerline with a corner: its lines and arcs have to meet tangent",
        )
      }
    }
    before = Some(
      (
        leg.end,
        match leg.turn {
          Some(t) => @geom.rotate_about(leg.along, zero3, t.axis, t.angle)
          None => leg.along
        },
      ),
    )
    from = from + leg.length
    out.push(leg)
  }
  guard from > 0.0 && from.is_finite() else {
    raise Invalid("a path with no length")
  }
  (out, from)
}

///|
/// The centerline's frame at the fraction `u` of its length.
fn carried_to(
  legs : Array[CentreLeg],
  total : Double,
  u : Double,
) -> Carried raise LoftError {
  let mut x = v3(1.0, 0.0, 0.0)
  let mut y = v3(0.0, 1.0, 0.0)
  let mut z = v3(0.0, 0.0, 1.0)
  for i, leg in legs {
    let last = i + 1 == legs.length() || u < legs[i + 1].from / total
    let f = if last {
      clamp((u * total - leg.from) / leg.length, 0.0, 1.0)
    } else {
      1.0
    }
    let point = match leg.turn {
      None => leg.start + (leg.end - leg.start).scale(f)
      Some(t) => {
        let by = (v : @values.Vec3) => {
          @geom.rotate_about(v, zero3, t.axis, t.angle * f)
        }
        x = by(x)
        y = by(y)
        z = by(z)
        t.center + by(t.radial)
      }
    }
    if last {
      return { point, x, y, z, }
    }
  }
  raise Failed("a centerline without pieces")
}

///|
/// The fractions of the centerline's length at which it meets the plane through `origin` square
/// to the unit `n`, in order.
fn plane_crossings(
  legs : Array[CentreLeg],
  total : Double,
  origin : @values.Vec3,
  n : @values.Vec3,
) -> Array[Double] raise LoftError {
  let on = (p : @values.Vec3) => {
    (p - origin).dot(n).abs() <= 1.0e-9 * (1.0 + p.len())
  }
  let out : Array[Double] = []
  let mut joint_on = false
  for leg in legs {
    let (on0, on1) = (on(leg.start), on(leg.end))
    let inside : Array[Double] = []
    match leg.turn {
      None => {
        if on0 && on1 {
          raise Invalid("a path piece lying in the plane")
        }
        let d0 = (leg.start - origin).dot(n)
        let d1 = (leg.end - origin).dot(n)
        if !on0 && !on1 && (d0 < 0.0) != (d1 < 0.0) {
          inside.push(d0 / (d0 - d1))
        }
      }
      Some(t) => {
        let a = n.dot(t.radial)
        let b = n.dot(t.axis.cross(t.radial))
        let c = (t.center - origin).dot(n)
        let reach = (a * a + b * b).sqrt()
        let radius = t.radial.len()
        if reach <= 1.0e-9 * radius {
          if on0 {
            raise Invalid("a path piece lying in the plane")
          }
        } else if c.abs() <= reach {
          let middle = @det.atan2(b, a)
          let half = @det.acos(clamp(-c / reach, -1.0, 1.0))
          let tol = 1.0e-9 * (1.0 + fmax(leg.start.len(), leg.end.len()))
          // a circle that only touches the plane meets it once
          let bases = if reach - c.abs() <= tol {
            [middle + (if c <= 0.0 { 0.0 } else { PI })]
          } else {
            [middle - half, middle + half]
          }
          let near = tol / radius
          for base in bases {
            let mut phi = rem_euclid(base, TAU)
            while phi < t.angle {
              let at_start = on0 && phi <= near
              let at_end = on1 && t.angle - phi <= near
              if phi > 0.0 && !at_start && !at_end {
                inside.push(phi / t.angle)
              }
              phi = phi + TAU
            }
          }
        }
      }
    }
    inside.sort()
    if on0 && !joint_on {
      out.push(leg.from / total)
    }
    for f in inside {
      out.push((leg.from + f * leg.length) / total)
    }
    if on1 {
      out.push((leg.from + leg.length) / total)
    }
    joint_on = on1
  }
  out
}

///|
/// The fraction of the centerline's length at which each section's plane (its middle and unit
/// normal) meets it, the crossing nearest the middle where there are more. They run on one way.
fn section_crossings(
  legs : Array[CentreLeg],
  total : Double,
  planes : Array[(@values.Vec3, @values.Vec3)],
) -> Array[Double] raise LoftError {
  let out : Array[Double] = []
  for p in planes {
    let (middle, normal) = p
    let met = plane_crossings(legs, total, middle, normal)
    if met.is_empty() {
      raise Invalid(
        "the centerline does not reach a section's plane: it has to cross or touch the plane of every section",
      )
    }
    let mut best = 0
    let distances : Array[Double] = []
    for i, u in met {
      let d = distance(carried_to(legs, total, u).point, middle)
      distances.push(d)
      if d < distances[best] {
        best = i
      }
    }
    for i, d in distances {
      if i != best && d - distances[best] <= 1.0e-9 * (1.0 + middle.len()) {
        raise Invalid(
          "the centerline crosses a section's plane at two places as near the section as each other: the section has to be nearer one of them",
        )
      }
    }
    out.push(met[best])
  }
  let mut rising = true
  let mut falling = true
  for i in 1..<out.length() {
    rising = rising && out[i - 1] < out[i]
    falling = falling && out[i - 1] > out[i]
  }
  if !rising && !falling {
    raise Invalid(
      "the centerline does not run on from one section to the next: it has to meet the sections' planes in their order",
    )
  }
  out
}

///|
/// Where the stations of a sweep along the centerline go: one for each degree it turns, at least
/// 16, evenly, and every joint.
fn sweep_places(legs : Array[CentreLeg], total : Double) -> Array[Double] {
  let mut turn = 0.0
  for leg in legs {
    if leg.turn is Some(t) {
      turn = turn + t.angle
    }
  }
  let n = clamp((turn / (PI / 180.0)).ceil(), 16.0, 2048.0).to_int()
  let out = Array::makei(n + 1, j => j.to_double() / n.to_double())
  for i in 1..<legs.length() {
    let u = legs[i].from / total
    if !out.contains(u) {
      out.push(u)
    }
  }
  out.sort()
  out
}

///|
/// The solid lofted through closed `sections` without holes, in order, that follows `path`, a
/// chain of lines and arcs running on smoothly that crosses the plane of every section in their
/// order: between them the loft is carried along the path as a sweep is, blending from one
/// profile to the next. The path need not pass through the profiles. `measured` as for `loft`.
pub fn loft_along_centerline(
  sections : Array[Profile],
  path : Array[@geom.PathSpan],
  measured~ : Bool = false,
) -> Solid raise LoftError {
  if sections.iter().any(s => !s.region.holes.is_empty()) {
    raise Invalid(
      "not supported yet: a centerline on a loft whose sections have holes",
    )
  }
  if sections.length() < 2 || sections.length() > 50 {
    raise Invalid("a loft needs 2…50 sections")
  }
  let (legs, total) = smooth_legs(path)
  // The sections paired as they would lie were the centerline pulled straight.
  let planes : Array[(@values.Vec3, @values.Vec3)] = []
  for s in sections {
    region_ok(s.region)
    guard @geom.vector_unit(s.plane.x.cross(s.plane.y)) is Some(n) else {
      raise Invalid("a section plane's axes that span no plane")
    }
    planes.push((s.plane.to_world(loop_centroid(s.region.outer.segs)), n))
  }
  let places = section_crossings(legs, total, planes)
  let first = at(legs, 0)
  let laid : Array[Profile] = []
  for i, s in sections {
    let frame = carried_to(legs, total, places[i])
    laid.push({
      ..s,
      plane: {
        origin: first.start +
        first.along.scale(places[i] * total) +
        frame.back(s.plane.origin - frame.point),
        x: frame.back(s.plane.x),
        y: frame.back(s.plane.y),
      },
    })
  }
  let (_, loops, reversed) = matched_loops(laid, by_segment=true)
  let matched = at(loops, 0)
  let given = sections.map(s => s.plane)
  let planes = if reversed { given.rev() } else { given }
  let rows : Array[Array[SectionCurve]] = []
  for i, m in matched {
    let row : Array[SectionCurve] = []
    for x in m.segs {
      row.push(segment_curve(at(planes, i), x, false))
    }
    rows.push(row)
  }
  let world = unified_rows(rows)
  refuse_unlike_weights(world)
  let middles : Array[(@values.Vec3, @values.Vec3)] = []
  for i, curves in world {
    middles.push((length_centroid(curves), planes[i].normal()))
  }
  let places = section_crossings(legs, total, middles)
  let last = places.length() - 1
  let span = places[last] - places[0]
  // Each section's control points in its own frame of the centerline.
  let owns : Array[Array[Array[@values.Vec3]]] = []
  for i, curves in world {
    let frame = carried_to(legs, total, places[i])
    owns.push(
      curves.map(c => c.ctrl.map(h => frame.back(space_point(h) - frame.point))),
    )
  }
  let along = places.map(u => (u - places[0]) / span)
  let blended = across_points(owns, along)
  let dense = sweep_places(legs, total)
  let out : Array[(Int32?, Array[@nurbs.CurveN])] = []
  for i, curves in world {
    out.push((Some(i), curves))
    if i == last {
      break
    }
    let (a, b) = (places[i], places[i + 1])
    let mut n = 0
    for g in dense {
      if fmin(a, b) < g && g < fmax(a, b) {
        n = n + 1
      }
    }
    if n < 1 {
      n = 1
    }
    for j in 1..<=n {
      let u = a + (b - a) * (j.to_double() / (n + 1).to_double())
      let frame = carried_to(legs, total, u)
      let points = blended((u - places[0]) / span)
      out.push(
        (
          None,
          world[0].mapi((k, c) => {
            ..c,
            ctrl: c.ctrl.mapi((j, h) => {
              let p = frame.point + frame.out(points[k][j])
              [p.x * h[3], p.y * h[3], p.z * h[3], h[3]]
            }),
          }),
        ),
      )
    }
  }
  let solid = through_rows(
    planes,
    matched,
    matched.map(m => m.from),
    out,
    measured,
    Free,
  )
  if reversed {
    solid.given_backwards()
  } else {
    solid
  }
}

///|
/// Refuses sections whose curves in one place have other weights: the original then rewrites
/// them over one denominator.
fn refuse_unlike_weights(
  sections : Array[Array[@nurbs.CurveN]],
) -> Unit raise LoftError {
  let first = at(sections, 0)
  for s in sections {
    for k, c in s {
      let lead = at(first, k)
      for j, h in c.ctrl {
        let w = at(lead.ctrl, j)[3]
        if (h[3] - w).abs() > 1.0e-12 * (1.0 + w.abs()) {
          raise Unsupported(
            "a loft along a centerline between lines and arcs, or arcs of unlike angles",
          )
        }
      }
    }
  }
}

///|
/// The plain loft's control points at a parameter: straight between two sections, on the curve
/// (quadratic, or cubic from four) through their counterparts across more.
fn across_points(
  sections : Array[Array[Array[@values.Vec3]]],
  along : Array[Double],
) -> ((Double) -> Array[Array[@values.Vec3]] raise LoftError) raise LoftError {
  let count = sections.length()
  let lead = at(sections, 0)
  if count == 2 {
    return v => {
      lead.mapi((k, c) => c.mapi((j, p) => lerp3(p, sections[1][k][j], v)))
    }
  }
  let degree = if count - 1 < 3 { count - 1 } else { 3 }
  let across : Array[Array[@nurbs.CurveN]] = []
  for k, c in lead {
    let row : Array[@nurbs.CurveN] = []
    for j in 0..<c.length() {
      let pts = sections.map(s => {
        let p = s[k][j]
        [p.x, p.y, p.z, 1.0]
      })
      row.push(
        @nurbs.CurveN::interpolate(along, pts, degree) catch {
          _ => raise Failed("the loft across its sections")
        },
      )
    }
    across.push(row)
  }
  v => {
    let out : Array[Array[@values.Vec3]] = []
    for row in across {
      let points : Array[@values.Vec3] = []
      for c in row {
        guard c.eval(v) is Some((h, _)) else {
          raise Failed("the loft across its sections")
        }
        points.push(v3(h[0], h[1], h[2]))
      }
      out.push(points)
    }
    out
  }
}
