// The walk along a tangent chain is `edge_walk` of solidcore-ops/src/tangent.rs, with the angles
// crates/kernel-solidcore/src/blend.rs asks for. The rest is new in this port, not ported: the
// piece of a round or chamfer along an arc between a flat face and a cylinder square to it, a
// part of a torus or a cone, or where the round is as large as the arc a part of a ball. The
// original's engine is solidcore-ops/src/blend.rs over solidcore-blend. A round or chamfer
// larger than the arc has the patch of solidcore-blend's blend_corner/tight_corner.rs, by the
// control net its first comment gives.

///|
/// Edges that turn less than this at a vertex run on into each other: 2 degrees.
const CHAIN_ANGLE : Double = 0.03490658503988659

///|
/// What the strip along an arc has besides a straight one's: the strip's own `d`, `normals`,
/// `into` and `center` are those at its start.
priv struct Arc {
  /// The edge's circle, about `axis`, the strip running right-handed round it.
  center : @values.Vec3
  axis : @values.Vec3
  radius : Double
  angle : Double
  /// The edge along the strip as a rational quadratic over [0, 1].
  knots : Array[Double]
  net : Array[@geom.HPoint]
  /// The side on the flat face, 0 or 2, and the radius of the contact there: 0 where the round
  /// is as large as the arc.
  flat : Int32
  flat_radius : Double
  /// Where the blend is larger than the arc: the point on the flat face, at the blend's distance
  /// from both walls beside the arc's, that the piece comes to.
  apex : @values.Vec3?
  /// Its surface's own net, where an end of the strip isn't square.
  wide : Wide?
  /// At the end of the strip.
  last : Slice
}

///|
/// A blend's section square to its edge.
priv struct Slice {
  d : @values.Vec3
  concave : Bool
  normals : (@values.Vec3, @values.Vec3)
  into : (@values.Vec3, @values.Vec3)
  back : (Double, Double)
  weight : Double
  center : @values.Vec3
  turn : Double
}

///|
/// The section seen from the other end: the sides change places, as does the way along.
fn Slice::turned(self : Slice) -> Slice {
  {
    ..self,
    d: -self.d,
    normals: (self.normals.1, self.normals.0),
    into: (self.into.1, self.into.0),
    back: (self.back.1, self.back.0),
  }
}

///|
/// Whether the strip's contact with its flat face is one point.
fn Strip::has_pole(self : Strip) -> Bool {
  self.arc is Some(a) && a.flat_radius == 0.0
}

///|
/// The unit way along an edge at one of its ends, from start to end.
fn DEdge::way(self : DEdge, at_end : Bool) -> @values.Vec3 raise DressError {
  let (_, d) = curve_at(
    self.nurbs.unwrap_or(self.curve),
    if at_end {
      self.interval.1
    } else {
      self.interval.0
    },
  )
  unit_of(d)
}

///|
/// The unit way along an edge that leaves vertex `v`, one of its ends.
fn DEdge::leaving(self : DEdge, v : Int32) -> @values.Vec3 raise DressError {
  if self.ends.0 == v {
    self.way(false)
  } else {
    -self.way(true)
  }
}

///|
/// How far edge `f` turns from edge `e` at the vertex they share.
fn Draft::turn_at(
  self : Draft,
  e : Int32,
  f : Int32,
  v : Int32,
) -> Double raise DressError {
  let a = at(self.edges, e).leaving(v)
  let b = at(self.edges, f).leaving(v)
  @det.atan2(a.cross(b).len(), -a.dot(b))
}

///|
/// Whether an edge's faces make a ridge at its middle, by their outward normals; `None` where
/// they run on into each other.
fn Draft::convex(self : Draft, edge : Int32) -> Bool? raise DressError {
  let (along, against) = self.edge_faces(edge)
  let e = at(self.edges, edge)
  let (_, d) = curve_at(
    e.nurbs.unwrap_or(e.curve),
    0.5 * (e.interval.0 + e.interval.1),
  )
  let na = self.normal_of(along, edge)
  let nb = self.normal_of(against, edge)
  let turn = na.cross(nb).dot(unit_of(d))
  if turn.abs() < 1.0e-6 {
    None
  } else {
    Some(turn > 0.0)
  }
}

///|
/// The picked edges, then every other that continues one of them smoothly, with its pick;
/// without the creases between two rounds if `past_creases`.
fn chain_of(
  draft : Draft,
  picked : Array[(Int32, Int32)],
  past_creases~ : Bool = false,
) -> Array[(Int32, Int32)] raise DressError {
  let hidden = draft.hidden_edges()
  let on_vertex : Array[Array[Int32]] = draft.vertices.map(_ => [])
  for i, e in draft.edges {
    at(on_vertex, e.ends.0).push(i)
    if e.ends.1 != e.ends.0 {
      at(on_vertex, e.ends.1).push(i)
    }
  }
  let out = picked.copy()
  let taken : Map[Int32, Bool] = Map([])
  for p in picked {
    taken[p.1] = true
  }
  let mut next = 0
  while out.get(next) is Some((pick, e)) {
    next += 1
    let ends = at(draft.edges, e).ends
    if ends.0 == ends.1 {
      continue
    }
    for v in [ends.0, ends.1] {
      for f in at(on_vertex, v) {
        if taken.contains(f) || at(hidden, f) {
          continue
        }
        let other = at(draft.edges, f).ends
        if other.0 == other.1 || draft.turn_at(e, f, v) >= CHAIN_ANGLE {
          continue
        }
        let faces = draft.edge_faces(f)
        if at(draft.faces, faces.0).surface is Plane(..) ||
          at(draft.faces, faces.1).surface is Plane(..) {
          if (draft.convex(e), draft.convex(f)) is (Some(a), Some(b)) && a != b {
            continue
          }
          taken[f] = true
          out.push((pick, f))
        } else if past_creases &&
          at(draft.edges, e).curve is Line(..) &&
          draft.edge_faces(e) is (a, b) &&
          at(draft.faces, a).surface is Plane(..) &&
          at(draft.faces, b).surface is Plane(..) &&
          at(draft.faces, faces.0).surface is Cylinder(..) &&
          at(draft.faces, faces.1).surface is Cylinder(..) {
          // between two earlier rounds: `blend_in_turn` rounds it with the edge, or nothing does
          continue
        } else {
          // the original stops where such a crease closes, which this port doesn't decide
          raise NotCovered(CURVED_CHAIN)
        }
      }
    }
  }
  out
}

///|
/// The first face of each edge's chamfer: `own` of the edge, but along a chain of `edges` the
/// one its earliest edge has.
fn first_faces(
  draft : Draft,
  edges : Array[Int32],
  own : (Int32) -> Int32 raise DressError,
) -> Array[Int32] raise DressError {
  let out : Array[Int32?] = edges.map(_ => None)
  for start in 0..<edges.length() {
    if at(out, start) is Some(_) {
      continue
    }
    out[start] = Some(own(at(edges, start)))
    let queue = [start]
    let mut next = 0
    while queue.get(next) is Some(k) {
      next += 1
      let e = at(edges, k)
      guard at(out, k) is Some(first) else { continue }
      let ends = at(draft.edges, e).ends
      for j, f in edges {
        if at(out, j) is Some(_) {
          continue
        }
        let other = at(draft.edges, f).ends
        for v in [ends.0, ends.1] {
          if (other.0 == v || other.1 == v) &&
            at(out, j) is None &&
            draft.turn_at(e, f, v) < CHAIN_ANGLE {
            let faces = draft.edge_faces(f)
            let between = shared(draft.edge_faces(e), faces)
            out[j] = Some(
              if between == first {
                between
              } else if faces.0 == between {
                faces.1
              } else {
                faces.0
              },
            )
            queue.push(j)
          }
        }
      }
    }
  }
  let found : Array[Int32] = []
  for f in out {
    guard f is Some(f) else { raise Broken("a chamfer without its first face") }
    found.push(f)
  }
  found
}

///|
/// The rational quadratic arc `angle` round from `x` towards `y`, in quarters or less, over
/// [0, 1].
fn arc_net(
  center : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
  radius : Double,
  angle : Double,
) -> (Array[Double], Array[@geom.HPoint]) {
  let mut pieces = 1
  while angle > (PI / 2.0 + 1.0e-9) * pieces.to_double() && pieces < 8 {
    pieces += 1
  }
  let step = angle / pieces.to_double()
  let w = @det.cos(0.5 * step)
  let place = (a : Double, r : Double) => {
    center + x.scale(r * @det.cos(a)) + y.scale(r * @det.sin(a))
  }
  let knots = [0.0, 0.0, 0.0]
  let net = [weighted(place(0.0, radius), 1.0)]
  for i in 0..<pieces {
    let a = step * i.to_double()
    net.push(weighted(place(a + 0.5 * step, radius / w), w))
    net.push(weighted(place(a + step, radius), 1.0))
    let k = if i + 1 == pieces {
      1.0
    } else {
      (i + 1).to_double() / pieces.to_double()
    }
    knots.push(k)
    knots.push(k)
  }
  knots.push(1.0)
  (knots, net)
}

///|
/// The strip along an arc between a flat face and a cylinder square to it.
fn arc_strip(
  draft : Draft,
  pick : Int32,
  edge : Int32,
  cut : Cut,
  first : Int32?,
) -> Strip raise DressError {
  let e = at(draft.edges, edge)
  guard e.curve is Circle(frame~, radius~) && e.ends.0 != e.ends.1 else {
    raise NotCovered("a blend of a curved edge")
  }
  let (along, against) = draft.edge_faces(edge)
  let (flat, wall) = match
    (at(draft.faces, along).surface, at(draft.faces, against).surface) {
    (Plane(..), Cylinder(..)) => (along, against)
    (Cylinder(..), Plane(..)) => (against, along)
    _ =>
      raise NotCovered(
        "a blend of an arc between other than a flat face and a cylinder",
      )
  }
  let center = frame.origin
  let (_, n) = draft.flat_face(flat)
  guard at(draft.faces, wall).surface is Cylinder(frame=around, radius=wide) else {
    raise Broken("a cylinder that isn't")
  }
  let axis = frame.x_axis.cross(frame.y_axis)
  let off = center - around.origin
  guard axis.cross(n).len() < 1.0e-9 &&
    n.cross(around.x_axis.cross(around.y_axis)).len() < 1.0e-9 &&
    (off - n.scale(off.dot(n))).len() < 1.0e-6 &&
    (wide - radius).abs() < 1.0e-6 else {
    raise NotCovered("a blend of an arc that isn't square to its cylinder")
  }
  let start = at(draft.vertices, e.ends.0).point
  let end = at(draft.vertices, e.ends.1).point
  let x0 = unit_of(start - center)
  let d0 = e.way(false)
  let round = unit_of(x0.cross(d0))
  let x1 = unit_of(end - center)
  let angle = @det.atan2(x0.cross(x1).dot(round), x0.dot(x1))
  let angle = if angle <= 0.0 { angle + 2.0 * PI } else { angle }
  let middle = unit_of(e.middle() - center)
  let bulge = if draft.normal_of(wall, edge).dot(middle) > 0.0 {
    1.0
  } else {
    -1.0
  }
  let section = (x : @values.Vec3, d : @values.Vec3) => {
    let w = x.scale(bulge)
    if flat == along {
      section_of(d, n, w, cut)
    } else {
      section_of(d, w, n, cut)
    }
  }
  let a = section(x0, d0)
  let b = section(x1, e.way(true))
  let faces = if a.concave && cut is Round(_) {
    (against, along)
  } else {
    (along, against)
  }
  // the edge as it is written, so that its wall's parameters still fit
  let (knots, net) = match e.nurbs {
    Some(RationalSpline(knots~, homogeneous~)) if knots.get(0) ==
      Some(e.interval.0) &&
      knots.last() == Some(e.interval.1) &&
      homogeneous.length() == knots.length() - 3 => {
      let run = e.interval.1 - e.interval.0
      (knots.map(k => (k - e.interval.0) / run), homogeneous.copy())
    }
    _ => arc_net(center, x0, d0, radius, angle)
  }
  let flips = first is Some(f) && f != faces.0
  let turns = if flips { (b.turned(), a.turned()) } else { (a, b) }
  let sides = if flips { (faces.1, faces.0) } else { faces }
  let (knots, net) = if flips {
    (knots.rev().map(k => 1.0 - k), net.rev())
  } else {
    (knots, net)
  }
  let s = turns.0
  let side = if sides.0 == flat { 0 } else { 2 }
  let back = if side == 0 { s.back.0 } else { s.back.1 }
  let into = if side == 0 { s.into.0 } else { s.into.1 }
  let from = if flips { x1 } else { x0 }
  let flat_radius = radius + (if into.dot(from) > 0.0 { back } else { -back })
  let size = fmax(radius, 1.0)
  let pole = flat_radius < 1.0e-9 * size
  let tight = flat_radius <= -1.0e-9 * size
  // the original has this corner for equal legs alone
  guard !tight || s.back.0 == s.back.1 else { raise too_large() }
  // the ball's own patch needs its arc in one piece
  let (knots, net) = if pole && net.length() != 3 {
    if tight && angle < PI - 1.0e-3 {
      let half = 0.5 * angle
      let c = @det.cos(half)
      let to = (a : Double) => from.scale(@det.cos(a)) + s.d.scale(@det.sin(a))
      (
        [0.0, 0.0, 0.0, 1.0, 1.0, 1.0],
        [
          weighted(center + from.scale(radius), 1.0),
          weighted(center + to(half).scale(radius / c), c),
          weighted(center + to(angle).scale(radius), 1.0),
        ],
      )
    } else {
      arc_net(center, from, s.d, radius, angle)
    }
  } else {
    (knots, net)
  }
  guard !pole || (angle < PI - 1.0e-3 && net.length() == 3) else {
    raise NotCovered("a round as large as a half circle it follows")
  }
  {
    pick,
    edge,
    cut,
    concave: s.concave,
    d: s.d,
    start: if flips {
      end
    } else {
      start
    },
    length: radius * angle,
    faces: sides,
    normals: s.normals,
    into: s.into,
    back: s.back,
    weight: s.weight,
    center: s.center,
    turn: s.turn,
    ends: [],
    reversed: flips,
    bent: None,
    smooth: None,
    arc: Some({
      center,
      axis: if flips {
        -round
      } else {
        round
      },
      radius,
      angle,
      knots,
      net,
      flat: side,
      flat_radius: if pole {
        0.0
      } else {
        flat_radius
      },
      apex: if tight {
        let half = 0.5 * angle
        let toward = from.scale(@det.cos(half)) + s.d.scale(@det.sin(half))
        Some(center + toward.scale(flat_radius / @det.cos(half)))
      } else {
        None
      },
      wide: None,
      last: turns.1,
    }),
  }
}

///|
/// The strip's section at its start or end, and the edge's point there.
fn Strip::section_at(
  self : Strip,
  end : Int32,
) -> (Slice, @values.Vec3) raise DressError {
  let own : Slice = {
    d: self.d,
    concave: self.concave,
    normals: self.normals,
    into: self.into,
    back: self.back,
    weight: self.weight,
    center: self.center,
    turn: self.turn,
  }
  match self.arc {
    Some(a) =>
      if end == 0 {
        (own, self.start)
      } else {
        let h = at(a.net, a.net.length() - 1)
        (a.last, v3(h.x, h.y, h.z).scale(1.0 / h.w))
      }
    None =>
      (
        own,
        if end == 0 {
          self.start
        } else {
          self.start + self.d.scale(self.length)
        },
      )
  }
}

///|
/// The strip's contacts with sides 0 and 1 at its start or end, for a strip along an arc.
fn Strip::arc_ends(
  self : Strip,
  arc : Arc,
  end : Int32,
) -> (@values.Vec3, @values.Vec3) raise DressError {
  let (section, corner) = self.section_at(end)
  let a = corner + section.into.0.scale(section.back.0)
  let b = corner + section.into.1.scale(section.back.1)
  let level = match self.ends.get(end) {
    Some({ level: Some(level), .. }) => {
      let (_, _, back) = self.side_values(level.flat)
      Some((level.track)(back))
    }
    _ => None
  }
  match (level, arc.apex) {
    (Some(p), _) | (None, Some(p)) =>
      if arc.flat == 0 {
        (p, b)
      } else {
        (a, p)
      }
    _ => (a, b)
  }
}

///|
/// The control points of the arc's contact on a side, times `scale`.
fn Arc::contact_net(
  self : Arc,
  back : (Double, Double),
  into : (@values.Vec3, @values.Vec3),
  side : Int32,
  scale : Double,
  net~ : Array[@geom.HPoint] = self.net,
) -> Array[@geom.HPoint] {
  if side == self.flat && self.apex is Some(p) {
    return net.map(h => weighted(p, scale * h.w))
  }
  // on the flat face the arc closer to or farther from its axis, on the wall moved along it
  let (grow, shift) = if side == self.flat {
    (self.flat_radius / self.radius, @values.vec3_zero)
  } else if side == 0 {
    (1.0, into.0.scale(back.0))
  } else {
    (1.0, into.1.scale(back.1))
  }
  let c = self.center
  net.map(h => {
    let w = h.w
    let p : @geom.HPoint = {
      x: scale * (c.x * w + (h.x - c.x * w) * grow + shift.x * w),
      y: scale * (c.y * w + (h.y - c.y * w) * grow + shift.y * w),
      z: scale * (c.z * w + (h.z - c.z * w) * grow + shift.z * w),
      w: scale * w,
    }
    p
  })
}

///|
/// The arc's contact edge on a side.
fn Strip::arc_contact(
  self : Strip,
  arc : Arc,
  side : Int32,
  ends : (Int32, Int32),
  tolerance : Double,
) -> DEdge raise DressError {
  let (knots, net) = match arc.wide {
    Some(wide) if side == arc.flat => {
      let (_, _, back) = self.side_values(side)
      let (a, b) = self.angles_at(arc, back)
      let net = arc.contact_net(self.back, self.into, side, 1.0, net=wide.net)
      let (a, b) = (wide.parameter(a), wide.parameter(b))
      guard b - a > 1.0e-6 else { raise too_large() }
      clipped_net(wide.knots, net, fmax(a, 0.0), fmin(b, 1.0))
    }
    _ => (arc.knots, arc.contact_net(self.back, self.into, side, 1.0))
  }
  let interval = (at(knots, 0), at(knots, knots.length() - 1))
  let first = at(net, 0)
  let first = v3(first.x, first.y, first.z).scale(1.0 / first.w)
  let up = (first - arc.center).dot(arc.axis)
  let origin = arc.center + arc.axis.scale(up)
  let x_axis = unit_of(
    if arc.wide is Some(_) && side == arc.flat {
      first - origin
    } else {
      self.start - arc.center
    },
  )
  {
    curve: Circle(
      frame={ origin, x_axis, y_axis: arc.axis.cross(x_axis), },
      radius=if side == arc.flat { arc.flat_radius } else { arc.radius },
    ),
    nurbs: Some(RationalSpline(knots~, homogeneous=net)),
    interval,
    ends,
    tolerance,
  }
}

///|
/// The spline form of the piece along an arc: from side 0 to side 1, then along the strip.
fn Strip::arc_form(self : Strip, arc : Arc) -> @brep.Surface raise DressError {
  let (knots, own) = match arc.wide {
    Some(wide) => (wide.knots, wide.net)
    None => (arc.knots, arc.net)
  }
  let net = (side, k) => arc.contact_net(self.back, self.into, side, k, net=own)
  if self.smooth is Some(smooth) {
    let (a, b) = (net(0, 1.0), net(2, 1.0))
    let rows : Array[Array[@geom.HPoint]] = Array::makei(8, _ => [])
    for k, h in own {
      for i, p in smooth.net(at(a, k), h, at(b, k)) {
        at(rows, i).push(p)
      }
    }
    return RationalSpline(
      u_knots=smooth_knots(),
      v_knots=knots,
      homogeneous=rows,
    )
  }
  match self.cut {
    Round(_) =>
      RationalSpline(u_knots=[0.0, 0.0, 0.0, 1.0, 1.0, 1.0], v_knots=knots, homogeneous=[
        net(0, 1.0),
        own.map(h => {
          let p : @geom.HPoint = {
            x: h.x * self.weight,
            y: h.y * self.weight,
            z: h.z * self.weight,
            w: h.w * self.weight,
          }
          p
        }),
        net(2, 1.0),
      ])
    Flat(_, _) =>
      RationalSpline(u_knots=[0.0, 0.0, 1.0, 1.0], v_knots=knots, homogeneous=[
        net(0, 1.0),
        net(2, 1.0),
      ])
  }
}

///|
/// The torus, cone or ball of the piece along an arc. `faces`: the operand's faces of sides 0
/// and 1; `wall_uv`: the start of its contact in the cylinder's parameters.
fn Strip::arc_surface(
  self : Strip,
  arc : Arc,
  faces : (DFace, DFace),
  wall_uv : @values.Vec2,
) -> @brep.Surface raise DressError {
  if arc.apex is Some(_) || self.smooth is Some(_) {
    return self.arc_form(arc)
  }
  match self.cut {
    Round(r) if arc.wide is Some(wide) => {
      let up = self.center.dot(arc.axis)
      let x0 = unit_of(self.start - arc.center)
      let x_axis = x0.scale(@det.cos(wide.low)) +
        arc.axis.cross(x0).scale(@det.sin(wide.low))
      Torus(
        frame={
          origin: arc.center + arc.axis.scale(up),
          x_axis,
          y_axis: arc.axis.cross(x_axis),
        },
        major_radius=arc.radius + self.center.dot(x0),
        minor_radius=r,
        tube_start=0.0,
      )
    }
    Round(r) => {
      let center = self.start + self.center
      let sides : Array[((Json, Double), @values.Vec2)] = []
      for side, face in [faces.0, faces.1] {
        let contact = self.point(side * 2, 0.0)
        let uv = if face.surface is Plane(origin~, u_axis~, v_axis~) {
          on_plane(origin, u_axis, v_axis, contact)
        } else {
          wall_uv
        }
        sides.push((support(face, center, contact), uv))
      }
      Blend(definition=torus_definition(r, center, sides, along_v=true))
    }
    Flat(_, _) => {
      let x_axis = unit_of(self.start - arc.center)
      let (into, back) = if arc.flat == 0 {
        (self.into.1, self.back.1)
      } else {
        (self.into.0, self.back.0)
      }
      let origin = arc.center + into.scale(back)
      let high = (arc.center - origin).dot(arc.axis)
      Cone(
        frame={ origin, x_axis, y_axis: arc.axis.cross(x_axis), },
        radius_at_origin=arc.radius,
        half_angle=if high > 0.0 {
          @det.atan2(arc.flat_radius - arc.radius, high)
        } else {
          -@det.atan2(arc.flat_radius - arc.radius, -high)
        },
      )
    }
  }
}

///|
/// The face of a piece along an arc. `contacts`: its contact edges' numbers, side 0's first.
fn Strip::arc_face(
  self : Strip,
  arc : Arc,
  faces : (DFace, DFace),
  wall_uv : @values.Vec2,
  contacts : (Int32, Int32),
  edges : Array[DEdge],
  rolling~ : Bool = false,
) -> DFace raise DressError {
  let e0 = at(self.ends, 0)
  let e1 = at(self.ends, 1)
  let from = Blend(edge=self.edge, pick=self.pick)
  if self.has_pole() && arc.apex is None && self.cut is Round(r) {
    // the ball stands still: from the flat face's one point down to the arc on the wall
    let out = if self.concave { -1.0 } else { 1.0 }
    let pick = (s : Slice) => {
      if arc.flat == 0 {
        (s.normals.0.scale(out), s.normals.1.scale(out))
      } else {
        (s.normals.1.scale(out), s.normals.0.scale(out))
      }
    }
    let (a, start) = pick(self.section_at(0).0)
    let (_, end) = pick(self.section_at(1).0)
    let down = (e : StripEnd) => e.outward == (arc.flat == 0)
    let contact = if arc.flat == 0 { contacts.1 } else { contacts.0 }
    let first = a.dot(start.cross(end)) < 0.0
    let (b, c, eb, ec) = if first {
      (start, end, e0, e1)
    } else {
      (end, start, e1, e0)
    }
    let ball = ball_face(
      0,
      self.start + self.center,
      r,
      [a, b, c],
      [(eb.edge, down(eb)), (contact, first), (ec.edge, !down(ec))],
      self.concave,
    )
    let surface = if rolling {
      self.arc_surface(arc, faces, wall_uv)
    } else {
      ball.surface
    }
    return { ..ball, surface, from, }
  }
  let one = (0.0, 1.0)
  // the parameter along the strip of a place by its angle
  let along = (p : @values.Vec3) => {
    let a = arc.angle_of(self.start, p)
    match arc.wide {
      Some(wide) => wide.parameter(a)
      None => a / arc.angle
    }
  }
  let v_of = (square : Double) => {
    match arc.wide {
      Some(wide) => wide.parameter(square * arc.angle)
      None => square
    }
  }
  let across = (e : StripEnd, v : Double) => {
    if e.level is Some(level) {
      return self.level_pcurve(level, e.outward, along)
    }
    let v = v_of(v)
    if e.outward {
      straight2(one, v2(0.0, v), v2(1.0, v))
    } else {
      straight2(one, v2(1.0, v), v2(0.0, v))
    }
  }
  let line = (u : Double) => {
    guard arc.wide is Some(wide) else {
      return straight2(one, v2(u, 0.0), v2(u, 1.0))
    }
    let e = at(edges, if u == 0.0 { contacts.0 } else { contacts.1 })
    if (u == 0.0) == (arc.flat == 0) {
      let (a, b) = e.interval
      return straight2(e.interval, v2(u, a), v2(u, b))
    }
    // the wall's own arc keeps the wall's parameters
    let v_at = (t : Double) => {
      let (p, _) = curve_at(e.nurbs.unwrap_or(e.curve), t)
      along(p)
    }
    let (a, b) = (v_at(0.0), v_at(1.0))
    let mut off = 0.0
    for i in 1..<8 {
      let t = i.to_double() / 8.0
      off = fmax(off, (v_at(t) - (a + (b - a) * t)).abs())
    }
    if off < 1.0e-12 {
      straight2(one, v2(u, a), v2(u, b))
    } else {
      let breaks = distinct(arc.knots).filter(k => k > 0.0 && k < 1.0)
      for a in wide.joints() {
        if a > 1.0e-9 && a < arc.angle - 1.0e-9 {
          let x = unit_of(self.start - arc.center)
          let down = if arc.flat == 0 {
            self.into.1.scale(self.back.1)
          } else {
            self.into.0.scale(self.back.0)
          }
          let (t, _) = e.parameter_of(
            arc.center +
            down +
            x.scale(arc.radius * @det.cos(a)) +
            arc.axis.cross(x).scale(arc.radius * @det.sin(a)),
          )
          if !breaks.iter().any(k => (k - t).abs() < 1.0e-6) {
            breaks.push(t)
          }
        }
      }
      breaks.sort()
      let (knots, points) = fitted(t => v3(u, v_at(t), 0.0), breaks~)
      Spline(knots~, points=points.map(p => v2(p.x, p.y)))
    }
  }
  let uses : Array[DUse] = [
    { edge: e0.edge, forward: e0.outward, pcurve: across(e0, 0.0), },
    { edge: contacts.1, forward: true, pcurve: line(1.0), },
    { edge: e1.edge, forward: !e1.outward, pcurve: across(e1, 1.0), },
    { edge: contacts.0, forward: false, pcurve: line(0.0), },
  ]
  let pole = if self.has_pole() {
    if arc.flat == 0 {
      contacts.0
    } else {
      contacts.1
    }
  } else {
    -1
  }
  let uses = uses.filter(q => q.edge != pole)
  {
    surface: self.arc_surface(arc, faces, wall_uv),
    nurbs: if arc.apex is Some(_) || self.smooth is Some(_) {
      None
    } else {
      Some(self.arc_form(arc))
    },
    domain: (one, one),
    loops: [uses],
    forward: !(self.concave && self.cut is Round(_)),
    from,
  }
}

///|
/// The volume between an arc edge and its blend, by Pappus.
fn Strip::arc_volume(self : Strip, arc : Arc) -> Double {
  if arc.apex is Some(p) {
    // over the plan between the arc and the point: at the part x of the way from the point to
    // the arc, the depth's 1 - sqrt(1 - x^2) of a round, or its x of a chamfer
    let r = (p - arc.center).len()
    let half = 0.5 * arc.angle
    let plan = arc.radius * r * @det.sin(half) +
      0.5 * arc.radius * arc.radius * arc.angle
    let deep = if arc.flat == 0 { self.back.1 } else { self.back.0 }
    return plan * deep * (if self.cut is Round(_) { 1.0 } else { 2.0 }) / 3.0
  }
  let toward = if arc.flat_radius > arc.radius { 1.0 } else { -1.0 }
  if self.smooth is Some(smooth) {
    let (a, b) = self.back
    let (wide, m) = if arc.flat == 0 {
      (a, smooth.moments.0)
    } else {
      (b, smooth.moments.1)
    }
    return arc.angle * a * b * (arc.radius * smooth.area + toward * wide * m)
  }
  match self.cut {
    Round(r) => {
      let side = -toward
      let square = r * r * (arc.flat_radius + side * r / 2.0)
      let disc = PI *
        r *
        r /
        4.0 *
        (arc.flat_radius + side * 4.0 * r / (3.0 * PI))
      arc.angle * (square - disc)
    }
    Flat(a, b) =>
      arc.angle *
      0.5 *
      a *
      b *
      (arc.radius + (arc.flat_radius - arc.radius) / 3.0)
  }
}
