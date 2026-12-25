// A face restored towards its surface: `untrim` of crates/kernel-solidcore/src/surface_untrim.rs, the picks of
// `untrim_face` in crates/smlib/src/core/trim.rs, and `untrim_face` of solidcore/crates/solidcore-ops/src/untrim.rs.
// New in this port: the face over the surface's box, whose holes keep their edges, and a round face made anew by
// `revolve_sheet`, which stands for the kernel's `closed_whole`.

///|
/// What Untrim does with a face's outer boundary.
#derive(Eq, @debug.Debug)
pub(all) enum UntrimOuter {
  Kept
  /// Back on the surface's natural bounds: a free-form surface's own, any other's the box of the face's span.
  Span
  /// As `Span`, a cylinder, cone, sphere or torus grown to its full turn, and to its poles, where it closes.
  Full
}

///|
/// Most hole picks (`MAX_PICKS`).
const MAX_HOLE_PICKS : Int32 = 10_000

///|
const NO_SUCH_HOLE : String = "no hole of the face at a picked point"

///|
/// The faces `faces` of `body`, the halves of one face to the original, untrimmed: the holes nearest `holes` (all
/// of them for `None`) taken away and the outer boundary as `outer` says. The face alone, or with `in_place` the
/// whole sheet with it untrimmed. `size` is the body's.
pub fn untrim(
  body : @brep.Brep,
  faces : Array[Int32],
  holes : Array[@values.Vec3]?,
  outer : UntrimOuter,
  in_place : Bool,
  size : Double,
) -> Made raise SurfacesError {
  let picks = holes.unwrap_or([])
  if picks.length() > MAX_HOLE_PICKS {
    raise Refused("too many holes picked")
  }
  if picks.any(p => !p.is_finite()) {
    raise Refused("a hole point is not finite")
  }
  let first = match faces {
    [first, ..] => first
    [] => raise Refused("the body has no such face")
  }
  if faces.any(i => i < 0 || i >= body.faces.length()) {
    raise Refused("the body has no such face")
  }
  let net = Net::new(0.0)
  net.add(body, i => {
    let own = faces.contains(i)
    if own || in_place {
      Some(same_face(0, i, if own { Modified } else { Kept }))
    } else {
      None
    }
  })
  |> ignore
  let own = net.faces.filter(f => f.from.change is Modified)
  let inner = []
  for k, f in own {
    for l in f.loops[1:] {
      inner.push((k, l))
    }
  }
  if own.length() > 1 {
    net.whole_rims(own)
  }
  let removes = if holes is None {
    !inner.is_empty()
  } else {
    !picks.is_empty()
  }
  if outer is Kept && !removes {
    raise Refused(
      if inner.is_empty() {
        "the face has no holes to remove (restore its outer boundary instead)"
      } else {
        "nothing to untrim: pick holes to remove or restore the outer boundary"
      },
    )
  }
  if !picks.is_empty() && inner.is_empty() {
    raise Refused("the face has no holes")
  }
  let reach = fmax(size, 1.0e-6) * 0.05 + 1.0e-6
  let gone : Array[Int32] = if holes is None {
    Array::makei(inner.length(), i => i)
  } else {
    let gone = []
    for p in picks {
      let mut best = @double.infinity
      let mut found = -1
      for i, hole in inner {
        let d = net.rim_distance([hole.1], p)
        if d < best {
          best = d
          found = i
        }
      }
      guard found >= 0 && best <= reach else { raise Refused(NO_SUCH_HOLE) }
      if !gone.contains(found) {
        gone.push(found)
      }
    }
    gone
  }
  let kept : Array[Array[Array[NUse]]] = own.map(_ => [])
  for i, hole in inner {
    if !gone.contains(i) {
      at(kept, hole.0).push(hole.1)
    }
  }
  if outer is Kept {
    let count = net.uses()
    for i in gone {
      for u in at(inner, i).1 {
        if at(count, u.edge) > 1 {
          raise NotCovered(
            "untrimming this face in place (another face uses its hole's edges)",
          )
        }
      }
    }
    for k, f in own {
      f.loops = [at(f.loops, 0), ..at(kept, k)]
    }
    return net.made()
  }
  let round = at(own, 0).surface
    is (Cylinder(..) | Cone(..) | Sphere(..) | Torus(..))
  let made = if round && (outer is Full || own.length() > 1) {
    if kept.any(k => !k.is_empty()) {
      raise NotCovered("keeping a hole of a face that is made whole")
    }
    turned_whole(net, own, outer is Full)
  } else {
    if own.length() > 1 {
      raise NotCovered("restoring a face that is held in several")
    }
    None
  }
  let rest = net.faces.filter(f => !(f.from.change is Modified))
  net.faces.clear()
  net.faces.append(rest)
  let from = same_face(0, first, Modified)
  match made {
    Some(whole) => net.add(whole, _ => Some(from)) |> ignore
    None => {
      let f = at(own, 0)
      net.over_box(f, at(kept, 0), from)
    }
  }
  net.made()
}

///|
/// Refuses the halves of a wall whose rims don't close as the original's one face does: a hole lies across them.
fn Net::whole_rims(self : Net, own : Array[NFace]) -> Unit raise SurfacesError {
  let count = self.edges.map(_ => 0)
  for f in own {
    for l in f.loops {
      for u in l {
        put(count, u.edge, at(count, u.edge) + 1)
      }
    }
  }
  // the vertices the free edges of the outer loops join
  let group = Array::makei(self.vertices.length(), i => i)
  let seen : Set[Int32] = Set([])
  for f in own {
    for u in at(f.loops, 0) {
      if at(count, u.edge) == 1 {
        let (a, b) = at(self.edges, u.edge).ends
        seen.insert(a)
        seen.insert(b)
        let (x, y) = (at(group, a), at(group, b))
        if x != y {
          for i, g in group {
            if g == y {
              group[i] = x
            }
          }
        }
      }
    }
  }
  let rims : Set[Int32] = Set([])
  for v in seen {
    rims.insert(at(group, v))
  }
  if rims.length() > 2 {
    raise NotCovered("a hole across the halves of a round face")
  }
}

///|
/// The least box of a loop's trims (`loop_uv_span`).
fn Net::tight_box(
  self : Net,
  l : Array[NUse],
) -> ((Double, Double), (Double, Double)) raise SurfacesError {
  let mut u0 = @double.infinity
  let mut u1 = @double.neg_infinity
  let mut v0 = @double.infinity
  let mut v1 = @double.neg_infinity
  for u in l {
    let (a, b) = at(self.edges, u.edge).interval
    let straight = u.pcurve is Spline(points=[_, _], ..)
    let steps = if straight { 1 } else { 64 }
    let take = (p : @values.Vec2) => {
      u0 = fmin(u0, p.x)
      u1 = fmax(u1, p.x)
      v0 = fmin(v0, p.y)
      v1 = fmax(v1, p.y)
    }
    let mut last : (Double, @values.Vec2)? = None
    for i in 0..<=steps {
      let t = if i == steps {
        b
      } else {
        a + (b - a) * (i.to_double() / steps.to_double())
      }
      let (p, d) = pcurve_at(u.pcurve, t)
      take(p)
      if !straight && last is Some((s, e)) {
        for part in [(d : @values.Vec2) => d.x, d => d.y] {
          let from = part(e)
          if (from > 0.0) != (part(d) > 0.0) {
            let mut lo = s
            let mut hi = t
            for _ in 0..<60 {
              let m = 0.5 * (lo + hi)
              if (part(pcurve_at(u.pcurve, m).1) > 0.0) == (from > 0.0) {
                lo = m
              } else {
                hi = m
              }
            }
            take(pcurve_at(u.pcurve, 0.5 * (lo + hi)).0)
          }
        }
      }
      last = Some((t, d))
    }
  }
  guard u0.is_finite() && v0.is_finite() && u1 > u0 && v1 > v0 else {
    raise Refused("an outer loop with no box")
  }
  ((u0, u1), (v0, v1))
}

///|
/// The curve of a surface at the constant parameter `x`, over `[a, b]` of the other one.
fn iso_form(
  s : @brep.Surface,
  along_u : Bool,
  x : Double,
  a : Double,
  b : Double,
) -> Form raise SurfacesError {
  let (u_knots, v_knots, net) = match s {
    Spline(u_knots~, v_knots~, points~) =>
      (u_knots, v_knots, points.map(r => r.map(p => hp(p, 1.0))))
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (u_knots, v_knots, homogeneous)
    Plane(..) | PlaneThrough(..) => {
      let point = (t : Double) => {
        if along_u {
          surface_at(s, t, x).0
        } else {
          surface_at(s, x, t).0
        }
      }
      return {
        knots: [a, a, b, b],
        points: [hp(point(a), 1.0), hp(point(b), 1.0)],
      }
    }
    s => raise NotCovered("restoring a face on \{kind_of(s)}")
  }
  let mix = (row : Array[@geom.HPoint], from : Int32, n : Array[Double]) => {
    let mut p : @geom.HPoint = { x: 0.0, y: 0.0, z: 0.0, w: 0.0, }
    for k, weight in n {
      let q = at(row, from + k)
      p = {
        x: p.x + q.x * weight,
        y: p.y + q.y * weight,
        z: p.z + q.z * weight,
        w: p.w + q.w * weight,
      }
    }
    // the weights of a plain net add up to one but for rounding
    if s is Spline(..) {
      { ..p, w: 1.0, }
    } else {
      p
    }
  }
  let form : Form = if along_u {
    let (from, n, _) = basis(v_knots, at(net, 0).length(), x)
    let points = []
    for row in net {
      points.push(mix(row, from, n))
    }
    { knots: u_knots, points, }
  } else {
    let (from, n, _) = basis(u_knots, net.length(), x)
    let points = []
    for j in 0..<at(net, 0).length() {
      points.push(mix(net.map(r => at(r, j)), from, n))
    }
    { knots: v_knots, points, }
  }
  form.part(a, b)
}

///|
/// Adds face `f` with its outer boundary along the box of its surface, or of its own span on one that has no
/// bounds of its own, and the holes `kept`.
fn Net::over_box(
  self : Net,
  f : NFace,
  kept : Array[Array[NUse]],
  from : @brep.FaceHistory,
) -> Unit raise SurfacesError {
  let s = f.parameters()
  let ((u0, u1), (v0, v1)) = match (f.surface, s) {
    (Spline(..) | RationalSpline(..), Spline(u_knots~, v_knots~, points=net)) =>
      (ends_of(u_knots, net.length()), ends_of(v_knots, at(net, 0).length()))
    (
      Spline(..)
      | RationalSpline(..),
      RationalSpline(u_knots~, v_knots~, homogeneous=net),
    ) => (ends_of(u_knots, net.length()), ends_of(v_knots, at(net, 0).length()))
    _ => {
      let ((a, b), (c, d)) = self.tight_box(at(f.loops, 0))
      let ((lo_u, hi_u), (lo_v, hi_v)) = match s {
        Spline(u_knots~, v_knots~, points=net) =>
          (
            ends_of(u_knots, net.length()),
            ends_of(v_knots, at(net, 0).length()),
          )
        RationalSpline(u_knots~, v_knots~, homogeneous=net) =>
          (
            ends_of(u_knots, net.length()),
            ends_of(v_knots, at(net, 0).length()),
          )
        _ => ((a, b), (c, d))
      }
      // the boundary's curves may leave the surface's own box by rounding
      ((fmax(a, lo_u), fmin(b, hi_u)), (fmax(c, lo_v), fmin(d, hi_v)))
    }
  }
  // round the box counter-clockwise: its corners, each side's curve and whether it runs along it
  let corners = [v2(u0, v0), v2(u1, v0), v2(u1, v1), v2(u0, v1)]
  let sides = [
    (iso_form(s, true, v0, u0, u1), true),
    (iso_form(s, false, u1, v0, v1), true),
    (iso_form(s, true, v1, u0, u1), false),
    (iso_form(s, false, u0, v0, v1), false),
  ]
  let tolerance = fmax(self.tolerance, 1.0e-7)
  self.tolerance = tolerance
  let points = []
  for c in corners {
    points.push(surface_at(s, c.x, c.y).0)
  }
  let spread = (g : Form) => {
    let p = plain(at(g.points, 0))
    let mut d = 0.0
    for q in g.points {
      d = fmax(d, p.dist(plain(q)))
    }
    d
  }
  let same = (g : Form, h : Form) => {
    guard g.points.length() == h.points.length() else { return false }
    for i, p in g.points {
      if plain(p).dist(plain(at(h.points, i))) > tolerance {
        return false
      }
    }
    true
  }
  let collapsed = []
  for side in sides {
    collapsed.push(spread(side.0) <= tolerance)
  }
  if collapsed.filter(x => !x).length() < 2 {
    raise NotCovered("a surface with fewer than two sides")
  }
  // one vertex for corners in one place
  let vertex_of : Array[Int32] = []
  for i, p in points {
    let mut found = None
    for j in 0..<i {
      if found is None && at(points, j).dist(p) <= tolerance {
        found = Some(at(vertex_of, j))
      }
    }
    vertex_of.push(
      match found {
        Some(v) => v
        None => {
          self.vertices.push({ point: p, tolerance, })
          self.vertices.length() - 1
        }
      },
    )
  }
  let edges : Array[Int32?] = [None, None, None, None]
  let ring : Array[NUse] = []
  for k, side in sides {
    if collapsed[k] {
      continue
    }
    let (form, along) = side
    let (a, z) = (k, (k + 1) % 4)
    let (a, z) = if along { (a, z) } else { (z, a) }
    let interval = (at(form.knots, 0), at(form.knots, form.knots.length() - 1))
    let edge = match (if k >= 2 { edges[k - 2] } else { None }) {
      // the surface closes on itself: one seam
      Some(e) if same(at(sides, k - 2).0, form) => e
      _ => {
        self.edges.push(
          edge_along(form, (at(vertex_of, a), at(vertex_of, z)), tolerance),
        )
        self.edges.length() - 1
      }
    }
    edges[k] = Some(edge)
    ring.push({
      edge,
      forward: along,
      pcurve: uv_line(at(corners, a), at(corners, z), interval),
    })
  }
  self.faces.push({
    surface: f.surface,
    nurbs: f.nurbs,
    domain: match f.surface {
      Spline(..) | RationalSpline(..) => f.domain
      _ => ((u0, u1), (v0, v1))
    },
    loops: [ring, ..kept],
    forward: f.forward,
    from,
  })
}

///|
fn ends_of(
  knots : Array[Double],
  count : Int32,
) -> (Double, Double) raise SurfacesError {
  (at(knots, knots.length() - count - 1), at(knots, count))
}

///|
/// A round face in the plane of its axis: where a point of it lies about the axis, and how far along and off it.
priv struct Axial {
  origin : @values.Vec3
  x : @values.Vec3
  y : @values.Vec3
  z : @values.Vec3
}

///|
fn Axial::of(s : @brep.Surface) -> Axial raise SurfacesError {
  let frame = match s {
    Cylinder(frame~, ..)
    | Cone(frame~, ..)
    | Sphere(frame~, ..)
    | Torus(frame~, ..) => frame
    s => raise NotCovered("making a face on \{kind_of(s)} whole")
  }
  {
    origin: frame.origin,
    x: frame.x_axis,
    y: frame.y_axis,
    z: frame.x_axis.cross(frame.y_axis),
  }
}

///|
fn Axial::angle(self : Axial, p : @values.Vec3) -> Double {
  let d = p - self.origin
  @det.atan2(d.dot(self.y), d.dot(self.x))
}

///|
/// The way off the axis and along it.
fn Axial::flat(self : Axial, p : @values.Vec3) -> @values.Vec2 {
  let d = p - self.origin
  let z = d.dot(self.z)
  v2((d - self.z.scale(z)).len(), z)
}

///|
/// The angle from `a` round to `b`, the shorter way.
fn turn_to(a : Double, b : Double) -> Double {
  let d = (b - a) % (2.0 * PI)
  if d > PI {
    d - 2.0 * PI
  } else if d < -PI {
    d + 2.0 * PI
  } else {
    d
  }
}

///|
/// The halves `own` of a round face made anew over their span: about the axis from where the first begins, and
/// along the profile; with `full` all round, and as far as the profile closes.
fn turned_whole(
  net : Net,
  own : Array[NFace],
  full : Bool,
) -> @brep.Brep? raise SurfacesError {
  let surface = at(own, 0).surface
  let t = Axial::of(surface)
  let mut start = 0.0
  let mut sweep = 0.0
  // along the profile: the height, or the angle about the ball's or the tube's middle
  let mut low = 0.0
  let mut high = 0.0
  let tube = match surface {
    Torus(major_radius~, ..) => major_radius
    _ => 0.0
  }
  let bent = surface is (Sphere(..) | Torus(..))
  let along = (q : @values.Vec2) => {
    if bent {
      @det.atan2(q.y, q.x - tube)
    } else {
      q.y
    }
  }
  let mut away = false
  for k, f in own {
    let ((u0, u1), (v0, v1)) = net.tight_box(at(f.loops, 0))
    let s = f.parameters()
    let point = (a : Double, b : Double) => {
      surface_at(s, u0 + (u1 - u0) * a, v0 + (v1 - v0) * b).0
    }
    let (mid, du, dv) = surface_at(s, 0.5 * (u0 + u1), 0.5 * (v0 + v1))
    // which way the face looks
    let foot = match surface {
      Cylinder(..) | Cone(..) => t.origin + t.z.scale((mid - t.origin).dot(t.z))
      _ => {
        let d = mid - t.origin
        let r = d - t.z.scale(d.dot(t.z))
        t.origin +
        (if tube > 0.0 { unit_of(r).scale(tube) } else { r.scale(0.0) })
      }
    }
    let normal = if f.forward { du.cross(dv) } else { dv.cross(du) }
    away = normal.dot(mid - foot) > 0.0
    // the sweep runs along the direction that keeps the distance from the axis and the height
    let (a, b) = (t.flat(point(0.25, 0.5)), t.flat(point(0.75, 0.5)))
    let sweep_u = a.dist2(b) <= 1.0e-7 * (1.0 + a.len2())
    let at_ = (turned : Double, profile : Double) => {
      if sweep_u {
        point(turned, profile)
      } else {
        point(profile, turned)
      }
    }
    let steps = 16
    let mut own_start = t.angle(at_(0.0, 0.5))
    let mut own_sweep = 0.0
    let mut own_low = along(t.flat(at_(0.5, 0.0)))
    let mut own_high = own_low
    let mut last = own_start
    let mut level = own_low
    for i in 1..<=steps {
      let x = i.to_double() / steps.to_double()
      let now = t.angle(at_(x, 0.5))
      own_sweep += turn_to(last, now)
      last = now
      let q = along(t.flat(at_(0.5, x)))
      level += if bent { turn_to(level, q) } else { q - level }
      own_low = fmin(own_low, level)
      own_high = fmax(own_high, level)
    }
    if own_sweep < 0.0 {
      own_start += own_sweep
      own_sweep = -own_sweep
    }
    if k == 0 {
      start = own_start
      sweep = own_sweep
      low = own_low
      high = own_high
    } else {
      // the halves go on round the axis or along the tube
      let shift = if bent {
        turn_to(0.5 * (low + high), 0.5 * (own_low + own_high)) -
        (0.5 * (own_low + own_high) - 0.5 * (low + high))
      } else {
        0.0
      }
      low = fmin(low, own_low + shift)
      high = fmax(high, own_high + shift)
      let after = turn_to(start, own_start)
      let after = if after < -1.0e-9 { after + 2.0 * PI } else { after }
      let on = fmax(sweep, after + own_sweep)
      let before = turn_to(own_start, start)
      let before = if before < -1.0e-9 { before + 2.0 * PI } else { before }
      let back = fmax(own_sweep, before + sweep)
      if back < on {
        start = own_start
        sweep = back
      } else {
        sweep = on
      }
    }
  }
  if full || sweep > 2.0 * PI - 1.0e-9 {
    sweep = 2.0 * PI
  }
  let seg : @values.Seg2 = match surface {
    Sphere(radius~, ..) => {
      let (low, high) = if full { (-PI / 2.0, PI / 2.0) } else { (low, high) }
      Arc(center=v2(0.0, 0.0), radius~, start=low, sweep=high - low)
    }
    Torus(major_radius~, minor_radius~, ..) => {
      let whole = (full && major_radius > minor_radius) ||
        high - low > 2.0 * PI - 1.0e-9
      Arc(
        center=v2(major_radius, 0.0),
        radius=minor_radius,
        start=low,
        sweep=if whole { 2.0 * PI } else { high - low },
      )
    }
    Cylinder(radius~, ..) => Line(a=v2(radius, low), b=v2(radius, high))
    Cone(radius_at_origin~, half_angle~, ..) => {
      let slope = @det.sin(half_angle) / @det.cos(half_angle)
      let off = (z : Double) => fmax(radius_at_origin + z * slope, 0.0)
      Line(a=v2(off(low), low), b=v2(off(high), high))
    }
    _ => return None
  }
  let (sin, cos) = @det.sin_cos(start)
  let x = t.x.scale(cos) + t.y.scale(sin)
  let plane : @values.Plane = { origin: t.origin, x, y: t.z, }
  let chain = match seg {
    // a whole circle as two arcs, as a sketch has it
    Arc(center~, radius~, start~, sweep~) if sweep >= 2.0 * PI - 1.0e-9 =>
      [
        (Arc(center~, radius~, start~, sweep=PI) : @values.Seg2),
        Arc(center~, radius~, start=start + PI, sweep=PI),
      ]
    seg => [seg]
  }
  // the plane's normal points against the way the angle grows
  let made = revolve_sheet(
    plane,
    [chain],
    v2(0.0, 0.0),
    v2(0.0, 1.0),
    0.0,
    -sweep,
  )
  let whole = Net::new(0.0)
  whole.add(made.body, i => made.faces.get(i)) |> ignore
  for f in whole.faces {
    let ((u0, u1), (v0, v1)) = whole.tight_box(at(f.loops, 0))
    let (mid, du, dv) = surface_at(
      f.parameters(),
      0.5 * (u0 + u1),
      0.5 * (v0 + v1),
    )
    let d = mid - t.origin
    let r = d - t.z.scale(d.dot(t.z))
    let foot = match surface {
      Cylinder(..) | Cone(..) => t.origin + t.z.scale(d.dot(t.z))
      _ =>
        t.origin +
        (if tube > 0.0 { unit_of(r).scale(tube) } else { r.scale(0.0) })
    }
    f.forward = (du.cross(dv).dot(mid - foot) > 0.0) == away
  }
  Some(whole.finish().0)
}
