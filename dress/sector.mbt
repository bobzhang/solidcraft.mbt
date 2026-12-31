// New in this port, not ported: rounds and chamfers along an arc of a body turned by a part of a
// round, between any two of its turned faces (planes across the axis, cylinders, cones, balls,
// rings), where both ends of the arc lie on flat faces through the axis. The section is that of a
// whole circle's (meridian.mbt), square to those faces; the blend is a piece of a cone or a ring.

///|
/// An arc of less than a whole circle: a frame it starts on the x axis of and runs towards the y
/// axis in, its radius, and how far round it runs.
priv struct Sector {
  frame : @brep.Frame
  radius : Double
  angle : Double
}

///|
/// An edge as such an arc, whether it is on record as a circle or as a spline.
fn DEdge::sector(self : DEdge) -> Sector? raise DressError {
  guard self.ends.0 != self.ends.1 else { return None }
  let curve = self.nurbs.unwrap_or(self.curve)
  let (t0, t1) = self.interval
  let place = (k : Int32) => {
    curve_at(curve, t0 + (t1 - t0) * k.to_double() / 16.0).0
  }
  let from = place(0)
  let origin = match self.curve {
    Circle(frame~, ..) => frame.origin
    RationalSpline(..) => {
      // the middle of the circle through three places on it
      let (u, v) = (place(5) - from, place(11) - from)
      let n = u.cross(v)
      guard n.len() > 1.0e-9 * u.len() * v.len() else { return None }
      from +
      (n.cross(u).scale(v.dot(v)) + v.cross(n).scale(u.dot(u))).scale(
        0.5 / n.dot(n),
      )
    }
    _ => return None
  }
  let radius = (from - origin).len()
  let (x, y) = (unit_of(from - origin), self.way(false))
  guard x.dot(y).abs() < 1.0e-9 else { return None }
  let axis = x.cross(y)
  for k in 0..<17 {
    let r = place(k) - origin
    guard (r.len() - radius).abs() < 1.0e-9 * (1.0 + radius) &&
      r.dot(axis).abs() < 1.0e-9 * (1.0 + radius) else {
      return None
    }
  }
  let to = place(16) - origin
  let angle = @det.atan2(to.dot(y), to.dot(x))
  Some({
    frame: { origin, x_axis: x, y_axis: y, },
    radius,
    angle: if angle <= 0.0 {
      angle + 2.0 * PI
    } else {
      angle
    },
  })
}

///|
/// The flat faces through the axis that such an arc ends on, or None where it isn't one.
fn Draft::sector_caps(
  self : Draft,
  edge : Int32,
) -> (Int32, Int32)? raise DressError {
  let e = at(self.edges, edge)
  guard e.sector() is Some({ frame, .. }) else { return None }
  let (a, b) = self.edge_faces(edge)
  guard self.sides_turn(edge, frame) is Some(_) else { return None }
  // (a flat face and a cylinder have the original's own way, see `arc_strip`)
  match (at(self.faces, a).surface, at(self.faces, b).surface) {
    (Plane(..), Cylinder(..)) | (Cylinder(..), Plane(..)) => return None
    _ => ()
  }
  let corners = self.corners()
  let caps : Array[Int32] = []
  for end in [(e.ends.0, e.way(false)), (e.ends.1, e.way(true))] {
    let here = at(corners, end.0)
    guard here.length() == 3 else { return None }
    guard here.iter().find_first(c => c.0 != a && c.0 != b) is Some(c) &&
      c.1 != edge &&
      c.2 != edge &&
      at(self.faces, c.0).surface is Plane(..) &&
      self.flat_face(c.0).1.cross(end.1).len() < 1.0e-9 else {
      return None
    }
    caps.push(c.0)
  }
  Some((at(caps, 0), at(caps, 1)))
}

///|
/// Whether the blend of `cut` is one of this file's, clear of the ends of all others.
fn Draft::is_sector(
  self : Draft,
  cut : (Int32, Int32, Cut),
  cuts : Array[(Int32, Int32, Cut)],
) -> Bool raise DressError {
  guard self.sector_caps(cut.1) is Some(_) else { return false }
  let own = at(self.edges, cut.1).ends
  for o in cuts {
    if o.1 != cut.1 {
      let ends = at(self.edges, o.1).ends
      if ends.0 == own.0 ||
        ends.0 == own.1 ||
        ends.1 == own.0 ||
        ends.1 == own.1 {
        return false
      }
    }
  }
  true
}

///|
/// An edge that ends at the vertex `v` stops at the vertex `w`, at `p` on it, in all its faces.
/// Its parameter there.
fn Draft::shorten(
  self : Draft,
  edge : Int32,
  v : Int32,
  w : Int32,
  p : @values.Vec3,
) -> Double raise DressError {
  let e = at(self.edges, edge)
  let (t0, t1) = e.interval
  let size = (at(self.vertices, v).point - p).len()
  let t = e.parameter_at(p, 1.0e-8 * (1.0 + size)) catch {
    // past the far end
    _ => raise too_large()
  }
  let trimmed = if e.ends.1 == v {
    { ..e, interval: (t0, t), ends: (e.ends.0, w), }
  } else {
    { ..e, interval: (t, t1), ends: (w, e.ends.1), }
  }
  guard trimmed.interval.1 - trimmed.interval.0 > 1.0e-7 * (t1 - t0) else {
    raise too_large()
  }
  self.edges[edge] = trimmed
  for i, f in self.faces {
    if f.loops.iter().any(l => l.iter().any(q => q.edge == edge)) {
      let loops : Array[Array[DUse]] = []
      for l in f.loops {
        let uses : Array[DUse] = []
        for q in l {
          uses.push(
            if q.edge == edge {
              { ..q, pcurve: recut(q.pcurve, trimmed.interval), }
            } else {
              q
            },
          )
        }
        loops.push(uses)
      }
      self.faces[i] = { ..f, loops, }
    }
  }
  t
}

///|
/// The body with one such arc blended.
fn blend_sector(
  body : @brep.Brep,
  pick : Int32,
  edge : Int32,
  cut : Cut,
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  let (before, _) = draft.measure()
  let e = at(draft.edges, edge)
  guard e.sector() is Some({ frame, radius, angle, }) &&
    draft.sector_caps(edge) is Some(caps) else {
    raise NotCovered("a blend of a curved edge")
  }
  let (x, y) = (frame.x_axis, frame.y_axis)
  let axis = x.cross(y)
  let corner = frame.origin + x.scale(radius)
  let (along, against) = draft.edge_faces(edge)
  let faces = [along, against]
  let (a, b, concave) = draft.flanks_of(edge, frame, corner)
  let flanks = [a, b]
  let (points, middle) = places_across(a, b, concave, corner, frame, cut)
  let (p, q) = (at(points, 0), at(points, 1))
  // the edge as it is written, so that its walls' parameters still fit
  guard e.nurbs.unwrap_or(e.curve) is RationalSpline(knots~, homogeneous~) else {
    raise NotCovered("a blend of an arc without its spline")
  }
  let (knots, net) = clipped_net(knots, homogeneous, e.interval.0, e.interval.1)
  let tolerance = BLEND_TOLERANCE * draft.tolerance
  let far = (v : @values.Vec3) => (v - frame.origin).dot(x)
  let height = (v : @values.Vec3) => (v - frame.origin).dot(axis)
  // the edge's arc carried to the place `v` of the section
  let net_at = (v : @values.Vec3, w : Double) => {
    let grow = far(v) / radius
    let to = frame.origin.scale(1.0 - grow) + axis.scale(height(v))
    net.map(h => {
      let h : @geom.HPoint = {
        x: w * (h.x * grow + to.x * h.w),
        y: w * (h.y * grow + to.y * h.w),
        z: w * (h.z * grow + to.z * h.w),
        w: w * h.w,
      }
      h
    })
  }
  let turned = (v : @values.Vec3) => {
    let r = far(v)
    frame.origin +
    axis.scale(height(v)) +
    x.scale(r * @det.cos(angle)) +
    y.scale(r * @det.sin(angle))
  }
  let vertices : Array[(Int32, Int32)] = []
  let rims : Array[Int32] = []
  for v in points {
    guard far(v) > 1.0e-6 else { raise too_large() }
    let ends = (draft.vertex(v, tolerance), draft.vertex(turned(v), tolerance))
    vertices.push(ends)
    rims.push(
      draft.edge({
        curve: match e.curve {
          Circle(frame~, ..) =>
            Circle(
              frame={ ..frame, origin: frame.origin + axis.scale(height(v)), },
              radius=far(v),
            )
          _ => RationalSpline(knots~, homogeneous=net_at(v, 1.0))
        },
        nurbs: if e.curve is Circle(..) {
          Some(RationalSpline(knots~, homogeneous=net_at(v, 1.0)))
        } else {
          None
        },
        interval: e.interval,
        ends,
        tolerance,
      }),
    )
  }
  // round the axis, then across: from the side that makes that point out of the body
  let first : Int32 = if y.cross(q - p).dot(a.out + b.out) > 0.0 {
    0
  } else {
    1
  }
  let last = 1 - first
  let (from, to) = (at(points, first), at(points, last))
  let (control, weight) = match middle {
    Some(o) => {
      guard cut is Round(r) else { raise Broken("a ball without its radius") }
      let toward = unit_of(unit_of(p - o) + unit_of(q - o))
      let weight = toward.dot(p - o) / r
      guard weight > 1.0e-3 else { raise too_large() }
      (o + toward.scale(r / weight), weight)
    }
    None => ((p + q).scale(0.5), 1.0)
  }
  // the section at each end
  let across = [0, 1].map(k => {
    let (v, w) = (at(vertices, first), at(vertices, last))
    let place = (v : @values.Vec3) => if k == 0 { v } else { turned(v) }
    draft.edge({
      curve: if middle is Some(_) {
        quarter(place(from), place(control), place(to), weight)
      } else {
        Line(start=place(from), end=place(to))
      },
      nurbs: None,
      interval: (0.0, 1.0),
      ends: if k == 0 {
        (v.0, w.0)
      } else {
        (v.1, w.1)
      },
      tolerance,
    })
  })
  // both sides cut back
  for k, f in faces {
    let ends = [
      (e.ends.0, at(vertices, k).0, at(points, k)),
      (e.ends.1, at(vertices, k).1, turned(at(points, k))),
    ]
    let ring = at(draft.faces, f).loops
      .iter()
      .find_first(l => l.iter().any(q => q.edge == edge))
    guard ring is Some(ring) else {
      raise Broken("an arc its face doesn't have")
    }
    // the edges it runs between
    let places : Array[@values.Vec2] = []
    for end in ends {
      guard ring
        .iter()
        .find_first(q => {
          q.edge != edge &&
          (
            at(draft.edges, q.edge).ends.0 == end.0 ||
            at(draft.edges, q.edge).ends.1 == end.0
          )
        })
        is Some(beside) else {
        raise Broken("an arc without its neighbours")
      }
      let t = draft.shorten(beside.edge, end.0, end.1, end.2)
      places.push(pcurve_at(beside.pcurve, t).0)
    }
    let face = at(draft.faces, f)
    let rim = at(rims, k)
    let loops : Array[Array[DUse]] = []
    for l in face.loops {
      let uses : Array[DUse] = []
      for q in l {
        uses.push(
          if q.edge != edge {
            q
          } else if face.surface is Plane(..) {
            {
              ..q,
              edge: rim,
              pcurve: plane_pcurve(face.surface, at(draft.edges, rim)),
            }
          } else {
            {
              ..q,
              edge: rim,
              pcurve: straight2(e.interval, at(places, 0), at(places, 1)),
            }
          },
        )
      }
      loops.push(uses)
    }
    check_loops_apart(loops)
    draft.faces[f] = { ..face, loops, }
  }
  // each end face gets the section between them
  for k, f in [caps.0, caps.1] {
    let face = at(draft.faces, f)
    let seam = at(across, k)
    let ends = at(draft.edges, seam).ends
    let mut found = false
    let loops : Array[Array[DUse]] = []
    for l in face.loops {
      let uses : Array[DUse] = []
      for i, q in l {
        uses.push(q)
        let v = q.end(draft)
        let next = at(l, if i + 1 == l.length() { 0 } else { i + 1 })
        if (v == ends.0 || v == ends.1) && next.start(draft) != v {
          found = true
          uses.push({
            edge: seam,
            forward: v == ends.0,
            pcurve: plane_pcurve(face.surface, at(draft.edges, seam)),
          })
        }
      }
      loops.push(uses)
    }
    guard found else { raise Broken("an end without its corner") }
    check_loops_apart(loops)
    draft.faces[f] = { ..face, loops, }
  }
  let net_a = net_at(from, 1.0)
  let net_b = net_at(to, 1.0)
  let (surface, nets) : (@brep.Surface, Array[Array[@geom.HPoint]]) = match
    (middle, cut) {
    (Some(o), Round(r)) => {
      guard far(o) > 1.0e-6 && far(control) > 1.0e-6 else { raise too_large() }
      let net_c = net_at(control, weight)
      (
        Torus(
          frame={ ..frame, origin: frame.origin + axis.scale(height(o)), },
          major_radius=far(o),
          minor_radius=r,
          tube_start=0.0,
        ),
        net_a.mapi((i, h) => [h, net_c[i], net_b[i]]),
      )
    }
    _ => {
      let rise = height(to) - height(from)
      let grow = far(to) - far(from)
      guard rise.abs() > 1.0e-9 && grow.abs() > 1.0e-9 else {
        raise NotCovered("a chamfer that comes out flat or as a cylinder")
      }
      (
        Cone(
          frame={ ..frame, origin: frame.origin + axis.scale(height(from)), },
          radius_at_origin=far(from),
          half_angle=@det.atan(grow / rise),
        ),
        net_a.mapi((i, h) => [h, net_b[i]]),
      )
    }
  }
  let one = (0.0, 1.0)
  let (u0, u1) = e.interval
  let up = (u : Double) => straight2(one, v2(u, 0.0), v2(u, 1.0))
  let flat = (v : Double) => straight2(e.interval, v2(u0, v), v2(u1, v))
  draft.faces.push({
    surface,
    nurbs: Some(
      RationalSpline(
        u_knots=knots,
        v_knots=if middle is Some(_) {
          [0.0, 0.0, 0.0, 1.0, 1.0, 1.0]
        } else {
          [0.0, 0.0, 1.0, 1.0]
        },
        homogeneous=nets,
      ),
    ),
    domain: (e.interval, one),
    loops: [
      [
        { edge: at(rims, first), forward: true, pcurve: flat(0.0), },
        { edge: at(across, 1), forward: true, pcurve: up(u1), },
        { edge: at(rims, last), forward: false, pcurve: flat(1.0), },
        { edge: at(across, 0), forward: false, pcurve: up(u0), },
      ],
    ],
    forward: true,
    from: Blend(edge~, pick~),
  })
  let ring = angle * moment_between(flanks, points, middle, corner, frame)
  let expected = if concave { before + ring } else { before - ring }
  let loose = bend_of(flanks, points, corner)
  let round = if cut is Round(r) { r } else { 0.0 }
  let center = middle.unwrap_or(corner)
  let stop = y.scale(@det.cos(angle)) - x.scale(@det.sin(angle))
  draft.check_clear([
    {
      depth: v => {
        let r = v - frame.origin
        let h = r.dot(axis)
        let flat = (r - axis.scale(h)).len()
        // how far outside the part turned through
        let (s, t) = (-r.dot(y), r.dot(stop))
        let side = if angle > PI { fmin(s, t) } else { fmax(s, t) }
        let v = x.scale(flat - radius) + axis.scale(h)
        fmax(
          side,
          section_depth(
            v,
            p - corner,
            q - corner,
            center - corner,
            round,
            loose,
          ),
        )
      },
      size: fmax((p - corner).len(), (q - corner).len()),
      seams: false,
      beside: [..faces, caps.0, caps.1],
    },
  ])
  draft.checked(v => (v - expected).abs() <= 1.0e-9 * before.abs())
}
