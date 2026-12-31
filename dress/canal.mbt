// New in this port, not ported: rounds and chamfers of curved edges between a flat face and one
// curved wall (a slanted rim of a cylinder, the rim of a wall over a spline), and of the straight
// ones that run on from them. The blend is a
// spline surface through sections, each at one parameter of the wall. What a section is comes
// from the original: a round's ball touches both faces; a chamfer keeps its two setbacks at
// every section, by the angle its faces make there (solidcore-kernel/src/surface/
// procedural_blend/chamfer.rs and solidcore-blend/src/blend/fillet_executive/session/
// two_offsets.rs), so it joins the feet of the point `r_1` and `r_2` off the two faces.

///|
/// One curved edge between a flat face and a wall. Across the wall, `across` is the parameter
/// that leads away from the edge, `along` the other.
priv struct Canal {
  edge : Int32
  cut : Cut
  flat : Int32
  wall : Int32
  surface : @brep.Surface
  /// Whether `along` is the wall's second parameter.
  swapped : Bool
  /// Whether the wall's natural normal points out of the body.
  forward : Bool
  /// Whether the wall's lines across are straight.
  ruled : Bool
  /// The flat face's plane, its normal out of the body.
  origin : @values.Vec3
  normal : @values.Vec3
  /// Whether the edge is a ridge.
  convex : Bool
  /// Which way `across` leads into the wall.
  inward : Double
  /// `along` at the edge's start and end; the blend's own parameter runs from 0 to 1 over
  /// `from`..`to`, which is longer where an end isn't square.
  start : Double
  end : Double
  from : Double
  to : Double
  /// The edge's `across`, by its own way from start to end.
  guess : (Double) -> Double raise DressError
  /// The two offsets a chamfer keeps all along its chain, else none: it keeps its setbacks.
  held : (Double, Double)?
  /// Whether a chamfer beside a wall without straight lines keeps its setbacks at every section,
  /// as the faces lean on each other at its feet there.
  by_feet : Bool
  /// What the wall itself has of `along`; its surface here may go on past it.
  whole : (Double, Double)
  /// The same of `across`, where the surface here goes on past that too.
  own : (Double, Double)?
  found : Map[Int64, Station_]
}

///|
/// A blend's section.
priv struct Station_ {
  /// On the edge, on the flat face, on the wall.
  e : @values.Vec3
  p : @values.Vec3
  q : @values.Vec3
  /// A round's middle control point, and its weight.
  m : @values.Vec3
  w : Double
  along : Double
  across_e : Double
  across_q : Double
}

///|
const BETWEEN_CURVED : String = "a blend of an edge between curved faces"

///|
/// A place on the wall, how it changes along and across, and its outward normal.
fn Canal::wall_at(
  self : Canal,
  along : Double,
  across : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3, @values.Vec3) raise DressError {
  let read = (across : Double) => {
    let (p, a, b) = if self.swapped {
      let (p, su, sv) = surface_at(self.surface, across, along)
      (p, sv, su)
    } else {
      surface_at(self.surface, along, across)
    }
    let n = unit_of(a.cross(b))
    (p, a, b, if self.forward == self.swapped { -n } else { n })
  }
  let (us, vs) = surface_breaks(self.surface)
  let knots = if self.swapped { us } else { vs }
  let low = at(knots, 0)
  let high = at(knots, knots.length() - 1)
  if across >= low && across <= high {
    return read(across)
  }
  // on past the wall's end along its straight line, where it doesn't twist
  let (p0, a0, b0, n0) = read(low)
  let (p1, a1, b1, n1) = read(high)
  // (one that does only by what the search for its own edge is out by)
  let past = if across < low { across - low } else { across - high }
  if self.ruled && past.abs() <= 1.0e-6 * (high - low) {
    let (p, a, b) = if across < low { (p0, a0, b0) } else { (p1, a1, b1) }
    let a = a + (a1 - a0).scale(past / (high - low))
    let n = unit_of(a.cross(b))
    return (
      p + b.scale(past),
      a,
      b,
      if self.forward == self.swapped {
        -n
      } else {
        n
      },
    )
  }
  guard self.ruled &&
    (n0 - n1).len() < 1.0e-12 &&
    (b0 - b1).len() < 1.0e-9 * b0.len() else {
    raise too_large()
  }
  if across < low {
    (p0 + b0.scale(across - low), a0, b0, n0)
  } else {
    (p1 + b1.scale(across - high), a1, b1, n1)
  }
}

///|
/// Whether an edge is one this file blends: curved, between a flat face and one that isn't.
fn is_canal(draft : Draft, edge : Int32) -> Bool raise DressError {
  let e = at(draft.edges, edge)
  guard !(e.curve is Line(..)) else { return false }
  let (a, b) = draft.edge_faces(edge)
  let (f, g) = (at(draft.faces, a).surface, at(draft.faces, b).surface)
  let wall = match (f, g) {
    (Plane(..), Plane(..)) => return false
    (Plane(..), w) | (w, Plane(..)) => w
    _ => return false
  }
  // the other files' own
  !(e.curve is Circle(..) && wall is (Cylinder(..) | Cone(..)))
}

///|
fn Draft::canal(
  self : Draft,
  edge : Int32,
  cut : Cut,
) -> Canal raise DressError {
  let e = at(self.edges, edge)
  let (one, two) = self.edge_faces(edge)
  let (flat, wall, cut) = if at(self.faces, one).surface is Plane(..) {
    (one, two, cut)
  } else {
    (
      two,
      one,
      match cut {
        Flat(a, b) => Cut::Flat(b, a)
        Round(r) => Cut::Round(r)
      },
    )
  }
  let (origin, normal) = self.flat_face(flat)
  let face = at(self.faces, wall)
  let surface = face.nurbs.unwrap_or(face.surface)
  guard surface is (Spline(..) | RationalSpline(..)) else {
    raise NotCovered(BETWEEN_CURVED)
  }
  let mut found : DUse? = None
  for l in face.loops {
    for q in l {
      if q.edge == edge {
        found = Some(q)
      }
    }
  }
  guard found is Some(use_) else { raise Broken("a face without its edge") }
  let (t0, t1) = e.interval
  let read = (s : Double) => pcurve_at(use_.pcurve, t0 + (t1 - t0) * s)
  let (uv, d) = read(0.5)
  let (_, su, sv) = surface_at(surface, uv.x, uv.y)
  let way = (su.scale(d.x) + sv.scale(d.y)).scale(
    if use_.forward {
      1.0
    } else {
      -1.0
    },
  )
  let into = unit_of(su.cross(sv).cross(way))
  // the wall's straight lines lead across; on a wall without any, its parameter the edge keeps
  let ((u0, u1), (v0, v1)) = face.domain
  let straight = (by_u : Bool) => {
    let place = (s : Double) => {
      if by_u {
        surface_at(surface, u0 + (u1 - u0) * s, uv.y).0
      } else {
        surface_at(surface, uv.x, v0 + (v1 - v0) * s).0
      }
    }
    let a = place(0.0)
    let run = place(1.0) - a
    let size = run.len()
    size > 1.0e-9 &&
    [0.125, 0.25, 0.5, 0.75, 0.875]
    .iter()
    .all(s => {
      let p = place(s) catch { _ => return false }
      (p - a).cross(run).len() < 1.0e-9 * size * size
    })
  }
  let (by_v, by_u) = (straight(false), straight(true))
  let kept = (x : (@values.Vec2) -> Double) => {
    [0.0, 0.2, 0.4, 0.6, 0.8, 1.0]
    .iter()
    .all(s => {
      let (p, _) = read(s) catch { _ => return false }
      (x(p) - x(uv)).abs() < 1.0e-9
    })
  }
  // a wall between two straight edges, twisted, has lines both ways: the edge must be one
  guard !(by_u && by_v) || kept(p => p.x) != kept(p => p.y) else {
    raise NotCovered(BETWEEN_CURVED)
  }
  // an edge that is one of the wall's straight lines has the wall curve away from it
  let (by_v, by_u) = (by_v && !kept(p => p.x), by_u && !kept(p => p.y))
  // an edge that runs up a cone nearly as its lines do has the round cross them: by height
  let line = if by_u { su } else { sv }
  let steep = by_u != by_v &&
    cut is Round(_) &&
    face.surface is Cone(..) &&
    unit_of(line).dot(unit_of(way)).abs() > 0.9
  let (swapped_up, by_v, by_u) = (by_v, by_v && !steep, by_u && !steep)
  let swapped = if steep {
    swapped_up
  } else if by_u || by_v {
    by_u
  } else if kept(p => p.y) {
    false
  } else if kept(p => p.x) {
    true
  } else {
    raise NotCovered(BETWEEN_CURVED)
  }
  let along = (p : @values.Vec2) => if swapped { p.y } else { p.x }
  let start = along(read(0.0).0)
  let end = along(read(1.0).0)
  // the edge doesn't turn back along the wall
  let mut last = start
  for k in 1..<=64 {
    let next = along(read(k.to_double() / 64.0).0)
    guard (next - last) * (end - start) > 0.0 else {
      raise NotCovered("an edge that turns back along its wall")
    }
    last = next
  }
  let whole = if swapped {
    let (_, vs) = surface_breaks(surface)
    (at(vs, 0), at(vs, vs.length() - 1))
  } else {
    let (us, _) = surface_breaks(surface)
    (at(us, 0), at(us, us.length() - 1))
  }
  // a round wall goes on past its ends, as the blend may
  let surface = if face.surface is (Cylinder(..) | Cone(..)) &&
    (by_u != by_v || steep) {
    let more = 0.25 * (whole.1 - whole.0)
    let longer = match (face.surface, cut) {
      (Cone(frame~, radius_at_origin~, half_angle~), Round(r)) if steep => {
        // the round's ends lie as far past the wall's as it is wide, short of the cone's tip
        let axis = frame.x_axis.cross(frame.y_axis)
        let wide = (t : Double) => {
          let (p, _, _) = if swapped {
            surface_at(surface, uv.x, t)
          } else {
            surface_at(surface, t, uv.y)
          }
          radius_at_origin + (p - frame.origin).dot(axis) * @det.tan(half_angle)
        }
        let (a, b) = (wide(whole.0), wide(whole.1))
        let slope = (b - a) / (whole.1 - whole.0)
        let far = fmax(more, r / line.len())
        let room = (at_ : Double, way : Double) => {
          if slope * way < 0.0 {
            fmin(far, 0.75 * at_ / slope.abs())
          } else {
            far
          }
        }
        (whole.0 - room(a, -1.0), whole.1 + room(b, 1.0))
      }
      _ => (whole.0 - more, whole.1 + more)
    }
    let ((u0, u1), (v0, v1)) = face.domain
    // (and to its sides, where it isn't closed)
    let wider = (lo : Double, hi : Double, size : Double) => {
      let (p, q) = if swapped {
        (surface_at(surface, lo, uv.y).0, surface_at(surface, hi, uv.y).0)
      } else {
        (surface_at(surface, uv.x, lo).0, surface_at(surface, uv.x, hi).0)
      }
      if cut is Round(r) && steep && (p - q).len() > 1.0e-6 {
        let more = fmin(r / size, 0.25 * (hi - lo))
        (lo - more, hi + more)
      } else {
        (lo, hi)
      }
    }
    let ((u0, u1), (v0, v1)) = if swapped {
      (wider(u0, u1, su.len()), (v0, v1))
    } else {
      ((u0, u1), wider(v0, v1, sv.len()))
    }
    let on = if swapped {
      face.over_domain((u0, u1), longer)
    } else {
      face.over_domain(longer, (v0, v1))
    }
    on.nurbs.unwrap_or(surface)
  } else if by_u != by_v {
    let more = 0.25 * (whole.1 - whole.0)
    let longer = longer_wall(surface, swapped, more)
    if longer == surface && face.nurbs is None {
      // from a straight section to an arc the lines across have no one weight
      let on = if swapped {
        surface_beyond(turned_over(surface), more)
      } else {
        surface_beyond(surface, more)
      }
      match on {
        Some(on) => if swapped { turned_over(on) } else { on }
        None => surface
      }
    } else {
      longer
    }
  } else if !by_u && face.nurbs is None {
    // a free wall goes on by its own polynomials: the edge is on its border, and a blend may
    // end a little past it; what the wall itself has is kept in `whole` and `own`
    let more = (r : (Double, Double)) => 0.25 * (r.1 - r.0)
    let ((u0, u1), (v0, v1)) = face.domain
    let closed = {
      let (a, b) = if swapped {
        (surface_at(surface, uv.x, v0).0, surface_at(surface, uv.x, v1).0)
      } else {
        (surface_at(surface, u0, uv.y).0, surface_at(surface, u1, uv.y).0)
      }
      (a - b).len() < 1.0e-6
    }
    let (past_u, past_v) = (
      if closed && !swapped {
        0.0
      } else {
        more((u0, u1))
      },
      if closed && swapped {
        0.0
      } else {
        more((v0, v1))
      },
    )
    let wide = if past_u > 0.0 {
      surface_beyond(surface, past_u)
    } else {
      Some(surface)
    }
    match wide {
      Some(wide) =>
        if past_v > 0.0 {
          match surface_beyond(turned_over(wide), past_v) {
            Some(wide) => turned_over(wide)
            None => surface
          }
        } else {
          wide
        }
      None => surface
    }
  } else {
    surface
  }
  // (only a free wall has been carried on here)
  let own = if by_u ||
    by_v ||
    face.nurbs is Some(_) ||
    !(face.surface is (Spline(..) | RationalSpline(..))) {
    None
  } else {
    let (us, vs) = surface_breaks(face.surface)
    let knots = if swapped { us } else { vs }
    Some((at(knots, 0), at(knots, knots.length() - 1)))
  }
  let across = if swapped { su } else { sv }
  guard into.dot(across).abs() > 1.0e-3 * across.len() else {
    raise NotCovered("an edge along its wall's lines")
  }
  let lean = into.dot(normal)
  guard lean.abs() > 1.0e-3 else {
    raise NotCovered("a blend between faces that run on smoothly")
  }
  {
    edge,
    cut,
    flat,
    wall,
    surface,
    swapped,
    forward: face.forward,
    ruled: by_u || by_v,
    origin,
    normal,
    convex: lean < 0.0,
    inward: if into.dot(across) > 0.0 {
      1.0
    } else {
      -1.0
    },
    start,
    end,
    from: start,
    to: end,
    guess: s => {
      let (p, _) = read(fmin(fmax(s, 0.0), 1.0))
      if swapped {
        p.x
      } else {
        p.y
      }
    },
    held: None,
    by_feet: false,
    whole,
    own,
    found: Map([]),
  }
}

///|
/// Whether an edge is straight, whatever kind of curve it is.
fn DEdge::is_straight(self : DEdge) -> Bool raise DressError {
  if self.curve is Line(..) && self.nurbs is None {
    return true
  }
  let curve = self.nurbs.unwrap_or(self.curve)
  let (t0, t1) = self.interval
  let place = (x : Double) => curve_at(curve, t0 + (t1 - t0) * x).0
  let a = place(0.0)
  let run = place(1.0) - a
  let long = run.len()
  guard long > 1.0e-9 else { return false }
  for k in 1..<16 {
    let p = place(k.to_double() / 16.0) - a
    if p.cross(run).len() > 1.0e-9 * long * (1.0 + long) {
      return false
    }
  }
  true
}

///|
/// The straight edge that runs on smoothly from others of this file: its flat wall as a surface
/// whose lines across are those of the walls beside it, so that the sections at the ends are
/// theirs. `lines`: at the edge's start and end, none where nothing runs on.
fn Draft::straight_canal(
  self : Draft,
  edge : Int32,
  cut : Cut,
  flat : Int32,
  lines : (@values.Vec3?, @values.Vec3?),
) -> Canal raise DressError {
  let e = at(self.edges, edge)
  guard e.is_straight() else { raise NotCovered(BETWEEN_CURVED) }
  let (one, two) = self.edge_faces(edge)
  let (wall, cut) = if one == flat {
    (two, cut)
  } else {
    (
      one,
      match cut {
        Flat(a, b) => Cut::Flat(b, a)
        Round(r) => Cut::Round(r)
      },
    )
  }
  let (origin, normal) = self.flat_face(flat)
  let (_, out) = self.flat_face(wall)
  let a = at(self.vertices, e.ends.0).point
  let b = at(self.vertices, e.ends.1).point
  let run = b - a
  let long = run.len()
  guard long > 1.0e-9 else { raise Broken("an edge of no length") }
  // into the wall: from a ridge down, from a valley up
  guard self.convex(edge) is Some(convex) else {
    raise NotCovered("a blend between faces that run on smoothly")
  }
  let into = {
    let q = out.cross(run)
    if (q.dot(normal) < 0.0) == convex {
      q
    } else {
      -q
    }
  }
  let lean = into.dot(normal)
  guard lean.abs() > 1.0e-3 * into.len() else {
    raise NotCovered("a blend between faces that run on smoothly")
  }
  // each line as long as it is deep off the flat face
  let deep = (line : @values.Vec3) => {
    let fall = line.dot(normal)
    guard line.dot(out).abs() < 1.0e-9 * line.len() &&
      fall.abs() > 1.0e-3 * line.len() else {
      raise NotCovered("a curved edge whose wall turns a corner")
    }
    line.scale((if lean > 0.0 { 1.0 } else { -1.0 }) / fall)
  }
  let size = match cut {
    Round(r) => r
    Flat(a, b) => fmax(a, b)
  }
  let more = 1.0 + 4.0 * size / long
  let (p, q, low, high) = match lines {
    (Some(p), Some(q)) => (deep(p), deep(q), 0.0, 1.0)
    (Some(p), None) => (deep(p), deep(p), 0.0, more)
    (None, Some(q)) => (deep(q), deep(q), 1.0 - more, 1.0)
    (None, None) => (deep(into), deep(into), 1.0 - more, more)
  }
  let from = a + run.scale(low)
  let to = a + run.scale(high)
  let one = (p : @values.Vec3) => weighted(p, 1.0)
  let surface : @brep.Surface = RationalSpline(
    u_knots=[low, low, high, high],
    v_knots=[0.0, 0.0, size, size],
    homogeneous=[
      [one(from), one(from + p.scale(size))],
      [one(to), one(to + q.scale(size))],
    ],
  )
  {
    edge,
    cut,
    flat,
    wall,
    surface,
    swapped: false,
    forward: run.cross(p).dot(out) > 0.0,
    ruled: true,
    origin,
    normal,
    convex: lean < 0.0,
    inward: 1.0,
    start: 0.0,
    end: 1.0,
    from: 0.0,
    to: 1.0,
    guess: _ => 0.0,
    held: None,
    by_feet: false,
    whole: (low, high),
    own: None,
    found: Map([]),
  }
}

///|
/// The wall's line across at one end of the edge.
fn Canal::line_across(
  self : Canal,
  at_end : Bool,
) -> @values.Vec3 raise DressError {
  let s = if at_end { 1.0 } else { 0.0 }
  let along = if at_end { self.end } else { self.start }
  self.wall_at(along, (self.guess)(s)).2
}

///|
/// How far off the flat face and the wall the section's point is, where the outward normals
/// lean on each other by `q`.
fn Canal::offsets(
  self : Canal,
  q : Double,
) -> (Double, Double) raise DressError {
  guard self.ruled ||
    self.held is Some(_) ||
    self.by_feet ||
    self.cut is Round(_) else {
    raise NotCovered("a chamfer beside a wall curved both ways")
  }
  match (self.held, self.cut) {
    (Some(kept), _) => kept
    (None, cut) => cut.offsets(q)
  }
}

///|
/// The two offsets of a chamfer whose setbacks lie straight from the edge to its feet, at `s` of
/// the edge, where the wall is curved in the section and the section holds its curve.
fn Canal::offsets_on_curve(
  self : Canal,
  s : Double,
) -> (Double, Double) raise DressError {
  let unlike = NotCovered("a chamfer beside a wall curved both ways")
  guard self.cut is Flat(on_flat, on_wall) else { raise unlike }
  let along = self.start + (self.end - self.start) * s
  let v = (self.guess)(s)
  let (e, _, b, n) = self.wall_at(along, v)
  guard (e - self.origin).dot(self.normal).abs() < 1.0e-6 else { raise unlike }
  let side = if self.convex { -1.0 } else { 1.0 }
  // into the flat face, square to the edge
  let lean = n - self.normal.scale(n.dot(self.normal))
  guard lean.len() > 1.0e-3 && b.len() > 0.0 else { raise unlike }
  let into = lean.scale(side / lean.len())
  let edge = self.normal.cross(into)
  // the foot on the wall
  let far = (x : Double) => (self.wall_at(along, x).0 - e).len() - on_wall
  let step = self.inward * 0.25 * on_wall / b.len()
  let mut low = v
  let mut high = v
  for _ in 0..<40 {
    high = low + step
    if far(high) >= 0.0 {
      break
    }
    low = high
  }
  guard far(high) >= 0.0 else { raise too_large() }
  for _ in 0..<80 {
    let x = 0.5 * (low + high)
    if far(x) >= 0.0 {
      high = x
    } else {
      low = x
    }
  }
  let (q, _, _, m) = self.wall_at(along, high)
  let d = q - e
  let across = side * m.dot(into)
  guard d.dot(edge).abs() < 1.0e-7 &&
    m.dot(edge).abs() < 1.0e-7 &&
    across > 1.0e-3 else {
    raise unlike
  }
  let r2 = (on_flat - d.dot(into)) / across
  let r1 = side * (d + m.scale(side * r2)).dot(self.normal)
  guard r1 > 0.0 && r2 > 0.0 else { raise unlike }
  // (the original holds the offsets as the setbacks on the straight section that give them, and
  // measures there instead where one of those would lie behind the edge)
  let q = n.dot(self.normal)
  guard r2 - r1 * q > 0.0 && r1 - r2 * q > 0.0 else { raise unlike }
  (r1, r2)
}

///|
/// How the outward normals of the edge's faces lean on each other at `along`.
fn Canal::lean_at(self : Canal, along : Double) -> Double raise DressError {
  let s = (along - self.start) / (self.end - self.start)
  let (_, _, _, n) = self.wall_at(along, (self.guess)(s))
  n.dot(self.normal)
}

///|
/// How far off its two faces the point is that a cut's section comes from, where their outward
/// normals lean on each other by `q`.
fn Cut::offsets(self : Cut, q : Double) -> (Double, Double) raise DressError {
  match self {
    Round(r) => (r, r)
    Flat(a, b) => {
      let sin = (1.0 - q * q).sqrt()
      guard sin > 1.0e-3 else {
        raise NotCovered("a blend between faces that run on smoothly")
      }
      ((b + a * q) / sin, (a + b * q) / sin)
    }
  }
}

///|
/// The section at `s` of the blend's own parameter.
fn Canal::station(self : Canal, s : Double) -> Station_ raise DressError {
  let key = s.reinterpret_as_int64()
  if self.found.get(key) is Some(known) {
    return known
  }
  let along = self.from + (self.to - self.from) * s
  let height = (p : @values.Vec3) => (p - self.origin).dot(self.normal)
  // the edge itself, where the wall meets the plane
  let mut v = (self.guess)((along - self.start) / (self.end - self.start))
  let mut near = @double.infinity
  for _ in 0..<60 {
    let (p, _, b, _) = self.wall_at(along, v)
    let slope = b.dot(self.normal)
    guard slope.abs() > 1.0e-3 * b.len() else {
      raise NotCovered("an edge along its wall's lines")
    }
    let h = height(p)
    if h.abs() >= near {
      break
    }
    near = h.abs()
    v -= h / slope
  }
  guard near < 1.0e-6 else { raise Broken("an edge off its faces") }
  let (e, _, b, _) = self.wall_at(along, v)
  let side = if self.convex { -1.0 } else { 1.0 }
  let size = match self.cut {
    Round(r) => r
    Flat(a, b) => fmax(a, b)
  }
  // how much farther off the plane the point is than it should be
  let miss = (x : Double) => {
    let (p, _, _, n) = self.wall_at(along, x)
    let (r1, r2) = self.offsets(n.dot(self.normal))
    side * height(p) + r2 * n.dot(self.normal) - r1
  }
  let step = self.inward * 0.25 * size / b.len()
  let mut a = v
  let mut fa = miss(a)
  guard fa < 0.0 else {
    raise NotCovered("a blend between faces that run on smoothly")
  }
  let mut z = a
  let mut fz = fa
  for _ in 0..<100 {
    z = a + step
    fz = miss(z)
    if fz >= 0.0 {
      break
    }
    a = z
    fa = fz
  }
  guard fz >= 0.0 else { raise too_large() }
  // false position, the end that stays halved
  let mut stuck = 0
  for _ in 0..<80 {
    if fz == 0.0 || (z - a).abs() <= 1.0e-15 * (1.0 + a.abs()) {
      break
    }
    let x = z - fz * (z - a) / (fz - fa)
    let f = miss(x)
    if f >= 0.0 {
      z = x
      fz = f
      if stuck == 1 {
        fa = fa * 0.5
      }
      stuck = 1
    } else {
      a = x
      fa = f
      if stuck == -1 {
        fz = fz * 0.5
      }
      stuck = -1
    }
    if f.abs() < 1.0e-14 * size {
      z = x
      break
    }
  }
  if self.own is Some((low, high)) {
    let slack = 1.0e-6 * (high - low)
    guard z >= low - slack && z <= high + slack else { raise too_large() }
  }
  let (q, _, _, n) = self.wall_at(along, z)
  let lean = n.dot(self.normal)
  let (r1, r2) = self.offsets(lean)
  guard r1 > 0.0 && r2 > 0.0 && 1.0 + lean > 1.0e-3 else {
    raise NotCovered(
      "a blend whose sizes fold at the sharpest place of its edge",
    )
  }
  let c = q + n.scale(side * r2)
  let made = {
    e,
    p: c - self.normal.scale(side * r1),
    q,
    m: c - (self.normal + n).scale(side * r1 / (1.0 + lean)),
    w: (0.5 * (1.0 + lean)).sqrt(),
    along,
    across_e: v,
    across_q: z,
  }
  self.found[key] = made
  made
}

///|
/// A place on the section: 0 on the flat face, 1 on the wall.
fn Canal::place(
  self : Canal,
  s : Double,
  x : Double,
) -> @values.Vec3 raise DressError {
  let k = self.station(s)
  let y = 1.0 - x
  match self.cut {
    Flat(_, _) => k.p.scale(y) + k.q.scale(x)
    Round(_) => {
      let (a, b, c) = (y * y, 2.0 * x * y * k.w, x * x)
      (k.p.scale(a) + k.m.scale(b) + k.q.scale(c)).scale(1.0 / (a + b + c))
    }
  }
}

///|
/// Where inside (0, 1) the wall isn't smooth.
fn Canal::breaks(self : Canal) -> Array[Double] {
  let (us, vs) = surface_breaks(self.surface)
  let out = (if self.swapped { vs } else { us })
    .map(k => (k - self.from) / (self.to - self.from))
    .filter(s => s > 1.0e-9 && s < 1.0 - 1.0e-9)
  out.sort()
  out
}

///|
/// The splines a blend's surface, edges and volume are made of, over one list of knots.
priv struct Ribs {
  knots : Array[Double]
  e : Array[@values.Vec3]
  p : Array[@values.Vec3]
  q : Array[@values.Vec3]
  /// A round's middle, times its weight; and the weight, in x.
  m : Array[@values.Vec3]
  w : Array[@values.Vec3]
  /// `along` and `across` on the wall.
  wall : Array[@values.Vec3]
}

///|
fn Canal::ribs(self : Canal) -> Ribs raise DressError {
  let breaks = self.breaks()
  // (a swept wall has knots near each other)
  let short = true
  // so many pieces that the wall's rail is on the wall
  let mut pieces = LEVEL_PIECES
  let mut tried = fitted(s => self.station(s).q, breaks~, pieces~, short~)
  for _ in 0..<3 {
    let (knots, points) = tried
    let known = distinct(knots)
    let mut off = 0.0
    for i in 1..<known.length() {
      let s = 0.5 * (at(known, i - 1) + at(known, i))
      let (p, _) = curve_at(Spline(knots~, points~), s)
      off = fmax(off, (p - self.station(s).q).len())
    }
    if off < 1.0e-8 {
      break
    }
    pieces *= 2
    tried = fitted(s => self.station(s).q, breaks~, pieces~, short~)
  }
  let fit = (f : (Station_) -> @values.Vec3) => {
    fitted(s => f(self.station(s)), breaks~, pieces~, short~).1
  }
  {
    knots: tried.0,
    e: fit(k => k.e),
    p: fit(k => k.p),
    q: tried.1,
    m: fit(k => k.m.scale(k.w)),
    w: fit(k => v3(k.w, 0.0, 0.0)),
    wall: fit(k => v3(k.along, k.across_q, 0.0)),
  }
}

///|
/// How the volume between the edge and the blend grows along it at `s`: at the part `t` of the
/// way from the edge to the place `x` of the section, per each of the three; at the edge and at
/// the blend. And whether the blend runs the edge's way there.
fn Ribs::growth(
  self : Ribs,
  cut : Cut,
  s : Double,
  x : Double,
) -> (Double, Double, Double) raise DressError {
  let ((e, es), (a, along, across)) = self.slopes(cut, s, x)
  let n = across.cross(a - e)
  (es.dot(n), along.dot(n), es.dot(along))
}

///|
/// The edge's place at `s` and its slope; the blend's at the place `x` of the section, and how it
/// changes along the edge and across.
fn Ribs::slopes(
  self : Ribs,
  cut : Cut,
  s : Double,
  x : Double,
) -> ((@values.Vec3, @values.Vec3), (@values.Vec3, @values.Vec3, @values.Vec3)) raise DressError {
  let read = (points : Array[@values.Vec3]) => {
    curve_at(Spline(knots=self.knots, points~), s)
  }
  let (e, es) = read(self.e)
  let (p, ps) = read(self.p)
  let (q, qs) = read(self.q)
  let y = 1.0 - x
  let (a, along, across) = match cut {
    Flat(_, _) => (p.scale(y) + q.scale(x), ps.scale(y) + qs.scale(x), q - p)
    Round(_) => {
      let (m, ms) = read(self.m)
      let (w, ws) = read(self.w)
      let k = 2.0 * x * y
      let d = y * y + k * w.x + x * x
      let a = (p.scale(y * y) + m.scale(k) + q.scale(x * x)).scale(1.0 / d)
      let along = (ps.scale(y * y) +
      ms.scale(k) +
      qs.scale(x * x) -
      a.scale(k * ws.x)).scale(1.0 / d)
      let dk = 2.0 - 4.0 * x
      let across = (p.scale(-2.0 * y) +
      m.scale(dk) +
      q.scale(2.0 * x) -
      a.scale(-2.0 * y + dk * w.x + 2.0 * x)).scale(1.0 / d)
      (a, along, across)
    }
  }
  ((e, es), (a, along, across))
}

///|
/// The edge's place at `s`, and the blend's at the place `x` of the section.
fn Ribs::place(
  self : Ribs,
  cut : Cut,
  s : Double,
  x : Double,
) -> (@values.Vec3, @values.Vec3) raise DressError {
  let read = (points : Array[@values.Vec3]) => {
    curve_at(Spline(knots=self.knots, points~), s).0
  }
  let y = 1.0 - x
  let a = match cut {
    Flat(_, _) => read(self.p).scale(y) + read(self.q).scale(x)
    Round(_) => {
      let k = 2.0 * x * y
      (read(self.p).scale(y * y) +
      read(self.m).scale(k) +
      read(self.q).scale(x * x)).scale(
        1.0 / (y * y + k * read(self.w).x + x * x),
      )
    }
  }
  (read(self.e), a)
}

///|
/// The volume between a blend and its edge, from square section to square section, `low` to
/// `high`; with a sign that is the same everywhere.
fn Canal::between(
  self : Canal,
  ribs : Ribs,
  low : Double,
  high : Double,
) -> Double raise DressError {
  let mut sum = 0.0
  let mut signs = (false, false)
  let ends = cut_at(low, high, self.breaks())
  for i in 1..<ends.length() {
    let a = at(ends, i - 1)
    let size = at(ends, i) - a
    let n = (16.0 * size).ceil().to_int()
    for j in 0..<n {
      let part = size / n.to_double()
      let from = a + part * j.to_double()
      gauss(from, from + part, (s, ws) => {
        gauss(0.0, 1.0, (x, wx) => {
          let (g0, g1, onward) = ribs.growth(self.cut, s, x)
          for g in (if self.ruled { [g0, g1] } else { [onward] }) {
            if g > 0.0 {
              signs = (true, signs.1)
            } else {
              signs = (signs.0, true)
            }
          }
          sum += ws * wx * (g0 / 6.0 + g1 / 3.0)
        })
        if !self.ruled {
          // between the wall and its chord
          let k = self.station(s)
          let h = 1.0e-4
          let (k0, k1) = (self.station(s - h), self.station(s + h))
          let wall = (k : Station_, y : Double) => {
            self.wall_at(k.along, k.across_q + (k.across_e - k.across_q) * y)
          }
          let es = (k1.e - k0.e).scale(0.5 / h)
          gauss(0.0, 1.0, (y, wy) => {
            let (p, _, b, _) = wall(k, y)
            let ps = (wall(k1, y).0 - wall(k0, y).0).scale(0.5 / h)
            let n = b.scale(k.across_e - k.across_q).cross(p - k.e)
            sum += ws * wy * (es.dot(n) / 6.0 + ps.dot(n) / 3.0)
          })
        }
      })
    }
  }
  // it turns back where the edge bends more tightly than the blend
  guard !(signs.0 && signs.1) else { raise too_large() }
  sum
}

///|
/// The volume between the square section at `s` and the face it ends on, along the blend; `off`:
/// how far a place is off that face.
fn Canal::wedge(
  self : Canal,
  ribs : Ribs,
  s : Double,
  off : (@values.Vec3) -> Double raise DressError,
  low~ : Double = 0.0,
  high~ : Double = 1.0,
  within~ : Bool = false,
) -> Double raise DressError {
  // where the wall runs smoothly into that face, a place by the wall may never get past it
  let past = off(self.place(s, 0.5))
  let end_of = (place : (Double) -> Double raise DressError) => {
    if within && place(s) * past <= 0.0 {
      s
    } else {
      root_near(place, s, low, high)
    }
  }
  let mut sum = 0.0
  gauss(0.0, 1.0, (x, wx) => {
    gauss(0.0, 1.0, (t, wt) => {
      let place = (s : Double) => {
        let (e, a) = ribs.place(self.cut, s, x)
        off(e + (a - e).scale(t))
      }
      let end = end_of(place)
      gauss(s, end, (z, wz) => {
        let (g0, g1, _) = ribs.growth(self.cut, z, x)
        sum += wx * wt * wz * t * ((1.0 - t) * g0 + t * g1)
      })
    })
  })
  if !self.ruled {
    // between the wall and its chord, as in `between`
    let h = 1.0e-4
    let on_wall = (z : Double, y : Double) => {
      let k = self.station(z)
      let (p, _, b, _) = self.wall_at(
        k.along,
        k.across_q + (k.across_e - k.across_q) * y,
      )
      (k.e, p, b.scale(k.across_e - k.across_q))
    }
    gauss(0.0, 1.0, (y, wy) => {
      gauss(0.0, 1.0, (t, wt) => {
        let place = (z : Double) => {
          let (e, p, _) = on_wall(z, y)
          off(e + (p - e).scale(t))
        }
        let end = end_of(place)
        gauss(s, end, (z, wz) => {
          let (e, p, b) = on_wall(z, y)
          let (e0, p0, _) = on_wall(z - h, y)
          let (e1, p1, _) = on_wall(z + h, y)
          let n = b.cross(p - e)
          let es = (e1 - e0).scale(0.5 / h)
          let ps = (p1 - p0).scale(0.5 / h)
          sum += wy * wt * wz * t * ((1.0 - t) * es.dot(n) + t * ps.dot(n))
        })
      })
    })
  }
  sum
}

///|
/// The zero of `f` nearest to `s`, between `low` and `high`.
fn root_near(
  f : (Double) -> Double raise DressError,
  s : Double,
  low : Double,
  high : Double,
) -> Double raise DressError {
  let start = f(s)
  if start.abs() < 1.0e-12 {
    return s
  }
  let mut ends : (Double, Double)? = None
  let step = 0.02
  for k in 1..<=100 {
    for way in [-1.0, 1.0] {
      let a = fmin(fmax(s + way * step * (k - 1).to_double(), low), high)
      let b = fmin(fmax(s + way * step * k.to_double(), low), high)
      if a != b && ends is None && f(b) * start <= 0.0 {
        ends = Some((a, b))
      }
    }
    if ends is Some(_) {
      break
    }
  }
  guard ends is Some((a, b)) else { raise too_large() }
  let mut a = a
  let mut b = b
  let mut fa = f(a)
  let mut fb = f(b)
  let mut stuck = 0
  for _ in 0..<80 {
    if fb == 0.0 || (b - a).abs() <= 1.0e-15 {
      break
    }
    let x = b - fb * (b - a) / (fb - fa)
    let y = f(x)
    if y * fb > 0.0 {
      b = x
      fb = y
      if stuck == 1 {
        fa = fa * 0.5
      }
      stuck = 1
    } else {
      a = x
      fa = y
      if stuck == -1 {
        fb = fb * 0.5
      }
      stuck = -1
    }
    if y.abs() < 1.0e-13 {
      return x
    }
  }
  b
}
