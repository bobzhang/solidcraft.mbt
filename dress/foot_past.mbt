// New in this port, not ported: the blend of a boss's foot that runs past an edge of the flat face
// it stands on. SolidCraft carries the face on, takes the blend all the way round, and stops it at
// the wall below that edge, which rises there to meet it, or at the wall of another boss. Here
// what the blend adds is turned round the boss's axis, cut at those walls and put on the body.

///|
fn no_foot() -> DressError {
  NotCovered("a boss's foot that isn't blended by itself")
}

///|
/// A wall that a boss's foot ends at: a flat one, or a round one with the body inside or outside.
priv enum FootStop {
  Behind(Stop)
  Within(@brep.Frame, Double)
  Without(@brep.Frame, Double)
}

///|
/// How far past the wall a place is.
fn FootStop::past(self : FootStop, p : @values.Vec3) -> Double {
  let from_axis = (frame : @brep.Frame) => {
    let d = p - frame.origin
    let axis = frame.x_axis.cross(frame.y_axis)
    (d - axis.scale(d.dot(axis))).len()
  }
  match self {
    Behind(stop) => (p - stop.point).dot(stop.normal)
    Within(frame, r) => from_axis(frame) - r
    Without(frame, r) => r - from_axis(frame)
  }
}

///|
/// The blend `cuts`, all of a circle between a flat face and a cylinder that stands on it.
fn blend_foot_past(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  guard cuts is [(pick, rim, cut)] &&
    is_rim(draft, rim) &&
    draft.convex(rim) == Some(false) else {
    raise no_foot()
  }
  let e = at(draft.edges, rim)
  guard e.curve is Circle(frame~, radius~) else { raise no_foot() }
  let (a, b) = draft.edge_faces(rim)
  let (flat, wall, first) = if at(draft.faces, a).surface is Plane(..) {
    (a, b, true)
  } else {
    (b, a, false)
  }
  // how far out on the flat face, and how far up the wall
  let (out, high) = match cut {
    Round(r) => (r, r)
    // (a chamfer's first distance is on the edge's first face)
    Flat(x, y) => if first { (x, y) } else { (y, x) }
  }
  let (_, up) = draft.flat_face(flat)
  let axis = frame.x_axis.cross(frame.y_axis)
  let center = frame.origin
  guard at(draft.faces, wall).surface is Cylinder(frame=cylinder, ..) &&
    axis.cross(up).len() < 1.0e-9 &&
    axis.cross(cylinder.x_axis.cross(cylinder.y_axis)).len() < 1.0e-9 else {
    raise no_foot()
  }
  let corner = e.ends.0
  let x = unit_of(at(draft.vertices, corner).point - center)
  guard draft.normal_of(wall, rim).dot(unit_of(e.middle() - center)) > 1.0e-3 else {
    raise no_foot()
  }
  // the wall goes up as far as the blend does
  let tall = (p : @values.Vec3) => (p - center).dot(up) > high - 1.0e-9
  for l in at(draft.faces, wall).loops {
    for q in l {
      guard q.edge != rim else { continue }
      let other = at(draft.edges, q.edge)
      for v in pair_list(other.ends) {
        guard v == corner || tall(at(draft.vertices, v).point) else {
          raise too_large()
        }
      }
      let foot = other.ends.0 == corner || other.ends.1 == corner
      guard foot || tall(other.middle()) else { raise too_large() }
    }
  }
  let outer = radius + out
  let stops : Array[FootStop] = []
  let beside : Array[Int32] = [flat, wall]
  let mut met = false
  for l in at(draft.faces, flat).loops {
    for q in l {
      guard q.edge != rim else { continue }
      let e = at(draft.edges, q.edge)
      guard e.nearest(center) < outer - 1.0e-9 else { continue }
      let (f, g) = draft.edge_faces(q.edge)
      let below = if f == flat { g } else { f }
      met = true
      beside.push(below)
      // (of an edge all under the blend SolidCraft says that the blend is larger than the faces)
      let far = (v : Int32) => {
        (at(draft.vertices, v).point - center).len() > outer
      }
      match (draft.convex(q.edge), at(draft.faces, below).surface) {
        (Some(true), Plane(..)) => {
          guard e.curve is Line(..) && (far(e.ends.0) || far(e.ends.1)) else {
            raise too_large()
          }
          let (point, normal) = draft.flat_face(below)
          guard normal.dot(up).abs() < 1.0e-9 else { raise too_large() }
          stops.push(Behind({ point, normal, face: below, }))
        }
        (Some(true), Cylinder(frame=own, radius=r)) => {
          let line = own.x_axis.cross(own.y_axis)
          // a whole hole reaches as far as its far side
          let off = center - own.origin
          let around = e.ends.0 == e.ends.1 &&
            (off - line.scale(off.dot(line))).len() + r > outer
          guard line.cross(up).len() < 1.0e-9 &&
            (far(e.ends.0) || far(e.ends.1) || around) else {
            raise too_large()
          }
          let away = e.middle() - own.origin
          let away = away - line.scale(away.dot(line))
          stops.push(
            if draft.normal_of(below, q.edge).dot(away) > 0.0 {
              Within(own, r)
            } else {
              Without(own, r)
            },
          )
        }
        // another boss has the ring in it, where it is as high
        (Some(false), _) =>
          for l in at(draft.faces, below).loops {
            for q in l {
              let e = at(draft.edges, q.edge)
              for p in [e.middle(), at(draft.vertices, e.ends.0).point] {
                let h = (p - center).dot(up)
                guard h < 1.0e-9 || h > high - 1.0e-9 || e.curve is Line(..) else {
                  raise too_large()
                }
              }
            }
          }
        _ => raise too_large()
      }
    }
  }
  guard met else { raise no_foot() }
  let mut left = no_foot()
  for part in [0.5, 0.9, 0.99] {
    let made = foot_added(
      body,
      draft,
      (center, x, up),
      (part * radius, radius, out, high),
      cut,
      stops,
      beside,
      Blend(edge=rim, pick~),
    ) catch {
      e => {
        left = e
        continue
      }
    }
    return { ..made, warning, }
  }
  raise left
}

///|
fn pair_list(ends : (Int32, Int32)) -> Array[Int32] {
  [ends.0, ends.1]
}

///|
/// The body with the ring under the blend put on it, from the radius `inner` in the boss on.
fn foot_added(
  body : @brep.Brep,
  draft : Draft,
  place : (@values.Vec3, @values.Vec3, @values.Vec3),
  sizes : (Double, Double, Double, Double),
  cut : Cut,
  stops : Array[FootStop],
  beside : Array[Int32],
  name : FaceFrom,
) -> Dressed raise DressError {
  let (center, x, up) = place
  let (inner, radius, out, high) = sizes
  let outer = radius + out
  let side : @values.Seg2 = match cut {
    Round(r) =>
      Arc(center=v2(outer, r), radius=r, start=-0.5 * PI, sweep=-0.5 * PI)
    Flat(_, _) => Line(a=v2(outer, 0.0), b=v2(radius, high))
  }
  // SolidCraft has a round that goes past an edge in two pieces, which count as one without the
  // lines between them
  let y = up.cross(x)
  let turns : Array[Double] = if cut is Round(_) && !stops.is_empty() {
    let clear = (t : Double) => {
      let p = center +
        x.scale(outer * @det.cos(t)) +
        y.scale(outer * @det.sin(t))
      stops.iter().all(s => s.past(p).abs() > 0.02 * out)
    }
    let mut t = PI
    for k in 0..<8 {
      if clear(t) {
        break
      }
      t = PI + (if k % 2 == 0 { 0.2 } else { -0.2 }) * (k / 2 + 1).to_double()
    }
    [0.0, t, 2.0 * PI]
  } else {
    [0.0, 2.0 * PI]
  }
  let mut made = body
  let mut faces : Array[FaceFrom] = Array::makei(body.faces.length(), i => {
    Operand(i)
  })
  let mut expected = draft.measure().0
  let mut added = 0.0
  for k in 1..<turns.length() {
    let from = at(turns, k - 1)
    let sweep = at(turns, k) - from
    let x = x.scale(@det.cos(from)) + y.scale(@det.sin(from))
    let ring = @primitives.revolve_region(
      { origin: center, x, y: up, },
      {
        outer: {
          segs: [
            Line(a=v2(inner, 0.0), b=v2(outer, 0.0)),
            side,
            Line(a=v2(radius, high), b=v2(inner, high)),
            Line(a=v2(inner, high), b=v2(inner, 0.0)),
          ],
        },
        holes: [],
      },
      @values.vec2_zero,
      // (turned from x towards y)
      v2(0.0, 1.0),
      sweep,
    ) catch {
      e => raise NotCovered(e.message())
    }
    let mut tool = ring.brep
    let mut kinds : Array[ToolFace] = ring.origins.map(o => {
      match o {
        Segment(segments~, ..) if segments.contains(1) => Round_
        _ => Air
      }
    })
    for stop in stops {
      let (next, now) = match stop {
        Behind(stop) => cut_behind(tool, kinds, stop, center, 4.0 * outer)
        Within(frame, r) =>
          cut_round(tool, kinds, frame, r, (center, up, high), Intersection)
        Without(frame, r) =>
          cut_round(tool, kinds, frame, r, (center, up, high), Difference)
      }
      tool = next
      kinds = now
    }
    let part = Draft::of(tool).measure().0
    let shared = Draft::of(combined(made, tool, Intersection).0).measure().0
    expected += part - shared
    added += part - shared
    let (next, from) = combined(made, tool, Union)
    let old = faces
    faces = []
    for o in from {
      match o {
        [(0, i), ..] => faces.push(at(old, i))
        [(1, i), ..] if at(kinds, i) is Round_ => faces.push(name)
        _ if k + 1 < turns.length() => faces.push(Corner(-1))
        _ => raise no_foot()
      }
    }
    made = next
  }
  guard !faces.contains(Corner(-1)) else { raise no_foot() }
  let after = Draft::of(made)
  draft.check_as_it_was(after, faces, beside)
  let (volume, _) = after.measure()
  guard added > 0.0 &&
    (volume - expected).abs() <= 1.0e-9 * expected + 1.0e-6 * added else {
    raise no_foot()
  }
  after.check_joined()
  made.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  { body: made, faces, warning: "", }
}

///|
/// The part of a ring inside or outside of a cylinder along its axis.
fn cut_round(
  tool : @brep.Brep,
  kinds : Array[ToolFace],
  frame : @brep.Frame,
  radius : Double,
  place : (@values.Vec3, @values.Vec3, Double),
  op : @boolean.Op,
) -> (@brep.Brep, Array[ToolFace]) raise DressError {
  let (center, up, high) = place
  let origin = frame.origin + up.scale((center - frame.origin).dot(up) - high)
  let x = frame.x_axis
  let round = @primitives.revolve_region(
    { origin, x, y: up, },
    {
      outer: {
        segs: [
          Line(a=v2(0.0, 0.0), b=v2(radius, 0.0)),
          Line(a=v2(radius, 0.0), b=v2(radius, 3.0 * high)),
          Line(a=v2(radius, 3.0 * high), b=v2(0.0, 3.0 * high)),
          Line(a=v2(0.0, 3.0 * high), b=v2(0.0, 0.0)),
        ],
      },
      holes: [],
    },
    @values.vec2_zero,
    v2(0.0, 1.0),
    2.0 * PI,
  ) catch {
    e => raise NotCovered(e.message())
  }
  let (next, from) = combined(tool, round.brep, op)
  let now : Array[ToolFace] = from.map(o => {
    match o {
      [(0, i), ..] => at(kinds, i)
      _ => Air
    }
  })
  (next, now)
}
