// Beads beside a round face: a ring round a bar, a tube or a pin standing square on a flat face, and
// a straight bead between a flat face and a cylinder lying along it. Ported from `ring_joint`,
// `lying_run` and `bar_ends` in `crates/feature-weld/src/weld_build.rs`.

///|
/// A joint that runs closed: a round part square on a flat face, met all the way round its foot.
priv struct Ring {
  /// The flat face's normal.
  up : Vec3
  /// Where the axis meets the flat face's plane.
  centre : Vec3
  radius : Double
  /// 1 round a bar's or a tube's outside, -1 on a hole's wall.
  out : Double
  /// Two directions in the flat face, square to each other.
  y : Vec3
  z : Vec3
}

///|
/// The flat face and the cylinder of a joint between two such: the point and face of either, and the
/// cylinder's axis and radius; whether the flat one is the first.
priv struct FlatRound {
  flat_at : Vec3
  flat : On
  round_at : Vec3
  round : On
  origin : Vec3
  axis : Vec3
  radius : Double
  flat_first : Bool
}

///|
fn flat_and_round(
  joint : Joint,
  parts : Array[Part],
) -> FlatRound? raise Refusal {
  guard on_both(joint.pair, parts) is Some((a, b)) else { return None }
  let (p, q) = joint.pair
  for turn in [((p, a), (q, b), true), ((q, b), (p, a), false)] {
    let ((flat_at, flat), (round_at, round), flat_first) = turn
    if parts[flat.part].flat(flat.face) &&
      parts[round.part].brep.faces[round.face].surface
      is Cylinder(frame~, radius~) {
      return Some({
        flat_at,
        flat,
        round_at,
        round,
        origin: frame.origin,
        axis: cross(frame.x_axis, frame.y_axis),
        radius,
        flat_first,
      })
    }
  }
  None
}

///|
fn ring_joint(joint : Joint, parts : Array[Part]) -> Ring? raise Refusal {
  guard flat_and_round(joint, parts) is Some(at) else { return None }
  let { flat, round, origin, axis, radius, .. } = at
  let up = flat.normal
  if dot(axis, up).abs() < 1.0 - 1.0e-6 || radius <= 1.0e-6 {
    return None
  }
  let centre = origin + axis.scale(dot(at.flat_at - origin, up) / dot(axis, up))
  let v = at.round_at - centre
  let out = if dot(round.normal, v - up.scale(dot(v, up))) >= 0.0 {
    1.0
  } else {
    -1.0
  }
  let y = match unit(cross(up, vec3(1.0, 0.0, 0.0))) {
    Some(y) => y
    None =>
      match unit(cross(up, vec3(0.0, 1.0, 0.0))) {
        Some(y) => y
        None => return None
      }
  }
  let ring : Ring = { up, centre, radius, out, y, z: cross(up, y), }
  // the wall is read a little up from its foot, where the face found is not the one it stands on
  for k in 0..<8 {
    let radial = ring.radial(k)
    let foot = centre + radial.scale(radius)
    if !parts[flat.part].touches(foot + radial.scale(out * 0.02)) ||
      !parts[round.part].touches(foot + up.scale(2.0 * TOUCH)) {
      return None
    }
  }
  Some(ring)
}

///|
/// The way out from the axis at the eighth `k` of a turn.
fn Ring::radial(self : Ring, k : Int32) -> Vec3 {
  let angle = 2.0 * PI * k.to_double() / 8.0
  self.y.scale(@det.cos(angle)) + self.z.scale(@det.sin(angle))
}

///|
/// The bead round a ring; `None` where a leg doesn't lie on its part all the way round.
fn ring_bead(
  joint : Joint,
  ring : Ring,
  parts : Array[Part],
  size : Size,
  face : Face,
  run_out : Double?,
) -> Part? raise Refusal {
  guard flat_and_round(joint, parts) is Some(at) else { return None }
  let (on_flat, on_round) = match size {
    Legs(a, b) => if at.flat_first { (a, b) } else { (b, a) }
    Throat(a) => {
      let leg = (a + face.dip()) * SQRT_2
      (leg, leg)
    }
  }
  let run = run_out.unwrap_or(0.0)
  // on a hole's wall the bead stays off the axis
  if ring.out < 0.0 && on_flat + face.rise() + run >= ring.radius {
    return None
  }
  for k in 0..<8 {
    let radial = ring.radial(k)
    let foot = ring.centre + radial.scale(ring.radius)
    if !parts[at.flat.part].touches(
        foot + radial.scale(ring.out * (on_flat + run) * 0.98),
      ) ||
      !parts[at.round.part].touches(
        foot + ring.up.scale((on_round + run) * 0.98),
      ) {
      return None
    }
  }
  // the section: x up the axis from the face, y away from the wall
  let toes : (Vec2, Vec2) = (
    { x: 0.0, y: ring.out * on_flat, },
    { x: on_round, y: 0.0, },
  )
  guard straight_section(toes, face, run_out) is Some(region) else {
    return None
  }
  let bead = ring.turned(region)
  // its face within straight lines
  let (a, b) = toes
  let a = a.scale(1.0 + run / len2(a))
  let b = b.scale(1.0 + run / len2(b))
  let corners : Array[Vec2] = [{ x: 0.0, y: 0.0, }, a]
  if face is Convex(h) {
    let chord = b - a
    let up : Vec2 = { x: chord.y, y: -chord.x, }
    let h = if dot2(up, a) >= 0.0 { h } else { -h }
    let up = up.scale(h / len2(up))
    corners.append([a + up, b + up])
  }
  corners.push(b)
  if ring.out > 0.0 {
    corners.rev_in_place()
  }
  bead.held_in = Some(ring.turned(polygon(corners)))
  Some(bead)
}

///|
/// A section turned round the axis: x up from the face, y away from the wall.
fn Ring::turned(self : Ring, region : Region2) -> Part raise Refusal {
  let out : Vec2 = { x: 0.0, y: self.radius, }
  let moved : Region2 = {
    outer: { segs: region.outer.segs.map(s => shifted(s, out)), },
    holes: [],
  }
  let frame : Plane = { origin: self.centre, x: self.up, y: self.y, }
  Part::new(
    "",
    made(() => {
      @primitives.revolve_region(
        frame,
        moved,
        { x: 0.0, y: 0.0, },
        { x: 1.0, y: 0.0, },
        2.0 * PI,
      ).brep
    }),
  )
}

///|
fn shifted(seg : Seg2, by : Vec2) -> Seg2 {
  match seg {
    Line(a~, b~) => Line(a=a + by, b=b + by)
    Arc(center~, radius~, start~, sweep~) =>
      Arc(center=center + by, radius~, start~, sweep~)
    other => other
  }
}

///|
/// A bead between a flat face and a cylinder along it before it is made: its section (x across the
/// face, y off it, the origin under the axis) and where it runs along the axis.
priv struct Lying {
  frame : Plane
  region : Region2
  from : Double
  to : Double
  /// Where the leg on the flat face ends, across from the axis.
  toe : Double
  flat_part : Int32
}

///|
/// How far in from an end a bead is tried where a face is cut back under its legs, how closely its
/// end is found, and how far a bar and the face it only touches are apart where the bead starts.
let pull_in : ReadOnlyArray[Double] = [0.05, 0.25, 0.5, 1.0, 2.0, 4.0, 8.0]

///|
const END_FIT = 0.01

///|
const ROOT_GAP = 0.02

///|
fn lying_run(
  joint : Joint,
  parts : Array[Part],
  size : Size,
  face : Face,
  run_out : Double?,
) -> Lying? raise Refusal {
  guard flat_and_round(joint, parts) is Some(at) else { return None }
  let n = at.flat.normal
  if dot(at.axis, n).abs() >= 1.0e-6 {
    return None
  }
  guard unit(at.axis - n.scale(dot(at.axis, n))) is Some(along) else {
    return None
  }
  let across = cross(n, along)
  let height = dot(at.origin - at.flat_at, n)
  let origin = at.origin - n.scale(height)
  if at.radius <= 1.0e-6 || height.abs() > at.radius + TOUCH {
    return None
  }
  let v = at.round_at - at.origin
  let out = if dot(at.round.normal, v - along.scale(dot(v, along))) >= 0.0 {
    1.0
  } else {
    -1.0
  }
  let side_of = (p : Vec3) => dot(p - origin, across)
  let sign = (x : Double) => if x < 0.0 { -1.0 } else { 1.0 }
  let (by_flat, by_round) = (side_of(at.flat_at), side_of(at.round_at))
  let picked = if by_flat.abs() > 1.0e-6 {
    sign(by_flat)
  } else {
    sign(by_round)
  }
  let bar : Bar = { at, along, across, origin, height, out, }
  match bar.run(picked, parts, size, face, run_out) {
    Some(run) => Some(run)
    None =>
      if by_round.abs() > 1.0e-6 && sign(by_round) != picked {
        bar.run(-picked, parts, size, face, run_out)
      } else {
        None
      }
  }
}

///|
/// A cylinder along a flat face, `height` its axis above it.
priv struct Bar {
  at : FlatRound
  along : Vec3
  across : Vec3
  origin : Vec3
  height : Double
  out : Double
}

///|
/// The bead on one side of the axis.
fn Bar::run(
  self : Bar,
  side : Double,
  parts : Array[Part],
  size : Size,
  face : Face,
  run_out : Double?,
) -> Lying? raise Refusal {
  let { at, along, across, origin, height, out, } = self
  let radius = at.radius
  let n = at.flat.normal
  let half_width = (radius * radius - height * height).max(0.0).sqrt()
  let root_x = side * half_width
  let root_angle = @det.atan2(-height, root_x)
  let half = ((1.0 + out * height / radius) / 2.0).max(0.0).sqrt()
  // a bar that only touches the face meets it at no angle: its legs are read from the corner under
  // its widest point
  let touching = out * height / radius > 0.95
  let gauge = touching && out > 0.0
  let (on_flat, on_round) = match size {
    Legs(a, b) => if at.flat_first { (a, b) } else { (b, a) }
    Throat(a) => {
      if !gauge && half < 1.0e-6 {
        return None
      }
      let leg = if gauge {
        (a + face.dip()) * SQRT_2
      } else {
        (a + face.dip()) / half
      }
      (leg, leg)
    }
  }
  let on_circle = (angle : Double) => {
    let p : Vec2 = {
      x: radius * @det.cos(angle),
      y: height + radius * @det.sin(angle),
    }
    p
  }
  let (toe_flat, toe_angle) = if gauge {
    let up = on_round - height
    if up >= radius {
      return None
    }
    let toe : Vec2 = { x: side * (radius + on_flat), y: 0.0, }
    (toe, @det.atan2(up, side * (radius * radius - up * up).sqrt()))
  } else {
    let turn = on_round / radius
    if turn >= PI / 2.0 || (out < 0.0 && on_flat >= 2.0 * half_width) {
      return None
    }
    let toe : Vec2 = { x: root_x + out * side * on_flat, y: 0.0, }
    (toe, root_angle + side * turn)
  }
  let toe_round = on_circle(toe_angle)
  // round a bar the face clears the bar
  if out > 0.0 &&
    (toe_flat.x - toe_round.x) * toe_round.x +
    (toe_flat.y - toe_round.y) * (toe_round.y - height) <
    0.0 {
    return None
  }
  let (start_flat, start_angle) : (Vec2, Double) = if touching {
    if out < 0.0 {
      return None
    }
    let low = ROOT_GAP - height
    let gap = (radius * radius - low * low).max(0.0).sqrt()
    ({ x: side * gap, y: 0.0, }, @det.atan2(low, side * gap))
  } else {
    ({ x: root_x, y: 0.0, }, root_angle)
  }
  let mut sweep = start_angle - toe_angle
  if sweep > PI {
    sweep -= 2.0 * PI
  } else if sweep <= -PI {
    sweep += 2.0 * PI
  }
  if (toe_flat.x - start_flat.x) * out * side <= 0.05 ||
    -sweep * side * radius <= 0.05 {
    return None
  }
  let (flat_part, round_part) = (parts[at.flat.part], parts[at.round.part])
  let a = reach_along(flat_part, at.flat.face, origin, along)
  let b = reach_along(round_part, at.round.face, origin, along)
  if a.1 <= a.0 || b.1 <= b.0 {
    return None
  }
  let (from, to) = (a.0.max(b.0), a.1.min(b.1))
  if to - from <= 0.1 {
    return None
  }
  let place = (p : Vec2, t : Double) => {
    origin + along.scale(t) + across.scale(p.x) + n.scale(p.y)
  }
  let on_face = (x : Double) => {
    let p : Vec2 = { x, y: 0.0, }
    p
  }
  let holds = (t : Double) => {
    flat_part.touches(place(on_face(root_x + out * side * 0.02), t)) &&
    round_part.touches(place(on_circle(root_angle + side * 0.02 / radius), t)) &&
    flat_part.touches(
      place(on_face(toe_flat.x - out * side * on_flat * 0.02), t),
    ) &&
    round_part.touches(place(on_circle(toe_angle + 0.02 * sweep), t)) &&
    (match run_out {
      None => true
      Some(run) =>
        flat_part.touches(
          place(on_face(toe_flat.x + out * side * run * 0.98), t),
        ) &&
        round_part.touches(
          place(
            on_circle(
              toe_angle -
              (if sweep < 0.0 { -1.0 } else { 1.0 }) * run * 0.98 / radius,
            ),
            t,
          ),
        )
    })
  }
  let middle = (from + to) / 2.0
  if !holds(middle) {
    return None
  }
  let end = (at : Double, way : Double) => {
    let mut found = None
    for i, d in pull_in {
      if (at + way * d - middle) * way >= 0.0 {
        break
      }
      if holds(at + way * d) {
        found = Some(i)
        break
      }
    }
    match found {
      None => None
      Some(i) => {
        let mut good = pull_in[i]
        let mut bad = if i == 0 { good } else { pull_in[i - 1] }
        while good - bad > END_FIT {
          let mid = (bad + good) / 2.0
          if holds(at + way * mid) {
            good = mid
          } else {
            bad = mid
          }
        }
        Some(at + way * (good - pull_in[0]))
      }
    }
  }
  guard end(from, 1.0) is Some(from) && end(to, -1.0) is Some(to) else {
    return None
  }
  let wall : Seg2 = Arc(
    center={ x: 0.0, y: height, },
    radius~,
    start=toe_angle,
    sweep~,
  )
  guard between_walls(
      start_flat,
      (toe_flat, toe_round),
      ([line(toe_flat, start_flat)], [wall]),
      face,
      run_out,
    )
    is Some(region) else {
    return None
  }
  Some({
    frame: { origin, x: across, y: n, },
    region,
    from,
    to,
    toe: toe_flat.x,
    flat_part: at.flat.part,
  })
}

///|
/// A section between two walls, each from its toe down to the root; `None` where the face can't be
/// made.
fn between_walls(
  root : Vec2,
  toes : (Vec2, Vec2),
  walls : (Array[Seg2], Array[Seg2]),
  face : Face,
  run_out : Double?,
) -> Region2? {
  let (a, b) = toes
  let turn = (b.x - a.x) * (root.y - a.y) - (b.y - a.y) * (root.x - a.x)
  let (left, right) = if turn < 0.0 { walls } else { (walls.1, walls.0) }
  let channel : @channel.Channel = { left, right, depth_normal: None, }
  Some(
    channel.fill({
      face: face.contour(),
      second_face: None,
      depth: None,
      run_out,
    }).region,
  ) catch {
    _ => None
  }
}

///|
/// The least turn between two runs that are carried on to a corner, and how many of the bead's widths
/// an end may lie from it.
const RUNS_TURN_LEAST = 10.0

///|
const CORNER_REACH = 4.0

///|
/// Whether an end of one run, carried on, meets an end of another on the same flat face.
fn Lying::meets(self : Lying, other : Lying) -> Bool {
  let n = self.frame.y
  if self.flat_part != other.flat_part || dot(n, other.frame.y) < 1.0 - 1.0e-9 {
    return false
  }
  let ends = (run : Lying) => {
    let along = cross(run.frame.x, run.frame.y)
    [
      (run.frame.origin + along.scale(run.from), -along),
      (run.frame.origin + along.scale(run.to), along),
    ]
  }
  let wide = self.toe.abs().max(other.toe.abs())
  let near = (s : Double) => s >= -wide && s <= CORNER_REACH * wide
  for one in ends(self) {
    let (p, d) = one
    for two in ends(other) {
      let (q, g) = two
      let det = dot(cross(d, g), n)
      let w = q - p
      if dot(w, n).abs() <= TOUCH &&
        det.abs() >= @det.sin(RUNS_TURN_LEAST * PI / 180.0) &&
        near(dot(cross(w, g), n) / det) &&
        near(dot(cross(w, d), n) / det) {
        return true
      }
    }
  }
  false
}

///|
/// The joint on the other side of a round bar that lies touching a flat face.
fn bar_other_side(joint : Joint, parts : Array[Part]) -> Joint? raise Refusal {
  guard flat_and_round(joint, parts) is Some(at) else { return None }
  let n = at.flat.normal
  if dot(at.axis, n).abs() >= 1.0e-6 ||
    (dot(at.origin - at.flat_at, n) - at.radius).abs() > TOUCH {
    return None
  }
  guard unit(cross(n, at.axis)) is Some(across) &&
    on_both(joint.pair, parts) is Some((a, b)) else {
    return None
  }
  let mirrored = (p : Vec3, on : On) => {
    let q = p - across.scale(2.0 * dot(p - at.origin, across))
    let part = parts[on.part]
    part.on(part.face_within(q, 0.05).unwrap_or(on.face), q, 0.05).map(x => x.0)
  }
  guard mirrored(joint.pair.0, a) is Some(p) &&
    mirrored(joint.pair.1, b) is Some(q) else {
    return None
  }
  Some({ pair: (p, q), named: Faces, })
}

///|
/// A bead across each flat end of a round bar lying on a flat face, as wide as the beads along its
/// sides reach.
fn bar_ends(
  joint : Joint,
  parts : Array[Part],
  size : Size,
  face : Face,
) -> Array[Part] raise Refusal {
  guard flat_and_round(joint, parts) is Some(at) else { return [] }
  let (bar, plate) = (parts[at.round.part], parts[at.flat.part])
  let n = at.flat.normal
  let radius = at.radius
  let height = dot(at.origin - at.flat_at, n)
  if dot(at.axis, n).abs() >= 1.0e-6 ||
    radius <= 1.0e-6 ||
    (height - radius).abs() > TOUCH {
    return []
  }
  let foot = at.origin - n.scale(height)
  let (on_flat, on_end) = match size {
    Legs(a, b) => if at.flat_first { (a, b) } else { (b, a) }
    Throat(t) => {
      let leg = (t + face.dip()) * SQRT_2
      (leg, leg)
    }
  }
  let (lo, hi) = reach_along(bar, at.round.face, foot, at.axis)
  let beads = []
  for one in [(lo, -1.0), (hi, 1.0)] {
    let (t, way) = one
    if t.is_inf() {
      continue
    }
    let root = foot + at.axis.scale(t)
    let x = at.axis.scale(way)
    let up = root + n.scale(on_end.min(radius))
    let square = bar.face_within(up, TOUCH) is Some(f) &&
      bar.flat(f) &&
      dot(bar.normal(f, up), x) > 1.0 - 1.0e-6
    let wide = radius + on_flat
    let out = x.scale(on_flat * 0.98)
    if !square ||
      !plate.touches(root + out) ||
      !plate.touches(root + out + cross(n, at.axis).scale(wide)) {
      continue
    }
    let toes : (Vec2, Vec2) = ({ x: on_flat, y: 0.0, }, { x: 0.0, y: on_end, })
    guard straight_section(toes, face, None) is Some(region) else { continue }
    let top = on_end.min(2.0 * radius)
    if top <= 1.0e-6 {
      continue
    }
    let bead = extruded(
      { origin: root, x, y: n, },
      region,
      -wide - on_flat,
      wide + on_flat,
    )
    // kept inside the side beads' outline seen along the axis
    let half = (radius * radius - (top - radius) * (top - radius))
      .max(0.0)
      .sqrt()
    let side_at = (v : Double) => (wide - (wide - half) * v / top).max(1.0e-3)
    let (low, high) = (-0.1 * top, 1.1 * top)
    let outline : Array[Vec2] = [
      { x: -side_at(low), y: low, },
      { x: side_at(low), y: low, },
      { x: side_at(high), y: high, },
      { x: -side_at(high), y: high, },
    ]
    let clip = extruded(
      { origin: root, x: cross(n, at.axis), y: n, },
      polygon(outline),
      -2.0 * on_flat,
      2.0 * on_flat,
    )
    if combined(bead, clip, Intersection) is Some(kept) {
      beads.push(kept)
    }
  }
  beads
}

///|
/// A bead made at once: straight between two flat faces, round a ring, or along a bar, how it runs then.
priv struct Quick {
  bead : Part
  lying : Lying?
}

///|
fn quick_bead(
  joint : Joint,
  parts : Array[Part],
  size : Size,
  face : Face,
  run_out : Double?,
) -> Quick? raise Refusal {
  if flat_and_round(joint, parts) is None {
    guard straight_corner(joint, parts, size, face, run_out) is Some(c) else {
      return None
    }
    let bead = extruded(c.frame, c.region, c.from, c.to)
    return Some({ bead, lying: None, })
  }
  if lying_run(joint, parts, size, face, run_out) is Some(run) {
    let bead = extruded(run.frame, run.region, run.from, run.to)
    return Some({ bead, lying: Some(run), })
  }
  guard ring_joint(joint, parts) is Some(ring) &&
    ring_bead(joint, ring, parts, size, face, run_out) is Some(bead) else {
    return None
  }
  Some({ bead, lying: None, })
}

///|
/// Whether every joint runs closed round a bar, a tube or a pin.
fn runs_closed(
  joints : Array[Joint],
  parts : Array[Part],
) -> Bool raise Refusal {
  for joint in joints {
    if ring_joint(joint, parts) is None {
      return false
    }
  }
  !joints.is_empty()
}

///|
/// A fillet round closed joints: the outside, the inside, or both.
fn closed_run(
  s : @weld.Settings,
  line : Array[Picked],
  joints : Array[Joint],
  parts : Array[Part],
) -> Making raise Refusal {
  let inside = () => {
    if !has_inside(joints, parts) {
      picks_refused(NO_INSIDE)
    }
    one_side(s, line, parts, true)
  }
  if s.both_sides {
    let made = one_side(s, line, parts, false)
    add_other_side(made, inside, false)
    made
  } else if s.side == "other" {
    inside()
  } else {
    one_side(s, line, parts, false)
  }
}

///|
/// The part whose flat face has an opening under the leg of a bead beside a round one.
fn holes_beside(
  joint : Joint,
  at : FlatRound,
  parts : Array[Part],
  size : Size,
  face : Face,
) -> Int32? raise Refusal {
  let part = parts[at.flat.part]
  if at.flat.part == at.round.part {
    return None
  }
  let leg = match size {
    Legs(a, b) => if at.flat_first { a } else { b }
    Throat(a) => (a + face.dip()) * SQRT_2
  }
  guard ring_joint(joint, parts) is Some(ring) else { return None }
  // the original tells of no hole where one lies at a tenth of the joint
  let round = parts[at.round.part]
  for edge in round.brep.edges {
    guard edge.curve is Circle(frame~, radius~) &&
      (radius - ring.radius).abs() <= ON_FACE &&
      length(frame.origin - ring.centre) <= TOUCH else {
      continue
    }
    let (from, to) = edge.interval
    for i in 0..<10 {
      let angle = (from + (to - from) * i.to_double() / 10.0) / radius
      let (s, c) = @det.sin_cos(angle)
      let p = frame.origin +
        frame.x_axis.scale(radius * c) +
        frame.y_axis.scale(radius * s)
      if part.distances(p)[at.flat.face] > FACE_STEP {
        return None
      }
    }
    break
  }
  let margin = (0.125 * leg).min(FACE_STEP)
  for loop_ in part.brep.faces[at.flat.face].loops {
    guard loop_ is Edges(edges~) else { continue }
    for e in edges {
      for p in part.rim(e.edge) {
        let v = p - ring.centre
        let off = length(v - ring.up.scale(dot(v, ring.up))) - ring.radius
        if ring.out * off > margin && ring.out * off < leg - margin {
          return Some(at.flat.part)
        }
      }
    }
  }
  None
}
