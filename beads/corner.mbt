// The bead in a straight corner of two flat faces.

///|
/// A bead before it is made: its section and how far it runs along the corner from its root.
priv struct Straight {
  frame : Plane
  region : Region2
  along : Vec3
  from : Double
  to : Double
}

///|
/// How far along `along` from `root` the points of a face's edges reach.
fn reach_along(
  part : Part,
  face : Int32,
  root : Vec3,
  along : Vec3,
) -> (Double, Double) raise Refusal {
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for e in part.edges() {
    if e.0.contains(face) {
      for p in e.1 {
        let t = dot(p - root, along)
        lo = lo.min(t)
        hi = hi.max(t)
      }
    }
  }
  (lo, hi)
}

///|
/// How far along the corner a face has edges lying in it.
fn span_in_corner(
  part : Part,
  face : Int32,
  root : Vec3,
  along : Vec3,
) -> (Double, Double)? raise Refusal {
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for e in part.edges() {
    if !e.0.contains(face) || e.1.length() < 2 {
      continue
    }
    let places = e.1.map(p => {
      let v = p - root
      let t = dot(v, along)
      (t, length(v - along.scale(t)))
    })
    if places.all(p => p.1 <= TOUCH) {
      for p in places {
        lo = lo.min(p.0)
        hi = hi.max(p.0)
      }
    }
  }
  if hi - lo > 0.1 {
    Some((lo, hi))
  } else {
    None
  }
}

///|
/// The bead along a joint of two flat faces, where each leg lies on its part all along; `None`
/// where one runs off, or the faces don't meet. With `holes`, a leg may lie over a hole of its
/// face, too.
fn straight_corner(
  joint : Joint,
  parts : Array[Part],
  size : Size,
  face : Face,
  run_out : Double?,
  holes~ : Bool = false,
) -> Straight? raise Refusal {
  guard on_both(joint.pair, parts) is Some((a, b)) else { return None }
  let (pa, pb) = (parts[a.part], parts[b.part])
  if !pa.flat(a.face) || !pb.flat(b.face) {
    uncovered("a weld on a curved face")
  }
  let (na, nb) = (a.normal, b.normal)
  guard unit(cross(na, nb)) is Some(along) &&
    across(nb, na) is Some(ta) &&
    across(na, nb) is Some(tb) else {
    return None
  }
  let slope = dot(ta, nb)
  if slope < 1.0e-6 {
    return None
  }
  let root = joint.pair.0 +
    ta.scale(dot(joint.pair.1 - joint.pair.0, nb) / slope)
  let half = ((1.0 + dot(ta, tb)) / 2.0).max(0.0).sqrt()
  let (z1, z2) = match size {
    Legs(z1, z2) => (z1, z2)
    Throat(_) if half < 1.0e-6 => return None
    Throat(t) => ((t + face.dip()) / half, (t + face.dip()) / half)
  }
  let (from, to) = match
    (
      span_in_corner(pa, a.face, root, along),
      span_in_corner(pb, b.face, root, along),
    ) {
    (Some(x), Some(y)) => (x.0.max(y.0), x.1.min(y.1))
    (Some(x), None) => {
      let y = reach_along(pb, b.face, root, along)
      (x.0.max(y.0), x.1.min(y.1))
    }
    (None, Some(y)) => {
      let x = reach_along(pa, a.face, root, along)
      (y.0.max(x.0), y.1.min(x.1))
    }
    (None, None) => return None
  }
  if to - from <= 0.1 {
    return None
  }
  let held = (part : Part, face : Int32, p : Vec3) => {
    part.touches(p) || part.inside(p) || (holes && part.over_hole(face, p))
  }
  let run = run_out.unwrap_or(0.0)
  for t in [from + 0.05, (from + to) / 2.0, to - 0.05] {
    let at = root + along.scale(t)
    if !pa.touches(at + ta.scale(0.02)) ||
      !pb.touches(at + tb.scale(0.02)) ||
      !held(pa, a.face, at + ta.scale((z1 + run) * 0.98)) ||
      !held(pb, b.face, at + tb.scale((z2 + run) * 0.98)) {
      return None
    }
  }
  let y = cross(along, ta)
  let toes : (Vec2, Vec2) = (
    { x: z1, y: 0.0, },
    { x: z2 * dot(tb, ta), y: z2 * dot(tb, y), },
  )
  match straight_section(toes, face, run_out) {
    Some(region) =>
      Some({ frame: { origin: root, x: ta, y, }, region, along, from, to, })
    None => None
  }
}

///|
fn extruded(
  frame : Plane,
  region : Region2,
  from : Double,
  to : Double,
) -> Part raise Refusal {
  Part::new(
    "",
    made(() => @extrude.extrude_region(frame, region, from, to).brep),
  )
}

///|
/// The fillet in the corner of two flat faces' planes, over what lies between: a notch where two
/// walls of one part stop short of each other, or a groove between two parts that touch. How long
/// it is, too. `None` where the faces make no such corner.
fn fillet_in_planes(
  parts : Array[Part],
  a : Picked,
  b : Picked,
  size : Size?,
  face : Face,
) -> (Part, Double)? raise Refusal {
  guard a.at is Some(pa) && b.at is Some(pb) else { return None }
  let (ia, ib) = (parts[a.part], parts[b.part])
  if !ia.flat(a.index) || !ib.flat(b.index) {
    return None
  }
  let (n1, n2) = (ia.normal(a.index, pa), ib.normal(b.index, pb))
  guard unit(cross(n1, n2)) is Some(d) else { return None }
  let den = dot(n1, cross(n2, d))
  if den.abs() < 1.0e-9 {
    return None
  }
  let p0 = (cross(n2, d).scale(dot(n1, pa)) + cross(d, n1).scale(dot(n2, pb))).scale(
    1.0 / den,
  )
  let m = (pa + pb).scale(0.5)
  let r = p0 + d.scale(dot(m - p0, d))
  let apart = a.part != b.part
  if apart {
    // over a groove: the corner off one part, the two touching
    if ia.distance(r, 1.0e9).max(ib.distance(r, 1.0e9)) <= TOUCH ||
      !touch(ia, ib) {
      return None
    }
  }
  let (u1, u2) = if !apart {
    let off = (p : Vec3) => across(p - r, d)
    guard off(pa) is Some(u1) && off(pb) is Some(u2) else { return None }
    if dot(u1, n2) <= 1.0e-6 || dot(u2, n1) <= 1.0e-6 {
      return None
    }
    (u1, u2)
  } else {
    guard across(n2, n1) is Some(u1) && across(n1, n2) is Some(u2) else {
      return None
    }
    if reach_along(ia, a.index, r, u1).1 <= TOUCH ||
      reach_along(ib, b.index, r, u2).1 <= TOUCH {
      return None
    }
    (u1, u2)
  }
  let (lo1, hi1) = reach_along(ia, a.index, r, d)
  let (lo2, hi2) = reach_along(ib, b.index, r, d)
  let (t0, t1) = (lo1.max(lo2), hi1.min(hi2))
  if t1 - t0 < 1.0e-6 {
    return None
  }
  let half = ((1.0 - dot(n1, n2)) / 2.0).max(0.0).sqrt()
  let (z1, z2) = match size {
    None => return None
    Some(Legs(z1, z2)) => (z1, z2)
    Some(Throat(t)) if half > 1.0e-6 => (t / half, t / half)
    Some(Throat(_)) => return None
  }
  // each leg lies on its face, or over the part's own bevel
  let at = (t : Double) => r + d.scale(t0 + (t1 - t0) * t)
  let leg_on = (part : Part, index : Int32, n : Vec3, u : Vec3, z : Double) => {
    for k in 1..<=8 {
      let p = at(0.5) + u.scale(z * k.to_double() / 8.0)
      if part.nearest(index, p, 1.0e-3) is Some(_) {
        return true
      }
    }
    if !apart {
      return false
    }
    for t in [0.25, 0.5, 0.75] {
      match part.hits(at(t) + u.scale(z / 2.0), -n) {
        [first, ..] if first.distance <= 2.0 * z => ()
        _ => return false
      }
    }
    true
  }
  if !leg_on(ia, a.index, n1, u1, z1) || !leg_on(ib, b.index, n2, u2, z2) {
    return None
  }
  guard across(u2, u1) is Some(y) else { return None }
  let toe = u2.scale(z2)
  let toes : (Vec2, Vec2) = (
    { x: z1, y: 0.0, },
    { x: dot(toe, u1), y: dot(toe, y), },
  )
  guard straight_section(toes, face, None) is Some(region) else { return None }
  let length = t1 - t0
  let (start, end) = if dot(cross(u1, y), d) > 0.0 {
    (0.0, length)
  } else {
    (-length, 0.0)
  }
  let frame : Plane = { origin: r + d.scale(t0), x: u1, y, }
  Some((extruded(frame, region, start, end), length))
}

///|
/// Whether two parts touch: a corner of one on the other, or the other way round.
fn touch(a : Part, b : Part) -> Bool raise Refusal {
  for turn in [(a, b), (b, a)] {
    for v in turn.0.brep.vertices {
      if turn.1.distance(v.point, TOUCH) <= TOUCH {
        return true
      }
    }
  }
  // edges that cross with no corner on the other part
  uncovered("a fillet over parts whose corners lie apart")
}

///|
/// How thick the thinner of a joint's two parts is there, to 0.01.
fn thinner_sheet(joint : Joint, parts : Array[Part]) -> Double? raise Refusal {
  let off = 0.05
  guard on_both(joint.pair, parts) is Some((a, b)) else { return None }
  let first = (part : Part, from : Vec3, way : Vec3) => {
    part
    .hits(from, way)
    .iter()
    .find_first(h => h.distance > 1.0e-6)
    .map(h => h.distance)
  }
  let mut thinnest : Double? = None
  let take = (t : Double) => {
    thinnest = Some(
      match thinnest {
        Some(least) => least.min(t)
        None => t
      },
    )
  }
  for one in [(joint.pair.0, a, b), (joint.pair.1, b, a)] {
    let (at, on, other) = one
    let part = parts[on.part]
    let n = on.normal
    let way = across(other.normal, n).unwrap_or(other.normal)
    let inside = at - n.scale(off)
    if first(part, inside, -n) is Some(d) {
      take(d + off)
    }
    if part.flat(on.face) &&
      first(part, inside, way) is Some(up) &&
      first(part, inside, -way) is Some(down) {
      take(up + down)
    }
  }
  match thinnest {
    Some(t) => {
      let t = (t * 100.0).round() / 100.0
      if t > 0.0 {
        Some(t)
      } else {
        None
      }
    }
    None => None
  }
}

///|
/// How far a flat face runs on from a corner's root along `way`, the least over the stretch from
/// `from` to `to`; `None` where it doesn't run that way.
fn width_beside(
  part : Part,
  face : Int32,
  root : Vec3,
  along : Vec3,
  way : Vec3,
  from : Double,
  to : Double,
) -> Double? raise Refusal {
  // it ends there only where it does all along
  let mut runs = false
  for k in 1..<16 {
    let at = from + (to - from) * k.to_double() / 16.0
    if part.nearest(face, root + along.scale(at) + way.scale(0.02), ZONE)
      is Some(_) {
      runs = true
      break
    }
  }
  if !runs {
    return None
  }
  let mut least = @double.infinity
  for e in part.edges() {
    if !e.0.contains(face) {
      continue
    }
    for i in 0..<(e.1.length() - 1) {
      let place = (p : Vec3) => (dot(p - root, along), dot(p - root, way))
      let (p, q) = (place(e.1[i]), place(e.1[i + 1]))
      // the piece as far as it lies in the stretch
      let (p, q) = if p.0 <= q.0 { (p, q) } else { (q, p) }
      if q.0 <= from + TOUCH || p.0 >= to - TOUCH || q.0 - p.0 < 1.0e-12 {
        continue
      }
      for t in [p.0.max(from), q.0.min(to)] {
        let d = p.1 + (q.1 - p.1) * (t - p.0) / (q.0 - p.0)
        if d > ZONE {
          least = least.min(d)
        }
      }
    }
  }
  if least < 1.0e9 {
    Some(least)
  } else {
    None
  }
}

///|
/// Whether one of a joint's faces ends at the corner, all along it: a wall flush with the end of
/// the plate it stands on.
fn no_corner(joint : Joint, parts : Array[Part]) -> Bool raise Refusal {
  guard corner_widths(joint, parts) is Some((a, b)) else { return false }
  a is None || b is None
}

///|
/// How wide each of a joint's faces is beside the corner; `None` in place of one that ends there.
fn corner_widths(
  joint : Joint,
  parts : Array[Part],
) -> (Double?, Double?)? raise Refusal {
  guard on_both(joint.pair, parts) is Some((a, b)) else { return None }
  let (pa, pb) = (parts[a.part], parts[b.part])
  guard pa.flat(a.face) &&
    pb.flat(b.face) &&
    unit(cross(a.normal, b.normal)) is Some(along) &&
    across(b.normal, a.normal) is Some(ta) &&
    across(a.normal, b.normal) is Some(tb) else {
    return None
  }
  let slope = dot(ta, b.normal)
  if slope <= 1.0e-6 {
    return None
  }
  let root = joint.pair.0 +
    ta.scale(dot(joint.pair.1 - joint.pair.0, b.normal) / slope)
  let (x, y) = match
    (
      span_in_corner(pa, a.face, root, along),
      span_in_corner(pb, b.face, root, along),
    ) {
    (None, None) => return None
    (x, y) =>
      (
        x.unwrap_or(reach_along(pa, a.face, root, along)),
        y.unwrap_or(reach_along(pb, b.face, root, along)),
      )
  }
  let (from, to) = (x.0.max(y.0), x.1.min(y.1))
  if to - from <= 0.1 {
    return None
  }
  Some(
    (
      width_beside(pa, a.face, root, along, ta, from, to),
      width_beside(pb, b.face, root, along, tb, from, to),
    ),
  )
}

///|
/// Whether the edge a joint runs along goes on past the end of the other part.
fn overruns(
  joint : Joint,
  c : Straight,
  parts : Array[Part],
) -> Bool raise Refusal {
  guard on_both(joint.pair, parts) is Some((a, b)) else { return false }
  if a.part == b.part {
    return false
  }
  let root = c.frame.origin
  let own = [
    span_in_corner(parts[a.part], a.face, root, c.along),
    span_in_corner(parts[b.part], b.face, root, c.along),
  ].filter_map(x => x)
  // the shorter of two edges that lie along each other is the one it runs along
  own.all(x => x.0 < c.from - TOUCH || x.1 > c.to + TOUCH)
}

///|
/// Refuses a joint that is no inside corner, or too narrow for the size asked, as the original
/// does; nothing where it can't be told.
fn too_large(
  joint : Joint,
  number : Int32,
  parts : Array[Part],
  size : Size,
) -> Unit raise Refusal {
  guard corner_widths(joint, parts) is Some((wa, wb)) else { return }
  guard wa is Some(wa) && wb is Some(wb) else {
    refuse(
      "joint \{number} has no inside corner: a fillet weld lies in the corner between two faces",
    )
  }
  let leg = wa.min(wb)
  let fitted = (9.8 * leg).floor() / 10.0
  if fitted > 0.0 &&
    leg < size.largest() &&
    straight_corner(joint, parts, Legs(fitted, fitted), Flat, None) is Some(_) {
    match size {
      Legs(z1, z2) if (z1 - z2).abs() < 1.0e-9 =>
        raise TooLarge(key="z", asked=z1, fits=fitted)
      Throat(t) =>
        raise TooLarge(
          key="a",
          asked=t,
          fits=(9.8 * leg / SQRT_2).floor() / 10.0,
        )
      Legs(_, _) => ()
    }
  }
}

///|
/// A number as the messages have it.
fn shown(x : Double) -> String {
  let text = x.to_string()
  if text.has_suffix(".0") {
    text[:text.length() - 2].to_owned()
  } else {
    text
  }
}
