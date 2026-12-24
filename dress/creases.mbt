// New in this port, not ported: where a blend of `canal_build.mbt` turns along its edge, and the
// faces it is in there. The rule is the original's: a round is split where one of its rails has
// a kink (solidcore-kernel/src/surface/procedural_blend.rs `rail_creases`, and
// solidcore-blend/src/blend/fillet_executive/session/law_corners.rs `split_at_rail_creases`), a
// chamfer where its chord creases (`chord_creases`).

///|
/// Half a degree, in radians: what turns less is smooth (`ANG_TOL_DEG` of solidcore-kernel's
/// geom/tol.rs).
const CREASE_ANGLE : Double = 0.008726646259971648

///|
/// A part of a blend between two creases, or between one and an end: its rail on the flat face
/// and the one on the wall, each by its interval and its edge; the edges across it at its start
/// and its end where those are creases.
priv struct CanalPart {
  on_flat : ((Double, Double), Int32)
  on_wall : ((Double, Double), Int32)
  low : (Double, Int32)?
  high : (Double, Int32)?
}

///|
/// Where along the blend, in order, it turns.
fn Canal::creases(self : Canal, ribs : Ribs) -> Array[Double] raise DressError {
  let out : Array[Double] = []
  for s in self.breaks() {
    let slopes = (points : Array[@values.Vec3]) => {
      let rail : @brep.Curve = Spline(knots=ribs.knots, points~)
      (
        curve_at(clipped(rail, 0.0, s), s).1,
        curve_at(clipped(rail, s, 1.0), s).1,
      )
    }
    let (p0, p1) = slopes(ribs.p)
    let (q0, q1) = slopes(ribs.q)
    let turns = (a : @values.Vec3, b : @values.Vec3) => {
      @det.atan2(a.cross(b).len(), a.dot(b)) > CREASE_ANGLE
    }
    let turned = match self.cut {
      Round(_) => turns(p0, p1) || turns(q0, q1)
      Flat(_, _) => {
        let k = self.station(s)
        let chord = k.q - k.p
        let normal = (a : @values.Vec3, b : @values.Vec3, w : Double) => {
          chord.cross(a.scale(1.0 - w) + b.scale(w))
        }
        [0.0, 0.5, 1.0]
        .iter()
        .any(w => turns(normal(p0, q0, w), normal(p1, q1, w)))
      }
    }
    if turned {
      out.push(s)
    }
  }
  out
}

///|
/// The rails of a blend and the edges across it at its creases. `on_flat`, `on_wall`: from where
/// to where its rails run; `low`, `high`: its ends.
fn Draft::stretches(
  self : Draft,
  c : Canal,
  ribs : Ribs,
  on_flat : (Double, Double),
  on_wall : (Double, Double),
  low : CanalEnd,
  high : CanalEnd,
  tolerance : Double,
) -> Array[CanalPart] raise DressError {
  let rail = (points : Array[@values.Vec3], r : (Double, Double), ends) => {
    guard r.1 - r.0 > 1.0e-6 else { raise too_large() }
    self.edge({
      curve: clipped(Spline(knots=ribs.knots, points~), r.0, r.1),
      nurbs: None,
      interval: r,
      ends,
      tolerance,
    })
  }
  let out : Array[CanalPart] = []
  let mut from = (on_flat.0, on_wall.0)
  let mut start = low.vertices
  let mut across : (Double, Int32)? = None
  let add = (to : (Double, Double), ends : (Int32, Int32), next) => {
    let (r, s) = ((from.0, to.0), (from.1, to.1))
    out.push({
      on_flat: (r, rail(ribs.p, r, (start.0, ends.0))),
      on_wall: (s, rail(ribs.q, s, (start.1, ends.1))),
      low: across,
      high: next,
    })
    from = to
    start = ends
    across = next
  }
  for s in c.creases(ribs) {
    if s <= fmin(on_flat.0, on_wall.0) || s >= fmax(on_flat.1, on_wall.1) {
      continue
    }
    // Where the wall itself ends neither rail has a kink inside it. All parts lie on one surface
    // and count as one face, so another cut from that corner would not show.
    if (s - on_wall.0).abs() < 1.0e-9 || (s - on_wall.1).abs() < 1.0e-9 {
      continue
    }
    // (the end cuts across the line it turns along)
    guard s > fmax(on_flat.0, on_wall.0) + 1.0e-6 &&
      s < fmin(on_flat.1, on_wall.1) - 1.0e-6 else {
      raise NotCovered("a blend that turns where it ends")
    }
    for end in [low, high] {
      guard end.parts.is_empty() && end.on_face is None else {
        raise NotCovered("a blend that turns before a corner or a curved face")
      }
    }
    let k = c.station(s)
    let ends = (self.vertex(k.p, tolerance), self.vertex(k.q, tolerance))
    let edge = self.edge({
      curve: match c.cut {
        Round(_) => quarter(k.p, k.m, k.q, k.w)
        Flat(_, _) => Line(start=k.p, end=k.q)
      },
      nurbs: None,
      interval: (0.0, 1.0),
      ends,
      tolerance,
    })
    add((s, s), ends, Some((s, edge)))
  }
  add((on_flat.1, on_wall.1), high.vertices, None)
  out
}

///|
/// A spline wall whose lines across are straight, longer along them by `more` at both ends: on
/// from there straight, along its slope, as the original extends a spline's surface (`G1R`:
/// solidcore-kernel/src/surface/offset_surface.rs). `swapped`: along its second parameter. The
/// wall as it is where its lines across don't all go on at one weight.
fn longer_wall(
  surface : @brep.Surface,
  swapped : Bool,
  more : Double,
) -> @brep.Surface raise DressError {
  let (u_knots, v_knots, net) = match surface {
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (u_knots, v_knots, homogeneous)
    Spline(u_knots~, v_knots~, points~) =>
      (u_knots, v_knots, points.map(row => row.map(p => weighted(p, 1.0))))
    _ => return surface
  }
  // each line along
  let (knots, lines) = if swapped {
    (v_knots, net)
  } else {
    (u_knots, turned_net(net))
  }
  let mut made = knots
  let out : Array[Array[@geom.HPoint]] = []
  for line in lines {
    guard longer_line(knots, line, more) is Some((k, l)) else { return surface }
    guard longer_line(k.rev().map(k => -k), l.rev(), more) is Some((k, l)) else {
      return surface
    }
    made = k.rev().map(k => -k)
    out.push(l.rev())
  }
  if swapped {
    RationalSpline(u_knots~, v_knots=made, homogeneous=out)
  } else {
    RationalSpline(u_knots=made, v_knots~, homogeneous=turned_net(out))
  }
}

///|
fn turned_net(
  net : Array[Array[@geom.HPoint]],
) -> Array[Array[@geom.HPoint]] raise DressError {
  let out : Array[Array[@geom.HPoint]] = []
  for j in 0..<at(net, 0).length() {
    let line : Array[@geom.HPoint] = []
    for row in net {
      line.push(at(row, j))
    }
    out.push(line)
  }
  out
}

///|
/// A spline curve that goes on straight for `more` of its parameter past its end; none where its
/// weights change there.
fn longer_line(
  knots : Array[Double],
  net : Array[@geom.HPoint],
  more : Double,
) -> (Array[Double], Array[@geom.HPoint])? raise DressError {
  let n = net.length()
  let degree = knots.length() - n - 1
  guard degree >= 1 && n >= 2 else { return None }
  let end = at(knots, n)
  guard at(knots, knots.length() - 1) == end else { return None }
  let last = at(net, n - 1)
  let before = at(net, n - 2)
  guard (last.w - before.w).abs() <= 1.0e-12 * last.w.abs() else { return None }
  let span = end - at(knots, n - 1)
  guard span > 0.0 else { return None }
  // the slope is `degree / span` times the last leg, and a point of the new piece is each
  // `more / degree` farther along it
  let step = more / span
  let points = net.copy()
  for i in 1..<=degree {
    let far = step * i.to_double()
    let on = (a : Double, b : Double) => b + (b - a) * far
    points.push({
      x: on(before.x, last.x),
      y: on(before.y, last.y),
      z: on(before.z, last.z),
      w: last.w,
    })
  }
  let made = knots[:knots.length() - 1].to_owned()
  for _ in 0..<=degree {
    made.push(end + more)
  }
  Some((made, points))
}
