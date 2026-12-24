// An Endplate Connector's plate, in its own coordinates: its outline and holes, how a member's end
// is cut and which ends fit one type, and the checks of a type. Ported from
// `crates/doc/src/end_plate.rs`; the solids and the bodies are `build`'s (`frame_end_plate_step.mbt`).

///|
/// Most holes one Endplate Connector has.
pub const MAX_PLATE_HOLES : Int32 = 64

///|
/// Plate sizes closer than this (mm) are the same: points merge, and a corner chamfer or slot this
/// near a limit snaps to it, so no edge is under a micron long.
pub const PLATE_TOL : Double = 1.0e-6

///|
/// A plate's numbers (mm): its outline from the profile's centre, its thickness, the diameter and
/// slot length of its holes, its Hole Edge Limit and its chamfers. `top` is the outline's edges at
/// z = t and `bottom` those at z = 0, the face against the member; `hole_top` and `hole_bottom` the
/// holes' the same way.
#derive(Eq, @debug.Debug)
pub(all) struct PlateNums {
  x0 : Double
  x1 : Double
  y0 : Double
  y1 : Double
  t : Double
  hole : Double
  slot : Double
  limit : Double
  corner : Double
  top : Double
  bottom : Double
  hole_top : Double
  hole_bottom : Double
}

///|
/// A hole's centre on the plate, and whether its slot runs along y.
#derive(Eq, @debug.Debug)
pub(all) struct HoleAt {
  x : Double
  y : Double
  vertical : Bool
}

///|
/// The hole a bolt of diameter `bolt` (mm) gets when the plate gives none: ISO 273's medium clearance
/// for M4, M5, M6, M8 and M10, else the bolt + 2 mm.
pub fn clearance(bolt : Double) -> Double {
  for size in [(4.0, 4.5), (5.0, 5.5), (6.0, 6.6), (8.0, 9.0), (10.0, 11.0)] {
    if (size.0 - bolt).abs() < 1.0e-9 {
      return size.1
    }
  }
  bolt + 2.0
}

///|
/// The ends of a hole's slot centreline, `slot` apart (the same point twice for a round hole).
pub fn slot_ends(hole : HoleAt, slot : Double) -> (@values.Vec2, @values.Vec2) {
  let half = if hole.vertical {
    @values.vec2(0.0, slot / 2.0)
  } else {
    @values.vec2(slot / 2.0, 0.0)
  }
  let c = @values.vec2(hole.x, hole.y)
  (c - half, c + half)
}

///|
/// A hole's clockwise loop: a circle of radius `r` round `a` when `a` is `b`, else the stadium round
/// the centreline from `a` to `b`.
fn hole_loop(a : @values.Vec2, b : @values.Vec2, r : Double) -> @values.Loop2 {
  let turned = (l : @values.Loop2) => @profile.Loop2Geom::reversed(l)
  if a.dist2(b) < PLATE_TOL {
    return turned(@values.Loop2::circle(a, r))
  }
  let along = (b - a).angle()
  let side = (c : @values.Vec2, angle : Double) => {
    c + @values.vec2(@det.cos(angle), @det.sin(angle)).scale(r)
  }
  let right = along - PI / 2.0
  let left = along + PI / 2.0
  turned({
    segs: [
      Line(a=side(a, right), b=side(b, right)),
      Arc(center=b, radius=r, start=right, sweep=PI),
      Line(a=side(b, left), b=side(a, left)),
      Arc(center=a, radius=r, start=left, sweep=PI),
    ],
  })
}

///|
/// The distance between segments `a`–`b` and `c`–`d`.
pub fn seg_dist(
  a : @values.Vec2,
  b : @values.Vec2,
  c : @values.Vec2,
  d : @values.Vec2,
) -> Double {
  let to3 = (v : @values.Vec2) => @values.vec3(v.x, v.y, 0.0)
  let (m, n) = closest_on_segments(to3(a), to3(b), to3(c), to3(d))
  m.dist(n)
}

///|
/// The plate as a region in plate coordinates: its outline with 45° corner chamfers
/// (counter-clockwise), less a round hole or a slot at each of `holes` (clockwise). Refuses a plate
/// under 1 mm across, a corner chamfer over half its shorter side, and holes that cross its edge or
/// each other, naming them by number from 1.
pub fn end_plate_region(
  p : PlateNums,
  holes : Array[HoleAt],
) -> @values.Region2 raise FrameError {
  let sane = (v : Double) => v.is_finite() && v.abs() <= 1.0e6
  if ![
      p.x0,
      p.x1,
      p.y0,
      p.y1,
      p.hole,
      p.slot,
      p.limit,
      p.corner,
      p.top,
      p.bottom,
      p.hole_top,
      p.hole_bottom,
    ].all(sane) ||
    !holes.all(h => sane(h.x) && sane(h.y)) {
    raise Invalid(
      "the plate's sizes and hole positions must be finite numbers of at most 1000000 mm",
    )
  }
  let (w, h) = (p.x1 - p.x0, p.y1 - p.y0)
  if w < 1.0 || h < 1.0 {
    raise Invalid(
      "the plate must be at least 1 mm each way (it is \{short(w)} × \{short(h)} mm)",
    )
  }
  let half = fmin(w, h) / 2.0
  let c = if p.corner.abs() < PLATE_TOL {
    0.0
  } else if (p.corner - half).abs() < PLATE_TOL {
    half
  } else {
    p.corner
  }
  if !(c >= 0.0 && c <= half) {
    raise Invalid(
      "the corner chamfer (\{short(c)} mm) must be from 0 to half the plate's shorter side (\{short(half)} mm)",
    )
  }
  if p.hole <= 0.0 {
    raise Invalid("the hole diameter must be more than 0")
  }
  if p.limit < 0.0 {
    raise Invalid("the Hole Edge Limit can't be negative")
  }
  let slot = if p.slot.abs() < PLATE_TOL { 0.0 } else { p.slot }
  if slot < 0.0 {
    raise Invalid("the slot length can't be negative")
  }
  if holes.length() > MAX_PLATE_HOLES {
    raise Invalid("a plate has at most \{MAX_PLATE_HOLES} holes")
  }
  let { x0, x1, y0, y1, .. } = p
  let points : Array[@values.Vec2] = []
  // No chamfer, or one of half a side: corners that coincide become one.
  for
    q in [
      (x0 + c, y0),
      (x1 - c, y0),
      (x1, y0 + c),
      (x1, y1 - c),
      (x1 - c, y1),
      (x0 + c, y1),
      (x0, y1 - c),
      (x0, y0 + c),
    ] {
    let q = @values.vec2(q.0, q.1)
    if !(points.last() is Some(last) && q.dist2(last) < PLATE_TOL) {
      points.push(q)
    }
  }
  if points is [first, .., last] && first.dist2(last) < PLATE_TOL {
    points.pop() |> ignore
  }
  let r = p.hole / 2.0
  let ends = holes.map(h => slot_ends(h, slot))
  // The outline is convex: a hole is inside it when both ends of its centreline are more than `r`
  // inside every edge.
  for i, e in ends {
    for k, s0 in points {
      let s1 = points[(k + 1) % points.length()]
      let inside = match (s1 - s0).normalized2() {
        Some(u) => [e.0, e.1].all(q => (q - s0).dot2(u.perp()) > r + PLATE_TOL)
        None => false
      }
      if !inside {
        raise Invalid("Hole \{i + 1} crosses the plate's edge")
      }
    }
  }
  for i, e in ends {
    for j in (i + 1)..<ends.length() {
      if seg_dist(e.0, e.1, ends[j].0, ends[j].1) <= 2.0 * r + PLATE_TOL {
        raise Invalid("Holes \{i + 1} and \{j + 1} overlap")
      }
    }
  }
  {
    outer: @values.Loop2::polygon(points),
    holes: ends.map(e => hole_loop(e.0, e.1, r)),
  }
}

///|
/// Refuses a plate whose thickness or edge chamfers make no solid.
pub fn check_end_plate(p : PlateNums) -> Unit raise FrameError {
  if !(p.t.is_finite() && p.t > 0.0 && p.t <= 1.0e6) {
    raise Invalid(
      "the plate's thickness must be more than 0 and at most 1000000 mm",
    )
  }
  if ![p.top, p.bottom, p.hole_top, p.hole_bottom].all(v => {
      v.is_finite() && v >= 0.0
    }) {
    raise Invalid("Chamfers can't be negative")
  }
  // Chamfers meeting in the middle leave the plate's edge a knife edge.
  if p.top + p.bottom >= p.t - PLATE_TOL {
    raise Invalid(
      "The top and bottom edge chamfers add up to the plate thickness or more",
    )
  }
  if p.hole_top + p.hole_bottom >= p.t - PLATE_TOL {
    raise Invalid(
      "The top and bottom hole chamfers add up to the plate thickness or more",
    )
  }
}

///|
/// The profile axis an end's cut tilts about.
#derive(Eq, @debug.Debug)
pub(all) enum TiltAxis {
  X
  Y
}

///|
/// Which ends fit a type: the member's profile (`None` for a sketched one), the angle between the
/// end face's normal and the member's line, the profile axis it tilts about, and which way the face
/// slopes, only for a profile not symmetric about that axis.
#derive(Eq, @debug.Debug)
pub(all) struct EndVariant {
  profile : Profile?
  tilt : Double
  axis : TiltAxis
  sign : Int32?
}

///|
/// Cuts within this angle of each other fit the same type; a cut this near square is square.
const ANGLE_TOL : Double = 0.05 * 3.141592653589793 / 180.0

///|
/// The cut of an end face: the angle between its normal and the member's line, the profile axis it
/// tilts about and which way it slopes. `axis` is the member's direction, `normal` the face's
/// outward normal, `px` and `py` the profile's x and y. Refuses a cut tilted about both.
pub fn tilt_of(
  axis : @values.Vec3,
  normal : @values.Vec3,
  px : @values.Vec3,
  py : @values.Vec3,
) -> (Double, TiltAxis, Int32) raise FrameError {
  guard (axis.normalized(), normal.normalized()) is (Some(axis), Some(n)) else {
    raise Invalid("the end's direction is degenerate")
  }
  let cos = n.dot(axis).abs()
  if cos < 1.0e-3 {
    raise Invalid("the face lies along the member, not across its end")
  }
  let (nx, ny) = (n.dot(px), n.dot(py))
  if fmin(nx.abs(), ny.abs()) > @det.sin(ANGLE_TOL) {
    raise Invalid(
      "the end has a compound cut (tilted about both profile axes); a plated end needs a cut about one",
    )
  }
  // Tilted about x: the normal leans along y, and the other way round.
  let (tilt_axis, slope) = if nx.abs() <= ny.abs() {
    (TiltAxis::X, ny)
  } else {
    (TiltAxis::Y, nx)
  }
  (@det.acos(fmin(cos, 1.0)), tilt_axis, if slope < 0.0 { -1 } else { 1 })
}

///|
/// Whether a profile is symmetric about one of its axes, so that a cut sloping either way about it
/// fits the same plate. A sketched profile (`None`) is taken as neither.
pub fn symmetric_about(profile : Profile?, axis : TiltAxis) -> Bool {
  match profile {
    Some(Bar(..) | RoundBar(..) | RectTube(..) | RoundTube(..) | IBeam(..)) =>
      true
    Some(Channel(..)) => axis == X
    _ => false
  }
}

///|
fn cut_label(tilt : Double) -> String {
  if tilt < ANGLE_TOL {
    "square cut"
  } else {
    "\{short(to_degrees(tilt))}° cut"
  }
}

///|
/// Why an end of variant `got` doesn't fit a type made for `want`; `None`: it fits. Profiles compare
/// by their sizes, cuts within 0.05°, and the slope only when `want` has one.
pub fn misfit(want : EndVariant, got : EndVariant) -> String? {
  guard (want.profile, got.profile) is (Some(w), Some(g)) else {
    return Some("not supported yet: sketch profiles")
  }
  if w.filled() != g.filled() {
    return Some(
      "this end's profile is \{g.filled().description()}; the type's is \{w.filled().description()}",
    )
  }
  if (want.tilt - got.tilt).abs() > ANGLE_TOL {
    return Some(
      "this end has a \{cut_label(got.tilt)}; the type is sketched on a \{cut_label(want.tilt)}",
    )
  }
  if want.tilt < ANGLE_TOL {
    return None
  }
  let name = (a : TiltAxis) => if a == X { "x" } else { "y" }
  if want.axis != got.axis {
    return Some(
      "this end's cut tilts about the profile's \{name(got.axis)}; the type's about its \{name(want.axis)}",
    )
  }
  if want.sign is Some(_) && want.sign != got.sign {
    return Some("this end's cut slopes the other way from the type's")
  }
  None
}

///|
/// How much a line of a type's checks matters.
#derive(Eq, @debug.Debug)
pub(all) enum CheckLevel {
  Fine
  Info
  Warn
  Err
}

///|
/// One line of a plate type's checks.
#derive(Eq, @debug.Debug)
pub(all) struct PlateCheck {
  level : CheckLevel
  text : String
}

///|
/// A type's checks, with `bolt` as d: edge distances under 1.5d, holes nearer the edge than the Hole
/// Edge Limit, spacing under 2.5d, holes that cut into the steel of `section` (loops in plate
/// coordinates, outer first), chamfers that don't fit and a plate that doesn't cover the section. The
/// face plate's lines follow, without its Info lines; Info comes last.
pub fn end_plate_checks(
  end : PlateNums,
  face : PlateNums?,
  holes : Array[HoleAt],
  bolt : Double,
  section : Array[Array[@values.Vec2]],
) -> Array[PlateCheck] {
  let holes = if holes.length() > MAX_PLATE_HOLES {
    holes[:MAX_PLATE_HOLES].to_owned()
  } else {
    holes
  }
  let lines = plate_checks(end, holes, bolt, Some(section))
  if face is Some(face) {
    for c in plate_checks(face, holes, bolt, None) {
      if c.level != Info {
        lines.push({ ..c, text: "Face plate: \{c.text}", })
      }
    }
  }
  let out = lines.filter(c => c.level != Info)
  out.append(lines.filter(c => c.level == Info))
  out.push({
    level: Info,
    text: "These checks are placeholders; the standards rules come later",
  })
  out
}

///|
/// One plate's checks; the steel and cover checks only with a `section`.
fn plate_checks(
  p : PlateNums,
  holes : Array[HoleAt],
  d : Double,
  section : Array[Array[@values.Vec2]]?,
) -> Array[PlateCheck] {
  let out : Array[PlateCheck] = []
  let line = (level : CheckLevel, text : String) => out.push({ level, text, })
  let f = (v : Double) => short(@values.round_half_away(v * 10.0) / 10.0)
  let (w, h) = (p.x1 - p.x0, p.y1 - p.y0)
  if !(w > 0.0 && h > 0.0 && p.t > 0.0) {
    line(Err, "Plate width, height and thickness must be more than 0")
  }
  if [p.corner, p.top, p.bottom, p.hole_top, p.hole_bottom].any(v => !(v >= 0.0)) {
    line(Err, "Chamfers can't be negative")
  }
  if !(p.slot >= 0.0) {
    line(Err, "The slot length can't be negative")
  }
  if !(p.limit >= 0.0) {
    line(Err, "The Hole Edge Limit can't be negative")
  }
  let cc = fmax(p.corner, 0.0)
  if cc > fmin(w, h) / 2.0 {
    line(
      Err,
      "The corner chamfer is more than half the plate's width or height",
    )
  }
  if p.top + p.bottom >= p.t - PLATE_TOL {
    line(
      Err,
      "The top and bottom edge chamfers add up to the plate thickness or more",
    )
  }
  if p.hole_top + p.hole_bottom >= p.t - PLATE_TOL {
    line(
      Err,
      "The top and bottom hole chamfers add up to the plate thickness or more",
    )
  }
  let r = p.hole / 2.0
  let ends = holes.map(h => slot_ends(h, fmax(p.slot, 0.0)))
  // Each chamfered corner and the way out of it along its diagonal.
  let corners = [
    (p.x0, p.y0, -1.0, -1.0),
    (p.x1, p.y0, 1.0, -1.0),
    (p.x1, p.y1, 1.0, 1.0),
    (p.x0, p.y1, -1.0, 1.0),
  ]
  for i, end in ends {
    // From the centre of the slot's nearer end, as for a round hole.
    let mut e = @double.infinity
    for q in [end.0, end.1] {
      for v in [q.x - p.x0, p.x1 - q.x, q.y - p.y0, p.y1 - q.y] {
        e = fmin(e, v)
      }
      if cc > 0.0 {
        for c in corners {
          e = fmin(
            e,
            ((c.0 - q.x) * c.2 + (c.1 - q.y) * c.3 - cc) / 1.4142135623730951,
          )
        }
      }
    }
    if e < r {
      line(Err, "Hole \{i + 1} is off the plate")
    } else if e - r < p.limit - 1.0e-3 {
      // Under the limit by more than rounding.
      line(
        Warn,
        "Hole \{i + 1} is \{f(e - r)} mm from the edge, under the \{f(p.limit)} mm limit",
      )
    }
    if e >= r && e < 1.5 * d {
      line(
        Warn,
        "Hole \{i + 1}: edge distance \{f(e)} (from the slot end's centre) is under 1.5d = \{f(1.5 * d)}",
      )
    }
    if section is Some(s) && cuts_steel(s, end.0, end.1, r) {
      line(Warn, "Hole \{i + 1} cuts into the profile's steel")
    }
  }
  for i, e in ends {
    for j in (i + 1)..<ends.length() {
      let s = seg_dist(e.0, e.1, ends[j].0, ends[j].1)
      if s < 2.5 * d {
        line(
          Warn,
          "Holes \{i + 1} and \{j + 1} are \{f(s)} apart at their nearest, under 2.5d = \{f(2.5 * d)}",
        )
      }
    }
  }
  if holes.is_empty() {
    line(Info, "No holes yet: choose Hole and click in the sketch")
  } else if out.is_empty() {
    let n = holes.length()
    line(
      Fine,
      "\{n} hole\{if n == 1 { "" } else { "s" }}: edge distances and spacing look fine",
    )
  }
  if section is Some([outer, ..]) && !outer.is_empty() {
    let bb = @geom.Aabb2::from_iter(outer.iter())
    if !(p.x0 <= bb.min.x + 0.01 &&
      p.x1 >= bb.max.x - 0.01 &&
      p.y0 <= bb.min.y + 0.01 &&
      p.y1 >= bb.max.y - 0.01) {
      line(Info, "The plate doesn't cover the whole section")
    }
  }
  out
}

///|
/// Whether the hole of radius `r` round `a`–`b` overlaps the section's steel: inside its outer loop
/// and outside every inner one.
fn cuts_steel(
  section : Array[Array[@values.Vec2]],
  a : @values.Vec2,
  b : @values.Vec2,
  r : Double,
) -> Bool {
  // Even-odd over every loop: `a` lies in the steel. Otherwise the hole reaches the steel only across
  // one of its edges.
  let mut inside = false
  let mut near = false
  for ring in section {
    for k, p in ring {
      let q = ring[(k + 1) % ring.length()]
      if (p.y > a.y) != (q.y > a.y) &&
        a.x < p.x + (a.y - p.y) / (q.y - p.y) * (q.x - p.x) {
        inside = !inside
      }
      near = near || seg_dist(a, b, p, q) < r
    }
  }
  inside || near
}
