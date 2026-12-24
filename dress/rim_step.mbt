// New in this port, not ported: shells whose opened round faces the walls run into smoothly all
// round a circle, or that are hollow. SolidCraft (its engine is solidcore-ops/src/offset.rs)
// closes the wall there square to the opened face, along the edge they share.

///|
/// The step's own face: SolidCraft gives it the name of a face beside it by a tag of its
/// engine's, which this port doesn't have; so it is one of no known origin.
let step_face : FaceFrom = Cap(end=true)

///|
/// Whether an opened round face is among these whose walls all end in whole circles that they run
/// into smoothly.
fn Draft::opens_at_rings(
  self : Draft,
  opened : Array[Int32],
) -> Bool raise DressError {
  if opened.iter().all(i => self.faces[i].surface is Plane(..)) {
    return false
  }
  let mut some = false
  for i in opened {
    for l in at(self.faces, i).loops {
      for q in l {
        let (a, b) = self.sides_of(q.edge)
        let other = if a == i { b } else { a }
        if opened.contains(other) {
          continue
        }
        let e = at(self.edges, q.edge)
        guard e.ends.0 == e.ends.1 &&
          e.curve is Circle(..) &&
          self.is_smooth(i, other, q.edge) else {
          return false
        }
        some = true
      }
    }
  }
  some
}

///|
/// The shell opened at such faces: the body's walls, the same walls `into` further in, and
/// between the two rims of each opening a flat ring or a piece of a cylinder.
fn Draft::ringed(
  self : Draft,
  opened : Array[Int32],
  into : Double,
) -> Dressed raise DressError {
  let count = self.faces.length()
  let walls = Array::makei(count, i => !opened.contains(i))
  let inward = Array::make(count, -into)
  for i, f in self.faces {
    guard !f.dies(at(inward, i)) else {
      raise NotCovered("walls as thick as a round beside an opened one")
    }
  }
  let inner = self.moved(inward, into * (1.0 + 2.0.sqrt()), i => Inner(i))
  guard inner.edges.length() == self.edges.length() &&
    inner.faces.length() == count else {
    raise NotCovered("walls that lose an edge when they move in")
  }
  inner.stays_apart(self, walls, into)
  let out : Draft = {
    tolerance: self.tolerance,
    vertices: self.vertices.copy(),
    edges: self.edges.copy(),
    faces: [],
  }
  let vertex_shift = out.vertices.length()
  let edge_shift = out.edges.length()
  out.vertices.append(inner.vertices)
  for e in inner.edges {
    out.edges.push({
      ..e,
      ends: (e.ends.0 + vertex_shift, e.ends.1 + vertex_shift),
    })
  }
  let rims : Array[DFace] = []
  for i, f in self.faces {
    if !at(walls, i) {
      continue
    }
    out.faces.push(f)
    for l in f.loops {
      for q in l {
        let (a, b) = self.sides_of(q.edge)
        let other = if a == i { b } else { a }
        if at(walls, other) {
          continue
        }
        let e = at(self.edges, q.edge)
        let sense = q.forward == f.forward
        // the wall's normal and the way off it, both at the rim's middle
        let n = self.normal_at(i, q)
        let (_, d) = curve_at(
          e.nurbs.unwrap_or(e.curve),
          0.5 * (e.interval.0 + e.interval.1),
        )
        rims.push(
          out.ring_step(
            q.edge,
            q.edge + edge_shift,
            sense,
            n,
            unit_of((if sense { d } else { -d }).cross(n)),
            into,
          ),
        )
      }
    }
  }
  for i, f in inner.faces {
    if at(walls, i) {
      out.faces.push({
        ..f,
        forward: !f.forward,
        loops: f.loops.map(l => l.map(q => { ..q, edge: q.edge + edge_shift, })),
      })
    }
  }
  out.faces.append(rims)
  out.checked_apart()
}

///|
/// `checked` for walls that may lie apart, each piece on its own.
fn Draft::checked_apart(self : Draft) -> Dressed raise DressError {
  let pieces = self.shells()
  guard pieces.length() > 1 else { return self.checked(v => v > 0.0) }
  let made = pieces.map(s => {
    { ..self, faces: s.map(f => at(self.faces, f)), }.checked(v => v > 0.0)
  })
  let all = @boolean.compound(made.map(m => m.body)[:]) catch {
    e => raise NotCovered(e.message())
  }
  let from : Array[FaceFrom] = []
  for m in made {
    from.append(m.faces)
  }
  guard all.brep.faces.length() == from.length() &&
    all.faces.length() == from.length() else {
    raise Broken("pieces that lose a face together")
  }
  let faces = all.faces.map(i => at(from, i))
  // which piece goes on as the body: known (from SolidCraft's answers) for two that are alike,
  // and where the first still has the body's straight wall and the other hasn't
  guard made is [a, b] else { raise pieces_apart }
  let ((v, _), (w, _)) = (measure(a.body), measure(b.body))
  if (v - w).abs() > 1.0e-9 * v {
    let walled = (m : Dressed) => {
      let mut some = false
      for i, x in m.faces {
        if x is Operand(_) &&
          m.body.faces.get(i) is Some({ surface: Cylinder(..), .. }) {
          some = true
        }
      }
      some
    }
    guard walled(a) != walled(b) else { raise pieces_apart }
    let first = if walled(a) { a } else { b }
    guard first.faces.contains(at(faces, 0)) else { raise pieces_apart }
  }
  { body: all.brep, faces, warning: "", }
}

///|
let pieces_apart : DressError = NotCovered(
  "a shell that comes apart into unlike pieces",
)

///|
/// The ring between rim `top` of a wall and the same rim `deep` further in, that faces along
/// `away`, off the wall; `n` is the wall's normal, both at the rim's middle. `sense`: whether the wall, seen from outside, runs along the rim.
fn Draft::ring_step(
  self : Draft,
  top : Int32,
  low : Int32,
  sense : Bool,
  n : @values.Vec3,
  away : @values.Vec3,
  deep : Double,
) -> DFace raise DressError {
  let a = at(self.edges, top)
  let b = at(self.edges, low)
  guard a.curve is Circle(frame=f, radius=r) &&
    b.curve is Circle(frame=g, radius=s) else {
    raise NotCovered("a rim that is no circle")
  }
  let axis = f.x_axis.cross(f.y_axis)
  let odd = NotCovered("a rim whose step is neither flat nor straight up")
  let near = 1.0e-9 * (1.0 + r + deep)
  if n.dot(axis).abs() < 1.0e-9 {
    // flat: two circles about one place
    guard (f.origin - g.origin).len() < near &&
      ((r - s).abs() - deep).abs() < near &&
      away.cross(axis).len() < 1.0e-9 else {
      raise odd
    }
    let x = f.x_axis
    let surface = @brep.Surface::Plane(
      origin=f.origin,
      u_axis=x,
      v_axis=away.cross(x),
    )
    // slit from rim to rim, as the original writes it
    let start = at(self.vertices, a.ends.0).point
    let end = at(self.vertices, b.ends.0).point
    guard ((start - end).len() - deep).abs() < 1.0e-7 else { raise odd }
    let slit = self.edge({
      curve: Line(start~, end~),
      nurbs: None,
      interval: (0.0, 1.0),
      ends: (a.ends.0, b.ends.0),
      tolerance: 2.0e-5,
    })
    let on = (edge : Int32, forward : Bool) => {
      edge,
      forward,
      pcurve: plane_pcurve(surface, at(self.edges, edge)),
    }
    let loops = [
      [on(top, !sense), on(slit, true), on(low, sense), on(slit, false)],
    ]
    return {
      surface,
      nurbs: None,
      domain: around(loops),
      loops,
      forward: true,
      from: step_face,
    }
  }
  guard n.cross(axis).len() < 1.0e-9 &&
    (r - s).abs() < near &&
    (f.origin - g.origin - n.scale(deep)).len() < near &&
    b.nurbs.unwrap_or(b.curve) is RationalSpline(knots~, homogeneous~) else {
    raise odd
  }
  let start = at(self.vertices, b.ends.0).point
  let end = at(self.vertices, a.ends.0).point
  guard (start + n.scale(deep) - end).len() < 1.0e-7 else { raise odd }
  let (t0, t1) = b.interval
  let seam = self.edge({
    curve: Spline(knots=[0.0, 0.0, deep, deep], points=[start, end]),
    nurbs: None,
    interval: (0.0, deep),
    ends: (b.ends.0, a.ends.0),
    tolerance: 2.0e-5,
  })
  let (_, d) = curve_at(b.nurbs.unwrap_or(b.curve), 0.5 * (t0 + t1))
  // the rims run the same way round, so that one use of each fits both
  let (_, c) = curve_at(a.nurbs.unwrap_or(a.curve), 0.5 * (t0 + t1))
  guard d.dot(c) > 0.0 && a.interval == b.interval else { raise odd }
  let forward = d.cross(n).dot(away) > 0.0
  guard sense == forward else { raise odd }
  let along = (edge : Int32, forward : Bool, v : Double) => {
    edge,
    forward,
    pcurve: straight2((t0, t1), v2(t0, v), v2(t1, v)),
  }
  let up = (forward : Bool, u : Double) => {
    edge: seam,
    forward,
    pcurve: straight2((0.0, deep), v2(u, 0.0), v2(u, deep)),
  }
  {
    surface: Cylinder(frame=g, radius=s),
    nurbs: Some(
      RationalSpline(
        u_knots=knots,
        v_knots=[0.0, 0.0, deep, deep],
        homogeneous=homogeneous.map(p => [p, raised_point(p, n.scale(deep))]),
      ),
    ),
    domain: ((t0, t1), (0.0, deep)),
    loops: [
      [
        along(low, true, 0.0),
        up(true, t1),
        along(top, false, deep),
        up(false, t0),
      ],
    ],
    forward,
    from: step_face,
  }
}

///|
/// Whether every opened face is a valley's cylinder between square ends.
fn Draft::opens_valleys(
  self : Draft,
  opened : Array[Int32],
) -> Bool raise DressError {
  for i in opened {
    if !(at(self.faces, i).surface is Cylinder(..)) || self.bulges(i) {
      return false
    }
  }
  !opened.is_empty()
}

///|
/// The shell opened at such faces: the closed shell, less the piece of a thick pipe over each of
/// them.
fn Draft::opened_valleys(
  self : Draft,
  body : @brep.Brep,
  opened : Array[Int32],
  into : Double,
) -> Dressed raise DressError {
  let count = self.faces.length()
  let inward = Array::make(count, -into)
  for i, f in self.faces {
    guard !f.dies(at(inward, i)) else {
      raise NotCovered("walls as thick as a round beside an opened one")
    }
  }
  let inner = self.moved(inward, into * (1.0 + 2.0.sqrt()), i => Inner(i))
  inner.stays_apart(self, Array::makei(count, i => !opened.contains(i)), into)
  let tool = inner.checked(v => v > 0.0)
  let (body, from) = combined(body, tool.body, Difference)
  let mut now : (@brep.Brep, Array[FaceFrom]) = (
    body,
    from.map(o => {
      match o {
        [(0, i), ..] => Operand(i)
        [(_, i), ..] => at(tool.faces, i)
        [] => raise Broken("faces of no origin")
      }
    }),
  )
  for i in opened {
    now = self.pipe_out(inner, now, i, opened, into)
  }
  let (made, faces) = now
  for x in faces {
    guard !(x is Inner(i) && opened.contains(i)) else {
      raise NotCovered("a shell that doesn't open where it should")
    }
  }
  guard @boolean.material_regions(made).length() == 1 else {
    raise NotCovered("a shell that comes apart")
  }
  made.validate_built() catch {
    e => raise Broken(e.to_string())
  }
  { body: made, faces, warning: "", }
}

///|
/// `now` without what lies over valley `i`, as deep as the walls and between the walls of the
/// hollow at its ends.
fn Draft::pipe_out(
  self : Draft,
  inner : Draft,
  now : (@brep.Brep, Array[FaceFrom]),
  i : Int32,
  opened : Array[Int32],
  into : Double,
) -> (@brep.Brep, Array[FaceFrom]) raise DressError {
  let odd = NotCovered("an opened hollow round that doesn't end squarely")
  guard at(self.faces, i).surface is Cylinder(frame~, radius~) &&
    at(self.faces, i).loops is [ring] &&
    ring.length() == 4 else {
    raise odd
  }
  let axis = frame.x_axis.cross(frame.y_axis)
  // its two smooth edges, straight; and the walls at its ends, flat and square to it
  let spots : Array[(Double, @values.Vec3)] = []
  let ends : Array[Int32] = []
  for q in ring {
    let (a, b) = self.sides_of(q.edge)
    let other = if a == i { b } else { a }
    guard other != i && !opened.contains(other) else { raise odd }
    let e = at(self.edges, q.edge)
    match e.nurbs.unwrap_or(e.curve) {
      Line(..) | Spline(_) => {
        guard self.is_smooth(i, other, q.edge) else { raise odd }
        let p = e.middle() - frame.origin
        spots.push((0.0, unit_of(p - axis.scale(p.dot(axis)))))
      }
      _ => {
        guard at(self.faces, other).surface is Plane(..) &&
          self.flat_face(other).1.cross(axis).len() < 1.0e-9 else {
          raise odd
        }
        ends.push(other)
      }
    }
  }
  guard spots is [(_, d0), (_, d1)] && ends is [e0, e1] && e0 != e1 else {
    raise odd
  }
  let height = (f : Int32) => {
    let (o, _) = inner.flat_face(f)
    (o - frame.origin).dot(axis)
  }
  let (z0, z1) = (fmin(height(e0), height(e1)), fmax(height(e0), height(e1)))
  let turn = @det.atan2(d0.cross(d1).dot(axis), d0.dot(d1))
  guard turn.abs() > 1.0e-3 && turn.abs() < 3.1 && z1 - z0 > 1.0e-6 else {
    raise odd
  }
  let first = if turn > 0.0 { d0 } else { d1 }
  let turn = turn.abs()
  let y = axis.cross(first)
  let low = radius - fmin(0.5 * radius, into)
  let high = radius + into
  let spot = (r : Double, a : Double) => v2(r * @det.cos(a), r * @det.sin(a))
  let profile : @values.Loop2 = {
    segs: [
      Line(a=v2(low, 0.0), b=v2(high, 0.0)),
      Arc(center=v2(0.0, 0.0), radius=high, start=0.0, sweep=turn),
      Line(a=spot(high, turn), b=spot(low, turn)),
      Arc(center=v2(0.0, 0.0), radius=low, start=turn, sweep=-turn),
    ],
  }
  let pipe = @extrude.extrude_region(
    { origin: frame.origin, x: first, y, },
    { outer: profile, holes: [], },
    z0,
    z1,
  ) catch {
    Invalid(m) | Failed(m) =>
      raise NotCovered("the piece over an opened round: \{m}")
  }
  let (before, _) = measure(now.0)
  let (made, from) = combined(now.0, pipe.brep, Difference)
  let (after, _) = measure(made)
  // nothing but the wall over the round goes
  let want = 0.5 * turn * (high * high - radius * radius) * (z1 - z0)
  guard (before - after - want).abs() < 1.0e-6 * (1.0 + want) else {
    raise NotCovered("an opened hollow round with something in front of it")
  }
  let low_end = if height(e0) < height(e1) { e0 } else { e1 }
  let high_end = if low_end == e0 { e1 } else { e0 }
  let faces = from.map(o => {
    match o {
      [(0, k), ..] => at(now.1, k)
      [(_, k), ..] =>
        match at(pipe.origins, k) {
          EndCap => Inner(high_end)
          Side(..) => step_face
          _ => Inner(low_end)
        }
      [] => raise Broken("faces of no origin")
    }
  })
  (made, faces)
}
