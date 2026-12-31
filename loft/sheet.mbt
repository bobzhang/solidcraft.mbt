// Ported from crates/kernel-solidcore/src/surfaces.rs (`loft_sheet_shaped`,
// `loft_sheet_square_ends`, `sheet_matched`, `open_sections`, `open_given`, `faced_at_section`)
// and solidcore-ops/src/sweep.rs (`skinned_sheet`): a surface lofted through open or closed
// chains of curves, its walls only.

///|
/// One section of a lofted sheet: curves end to end, open or closed. `joins` says for each
/// whether it comes from the same drawn free-form curve as the one before it (the first of a
/// closed chain as the last).
pub(all) enum SheetSection {
  /// Segments on a plane.
  Planar(
    plane~ : @values.Plane,
    segs~ : Array[@values.Seg2],
    joins~ : Array[Bool],
  )
  /// Curves in space.
  InSpace(spans~ : Array[@geom.PathSpan], joins~ : Array[Bool])
}

///|
fn SheetSection::size(self : SheetSection) -> Int32 {
  match self {
    Planar(segs~, ..) => segs.length()
    InSpace(spans~, ..) => spans.length()
  }
}

///|
fn SheetSection::closes(self : SheetSection) -> Bool {
  match self {
    Planar(segs~, ..) => chain_closes(segs)
    InSpace(spans~, ..) =>
      spans.get(0) is Some(a) &&
      spans.last() is Some(b) &&
      distance(a.start(), b.end()) <= 1.0e-6
  }
}

///|
/// The section's curves, each on [0, 1], with its segment and its number.
fn SheetSection::pieces(
  self : SheetSection,
) -> Array[SheetPiece] raise LoftError {
  let out : Array[SheetPiece] = []
  match self {
    Planar(plane~, segs~, ..) => {
      if !(plane.origin.is_finite() && plane.normal().is_finite()) {
        raise Invalid("a loft section's frame is not finite and orthonormal")
      }
      for i, x in segs {
        if i > 0 && !(dist(seg_end(segs[i - 1]), seg_start(x)) <= 1.0e-6) {
          raise Invalid("a loft section's curves do not meet end to end")
        }
        out.push({
          curve: segment_curve(plane, x, false),
          drawn: Some((plane, x)),
          number: i,
        })
      }
    }
    InSpace(spans~, ..) =>
      for i, s in spans {
        out.push({ curve: span_curve(s), drawn: None, number: i, })
      }
  }
  out
}

///|
/// One curve of an open section, its segment where it is drawn on a plane.
priv struct SheetPiece {
  curve : SectionCurve
  drawn : (@values.Plane, @values.Seg2)?
  number : Int32
}

///|
fn SheetPiece::halves(
  self : SheetPiece,
) -> (SheetPiece, SheetPiece) raise LoftError {
  match self.drawn {
    Some((plane, x)) => {
      guard seg_split(x, 0.5) is Some((a, b)) else {
        raise Failed("a loft section's curve does not halve")
      }
      let of = (s : @values.Seg2) => {
        ..self,
        curve: segment_curve(plane, s, false),
        drawn: Some((plane, s)),
      }
      (of(a), of(b))
    }
    None => {
      let one : Skin = {
        u_degree: 1,
        v_degree: self.curve.degree,
        u_knots: [0.0, 0.0],
        v_knots: self.curve.knots,
        rows: [self.curve.points],
      }
      let (a, b) = one.split_v(0.5)
      let of = (s : Skin) => {
        let c : SectionCurve = {
          degree: s.v_degree,
          knots: s.v_knots,
          points: at(s.rows, 0),
        }
        { ..self, curve: normalized(c), }
      }
      (of(a), of(b))
    }
  }
}

///|
fn SheetPiece::turned(self : SheetPiece) -> SheetPiece raise LoftError {
  match self.drawn {
    Some((plane, x)) => {
      let x = seg_reversed(x)
      {
        ..self,
        curve: segment_curve(plane, x, false),
        drawn: Some((plane, x)),
      }
    }
    None => { ..self, curve: self.curve.reversed(), }
  }
}

///|
fn SheetPiece::length(self : SheetPiece) -> Double raise LoftError {
  if self.drawn is Some((_, x)) {
    return seg_length(x)
  }
  let c = to_curve_n(self.curve)
  let mut length = 0.0
  for i in 1..<c.knots.length() {
    let a = c.knots[i - 1]
    let b = c.knots[i]
    if b > a {
      for x in @nurbs.gauss_8 {
        let half = 0.5 * (b - a)
        let (h, d) = curve_value(c, 0.5 * (a + b) + half * x.0)
        let p = space_point(h)
        length = length +
          x.1 *
          half *
          (v3(d[0], d[1], d[2]) - p.scale(d[3])).scale(1.0 / h[3]).len()
      }
    }
  }
  length
}

///|
/// A curve of a path on [0, 1] (`path_seg_nurbs`).
fn span_curve(s : @geom.PathSpan) -> SectionCurve raise LoftError {
  match s {
    Line(a~, b~) => {
      if !(a.is_finite() && b.is_finite() && distance(a, b) > 0.0) {
        raise Invalid("a loft section line has no length or is not finite")
      }
      {
        degree: 1,
        knots: [0.0, 0.0, 1.0, 1.0],
        points: [hp(a.x, a.y, a.z, 1.0), hp(b.x, b.y, b.z, 1.0)],
      }
    }
    Arc(a~, center~, axis~, angle~) => {
      guard @geom.vector_unit(a - center) is Some(x) &&
        @geom.vector_unit(axis) is Some(k) else {
        raise Invalid("a loft section arc has no radius or no axis")
      }
      let plane : @values.Plane = { origin: center, x, y: k.cross(x), }
      segment_curve(
        plane,
        Arc(
          center=v2(0.0, 0.0),
          radius=distance(a, center),
          start=0.0,
          sweep=angle,
        ),
        false,
      )
    }
    Curve(plane~, seg~) => segment_curve(plane, seg, false)
    Bezier(b) => {
      let p = b.degree()
      let c : SectionCurve = {
        degree: p,
        knots: Array::makei(2 * p + 2, i => if i <= p { 0.0 } else { 1.0 }),
        points: b.ctrl().to_owned(),
      }
      if !c.points.iter().all(h => h_finite(h) && h.w > 0.0) {
        raise Invalid("a loft section Bézier is not valid")
      }
      c
    }
  }
}

///|
/// A lofted sheet: an open body, and for each of its faces, by its number, the segments of each
/// section it runs over.
pub(all) struct Sheet {
  brep : @brep.Brep
  segments : Array[Array[Array[Int32]]]
}

///|
/// The most segments of one section of a sheet.
const MAX_SHEET_SEGS : Int32 = 4096

///|
/// Whether a chain's ends meet.
pub fn chain_closes(segs : Array[@values.Seg2]) -> Bool {
  segs.get(0) is Some(a) &&
  segs.last() is Some(b) &&
  dist(seg_start(a), seg_end(b)) <= 1.0e-6
}

///|
/// Whether a chain has a plane of its own, not all of it on one line: what an end needs to be
/// square to.
pub fn chain_spans_plane(segs : Array[@values.Seg2]) -> Bool {
  let points : Array[@values.Vec2] = []
  for s in segs {
    guard s is Line(a~, b~) else { return true }
    points.push(a)
    points.push(b)
  }
  guard points.get(0) is Some(a) else { return false }
  let mut far = a
  for p in points {
    if dist(p, a) > dist(far, a) {
      far = p
    }
  }
  let size = dist(far, a)
  guard unit2(v2(far.x - a.x, far.y - a.y)) is Some(d) else { return false }
  points
  .iter()
  .any(p => cross2(v2(p.x - a.x, p.y - a.y), d).abs() > 1.0e-9 * size)
}

///|
/// The sections checked: whether they are all closed.
fn sheet_sections(sections : Array[SheetSection]) -> Bool raise LoftError {
  if sections.length() < 2 || sections.length() > 50 {
    raise Invalid("a loft needs 2…50 sections")
  }
  let mut closed = 0
  for s in sections {
    if s.size() == 0 || s.size() > MAX_SHEET_SEGS {
      raise Invalid("a loft section has no curves, or too many")
    }
    if s.closes() {
      closed = closed + 1
    }
  }
  if closed != 0 && closed != sections.length() {
    raise Invalid("the loft sections must be all open or all closed")
  }
  closed != 0
}

///|
/// The surface lofted through `sections`, in order: ruled between two of them, smooth through
/// more, with no caps. Closed sections are matched as `loft` matches them; open ones are cut to
/// the same number of runs (longest first), each turned to run the way the one before it does.
///
/// `continuity` says how smoothly the sheet meets the straight extrusions of its first and last
/// sections, and `crown` (-0.9 to 3) how much further than plainly it runs on along one before it
/// turns. With `faced` the walls face the side an extrusion of the first section would: out of a
/// closed one, and along an open one's direction crossed with its plane's normal; without, along
/// the skin's own normal, as after a first section in space. `measured` is `loft`'s.
///
/// Open sections with both ends free follow three or more guide `rails` (polylines,
/// `rail_through`; the faces then have no segments), `leaning` as lofts saved before that was
/// mended. Any other loft along rails is `Unsupported`.
pub fn loft_sheet(
  sections : Array[SheetSection],
  measured~ : Bool = false,
  continuity~ : (Continuity, Continuity) = (G0, G0),
  crown~ : (Double, Double) = (0.0, 0.0),
  leave~ : (Leave, Leave) = (Leave::default(), Leave::default()),
  faced~ : Bool = true,
  rails~ : Array[Array[@values.Vec3]] = [],
  leaning~ : Bool = false,
  by_curve~ : Bool = false,
) -> Sheet raise LoftError {
  let closed = sheet_sections(sections)
  if !(continuity is (G0, G0)) {
    for c in [crown.0, crown.1] {
      if !(c >= -0.9 && c <= 3.0) {
        raise Invalid("a surface loft's crown must be within -0.9 and 3")
      }
    }
  }
  // each section as the skin takes it, and which side of the first one is out
  let (through, first, reversed) = if closed {
    closed_through(sections, !by_curve)
  } else {
    open_through(sections, !by_curve)
  }
  let ends = Ends::of(continuity, leave, reversed)
  if !rails.is_empty() {
    if rails.length() > 16 {
      raise Invalid("a loft takes 1…16 guide rails")
    }
    if closed || !(ends is Free) || rails.length() < 3 {
      raise Unsupported(
        "a surface loft along guide rails other than one of open sections along three or more",
      )
    }
    let drawn = sections.mapi((s, x) => {
      match x {
        Planar(plane~, ..) => Some((through[s].origin, plane.normal()))
        InSpace(..) => None
      }
    })
    let (rows, skin) = open_rail_skin(through, drawn, rails, leaning, measured)
    return open_walls(rows, skin, None)
  }
  let layer : Array[SectionCurve] = []
  for s in through {
    layer.push(joined_runs(at(s.loops, 0)))
  }
  let planes = through.map(s => (s.origin, s.normal))
  let tol = 2.0 * BODY_TOL
  let degree = loft_degree(sections.length())
  // only closed sections have planes of their own to the plain skin
  let slab = if closed { planes } else { [] }
  let skin = match ends {
    Free => {
      let (skins, _) = unconditioned(
        [layer],
        degree,
        slab,
        tol,
        measured,
        chord_ends=true,
      )
      at(skins, 0)
    }
    Square(a, b) => {
      let weights = if reversed {
        (1.0 + crown.1, 1.0 + crown.0)
      } else {
        (1.0 + crown.0, 1.0 + crown.1)
      }
      at(square_skins([layer], planes, (a, b), tol, measured, weights~), 0)
    }
    Leaving(a, b) => {
      if !closed {
        raise Unsupported(
          "an end angle or strength on a surface loft of open sections",
        )
      }
      at(leaving_skins([layer], (a, b), tol, measured, slab, degree), 0)
    }
  }
  let sheet = open_walls(
    through,
    skin.refined(),
    if faced {
      first
    } else {
      None
    },
    by_curve~,
  )
  if reversed {
    { ..sheet, segments: sheet.segments.map(s => s.rev()), }
  } else {
    sheet
  }
}

///|
/// The matched sections, the normal of the first one on the side its curves run
/// counter-clockwise about, and whether they are the given ones' reverse.
fn closed_through(
  sections : Array[SheetSection],
  smoothed : Bool,
) -> (Array[Section], @values.Vec3?, Bool) raise LoftError {
  let profiles : Array[Profile] = []
  for s in sections {
    guard s is Planar(plane~, segs~, joins~) else {
      raise Unsupported("a surface loft through closed curves in space")
    }
    profiles.push(
      Profile::new(plane, { outer: { segs, }, holes: [], }, joins=[joins]),
    )
  }
  let (planes, matched, reversed) = matched_loops(profiles)
  let matched = at(matched, 0)
  let runs = section_runs(planes, matched, smoothed~, rails=true)
  let through = planes.mapi((s, plane) => {
    let l = runs[s]
    let n = l.length()
    (
      {
        origin: plane.to_world(loop_centroid(matched[s].segs)),
        normal: winding_normal(plane, matched[s].segs),
        // a planar face's loop begins with the last of the curves it was given
        loops: [Array::makei(n, i => l[(i + n - 1) % n])],
      } : Section)
  })
  (through, Some(at(through, 0).normal), reversed)
}

///|
/// The open sections as runs that pair, each turned to run the way the one before it does; the
/// first one's normal, where it has a plane; and `false`: they are in the given order.
fn open_through(
  sections : Array[SheetSection],
  smoothed : Bool,
) -> (Array[Section], @values.Vec3?, Bool) raise LoftError {
  let mut most = 0
  for s in sections {
    if s.size() > most {
      most = s.size()
    }
  }
  let joins = sections.map(s => {
    let given = match s {
      Planar(joins~, ..) | InSpace(joins~, ..) => joins
    }
    Array::makei(s.size(), i => i > 0 && given.get(i).unwrap_or(false))
  })
  // Where no piece joins another every piece is a run: a section with fewer is halved here, the
  // last longest piece first, before it is turned round.
  let pieces_are_runs = joins.iter().all(j => !j.contains(true))
  let numbers : Array[Array[Int32]] = []
  let given : Array[RunSection] = []
  let mut before : (@values.Vec3, @values.Vec3)? = None
  for k, section in sections {
    let mut pieces = section.pieces()
    let mut joined = joins[k]
    if pieces_are_runs && pieces.length() < most {
      while pieces.length() < most {
        let mut best = 0
        let mut longest = 0.0
        for i, x in pieces {
          let l = x.length()
          if i == 0 || total_cmp(l, longest) >= 0 {
            best = i
            longest = l
          }
        }
        let (a, b) = pieces[best].halves()
        pieces = [..pieces[:best], a, b, ..pieces[best + 1:]]
      }
      joined = Array::make(pieces.length(), false)
    }
    let ends = () => {
      (
        at(pieces, 0).curve.first(),
        at(pieces, pieces.length() - 1).curve.last(),
      )
    }
    if before is Some((ps, pe)) {
      let (s, e) = ends()
      if distance(s, ps) + distance(e, pe) > distance(s, pe) + distance(e, ps) {
        let back : Array[SheetPiece] = []
        for x in pieces.rev() {
          back.push(x.turned())
        }
        pieces = back
        let was = joined
        let n = was.length()
        joined = Array::makei(n, i => i > 0 && was[n - i])
      }
    }
    before = Some(ends())
    given.push({ pieces: pieces.map(x => x.curve), joins: joined, })
    numbers.push(pieces.map(x => x.number))
  }
  let runs = loft_runs(given, false, smoothed)
  let normal = (k : Int32) => {
    match sections[k] {
      Planar(plane~, ..) => Some(plane.normal())
      InSpace(..) => None
    }
  }
  let through : Array[Section] = []
  for s, row in runs {
    through.push({
      origin: length_centroid(row.map(r => to_curve_n(r.curve))),
      normal: normal(s).unwrap_or(v3(0.0, 0.0, 0.0)),
      loops: [
        row.map(r => {
          let own : Array[Int32] = []
          for i in r.pieces {
            if !own.contains(numbers[s][i]) {
              own.push(numbers[s][i])
            }
          }
          own.sort()
          { curve: r.curve, numbers: own, }
        }),
      ],
    })
  }
  (through, normal(0), false)
}

///|
/// The skin's faces, sewn along their seams. With `up`, the first section's normal, each faces
/// the side of that section's direction crossed with it.
fn open_walls(
  sections : Array[Section],
  skin : Skin,
  up : @values.Vec3?,
  by_curve~ : Bool = false,
) -> Sheet raise LoftError {
  let corners : Array[Double] = []
  let seams : Array[Double] = []
  for s in sections {
    let runs = at(s.loops, 0)
    let mut v = 0.0
    for i in 1..<runs.length() {
      let k = runs[i - 1].curve.knots
      v = v + k[k.length() - 1] - k[0]
      if by_curve && !seams.contains(v) {
        seams.push(v)
      }
      if runs[i - 1].curve.is_straight() &&
        runs[i].curve.is_straight() &&
        !corners.contains(v) {
        corners.push(v)
      }
    }
  }
  let pieces = skin.pieces(corners, seams~)
  refuse_crossing_walls(pieces)
  let work = Work::new()
  let outward : Array[Bool] = []
  for piece in pieces {
    let lo = at(piece.v_knots, 0)
    let hi = at(piece.v_knots, piece.v_knots.length() - 1)
    if in_line(piece.points()) {
      raise Unsupported("a surface loft with a wall of no width")
    }
    work.add_wall(
      piece,
      Side(loop_=0, segments=segments_over(sections, 0, lo, hi)),
    )
    outward.push(
      match up {
        None => true
        Some(up) => piece.faces_out(up)
      },
    )
  }
  if outward.contains(true) && outward.contains(false) {
    raise Unsupported("a surface loft whose walls face both sides")
  }
  for i, x in outward {
    work.faces[i].outward = x
  }
  work.glue_vertices()
  ignore(work.glue_edges())
  work.flatten()
  let made = work.record(Array::makei(work.faces.length(), i => i), sheet=true)
  {
    brep: made.brep,
    segments: made.origins.map(o => {
      match o {
        Side(segments~, ..) => segments
        _ => []
      }
    }),
  }
}

///|
/// Whether the skin's normal is on the side of its first curve's direction crossed with `up`,
/// in the middle of that curve.
fn Skin::faces_out(self : Skin, up : @values.Vec3) -> Bool raise LoftError {
  let surface = @nurbs.NurbsSurface::from_homogeneous(
    (self.u_degree, self.v_degree),
    (self.u_knots, self.v_knots),
    self.transposed().rows.flatten(),
  ) catch {
    _ => raise Failed("the skin of a surface loft")
  }
  let ((u0, _), (v0, v1)) = surface.domain()
  guard surface.derivs((u0, 0.5 * (v0 + v1))) is Some((_, du, dv)) else {
    raise Failed("the skin of a surface loft")
  }
  du.cross(dv).dot(dv.cross(up)) >= 0.0
}
