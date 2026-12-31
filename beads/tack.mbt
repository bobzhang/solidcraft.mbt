// Tack welds: the short welds that hold parts in place, laid along a joint. Each is a dome lying in
// the joint's corner: an ellipsoid as long as the tack, with the parts taken away. Ported from
// `crates/feature-weld/src/weld_tack.rs`.

///|
/// How far a tack reaches across the joint, whatever its length: the legs of a fillet 3 mm thick.
const TACK_RADIUS = 4.242640687119286

///|
/// The most tacks one weld makes.
const MOST_TACKS = 10000

///|
/// How far from square to the joint (the cosine) a face's normal may be for a turned dome.
const TURNED_SQUARE = 1.0e-9

///|
/// A piece of a joint's path.
priv enum PathPiece {
  Straight(Vec3, Vec3)
  /// Round `centre` in the directions `x` and `y`, from an angle to another.
  Round(
    centre~ : Vec3,
    x~ : Vec3,
    y~ : Vec3,
    radius~ : Double,
    from~ : Double,
    to~ : Double,
  )
  Free
}

///|
/// The joint tacks hold: its path, and the two faces it joins.
priv struct TackJoint {
  path : Array[PathPiece]
  faces : ((Part, Int32), (Part, Int32))
}

///|
/// Where the tacks go along the joint, each `length` long.
priv enum TackPlacement {
  /// Every `pitch`, start to start, the first at the joint's start.
  Pitch(length~ : Double, pitch~ : Double)
  /// So many from end to end; one alone in the middle.
  Count(count~ : Int32, length~ : Double)
  /// One at the joint's nearest place to each point.
  Points(length~ : Double, points~ : Array[Vec3])
}

///|
/// Something about a tack to tell.
priv enum TackNote {
  Cut(Double)
  Overlapping
  Moved(Double)
  Bridged(Double)
}

///|
priv struct Tacks {
  bodies : Array[Part]
  notes : Array[(Int32, TackNote)]
}

///|
fn TackPlacement::length(self : TackPlacement) -> Double {
  match self {
    Pitch(length~, ..) | Count(length~, ..) | Points(length~, ..) => length
  }
}

///|
fn PathPiece::length(self : PathPiece) -> Double {
  match self {
    Straight(a, b) => length(b - a)
    Round(radius~, from~, to~, ..) => radius * (to - from)
    Free => 0.0
  }
}

///|
/// The point `k` along the piece and the way it runs there.
fn PathPiece::at(self : PathPiece, k : Double) -> (Vec3, Vec3) {
  match self {
    Straight(a, b) => {
      let t = (b - a).scale(1.0 / length(b - a))
      (a + t.scale(k), t)
    }
    Round(centre~, x~, y~, radius~, from~, ..) => {
      let turn = from + k / radius
      let (c, s) = (@det.cos(turn), @det.sin(turn))
      (
        centre + (x.scale(c) + y.scale(s)).scale(radius),
        y.scale(c) - x.scale(s),
      )
    }
    Free => (vec3(0.0, 0.0, 0.0), vec3(1.0, 0.0, 0.0))
  }
}

///|
/// How far along the piece its place nearest `p` is.
fn PathPiece::nearest(self : PathPiece, p : Vec3) -> Double {
  match self {
    Straight(a, b) => {
      let l = length(b - a)
      (dot(p - a, b - a) / l).clamp(min=0.0, max=l)
    }
    Round(centre~, x~, y~, radius~, from~, to~) => {
      let v = p - centre
      let (a, b) = (dot(v, x), dot(v, y))
      // a point on the axis is as near every point of it
      let turned = if @det.hypot(a, b) <= 1.0e-12 {
        0.0
      } else {
        let t = @det.atan2(b, a) - from
        t - 2.0 * PI * (t / (2.0 * PI)).floor()
      }
      let sweep = to - from
      radius *
      (if turned <= sweep {
        turned
      } else if turned - sweep < 2.0 * PI - turned {
        sweep
      } else {
        0.0
      })
    }
    Free => 0.0
  }
}

///|
/// The path laid out: each piece with where it starts along the path and its length.
priv struct TackPath {
  pieces : Array[(Double, PathPiece, Double)]
  length : Double
}

///|
fn TackPath::new(path : Array[PathPiece]) -> TackPath raise Refusal {
  if path.is_empty() {
    refuse("a tack joint with no path")
  }
  let pieces = []
  let mut along = 0.0
  for i, piece in path {
    if piece is Free {
      refuse(
        "piece \{i} of the joint is a free-form curve: tacks along it are not built yet",
      )
    }
    let l = piece.length()
    if !l.is_finite() || l < ZONE {
      refuse("a joint piece of no length, or not finite")
    }
    pieces.push((along, piece, l))
    along += l
  }
  for i in 1..<pieces.length() {
    let (_, before, l) = pieces[i - 1]
    if length(before.at(l).0 - pieces[i].1.at(0.0).0) > ZONE {
      refuse("joint pieces that do not meet end to end")
    }
  }
  { pieces, length: along, }
}

///|
fn TackPath::closed(self : TackPath) -> Bool {
  let (_, last, l) = self.pieces[self.pieces.length() - 1]
  length(self.pieces[0].1.at(0.0).0 - last.at(l).0) <= ZONE
}

///|
fn TackPath::at(self : TackPath, s : Double) -> (Vec3, Vec3) {
  let mut on = 0
  for i, piece in self.pieces {
    if piece.0 <= s {
      on = i
    }
  }
  let (start, piece, l) = self.pieces[on]
  piece.at((s - start).clamp(min=0.0, max=l))
}

///|
/// How far along the path its place nearest `p` is, and how far from `p`.
fn TackPath::nearest(self : TackPath, p : Vec3) -> (Double, Double) {
  let mut best = (0.0, @double.infinity)
  for one in self.pieces {
    let k = one.1.nearest(p)
    let d = length(p - self.at(one.0 + k).0)
    if d < best.1 {
      best = (one.0 + k, d)
    }
  }
  best
}

///|
/// Where the tacks start and end along a path so long, and what there is to tell.
fn tack_spans(
  long : Double,
  placement : TackPlacement,
) -> (Array[(Double, Double)], Array[(Int32, TackNote)]) raise Refusal {
  let l = placement.length()
  if !(long.is_finite() && long > 0.0 && l.is_finite() && l > 0.0) {
    refuse("a tack or joint length that is not finite and positive")
  }
  let starts = match placement {
    Pitch(pitch~, ..) => {
      if !(pitch.is_finite() && pitch > 0.0) {
        refuse("a tack pitch that is not finite and positive")
      }
      // a hair under a whole pitch still fits its tack
      let n = ((long - l).max(0.0) / pitch + 1.0e-9).floor() + 1.0
      if n > MOST_TACKS.to_double() {
        refuse("a tack pitch so small that the joint has too many tacks")
      }
      Array::makei(n.to_int(), i => i.to_double() * pitch)
    }
    Count(count~, ..) => {
      if count <= 0 || count > MOST_TACKS {
        refuse("a tack count of none, or more than the most tacks")
      }
      if count == 1 {
        [(long - l) / 2.0]
      } else {
        let pitch = (long - l) / (count - 1).to_double()
        Array::makei(count, i => i.to_double() * pitch)
      }
    }
    Points(..) => refuse("tacks at points are placed by tack_weld")
  }
  spans_within(long, starts.map(s => (s, s + l)))
}

///|
/// The spans cut to the path's ends, in their order; one left with no length is dropped.
fn spans_within(
  long : Double,
  spans : Array[(Double, Double)],
) -> (Array[(Double, Double)], Array[(Int32, TackNote)]) {
  let notes = []
  let out = []
  for span in spans {
    let (a, b) = (span.0.max(0.0), span.1.min(long))
    if b <= a {
      continue
    }
    if a != span.0 || b != span.1 {
      notes.push((out.length(), Cut(b - a)))
    }
    out.push((a, b))
  }
  let order = Array::makei(out.length(), i => i)
  order.sort_by((i, j) => {
    let by = out[i].0.compare(out[j].0)
    if by == 0 {
      i.compare(j)
    } else {
      by
    }
  })
  let mut farthest = @double.neg_infinity
  for k, i in order {
    let (a, b) = out[i]
    if a < farthest || (k + 1 < order.length() && out[order[k + 1]].0 < b) {
      notes.push((i, Overlapping))
    }
    farthest = farthest.max(b)
  }
  (out, notes)
}

///|
/// The tacks along a joint; the parts stay as they are.
fn tack_weld(
  joint : TackJoint,
  placement : TackPlacement,
) -> Tacks raise Refusal {
  let path = TackPath::new(joint.path)
  let l = placement.length()
  let good = l.is_finite() && l > 0.0
  let (spans, notes) = match placement {
    Points(points~, ..) => {
      if points.is_empty() || points.length() > MOST_TACKS || !good {
        refuse(
          "tacks at no points or too many, or a tack length that is not finite and positive",
        )
      }
      let moved = []
      let spans = []
      for i, p in points {
        if !(p.x.is_finite() && p.y.is_finite() && p.z.is_finite()) {
          refuse("a tack point that is not finite")
        }
        let (s, far) = path.nearest(p)
        if far > l {
          refuse(
            "point \{i} lies \{shown(far)} from the joint, farther than a tack is long; pick it nearer the joint",
          )
        }
        if far > ZONE {
          moved.push((i, Moved(far)))
        }
        spans.push((s - l / 2.0, s + l / 2.0))
      }
      let (spans, notes) = spans_within(path.length, spans)
      notes.append(moved)
      (spans, notes)
    }
    // a ring has no ends: the tacks are spread evenly round it
    Count(count~, ..) if path.closed() => {
      if count <= 0 || count > MOST_TACKS || !good {
        refuse(
          "a tack count of none or more than the most tacks, or a tack length that is not finite and positive",
        )
      }
      let pitch = path.length / count.to_double()
      spans_within(
        path.length,
        Array::makei(count, i => {
          (i.to_double() * pitch, i.to_double() * pitch + l)
        }),
      )
    }
    _ => tack_spans(path.length, placement)
  }
  let bodies = []
  for i, span in spans {
    let (at, along) = path.at((span.0 + span.1) / 2.0)
    let (body, gap) = tack_dome(joint, i, at, along, span.1 - span.0, true)
    if gap > ZONE {
      notes.push((i, Bridged(gap)))
    }
    bodies.push(body)
  }
  let by_tack = []
  for
    i in 0..<bodies
    .length()
    .max(
      match placement {
        Points(points~, ..) => points.length()
        _ => 0
      },
    ) {
    for note in notes {
      if note.0 == i {
        by_tack.push(note)
      }
    }
  }
  { bodies, notes: by_tack, }
}

///|
/// How many turns the nearest points of two faces in a section are looked for.
const SECTION_TURNS = 4096

///|
/// How many steps bring a face's point back into the section.
const SECTION_STEPS = 8

///|
/// The nearest points of two faces in the plane through `origin` square to the unit `along`.
fn nearest_in_section(
  faces : ((Part, Int32), (Part, Int32)),
  origin : Vec3,
  along : Vec3,
  tack : Int32,
) -> (Vec3, Vec3) raise Refusal {
  let off_section = () => {
    refuse(
      "at tack \{tack} a face of the joint does not reach the joint's cross-section there",
    )
  }
  let nearest = (on : (Part, Int32), p : Vec3) => {
    match on.0.nearest(on.1, p, 1.0e9) {
      Some(q) => q
      None => refuse("at tack \{tack} a face of the joint has no normal there")
    }
  }
  let in_plane = (on : (Part, Int32), p : Vec3) => {
    let mut foot = nearest(on, p)
    for turn in 0..<=SECTION_STEPS {
      let off = dot(foot - origin, along)
      if off.abs() <= ZONE {
        return foot
      }
      if turn == SECTION_STEPS {
        break
      }
      let n = on.0.normal(on.1, foot)
      let laid = along - n.scale(dot(along, n))
      let rate = dot(along, laid)
      if rate <= ZONE {
        // the face runs alongside the section
        return off_section()
      }
      foot = nearest(on, foot - laid.scale(off / rate))
    }
    off_section()
  }
  let unsettled = () => {
    refuse(
      "at tack \{tack} the gap between the joint's faces could not be measured",
    )
  }
  let mut a = in_plane(faces.0, origin)
  let mut b = in_plane(faces.1, origin)
  let mut before : Double? = None
  let mut earlier : Double? = None
  for turn in 0..<SECTION_TURNS {
    let to = in_plane(faces.1, a)
    let from = in_plane(faces.0, to)
    let moved = length(a - from).max(length(b - to))
    a = from
    b = to
    let size = [a.x, a.y, a.z, b.x, b.y, b.z].fold(init=1.0, (m, v) => {
      m.max(v.abs())
    })
    if moved <= 64.0 * 2.220446049250313e-16 * size {
      return (a, b)
    }
    if before is Some(last) {
      let rate = moved / last
      // settled by the slower of the last two rates
      if earlier is Some(first) {
        let slower = rate.max(last / first)
        if slower < 1.0 && moved * slower <= ZONE * (1.0 - slower) {
          return (a, b)
        }
      }
      let left = (SECTION_TURNS - turn).to_double()
      if rate >= 1.0 ||
        @det.ln(ZONE * (1.0 - rate) / (moved * rate)) / @det.ln(rate) >
        2.0 * left {
        return unsettled()
      }
    }
    if turn > 0 {
      earlier = before
      before = Some(moved)
    }
  }
  unsettled()
}

///|
/// The dome turned about the line `along` through `at` from the plane whose normal is `up`, over
/// so many radians towards `into`: `half` long either way, `TACK_RADIUS` across.
fn turned_dome(
  at : Vec3,
  along : Vec3,
  up : Vec3,
  into : Vec3,
  half : Double,
  angle : Double,
  one_face : Bool,
) -> Part raise Refusal {
  let y = cross(along, up)
  let y = y.scale((if dot(y, into) >= 0.0 { 1.0 } else { -1.0 }) / length(y))
  let x = if dot(cross(along, y), up) >= 0.0 { along } else { -along }
  let r = TACK_RADIUS
  let w = SQRT_2 / 2.0
  let v = (x : Double, y : Double) => @values.Vec2::{ x, y, }
  let segs : Array[Seg2] = [
    Conic(a=v(half, 0.0), apex=v(half, r), b=v(0.0, r), w~),
    Conic(a=v(0.0, r), apex=v(-half, r), b=v(-half, 0.0), w~),
    Line(a=v(-half, 0.0), b=v(half, 0.0)),
  ]
  Part::new(
    "",
    made(() => {
      @primitives.revolve_region(
        { origin: at, x, y, },
        { outer: { segs, }, holes: [], },
        v(0.0, 0.0),
        v(1.0, 0.0),
        angle,
        one_curve=(_, _) => one_face,
      ).brep
    }),
  )
}

///|
/// The corners of `section` on the side of the line through `on` that `normal` points to.
fn cut_section(section : Array[Vec2], normal : Vec2, on : Vec2) -> Array[Vec2] {
  let height = (q : Vec2) => dot2(normal, q - on)
  let out = []
  for k, a in section {
    let b = section[(k + 1) % section.length()]
    let (ha, hb) = (height(a), height(b))
    if ha >= 0.0 {
      out.push(a)
    }
    if (ha > 0.0 && hb < 0.0) || (ha < 0.0 && hb > 0.0) {
      out.push(a + (b - a).scale(ha / (ha - hb)))
    }
  }
  out
}

///|
/// Whether the part lies behind the plane through `on` with the normal `n`: its box does, or, all
/// its faces flat, its corners do.
fn Part::behind(self : Part, on : Vec3, n : Vec3) -> Bool raise Refusal {
  let (lo, hi) = self.bounds()
  let far = vec3(
    if n.x >= 0.0 {
      hi.x
    } else {
      lo.x
    },
    if n.y >= 0.0 {
      hi.y
    } else {
      lo.y
    },
    if n.z >= 0.0 {
      hi.z
    } else {
      lo.z
    },
  )
  if dot(far - on, n) <= ZONE {
    return true
  }
  for f in 0..<self.brep.faces.length() {
    if !self.flat(f) {
      return false
    }
  }
  !self.brep.vertices.is_empty() &&
  self.brep.vertices.all(v => dot(v.point - on, n) <= ZONE)
}

///|
fn[T] buried(tack : Int32) -> T raise Refusal {
  refuse("tack \{tack} lies wholly inside the parts")
}

///|
/// A tack `long` at `at` on the joint, which runs `along` there, and the gap it bridges. Unless
/// `quick` the dome of two flat faces is cut out of the whole ellipsoid too.
fn tack_dome(
  joint : TackJoint,
  tack : Int32,
  at : Vec3,
  along : Vec3,
  long : Double,
  quick : Bool,
) -> (Part, Double) raise Refusal {
  let sides = [joint.faces.0, joint.faces.1]
  let r = TACK_RADIUS
  let gap_refused = (gap : Double) => {
    refuse(
      "at tack \{tack + 1} the parts stand \{fixed(gap, 2)} mm apart (negative: one reaches into the other); a tack bridges at most \{fixed(r, 2)} mm: close the gap",
    )
  }
  for one in sides {
    let (part, face) = one
    guard part.nearest(face, at, 1.0e9) is Some(near) else {
      refuse("at tack \{tack} a face of the joint has no normal there")
    }
    if dot(at - near, part.normal(face, near)) < -ZONE {
      gap_refused(-length(at - near))
    }
  }
  let (fa, fb) = nearest_in_section(joint.faces, at, along, tack)
  let feet = [fa, fb]
  let gap = length(fa - fb)
  if gap > r {
    gap_refused(gap)
  }
  let normals = [
    sides[0].0.normal(sides[0].1, fa),
    sides[1].0.normal(sides[1].1, fb),
  ]
  let p = (fa + fb).scale(0.5)
  // out of both faces, into the corner between them
  let into = match across(normals[0] + normals[1], along) {
    Some(into) => into
    None =>
      match across(vec3(1.0, 0.0, 0.0), along) {
        Some(any) if along.x.abs() < 0.9 => any
        _ => across(vec3(0.0, 1.0, 0.0), along).unwrap_or(normals[0])
      }
  }
  let side = cross(into, along)
  let flat = [sides[0].0.flat(sides[0].1), sides[1].0.flat(sides[1].1)]
  let along_joint = (k : Int32) => {
    flat[k] && dot(normals[k], along).abs() <= TURNED_SQUARE
  }
  let half = long / 2.0
  let holds = (k : Int32, tol : Double) => {
    along_joint(k) && dot(p - feet[k], normals[k]).abs() <= tol
  }
  let opening = PI -
    @det.acos(dot(normals[0], normals[1]).clamp(min=-1.0, max=1.0))
  let mut body = if quick &&
    holds(0, ZONE) &&
    holds(1, ZONE) &&
    opening > TURNED_SQUARE {
    turned_dome(p, along, normals[0], normals[1], half, opening, false)
  } else {
    // from a plane through the dome's middle half of it is turned
    let mut from : Int32? = None
    for k in 0..<2 {
      if quick && from is None && holds(k, 1.0e-9) {
        from = Some(k)
      }
    }
    let whole = match from {
      Some(k) => turned_dome(p, along, normals[k], into, half, PI, true)
      None => turned_dome(p, along, into, side, half, 2.0 * PI, true)
    }
    if along_joint(0) && along_joint(1) {
      let reach = 2.0 * r
      let flat2 = (v : Vec3) => @values.Vec2::{
        x: dot(v, into),
        y: dot(v, side),
      }
      let mut section : Array[Vec2] = [
        { x: -reach, y: -reach, },
        { x: reach, y: -reach, },
        { x: reach, y: reach, },
        { x: -reach, y: reach, },
      ]
      for k in 0..<2 {
        if from is Some(on) && on == k {
          continue
        }
        section = cut_section(section, flat2(normals[k]), flat2(feet[k] - p))
      }
      if section.length() < 3 {
        buried(tack)
      }
      let prism = extruded(
        { origin: p, x: into, y: side, },
        { outer: @values.Loop2::polygon(section), holes: [], },
        -long,
        long,
      )
      match combined(whole, prism, Intersection) {
        Some(cut) => cut
        None => buried(tack)
      }
    } else {
      let mut cut = whole
      for k in 0..<2 {
        if !flat[k] || (from is Some(on) && on == k) {
          continue
        }
        cut = match kept(cut, (feet[k], normals[k])) {
          Some(cut) => cut
          None => buried(tack)
        }
      }
      cut
    }
  }
  let one_part = physical_equal(sides[0].0, sides[1].0)
  for k, one in sides {
    let part = one.0
    if k == 1 && one_part {
      break
    }
    let mut clear = false
    for j in 0..<2 {
      if flat[j] &&
        physical_equal(sides[j].0, part) &&
        part.behind(feet[j], normals[j]) {
        clear = true
      }
    }
    if clear {
      continue
    }
    body = match combined(body, part, Difference) {
      Some(cut) => cut
      None => buried(tack)
    }
  }
  let lumps = made_lumps(body)
  if lumps.length() > 1 {
    // the piece in the corner, not one through a thin wall
    let corner = p + into.scale(r / 2.0)
    guard lumps.iter().find_first(l => l.inside(corner)) is Some(one) else {
      buried(tack)
    }
    body = one
  }
  (body, gap)
}
