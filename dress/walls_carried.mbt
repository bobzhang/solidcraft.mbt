// The rounds of solidcore-ops/src/blend/wall_carried_down.rs, planned in solidcore-blend's file of
// that name: edges of a flat face that run on smoothly into the foot of a taller round wall, as the
// top edges of a lever's web do, whose rounds are still under a wall at an edge's other end. The
// original builds each such end apart, in a wedge that starts at the touch point, and so asks more
// of the body than the round itself does, and the part of the wall inside the wedge becomes a face
// of the round's. Here the round is built as any other; what is asked is asked first, and the
// wall's part is taken off it after. The two limits that depend on how the original's solver takes
// such an end, PARTED_FROM and WEDGED_FROM, were found by asking the reference application (levers
// of radius 4 to 25).

///|
/// How far down the walls are carried below the flat face, and how far above it they have to
/// stand, both as shares of the radius.
const CARRIED : Double = 1.25

///|
const STANDING : Double = 1.5

///|
/// The largest radius that is built so, as a share of the wall's.
const CARRIED_MOST : Double = 0.2

///|
/// From this share of the wall's radius on the wedge leaves a face on the wall.
const PARTED_FROM : Double = 1.0 / 12.0

///|
/// Below this share of the wall's radius the original doesn't manage the piece in the wedge.
const WEDGED_FROM : Double = 1.0 / 28.0

///|
/// An end of a picked straight edge where it touches the foot of a round wall.
priv struct TouchEnd {
  pick : Int32
  edge : Int32
  wall : Int32
  touch : @values.Vec3
  /// Along the edge from there, and into the flat face.
  ahead : @values.Vec3
  into : @values.Vec3
  up : @values.Vec3
  radius : Double
  /// How far along the edge the wedge reaches.
  long : Double
}

///|
fn one_way(a : @values.Vec3, b : @values.Vec3) -> Bool {
  a.dot(b) > 0.0 && a.cross(b).len() <= 1.0e-4
}

///|
/// Whether a wall stands upright on a flat face, by the original's measure.
fn stands(surface : @brep.Surface, up : @values.Vec3) -> Bool raise DressError {
  match surface {
    Plane(u_axis~, v_axis~, ..) =>
      unit_of(u_axis.cross(v_axis)).dot(up).abs() <= 1.0e-4
    Cylinder(frame~, ..) =>
      frame.x_axis.cross(frame.y_axis).cross(up).len() <= 1.0e-4
    _ => false
  }
}

///|
/// The end of picked edge `edge` at its vertex `v`, if it is such a one: `top` the flat face,
/// `side` the wall below the edge, `r` the round's radius, `near` how far
/// apart two places are two.
fn Draft::touch_end(
  self : Draft,
  pick : Int32,
  edge : Int32,
  v : Int32,
  top : Int32,
  side : Int32,
  r : Double,
  near : Double,
) -> TouchEnd? raise DressError {
  let e = at(self.edges, edge)
  guard e.curve is Line(..) else { return None }
  let touch = at(self.vertices, v).point
  let up = self.flat_face(top).1
  let ahead = e.leaving(v)
  let out = self.normal_of(side, edge)
  let into = -out
  for l in at(self.faces, top).loops {
    for q in l {
      let g = at(self.edges, q.edge)
      guard q.edge != edge && (g.ends.0 == v || g.ends.1 == v) else { continue }
      guard self.both_faces(q.edge) is Some((a, b)) else { continue }
      let wall = if a == top { b } else { a }
      guard wall != side &&
        at(self.faces, wall).surface is Cylinder(frame~, radius~) &&
        stands(at(self.faces, wall).surface, up) &&
        one_way(g.leaving(v), ahead) else {
        continue
      }
      // the wall curves away from the edge into the flat face
      let center = frame.origin + up.scale((touch - frame.origin).dot(up))
      guard one_way(unit_of(center - touch), into) &&
        self.normal_of(wall, q.edge).dot(g.middle() - center) > 0.0 else {
        continue
      }
      let far = (w : Int32) => (at(self.vertices, w).point - touch).len()
      let long = fmin(
        fmax(0.5 * r, (0.02 * r * radius).sqrt()),
        0.5 *
        fmin(
          far(if e.ends.0 == v { e.ends.1 } else { e.ends.0 }),
          far(if g.ends.0 == v { g.ends.1 } else { g.ends.0 }),
        ),
      )
      guard r <= CARRIED_MOST * radius && r >= 8.0e-4 * radius && long > 0.0 else {
        return None
      }
      // as wide at its end that the original's booleans tell the wall from the side
      guard long * long / (2.0 * radius) >= 10.0 * near * (1.0 - 1.0e-9) else {
        return None
      }
      // the body goes on behind it, below the flat face and above
      let turn = 0.5 * long / radius
      let back = center -
        into.scale(radius * @det.cos(turn)) -
        ahead.scale(radius * @det.sin(turn))
      for high in [-r, r] {
        let p = back + up.scale(high)
        guard self.faces
          .iter()
          .any(f => {
            f.surface is Cylinder(..) && (f.holds(p) catch { _ => false })
          }) else {
          return None
        }
      }
      return Some({ pick, edge, wall, touch, ahead, into, up, radius, long, })
    }
  }
  None
}

///|
/// The ends that the original builds in wedges of their own, none where it builds the rounds as
/// any other. Refused where it has no room for the wedges.
fn Draft::touch_ends(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
) -> Array[TouchEnd] raise DressError {
  // (asked, the app builds the round of one edge alone as any other)
  guard cuts is [(_, first, Round(r)), _, ..] else { return [] }
  // one flat face all the edges lie on, every wall below them upright
  let mut ground : (@values.Vec3, @values.Vec3, Array[(Int32, Int32)])? = None
  guard self.both_faces(first) is Some((a, b)) else { return [] }
  for top in [a, b] {
    guard ground is None && at(self.faces, top).surface is Plane(..) else {
      continue
    }
    let (level, up) = self.flat_face(top)
    let sides : Array[(Int32, Int32)] = []
    for c in cuts {
      guard c.2 is Round(x) && x == r else { return [] }
      guard self.both_faces(c.1) is Some((a, b)) else { return [] }
      for (top, side) in [(a, b), (b, a)] {
        if at(self.faces, top).surface is Plane(..) &&
          self.flat_face(top) is (o, n) &&
          one_way(n, up) &&
          (o - level).dot(up).abs() < 1.0e-6 &&
          stands(at(self.faces, side).surface, up) {
          sides.push((top, side))
          break
        }
      }
    }
    if sides.length() == cuts.length() {
      ground = Some((level, up, sides))
    }
  }
  guard ground is Some((level, up, sides)) else { return [] }
  let mut low = at(self.vertices, 0).point
  let mut high = low
  for e in self.edges {
    let (a, b) = e.interval
    for k in 0..<=8 {
      let t = a + (b - a) * k.to_double() / 8.0
      let p = curve_at(e.nurbs.unwrap_or(e.curve), t).0
      low = v3(fmin(low.x, p.x), fmin(low.y, p.y), fmin(low.z, p.z))
      high = v3(fmax(high.x, p.x), fmax(high.y, p.y), fmax(high.z, p.z))
    }
  }
  let near = fmax(1.0e-7 * (high - low).len(), 1.0e-4)
  let ends : Array[TouchEnd] = []
  let mut under : Int32? = None
  for i, c in cuts {
    let (top, side) = at(sides, i)
    let e = at(self.edges, c.1)
    guard e.curve is Line(..) else { continue }
    for v in [e.ends.0, e.ends.1] {
      // an end of the picked chain
      if cuts
        .iter()
        .any(o => {
          o.1 != c.1 &&
          self.edges.get(o.1) is Some(o) &&
          (o.ends.0 == v || o.ends.1 == v)
        }) {
        continue
      }
      guard self.touch_end(c.0, c.1, v, top, side, r, near) is Some(end) else {
        continue
      }
      ends.push(end)
      let far = at(
          self.vertices,
          if e.ends.0 == v {
            e.ends.1
          } else {
            e.ends.0
          },
        ).point
      if under is None && !at(self.faces, top).holds(far + end.into.scale(r)) {
        under = Some(c.1)
      }
    }
  }
  guard under is Some(edge) else { return [] }
  let no_room = () => {
    let p = at(self.edges, edge).middle()
    let place = "(\{decimals(p.x, 3)}, \{decimals(p.y, 3)}, \{decimals(p.z, 3)})"
    Refused(
      "the fillet is larger than the faces beside its edges allow, at the edge at \{place}: the blend runs off a face into the material",
    )
  }
  guard ends.iter().all(e => r >= WEDGED_FROM * e.radius) else {
    raise no_room()
  }
  // everything on the flat face stands upright far enough up
  let high = STANDING * r
  for f in self.faces {
    if stands(f.surface, up) {
      continue
    }
    let mut low = @double.infinity
    let mut top = @double.neg_infinity
    for l in f.loops {
      for q in l {
        let e = at(self.edges, q.edge)
        let (a, b) = e.interval
        for k in 0..<8 {
          let t = a + (b - a) * k.to_double() / 8.0
          let p = curve_at(e.nurbs.unwrap_or(e.curve), t).0
          let z = (p - level).dot(up)
          low = fmin(low, z)
          top = fmax(top, z)
        }
      }
    }
    guard top <= 1.0e-6 || low >= high - 1.0e-6 else { raise no_room() }
  }
  // and the walls below go down as far
  for end in ends {
    let side = at(sides, place_of(cuts, c => c.1 == end.edge).unwrap_or(0)).1
    for s in [0.0, end.long] {
      let p = end.touch + end.ahead.scale(s) - up.scale(CARRIED * r)
      guard at(self.faces, side).holds(p) else { raise no_room() }
    }
  }
  ends
}

///|
/// `made`, the wall's part in each end's wedge a face of its own.
fn walls_parted(
  made : Dressed,
  ends : Array[TouchEnd],
  r : Double,
) -> Dressed raise DressError {
  let ends = ends.filter(e => {
    r >= PARTED_FROM * e.radius * (1.0 - 1.0e-9) && r <= CARRIED_MOST * e.radius
  })
  guard !ends.is_empty() else { return made }
  let read = Draft::hollow(made.body)
  let (volume, _) = read.measure()
  let draft = {
    ..read,
    faces: read.faces.mapi((i, f) => { ..f, from: at(made.faces, i), }),
  }
  for end in ends {
    draft.part_wall(end, r)
  }
  draft.checked(
    v => (v - volume).abs() <= 1.0e-9 * volume.abs(),
    warning=made.warning,
  )
}

///|
/// The part of the wall above the round, from the touch point as far as `end`'s wedge.
fn Draft::part_wall(
  self : Draft,
  end : TouchEnd,
  r : Double,
) -> Unit raise DressError {
  let no = () => NotCovered("a wall's part beside a round")
  let foot = end.touch - end.up.scale(r)
  // where the round leaves the wall, from the touch point on
  let mut found : (Int32, Int32, Bool)? = None
  for i, f in self.faces {
    guard f.from is Operand(w) && w == end.wall else { continue }
    for l in f.loops {
      for q in l {
        let e = at(self.edges, q.edge)
        guard self.both_faces(q.edge) is Some((a, b)) &&
          at(self.faces, if a == i { b } else { a }).from is Blend(edge~, ..) &&
          edge == end.edge else {
          continue
        }
        for first in [true, false] {
          let v = if first { e.ends.0 } else { e.ends.1 }
          if (at(self.vertices, v).point - foot).len() < 1.0e-5 {
            guard found is None else { raise no() }
            found = Some((i, q.edge, first))
          }
        }
      }
    }
  }
  guard found is Some((wall, crease, first)) else { raise no() }
  // cut where the wedge ends
  let e = at(self.edges, crease)
  let curve = e.nurbs.unwrap_or(e.curve)
  let far = (t : Double) => {
    (curve_at(curve, t).0 - end.touch).dot(end.ahead) - end.long
  }
  let (t0, t1) = e.interval
  let mut lo = if first { t0 } else { t1 }
  let mut hi = if first { t1 } else { t0 }
  guard far(lo) < 0.0 && far(hi) > 0.0 else { raise no() }
  for _ in 0..<60 {
    let m = 0.5 * (lo + hi)
    if far(m) < 0.0 {
      lo = m
    } else {
      hi = m
    }
  }
  let next = self.split(crease, 0.5 * (lo + hi))
  let near = if first { crease } else { next }
  let piece = at(self.edges, near)
  let (from, cut) = if first {
    piece.ends
  } else {
    (piece.ends.1, piece.ends.0)
  }
  // up from both of its ends to the flat face's height, and along the wall between
  let tolerance = piece.tolerance
  let raised = (v : Int32) => {
    let p = at(self.vertices, v).point
    p + end.up.scale((end.touch - p).dot(end.up))
  }
  let (p, q) = (raised(from), raised(cut))
  let (a, b) = (self.vertex(p, tolerance), self.vertex(q, tolerance))
  let line = (v : Int32, w : Int32) => {
    let curve : @brep.Curve = Line(
      start=at(self.vertices, v).point,
      end=at(self.vertices, w).point,
    )
    self.edge({
      curve,
      nurbs: None,
      interval: (0.0, 1.0),
      ends: (v, w),
      tolerance,
    })
  }
  let up = line(from, a)
  let down = line(b, cut)
  let center = end.touch + end.into.scale(end.radius)
  let x = unit_of(p - center)
  let y = unit_of(q - center - x.scale((q - center).dot(x)))
  let half = unit_of(unit_of(q - center) + x)
  let c = half.dot(x)
  let radius = (p - center).len()
  let arc : @brep.Curve = RationalSpline(knots=[0.0, 0.0, 0.0, 1.0, 1.0, 1.0], homogeneous=[
    weighted(p, 1.0),
    weighted(center + half.scale(radius / c), c),
    weighted(q, 1.0),
  ])
  let over = self.edge({
    curve: Circle(frame={ origin: center, x_axis: x, y_axis: y, }, radius~),
    nurbs: Some(arc),
    interval: (0.0, 1.0),
    ends: (a, b),
    tolerance,
  })
  let face = at(self.faces, wall)
  let laid = (edge : Int32, forward : Bool) => {
    ({ edge, forward, pcurve: face.laid(at(self.edges, edge)), } : DUse)
  }
  let path = [laid(up, true), laid(over, true), laid(down, true)]
  let back = path.rev().map(q => ({ ..q, forward: !q.forward, } : DUse))
  let mut inner : Array[DUse]? = None
  let loops = face.loops.map(l => {
    let out : Array[DUse] = []
    for q in l {
      if q.edge != near {
        out.push(q)
      } else if q.forward == first {
        // from the touch point on
        out.append(path)
        inner = Some([q, ..back])
      } else {
        out.append(back)
        inner = Some([q, ..path])
      }
    }
    out
  })
  guard inner is Some(inner) else { raise no() }
  self.faces[wall] = { ..face, loops, }
  // the original's is a spline of its own there, which nothing takes together with the wall again
  self.faces.push({
    ..face,
    surface: refitted(face.nurbs.unwrap_or(face.surface)),
    nurbs: None,
    loops: [inner],
    from: Blend(edge=end.edge, pick=end.pick),
  })
}
