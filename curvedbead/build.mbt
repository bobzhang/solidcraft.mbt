// The faces of one stretch of bead: its curves fitted through the sections, segment by segment,
// and the faces laid out between them. Ported from `build` and `fit_segment` in
// `crates/weld-curved/src/lib.rs`.

///|
/// A segment of a bead: the sections at its two ends (sharing every vertex with the segments
/// next to it) and the faces under the legs between them.
priv struct Segment {
  first : Section
  last : Section
  /// How far the root turns along it (radians).
  turn : Double
}

///|
/// A segment's curves: one chain to each of its sections' points, and the section at their
/// middle with the points' rates there.
priv struct Fitted {
  first : Section
  last : Section
  mid : Section
  mid_rates : Array[Vec3]
  chains : Array[EdgeSpec]
}

///|
/// The edges across the bead that the legs make at one section: each piece's ends and its edge.
priv struct Ring {
  pieces : Array[(Vec3, Vec3, EdgeSpec)]
}

///|
fn Ring::piece(self : Ring, from : Vec3, to : Vec3) -> EdgeSpec? {
  for p in self.pieces {
    if p.0 == from && p.1 == to {
      return Some(p.2)
    }
  }
  None
}

///|
/// The edge across the bead of a leg's piece `k`; `None` for one of no length.
fn Ring::across(self : Ring, leg : Leg, k : Int32) -> EdgeSpec? raise Refusal {
  let (from, to) = (leg.points[k], leg.points[k + 1])
  if from == to {
    return None
  }
  guard self.piece(from, to) is Some(edge) else {
    raise Layout(
      "the segments either side of a change of faces do not share an edge",
    )
  }
  Some(edge)
}

///|
fn ring_of(
  tracer : Tracer,
  section : Section,
  tol : Double,
) -> Ring raise Refusal {
  let pieces = []
  let legs = [
    (tracer.wall, section.wall),
    (tracer.seat_of(section.on), section.seat),
  ]
  for pair in legs {
    let (part, leg) = pair
    for k, face in leg.faces {
      let (from, to) = (leg.points[k], leg.points[k + 1])
      if from == to {
        continue
      }
      guard part.face(face).surf is Some(surf) else {
        raise Layout("a leg's face has no surface")
      }
      guard leg_edge(surf, section.r, section.tan, from, to, tol) is Some(edge) else {
        raise Layout("a leg's edge across the bead")
      }
      pieces.push((from, to, edge))
    }
  }
  { pieces, }
}

///|
/// A flat end of the bead at `section`, looking along `outward`: up the wall leg, across the
/// bead's face, back down the seat leg.
fn end_face(
  ring : Ring,
  section : Section,
  outward : Vec3,
) -> FaceSpec raise Refusal {
  let edges = []
  for k in 0..<section.wall.faces.length() {
    if ring.across(section.wall, k) is Some(edge) {
      edges.push(edge)
    }
  }
  for k in 1..<section.face.length() {
    edges.push(Line(section.face[k - 1], section.face[k]))
  }
  let n = section.seat.faces.length()
  for k in 0..<n {
    if ring.across(section.seat, n - 1 - k) is Some(edge) {
      edges.push(edge.reversed())
    }
  }
  guard cap(edges, section.r, outward) is Some(face) else {
    raise Layout("an end has no area")
  }
  face
}

///|
/// How far (radians) the root swings round the cylinder of `face` from `p` to `q`.
fn swing(part : Part, face : Int32, p : Vec3, q : Vec3) -> Double {
  guard part.face(face).surf is Some(Cylinder(origin~, axis~, ..)) else {
    return 0.0
  }
  let radial = (p : Vec3) => {
    let v = p - origin
    (v - axis.scale(v.dot(axis))).normalized()
  }
  match (radial(p), radial(q)) {
    (Some(u), Some(v)) => @det.acos(clamp1(u.dot(v)))
    _ => 0.0
  }
}

///|
/// The segments of `span`: a new one wherever the faces under the legs change, and before the root
/// has turned too far for one face.
fn segments_of(
  tracer : Tracer,
  span : Array[Section],
  ring : Bool,
  eps : Double,
) -> Array[Segment] raise Refusal {
  // How long a stretch of the root's parameter is (mm): `eps` of it is RATE_STEP mm of the
  // root, at its mean speed.
  let mm = (from : Double, to : Double) => (to - from) / eps * RATE_STEP
  let segments : Array[Segment] = []
  let mut first = span[0].copy()
  let mut here = first.copy()
  let mut turned = 0.0
  for i in 1..<span.length() {
    let next = span[i].copy()
    if !here.alike(next) {
      // The two sides of one change of faces, a hair apart: one place, with every vertex
      // shared. (A section alone on its side of a change makes no segment.)
      let lo = here
      let hi = next
      hi.collapse()
      let apart = (lo.r - hi.r).len()
      if !lo.snap(hi) {
        raise Unsteady(
          at=hi.r,
          why="the sections either side of a change of the faces under the legs do not meet (their roots are \{scientific(apart)} mm apart)",
        )
      }
      // Both legs changing faces at one place (two like tubes mitred corner to corner)
      // leave a segment between the two changes too short to follow: it is left out, and
      // the segment before it ends on the one after.
      if !segments.is_empty() && mm(first.t, lo.t) < MICRO {
        if !segments[segments.length() - 1].last.snap(hi) {
          raise Unsteady(
            at=hi.r,
            why="the segments either side of two changes of the faces under the legs \{scientific(mm(first.t, lo.t), digits=1)} mm apart do not meet",
          )
        }
      } else if lo.t > first.t {
        segments.push({ first, last: lo, turn: turned, })
      }
      first = hi.copy()
      here = hi
      turned = 0.0
      continue
    }
    // How far the root turns, or swings round the cylinder under either leg, whichever is more.
    turned += @det.acos(clamp1(here.tan.dot(next.tan)))
      .max(swing(tracer.wall, tracer.wall_face, here.r, next.r))
      .max(swing(tracer.seat, tracer.seat_face, here.r, next.r))
    if turned > MOST_TURN {
      segments.push({ first, last: next.copy(), turn: turned, })
      first = next.copy()
      turned = 0.0
    }
    here = next
  }
  if here.t > first.t {
    segments.push({ first, last: here, turn: turned, })
  }
  // A segment too short to build at an end of the stretch is left off (the bead starts or
  // ends a hair later); between two others it was left out above.
  let along = (s : Segment) => mm(s.first.t, s.last.t)
  if !ring {
    while segments is [s, ..] && along(s) < MICRO {
      segments.remove(0) |> ignore
    }
    while segments is [.., s] && along(s) < MICRO {
      segments.pop() |> ignore
    }
  }
  if segments.is_empty() {
    raise Layout("a stretch too short to build")
  }
  for segment in segments {
    segment.first.collapse()
    segment.last.collapse()
    let long = along(segment)
    if long < MICRO {
      raise Unsteady(
        at=segment.first.r,
        why="two changes of the faces under the legs are \{scientific(long, digits=1)} mm apart along the root (under \{MICRO} mm)",
      )
    }
  }
  if ring {
    // The bead closes: its last section is its first.
    if !segments[segments.length() - 1].last.snap(segments[0].first) {
      raise Layout("a closed root that does not close")
    }
    if segments.length() < 2 {
      raise Layout("a closed root in one segment")
    }
  }
  segments
}

///|
/// The faces of the bead along `span` (sections in order along the root, all carrying a bead):
/// `ring` for a root that closes on itself, whose bead has no ends.
fn build(
  tracer : Tracer,
  span : Array[Section],
  ring : Bool,
  eps : Double,
  tol : Double,
) -> Array[FaceSpec] raise Refusal {
  let fitted = []
  for segment in segments_of(tracer, span, ring, eps) {
    fitted.push(fit_segment(tracer, segment, eps, tol))
  }
  // The legs' edges across the bead at each segment end, made once for the segments both sides.
  let rings = []
  for f in fitted {
    rings.push(ring_of(tracer, f.first, tol))
  }
  rings.push(
    if ring {
      rings[0]
    } else {
      ring_of(tracer, fitted[fitted.length() - 1].last, tol)
    },
  )
  let faces : Array[FaceSpec] = []
  for j, f in fitted {
    let (start, end) = (rings[j], rings[j + 1])
    // Each leg's pieces, on their parts' own surfaces.
    for wall in [true, false] {
      let part = if wall { tracer.wall } else { tracer.seat_of(f.mid.on) }
      let leg = (s : Section) => if wall { s.wall } else { s.seat }
      let rail = (k : Int32) => if wall { k } else { f.mid.seat_rail(k) }
      let at_mid = leg(f.mid)
      for k, face in at_mid.faces {
        let (inner, outer) = (f.chains[rail(k)], f.chains[rail(k + 1)])
        // A piece of no length all along (a root that runs on the edge between two of
        // its seat's faces) has no face: its two curves are one edge.
        if inner == outer {
          continue
        }
        let edges = [inner]
        if end.across(leg(f.last), k) is Some(edge) {
          edges.push(edge)
        }
        edges.push(outer.reversed())
        if start.across(leg(f.first), k) is Some(edge) {
          edges.push(edge.reversed())
        }
        guard part.face(face).surf is Some(surf) else {
          raise Layout("a leg's face has no surface")
        }
        let inside = (at_mid.points[k] + at_mid.points[k + 1]).scale(0.5)
        guard stock_face(surf, edges, inside) is Some(face) else {
          raise Layout("a leg's face has no area")
        }
        faces.push(face)
      }
    }
    // The bead's face, in strips.
    for q in 0..<(f.mid.face.length() - 1) {
      let (ra, rb) = (f.mid.face_rail(q), f.mid.face_rail(q + 1))
      let (pa, pb) = (f.mid.face[q], f.mid.face[q + 1])
      let probe = (pa + pb).scale(0.5)
      let way = (f.mid_rates[ra] + f.mid_rates[rb]).scale(0.5)
      guard way.cross(pb - pa).normalized() is Some(normal) else {
        raise Layout("a strip of no width")
      }
      let outward = if normal.dot(probe - f.mid.r) < 0.0 {
        -normal
      } else {
        normal
      }
      guard strip(f.chains[ra], f.chains[rb], probe, outward) is Some(face) else {
        raise Layout("a strip has no area")
      }
      faces.push(face)
    }
  }
  if !ring {
    let (first, last) = (fitted[0].first, fitted[fitted.length() - 1].last)
    faces.push(end_face(rings[0], first, -first.tan))
    faces.push(end_face(rings[rings.length() - 1], last, last.tan))
  }
  faces
}

///|
/// One segment's curves, in as many pieces as keep them on their parts' cylinders within `tol`.
fn fit_segment(
  tracer : Tracer,
  segment : Segment,
  eps : Double,
  tol : Double,
) -> Fitted raise Refusal {
  let { first, last, turn, } = segment
  // The surfaces each curve lies on: the root on both parts, a leg's point on the faces of the
  // pieces it ends; the points across the bead's face on none.
  let rails = first.rails().length()
  let on : Array[Array[Surf]] = Array::makei(rails, _ => [])
  for wall in [true, false] {
    let (part, leg) = if wall {
      (tracer.wall, first.wall)
    } else {
      (tracer.seat_of(first.on), first.seat)
    }
    for k, face in leg.faces {
      guard part.face(face).surf is Some(surf) else { continue }
      for end in [k, k + 1] {
        on[if wall { end } else { first.seat_rail(end) }].push(surf)
      }
    }
  }
  // Pieces to start with: one to 4 mm of chord and to 0.3 rad of the root's turn (the arms of
  // `fair` hold a circle's arc of that turn within its radius over 70 million); more where
  // the curves then stay off their surfaces.
  let long = (last.r - first.r).len()
  let mut n = (long / 4.0)
    .ceil()
    .to_int()
    .max((turn / 0.3).ceil().to_int())
    .max(2)
    .min(64)
  if first.shaped is Some(_) {
    n = n.max(SHAPED_PIECES)
  }
  while true {
    let sections = []
    for j, at in tracer.stations(first.shaped, first.t, last.t, n) {
      if j == 0 || j == n {
        sections.push(if j == 0 { first } else { last })
        continue
      }
      match tracer.section(at) {
        Err(flaw) =>
          raise Unsteady(
            at=first.r,
            why="no section inside a segment, between two that carry a bead less than \{COARSE} mm apart: \{flaw.message()}",
          )
        Ok(section) => {
          if !section.alike(first) {
            raise Unsteady(
              at=section.r,
              why="the faces under the legs change and change back between two sections less than \{COARSE} mm apart",
            )
          }
          sections.push(section)
        }
      }
    }
    let rates = []
    for j, section in sections {
      let side = if j == 0 { 1 } else if j == n { -1 } else { 0 }
      guard rates_at(tracer, section.t, first, eps, side) is Some(row) else {
        raise Unsteady(
          at=section.r,
          why="a section \{RATE_STEP} mm along from one in a segment has other faces under its legs, or none",
        )
      }
      rates.push(row)
    }
    let points = sections.map(s => s.rails())
    if points.any(row => row.length() != rails) ||
      rates.any(row => row.length() != rails) {
      raise Layout("sections of one segment differ")
    }
    let chains = []
    let mut worst = 0.0
    // A toe and a curve across the bead's face bound strips; the root and a leg's
    // points short of its toe bound only faces on the parts' own surfaces.
    let wall_toe = first.wall.faces.length()
    let seat_toe = wall_toe + first.seat.faces.length()
    for q in 0..<rails {
      let along = points.map(row => row[q])
      let rate = rates.map(row => row[q])
      guard fair(along, rate, q == wall_toe || q >= seat_toe) is Some(edge) else {
        raise Layout("a curve of fewer than two points")
      }
      for surf in on[q] {
        worst = worst.max(off_surface(edge, surf))
      }
      chains.push(edge)
    }
    if worst <= tol {
      tracer.note_turns(first, points, n, long)
      return {
        first,
        last,
        mid: sections[n / 2],
        mid_rates: rates[n / 2],
        chains,
      }
    }
    if n >= MOST_PIECES {
      raise Fit(worst)
    }
    // A cubic piece half as long leaves its cylinder a sixteenth as far: as many pieces as
    // that law asks for and a tenth more, never more than twice as many.
    let more = (n.to_double() * @det.powf(worst / tol, 0.25) * 1.1)
      .ceil()
      .to_int()
    n = more.max(n + 1).min((2 * n).min(MOST_PIECES))
  }
  raise Layout("no curves")
}

///|
/// Notes a curve that turns back on itself from one section to the next, or hardly moves along a
/// whole segment.
fn Tracer::note_turns(
  self : Tracer,
  first : Section,
  points : Array[Array[Vec3]],
  n : Int32,
  long : Double,
) -> Unit {
  let exits = (leg : Leg) => {
    let words = leg.exits.map(e => {
      match e {
        Some(e) => "Some(\{e})"
        None => "None"
      }
    })
    "[\{words.join(", ")}]"
  }
  let faces = (leg : Leg) => "[\{leg.faces.map(f => f.to_string()).join(", ")}]"
  for q in 0..<points[0].length() {
    let along = points.map(row => row[q])
    for j in 0..<(along.length() - 2) {
      let (u, v) = (along[j + 1] - along[j], along[j + 2] - along[j + 1])
      if u.len() > 1.0e-9 && v.len() > 1.0e-9 && u.dot(v) < 0.0 {
        if self.notes.length() < MOST_NOTES {
          let turn = @det.acos(clamp1(u.dot(v) / (u.len() * v.len()))) *
            180.0 /
            PI
          let reach = Array::makei(3, k => {
            fixed((points[j + k][q] - points[j + k][0]).len(), 4)
          }).join(", ")
          let of_wall = "on faces \{faces(first.wall)} leaving by \{exits(first.wall)}"
          let of_seat = "on \{faces(first.seat)} leaving by \{exits(first.seat)}"
          self.notes.push(
            "\{first.rail_name(q)} turns back on itself near \{spot(along[j + 1])}: \{fixed(turn, 0)} degrees between two pieces \{scientific(u.len(), digits=1)} and \{scientific(v.len(), digits=1)} mm long, at piece \{j} of \{n} in a segment \{fixed(long, 3)} mm long; there it lies \{reach} mm from the root; the wall leg is \{of_wall}, the seat leg \{of_seat}",
          )
        }
        break
      }
    }
    let mut roams = 0.0
    for p in along {
      roams = roams.max((p - along[0]).len())
    }
    if q > 0 &&
      roams > 0.0 &&
      roams < 1.0e-3 &&
      long > 100.0 * roams &&
      self.notes.length() < MOST_NOTES {
      self.notes.push(
        "\{first.rail_name(q)} stays within \{scientific(roams, digits=1)} mm of \{spot(along[0])} along \{fixed(long, 2)} mm of the root",
      )
    }
  }
}

///|
/// The rates (with the root's parameter) of a section's points at `t`, from sections a step
/// either side (`side` 0), or two steps inside a segment that starts (1) or ends (-1) at `t`.
/// `None` where a section there has other faces under its legs than `like`.
fn rates_at(
  tracer : Tracer,
  t : Double,
  like : Section,
  eps : Double,
  side : Int32,
) -> Array[Vec3]? {
  let at = (t : Double) => {
    match tracer.section(t) {
      Ok(section) if section.alike(like) => Some(section.rails())
      _ => None
    }
  }
  let central = () => {
    guard at(t + eps) is Some(ahead) &&
      at(t - eps) is Some(behind) &&
      ahead.length() == behind.length() else {
      return None
    }
    Some(ahead.mapi((i, p) => (p - behind[i]).scale(1.0 / (2.0 * eps))))
  }
  let inward = (way : Double) => {
    guard at(t) is Some(f0) &&
      at(t + way * eps) is Some(f1) &&
      at(t + 2.0 * way * eps) is Some(f2) &&
      f0.length() == f1.length() &&
      f1.length() == f2.length() else {
      return None
    }
    Some(
      f0.mapi((i, p0) => {
        (f1[i].scale(4.0) - p0.scale(3.0) - f2[i]).scale(way / (2.0 * eps))
      }),
    )
  }
  if side == 1 {
    return inward(1.0)
  }
  if side == -1 {
    return inward(-1.0)
  }
  if central() is Some(row) {
    return Some(row)
  }
  if inward(1.0) is Some(row) {
    return Some(row)
  }
  inward(-1.0)
}
