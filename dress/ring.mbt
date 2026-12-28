// New in this port, not ported: rounds and chamfers of a whole circle between two of a flat
// face, a cylinder and a cone about one axis (a flat face and a cylinder are `rim.mbt`'s): a
// torus or a cone. In a plane through the axis both sides are straight. The original's engine is
// solidcore-ops/src/blend.rs over solidcore-blend.

///|
/// Whether an edge is a circle this file blends.
fn is_ring(draft : Draft, edge : Int32) -> Bool raise DressError {
  let e = at(draft.edges, edge)
  guard e.curve is Circle(frame~, ..) && e.ends.0 == e.ends.1 else {
    return false
  }
  let axis = frame.x_axis.cross(frame.y_axis)
  let about = (f : @brep.Frame) => {
    let to = f.origin - frame.origin
    f.x_axis.cross(f.y_axis).cross(axis).len() < 1.0e-9 &&
    to.cross(axis).len() < 1.0e-6
  }
  let (a, b) = draft.edge_faces(edge)
  let mut flats = 0
  for f in [a, b] {
    match at(draft.faces, f).surface {
      Plane(..) => {
        guard draft.flat_face(f).1.cross(axis).len() < 1.0e-9 else {
          return false
        }
        flats += 1
      }
      Cylinder(frame~, ..) => if !about(frame) { return false }
      Cone(frame~, ..) => if !about(frame) { return false }
      _ => return false
    }
  }
  flats < 2
}

///|
/// The outward normal of a face where one of its edges starts.
fn Draft::normal_from(
  self : Draft,
  face : Int32,
  edge : Int32,
) -> @values.Vec3 raise DressError {
  let f = at(self.faces, face)
  for l in f.loops {
    for q in l {
      if q.edge == edge {
        let (uv, _) = pcurve_at(q.pcurve, at(self.edges, edge).interval.0)
        let (_, su, sv) = surface_at(f.nurbs.unwrap_or(f.surface), uv.x, uv.y)
        let n = unit_of(su.cross(sv))
        return if f.forward { n } else { -n }
      }
    }
  }
  raise Broken("a face without its edge")
}

///|
/// The body with one such circle blended.
fn blend_ring(
  body : @brep.Brep,
  pick : Int32,
  edge : Int32,
  cut : Cut,
  past? : Array[Int32],
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  let (before, _) = draft.measure()
  let e = at(draft.edges, edge)
  guard e.curve is Circle(frame~, radius~) else {
    raise NotCovered("a blend of a curve that isn't a circle")
  }
  let (x, y) = (frame.x_axis, frame.y_axis)
  let axis = x.cross(y)
  let corner = at(draft.vertices, e.ends.0).point
  guard (corner - (frame.origin + x.scale(radius))).len() < 1.0e-6 else {
    raise NotCovered("a rim that doesn't start at its frame")
  }
  let (along, against) = draft.edge_faces(edge)
  let s = section_of(
    y,
    draft.normal_from(along, edge),
    draft.normal_from(against, edge),
    cut,
  )
  if cut is Flat(a, b) && a == b {
    // The original refuses a chamfer whose ball, on both faces at its contacts, is past the axis
    // ("the chamfer's offset does not fit a face it runs along").
    let open = 1.0 + s.normals.0.dot(s.normals.1)
    // the tangent of half the angle between the normals
    let half = ((2.0 - open) / open).sqrt()
    let ball = a / half
    let lean = (s.normals.0 + s.normals.1).dot(x) * ball / open
    guard open > 1.0e-9 &&
      radius + (if s.concave { lean } else { -lean }) > 1.0e-6 else {
      raise NotCovered("a chamfer round a rim whose ball is past the axis")
    }
  }
  if cut is Flat(a, b) && a != b {
    check_offsets(
      [
        { out: s.normals.0, into: s.into.0, arc: None, crossing: false, },
        { out: s.normals.1, into: s.into.1, arc: None, crossing: false, },
      ],
      [corner + s.into.0.scale(a), corner + s.into.1.scale(b)],
      corner,
      frame,
      if s.concave {
        1.0
      } else {
        -1.0
      },
    )
  }
  let faces = if s.concave && cut is Round(_) {
    [against, along]
  } else {
    [along, against]
  }
  let tolerance = BLEND_TOLERANCE * draft.tolerance
  let intos = [s.into.0, s.into.1]
  let backs = [s.back.0, s.back.1]
  let points = [0, 1].map(k => corner + intos[k].scale(backs[k]))
  // past a side narrower than the blend, its place is taken by the face beyond
  let over = match past {
    Some(taken) => draft.past_ring(edge, s, faces, points, cut, taken)
    None => None
  }
  // the rim each side is cut back from
  let old = [edge, edge]
  if over is Some(o) {
    faces[o.side] = o.beyond
    points[o.side] = o.point
    old[o.side] = o.rim
  }
  let places : Array[(@values.Vec3, Double)] = []
  let vertices : Array[Int32] = []
  let rims : Array[Int32] = []
  for p in points {
    let r = p - frame.origin
    let center = frame.origin + axis.scale(r.dot(axis))
    let far = r.dot(x)
    guard far > 1.0e-6 else { raise too_large() }
    places.push((center, far))
    let v = draft.vertex(p, tolerance)
    vertices.push(v)
    rims.push(draft.edge(circle_edge(center, x, y, far, v, tolerance)))
  }
  // each side cut back to its new rim
  for k, f in faces {
    let face = at(draft.faces, f)
    let edge = at(old, k)
    let e = at(draft.edges, edge)
    // whether the new rim runs as the old one does
    let same = e.curve is Circle(frame=f, ..) && f.y_axis.dot(y) > 0.0
    guard place_of(face.loops, l => l.iter().any(q => q.edge == edge))
      is Some(which) else {
      raise Broken("a rim its face doesn't have")
    }
    let ring = at(face.loops, which)
    let loops = face.loops.copy()
    if face.surface is Plane(..) {
      guard ring is [use_] else {
        raise NotCovered("a rim that is part of a longer loop")
      }
      loops[which] = [
        {
          edge: at(rims, k),
          forward: use_.forward == same,
          pcurve: plane_pcurve(face.surface, at(draft.edges, at(rims, k))),
        },
      ]
      check_loops_apart(loops)
      draft.faces[f] = { ..face, loops, }
      continue
    }
    let count = ring.length()
    guard place_of(ring, q => q.edge == edge) is Some(p) else {
      raise Broken("a rim its wall doesn't have")
    }
    let last = at(ring, (p + count - 1) % count)
    let next = at(ring, (p + 1) % count)
    // (three where the wall runs to a point, which is no edge)
    guard count >= 3 && last.edge == next.edge && last.edge != edge else {
      raise NotCovered("a rim without a seam")
    }
    let seam = at(draft.edges, next.edge)
    guard seam.curve is Line(start~, end~) && seam.nurbs is None else {
      raise NotCovered("a wall with a curved seam")
    }
    let run = end - start
    let p_new = at(points, k)
    let t = (p_new - start).dot(run) / run.dot(run)
    guard (start + run.scale(t) - p_new).len() < 1.0e-9 * (1.0 + radius) else {
      raise NotCovered("a wall whose seam doesn't run along it")
    }
    let v = at(vertices, k)
    let trimmed = if seam.ends.1 == e.ends.0 {
      { ..seam, interval: (seam.interval.0, t), ends: (seam.ends.0, v), }
    } else {
      { ..seam, interval: (t, seam.interval.1), ends: (v, seam.ends.1), }
    }
    guard trimmed.interval.1 - trimmed.interval.0 > 1.0e-9 else {
      raise too_large()
    }
    draft.edges[next.edge] = trimmed
    let a = pcurve_at(last.pcurve, t).0
    let b = pcurve_at(next.pcurve, t).0
    loops[which] = ring.mapi((i, q) => {
      if i == p {
        let forward = q.forward == same
        let (a, b) = if forward { (a, b) } else { (b, a) }
        { edge: rims[k], forward, pcurve: straight2((0.0, 1.0), a, b), }
      } else {
        q
      }
    })
    for i, q in at(loops, which) {
      if q.edge == next.edge {
        at(loops, which)[i] = {
          ..q,
          pcurve: recut(q.pcurve, trimmed.interval),
        }
      }
    }
    check_loops_apart(loops)
    draft.faces[f] = { ..face, loops, }
  }
  // round the axis, then across: from the side that makes that point out of the body
  let (p, q) = (at(points, 0), at(points, 1))
  let out = s.normals.0 + s.normals.1
  let first : Int32 = if y.cross(q - p).dot(out) > 0.0 { 0 } else { 1 }
  let last = 1 - first
  let (from, to) = (at(points, first), at(points, last))
  let (control, weight) = match over {
    Some(o) => (o.control, o.weight)
    None => (corner, s.weight)
  }
  let seam = draft.edge({
    curve: match cut {
      Round(_) => quarter(from, control, to, weight)
      Flat(_, _) => Line(start=from, end=to)
    },
    nurbs: None,
    interval: (0.0, 1.0),
    ends: (at(vertices, first), at(vertices, last)),
    tolerance,
  })
  let one = (0.0, 1.0)
  let up = (u : Double) => straight2(one, v2(u, 0.0), v2(u, 1.0))
  let flat = (v : Double) => straight2(one, v2(0.0, v), v2(1.0, v))
  let net_of = (k : Int32) => {
    let (c, r) = at(places, k)
    circle_net(c, x, y, r)
  }
  let net_a = net_of(first)
  let net_b = net_of(last)
  let net_c = match over {
    Some(o) => {
      let r = o.control - frame.origin
      let wide = r.dot(x)
      guard wide > 1.0e-6 else { raise too_large() }
      circle_net(frame.origin + axis.scale(r.dot(axis)), x, y, wide)
    }
    None => circle_net(frame.origin, x, y, radius)
  }
  let net = net_a.mapi((i, h) => {
    match cut {
      Round(_) => [h, net_c[i].scale(weight), net_b[i]]
      Flat(_, _) => [h, net_b[i]]
    }
  })
  let (center, wide) = at(places, first)
  let surface : @brep.Surface = match cut {
    Round(r) => {
      let o = corner + s.center - frame.origin
      let major = o.dot(x)
      guard major > 1.0e-6 else { raise too_large() }
      Torus(
        frame={
          origin: frame.origin + axis.scale(o.dot(axis)),
          x_axis: x,
          y_axis: y,
        },
        major_radius=major,
        minor_radius=r,
        tube_start=0.0,
      )
    }
    Flat(_, _) => {
      let rise = (to - from).dot(axis)
      let grow = (to - from).dot(x)
      guard rise.abs() > 1.0e-9 && grow.abs() > 1.0e-9 else {
        raise NotCovered("a chamfer that comes out flat or as a cylinder")
      }
      Cone(
        frame={ origin: center, x_axis: x, y_axis: y, },
        radius_at_origin=wide,
        half_angle=@det.atan(grow / rise),
      )
    }
  }
  let beside = faces.copy()
  if over is Some(o) {
    draft.faces.remove(o.dead) |> ignore
    for k, f in beside {
      if f > o.dead {
        beside[k] = f - 1
      }
    }
  }
  draft.faces.push({
    surface,
    nurbs: Some(
      RationalSpline(
        u_knots=quarter_knots(1.0),
        v_knots=match cut {
          Round(_) => [0.0, 0.0, 0.0, 1.0, 1.0, 1.0]
          Flat(_, _) => [0.0, 0.0, 1.0, 1.0]
        },
        homogeneous=net,
      ),
    ),
    domain: (one, one),
    loops: [
      [
        { edge: at(rims, first), forward: true, pcurve: flat(0.0), },
        { edge: seam, forward: true, pcurve: up(1.0), },
        { edge: at(rims, last), forward: false, pcurve: flat(1.0), },
        { edge: seam, forward: false, pcurve: up(0.0), },
      ],
    ],
    forward: true,
    from: Blend(edge~, pick~),
  })
  // the ring between the corner and the blend, by Pappus: areas times the way round
  let far = (v : @values.Vec3) => (v - frame.origin).dot(x)
  let piece = (a : @values.Vec3, b : @values.Vec3, c : @values.Vec3) => {
    0.5 * (b - a).cross(c - a).len() * (far(a) + far(b) + far(c)) / 3.0
  }
  let moment = match cut {
    _ if over is Some(past) => {
      // the ridges between the new rims, less what is between the arc and its chord
      let (start, end) = if past.side == 0 { (q, p) } else { (p, q) }
      let whole = piece(start, corner, past.corner) +
        piece(start, past.corner, end)
      match cut {
        Round(r) => {
          let o = corner + s.center
          let half = 0.5 *
            @det.atan2((p - o).cross(q - o).len(), (p - o).dot(q - o))
          let toward = unit_of(past.control - o)
          whole +
          piece(p, q, o) -
          half *
          r *
          r *
          far(o + toward.scale(2.0 * r * @det.sin(half) / (3.0 * half)))
        }
        Flat(_, _) => whole
      }
    }
    Round(r) => {
      let o = corner + s.center
      let half = 0.5 * s.turn
      let toward = unit_of(corner - o)
      let sector = half * r * r
      piece(corner, p, o) +
      piece(corner, q, o) -
      sector * far(o + toward.scale(2.0 * r * @det.sin(half) / (3.0 * half)))
    }
    Flat(_, _) => piece(corner, p, q)
  }
  let ring = 2.0 * PI * moment
  let expected = if s.concave { before + ring } else { before - ring }
  draft.check_clear([
    rim_taken(
      frame.origin,
      axis,
      x,
      radius,
      p - corner,
      q - corner,
      s.center,
      if cut is Round(r) {
        r
      } else {
        0.0
      },
      beside,
    ),
  ])
  draft.checked(v => (v - expected).abs() <= 1.0e-9 * before.abs())
}

///|
/// A blend round a rim past one of its sides.
priv struct PastRing {
  /// The side, its face that is gone, that face's far rim and the point of it at the seam.
  side : Int32
  dead : Int32
  rim : Int32
  corner : @values.Vec3
  /// The face beyond, and where the blend ends on it.
  beyond : Int32
  point : @values.Vec3
  /// Where the tangents at an arc's ends meet, and the arc's weight.
  control : @values.Vec3
  weight : Double
}

///|
/// The far side of a face between two rims, where a blend of one of them runs over it: the
/// face is gone, and the blend ends where its section meets the face beyond. (The app was asked
/// about bevels at the end of a post and of a bore; the face beyond is always across a ridge.)
fn Draft::past_ring(
  self : Draft,
  edge : Int32,
  s : Slice,
  faces : Array[Int32],
  points : Array[@values.Vec3],
  cut : Cut,
  taken : Array[Int32],
) -> PastRing? raise DressError {
  let corner = at(self.vertices, at(self.edges, edge).ends.0).point
  let intos = [s.into.0, s.into.1]
  let backs = [s.back.0, s.back.1]
  let mut found : PastRing? = None
  for k, f in faces {
    // two rims and at most a seam between them
    let mut rim : Int32? = None
    let mut seams = 0
    for l in at(self.faces, f).loops {
      for q in l {
        let e = at(self.edges, q.edge)
        if q.edge == edge {
          continue
        }
        if e.ends.0 == e.ends.1 && e.curve is Circle(..) && rim is None {
          rim = Some(q.edge)
        } else {
          seams += 1
        }
      }
    }
    guard rim is Some(rim) && (seams == 0 || seams == 2) else { continue }
    let into = at(intos, k)
    let far = at(self.vertices, at(self.edges, rim).ends.0).point
    let wide = (far - corner).dot(into)
    if wide >= at(backs, k) + 1.0e-7 {
      continue
    }
    guard wide > 1.0e-6 &&
      wide < at(backs, k) - 1.0e-7 &&
      (far - corner - into.scale(wide)).len() < 1.0e-9 * (1.0 + corner.len()) &&
      found is None &&
      !s.concave &&
      is_ring(self, rim) &&
      // the original refuses it where the far rim is blended too
      !taken.contains(f) &&
      at(self.edges, rim).curve is Circle(frame~, ..) else {
      raise too_large()
    }
    let (along, against) = self.edge_faces(rim)
    let next = section_of(
      frame.y_axis,
      self.normal_from(along, rim),
      self.normal_from(against, rim),
      Flat(1.0, 1.0),
    )
    let (beyond, on) = if along == f {
      (against, next.into.1)
    } else {
      (along, next.into.0)
    }
    guard !next.concave && beyond != at(faces, 1 - k) else { raise too_large() }
    let start = at(points, 1 - k)
    let end = at(points, k)
    let (point, control, weight) = match cut {
      Flat(_, _) => {
        // the chamfer's straight side and the face's
        let run = end - start
        let n = s.d
        let den = run.cross(on).dot(n)
        guard den.abs() > 1.0e-9 * run.len() else { raise too_large() }
        let t = (far - start).cross(on).dot(n) / den
        let u = (far - start).cross(run).dot(n) / den
        guard t > 0.0 && t < 1.0 && u > 1.0e-7 else { raise too_large() }
        let p = far + on.scale(u)
        (p, p, 1.0)
      }
      Round(r) => {
        let o = corner + s.center
        let rel = far - o
        let b = rel.dot(on)
        let left = b * b - (rel.dot(rel) - r * r)
        guard left > 0.0 else { raise too_large() }
        let mut point : @values.Vec3? = None
        for u in [-b - left.sqrt(), -b + left.sqrt()] {
          let q = far + on.scale(u)
          let turn = (a : @values.Vec3, b : @values.Vec3) => {
            (a - o).cross(b - o).dot(s.d)
          }
          if u > 1.0e-7 &&
            turn(start, q) * turn(q, end) > 0.0 &&
            (q - o).dot(start + end - o - o) > 0.0 {
            guard point is None else { raise too_large() }
            point = Some(q)
          }
        }
        guard point is Some(q) else { raise too_large() }
        let middle = unit_of(start - o + (q - o))
        let weight = middle.dot(start - o) / r
        guard weight > 1.0e-3 else { raise too_large() }
        (q, o + middle.scale(r / weight), weight)
      }
    }
    found = Some({
      side: k,
      dead: f,
      rim,
      corner: far,
      beyond,
      point,
      control,
      weight,
    })
  }
  guard found is Some(_) else { raise too_large() }
  found
}
