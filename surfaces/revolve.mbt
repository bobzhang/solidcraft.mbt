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
    let mut runs = 0
    for i in 1..<chain.length() {
      let (s, t) = (at(chain, i - 1), at(chain, i))
      if !(t is (Line(..) | Arc(..))) && one_curve(s, t) {
        runs += 1
      }
    }
    if runs == 0 {
      net.turn_chain(
        plane,
        chain,
        first,
        (axis_origin, d),
        start,
        sweep,
        own_sides,
      )
    } else if runs == chain.length() - 1 {
      net.turn_curve(
        plane,
        chain,
        first,
        (axis_origin, d),
        start,
        sweep,
        one_curve,
      )
    } else {
      raise NotCovered(
        "revolving a spline of several spans joined to other curves",
      )
    }
    first += chain.length()
  }
  // walls that close face out of what they enclose, whichever way the curves ran
  net.face_out(1.0e-9)
  net.made()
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
  first : Int32,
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
          (Profile(segment=first + k) : @brep.FaceOrigin)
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
  if backwards && !own_sides && !encloses {
    for i in before..<self.faces.length() {
      let f = at(self.faces, i)
      f.forward = !f.forward
    }
  }
}

///|
/// One free-form curve turned into one face.
fn Net::turn_curve(
  self : Net,
  plane : @values.Plane,
  chain : Array[@values.Seg2],
  first : Int32,
  axis : (@values.Vec2, @values.Vec2),
  start : Double,
  sweep : Double,
  one_curve : (@values.Seg2, @values.Seg2) -> Bool,
) -> Unit raise SurfacesError {
  let (points, side) = beside_axis(chain, axis)
  if points.iter().any(p => p.y.abs() < 1.0e-7) {
    raise NotCovered("revolving a spline that touches the axis")
  }
  if sweep.abs() >= 2.0 * PI - 1.0e-7 {
    raise NotCovered("revolving a spline a full turn")
  }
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
  let angle = sweep.abs()
  let ring = (p : @values.Vec3, from : Double) => {
    let foot = o + turn.scale((p - o).dot(turn))
    let r = p - foot
    let x = unit_of(r)
    let y = turn.cross(x)
    let x = x.scale(@det.cos(from)) + y.scale(@det.sin(from))
    let plane : @values.Plane = { origin: foot, x, y: k.cross(x), }
    arc_form(plane, v2(0.0, 0.0), r.len(), 0.0, angle)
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
  let corners = if closes {
    [(0, 0), (0, width - 1)]
  } else {
    [(0, 0), (last, 0), (last, width - 1), (0, width - 1)]
  }
  for x in corners {
    self.vertices.push({ point: plain(at(at(net, x.0), x.1)), tolerance, })
  }
  let e = self.edges.length()
  let seam = if closes {
    self.edges.push(edge_along(column(0), (base, base), tolerance))
    self.edges.push(edge_along(row(0), (base, base + 1), tolerance))
    self.edges.push(
      edge_along(column(width - 1), (base + 1, base + 1), tolerance),
    )
    1
  } else {
    self.edges.push(edge_along(column(0), (base, base + 1), tolerance))
    self.edges.push(edge_along(row(last), (base + 1, base + 2), tolerance))
    self.edges.push(
      edge_along(column(width - 1), (base + 3, base + 2), tolerance),
    )
    self.edges.push(edge_along(row(0), (base, base + 3), tolerance))
    3
  }
  let use_ = (i, forward, p, q, over) => {
    ({ edge: e + i, forward, pcurve: uv_line(p, q, over), } : NUse)
  }
  self.faces.push({
    surface: RationalSpline(u_knots=form.knots, v_knots~, homogeneous=net),
    nurbs: None,
    domain: ((a, b), (c, d)),
    loops: [
      [
        use_(0, true, v2(a, c), v2(b, c), (a, b)),
        use_(1, true, v2(b, c), v2(b, d), (c, d)),
        use_(2, false, v2(a, d), v2(b, d), (a, b)),
        use_(seam, false, v2(a, c), v2(a, d), (c, d)),
      ],
    ],
    forward: sweep > 0.0,
    from: {
      origins: Array::makei(chain.length(), i => Profile(segment=first + i)),
      change: Generated,
    },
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
