// New in this port, not ported: hollow bodies, from the body with its faces moved
// (`offset.mbt`). The rules on input and the messages are the Shell arm of
// crates/doc/src/eval.rs and `shell_with_walls` of crates/kernel-solidcore/src/
// offset_backend.rs; the engine there is solidcore-ops/src/offset.rs.

///|
/// Which way a shell's walls grow from the body's faces.
#derive(Eq, @debug.Debug)
pub(all) enum ShellSide {
  Inside
  Outside
  Both
}

///|
/// The side a design file names, or the original's refusal.
pub fn ShellSide::parse(text : String) -> ShellSide raise DressError {
  match text {
    "" | "inside" => Inside
    "outside" => Outside
    "both" => Both
    _ =>
      raise Refused(
        "unknown shell direction `\{text}` (inside, outside or both)",
      )
  }
}

///|
/// Faces as a design keeps them: `faces` and `face_names` of a feature.
#derive(Eq, @debug.Debug)
pub(all) struct FacePicks {
  points : Array[@values.Vec3]
  names : Array[String]
}

///|
/// The picks of these points alone.
pub fn FacePicks::at(points : Array[@values.Vec3]) -> FacePicks {
  { points, names: [], }
}

///|
/// The faces the picks mean, once each, lowest first. A name wins over its point: a persistent
/// one among `face_names`, or `<body>:face:<n>`, the body's face n.
fn resolve_faces(
  draft : Draft,
  picks : FacePicks,
  face_names : Array[String],
) -> Array[Int32] raise DressError {
  let out : Array[Int32] = []
  let (lo, hi) = bounds(draft)
  // the reach of `shell_pick_reach`
  let reach = fmax((hi - lo).len() * 1.0e-2, 1.0e-3)
  for k, p in picks.points {
    guard p.is_finite() else {
      raise Refused("face picks must be finite points")
    }
    let named = match picks.names.get(k) {
      Some(n) if n != "" =>
        match place_of(face_names, x => x == n) {
          Some(i) => Some(i)
          None => positional(n, draft.faces.length())
        }
      _ => None
    }
    let face = match named {
      Some(i) if i < draft.faces.length() => i
      _ => {
        let mut best : (Double, Int32)? = None
        for i, f in draft.faces {
          let d = draft.face_distance(f, p)
          if best is None || (best is Some((b, _)) && d < b) {
            best = Some((d, i))
          }
        }
        guard best is Some((d, i)) && d < reach else {
          raise Refused("the picked face is not on the body")
        }
        i
      }
    }
    if !out.contains(face) {
      out.push(face)
    }
  }
  out.sort()
  out
}

///|
/// The number of a name `<body>:face:<n>`.
fn positional(name : String, count : Int32) -> Int32? {
  guard name.rev_find(":face:") is Some(i) else { return None }
  let chars = name.to_array()
  let mut n = 0
  if i + 6 >= chars.length() {
    return None
  }
  for c in chars[i + 6:] {
    guard c is ('0'..<='9') && n <= count else { return None }
    n = n * 10 + (c.to_int() - '0'.to_int())
  }
  if n < count {
    Some(n)
  } else {
    None
  }
}

///|
/// Whether a place in a face's parameters is inside its loops.
fn inside_loops(loops : Array[Array[@values.Vec2]], p : @values.Vec2) -> Bool {
  let mut inside = false
  for l in loops {
    for i in 0..<l.length() {
      let a = l[i]
      let b = l[(i + 1) % l.length()]
      if (a.y > p.y) != (b.y > p.y) &&
        p.x < a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x) {
        inside = !inside
      }
    }
  }
  inside
}

///|
/// Points along a face's loops in its parameters.
fn DFace::outlines(self : DFace) -> Array[Array[@values.Vec2]] raise DressError {
  let out : Array[Array[@values.Vec2]] = []
  for l in self.loops {
    let points : Array[@values.Vec2] = []
    for q in l {
      let knots = pcurve_breaks(q.pcurve)
      let a = at(knots, 0)
      let b = at(knots, knots.length() - 1)
      let steps = if q.pcurve is Spline(points=p, ..) && p.length() == 2 {
        1
      } else {
        64
      }
      // with its end: over a pole the next edge starts elsewhere in the parameters
      for k in 0..<=steps {
        let s = k.to_double() / steps.to_double()
        let t = if q.forward { a + (b - a) * s } else { b + (a - b) * s }
        let (p, _) = pcurve_at(q.pcurve, t)
        points.push(p)
      }
    }
    out.push(points)
  }
  out
}

///|
/// How far `p` is from a face (from its boundary, where `p` isn't square
/// to the face itself).
fn Draft::face_distance(
  self : Draft,
  face : DFace,
  p : @values.Vec3,
) -> Double raise DressError {
  match face.surface {
    Plane(origin~, u_axis~, v_axis~) => {
      let uv = on_plane(origin, u_axis, v_axis, p)
      if inside_loops(face.outlines(), uv) {
        return (p - origin).dot(u_axis.cross(v_axis)).abs()
      }
    }
    Cylinder(frame~, radius~) => {
      let z = frame.x_axis.cross(frame.y_axis)
      let r = p - frame.origin
      let up = r.dot(z)
      let r = r - z.scale(up)
      if r.len() > 1.0e-9 {
        let foot = frame.origin + z.scale(up) + r.scale(radius / r.len())
        if face.holds(foot) {
          return (r.len() - radius).abs()
        }
      }
    }
    Spline(..) | RationalSpline(..) => {
      let (uv, far) = face.foot(p)
      if inside_loops(face.outlines(), uv) {
        return far
      }
    }
    _ =>
      if face.round_shape() is Some(shape) &&
        shape.foot(p) is Some(foot) &&
        face.holds(foot) {
        return (p - foot).len()
      }
  }
  let mut best = @double.infinity
  for l in face.loops {
    for q in l {
      best = fmin(best, at(self.edges, q.edge).nearest(p))
    }
  }
  best
}

///|
/// How far `p` is from an edge: the nearest of places along it, closed in on.
fn DEdge::nearest(self : DEdge, p : @values.Vec3) -> Double raise DressError {
  let curve = self.nurbs.unwrap_or(self.curve)
  let (t0, t1) = self.interval
  if curve is Line(..) {
    return self.distance(p)
  }
  let mut best = @double.infinity
  let mut t = t0
  for k in 0..<=64 {
    let s = t0 + (t1 - t0) * k.to_double() / 64.0
    let far = (curve_at(curve, s).0 - p).len()
    if far < best {
      best = far
      t = s
    }
  }
  for _ in 0..<12 {
    let (q, d) = curve_at(curve, t)
    if d.dot(d) <= 0.0 {
      break
    }
    t = fmin(fmax(t + (p - q).dot(d) / d.dot(d), t0), t1)
    best = fmin(best, (curve_at(curve, t).0 - p).len())
  }
  best
}

///|
/// The parameters of the face's place nearest to `p`, from the nearest of a grid over it, and
/// how far that place is.
fn DFace::foot(
  self : DFace,
  p : @values.Vec3,
) -> (@values.Vec2, Double) raise DressError {
  let ((u0, u1), (v0, v1)) = self.domain
  let surface = self.nurbs.unwrap_or(self.surface)
  let mut near = @double.infinity
  let mut uv = v2(u0, v0)
  for j in 0..<=16 {
    for k in 0..<=16 {
      let u = u0 + (u1 - u0) * j.to_double() / 16.0
      let v = v0 + (v1 - v0) * k.to_double() / 16.0
      let (q, _, _) = surface_at(surface, u, v)
      let far = (q - p).len()
      if far < near {
        near = far
        uv = v2(u, v)
      }
    }
  }
  let inside = (x : Double, a : Double, b : Double) => fmin(fmax(x, a), b)
  let nearest = (from : @values.Vec2) => {
    let mut uv = from
    for _ in 0..<12 {
      let (q, su, sv) = surface_at(surface, uv.x, uv.y)
      let r = p - q
      let (a, b, c) = (su.dot(su), su.dot(sv), sv.dot(sv))
      let det = a * c - b * b
      if det <= 1.0e-18 * (1.0 + a * c) {
        break
      }
      let (x, y) = (su.dot(r), sv.dot(r))
      uv = v2(
        inside(uv.x + (c * x - b * y) / det, u0, u1),
        inside(uv.y + (a * y - b * x) / det, v0, v1),
      )
    }
    let (q, _, _) = surface_at(surface, uv.x, uv.y)
    (uv, (q - p).len())
  }
  let (uv, far) = nearest(uv)
  // stopped at the seam of a wall that closes there, which it may be just beyond
  if far > 1.0e-9 && (uv.x == u0 || uv.x == u1) {
    let other = nearest(v2(if uv.x == u0 { u1 } else { u0 }, uv.y))
    if other.1 < 0.5 * far {
      return other
    }
  }
  (uv, far)
}

///|
/// Whether a place on a face's surface is on the face: inside its loops or on them.
fn DFace::holds(self : DFace, foot : @values.Vec3) -> Bool raise DressError {
  let ((u0, u1), (v0, v1)) = self.domain
  let (uv, far) = self.foot(foot)
  if far > 1.0e-7 {
    return false
  }
  let outlines = self.outlines()
  if inside_loops(outlines, uv) {
    return true
  }
  // on the boundary itself
  let place = (p : @values.Vec2) => {
    v3((p.x - u0) / (u1 - u0), (p.y - v0) / (v1 - v0), 0.0)
  }
  let here = place(uv)
  for l in outlines {
    for i in 0..<l.length() {
      let next = at(l, (i + 1) % l.length())
      if to_segment(here, place(at(l, i)), place(next)) < 1.0e-6 {
        return true
      }
    }
  }
  false
}

///|
/// Every wall of the moved body keeps `apart` from every face of `source` it was moved from:
/// the faces, sampled, don't run into walls they aren't next to.
fn Draft::stays_apart(
  self : Draft,
  source : Draft,
  walls : Array[Bool],
  apart : Double,
) -> Unit raise DressError {
  guard apart > 0.0 else { return }
  guard source.faces.length() <= 400 else {
    raise NotCovered("a shell of more than 400 faces")
  }
  let points : Array[@values.Vec3] = []
  for f in self.faces {
    for l in f.loops {
      for q in l {
        if q.forward {
          points.push(at(self.vertices, q.end(self)).point)
          points.push(at(self.edges, q.edge).middle())
        }
      }
    }
  }
  for i, f in self.faces {
    if !at(walls, i) || f.loops.is_empty() {
      continue
    }
    let ((u0, u1), (v0, v1)) = f.domain
    let outlines = f.outlines()
    for j in 1..<6 {
      for k in 1..<6 {
        let uv = v2(
          u0 + (u1 - u0) * j.to_double() / 6.0,
          v0 + (v1 - v0) * k.to_double() / 6.0,
        )
        if inside_loops(outlines, uv) {
          let (p, _, _) = surface_at(f.nurbs.unwrap_or(f.surface), uv.x, uv.y)
          points.push(p)
        }
      }
    }
  }
  for p in points {
    for i, f in source.faces {
      if at(walls, i) {
        let d = source.face_distance(f, p)
        if d < apart * (1.0 - 1.0e-9) - 1.0e-9 &&
          !source.is_beside_opening(i, walls, p, d) {
          raise NotCovered("walls that run into each other")
        }
      }
    }
  }
  // a round edge may come too near between those points: there, where it is nearest
  for i, e in self.edges {
    guard !(e.curve is Line(..)) else { continue }
    let (a, b) = self.sides_of(i) catch { _ => continue }
    let curve = e.nurbs.unwrap_or(e.curve)
    let (from, to) = e.interval
    let pieces : Int32 = 16
    let place = k => {
      curve_at(curve, from + (to - from) * k / pieces.to_double()).0
    }
    let middle = e.middle()
    let mut reach = 0.0
    for k in 0..<=pieces {
      reach = fmax(reach, (place(k.to_double()) - middle).len())
    }
    for j, f in source.faces {
      guard at(walls, j) && j != a && j != b else { continue }
      guard source.face_distance(f, middle) < apart + 1.1 * reach else {
        continue
      }
      let far = Array::makei(pieces + 1, k => {
        source.face_distance(f, place(k.to_double()))
      })
      for k in 0..<=pieces {
        guard far[k] <= far[if k == 0 { pieces } else { k - 1 }] &&
          far[k] <= far[if k == pieces { 0 } else { k + 1 }] &&
          far[k] < apart + reach else {
          continue
        }
        let mut lo = fmax(k.to_double() - 1.0, 0.0)
        let mut hi = fmin(k.to_double() + 1.0, pieces.to_double())
        for _ in 0..<60 {
          let (x, y) = (lo + (hi - lo) / 3.0, hi - (hi - lo) / 3.0)
          if source.face_distance(f, place(x)) <
            source.face_distance(f, place(y)) {
            hi = y
          } else {
            lo = x
          }
        }
        let p = place(0.5 * (lo + hi))
        let d = source.face_distance(f, p)
        if d < apart * (1.0 - 1.0e-9) - 1.0e-9 &&
          !source.is_beside_opening(j, walls, p, d) {
          raise NotCovered("walls that run into each other")
        }
      }
    }
  }
}

///|
/// Whether the point of the hollow, `d` from the wall, has none of its material between: it
/// is on the outer side of a flat wall's plane, or just behind an opening in whose edge or corner
/// the wall ends, that edge or corner the nearest of the wall.
fn Draft::is_beside_opening(
  self : Draft,
  wall : Int32,
  walls : Array[Bool],
  p : @values.Vec3,
  d : Double,
) -> Bool raise DressError {
  let f = at(self.faces, wall)
  if f.surface is Plane(..) {
    let (o, n) = self.flat_face(wall)
    if (p - o).dot(n) > 1.0e-9 {
      return true
    }
  }
  for l in f.loops {
    for q in l {
      let (a, b) = self.sides_of(q.edge)
      let other = if a == wall { b } else { a }
      if other == wall ||
        at(walls, other) ||
        !(at(self.faces, other).surface is Plane(..)) {
        continue
      }
      let (c, m) = self.flat_face(other)
      if (p - c).dot(m) <= 1.0e-9 &&
        at(self.edges, q.edge).nearest(p) <= d + 1.0e-9 {
        return true
      }
    }
  }
  for l in f.loops {
    for q in l {
      let v = q.start(self)
      let corner = at(self.vertices, v).point
      if (p - corner).len() > d + 1.0e-9 {
        continue
      }
      for k, g in self.faces {
        if at(walls, k) || !(g.surface is Plane(..)) {
          continue
        }
        let (c, m) = self.flat_face(k)
        if (p - c).dot(m) <= 1.0e-9 &&
          g.loops.iter().any(l => l.iter().any(q => q.start(self) == v)) {
          return true
        }
      }
    }
  }
  false
}

///|
/// The body hollowed to walls `thickness` thick, open at the picked faces; with none picked, a
/// closed hollow body. `face_names`: the persistent name of each of the body's faces, where
/// the caller has them. Covered: bodies of flat faces and of cylinders they meet squarely or
/// smoothly, whose cavity has the same faces as the body.
pub fn shell(
  body : @brep.Brep,
  picks : FacePicks,
  thickness : Double,
  side~ : ShellSide = Inside,
  face_names~ : Array[String] = [],
  tangent_chain~ : Bool = false,
) -> Dressed raise DressError {
  guard thickness.is_finite() && thickness > 1.0e-6 else {
    raise Refused("shell thickness must be positive")
  }
  if body.shells.length() == 2 &&
    side == Inside &&
    picks.points.is_empty() &&
    picks.names.is_empty() {
    // a body round a space: walls along both
    let made = Draft::hollow(body).hollowed_less_pockets(body, [], thickness) catch {
      _ => None
    }
    if made is Some(made) {
      return made
    }
  }
  let draft = Draft::of(body)
  let opened = resolve_faces(draft, picks, face_names)
  let opened = if tangent_chain { draft.smooth_chain(opened) } else { opened }
  guard !tangent_chain || opened.length() < draft.faces.length() else {
    raise Refused(
      "Tangent Chain opens every face of this body, leaving no walls; turn off Tangent Chain to remove only the picked faces",
    )
  }
  guard opened.length() < draft.faces.length() else {
    raise Refused(
      "Removing every face leaves no walls. Select the body without faces for a closed hollow body, or select fewer faces.",
    )
  }
  guard side == Inside || opened.is_empty() || thickness <= 499999.5 else {
    raise Refused(
      "with a face opened, a shell's walls outward or to both sides can be at most 499999.5 mm thick",
    )
  }
  let (out, into) = match side {
    Inside => (0.0, thickness)
    Outside => (thickness, 0.0)
    Both => (thickness / 2.0, thickness / 2.0)
  }
  if side == Inside {
    draft.holes_have_room(opened, thickness)
  }
  let made = shell_by_any(body, draft, opened, side, thickness, out, into)
  guard side == Inside && made.warning == "" && draft.left_solid(opened, into) else {
    return made
  }
  { ..made, warning: LEFT_SOLID_NOTE, }
}

///|
/// `shell` with the faces to open known, in the first way that makes it. The walls reach `out` of
/// the body and `into` it.
fn shell_by_any(
  body : @brep.Brep,
  draft : Draft,
  opened : Array[Int32],
  side : ShellSide,
  thickness : Double,
  out : Double,
  into : Double,
) -> Dressed raise DressError {
  if out > 0.0 && draft.rises_over(opened) {
    return hollowed_by_cut(body, draft, opened, out, into)
  }
  shell_of(body, draft, opened, side, thickness) catch {
    Refused(why) => raise Refused(why)
    why => {
      let made = draft.hollowed_between(body, opened, out, into) catch {
        _ => None
      }
      if made is Some(made) {
        return made
      }
      let made = draft.hollowed_outline(body, opened, out, into) catch {
        NotCovered(m) => raise NotCovered(m)
        _ => None
      }
      if made is Some(made) {
        return made
      }
      guard out == 0.0 else { raise why }
      let made = draft.hollowed_less_pockets(body, opened, into) catch {
        _ => None
      }
      if made is Some(made) {
        return made
      }
      let made = draft.hollowed_filled(body, opened, into) catch { _ => None }
      if made is Some(made) {
        return made
      }
      let made = draft.hollowed_tube(opened, into) catch { _ => None }
      guard made is Some(made) else { raise why }
      made
    }
  }
}

///|
/// `shell` with the faces to open known, by moving the body's own faces.
fn shell_of(
  body : @brep.Brep,
  draft : Draft,
  opened : Array[Int32],
  side : ShellSide,
  thickness : Double,
) -> Dressed raise DressError {
  let (out, into) = match side {
    Inside => (0.0, thickness)
    Outside => (thickness, 0.0)
    Both => (thickness / 2.0, thickness / 2.0)
  }
  if out == 0.0 && draft.opens_at_rings(opened) {
    return draft.ringed(opened, into)
  }
  if out == 0.0 && draft.opens_valleys(opened) {
    return draft.opened_valleys(body, opened, into)
  }
  if draft.needs_cutting(opened, out > 0.0) {
    return hollowed_by_cut(body, draft, opened, out, into)
  }
  let walls = Array::makei(draft.faces.length(), i => !opened.contains(i))
  let moves = (d : Double) => walls.map(w => if w { d } else { 0.0 })
  // the opened faces the walls run into smoothly go in with them, and back up by steps
  let stepped : Array[Int32] = if into > 0.0 {
    let sharp = draft.sharpened(moves(-into))
    sharp.smooth_openings(opened)
  } else {
    []
  }
  let inward = Array::makei(draft.faces.length(), i => {
    if at(walls, i) || stepped.contains(i) {
      -into
    } else {
      0.0
    }
  })
  let reach = thickness * (1.0 + 2.0.sqrt())
  let outer = if out == 0.0 {
    draft
  } else {
    let far = thickness * (1.0 + 3.0.sqrt())
    let moved = draft.moved(moves(out), far, i => {
      if opened.contains(i) {
        Operand(i)
      } else {
        Outer(i)
      }
    })
    moved.stays_apart(draft, walls, out)
    for i in opened {
      for l in at(moved.faces, i).loops {
        for q in l {
          moved.doubt(q.edge)
        }
      }
    }
    moved
  }
  if into > 0.0 {
    draft.strips_clear_of(moves(-into), opened)
  }
  let sharp = into > 0.0 &&
    draft.sharpened(moves(-into)).faces.iter().any(f => f.loops.is_empty())
  let prism = if opened is [face] &&
    !sharp &&
    stepped.is_empty() &&
    (into == 0.0 || draft.plain_rims(face)) {
    prism_sides(draft, face)
  } else {
    None
  }
  let cavity = if into == 0.0 {
    let same = Draft::of(body)
    let same = {
      ..same,
      faces: same.faces.mapi((i, f) => { ..f, from: Inner(i), }),
    }
    if prism is Some(sides) && opened is [face] {
      // the walls' loops from their rims, the uprights known half as well
      let rims = at(same.faces, face).loops[0].copy()
      for i, e in same.edges {
        let ends = [e.ends.0, e.ends.1].filter(v => {
          rims
          .iter()
          .any(q => {
            let r = same.edges[q.edge].ends
            r.0 == v || r.1 == v
          })
        })
        if ends.length() == 1 {
          same.doubt(i)
        }
      }
      for w in sides.sides {
        let f = at(same.faces, w)
        guard f.loops is [l] &&
          place_of(l, q => rims.iter().any(r => r.edge == q.edge)) is Some(k) else {
          raise Broken("a wall without its rim")
        }
        same.faces[w] = { ..f, loops: [rotated(l, k)], }
      }
    }
    same
  } else {
    let moved = draft.moved(
      inward,
      if prism is Some(_) {
        0.0
      } else {
        reach
      },
      i => Inner(i),
      tips=true,
    )
    if draft.pierced(moved.round_tips(draft, inward), opened) {
      return hollowed_by_cut(body, draft, opened, out, into)
    }
    moved.stays_apart(draft, walls, into)
    let parted = moved.without_touching()
    guard prism is None || parted.faces.iter().all(f => !f.loops.is_empty()) else {
      raise NotCovered("walls that come to lie on each other")
    }
    let mut up = parted
    for i in stepped {
      up = up.raised(i, into)
    }
    up.round_tips(draft, inward)
  }
  let cavity = match (prism, opened) {
    (Some(sides), [face]) if into > 0.0 => {
      let tall = {
        let (o, n) = draft.flat_face(face)
        let (p, _) = draft.flat_face(sides.floor)
        (o - p).dot(n)
      }
      as_tool(cavity, face, sides, tall)
    }
    _ => cavity
  }
  let (outside, _) = outer.measure()
  let (hollow, _) = cavity.measure()
  guard hollow > 0.0 && outside > hollow else {
    raise NotCovered("walls that leave no cavity")
  }
  let order = match (prism, opened) {
    (Some(sides), [_]) if into == 0.0 && sides.sides.length() == 4 =>
      // (read off the one body of this kind at hand)
      [..rotated(sides.sides, 1), sides.floor]
    (Some(sides), [_]) => [..sides.sides, sides.floor]
    _ => cavity_order(cavity, opened)
  }
  let along = outer.laid_on(cavity, opened)
  let made = if along.is_empty() {
    cavity.straighten_cut_rims(opened)
    joined(outer, cavity, opened, order)
  } else {
    joined_along(outer, cavity, opened, order, along)
  }
  let expected = outside - hollow
  made.checked(v => (v - expected).abs() <= 1.0e-9 * outside)
}

///|
/// No flat strip that nothing is left of in the cavity ends aslant at an opened face: there the
/// original refuses the shell ("the faces beside it could not be made to meet").
fn Draft::strips_clear_of(
  self : Draft,
  delta : Array[Double],
  opened : Array[Int32],
) -> Unit raise DressError {
  for i, f in self.faces {
    guard self.strip_dies(i, delta) is Some((a, b)) else { continue }
    if opened.contains(i) {
      continue
    }
    let mut clear = true
    for l in f.loops {
      for q in l {
        if q.edge != a && q.edge != b {
          let (g, h) = self.edge_faces(q.edge)
          let other = if g == i { h } else { g }
          if opened.contains(other) {
            let e = at(self.edges, a).ends
            let run = at(self.vertices, e.1).point -
              at(self.vertices, e.0).point
            clear = clear &&
              self.flat_face(other).1.cross(run).len() <= 1.0e-9 * run.len()
          }
        }
      }
    }
    guard clear else {
      raise NotCovered(
        "a face narrower than the wall that ends aslant at an opened one",
      )
    }
  }
}

///|
/// Where opened faces meet, the second's straight rims that end at the shared edge run against
/// the outer body's loop, end to end.
fn Draft::straighten_cut_rims(
  self : Draft,
  opened : Array[Int32],
) -> Unit raise DressError {
  let shared = self.edges.map(_ => 0)
  for i in opened {
    for l in at(self.faces, i).loops {
      for q in l {
        shared[q.edge] = at(shared, q.edge) + 1
      }
    }
  }
  let ends : Array[Int32] = []
  for i, n in shared {
    if n > 1 {
      ends.push(at(self.edges, i).ends.0)
      ends.push(at(self.edges, i).ends.1)
    }
  }
  for k, i in opened {
    if k == 0 {
      continue
    }
    let rims : Array[DUse] = []
    for l in at(self.faces, i).loops {
      for q in l {
        let e = at(self.edges, q.edge)
        if at(shared, q.edge) == 1 &&
          e.curve is Line(..) &&
          e.nurbs is None &&
          (ends.contains(e.ends.0) || ends.contains(e.ends.1)) {
          rims.push(q)
        }
      }
    }
    for q in rims {
      let e = at(self.edges, q.edge)
      let (a, b) = if q.forward { e.ends } else { (e.ends.1, e.ends.0) }
      self.edges[q.edge] = {
        ..e,
        curve: Line(
          start=at(self.vertices, a).point,
          end=at(self.vertices, b).point,
        ),
        interval: (0.0, 1.0),
        ends: (a, b),
      }
      for j, f in self.faces {
        guard f.surface is Plane(..) ||
          !f.loops.iter().any(l => l.iter().any(r => r.edge == q.edge)) else {
          raise NotCovered("two opened faces beside a round wall")
        }
        self.faces[j] = {
          ..f,
          loops: f.loops.map(l => {
            l.map(r => {
              if r.edge != q.edge {
                return r
              }
              {
                edge: r.edge,
                forward: r.forward == q.forward,
                pcurve: plane_pcurve(f.surface, self.edges[q.edge]),
              }
            })
          }),
        }
      }
    }
  }
}

///|
/// Doubles an edge's tolerance over a new edge's own, with its ends'.
fn Draft::doubt(self : Draft, edge : Int32) -> Unit raise DressError {
  let e = at(self.edges, edge)
  let t = fmax(e.tolerance, 4.0e-5)
  self.edges[edge] = { ..e, tolerance: t, }
  for v in [e.ends.0, e.ends.1] {
    let p = at(self.vertices, v)
    self.vertices[v] = { ..p, tolerance: fmax(p.tolerance, t), }
  }
}

///|
/// The order the cavity's faces come in: breadth first, each face's neighbours taken against
/// its loop from the second edge. (Read off bodies SolidCraft made.)
fn cavity_order(
  cavity : Draft,
  opened : Array[Int32],
) -> Array[Int32] raise DressError {
  let count = cavity.faces.length()
  let on_edge : Array[Array[Int32]] = cavity.edges.map(_ => [])
  for i, f in cavity.faces {
    for l in f.loops {
      for q in l {
        at(on_edge, q.edge).push(i)
      }
    }
  }
  let seen = Array::makei(count, i => {
    opened.contains(i) || cavity.faces[i].loops.is_empty()
  })
  let order : Array[Int32] = []
  let first : Int32? = if opened.is_empty() {
    // the face furthest down x
    let mut best : (Double, Int32)? = None
    for i, f in cavity.faces {
      if f.loops.is_empty() {
        continue
      }
      let mut top = @double.neg_infinity
      for l in f.loops {
        for q in l {
          top = fmax(top, at(cavity.vertices, q.end(cavity)).point.x)
        }
      }
      if best is None || (best is Some((b, _)) && top < b - 1.0e-9) {
        best = Some((top, i))
      }
    }
    best.map(b => b.1)
  } else {
    // the first wall after an opened face
    opened
    .get(0)
    .map(o => {
      let mut k = (o + 1) % count
      while seen[k] && k != o {
        k = (k + 1) % count
      }
      k
    })
  }
  let starts = match first {
    Some(f) => [f, ..Array::makei(count, i => i)]
    None => Array::makei(count, i => i)
  }
  for s in starts {
    if at(seen, s) {
      continue
    }
    seen[s] = true
    let queue = [s]
    let mut head = 0
    while queue.get(head) is Some(i) {
      head += 1
      order.push(i)
      for l in at(cavity.faces, i).loops {
        let n = l.length()
        for k in 0..<n {
          for g in at(on_edge, at(l, (n + 1 - k) % n).edge) {
            if !at(seen, g) {
              seen[g] = true
              queue.push(g)
            }
          }
        }
      }
    }
  }
  order
}

///|
/// How `other`, a loop of `cavity`, lies to a flat face's loop `ring` in the same plane.
fn Draft::lies(
  self : Draft,
  ring : Array[DUse],
  cavity : Draft,
  other : Array[DUse],
  face : DFace,
) -> Lies raise DressError {
  guard face.surface is Plane(origin~, u_axis~, v_axis~) else { return Within }
  fn outline(
    of_ : Draft,
    l : Array[DUse],
  ) -> Array[@values.Vec2] raise DressError {
    let out : Array[@values.Vec2] = []
    for q in l {
      let e = at(of_.edges, q.edge)
      let curve = e.nurbs.unwrap_or(e.curve)
      let steps : Int32 = if curve is Line(..) { 1 } else { 32 }
      for k in 0..<steps {
        let t = k.to_double() / steps.to_double()
        let t = if q.forward { t } else { 1.0 - t }
        let (p, _) = curve_at(
          curve,
          e.interval.0 + (e.interval.1 - e.interval.0) * t,
        )
        out.push(v2((p - origin).dot(u_axis), (p - origin).dot(v_axis)))
      }
    }
    out
  }

  let a = outline(self, ring)
  let b = outline(cavity, other)
  let mut within = 0
  for p in a {
    if inside_loops([b], p) {
      within += 1
    }
  }
  let mut around = 0
  for p in b {
    if inside_loops([a], p) {
      around += 1
    }
  }
  if within == 0 && around == b.length() {
    Within
  } else if within == a.length() && around == 0 {
    Around
  } else {
    Across
  }
}

///|
/// The outer body and its cavity as one: the cavity's walls turned inside out, the opened faces
/// cut by its outline. `order`: the cavity's walls.
fn joined(
  outer : Draft,
  cavity : Draft,
  opened : Array[Int32],
  order : Array[Int32],
) -> Draft raise DressError {
  let vertices = outer.vertices.copy()
  let edges = outer.edges.copy()
  let vertex_shift = vertices.length()
  let edge_shift = edges.length()
  vertices.append(cavity.vertices)
  for e in cavity.edges {
    edges.push({
      ..e,
      ends: (e.ends.0 + vertex_shift, e.ends.1 + vertex_shift),
    })
  }
  let faces = outer.faces.copy()
  // the edges between two opened faces: gone in the middle, where the cavity runs through
  let open_uses = outer.edges.map(_ => 0)
  for i in opened {
    for l in at(outer.faces, i).loops {
      for q in l {
        open_uses[q.edge] = at(open_uses, q.edge) + 1
      }
    }
  }
  let pieces : Map[Int32, (Int32, Int32)] = Map([])
  for i, n in open_uses {
    if n < 2 {
      continue
    }
    let e = at(outer.edges, i)
    let c = at(cavity.edges, i)
    guard e.curve is Line(start~, end~) && e.nurbs is None else {
      raise NotCovered("two opened faces with a curved edge between them")
    }
    let run = end - start
    let t = (v : Int32) => {
      (at(cavity.vertices, v).point - start).dot(run) / run.dot(run)
    }
    let a = t(c.ends.0)
    let b = t(c.ends.1)
    guard e.interval.0 < a && a < b && b < e.interval.1 else {
      raise NotCovered("a cavity that doesn't cross the opened edge inside it")
    }
    edges.push({
      ..e,
      interval: (e.interval.0, a),
      ends: (e.ends.0, c.ends.0 + vertex_shift),
    })
    edges.push({
      ..e,
      interval: (b, e.interval.1),
      ends: (c.ends.1 + vertex_shift, e.ends.1),
    })
    pieces[i] = (edges.length() - 2, edges.length() - 1)
  }
  // rims between a wall and an opened face that also end at an opened face numbered lower are
  // cut anew: short, against the opened face's loop
  let moved_last : Array[Int32] = []
  let crossed : Array[Int32] = []
  for i in opened {
    let f = at(outer.faces, i)
    let c = at(cavity.faces, i)
    let cut = f.loops
      .iter()
      .any(l => l.iter().any(q => pieces.contains(q.edge)))
    let place = (e : Int32, forward : Bool) => {
      edge: e,
      forward,
      pcurve: plane_pcurve(f.surface, at(edges, e)),
    }
    if !cut &&
      f.loops is [ring] &&
      c.loops is [inner] &&
      outer.lies(ring, cavity, inner, f) is Around {
      // the wall of a hollow: the walls beside it move out into the material, so that what is
      // left of it is a lip that faces the other way, the old outline its hole
      let onto = (e : Int32, forward : Bool) => {
        edge: e,
        forward,
        pcurve: plane_pcurve(c.surface, at(edges, e)),
      }
      let hole : Array[DUse] = []
      for q in ring.rev() {
        hole.push(onto(q.edge, !q.forward))
      }
      faces[i] = {
        ..c,
        from: f.from,
        forward: !f.forward,
        loops: [inner.map(q => onto(q.edge + edge_shift, q.forward)), hole],
      }
      continue
    }
    if !cut {
      if (f.loops, c.loops) is ([ring, ..], [inner, ..]) &&
        !(outer.lies(ring, cavity, inner, f) is Within) {
        guard f.loops.length() == 1 && c.loops.length() == 1 else {
          raise NotCovered(
            "an opened face with holes whose walls move both in and out",
          )
        }
        crossed.push(i)
      }
      let loops = f.loops.copy()
      for l in c.loops {
        let hole : Array[DUse] = []
        for q in l.rev() {
          // (a wall not flat has the hollow's outline drawn on it already)
          hole.push(
            if f.surface is (Spline(..) | RationalSpline(..)) {
              {
                edge: q.edge + edge_shift,
                forward: !q.forward,
                pcurve: q.pcurve,
              }
            } else {
              place(q.edge + edge_shift, !q.forward)
            },
          )
        }
        // from the rim of the first wall
        let first = match order.get(0) {
          Some(w) if c.loops.length() == 1 => {
            let wall = at(cavity.faces, w).loops
            place_of(l.rev(), q => {
              wall.iter().any(r => r.iter().any(x => x.edge == q.edge))
            })
          }
          _ => None
        }
        loops.push(rotated(hole, first.unwrap_or(0)))
      }
      faces[i] = { ..f, loops, }
      continue
    }
    guard f.loops is [ring] &&
      c.loops is [inner] &&
      ring.length() == inner.length() else {
      raise NotCovered("opened faces side by side with holes in them")
    }
    moved_last.push(i)
    let n = ring.length()
    // round the outer loop; at an opened edge, in to the cavity's outline and back along it
    let used = Array::make(n, false)
    let loops : Array[Array[DUse]] = []
    for s in 0..<n {
      if at(used, s) || pieces.contains(at(ring, s).edge) {
        continue
      }
      let out : Array[DUse] = []
      let mut k = s
      while !at(used, k) {
        let q = at(ring, k)
        match pieces.get(q.edge) {
          None => {
            used[k] = true
            out.push(q)
            k = (k + 1) % n
          }
          Some((low, high)) => {
            // the piece this side of the cavity, then the cavity's outline backwards to the
            // last opened edge, then that edge's far piece
            out.push(place(if q.forward { low } else { high }, q.forward))
            let mut j = (k + n - 1) % n
            while !pieces.contains(at(inner, j).edge) {
              let c = at(inner, j)
              out.push(place(c.edge + edge_shift, !c.forward))
              j = (j + n - 1) % n
            }
            let back = at(ring, j)
            guard pieces.get(back.edge) is Some((low, high)) else {
              raise Broken("an opened edge without its pieces")
            }
            out.push(place(if back.forward { high } else { low }, back.forward))
            k = (j + 1) % n
          }
        }
      }
      loops.push(out)
    }
    guard loops is [_] else {
      raise NotCovered("an opened face cut into pieces")
    }
    // from the corner of the first wall that the cut leaves whole (read off the one body of
    // this kind at hand)
    let corners : Array[Int32] = []
    if order.get(0) is Some(w) {
      for l in at(cavity.faces, w).loops {
        for q in l {
          corners.push(q.start(cavity) + vertex_shift)
        }
      }
    }
    let on_cut : Array[Int32] = []
    for p in pieces.values() {
      on_cut.push(at(edges, p.0).ends.1)
      on_cut.push(at(edges, p.1).ends.0)
    }
    let ring = at(loops, 0)
    let first = place_of(ring, q => {
      let ends = edges[q.edge].ends
      let v = if q.forward { ends.0 } else { ends.1 }
      corners.contains(v) && !on_cut.contains(v)
    })
    let loops = [rotated(ring, first.unwrap_or(0))]
    check_loops_apart(loops)
    faces[i] = { ..f, loops, }
  }
  let result : Array[DFace] = []
  for i, f in faces {
    if !moved_last.contains(i) {
      result.push(f)
    }
  }
  for i in moved_last {
    result.push(at(faces, i))
  }
  for i in order {
    let f = at(cavity.faces, i)
    result.push({
      ..f,
      forward: !f.forward,
      loops: f.loops.map(l => l.map(q => { ..q, edge: q.edge + edge_shift, })),
    })
  }
  let made : Draft = {
    tolerance: outer.tolerance,
    vertices,
    edges,
    faces: result,
  }
  guard crossed.is_empty() || moved_last.is_empty() else {
    raise NotCovered("an opened face whose walls move both in and out")
  }
  let mut made = made
  for i in crossed {
    made = made.parted(i)
  }
  made
}

///|
/// Whether some of the body lies above an opened flat face. A shell with walls outside pushes
/// the opened faces out by twice the wall and 1 mm before it cuts, and takes with them what
/// walls come to lie there ("outside" | "both" of crates/doc/src/eval.rs).
fn Draft::rises_over(
  self : Draft,
  opened : Array[Int32],
) -> Bool raise DressError {
  let points : Array[@values.Vec3] = []
  for f in self.faces {
    for l in f.loops {
      for q in l {
        let e = at(self.edges, q.edge)
        let (t0, t1) = e.interval
        for k in 0..<=16 {
          let t = t0 + (t1 - t0) * k.to_double() / 16.0
          points.push(curve_at(e.nurbs.unwrap_or(e.curve), t).0)
        }
      }
    }
  }
  for i in opened {
    if at(self.faces, i).surface is Plane(..) {
      let (o, n) = self.flat_face(i)
      if points.iter().any(p => (p - o).dot(n) > 1.0e-6) {
        return true
      }
    }
  }
  false
}
