// A fillet bead along one root edge, sewn from faces held exactly. Each leg's face is its part's
// own plane or cylinder up to a toe curve fitted through the sections; the bead's face is ruled
// between the toe curves (in strips for a concave or convex face); the ends are flat. A leg that
// crosses onto the next face of its part is split there, a bead under another tube stops at that
// tube's outer skin, and a stretch of the root that can carry no bead is left out and named.
// Ported from `crates/weld-curved/src/lib.rs`.

///|
/// Sections read along a root at first, one to this many millimetres.
const COARSE = 0.5

///|
/// How far along the root (mm) a section is read either side of one to take its curves' rates.
const RATE_STEP = 1.0e-3

///|
/// Two changes of the faces under the legs nearer than this along the root (mm) are not followed:
/// the sections that give a segment's curves their directions are read up to two rate steps in
/// from each end.
const MICRO : Double = 5.0 * RATE_STEP

///|
/// The most changes of the faces under the legs followed between two sections read along a root.
const MOST_CHANGES = 16

///|
/// The strips a flat face is first read in where it has to stand proud of a part somewhere; it is
/// built in no more than its turn needs.
const PROUD_STRIPS = 16

///|
/// Points of one leg nearer than this (mm) are one point (the sewing joins ends a micrometre apart).
const COLLAPSE = 2.0e-6

///|
/// How near (mm) the sections either side of a change of faces must agree.
const SNAP = 1.0e-5

///|
/// A segment's root turns no further than this (radians): a face on a cylinder stays well under
/// half a turn, and a closed root is never one edge.
const MOST_TURN = 1.6

///|
/// Joins between the strips of a curved bead face turn less than this (radians, 5 degrees).
const JOIN = 0.08727

///|
/// The least pieces a shaped end's curves are in: its quarter ellipse turns most of a right angle.
const SHAPED_PIECES = 8

///|
/// The most notes one bead takes from its curves.
const MOST_NOTES = 6

///|
/// The joint one bead is laid in.
pub(all) struct Joint {
  /// The part whose face rises off the other along the root.
  wall : Body
  /// That face.
  wall_face : Int32
  /// The root: an edge of `wall` round `wall_face`.
  edge : Int32
  /// The part the root lies on.
  seat : Body
  /// Its face under the root.
  seat_face : Int32
  /// The other parts at the joint: one the bead runs into or under cuts it off at its outer
  /// skin, and nothing is kept in its hollow.
  others : Array[Cover]
}

///|
/// A fillet's size: its leg up the wall and its leg along the seat, each as a leg gauge reads
/// it (the chord from the root to the toe), and its face.
pub(all) struct Size {
  legs : (Double, Double)
  finish : Finish
}

///|
/// What building a bead gave.
#derive(Debug)
pub(all) struct Stats {
  /// The root's length (mm) and how much of it carries bead.
  length : Double
  mut covered : Double
  /// Stretches built.
  mut spans : Int32
  mut faces : Int32
  /// The least and greatest angle (degrees) the two faces open to along the bead.
  mut open : (Double, Double)
}

///|
/// A built bead: one solid to each stretch of the root that carries one (more where a covering
/// tube cuts a stretch in two), what was left out or changed, and the numbers.
pub(all) struct Bead {
  bodies : Array[@brep.Brep]
  notices : Array[String]
  stats : Stats
}

///|
/// How a bead ends at its root's start and end, and where the weld's other beads end on it.
pub(all) struct Ends {
  /// `None` where another bead of the weld goes on from there, which is no end of the weld.
  shapes : (End?, End?)
  /// The points along the root where other beads of the weld end.
  meets : Array[@values.Vec3]
  /// What the weld's next beads at the root's ends are laid on where that is another part than
  /// this bead's seat: its place in the joint's others, and its face under their roots.
  seats : Array[(Int32, Int32)]
}

///|
/// Both ends free, and shaped as `end`.
pub fn Ends::both(end : End) -> Ends {
  { shapes: (Some(end), Some(end)), meets: [], seats: [], }
}

///|
/// A bead as sewn along its root, before it is cut off at the other parts.
pub struct Sewn {
  bead : Bead
  /// Points of the bead, for telling which other parts it runs into.
  priv samples : Array[Vec3]
  /// Points of the root itself, for telling which piece of a cut bead is the bead.
  priv roots : Array[Vec3]
}

///|
/// The fillet bead of `size` along `joint`'s root, cut off at the other parts.
pub fn fillet(joint : Joint, size : Size) -> Bead raise Refusal {
  fillet_sewn(joint, size, Ends::both(Square)).trimmed(joint.others)
}

///|
/// The bead cut off at the outer skin of each of `others` it runs into.
pub fn Sewn::trimmed(self : Sewn, others : Array[Cover]) -> Bead raise Refusal {
  let notices = self.bead.notices.copy()
  let bodies = trimmed(
    self.bead.bodies,
    others,
    self.samples,
    self.roots,
    notices,
  )
  { ..self.bead, bodies, notices, }
}

///|
/// How many strips a face of this size is ruled in: one when flat, else enough that the joins
/// between them turn less than `JOIN` on a right-angled joint.
fn strips(size : Size) -> Int32 {
  let sag = match size.finish {
    Flat => return 1
    Concave(depth) => depth
    Convex(height) => height
  }
  let long = (size.legs.0 * size.legs.0 + size.legs.1 * size.legs.1).sqrt()
  let sag = sag.max(0.0).min(0.45 * long)
  if !(sag > 1.0e-6) {
    return 1
  }
  let rho = (0.25 * long * long + sag * sag) / (2.0 * sag)
  strips_for(2.0 * @det.asin((0.5 * long / rho).min(1.0)))
}

///|
/// How many strips a face that turns by `turn` (radians) from toe to toe is ruled in, for its
/// joins to turn less than `JOIN`.
fn strips_for(turn : Double) -> Int32 {
  (turn / JOIN).ceil().to_int().max(2).min(32)
}

///|
/// Raises what a question about the joint's parts, asked along the way, ended in.
fn Joint::answered(self : Joint) -> Unit raise Refusal {
  self.wall.check()
  self.seat.check()
  for other in self.others {
    other.body.check()
    if other.skin is Some(skin) {
      skin.check()
    }
  }
}

///|
/// The fillet bead of `size` along `joint`'s root as sewn, not yet cut off at the other parts,
/// with its ends as `ends` say: a tapered one four and a half legs long, a rounded one 1.4, each
/// shorter where the root is. Where the joint runs out to flush the bead keeps its width to its
/// end, and a square end stops short of the flat. A root that closes has no ends.
pub fn fillet_sewn(
  joint : Joint,
  size : Size,
  ends : Ends,
) -> Sewn raise Refusal {
  let good = (z : Double) => z.is_finite() && z > THIN
  if !(good(size.legs.0) && good(size.legs.1)) {
    raise Size
  }
  guard joint.wall.brep.edges.get(joint.edge) is Some(edge) &&
    EdgeCurve::of(edge) is Some(curve) else {
    raise Edge
  }
  let (a, b) = curve.interval
  if !(b > a) {
    raise Edge
  }
  // The root's length, and whether it closes on itself.
  let along = curve.points(a, b, 64)
  if along.length() != 65 {
    raise Edge
  }
  let length = run_length(along)
  if !(length > SHORT) {
    raise Short(length)
  }
  let closed = (along[0] - along[64]).len() < 1.0e-6
  let tracer = {
    wall: Part::new(joint.wall),
    seat: Part::new(joint.seat),
    curve,
    edge: joint.edge,
    wall_face: joint.wall_face,
    seat_face: joint.seat_face,
    legs: size.legs,
    finish: size.finish,
    strips: strips(size),
    bulged: false,
    notes: [],
    others: joint.others,
    span: (a, b),
    shapes: [None, None],
    widest: None,
    over: [],
    on_seat: [],
    prouder: None,
  }
  if tracer.wall.face(joint.wall_face).surf is None {
    raise Face("wall")
  }
  if tracer.seat.face(joint.seat_face).surf is None {
    raise Face("seat")
  }
  tracer.lie_over(ends.seats)
  let (a, b) = if closed { (a, b) } else { tracer.end_as(ends) }
  // (a square end stops short of a flush one: what is left out there is no gap in the bead)
  let length = run_length(curve.points(a, b, 64))
  if !(length > SHORT) {
    raise Short(length)
  }
  let stats = {
    length,
    covered: 0.0,
    spans: 0,
    faces: 0,
    open: (@double.infinity, -@double.infinity),
  }
  let notices = []

  // Sections along the whole root. A flat face that would cut into a part somewhere has to
  // stand proud there, which one strip cannot: the root is then read again in strips.
  let n = (length / COARSE).ceil().to_int().max(16).min(400)
  let at = (i : Int32) => a + (b - a) * i.to_double() / n.to_double()
  let read_all = () => Array::makei(n + 1, i => tracer.section(at(i)))
  let mut read = read_all()
  if tracer.bulged && tracer.strips < 2 {
    tracer.strips = PROUD_STRIPS
    read = read_all()
    // Then in no more strips than the face turns for. A face in fewer strips may have to stand a
    // hair prouder, so what it turns is asked again; where a section is lost, or 16 are needed,
    // the first reading stays.
    let needs = (read : Array[Result[Section, Flaw]]) => {
      let mut most = 0.0
      for got in read {
        if got is Ok(s) {
          most = most.max(turn_of(s.face))
        }
      }
      strips_for(most)
    }
    let mut n = needs(read)
    while n < PROUD_STRIPS {
      tracer.strips = n
      let again = read_all()
      if !same_places(again, read) {
        n = PROUD_STRIPS
        break
      }
      let more = needs(again)
      if more <= n {
        read = again
        break
      }
      n = more
    }
    tracer.strips = n.min(PROUD_STRIPS)
    notices.push(
      "the bead's face stands proud where a flat one would cut into a part",
    )
  }
  if tracer.bulged && tracer.strips > 1 {
    // What the face stands prouder by where it has to, evened out along the root. (Where that
    // costs a section, the face stays as it was read.)
    let need = read.map(got => if got is Ok(s) { s.prouder } else { 0.0 })
    tracer.prouder = Some((at(0), at(n), evened(need)))
    let again = read_all()
    if same_places(again, read) {
      read = again
    } else {
      tracer.prouder = None
    }
  }
  joint.answered()
  // The stretches of the root that carry a bead (`spans`): in each, two sections next to each
  // other have the same faces under their legs, or are the two sides of one change of them, a
  // hair apart. Where the bead stops between two sections the stretch ends there and the next
  // starts after the hole (`gaps` says why and where).
  let walk = { tracer, spans: [], gaps: [], span: [], }
  let mut bad : Double? = None
  for i, got in read {
    match got {
      Err(flaw) => {
        if walk.span.last() is Some(last) {
          walk.carry(edge_of(tracer, last, at(i)))
          walk.stop()
        }
        if !(walk.gaps.last() is Some((last, _)) && last == flaw) {
          let place = match tracer.guide(at(i)) {
            Some((p, _)) => p
            None => vec3_zero
          }
          walk.gaps.push((flaw, place))
        }
        bad = Some(at(i))
      }
      Ok(section) => {
        if walk.span.is_empty() {
          // Back to where the bead starts, after the last section that has none.
          match bad {
            Some(bad) => walk.span.push(edge_of(tracer, section, bad))
            None => {
              walk.span.push(section)
              continue
            }
          }
        }
        walk.carry(section)
      }
    }
  }
  if !walk.span.is_empty() {
    walk.stop()
  }
  joint.answered()
  let spans = walk.spans.filter(span => span.length() > 1)
  let gaps = walk.gaps
  for gap in gaps {
    let (flaw, at) = gap
    notices.push(
      if flaw is Step(_, _, _) {
        "\{flaw.message()}, near \{spot(at)}"
      } else {
        "no bead near \{spot(at)}: \{flaw.message()}"
      },
    )
  }
  if spans.is_empty() {
    raise Nowhere(
      match gaps {
        [(flaw, _), ..] => flaw.message()
        [] => "no section could be read"
      },
    )
  }

  // The largest coordinate: a trim folds onto a cylinder within 1e-7 of it.
  let mut reach = 1.0
  for span in spans {
    for s in span {
      for p in [s.r, s.wall.toe(), s.seat.toe()] {
        reach = reach.max(p.x.abs()).max(p.y.abs()).max(p.z.abs())
      }
    }
  }
  let eps = RATE_STEP * (b - a) / length
  let whole = closed && spans.length() == 1 && gaps.is_empty()
  let bodies = []
  let samples = []
  let roots = []
  let mut first_refusal : Refusal? = None
  let refused = (long : Double, why : Refusal) => {
    notices.push(
      "a stretch of \{fixed(long, 1)} mm was not built: \{why.message()}",
    )
    if first_refusal is None {
      first_refusal = Some(why)
    }
  }
  for span in spans {
    let long = run_length(span.map(s => s.r))
    if long < SHORT {
      // (What is left past a step at the very end of a root is no stretch to speak of.)
      if long > MICRO {
        notices.push(
          "a stretch of \{fixed(long, 3)} mm is too short for a bead",
        )
      }
      continue
    }
    if span.any(s => s.wall.short() || s.seat.short()) {
      notices.push("a leg ends at a sharp edge of its part, short of its size")
    }
    let mut lo = span[0].r
    let mut hi = lo
    for s in span {
      let open = s.open * 180.0 / PI
      stats.open = (stats.open.0.min(open), stats.open.1.max(open))
      samples.append(s.probes())
      roots.push(s.r)
      for p in [s.r, s.wall.toe(), s.seat.toe()] {
        lo = lowest(lo, p)
        hi = highest(hi, p)
      }
    }
    let ring = whole && span[0].alike(span[span.length() - 1])
    // The curves' tolerance on a cylinder: well inside the fold above, and well inside how far an
    // edge may stand off its face in a solid of this size.
    let tol = (4.0e-8 * reach).min(0.2 * (1.0e-6 * (hi - lo).len()).max(1.0e-5))
    try {
      let faces = build(tracer, span, ring, eps, tol)
      let body = sewn(faces, reach, 2.5 * tol)
      stats.spans += 1
      stats.covered += long
      stats.faces += faces.length()
      bodies.push(body)
    } catch {
      why => refused(long, why)
    }
    joint.answered()
  }
  notices.append(tracer.notes)
  if bodies.is_empty() {
    raise first_refusal.unwrap_or(Nowhere(notices.get(0).unwrap_or("")))
  }
  { bead: { bodies, notices, stats, }, samples, roots, }
}

///|
/// Whether two readings of a root carry a bead at the same places.
fn same_places(
  one : Array[Result[Section, Flaw]],
  two : Array[Result[Section, Flaw]],
) -> Bool {
  one.iter().zip(two.iter()).all(p => (p.0 is Ok(_)) == (p.1 is Ok(_)))
}

///|
/// The section nearest the root's parameter `bad` (where there is none) that still carries a
/// bead, from `good` (one that does).
fn edge_of(tracer : Tracer, good : Section, bad : Double) -> Section {
  let mut good = good
  let mut bad = bad
  for _ in 0..<48 {
    let mid = 0.5 * (good.t + bad)
    if mid == good.t || mid == bad {
      break
    }
    match tracer.section(mid) {
      Ok(section) => good = section
      Err(_) => bad = mid
    }
  }
  good
}

///|
/// The stretches of a root that carry a bead, as they are found.
priv struct Walk {
  tracer : Tracer
  spans : Array[Array[Section]]
  gaps : Array[(Flaw, Vec3)]
  mut span : Array[Section]
}

///|
/// The stretch so far is done.
fn Walk::stop(self : Walk) -> Unit {
  self.spans.push(self.span)
  self.span = []
}

///|
/// Carries the stretch on from its last section to `to`, a later section that carries a bead.
/// Where the faces under the legs change between the two, the last section before the change and
/// the first after it are put in (a hair apart: the two sides of one place). Where the bead stops
/// between them (a leg cut off by an edge of its part, say), the stretch is done, the hole goes to
/// the gaps, and the next starts after the hole.
fn Walk::carry(self : Walk, to : Section) -> Unit raise Refusal {
  let tracer = self.tracer
  for _ in 0..<MOST_CHANGES {
    guard self.span.last() is Some(from) else {
      self.span.push(to)
      return
    }
    if !(to.t > from.t) {
      return
    }
    if from.alike(to) {
      // One look between them: a hole in the bead, or a change of faces and back, that
      // the two straddle is followed too.
      match tracer.section(0.5 * (from.t + to.t)) {
        Ok(between) =>
          if between.alike(from) {
            self.span.push(to)
            return
          } else {
            self.carry(between)
            continue
          }
        // The search below finds where the bead stops.
        Err(_) => ()
      }
    }
    // The last section from `from` with its faces under the legs, and what comes after it.
    let mut lo = from
    let mut after = to.t
    let mut next : Result[Section, Flaw] = Ok(to)
    for _ in 0..<80 {
      let mid = 0.5 * (lo.t + after)
      if !(mid > lo.t && mid < after) {
        break
      }
      match tracer.section(mid) {
        Ok(section) if section.alike(from) => lo = section
        other => {
          after = mid
          next = other
        }
      }
    }
    let stopped = lo.r
    if lo.t > from.t {
      self.span.push(lo)
    }
    match next {
      Ok(section) => {
        // Where the two sides of the change do not meet (a leg cut off by an edge of its part
        // on one side and running on past that edge's end on the other), the bead steps: the
        // stretch ends here with a flat end and the next starts with one, at the same place.
        // Where the seat leg goes over onto another part the toes meet, but what lies between
        // the root and the toe need not: there too the stretch ends, with nothing to tell of.
        let jump = if lo.on == section.on {
          step(lo, section)
        } else {
          Some(apart(lo, section))
        }
        if jump is Some(flaw) {
          self.stop()
          if from.on == section.on ||
            !(flaw is Step(a, b, c) && a <= SNAP && b <= SNAP && c <= SNAP) {
            self.gaps.push((flaw, stopped))
          }
        }
        self.span.push(section)
      }
      Err(flaw) => {
        self.stop()
        self.gaps.push((flaw, stopped))
        self.span.push(edge_of(tracer, to, after))
      }
    }
  }
  raise Unsteady(
    at=to.r,
    why="more than \{MOST_CHANGES} changes of the faces under the legs between two sections \{COARSE} mm apart",
  )
}

///|
/// What two sections at one place, the two sides of a change of the faces under the legs, differ
/// by where they do not meet; `None` where they do.
fn step(lo : Section, hi : Section) -> Flaw? {
  let moved = lo.copy()
  let onto = hi.copy()
  onto.collapse()
  if moved.snap(onto) {
    return None
  }
  Some(apart(lo, hi))
}

///|
/// How far apart the toes and the faces of two sections at one place are.
fn apart(lo : Section, hi : Section) -> Flaw {
  let mut face = 0.0
  for i in 0..<lo.face.length().min(hi.face.length()) {
    face = face.max((lo.face[i] - hi.face[i]).len())
  }
  Step(
    (lo.wall.toe() - hi.wall.toe()).len(),
    (lo.seat.toe() - hi.seat.toe()).len(),
    face,
  )
}

///|
/// A leg's points that lie within `COLLAPSE` of the one before are that one: a piece of no
/// length has no edge.
fn Section::collapse(self : Section) -> Unit {
  for leg in [self.wall, self.seat] {
    for k in 1..<leg.points.length() {
      if (leg.points[k] - leg.points[k - 1]).len() < COLLAPSE {
        leg.points[k] = leg.points[k - 1]
      }
    }
  }
  self.face[0] = self.wall.toe()
  self.face[self.face.length() - 1] = self.seat.toe()
}

///|
/// The section's points moved onto those of `onto`, a section at the same place with other faces
/// under its legs: both then share every vertex. False where they are not at the same place.
fn Section::snap(self : Section, onto : Section) -> Bool {
  self.r = onto.r
  for pair in [(self.wall, onto.wall), (self.seat, onto.seat)] {
    let (leg, other) = pair
    for i, p in leg.points {
      let mut near = other.points[0]
      for q in other.points {
        if (q - p).len() < (near - p).len() {
          near = q
        }
      }
      if (near - p).len() > SNAP {
        return false
      }
      leg.points[i] = near
    }
  }
  if self.face.length() != onto.face.length() {
    return false
  }
  for i, p in self.face {
    if (p - onto.face[i]).len() > SNAP {
      return false
    }
  }
  for i, p in onto.face {
    self.face[i] = p
  }
  true
}
