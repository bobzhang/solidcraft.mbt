// A fillet between two parts that stand a little apart, or reach into each other: laid from where
// the planes of its faces meet, longer in the legs by a gap past what the standard lets pass.

///|
/// How far apart parts may stand for their joint to be found.
const REACH = 5.0

///|
/// How close to a limit a gap may come and still be within it.
const GAP_SLACK = 0.01

///|
/// How deep under a leg its part is looked at.
const UNDER = 0.2

///|
/// How far off the faces that slab stays.
const OFF_FACE = 8.0e-5

///|
/// Why a joint has no bead of its own across a gap.
priv enum Unlaid {
  Unfit(String)
  GapPast(gap~ : Double, limit~ : Double, standard~ : String)
  /// Along the face the edge lies against (0) or up the rising one (1); the legs that fit.
  LegOff(face~ : Int32, legs~ : Double, fits~ : Double?)
  FaceUnfit(why~ : String, fit~ : Double)
}

///|
fn Unlaid::refusal(self : Unlaid) -> Refusal {
  Refused(
    match self {
      Unfit(why) => why
      GapPast(gap~, limit~, standard~) =>
        "gap \{fixed(gap, 2)} mm is past \{standard} (\{fixed(limit, 2)}): close it by \{fixed(gap - limit, 2)} mm"
      LegOff(face~, legs~, fits~) => {
        let face = if face == 0 {
          "the face the joint's edge lies against"
        } else {
          "the face rising from the joint"
        }
        let fits = match fits {
          Some(leg) => ": legs up to \{fixed(leg, 2)} mm fit"
          None => ""
        }
        "the fillet's leg \{fixed(legs, 2)} mm runs past the end of \{face}\{fits}"
      }
      FaceUnfit(why~, ..) => "the weld's face cannot be built: \{why}"
    },
  )
}

///|
/// One joint's bead, and what a corner between two beads is made from.
priv struct Laid {
  bead : Part
  faces : ((Int32, Int32), (Int32, Int32))
  normals : (Vec3, Vec3)
  /// Where the planes of the faces meet at the two ends.
  ends : (Vec3, Vec3)
  frame : Plane
  region : Region2
  notices : Array[Notice]
}

///|
/// The way up the rising face, square to `along`, on the air's side.
fn up_face(along : Vec3, m : Vec3, n : Vec3, air : Vec3) -> Vec3? {
  guard unit(cross(along, m)) is Some(up) else { return None }
  if dot(n, up) + dot(air, up) * 1.0e-6 >= 0.0 {
    Some(up)
  } else {
    Some(-up)
  }
}

///|
/// How thick a part is under one of its flat faces near the joint's middle.
fn thickness_at(
  part : Part,
  face : Int32,
  n : Vec3,
  c : Contact,
) -> Double? raise Refusal {
  let mid = between(c.run.0, c.run.1, 0.5) + c.air
  guard part.nearest(face, mid, 1.0e9) is Some(foot) else { return None }
  match part.hits(foot + n, -n) {
    [top, under, ..] if top.face == face && under.distance - top.distance > ZONE =>
      Some(under.distance - top.distance)
    _ => None
  }
}

///|
/// What the weld's standard lets pass at a joint, as a gap and as an overlap.
fn bands(
  s : @weld.Settings,
  pair : Array[Part],
  c : Contact,
  normals : (Vec3, Vec3),
  legs : Double,
) -> (@weld.Band, @weld.Band) raise Refusal {
  let mut t = @double.infinity
  for one in [(c.faces.0, normals.0), (c.faces.1, normals.1)] {
    if thickness_at(pair[one.0.0], one.0.1, one.1, c) is Some(d) {
      t = t.min(d)
    }
  }
  let sizes = @weld.Sizes::new(t, reach=legs)
  let band = (of : @weld.Deviation) => {
    match s.tolerance(Fillet, of, sizes, s.level()) {
      Some(band) => band
      None =>
        {
          silent: ZONE,
          outside: None,
          refused_past: None,
          source: "the zone tolerance",
          proposed: false,
          user: false,
        }
    }
  }
  (band(Gap), band(Overlap))
}

///|
/// Several beads of one weld: the widest gap of them all and the least that may pass, which make
/// them all one size.
priv struct Among {
  widest : Double
  silent : Double
}

///|
/// The bead along one contact of the two parts, its legs as asked where the gap may pass, else
/// longer by it. With `trim`, a part cut away under a leg over some of the joint leaves the bead
/// on the rest.
fn lay(
  s : @weld.Settings,
  pair : Array[Part],
  c : Contact,
  legs : Double,
  face : Face,
  trim : Bool,
  among? : Among,
) -> Result[Laid, Unlaid] raise Refusal {
  if !(legs > ZONE && legs < 1.0e300) {
    return Err(
      Unfit("a fillet's legs must be finite and longer than the zone tolerance"),
    )
  }
  let (on, rising) = c.faces
  let (base, web) = (pair[on.0], pair[rising.0])
  guard base.plane(on.1) is Some(p) && web.plane(rising.1) is Some(q) else {
    return Err(Unfit("a fillet between two parts needs planar faces"))
  }
  let (n, m) = (p.normal, q.normal)
  let (g0, g1) = c.gap
  let (least, most) = (g0.min(g1), g0.max(g1))
  let (gap, overlap) = bands(s, pair, c, (n, m), legs)
  if gap.refused_past is Some(limit) && most > limit {
    return Err(GapPast(gap=most, limit~, standard=gap.source))
  }
  let notices = []
  let mut size = legs
  let { widest, silent, } = among.unwrap_or({
    widest: most,
    silent: gap.silent,
  })
  if widest > silent.max(ZONE) {
    size = legs + widest
    notices.push(
      Gap(
        least~,
        most=widest,
        band=silent,
        source=gap.source,
        asked=legs,
        legs=size,
      ),
    )
  }
  if -least > overlap.silent.max(ZONE) {
    notices.push(Overlap(-least))
  }
  // where the planes of the two faces meet, at each end
  guard unit(c.run.1 - c.run.0) is Some(e) &&
    up_face(e, m, n, c.air) is Some(up) else {
    return Err(Unfit("a joint of no length"))
  }
  let rise = dot(n, up)
  if rise <= ZONE {
    return Err(Unfit("the rising face runs along the other face"))
  }
  let c0 = c.run.0 - up.scale(g0 / rise)
  let c1 = c.run.1 - up.scale(g1 / rise)
  let whole = length(c1 - c0)
  guard unit(c1 - c0) is Some(d) &&
    up_face(d, m, n, c.air) is Some(up) &&
    unit(cross(n, d)) is Some(x) else {
    return Err(Unfit("a joint of no length"))
  }
  let y = cross(d, x)
  let out = if dot(x, c.air) > 0.0 { 1.0 } else { -1.0 }
  let on_base : Vec2 = { x: out * size, y: 0.0, }
  let on_web : Vec2 = { x: size * dot(x, up), y: size * dot(y, up), }
  let frame : Plane = { origin: c0, x, y, }
  let flat = (v : Vec3) => ({ x: dot(x, v), y: dot(y, v), } : Vec2)
  // the rising face starts above the gap
  let start = most.max(0.0) / rise
  let web_from = on_web.scale(start / size)
  guard face_ends(base, on.1, n, (c0, c1), x.scale(out * size))
    is Some(base_ends) &&
    face_ends(web, rising.1, m, c.run, up.scale(size)) is Some(web_ends) else {
    return Err(Unfit("a face's end along its normal"))
  }
  for
    leg in [
      {
        face: 0,
        part: base,
        from: { x: 0.0, y: 0.0, },
        before: 0.0,
        toe: on_base,
        long: size,
        inward: flat(-n),
        above: None,
        ends: base_ends,
      },
      {
        face: 1,
        part: web,
        from: web_from,
        before: start,
        toe: on_web,
        long: size - start,
        inward: flat(-m),
        above: Some(web_from.y),
        ends: web_ends,
      },
    ] {
    if leg.long <= 0.0 {
      return Err(LegOff(face=leg.face, legs=size, fits=None))
    }
    if bare_under(leg, frame, whole) is Some((reach, cut)) {
      if trim && reach <= UNDER && cut.1 - cut.0 < whole - ZONE {
        return on_the_rest(s, pair, c, whole, cut, legs, face)
      }
      let fits = edge_leg(leg.before + reach) - (size - legs)
      return Err(
        LegOff(
          face=leg.face,
          legs=size,
          fits=if fits > ZONE && fits < legs { Some(fits) } else { None },
        ),
      )
    }
  }
  let half = 0.5 * len2(on_base - on_web)
  match face {
    Convex(h) if h > ZONE && h > half * (1.0 + 1.0e-9) =>
      return Err(
        FaceUnfit(
          why="ConvexFaceTooHigh { side: Face, height: \{debugged(h)} }",
          fit=half,
        ),
      )
    Concave(h) if h > ZONE && h > deepest(on_base, on_web) - ZONE =>
      return Err(
        FaceUnfit(
          why="ConcaveFaceCrossesWall { side: Face, depth: \{debugged(h)} }",
          fit=deepest(on_base, on_web) - ZONE,
        ),
      )
    _ => ()
  }
  guard straight_section((on_base, on_web), face, None) is Some(region) else {
    uncovered("a fillet with this face across a gap")
  }
  let mut bead = extruded(frame, region, 0.0, whole)
  for ends in [(0, base_ends), (1, web_ends)] {
    for end in ends.1 {
      match kept(bead, end) {
        Some(rest) => bead = rest
        None => return Err(LegOff(face=ends.0, legs=size, fits=None))
      }
    }
  }
  Ok({
    bead,
    faces: c.faces,
    normals: (n, m),
    ends: (c0, c1),
    frame,
    region,
    notices,
  })
}

///|
/// A number as Rust's debug form has it.
fn debugged(x : Double) -> String {
  let text = x.to_string()
  if text.contains(".") || text.contains("e") {
    text
  } else {
    "\{text}.0"
  }
}

///|
/// The longest leg a standard gives along the edge of a plate this thick.
fn edge_leg(t : Double) -> Double {
  if t < 6.0 {
    t
  } else {
    t - 1.6
  }
}

///|
/// The bead on what a cut leaves of the joint at either end, as one body.
fn on_the_rest(
  s : @weld.Settings,
  pair : Array[Part],
  c : Contact,
  whole : Double,
  cut : (Double, Double),
  legs : Double,
  face : Face,
) -> Result[Laid, Unlaid] raise Refusal {
  let at = (d : Double) => {
    let t = d / whole
    (between(c.run.0, c.run.1, t), c.gap.0 + (c.gap.1 - c.gap.0) * t)
  }
  let mut laid : Laid? = None
  let mut long = 0.0
  for piece in [(0.0, cut.0), (cut.1, whole)] {
    if piece.1 - piece.0 <= legs {
      continue
    }
    long += piece.1 - piece.0
    let ((p, gp), (q, gq)) = (at(piece.0), at(piece.1))
    match
      lay(s, pair, { ..c, run: (p, q), gap: (gp, gq), }, legs, face, false) {
      Err(why) => return Err(why)
      Ok(one) =>
        laid = match laid {
          None => Some(one)
          Some(first) => {
            let brep = first.bead.brep
            let both = one.bead.brep
            Some({ ..first, bead: Part::new("", joined(brep, both)), })
          }
        }
    }
  }
  guard laid is Some(laid) else { return Err(LegOff(face=0, legs~, fits=None)) }
  let notices = laid.notices.copy()
  notices.push(CutAway(cut=cut.1 - cut.0, kept=long))
  Ok({ ..laid, notices, })
}

///|
/// Two bodies clear of each other as one.
fn joined(a : @brep.Brep, b : @brep.Brep) -> @brep.Brep raise Refusal {
  guard made(() => @boolean.boolean(a, b, Union)).body is Some(both) else {
    uncovered("a bead in pieces")
  }
  both
}

///|
/// One bead along several joints of the two parts, turned round the outside corners they meet at.
fn lay_all(
  s : @weld.Settings,
  pair : Array[Part],
  joints : Array[Contact],
  legs : Double,
  face : Face,
) -> Result[(Part, Array[Notice]), Unlaid] raise Refusal {
  let mut widest = 0.0
  let mut silent = @double.infinity
  for c in joints {
    widest = widest.max(c.gap.0).max(c.gap.1)
    guard pair[c.faces.0.0].plane(c.faces.0.1) is Some(p) &&
      pair[c.faces.1.0].plane(c.faces.1.1) is Some(q) else {
      return Err(Unfit("a fillet between two parts needs planar faces"))
    }
    silent = silent.min(bands(s, pair, c, (p.normal, q.normal), legs).0.silent)
  }
  let beads = []
  for c in joints {
    match lay(s, pair, c, legs, face, false, among={ widest, silent, }) {
      Ok(one) => beads.push(one)
      Err(why) => return Err(why)
    }
  }
  let mut whole : Part? = None
  let add = (part : Part) => {
    whole = Some(
      match whole {
        None => part
        Some(so_far) => Part::new("", joined(so_far.brep, part.brep))
      },
    )
  }
  for one in beads {
    add(one.bead)
  }
  for i, a in beads {
    for b in beads[i + 1:] {
      if turned_to(a, b) is Some(corner) {
        add(corner)
      }
    }
  }
  let notices = []
  for one in beads {
    for n in one.notices {
      if !notices.contains(n) {
        notices.push(n)
      }
    }
  }
  guard whole is Some(whole) else {
    return Err(Unfit("a fillet between two parts needs a joint"))
  }
  Ok((whole, notices))
}

///|
/// The corner between two beads that share a face and end at one point of an outside corner of
/// the other part: the first one's section turned about that corner's edge.
fn turned_to(a : Laid, b : Laid) -> Part? raise Refusal {
  let sides = (one : Laid) => {
    [
      (one.faces.0, one.faces.1, one.normals.1),
      (one.faces.1, one.faces.0, one.normals.0),
    ]
  }
  let mut found = None
  for x in sides(a) {
    for y in sides(b) {
      if found is None && x.0 == y.0 {
        found = Some((x, y))
      }
    }
  }
  guard found is Some(((_, fa, na), (_, fb, nb))) else { return None }
  if fa.0 != fb.0 || fa.1 == fb.1 {
    return None
  }
  let ends = (one : Laid) => [one.ends, (one.ends.1, one.ends.0)]
  let mut met = None
  for x in ends(a) {
    for y in ends(b) {
      if met is None && length(x.0 - y.0) <= ZONE {
        met = Some((x, y))
      }
    }
  }
  guard met is Some((x, y)) &&
    unit(x.0 - x.1) is Some(out_a) &&
    unit(y.0 - y.1) is Some(out_b) else {
    return None
  }
  // each bead leaves an outside corner the way the other's face looks
  if dot(nb, out_a) <= ZONE || dot(na, out_b) <= ZONE {
    return None
  }
  guard unit(cross(na, nb)) is Some(axis) else { return None }
  if dot(axis, out_a).abs() > ZONE || dot(axis, out_b).abs() > ZONE {
    return None
  }
  let angle = @det.atan2(dot(axis, cross(na, nb)), dot(na, nb))
  let plane : Plane = { ..a.frame, origin: x.0, }
  let along : Vec2 = { x: dot(plane.x, axis), y: dot(plane.y, axis), }
  let sweep = if dot(cross(plane.x, plane.y), out_a) >= 0.0 {
    angle
  } else {
    -angle
  }
  Some(
    Part::new(
      "",
      made(() => {
        @primitives.revolve_region(
          plane,
          a.region,
          { x: 0.0, y: 0.0, },
          along,
          sweep,
        ).brep
      }),
    ),
  )
}

///|
/// Where a face ends across the joint's ends: a point of each such end and the way into the face
/// from it. Empty where the leg would keep less than its own length on the face.
fn face_ends(
  part : Part,
  face : Int32,
  n : Vec3,
  c : (Vec3, Vec3),
  toe : Vec3,
) -> Array[(Vec3, Vec3)]? raise Refusal {
  let ends : Array[(Vec3, Vec3)] = []
  for one in [(c.0, c.1), (c.1, c.0)] {
    let (at, other) = one
    let to_other = other - at
    for i, e in part.edges() {
      if !e.0.contains(face) || !(part.brep.edges[i].curve is Line(..)) {
        continue
      }
      guard unit(e.1[e.1.length() - 1] - e.1[0]) is Some(along) else {
        continue
      }
      let r = at - e.1[0]
      if length(r - along.scale(dot(along, r))) > OFF_FACE {
        continue
      }
      let w = to_other -
        along.scale(dot(along, to_other)) -
        n.scale(dot(n, to_other))
      if length(w) <= OFF_FACE {
        continue
      }
      guard unit(w) is Some(w) else { continue }
      if dot(w, toe) >= -OFF_FACE {
        continue
      }
      ends.push((at, w))
      break
    }
  }
  let run = c.1 - c.0
  let from = c.0 + toe
  let mut lo = 0.0
  let mut hi = 1.0
  for one in ends {
    let (at, w) = one
    let (a, b) = (dot(w, from - at), dot(w, run))
    if b > 0.0 {
      lo = lo.max(-a / b)
    } else if b < 0.0 {
      hi = hi.min(-a / b)
    } else if a < 0.0 {
      hi = lo
    }
  }
  if (hi - lo) * length(run) < length(toe) {
    return Some([])
  }
  Some(ends)
}

///|
/// What of a body lies on the side of a plane `end.1` points to.
fn kept(body : Part, end : (Vec3, Vec3)) -> Part? raise Refusal {
  let (at, w) = end
  let side = if w.x.abs() < 0.6 {
    vec3(1.0, 0.0, 0.0)
  } else {
    vec3(0.0, 1.0, 0.0)
  }
  guard unit(cross(w, side)) is Some(x) else { return None }
  let (lo, hi) = body.bounds()
  let far = 2.0 * (length(hi - lo) + length(at - lo) + 1.0)
  let square : Region2 = {
    outer: @values.Loop2::polygon([
      { x: -far, y: -far, },
      { x: far, y: -far, },
      { x: far, y: far, },
      { x: -far, y: far, },
    ]),
    holes: [],
  }
  let beyond = extruded({ origin: at, x, y: cross(w, x), }, square, -far, 0.0)
  combined(body, beyond, Difference)
}

///|
/// A leg as its part is looked at under it.
priv struct Leg {
  face : Int32
  part : Part
  /// Where it starts and ends in the section, and how far up from the corner it starts.
  from : Vec2
  toe : Vec2
  before : Double
  long : Double
  /// Into the part.
  inward : Vec2
  /// The other face's height under its start.
  above : Double?
  ends : Array[(Vec3, Vec3)]
}

///|
/// The part held to be exact, for things nearer to it than its own tolerance.
fn Part::fine(self : Part) -> Part {
  Part::new(self.name, { ..self.brep, tolerance: ZONE, })
}

///|
/// Where the part is missing under a leg: how far up the leg first, and over which stretch of
/// the joint. `None` where it is whole.
fn bare_under(
  leg : Leg,
  frame : Plane,
  whole : Double,
) -> (Double, (Double, Double))? raise Refusal {
  let d = leg.toe - leg.from
  if leg.long <= 2.0 * OFF_FACE || whole <= 2.0 * OFF_FACE {
    return None
  }
  let short = (OFF_FACE + UNDER).min(whole / 4.0).max(OFF_FACE)
  let at = (s : Double, deep : Double) => {
    leg.from + d.scale(s) + leg.inward.scale(deep)
  }
  let (a, b) = (OFF_FACE / leg.long, 1.0 - OFF_FACE / leg.long)
  // a part standing on the other face has nothing below it
  let first = (deep : Double) => {
    match leg.above {
      Some(floor) if d.y > 0.0 =>
        a.max((floor + OFF_FACE - leg.from.y - leg.inward.y * deep) / d.y)
      _ => a
    }
  }
  let (near, deep) = (first(OFF_FACE), first(UNDER))
  if near >= b || deep >= b {
    return None
  }
  let corners = [
    at(near, OFF_FACE),
    at(b, OFF_FACE),
    at(b, UNDER),
    at(deep, UNDER),
  ]
  if d.x * leg.inward.y - d.y * leg.inward.x < 0.0 {
    corners.rev_in_place()
  }
  let region : Region2 = { outer: @values.Loop2::polygon(corners), holes: [], }
  let mut under = extruded(frame, region, short, whole - short).fine()
  for end in leg.ends {
    match kept(under, end) {
      Some(rest) => under = rest
      None => return None
    }
  }
  guard combined(under, leg.part.fine(), Difference) is Some(left) else {
    return None
  }
  let way = frame.x.scale(d.x / leg.long) + frame.y.scale(d.y / leg.long)
  let origin = frame.origin +
    frame.x.scale(leg.from.x) +
    frame.y.scale(leg.from.y)
  let along = cross(frame.x, frame.y)
  let mut reach = @double.infinity
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for i in 0..<left.brep.edges.length() {
    for p in left.rim(i) {
      reach = reach.min(dot(p - origin, way))
      let t = dot(p - frame.origin, along)
      lo = lo.min(t)
      hi = hi.max(t)
    }
  }
  Some(
    (
      reach.max(0.0),
      (
        if lo <= short + OFF_FACE {
          0.0
        } else {
          lo
        },
        if hi >= whole - short - OFF_FACE {
          whole
        } else {
          hi
        },
      ),
    ),
  )
}

///|
/// The equal legs of a size at the corner of two faces; `None` for unequal ones and for faces
/// that make no corner.
fn equal_legs(
  size : Size,
  face : Face,
  c : Contact,
  pair : Array[Part],
) -> Double? raise Refusal {
  match size {
    Legs(z, other) => if z == other { Some(z) } else { None }
    Throat(a) => {
      guard pair[c.faces.0.0].plane(c.faces.0.1) is Some(p) &&
        pair[c.faces.1.0].plane(c.faces.1.1) is Some(q) else {
        return None
      }
      let half = ((1.0 - dot(p.normal, q.normal)) / 2.0).max(0.0).sqrt()
      if half < 1.0e-6 {
        None
      } else {
        Some((a + face.dip()) / half)
      }
    }
  }
}

///|
/// How far a point lies from a run.
fn off_run(q : Vec3, run : (Vec3, Vec3)) -> Double {
  length(q - on_segment(q, run.0, run.1))
}

///|
/// The contact of a kind the picks name best: most of its faces and edges picked, then nearest
/// the first point picked.
fn named_best(
  found : Array[Contact],
  kind : Kind,
  picks : Array[Picked],
  first : Int32,
) -> Contact? {
  let point = first_point(picks)
  let mut best : (Int32, Double, Contact)? = None
  for c in found {
    if c.kind != kind {
      continue
    }
    let mut hits = 0
    for p in picks {
      let part = if p.part == first { 0 } else { 1 }
      if (if p.edge {
          c.edge == (part, p.index)
        } else {
          c.faces.0 == (part, p.index) || c.faces.1 == (part, p.index)
        }) {
        hits += 1
      }
    }
    let far = match point {
      Some(q) => off_run(q, c.run)
      None => 0.0
    }
    if best is None ||
      (best is Some(b) && (hits > b.0 || (hits == b.0 && far <= b.1))) {
      best = Some((hits, far, c))
    }
  }
  best.map(b => b.2)
}

///|
fn first_point(picks : Array[Picked]) -> Vec3? {
  for p in picks {
    if p.at is Some(_) {
      return p.at
    }
  }
  None
}

///|
/// How far apart two parts are, from the points along their edges.
fn distance_between(a : Part, b : Part) -> Double raise Refusal {
  let mut least = @double.infinity
  for turn in [(a, b), (b, a)] {
    for e in turn.0.edges() {
      let n = e.1.length()
      for k in 0..<n.min(EDGE_SAMPLES) {
        let p = if n <= EDGE_SAMPLES {
          e.1[k]
        } else {
          e.1[k * (n - 1) / (EDGE_SAMPLES - 1)]
        }
        least = least.min(turn.1.distance(p, 1.0e9))
      }
    }
  }
  least
}

///|
/// So many points of a curved edge are looked at.
const EDGE_SAMPLES = 9

///|
/// The widest gap a fillet may bridge, and who says so.
fn gap_limit(s : @weld.Settings, thickness : Double?) -> (Double, String) {
  let a = match s.size.get("a") {
    Some(a) => Some(a)
    None => s.size.get("z").map(z => z / SQRT_2)
  }
  if a is Some(a) &&
    s.tolerance(
      Fillet,
      Gap,
      @weld.Sizes::new(thickness.unwrap_or(@double.infinity), a~),
      D,
    )
    is Some({ refused_past: Some(most), source, .. }) {
    return (most, source)
  }
  (REACH, "AWS D1.1:2000 5.22.1, fillet weld assembly")
}

///|
fn too_far(gap : Double, limit : (Double, String)) -> Refusal {
  Refused(
    "the parts are \{fixed(gap, 1)} mm apart; a fillet weld allows at most \{fixed(limit.0, 1)} mm (\{limit.1})",
  )
}

///|
/// Straight through a plate from its largest face.
fn plate_thickness(part : Part) -> Double? raise Refusal {
  let mesh = made(() => @tess.tessellate(part.brep, Display(Normal)))
  let areas = Array::make(part.brep.faces.length(), 0.0)
  for k, t in mesh.triangles {
    let (a, b, c) = (
      mesh.positions[t.0],
      mesh.positions[t.1],
      mesh.positions[t.2],
    )
    areas[mesh.face_of_triangle[k]] += length(cross(b - a, c - a)) / 2.0
  }
  let mut widest = 0
  for f, area in areas {
    if area > areas[widest] * (1.0 + 1.0e-9) {
      widest = f
    }
  }
  let mut sum = vec3(0.0, 0.0, 0.0)
  let mut n = 0
  for e in part.edges() {
    if e.0.contains(widest) {
      for p in e.1 {
        sum = sum + p
        n += 1
      }
    }
  }
  if n == 0 {
    return None
  }
  guard part.on(widest, sum.scale(1.0 / n.to_double()), 60.0)
    is Some((p, normal)) else {
    return None
  }
  let hits = part.hits(p - normal.scale(0.05), -normal)
  hits.iter().find_first(h => h.distance > 1.0e-6).map(h => h.distance + 0.05)
}

///|
/// A fillet whose faces don't touch: along the inside corner the picks name across the gap.
/// `why`: the refusal there is without one.
fn over_gap(
  s : @weld.Settings,
  line : Array[Picked],
  order : Array[Int32],
  parts : Array[Part],
  size : Size,
  face : Face,
  one_pick : Bool,
  why : Refusal,
) -> Making raise Refusal {
  if order is [a, b] {
    let pair = [parts[a], parts[b]]
    if !one_pick && line.length() % 2 == 0 && line.all(p => !p.edge) {
      if size is Legs(z1, z2) && z1 != z2 {
        raise why
      }
      return joints_across(s, line, a, pair, size, face, why)
    }
    if one_pick {
      return across_gap(s, line, a, pair, size, face, why)
    }
  }
  if order is [first] && line.all(p => p.edge) {
    let mut gap = @double.infinity
    for i, part in parts {
      if i == first {
        continue
      }
      for p in line {
        if p.at is Some(q) {
          gap = gap.min(part.distance(q, NEIGHBOUR_REACH))
        }
      }
    }
    let limit = gap_limit(s, None)
    if gap < 1.0e300 && gap > limit.0 + GAP_SLACK {
      raise too_far(gap, limit)
    }
  }
  raise why
}

///|
/// Whether every face picked is one of the contact's, and two of them its two.
fn names_contact(c : Contact, picks : Array[Picked], first : Int32) -> Bool {
  let at = []
  for p in picks {
    if p.edge {
      continue
    }
    let one = (if p.part == first { 0 } else { 1 }, p.index)
    if c.faces.0 == one {
      at.push(0)
    } else if c.faces.1 == one {
      at.push(1)
    } else {
      return false
    }
  }
  !(at is [a, b] && a == b)
}

///|
/// Several joints across a gap, each picked by its two faces.
fn joints_across(
  s : @weld.Settings,
  line : Array[Picked],
  first : Int32,
  pair : Array[Part],
  size : Size,
  face : Face,
  why : Refusal,
) -> Making raise Refusal {
  let found = contacts(pair[0], pair[1], REACH)
  let chosen : Array[Contact] = []
  let mut legs = @double.infinity
  for i = 0; i < line.length(); i = i + 2 {
    let group = [line[i], line[i + 1]]
    guard named_best(found, InsideCorner, group, first) is Some(c) &&
      names_contact(c, group, first) else {
      raise why
    }
    if chosen.iter().any(k => k.faces == c.faces && k.run == c.run) {
      continue
    }
    guard equal_legs(size, face, c, pair) is Some(leg) else { raise why }
    legs = legs.min(leg)
    chosen.push(c)
  }
  match lay_all(s, pair, chosen, legs, face) {
    Ok((bead, notices)) => { beads: [bead], notices, }
    Err(why) => raise why.refusal()
  }
}

///|
fn across_gap(
  s : @weld.Settings,
  line : Array[Picked],
  first : Int32,
  pair : Array[Part],
  size : Size,
  face : Face,
  why : Refusal,
) -> Making raise Refusal {
  if size is Legs(z1, z2) && z1 != z2 {
    raise why
  }
  // an edge buried in the other part is looked for as deep as it lies
  let mut depth = 0.0
  for p in line {
    if p.at is Some(q) {
      let far = pair[1].distance(q, 1.0e9)
      if far > depth.max(ZONE) && pair[1].inside(q) {
        depth = far
      }
    }
  }
  let found = contacts(pair[0], pair[1], REACH.max(depth + 1.0))
  let on_picked = (c : Contact) => {
    line.all(p => {
      let part = if p.part == first { 0 } else { 1 }
      p.edge || c.faces.0 == (part, p.index) || c.faces.1 == (part, p.index)
    }) &&
    line.all(p => {
      !p.edge ||
      (match p.at {
        Some(q) => off_run(q, c.run) <= REACH + TOUCH
        None => true
      })
    })
  }
  let corner = match named_best(found, InsideCorner, line, first) {
    Some(c) if on_picked(c) => Some(c)
    _ => None
  }
  let off = (c : Contact) => {
    match first_point(line) {
      Some(q) => off_run(q, c.run)
      None => 0.0
    }
  }
  if named_best(found, Flush, line, first) is Some(flush) &&
    (corner is None || (corner is Some(c) && off(flush) + 1.0 < off(c))) {
    picks_refused(
      "the two parts are level with each other here (a flush joint), with no inside corner for a fillet: weld it as a butt weld",
    )
  }
  guard corner is Some(corner) else {
    let mut thin : Double? = None
    for part in pair {
      if plate_thickness(part) is Some(t) &&
        (thin is None || (thin is Some(least) && t < least)) {
        thin = Some(t)
      }
    }
    let gap = distance_between(pair[0], pair[1])
    let limit = gap_limit(s, thin)
    if gap > limit.0 + GAP_SLACK {
      raise too_far(gap, limit)
    }
    if gap > GAP_SLACK {
      refuse(
        "not built yet: a fillet across a gap where a face of the joint is curved (a tube standing off a plate): close the gap, or weld the faces where they touch",
      )
    }
    raise why
  }
  guard equal_legs(size, face, corner, pair) is Some(legs) else { raise why }
  let notices : Array[Notice] = []
  let mut laid = lay(s, pair, corner, legs, face, true)
  let mut used = legs
  if laid is Err(LegOff(face=side, fits=Some(fits), ..)) {
    let again = lay(s, pair, corner, fits, face, true)
    if again is Ok(_) {
      let of = if side == 0 { corner.faces.0 } else { corner.faces.1 }
      notices.push(
        LegCapped(part=pair[of.0].name, rising=side == 1, asked=legs, legs=fits),
      )
      laid = again
      used = fits
    }
  }
  if laid is Err(FaceUnfit(fit~, ..)) &&
    face is Convex(asked) &&
    fit > 0.0 &&
    fit < asked {
    notices.push(FaceHeightReduced(asked~, height=fit))
    laid = lay(s, pair, corner, used, Convex(fit), true)
  }
  match laid {
    Err(why) => raise why.refusal()
    Ok(laid) => {
      for n in laid.notices {
        notices.push(n)
      }
      notices.push(PathLength(length(corner.run.1 - corner.run.0)))
      { beads: [laid.bead], notices, }
    }
  }
}
