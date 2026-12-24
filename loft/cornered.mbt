// Ported from `cornered_controlled`, `corner_mitre_lead`, `mitre_cutter`, `direction_offset`,
// `run_rails` and `mitre_of` of `crates/kernel-solidcore/src/smlib_sweeps.rs`: a sweep that
// twists, scales, keeps a direction or follows rails along a path with corners. The pieces are
// made here; joining and cutting them is the caller's, who has the booleans.

///|
/// What to do with a run of the path to end it in its corners.
pub(all) enum CornerStep {
  Join(Solid)
  Cut(@brep.Brep)
}

///|
/// A smooth run of a path with corners, swept: its body, and what is joined to it and cut from
/// it, in order, to end it in the mitres of its corners. The joined runs are the sweep.
pub(all) struct CorneredRun {
  body : Solid
  steps : Array[CornerStep]
}

///|
/// The plane halving a corner at `at`: its unit normal, the corner's axis, the line square to
/// both, the cosine of half the turn, and the turn.
priv struct Mitre {
  at : @values.Vec3
  normal : @values.Vec3
  axis : @values.Vec3
  binormal : @values.Vec3
  cos_half : Double
  turn : Double
}

///|
fn mitre_of(
  at : @values.Vec3,
  t1 : @values.Vec3,
  t2 : @values.Vec3,
) -> Mitre raise LoftError {
  let turn = @det.acos(clamp(t1.dot(t2), -1.0, 1.0))
  if turn > PI - 1.0e-3 {
    raise Invalid("the path turns back on itself at a corner")
  }
  guard unit3(t1 + t2) is Some(normal) && unit3(t1.cross(t2)) is Some(axis) else {
    raise Invalid("path corner")
  }
  {
    at,
    normal,
    axis,
    binormal: normal.cross(axis),
    cos_half: fmax(t1.dot(normal), 1.0e-6),
    turn,
  }
}

///|
/// The turn by `angle` about `axis` through `at`.
fn Carry::turn(at : @values.Vec3, axis : @values.Vec3, angle : Double) -> Carry {
  let column = (e : @values.Vec3) => turned_about(e, axis, angle)
  let turn : Carry = {
    m: (
      column(v3(1.0, 0.0, 0.0)),
      column(v3(0.0, 1.0, 0.0)),
      column(v3(0.0, 0.0, 1.0)),
    ),
    t: v3(0.0, 0.0, 0.0),
  }
  { ..turn, t: at - turn.vector(at), }
}

///|
/// How far the outline, on a plane carried by `carry`, reaches from `from` along the unit `d`:
/// exactly for lines and arcs, at most as far as its control points for a free-form piece.
fn outline_reach(
  plane : @values.Plane,
  region : @values.Region2,
  carry : Carry,
  from : @values.Vec3,
  d : @values.Vec3,
) -> Double {
  let o = (carry.point(plane.origin) - from).dot(d)
  let (dx, dy) = (carry.vector(plane.x).dot(d), carry.vector(plane.y).dot(d))
  let of = (p : @values.Vec2) => o + dx * p.x + dy * p.y
  let mut far = @double.neg_infinity
  for l in [region.outer, ..region.holes] {
    for s in l.segs {
      far = fmax(far, fmax(of(seg_point(s, 0.0)), of(seg_point(s, 1.0))))
      match s {
        Line(..) => ()
        Arc(center~, radius~, start~, sweep~) => {
          let top = @det.atan2(dy, dx)
          let from = if sweep >= 0.0 { start } else { start + sweep }
          let past = top - from
          let past = past - (past / TAU).floor() * TAU
          if past <= sweep.abs() {
            far = fmax(far, of(center) + radius * @det.hypot(dx, dy))
          }
        }
        Cubic(p0~, p1~, p2~, p3~) =>
          for p in [p0, p1, p2, p3] {
            far = fmax(far, of(p))
          }
        Conic(a~, apex~, b~, ..) =>
          for p in [a, apex, b] {
            far = fmax(far, of(p))
          }
        Bezier(points) =>
          for p in points {
            far = fmax(far, of(p))
          }
      }
    }
  }
  far
}

///|
/// How far a section goes straight on past the corner, so every point of it crosses the
/// mitre's plane to the side cut away (`corner_mitre_lead`).
fn Mitre::lead(
  self : Mitre,
  reach : (@values.Vec3, @values.Vec3) -> Double,
  leaving : Bool,
) -> Double {
  let cut = if leaving { self.normal } else { -self.normal }
  let over = (d : @values.Vec3) => reach(self.at, d)
  let behind = fmax(over(-cut), 0.0)
  let ahead = fmax(over(cut), 0.0)
  let u = fmax(over(self.axis) + over(-self.axis), 0.0)
  let v = fmax(over(self.binormal) + over(-self.binormal), 0.0)
  let span = fmax(fmax(ahead + behind, u), v)
  behind / self.cos_half * 1.1 + span * 1.0e-3 + 1.0e-6
}

///|
/// What a mitre cuts away: a box on the `n` side of its plane, round the section carried along
/// `way` by `lead` and back to the plane (`mitre_cutter`).
fn Mitre::cutter(
  self : Mitre,
  reach : (@values.Vec3, @values.Vec3) -> Double,
  way : @values.Vec3,
  n : @values.Vec3,
  lead : Double,
  beside : @geom.PathSpan,
) -> @brep.Brep raise LoftError {
  let u = self.axis
  let v = n.cross(u)
  let at = self.at
  let cos_half = fmax(way.dot(n), 1.0e-6)
  let ahead = fmax(reach(at, n), 0.0)
  let back = ahead / cos_half
  let (u_min, u_max) = (-reach(at, -u), reach(at, u))
  let dv = way.dot(v)
  let v_min = -reach(at, -v) + fmin(-back * dv, lead * dv)
  let v_max = reach(at, v) + fmax(-back * dv, lead * dv)
  let n_max = ahead + lead * cos_half
  // how far turning with an arc beside the corner can move the section
  let mut pad = (0.0, 0.0, 0.0)
  if beside is Arc(center~, axis~, angle~, ..) &&
    back > 0.0 &&
    unit3(axis) is Some(k) &&
    distance(at, center) > 0.0 {
    let theta = fmin(back / distance(at, center) * 1.1, angle.abs())
    let fall = if theta >= PI { 2.0 } else { 1.0 - @det.cos(theta) }
    let sine = if theta >= PI / 2.0 { 1.0 } else { @det.sin(theta) }
    let both = (from : @values.Vec3, w : @values.Vec3) => {
      if w.len() > 1.0e-12 {
        fmax(reach(from, w).abs(), reach(from, -w).abs())
      } else {
        0.0
      }
    }
    let moved = (w : @values.Vec3) => {
      fall * both(center, w - k.scale(w.dot(k))) + sine * both(at, w.cross(k))
    }
    pad = (moved(u), moved(v), moved(n))
  }
  let pad_u = 0.05 * fmax(u_max - u_min, 0.0) + pad.0 + 1.0e-3
  let pad_v = 0.05 * fmax(v_max - v_min, 0.0) +
    0.05 * (lead + back) +
    pad.1 +
    1.0e-3
  let pad_n = 0.05 * fmax(n_max, 0.0) + pad.2 + 1.0e-3
  let (u0, u1) = (u_min - pad_u, u_max + pad_u)
  let (v0, v1) = (v_min - pad_v, v_max + pad_v)
  let corners : Array[@values.Vec2] = [
    { x: u0, y: v0, },
    { x: u1, y: v0, },
    { x: u1, y: v1, },
    { x: u0, y: v1, },
  ]
  let segs = corners.mapi((i, a) => {
    @values.Seg2::Line(a~, b=corners[(i + 1) % 4])
  })
  let plane : @values.Plane = { origin: at, x: u, y: v, }
  let rise = plane.normal().dot(n) * (n_max + pad_n)
  let made = @extrude.extrude_region(
    plane,
    { outer: { segs, }, holes: [], },
    0.0,
    rise,
  ) catch {
    Invalid(why) | Failed(why) => raise Failed("a corner's mitre: \{why}")
  }
  made.brep
}

///|
/// The section carried by `carry`, slid by `by`: a prism.
fn section_prism(
  plane : @values.Plane,
  region : @values.Region2,
  carry : Carry,
  by : @values.Vec3,
) -> Solid raise LoftError {
  let (x, y) = (carry.vector(plane.x), carry.vector(plane.y))
  let size = x.len()
  if size > 1.0e-12 &&
    (y.len() - size).abs() <= 1.0e-12 * size &&
    by.cross(x.cross(y)).len() <= 1.0e-10 * by.len() * size * size {
    // square to it, with true cylinders for its round walls
    let plane : @values.Plane = {
      origin: carry.point(plane.origin),
      x: x.scale(1.0 / size),
      y: y.scale(1.0 / size),
    }
    let made = @extrude.extrude_region(
      plane,
      region_scaled(region, size),
      0.0,
      by.dot(plane.normal()),
    ) catch {
      Invalid(why) | Failed(why) => raise Failed("a corner's prism: \{why}")
    }
    return {
      brep: made.brep,
      origins: made.origins.map(o => {
        match o {
          StartCap => FaceOrigin::StartCap
          EndCap => EndCap
          Side(loop_~, segments~) => Side(loop_~, segments=[segments])
        }
      }),
    }
  }
  let start = carry.point(plane.origin)
  moved_along(plane, region, [Line(a=start, b=start + by)], from=carry)
}

///|
/// The region `k` times its size about its plane's origin.
fn region_scaled(region : @values.Region2, k : Double) -> @values.Region2 {
  if k == 1.0 {
    return region
  }
  let p = (v : @values.Vec2) => {
    let q : @values.Vec2 = { x: v.x * k, y: v.y * k, }
    q
  }
  let of = (l : @values.Loop2) => {
    let segs = l.segs.map(s => {
      match s {
        @values.Seg2::Line(a~, b~) => @values.Seg2::Line(a=p(a), b=p(b))
        Arc(center~, radius~, start~, sweep~) =>
          Arc(center=p(center), radius=radius * k, start~, sweep~)
        Cubic(p0~, p1~, p2~, p3~) =>
          Cubic(p0=p(p0), p1=p(p1), p2=p(p2), p3=p(p3))
        Conic(a~, apex~, b~, w~) => Conic(a=p(a), apex=p(apex), b=p(b), w~)
        Bezier(points) => Bezier(points.map(p))
      }
    })
    let out : @values.Loop2 = { segs, }
    out
  }
  { outer: of(region.outer), holes: region.holes.map(of), }
}

///|
/// After a corner, how far the section is turned about the path from where the direction's law
/// puts it: the turn the next run takes back (`direction_offset`).
fn SweepControl::turned_off(
  self : SweepControl,
  plane : @values.Plane,
  start : (@values.Vec3, @values.Vec3),
  here : (@values.Vec3, @values.Vec3),
  share : Double,
  from : Carry,
) -> Double raise LoftError {
  let law = {
    ..self,
    twist: self.twist * share,
    scale: 1.0 + (self.scale - 1.0) * share,
    rails: [],
  }
  let maps = law.stations([start.0, here.0], [start.1, here.1])
  let axis = here.1
  let flat = (v : @values.Vec3) => unit3(v - axis.scale(v.dot(axis)))
  guard flat(at(maps, 1).vector(plane.x)) is Some(want) &&
    flat(from.vector(plane.x)) is Some(have) else {
    raise Invalid("the profile lies along the sweep path at a corner")
  }
  @det.atan2(want.cross(have).dot(axis), want.dot(have))
}

///|
/// The rails cut at the path's corners, one set for each run: each must turn with the path
/// there, with a corner of its own in the mitre's plane (`run_rails`).
fn rails_of_runs(
  runs : Array[Array[@geom.PathSpan]],
  rails : Array[Array[@values.Vec3]],
  closing : Bool,
) -> Array[Array[Array[@values.Vec3]]] raise LoftError {
  if rails.is_empty() {
    return runs.map(_ => [])
  }
  if closing {
    raise Invalid(
      "guide rails can't follow a closed path with corners: a rail runs from the start to the end",
    )
  }
  let mut rest = rails
  let out : Array[Array[Array[@values.Vec3]]] = []
  for i in 1..<runs.length() {
    let refused = LoftError::Invalid(
      "at corner \{i} of the path the guide rails have to turn with it: each rail needs a corner of its own there, in the plane halving the path's corner and by the same turn",
    )
    let last = runs[i - 1][runs[i - 1].length() - 1]
    guard last.tangents() is Some((_, a)) &&
      runs[i][0].tangents() is Some((b, _)) &&
      unit3(a) is Some(a) &&
      unit3(b) is Some(b) else {
      raise refused
    }
    let m = mitre_of(last.end(), a, b)
    let here : Array[Array[@values.Vec3]] = []
    let tails : Array[Array[@values.Vec3]] = []
    for rail in rest {
      let mut size = 0.0
      for j in 1..<rail.length() {
        size = size + distance(rail[j - 1], rail[j])
      }
      let tol = fmax(fmax(size, 1.0e-9) * 1.0e-6, 1.0e-6)
      let mut corner : Int32? = None
      for j in 1..<(rail.length() - 1) {
        guard unit3(rail[j] - rail[j - 1]) is Some(d1) &&
          unit3(rail[j + 1] - rail[j]) is Some(d2) else {
          continue
        }
        if (rail[j] - m.at).dot(m.normal).abs() <= tol &&
          (@det.acos(clamp(d1.dot(d2), -1.0, 1.0)) - m.turn).abs() <= 1.0e-3 &&
          unit3(d1.cross(d2)) is Some(k) &&
          k.dot(m.axis) > 1.0 - 1.0e-6 {
          corner = Some(j)
          break
        }
      }
      guard corner is Some(j) else { raise refused }
      here.push(rail[0:j + 1].to_owned())
      tails.push(rail[j:].to_owned())
    }
    out.push(here)
    rest = tails
  }
  out.push(rest)
  out
}

///|
/// A run with what it is carried on by at its ends: in one piece where the sections meet edge
/// for edge and the corners are well `apart`, else to be joined one after the other.
fn cornered_run(
  body : Solid,
  leads : (Solid, @brep.Brep)?,
  tails : (Solid, @brep.Brep)?,
  apart : Bool,
) -> CorneredRun {
  let steps : Array[CornerStep] = []
  let parts : Array[Part] = []
  let cuts : Array[CornerStep] = []
  // the original knows a wall by a point half way along its run, so what lies past a corner is
  // no side of the profile's
  let add = (s : Solid) => {
    parts.push({
      brep: s.brep,
      origins: s.origins.map(o => {
        match o {
          Side(loop_~, ..) => Side(loop_~, segments=[])
          cap => cap
        }
      }),
    })
  }
  if leads is Some((solid, cut)) {
    add(solid)
    cuts.push(Cut(cut))
    steps.append([Join(solid), Cut(cut)])
  }
  parts.push({ brep: body.brep, origins: body.origins, })
  if tails is Some((solid, cut)) {
    add(solid)
    cuts.push(Cut(cut))
    steps.append([Join(solid), Cut(cut)])
  }
  if apart {
    let whole = Some(sewn(parts, false, parts.mapi((i, _) => i > 0))) catch {
      _ => None
    }
    if whole is Some(body) {
      return { body, steps: cuts, }
    }
  }
  { body, steps, }
}

///|
/// The profile swept along a path with corners as `control` says, a run at a time: the twist
/// and the scale run with the length along the whole path, and at each corner the two runs,
/// carried straight on, are cut to the plane that halves it. `None` for a path without corners
/// between its pieces, and for a profile kept as drawn, which `sweep_controlled` sweeps whole.
pub fn sweep_cornered(
  plane : @values.Plane,
  region : @values.Region2,
  path : Array[@geom.PathSpan],
  control : SweepControl,
) -> Array[CorneredRun]? raise LoftError {
  if control.orientation is Parallel ||
    path.is_empty() ||
    path.length() > 1000 ||
    (
      control.orientation is Perpendicular &&
      control.twist == 0.0 &&
      control.scale == 1.0 &&
      control.rails.is_empty()
    ) {
    return None
  }
  region_ok(region)
  control.check()
  let runs = smooth_runs(path)
  if runs.length() < 2 {
    return None
  }
  let ways = runs.map(run => {
    guard run[0].tangents() is Some((a, _)) &&
      run[run.length() - 1].tangents() is Some((_, b)) &&
      unit3(a) is Some(a) &&
      unit3(b) is Some(b) else {
      raise Invalid("a path segment has no direction")
    }
    (a, b)
  })
  let start = path[0].start()
  let end = path[path.length() - 1].end()
  let first = ways[0].0
  let last = ways[ways.length() - 1].1
  let lengths = runs.map(r => sum_of(r.map(s => s.length().unwrap_or(0.0))))
  let total = sum_of(lengths)
  if !(total > 1.0e-9 && total.is_finite()) {
    raise Invalid("the sweep path has no length")
  }
  let closed = distance(end, start) <= 1.0e-6
  if closed && control.scale != 1.0 {
    raise Invalid(
      "a sweep with an end scale can't go round a closed path: its last section would have to land on its first",
    )
  }
  guard unit3(plane.normal()) is Some(normal) else {
    raise Invalid("sweep frame")
  }
  if (start - plane.origin).dot(normal).abs() > fmax(total * 1.0e-9, 1.0e-9) {
    raise Unsupported("a profile away from the start of a path with corners")
  }
  if normal.dot(first).abs() < 1.0e-6 {
    raise Unsupported("a profile drawn along its path")
  }
  let turns_back = closed && last.dot(first) < @det.cos(1.0e-3)
  let rails = rails_of_runs(runs, control.rails, turns_back)
  let law = (u : Double) => 1.0 + (control.scale - 1.0) * u
  let mut from = Carry::still()
  let mut entry : Mitre? = if turns_back {
    Some(mitre_of(start, last, first))
  } else {
    None
  }
  let mut before = 0.0
  let out : Array[CorneredRun] = []
  for i, run in runs {
    let (u0, u1) = (before / total, (before + lengths[i]) / total)
    let (t0, t1) = ways[i]
    let (a0, b1) = (run[0].start(), run[run.length() - 1].end())
    let back = if control.orientation is Direction(_) && i > 0 {
      control.turned_off(plane, (start, first), (a0, t0), u0, from)
    } else {
      0.0
    }
    let own = {
      ..control,
      twist: control.twist * (u1 - u0) - back,
      scale: law(u1) / law(u0),
      rails: rails[i],
    }
    let (part, to) = own.carried(plane, region, run, from)
    // straight on past its corners, and what their mitres cut away
    let mut leads : (Solid, @brep.Brep)? = None
    let mut tails : (Solid, @brep.Brep)? = None
    let mut past = 0.0
    if entry is Some(m) {
      let reach = (p, d) => outline_reach(plane, region, from, p, d)
      let by = m.lead(reach, false)
      let moved = { ..from, t: from.t + t0.scale(-by), }
      leads = Some(
        (
          section_prism(plane, region, moved, t0.scale(by)),
          m.cutter(reach, -t0, -m.normal, by, run[0]),
        ),
      )
      past = past + by
    }
    let next = if i + 1 < runs.length() {
      Some(ways[i + 1].0)
    } else if turns_back {
      Some(first)
    } else {
      None
    }
    from = to
    entry = None
    if next is Some(t2) {
      let m = mitre_of(b1, t1, t2)
      let reach = (p, d) => outline_reach(plane, region, to, p, d)
      let by = m.lead(reach, true)
      tails = Some(
        (
          section_prism(plane, region, to, t1.scale(by)),
          m.cutter(reach, t1, m.normal, by, run[run.length() - 1]),
        ),
      )
      from = Carry::turn(m.at, m.axis, m.turn).after(to)
      entry = Some(m)
      past = past + by
    }
    out.push(
      cornered_run(
        { brep: part.brep, origins: part.origins, },
        leads,
        tails,
        lengths[i] > 4.0 * past,
      ),
    )
    before = before + lengths[i]
  }
  if closed {
    for l in [region.outer, ..region.holes] {
      ignore(closing_offset(plane, l.segs, from))
    }
  }
  Some(out)
}
