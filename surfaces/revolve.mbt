// Sheets revolved from sketch curves: `revolve_sheet`, `revolve_sheet_whole_curves` of
// crates/kernel-solidcore/src/surfaces.rs and their check in checks.rs. New in this port: the
// walls are those of the solid the `primitives` package turns out of the chain closed by lines
// far from it, without its caps and the walls over those lines; a free-form curve of several
// spans is turned here.

///|
/// A surface revolved from chains of sketch segments on `plane` about the sketch line through
/// `axis_origin` along `axis_dir`: each chain turned from `start` through `sweep` radians, a
/// positive angle carrying it toward the plane's normal. No caps; a solid where the walls
/// close. Faces face the way their curve runs crossed with the plane's normal, as
/// `extrude_sheet`'s do, and have the same origins (`Profile(segment)`) and names.
///
/// `one_curve` is `extrude_sheet`'s. A free-form curve of several spans is covered alone in its
/// chain, off the axis, over less than a full turn.
///
/// With `own_sides` each face faces along its surface's own normal, whichever way the curve
/// runs, so the faces of one chain can disagree (`revolve_sheet_legacy_sides`).
pub fn revolve_sheet(
  plane : @values.Plane,
  chains : Array[Array[@values.Seg2]],
  axis_origin : @values.Vec2,
  axis_dir : @values.Vec2,
  start : Double,
  sweep : Double,
  one_curve~ : (@values.Seg2, @values.Seg2) -> Bool = (_, _) => false,
  own_sides~ : Bool = false,
) -> Made raise SurfacesError {
  let turn = 2.0 * PI
  let finite = axis_origin.x.is_finite() &&
    axis_origin.y.is_finite() &&
    axis_dir.x.is_finite() &&
    axis_dir.y.is_finite()
  guard frame_ok(plane) && finite else {
    raise Refused("revolve frame is not finite and orthonormal")
  }
  guard start.is_finite() &&
    sweep.is_finite() &&
    start.abs() <= turn &&
    sweep.abs() <= turn + 1.0e-9 else {
    raise Refused("revolve angles must be finite, a full turn at most")
  }
  guard sweep.abs() >= 1.0e-6 else { raise Refused("revolve angle is zero") }
  check_chains(chains, "revolve")
  let length = @det.hypot(axis_dir.x, axis_dir.y)
  guard length > 1.0e-12 else { raise Refused("revolve axis has no direction") }
  let d = axis_dir.over(length)
  let net = Net::new(0.0)
  let mut first = 0
  for chain in chains {
    let n = chain.length()
    let before = net.faces.length()
    let joined = (i : Int32, k : Int32) => {
      let (s, t) = (at(chain, i), at(chain, k))
      !(t is (Line(..) | Arc(..))) && one_curve(s, t)
    }
    let runs = Array::makei(n, i => i).filter(i => i > 0 && joined(i - 1, i))
    if runs.is_empty() {
      let ids = Array::makei(n, i => first + i)
      net.turn_chain(
        plane,
        chain,
        ids,
        (axis_origin, d),
        start,
        sweep,
        own_sides,
      )
    } else if runs.length() == n - 1 {
      let ids = Array::makei(n, i => first + i)
      net.turn_curve(
        plane,
        chain,
        ids,
        (axis_origin, d),
        start,
        sweep,
        one_curve,
        own_sides,
      )
    } else {
      // each curve of several spans is one face, the segments between them turned as they are
      let (points, _) = beside_axis(chain, (axis_origin, d))
      let closed = at(chain, n - 1).end().dist2(at(chain, 0).start()) <= 1.0e-6
      if closed && points.iter().any(p => p.y.abs() < 1.0e-7) {
        raise Refused(
          "not supported yet: a closed curve touching the revolve axis",
        )
      }
      // a curve that runs on over the chain's start is taken from its own
      let mut from = 0
      if closed {
        while from < n && joined((from + n - 1) % n, from) {
          from += 1
        }
      }
      let order = Array::makei(n, i => (from + i) % n)
      let mut i = 0
      while i < n {
        let whole = i + 1 < n && joined(at(order, i), at(order, i + 1))
        let mut j = i + 1
        while j < n && joined(at(order, j - 1), at(order, j)) == whole {
          if !whole && j + 1 < n && joined(at(order, j), at(order, j + 1)) {
            break
          }
          j += 1
        }
        let places = order[i:j].to_owned()
        let part = places.map(k => chain[k])
        let ids = places.map(k => first + k)
        if whole {
          net.turn_curve(
            plane,
            part,
            ids,
            (axis_origin, d),
            start,
            sweep,
            one_curve,
            own_sides,
          )
        } else {
          let (beside, _) = beside_axis(part, (axis_origin, d)) catch {
            _ => raise NotCovered("revolving a curve that lies on the axis")
          }
          ignore(beside)
          net.turn_chain(
            plane,
            part,
            ids,
            (axis_origin, d),
            start,
            sweep,
            own_sides,
          )
        }
        i = j
      }
      net.sew(1.0e-6)
    }
    first += n
    if sweep.abs() >= turn - 1.0e-7 &&
      (
        turns_inward(chain, (axis_origin, d), sweep) ||
        sewn_over(chain, joined, (axis_origin, d), sweep)
      ) {
      for i in before..<net.faces.length() {
        if at(net.faces, i).nurbs is None {
          net.faces[i] = at(net.faces, i).exchanged()
        }
      }
    }
  }
  // walls that close face out of what they enclose, whichever way the curves ran
  net.face_out(1.0e-9)
  for i, f in net.faces.copy() {
    net.faces[i] = f.on_own_form()
  }
  net.made()
}

///|
/// A cylinder, cone, ball or ring on its exact form as the original has it, whichever way the curve
/// was drawn: u round the axis and v so that the form's normal is the surface's own, out of
/// its axis, centre or tube, and u and v exchanged where the face faces the other way.
fn NFace::on_own_form(self : NFace) -> NFace raise SurfacesError {
  guard self.nurbs is Some(form) else { return self }
  let ((a, b), (c, d)) = self.domain
  let (p, du, dv) = surface_at(form, (a + b) / 2.0, (c + d) / 2.0)
  let out = match self.surface {
    Cylinder(frame~, ..) | Cone(frame~, ..) => {
      let axis = frame.x_axis.cross(frame.y_axis)
      let q = p - frame.origin
      q - axis.scale(q.dot(axis))
    }
    Sphere(frame~, ..) => p - frame.origin
    Torus(frame~, major_radius~, ..) => {
      let axis = frame.x_axis.cross(frame.y_axis)
      let q = p - frame.origin
      let beside = q - axis.scale(q.dot(axis))
      q - unit_of(beside).scale(major_radius)
    }
    _ => return self
  }
  let f = if du.cross(dv).dot(out) < 0.0 { self.run_back() } else { self }
  if f.forward {
    f
  } else {
    f.exchanged()
  }
}

///|
/// Whether the walls of a chain that encloses a solid over a full turn face into it as they are
/// swept, u round the axis and v along the curve: the original's sewing turns such a face over
/// by exchanging its u and v.
fn turns_inward(
  chain : Array[@values.Seg2],
  axis : (@values.Vec2, @values.Vec2),
  sweep : Double,
) -> Bool raise SurfacesError {
  let (points, side) = beside_axis(chain, axis)
  let last = at(points, points.length() - 1)
  let head = at(points, 0)
  let on_axis = (p : @values.Vec2) => p.y.abs() < 1.0e-7
  guard last.dist2(head) <= 1.0e-6 || (on_axis(head) && on_axis(last)) else {
    return false
  }
  // (off the axis, along the turn's axis), once round
  let mut area = 0.0
  for i, p in points {
    let q = points[(i + 1) % points.length()]
    area += side * p.y * q.x - side * q.y * p.x
  }
  // about `d` times `side` the curve turns toward the plane's normal
  area * side * (if sweep < 0.0 { -1.0 } else { 1.0 }) < 0.0
}

///|
/// Whether sewing the walls of an open chain over a full turn turns its free-form walls over. Each
/// comes with a normal of its own: a free-form one's follows its curve, a cone's or a ring's
/// points out of its axis or tube, a flat one's along the axis whichever way its line runs.
/// The sewing keeps the side most of them agree on, the first one's where as many are for the
/// other.
fn sewn_over(
  chain : Array[@values.Seg2],
  joined : (Int32, Int32) -> Bool raise SurfacesError,
  axis : (@values.Vec2, @values.Vec2),
  sweep : Double,
) -> Bool raise SurfacesError {
  let (points, side) = beside_axis(chain, axis)
  let last = at(points, points.length() - 1)
  let head = at(points, 0)
  let on_axis = (p : @values.Vec2) => p.y.abs() < 1.0e-7
  if last.dist2(head) <= 1.0e-6 || (on_axis(head) && on_axis(last)) {
    return false
  }
  let (o, d) = axis
  let sense = side * (if sweep < 0.0 { -1.0 } else { 1.0 })
  // (along the axis, off it)
  let placed = (p : @values.Vec2) => {
    let q = p - o
    v2(q.x * d.x + q.y * d.y, side * d.cross2(q))
  }
  // whether the wall's own normal is the one that follows the curve
  let follows = []
  for i, s in chain {
    if i > 0 && joined(i - 1, i) {
      continue
    }
    follows.push(
      match s {
        Line(a~, b~) => {
          let v = placed(b) - placed(a)
          if v.x.abs() > 1.0e-9 * v.y.abs() {
            sense * v.x > 0.0
          } else {
            v.y < 0.0
          }
        }
        Arc(center~, radius~, start~, sweep~) => {
          let t = start + sweep / 2.0
          let out = v2(@det.cos(t), @det.sin(t))
          let along = v2(-out.y, out.x).scale(
            if sweep < 0.0 {
              -1.0
            } else {
              1.0
            },
          )
          let v = placed(o + along)
          let q = placed(center + out.scale(radius)) - placed(center)
          sense * (v.x * q.y - v.y * q.x) > 0.0
        }
        _ => true
      },
    )
  }
  let agree = follows.filter(f => f).length() * 2 - follows.length()
  agree < 0 || (agree == 0 && !at(follows, 0))
}

///|
/// The points of a chain as (along the axis, off it), and the side it lies on.
fn beside_axis(
  chain : Array[@values.Seg2],
  axis : (@values.Vec2, @values.Vec2),
) -> (Array[@values.Vec2], Double) raise SurfacesError {
  let (o, d) = axis
  let points = []
  for s in chain {
    for i in 0..<=48 {
      let p = seg_point(s, i.to_double() / 48.0) - o
      points.push(v2(p.x * d.x + p.y * d.y, d.cross2(p)))
    }
  }
  if points.iter().any(p => p.y < -1.0e-7) &&
    points.iter().any(p => p.y > 1.0e-7) {
    raise Refused("the curves cross the revolve axis")
  }
  let mut far = 0.0
  for p in points {
    if p.y.abs() > far.abs() {
      far = p.y
    }
  }
  if far.abs() < 1.0e-7 {
    raise Refused("the curves lie on the revolve axis")
  }
  (points, if far > 0.0 { 1.0 } else { -1.0 })
}

///|
fn seg_point(s : @values.Seg2, t : Double) -> @values.Vec2 raise SurfacesError {
  let (curve, _) = seg_curve(@values.plane_xy, s)
  let k = form_of(curve, (0.0, 1.0)).knots
  let (a, b) = (at(k, 0), at(k, k.length() - 1))
  let p = curve_at(curve, a + (b - a) * t).0
  v2(p.x, p.y)
}

///|
fn Net::turn_chain(
  self : Net,
  plane : @values.Plane,
  chain : Array[@values.Seg2],
  ids : Array[Int32],
  axis : (@values.Vec2, @values.Vec2),
  start : Double,
  sweep : Double,
  own_sides : Bool,
) -> Unit raise SurfacesError {
  let (points, side) = beside_axis(chain, axis)
  let n = chain.length()
  let head = at(chain, 0).start()
  let tail = at(chain, n - 1).end()
  let closed = tail.dist2(head) <= 1.0e-6
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  let mut out = 0.0
  for p in points {
    lo = fmin(lo, p.x)
    hi = fmax(hi, p.x)
    out = fmax(out, p.y.abs())
  }
  if closed && points.iter().any(p => p.y.abs() < 1.0e-7) {
    raise Refused("not supported yet: a closed curve touching the revolve axis")
  }
  // A full turn of a loop, or of a curve from the axis back to it, encloses a solid, whose faces
  // face out whichever way the curves ran.
  let on_axis = (p : @values.Vec2) => axis.1.cross2(p - axis.0).abs() < 1.0e-7
  let encloses = sweep.abs() >= 2.0 * PI - 1.0e-7 &&
    (closed || (on_axis(head) && on_axis(tail)))
  let own_sides = own_sides && !encloses
  let (o, d) = axis
  let size = hi - lo + out
  let place = (
    t : Double,
    r : Double,
    // `d` turned a quarter counter-clockwise points to the positive side
  ) => o + d.scale(t) + v2(-d.y, d.x).scale(r * side)
  let mut backwards = false
  let region : @values.Region2 = if closed || encloses {
    // a curve from the axis back to it closes along the axis, which turns into nothing
    let own : @values.Loop2 = {
      segs: if closed {
        chain
      } else {
        [..chain, Line(a=tail, b=head)]
      },
    }
    if own.is_left() {
      { outer: own, holes: [], }
    } else {
      backwards = true
      let segs = chain.rev().map(s => s.turned_back())
      if !closed {
        segs.push(Line(a=head, b=tail))
      }
      { outer: { segs, }, holes: [], }
    }
  } else {
    let a = place(lo - 2.7 * size, 4.1 * size)
    let b = place(hi + 3.1 * size, 4.3 * size)
    let around = (p, q) => {
      let segs : Array[@values.Seg2] = [
        ..chain,
        Line(a=tail, b=p),
        Line(a=p, b=q),
        Line(a=q, b=head),
      ]
      ({ segs, } : @values.Loop2)
    }
    let one = around(a, b)
    { outer: if one.is_left() { one } else { around(b, a) }, holes: [], }
  }
  let made = @primitives.revolve_region(
    plane,
    region,
    o,
    d,
    sweep,
    start~,
    join_arcs=false,
    own_sides~,
  ) catch {
    Invalid(m) => raise Refused(m)
    Failed(m) | Unsupported(m) => raise NotCovered(m)
  }
  let seen = Array::make(n, false)
  let before = self.faces.length()
  self.add(made.brep, i => {
    match made.origins.get(i) {
      Some(Segment(segments~, ..)) if segments.iter().all(k => k < n) => {
        let origins = segments.map(k => {
          let k = if backwards { n - 1 - k } else { k }
          seen[k] = true
          (Profile(segment=ids[k]) : @brep.FaceOrigin)
        })
        Some({ origins, change: Generated, })
      }
      _ => None
    }
  })
  |> ignore
  if seen.contains(false) {
    raise NotCovered("revolving a curve that lies on the axis")
  }
  let along = plane.x.scale(d.x) + plane.y.scale(d.y)
  for i in before..<self.faces.length() {
    let f = at(self.faces, i)
    if backwards && !own_sides && !encloses {
      f.forward = !f.forward
    }
    let f = if f.runs_along(along) { f.exchanged() } else { f }
    // the original sweeps each curve as it runs, not as the region round it does
    let f = if backwards && f.nurbs is None { f.run_back() } else { f }
    if own_sides && f.nurbs is None && f.surface is RationalSpline(_) {
      f.forward = true
    }
    self.faces[i] = f
  }
}

///|
/// The face on another net, the one its trims are on: its surface, or its exact form.
fn NFace::with_net(self : NFace, net : @brep.Surface) -> NFace {
  if self.nurbs is Some(_) {
    { ..self, nurbs: Some(net), }
  } else {
    { ..self, surface: net, }
  }
}

///|
/// Whether a face turned about an axis along `d` has its profile along its net's u.
fn NFace::runs_along(self : NFace, d : @values.Vec3) -> Bool {
  guard self.nurbs.unwrap_or(self.surface) is RationalSpline(homogeneous~, ..) else {
    return false
  }
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  let mut size = 0.0
  for row in homogeneous {
    guard row is [p, ..] && p.w != 0.0 else { return false }
    let q = v3(p.x / p.w, p.y / p.w, p.z / p.w)
    let t = q.dot(d)
    lo = fmin(lo, t)
    hi = fmax(hi, t)
    size = fmax(size, q.len())
  }
  hi - lo > 1.0e-9 * (1.0 + size)
}

///|
/// A face with its net's v run backwards, facing the same way.
fn NFace::run_back(self : NFace) -> NFace {
  let own = self.nurbs.unwrap_or(self.surface)
  guard homogeneous_net(own) is Some((u_knots, v_knots, homogeneous)) &&
    v_knots is [lo, .., hi] else {
    return self
  }
  let loops = []
  for l in self.loops {
    let out = []
    for u in l.rev() {
      guard u.pcurve is Spline(knots~, points~) else { return self }
      let pcurve : @brep.Curve2 = Spline(
        knots~,
        points=points.map(p => v2(p.x, lo + hi - p.y)),
      )
      out.push({ ..u, forward: !u.forward, pcurve, })
    }
    loops.push(out)
  }
  let (from, to) = self.domain.1
  {
    ..self.with_net(
      net_like(
        own,
        u_knots,
        v_knots.rev().map(k => lo + hi - k),
        homogeneous.map(r => r.rev()),
      ),
    ),
    domain: (self.domain.0, (lo + hi - to, lo + hi - from)),
    loops,
    forward: !self.forward,
  }
}

///|
/// A face with its net's u and v exchanged, facing the same way.
fn NFace::exchanged(self : NFace) -> NFace {
  let own = self.nurbs.unwrap_or(self.surface)
  guard homogeneous_net(own) is Some((u_knots, v_knots, homogeneous)) else {
    return self
  }
  let turned = (c : @brep.Curve2) => {
    match c {
      Spline(knots~, points~) =>
        Some(
          (Spline(knots~, points=points.map(p => v2(p.y, p.x))) : @brep.Curve2),
        )
      _ => None
    }
  }
  let loops = []
  for l in self.loops {
    let out = []
    for u in l.rev() {
      guard turned(u.pcurve) is Some(pcurve) else { return self }
      out.push({ ..u, forward: !u.forward, pcurve, })
    }
    loops.push(out)
  }
  {
    ..self.with_net(
      net_like(own, v_knots, u_knots, @nurbs.transposed(homogeneous)),
    ),
    domain: (self.domain.1, self.domain.0),
    loops,
    forward: !self.forward,
  }
}

///|
/// One free-form curve turned into one face.
fn Net::turn_curve(
  self : Net,
  plane : @values.Plane,
  chain : Array[@values.Seg2],
  ids : Array[Int32],
  axis : (@values.Vec2, @values.Vec2),
  start : Double,
  sweep : Double,
  one_curve : (@values.Seg2, @values.Seg2) -> Bool,
  own_sides : Bool,
) -> Unit raise SurfacesError {
  let (points, side) = beside_axis(chain, axis)
  if points.iter().any(p => p.y.abs() < 1.0e-7) {
    raise NotCovered("revolving a spline that touches the axis")
  }
  let whole = sweep.abs() >= 2.0 * PI - 1.0e-7
  // the curve in one piece, as the wall straight up from it has it
  let wall = extrude_sheet(plane, [chain], 0.0, 1.0, one_curve~)
  guard wall.body.faces is [_] else {
    raise NotCovered("revolving a spline that closes on itself")
  }
  let n = plane.normal()
  let head = plane.to_world(at(chain, 0).start())
  let mut found : Form? = None
  for e in Net::of(wall.body, 0).edges {
    let s = e.samples(2)
    if s.iter().all(x => (x.1 - plane.origin).dot(n).abs() < 1.0e-7) {
      let form = e.form()
      found = Some(
        if at(s, 0).1.dist(head) < 1.0e-6 {
          form
        } else {
          form.back()
        },
      )
    }
  }
  guard found is Some(form) else { raise Broken("a wall without its curve") }
  let o = plane.to_world(axis.0)
  let along = plane.x.scale(axis.1.x) + plane.y.scale(axis.1.y)
  // about this direction the curve turns toward the plane's normal
  let turn = along.scale(side)
  let k = if sweep < 0.0 { -turn } else { turn }
  let angle = if whole { 2.0 * PI } else { sweep.abs() }
  let ring = (p : @values.Vec3, from : Double) => {
    let foot = o + turn.scale((p - o).dot(turn))
    let r = p - foot
    let x = unit_of(r)
    let y = turn.cross(x)
    let x = x.scale(@det.cos(from)) + y.scale(@det.sin(from))
    let plane : @values.Plane = { origin: foot, x, y: k.cross(x), }
    arc_form(plane, v2(0.0, 0.0), r.len(), 0.0, angle, arcs=turned_arcs)
  }
  let rows = form.points.map(p => {
    // a control point of the curve may lie on the axis' other side, never on it
    let q = plain(p)
    let foot = o + turn.scale((q - o).dot(turn))
    guard (q - foot).len() > 1.0e-9 else {
      raise NotCovered("revolving a spline whose frame touches the axis")
    }
    let arc = ring(q, start)
    let points : Array[@geom.HPoint] = arc.points.map(a => {
      (
        { x: a.x * p.w, y: a.y * p.w, z: a.z * p.w, w: a.w * p.w, } :
        @geom.HPoint)
    })
    (arc.knots, points)
  })
  let v_knots = at(rows, 0).0
  let net = rows.map(r => r.1)
  let (a, b) = (at(form.knots, 0), at(form.knots, form.knots.length() - 1))
  let (c, d) = (at(v_knots, 0), at(v_knots, v_knots.length() - 1))
  let last = form.points.length() - 1
  let column = (j : Int32) => {
    let points = net.map(r => at(r, j))
    ({ knots: form.knots, points, } : Form)
  }
  let row = (i : Int32) => ({ knots: v_knots, points: at(net, i), } : Form)
  let width = at(net, 0).length()
  let tolerance = fmax(self.tolerance, 1.0e-7)
  self.tolerance = tolerance
  let base = self.vertices.length()
  // a curve that closes has one side, its seam
  let closes = plain(at(at(net, 0), 0)).dist(plain(at(at(net, last), 0))) <=
    1.0e-9
  let tie = (k : Int32) => base + k
  let e = self.edges.length()
  // a full turn has one side round the axis, its seam
  let (corners, edges, sides) = match (closes, whole) {
    (false, false) =>
      (
        [(0, 0), (last, 0), (last, width - 1), (0, width - 1)],
        [
          (column(0), (0, 1)),
          (row(last), (1, 2)),
          (column(width - 1), (3, 2)),
          (row(0), (0, 3)),
        ],
        [0, 1, 2, 3],
      )
    (true, false) =>
      (
        [(0, 0), (0, width - 1)],
        [(column(0), (0, 0)), (row(0), (0, 1)), (column(width - 1), (1, 1))],
        [0, 1, 2, 1],
      )
    (false, true) =>
      (
        [(0, 0), (last, 0)],
        [(column(0), (0, 1)), (row(last), (1, 1)), (row(0), (0, 0))],
        [0, 1, 0, 2],
      )
    (true, true) =>
      ([(0, 0)], [(column(0), (0, 0)), (row(0), (0, 0))], [0, 1, 0, 1])
  }
  for x in corners {
    self.vertices.push({ point: plain(at(at(net, x.0), x.1)), tolerance, })
  }
  for x in edges {
    self.edges.push(edge_along(x.0, (tie(x.1.0), tie(x.1.1)), tolerance))
  }
  // u runs round the axis and v along the curve, as in every surface of revolution of the original
  let use_ = (side, forward, p, q, over) => {
    ({ edge: e + at(sides, side), forward, pcurve: uv_line(p, q, over), } : NUse)
  }
  self.faces.push({
    surface: RationalSpline(
      u_knots=v_knots,
      v_knots=form.knots,
      homogeneous=@nurbs.transposed(net),
    ),
    nurbs: None,
    domain: ((c, d), (a, b)),
    loops: [
      [
        use_(3, true, v2(c, a), v2(d, a), (c, d)),
        use_(2, true, v2(d, a), v2(d, b), (a, b)),
        use_(1, false, v2(c, b), v2(d, b), (c, d)),
        use_(0, false, v2(c, a), v2(c, b), (a, b)),
      ],
    ],
    forward: own_sides || sweep < 0.0,
    from: { origins: ids.map(k => Profile(segment=k)), change: Generated, },
  })
}

///|
/// The faces `keep` of a solid as an open sheet, each with the history given: what is left of
/// a loft, sweep or pipe through closed profiles without its caps.
pub fn open_sheet(
  body : @brep.Brep,
  keep : (Int32) -> @brep.FaceHistory?,
) -> Made raise SurfacesError {
  let net = Net::new(0.0)
  net.add(body, keep) |> ignore
  net.made()
}
