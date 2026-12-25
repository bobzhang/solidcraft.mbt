// The bodies of a frame's members: one member's stock, cut at its corners, and cut to the shapes of
// the members it meets. Ported from `crates/doc/src/frame_multi_trim.rs` (`tool`, `fitted`, `chosen`,
// `far_faces`, `crosses_short`, `zone`, `diagonal`) and from `member_body`, `matched_numbers`,
// `cut_members`, `fit_members`, `member_tool`, `free_chains`, `holds`, `fit_to_earlier`,
// `resolve_overlaps` and `ordered` of `crates/doc/src/eval_frame.rs`; the outlines, the corners and
// who is fitted to whom are `frame`'s.
//
// A body's shape carries where its faces come from (`Shape::traced`) with no names worked out: these
// are given at the end, by `frame_step.mbt`. Faces a fit leaves are numbered by SolidCraft in the
// order its kernel gives the cutting member's: they have no name here.

///|
/// Least overlap (mm³) that counts: members touching face to face don't overlap.
const MIN_OVERLAP : Double = 1.0e-6

///|
/// What a frame's members are built from.
priv struct Stock {
  step : UInt64
  members : Array[@frame.Member]
  regions : Array[@values.Region2]
  /// Member m's section plane, square to its line, placed at a point on it.
  placed : @frame.Placer
  /// The axes running the way the line is drawn, of a member Auto runs against its line.
  plain : Array[(@values.Vec3, @values.Vec3)?]
  ats : Array[@values.Vec2]
  coped : Bool
  gap : Double
  /// The faces are numbered by the section's sides (`section_face_order`); else they are numbered
  /// as SolidCraft's kernel lists them, which isn't known here.
  numbered : Bool
  /// The members of which rounding decided where they are cut off (`SIDE_HANGS_ON_ROUNDING`), as they
  /// are fitted.
  doubts : Array[String]
  /// The members cut lengthwise into pieces of which none lies before the other (`ORDER_HANGS_ON_ROUNDING`).
  tied : Array[String]
}

///|
extend @values.Vec3 with @geom.Vec3Geom::{dist}

///|
fn frame_failure(e : @frame.FrameError) -> Failure {
  match e {
    Invalid(why) => Invalid(why)
    NotCovered(what) => NotCovered(what)
  }
}

///|
fn Stock::id(self : Stock, m : Int32) -> String {
  self.members.get(m).map(s => s.id).unwrap_or("")
}

///|
fn Stock::member_at(self : Stock, m : Int32) -> @frame.Member raise Failure {
  match self.members.get(m) {
    Some(s) => s
    None => raise Invalid("no member \{m}")
  }
}

///|
fn cut_away(id : String) -> Failure {
  Invalid("the member on line `\{id}` was cut away completely")
}

///|
/// A body made for a frame, its faces' names those given.
fn stock_shape(brep : @brep.Brep, names : Array[FaceName]) -> Shape {
  Shape::new(Some(brep), names)
}

///|
fn no_names(brep : @brep.Brep) -> Array[FaceName] {
  brep.faces.map(_ => FaceName::unverified(""))
}

///|
fn brep_of(shape : Shape) -> @brep.Brep raise Failure {
  match shape.brep {
    Some(brep) => brep
    None => raise NotCovered("a member of a frame")
  }
}

///|
/// `shape` after a boolean with a tool, and whether that changed it; nothing when nothing is left.
fn stock_boolean(
  step : UInt64,
  shape : Shape,
  tool : @brep.Brep,
  names : Array[FaceName],
  kind : BooleanKind,
) -> (Shape, Bool)? raise Failure {
  let brep = brep_of(shape)
  guard boolean_brep(brep, tool, kind) is Some((made, origins)) else {
    return None
  }
  let same = !(kind is Join) && nothing_changed(brep, made, origins, kind)
  if same {
    return Some((shape, false))
  }
  let trace = shape.traced(step, names, origins)
  Some((Shape::new(Some(made), [], trace~), true))
}

///|
/// The separate pieces of a shape, each with where its faces come from.
fn stock_pieces(step : UInt64, shape : Shape) -> Array[Shape] raise Failure {
  let brep = brep_of(shape)
  let lumps = @boolean.lumps(brep) catch {
    e => raise NotCovered("the pieces of a member (\{e.message()})")
  }
  if lumps.length() < 2 {
    return [shape]
  }
  let (sources, paths) = match shape.trace {
    Some(trace) if trace.step == step => (trace.sources, trace.paths)
    _ => ([shape.faces], shape.faces.mapi((k, _) => [(0, k)]))
  }
  lumps.map(l => {
    Shape::new(Some(l.brep), [], trace={
      step,
      sources,
      paths: l.faces.map(k => paths.get(k).unwrap_or([])),
    })
  })
}

///|
/// How far a body reaches along `dir` from `at`, the least and the most. Flat, round and pointed
/// faces reach no farther than their edges where a body is a cut prism.
fn reach_along(
  brep : @brep.Brep,
  at : @values.Vec3,
  dir : @values.Vec3,
) -> (Double, Double) raise Failure {
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for face in brep.faces {
    if !(face.surface
      is (Plane(..) | PlaneThrough(..) | Cylinder(..) | Cone(..))) &&
      flat_side(face.surface) is None &&
      !is_straight_across(face) {
      raise NotCovered("a member of a profile with free curves cut to fit")
    }
  }
  for e in brep.edges {
    turning_points(e, dir, p => {
      let h = (p - at).dot(dir)
      lo = fmin(lo, h)
      hi = fmax(hi, h)
    })
  }
  (lo, hi)
}

///|
fn box_corner_levels(
  box : Box,
  at : @values.Vec3,
  dir : @values.Vec3,
) -> (Double, Double) {
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  for x in [box.lo.x, box.hi.x] {
    for y in [box.lo.y, box.hi.y] {
      for z in [box.lo.z, box.hi.z] {
        let h = (@values.vec3(x, y, z) - at).dot(dir)
        lo = fmin(lo, h)
        hi = fmax(hi, h)
      }
    }
  }
  (lo, hi)
}

///|
/// Whether some of a body lies more than `tol` past the plane through `at` square to `dir`.
fn reaches_past(
  brep : @brep.Brep,
  at : @values.Vec3,
  dir : @values.Vec3,
  tol : Double,
) -> Bool raise Failure {
  if brep.vertices.any(v => (v.point - at).dot(dir) > tol) {
    return true
  }
  if box_corner_levels(finite_box(brep), at, dir).1 <= tol {
    return false
  }
  reach_along(brep, at, dir).1 > tol
}

///|
fn prism_of(
  plane : @values.Plane,
  region : @values.Region2,
  lo : Double,
  hi : Double,
) -> @extrude.Extruded raise Failure {
  @extrude.extrude_region(plane, region, lo, hi) catch {
    e => raise extrude_failure(e)
  }
}

///|
/// The box over one side of a plane that holds that side of a body; `None` for a body wholly on one
/// side: whether that is the side asked for.
fn half_room(
  brep : @brep.Brep,
  plane : @values.Plane,
  positive : Bool,
) -> Result[@extrude.Extruded, Bool] raise Failure {
  let box = outer_box(brep)
  guard box.lo.is_finite() && box.hi.is_finite() else {
    raise NotCovered("cutting a member of such surfaces")
  }
  let (low, high) = box_corner_levels(box, plane.origin, plane.normal())
  let size = box.size()
  let tol = 1.0e-9 * (1.0 + size)
  match (low >= -tol, high <= tol) {
    (true, false) => return Err(positive)
    (false, true) => return Err(!positive)
    _ => ()
  }
  let center = (box.lo + box.hi).scale(0.5)
  let reach = (size + (plane.origin - center).len()) * 2.0 + size
  let c = plane.to_local(center)
  let square : @values.Region2 = {
    outer: @values.Loop2::polygon([
      @values.vec2(c.x - reach, c.y - reach),
      @values.vec2(c.x + reach, c.y - reach),
      @values.vec2(c.x + reach, c.y + reach),
      @values.vec2(c.x - reach, c.y + reach),
    ]),
    holes: [],
  }
  let (lo, hi) = if positive { (0.0, reach) } else { (-reach, 0.0) }
  Ok(prism_of(plane, square, lo, hi))
}

///|
/// What a face cut at the far side of the tubes a member meets, or by the member it is coped to, is
/// called until its body is named: `face:<k>` in the original, as the member's own sides are, with its
/// place in the cutting body for `k`.
const FAR_SIDE : String = "far side"

///|
fn far_sides(tool : @brep.Brep) -> Array[FaceName] {
  tool.faces.map(_ => FaceName::unverified(FAR_SIDE))
}

///|
/// The part of a shape on one side of a plane, the face it gets there named `cap`; a `FAR_SIDE` is not
/// sure of its number.
fn stock_half(
  step : UInt64,
  shape : Shape,
  plane : @values.Plane,
  positive : Bool,
  cap : String,
) -> Shape? raise Failure {
  match half_room(brep_of(shape), plane, positive) {
    Err(true) => Some(shape)
    Err(false) => None
    Ok(room) => {
      let names = made_names(
        room.origins.map(origin => {
          match origin {
            StartCap if positive && cap != "" => [cap]
            EndCap if !positive && cap != "" => [cap]
            _ => []
          }
        }),
        step,
      )
      let names = if cap == FAR_SIDE { far_sides(room.brep) } else { names }
      match stock_boolean(step, shape, room.brep, names, Intersect) {
        Some((made, _)) => Some(made)
        None => None
      }
    }
  }
}

///|
fn plane_at(
  at : @values.Vec3,
  normal : @values.Vec3,
  why : String,
) -> @values.Plane raise Failure {
  match plane_from_normal(at, normal) {
    Some(plane) => plane
    None => raise Invalid(why)
  }
}

///|
/// For each segment of a mirrored section, the one of the plain section at its place: `at` and `plain`
/// say where a point of each lies. `None` unless each finds its own.
fn matched_segments(
  mirrored : Array[@values.Seg2],
  plain : Array[@values.Seg2],
  at : (@values.Vec2) -> @values.Vec3,
  as_drawn : (@values.Vec2) -> @values.Vec3,
) -> Array[Int32]? {
  if mirrored.length() != plain.length() {
    return None
  }
  let near = (p : @values.Vec2, q : @values.Vec2) => {
    at(p).dist(as_drawn(q)) <= 1.0e-6
  }
  let taken = Array::make(plain.length(), false)
  let out = []
  for s in mirrored {
    let mut own : Int32? = None
    for j, t in plain {
      let (a, b) = (s.start(), s.end())
      if own is None &&
        !taken[j] &&
        near(s.point_at(0.5), t.point_at(0.5)) &&
        (
          (near(a, t.start()) && near(b, t.end())) ||
          (near(a, t.end()) && near(b, t.start()))
        ) {
        own = Some(j)
      }
    }
    guard own is Some(j) else { return None }
    taken[j] = true
    out.push(j)
  }
  Some(out)
}

///|
fn section_segments(region : @values.Region2) -> Array[@values.Seg2] {
  let out = region.outer.segs.copy()
  for hole in region.holes {
    out.append(hole.segs)
  }
  out
}

///|
/// Member m's stock from `regions`, along its line from `lo` to `hi` (from its start), each face named
/// `face:<k>`: the side swept from the section's segment `s` is `s`, the caps come after them. A member
/// Auto runs against its line is built from its section mirrored: its sides are named as the same
/// member built the way its line is drawn has them, by their place, else by their edge.
fn Stock::member_body(
  self : Stock,
  m : Int32,
  regions : Array[@values.Region2],
  lo : Double,
  hi : Double,
) -> Shape raise Failure {
  let s = self.member_at(m)
  let d = s.b - s.a
  let (plane, built, turned) = @frame.along((self.placed)(m, s.a), regions, d)
  guard (built, regions) is ([region], [drawn]) else {
    raise Invalid("the member on line `\{s.id}` is not one solid")
  }
  let (joined, under) = whole_arcs(region)
  let made = prism_of(plane, joined, lo, hi)
  if !self.numbered {
    return stock_shape(made.brep, no_names(made.brep))
  }
  let segs = section_segments(region)
  let count = segs.length()
  let numbers = if turned && self.plain.get(m) is Some(Some(axes)) {
    let plain = @frame.section_plane(
      axes,
      self.ats.get(m).unwrap_or(@values.vec2(0.0, 0.0)),
      s.a,
    )
    let of_drawn = section_segments(drawn)
    let mid_m = @frame.anchor_point(built, Center)
    let mid_p = @frame.anchor_point(regions, Center)
    match
      matched_segments(segs, of_drawn, q => plane.dir_to_world(q - mid_m), q => {
        plain.dir_to_world(q - mid_p)
      }) {
      Some(k) => Some(k)
      None =>
        matched_segments(segs, of_drawn, q => @values.vec3(-q.x, q.y, 0.0), q => {
          @values.vec3(q.x, q.y, 0.0)
        })
    }
  } else {
    Some(Array::makei(count, k => k))
  }
  let before = [0]
  for l in [region.outer, ..region.holes] {
    before.push(before[before.length() - 1] + l.segs.length())
  }
  let roles = made.origins.map(origin => {
    match origin {
      StartCap => ["face:\{count}"]
      EndCap => ["face:\{count + 1}"]
      Side(loop_~, segments=[one]) =>
        if numbers is Some(numbers) &&
          under.get(loop_) is Some(row) &&
          row.get(one) is Some([drawn]) &&
          before.get(loop_) is Some(first) &&
          numbers.get(first + drawn) is Some(k) {
          ["face:\{k}"]
        } else {
          []
        }
      Side(..) => []
    }
  })
  stock_shape(made.brep, made_names(roles, self.step))
}

///|
/// An outline over `plane` from `start` to `end`, then cut by `cuts`: what a member cuts others by. A
/// weld gap grows the outline by it and moves each cut out by it, built out far enough to reach the
/// moved cut.
fn stock_tool(
  plane : @values.Plane,
  outline : Array[@values.Region2],
  start : Double,
  end : Double,
  cuts : Array[@frame.Cut],
  gap : Double,
) -> @brep.Brep raise Failure {
  let mut outline = outline
  let mut start = start
  let mut end = end
  let mut cuts = cuts
  if gap > 0.0 {
    outline = outline.map(r => {
      let ccw = if @profile.Loop2Geom::signed_area(r.outer) >= 0.0 {
        r.outer
      } else {
        @profile.Loop2Geom::reversed(r.outer)
      }
      let grown = @frame.offset_loop(@frame.sharpened(ccw, gap), gap) catch {
        NotCovered(what) => raise Failure::NotCovered(what)
        Invalid(_) =>
          raise Failure::Invalid(
            "not supported yet: a weld gap of \{shown(gap)} mm round this member profile, whose outline can't grow by it (an inside corner's rounding it can't grow round, an arc meeting a side at a sharp corner, or a side the gap swallows)",
          )
      }
      ({ outer: grown, holes: [], } : @values.Region2)
    })
    // A cut keeping the tool's far side trims its start. Moved out by the gap, it meets the grown
    // section up to twice the gap over its slope further out.
    let z = plane.normal()
    for c in cuts {
      let along = c.normal.dot(z)
      if along.abs() > 1.0e-9 {
        let more = 2.0 * gap / along.abs()
        if along > 0.0 {
          start -= more
        } else {
          end += more
        }
      }
    }
    cuts = cuts.map(c => {
      (
        { origin: c.origin - c.normal.scale(gap), normal: c.normal, } :
        @frame.Cut)
    })
  }
  guard outline is [region] else {
    raise Invalid("a tube's fitting tool is not one solid")
  }
  let mut brep = prism_of(plane, whole_arcs(region).0, start, end).brep
  for cut in cuts {
    let at = plane_at(
      cut.origin,
      cut.normal,
      "a tube's corner cut has no plane",
    )
    match half_room(brep, at, true) {
      Err(true) => ()
      Err(false) =>
        raise Invalid("a tube's fitting tool was cut away completely")
      Ok(room) =>
        match boolean_brep(brep, room.brep, Intersect) {
          Some((made, _)) => brep = made
          None => raise Invalid("a tube's fitting tool was cut away completely")
        }
    }
  }
  brep
}

///|
/// Member m's cutting tool as its ends build it: out to a plane cut or fitted end's length, but a coped
/// end stops at its line's end, inside the member it meets. Under `coped` its real shape, else its
/// outside corners squared.
fn Stock::member_tool(
  self : Stock,
  ends : Array[Array[@frame.CutEnd?]],
  m : Int32,
  coped : Bool,
  gap : Double,
) -> @brep.Brep raise Failure {
  let s = self.member_at(m)
  let kept = (k : Int32) => {
    match ends.get(m) {
      Some(own) => if own[k] is Some(e) && e.keeps { Some(e) } else { None }
      None => None
    }
  }
  let (start, end) = (kept(0), kept(1))
  let cuts = []
  for e in [start, end] {
    if e is Some({ cut: Some(cut), .. }) {
      cuts.push(cut)
    }
  }
  let (plane, regions, _) = @frame.along(
    (self.placed)(m, s.a),
    self.regions,
    s.b - s.a,
  )
  let outline = if coped {
    @frame.filled_outline(regions)
  } else {
    @frame.squared_outline(regions)
  }
  stock_tool(
    plane,
    outline,
    -start.map(e => e.ext).unwrap_or(0.0),
    s.a.dist(s.b) + end.map(e => e.ext).unwrap_or(0.0),
    cuts,
    gap,
  )
}

///|
/// Member m built out at its cut ends and cut there, from `regions`.
fn Stock::cornered_member(
  self : Stock,
  ends : Array[Array[@frame.CutEnd?]],
  m : Int32,
  regions : Array[@values.Region2],
) -> Shape raise Failure {
  let s = self.member_at(m)
  guard ends.get(m) is Some([start, end]) else {
    raise Invalid("no member \{m}")
  }
  let mut t = self.member_body(
    m,
    regions,
    -start.map(e => e.ext).unwrap_or(0.0),
    s.a.dist(s.b) + end.map(e => e.ext).unwrap_or(0.0),
  )
  for one in [(start, "corner_start"), (end, "corner_end")] {
    guard one is (Some({ cut: Some(cut), .. }), role) else { continue }
    let plane = plane_at(
      cut.origin,
      cut.normal,
      "line `\{s.id}`: a corner cut has no plane",
    )
    match stock_half(self.step, t, plane, true, role) {
      Some(part) => t = part
      None => raise cut_away(s.id)
    }
  }
  t
}

///|
fn stock_mass(brep : @brep.Brep) -> (Double, @values.Vec3) raise Failure {
  let m = @tess.measure(brep) catch {
    e => raise NotCovered("measuring a member (\{e})")
  }
  (m.volume, m.centre)
}

///|
/// Each member with a cut end, cut there; `None` for a member with none. A coped corner's member loses
/// the other's filled shape after every plane cut, keeping its largest piece on its own side of it.
fn Stock::cut_members(
  self : Stock,
  corners : @frame.CornerEnds,
) -> Array[Shape?] raise Failure {
  let out : Array[Shape?] = []
  for m, s in self.members {
    if corners.ends.get(m) is Some(e) && e.any(c => c is Some(_)) {
      let t = self.cornered_member(corners.ends, m, self.regions)
      if stock_pieces(self.step, t).length() > 1 {
        raise Invalid(
          "the member on line `\{s.id}` is cut into pieces by its corners",
        )
      }
      out.push(Some(t))
    } else {
      out.push(None)
    }
  }
  let outlines = @frame.filled_outline(self.regions)
  for cope in corners.copes {
    let filled = if cope.gap > 0.0 {
      self.member_tool(corners.ends, cope.t, true, cope.gap)
    } else {
      brep_of(self.cornered_member(corners.ends, cope.t, outlines))
    }
    guard out.get(cope.u) is Some(Some(shape)) &&
      stock_boolean(self.step, shape, filled, far_sides(filled), Cut)
      is Some((cut, _)) else {
      raise cut_away(self.id(cope.u))
    }
    let mut best : (Double, Shape)? = None
    for piece in stock_pieces(self.step, cut) {
      let (volume, centre) = stock_mass(brep_of(piece))
      if (centre - cope.point).dot(cope.n) > 0.0 &&
        (best is None || (best is Some((most, _)) && volume > most)) {
        best = Some((volume, piece))
      }
    }
    match best {
      Some((_, piece)) => out[cope.u] = Some(piece)
      None => raise cut_away(self.id(cope.u))
    }
  }
  out
}

///|
/// An end being cut to fit: where it ends, unit out of the member, and a point in the member's
/// material half way along it.
priv struct FitEnd {
  end : @values.Vec3
  toward : @values.Vec3
  middle : @values.Vec3
  id : String
  /// Its stock's.
  doubts : Array[String]
}

///|
/// A point in the section's material half way along member m.
fn Stock::middle(self : Stock, m : Int32) -> @values.Vec3 raise Failure {
  guard self.regions is [region, ..] else {
    raise Invalid("the member profile has no area")
  }
  let s = self.member_at(m)
  (self.placed)(m, (s.a + s.b).scale(0.5)).to_world(
    @profile.Region2Geom::interior_point(region),
  )
}

///|
fn Stock::fit_end(
  self : Stock,
  m : Int32,
  at_start : Bool,
) -> FitEnd raise Failure {
  let s = self.member_at(m)
  let (end, way) = if at_start { (s.a, s.a - s.b) } else { (s.b, s.b - s.a) }
  guard way.normalized() is Some(toward) else {
    raise Invalid("the member on line `\{s.id}` has no direction")
  }
  { end, toward, middle: self.middle(m), id: s.id, doubts: self.doubts, }
}

///|
/// The end zone: a box `w` out from the member's line each way, from `out` past the end back `depth`
/// into the member.
fn FitEnd::zone(
  self : FitEnd,
  w : Double,
  out : Double,
  depth : Double,
) -> @brep.Brep raise Failure {
  guard perpendicular(self.toward) is Some(u) &&
    @geom.plane_new(
      self.end + self.toward.scale(out),
      u,
      (-self.toward).cross(u),
    )
    is Some(plane) else {
    raise Invalid("a tube end has no zone")
  }
  let square : @values.Region2 = {
    outer: @values.Loop2::polygon([
      @values.vec2(-w, -w),
      @values.vec2(w, -w),
      @values.vec2(w, w),
      @values.vec2(-w, w),
    ]),
    holes: [],
  }
  prism_of(plane, square, 0.0, depth + out).brep
}

///|
/// The member's section diagonal at its end: twice its farthest vertex from its line, of the vertices
/// nearer the end than the middle is (all of them when none is).
fn FitEnd::diagonal(self : FitEnd, brep : @brep.Brep) -> Double {
  let half = self.end.dist(self.middle)
  let mut near = @double.neg_infinity
  let mut all = 0.0
  for v in brep.vertices {
    let d = v.point - self.end
    let off = (d - self.toward.scale(d.dot(self.toward))).len()
    all = fmax(all, off)
    if d.len() < half {
      near = fmax(near, off)
    }
  }
  2.0 * (if @values.is_finite(near) { near } else { all })
}

///|
fn lies_in(brep : @brep.Brep, p : @values.Vec3) -> Bool raise Failure {
  let inside = @boolean.contains(brep, [p]) catch {
    e => raise NotCovered("whether a point lies in a member (\{e.message()})")
  }
  inside is [true, ..]
}

///|
/// Whether two bodies share material.
fn share_room(a : @brep.Brep, b : @brep.Brep) -> Bool raise Failure {
  boolean_brep(a, b, Intersect) is Some(_)
}

///|
/// Whether `tool` cuts the member short of its end: a piece of what is left, without the middle,
/// reaches back from the end past where the tool meets the member.
fn FitEnd::crossed_short(
  self : FitEnd,
  brep : @brep.Brep,
  tool : @brep.Brep,
) -> Bool raise Failure {
  guard boolean_brep(brep, tool, Cut) is Some((cut, _)) else { return false }
  let end = plane_at(self.end, self.toward, "a member's end has no direction")
  let mut met : (Double, Double)? = None
  for lump in pieces_of(cut) {
    if lies_in(lump, self.middle) {
      continue
    }
    guard stock_half(0, stock_shape(lump, []), end, false, "") is Some(before) else {
      continue
    }
    let (tool_lo, tool_hi) = match met {
      Some(span) => span
      None => {
        let span = match boolean_brep(brep, tool, Intersect) {
          Some((meeting, _)) => reach_along(meeting, self.end, self.toward)
          None => (@double.infinity, @double.neg_infinity)
        }
        met = Some(span)
        span
      }
    }
    let (lo, hi) = reach_along(brep_of(before), self.end, self.toward)
    // An end a hair past the far side is fitted as the end flush with it is.
    if lo < tool_lo - @frame.CORNER_TOL || hi > tool_hi + @frame.CORNER_TOL {
      return true
    }
  }
  false
}

///|
/// Whether two bodies' exact boxes, each grown by twice its tolerance, keep clear of each other
/// (`apart` of `crates/kernel-solidcore/src/ops.rs`).
fn boxes_apart(a : @brep.Brep, b : @brep.Brep) -> Bool raise Failure {
  exact_box(a)
  .grown(2.0 * a.tolerance)
  .apart(exact_box(b).grown(2.0 * b.tolerance))
}

///|
/// Pieces split off along a member have their middles at the same place on its line. The original goes
/// by the last digit of its kernel's corners, or the kernel's own order; ours by its own.
const ORDER_HANGS_ON_ROUNDING : String = "It may differ: the member is cut lengthwise into pieces side by side, and rounding decides which of them has which name."

///|
const SIDE_HANGS_ON_ROUNDING : String = "It may differ: a side of the member it meets lies at just 60° to it, and rounding decides whether it is cut off there."

///|
/// The outer faces of `tool` (grown by `gap`) that a member running into it must not pass: its flat
/// faces facing within 60° of `toward` that its part at the member's end lies wholly behind, and none
/// of `others` reaches past, each `gap` back to the member's own face. With each whether it faces so,
/// and whether that is so by rounding alone, at 60° to the last digits.
fn far_faces(
  tool : @brep.Brep,
  part : @brep.Brep,
  others : Array[@brep.Brep],
  toward : @values.Vec3,
  gap : Double,
) -> Array[(@values.Plane, Bool, Bool)] raise Failure {
  let backward : Set[Int32] = Set([])
  for shell in tool.shells {
    if shell is Faces(faces~, ..) {
      for used in faces {
        if !used.forward {
          backward.insert(used.face)
        }
      }
    }
  }
  let out = []
  for i, face in tool.faces {
    guard flat_side(face.surface) is Some((origin, normal)) &&
      (if backward.contains(i) { -normal } else { normal }).normalized()
      is Some(n) else {
      continue
    }
    let cos = n.dot(toward)
    let hangs = (cos - 0.5).abs() <= 1.0e-12
    if !(cos >= 0.5 || hangs) || reaches_past(part, origin, n, 1.0e-6) {
      continue
    }
    let mut past = false
    for o in others {
      if reaches_past(o, origin, n, 1.0e-6) {
        past = true
        break
      }
    }
    if !past && plane_from_normal(origin - n.scale(gap), n) is Some(plane) {
      out.push((plane, cos >= 0.5, hangs))
    }
  }
  out
}

///|
/// The member with its end fitted to `tools`: only tools that come near the end and meet its zone take
/// part, each cut only within a zone deep enough to hold its whole crossing, and nothing is kept past
/// the far side of those it ends at. The piece holding the middle is kept; where that is taken away, or
/// with `far` (a piece of a line cut where members cross), the piece reaching farthest from the end.
/// Nothing when none is left.
fn FitEnd::fitted(
  self : FitEnd,
  step : UInt64,
  shape : Shape,
  tools : Array[@brep.Brep],
  gap : Double,
  far : Bool,
) -> Shape? raise Failure {
  let brep = brep_of(shape)
  let toward = self.toward
  let w = self.diagonal(brep)
  let out = w +
    fmax(box_corner_levels(exact_box(brep), self.end, toward).1, 0.0)
  let half = self.end.dist(self.middle)
  // The tools that reach the end zone, each with how deep its crossing may run.
  let reach : Array[(@brep.Brep, Double)] = []
  for tool in tools {
    let b = exact_box(tool)
    let nearest = @values.vec3(
      fmin(fmax(self.end.x, b.lo.x), b.hi.x),
      fmin(fmax(self.end.y, b.lo.y), b.hi.y),
      fmin(fmax(self.end.z, b.lo.z), b.hi.z),
    )
    if !(self.end.dist(nearest) <= out) {
      continue
    }
    let size = b.hi - b.lo
    let depth = w + fmin(fmin(size.x, size.y), size.z)
    if !share_room(tool, self.zone(w, out, fmin(depth, half / 2.0))) {
      continue
    }
    // One that comes near the end without reaching past it may cross the member short of its end.
    if !share_room(tool, self.zone(w, out, 0.0)) &&
      self.crossed_short(brep, tool) {
      continue
    }
    reach.push((tool, depth))
  }
  if reach.is_empty() {
    return Some(shape)
  }
  let mut deepest = 0.0
  for r in reach {
    deepest = fmax(deepest, r.1)
  }
  let clip = self.zone(w, out, 2.0 * deepest)
  let mut fitted = shape
  let mut met = false
  // The tools that cut the member, each with its part in the zone.
  let cutting : Array[(@brep.Brep, @brep.Brep)] = []
  for r in reach {
    guard boolean_brep(r.0, clip, Intersect) is Some((part, _)) else {
      continue
    }
    guard stock_boolean(step, fitted, part, no_names(part), Cut)
      is Some((cut, _)) else {
      return None
    }
    met = true
    // One whose box is clear of the member's ends nothing; one beside it may.
    if !boxes_apart(brep_of(fitted), part) {
      cutting.push((r.0, part))
    }
    fitted = cut
  }
  if !met {
    return Some(shape)
  }
  // Those whose part reaches back to the member's end, else the nearest past it.
  let mut at_end = []
  for c in cutting {
    if reaches_past(c.1, self.end, -toward, -1.0e-6) {
      at_end.push(c)
    }
  }
  if at_end.is_empty() {
    let mut nearest : (Double, (@brep.Brep, @brep.Brep))? = None
    for c in cutting {
      let level = reach_along(c.1, self.end, toward).0
      if nearest is None || (nearest is Some((l, _)) && level < l) {
        nearest = Some((level, c))
      }
    }
    if nearest is Some((_, c)) {
      at_end = [c]
    }
  }
  let sides = []
  // Those at 60° to rounding: the ones counted, and all that SolidCraft may count.
  let after = []
  let may = []
  for k, c in at_end {
    let others = []
    for j, o in at_end {
      if j != k {
        others.push(o.1)
      }
    }
    let faces = far_faces(c.0, c.1, others, toward, gap)
    let last = if faces.any(x => x.1 && !x.2) {
      None
    } else {
      let hi = reach_along(c.1, self.end, toward).1
      plane_from_normal(self.end + toward.scale(hi - gap), toward)
    }
    sides.append(faces.filter(x => x.1 && !x.2).map(x => x.0))
    let hanging = faces.filter(x => x.2)
    let counted = hanging.filter(x => x.1).map(x => x.0)
    let stands = if counted.is_empty() && last is Some(plane) {
      [plane]
    } else {
      counted
    }
    if hanging.is_empty() {
      sides.append(stands)
    } else {
      after.append(stands)
      may.append(hanging.map(x => x.0))
      if last is Some(plane) {
        may.push(plane)
      }
    }
  }
  guard self.chosen(step, fitted, far, reach) is Some(kept) else { return None }
  let mut kept = kept
  let before = kept.revision
  // Only the sides something of it lies past: a side it lies flush with would leave edges barely apart.
  for k, all in [sides, after] {
    if k == 1 &&
      may.any(side => {
        reaches_past(brep_of(kept), side.origin, side.normal(), 1.0e-3) catch {
          _ => true
        }
      }) &&
      !self.doubts.contains(self.id) {
      self.doubts.push(self.id)
    }
    for side in all {
      if reaches_past(brep_of(kept), side.origin, side.normal(), 1.0e-3) {
        match stock_half(step, kept, side, false, FAR_SIDE) {
          Some(part) => kept = part
          None => return None
        }
      }
    }
  }
  if kept.revision != before && stock_pieces(step, kept).length() > 1 {
    guard self.chosen(step, kept, far, reach) is Some(last) else { return None }
    kept = last
  }
  Some(kept)
}

///|
/// The piece that is kept (`fitted`), dropped when it lies wholly inside the tools.
fn FitEnd::chosen(
  self : FitEnd,
  step : UInt64,
  fitted : Shape,
  far : Bool,
  reach : Array[(@brep.Brep, Double)],
) -> Shape? raise Failure {
  let pieces = stock_pieces(step, fitted)
  if !far {
    for piece in pieces {
      if lies_in(brep_of(piece), self.middle) {
        return Some(piece)
      }
    }
  }
  let far_piece = match pieces {
    [one] => Some(one)
    _ => {
      let mut best : (Double, Shape)? = None
      for piece in pieces {
        let along = -(stock_mass(brep_of(piece)).1 - self.end).dot(self.toward)
        if best is None || (best is Some((most, _)) && along > most) {
          best = Some((along, piece))
        }
      }
      best.map(b => b.1)
    }
  }
  if far {
    return far_piece
  }
  guard far_piece is Some(piece) else { return None }
  // Fitting took the middle away: the piece is kept when it comes out of the tools.
  let mut rest = brep_of(piece)
  for r in reach {
    match boolean_brep(rest, r.0, Cut) {
      Some((left, _)) => rest = left
      None => return None
    }
  }
  Some(piece)
}

///|
/// Each fitted end, in laying order, cut to the members it meets as their plane cuts build them. A
/// piece cut where members cross with nothing left has no body: `dropped`.
fn Stock::fit_members(
  self : Stock,
  ends : Array[Array[@frame.CutEnd?]],
  fits : Array[@frame.Fit],
  made : Array[Shape?],
  crossed : Array[Bool],
  dropped : Array[Bool],
) -> Unit raise Failure {
  let tools : Map[(Int32, Double, Bool), @brep.Brep] = Map([])
  for f in fits {
    let gap = f.gap.unwrap_or(self.gap)
    let coped = f.coped.unwrap_or(self.coped)
    if dropped.get(f.who) == Some(true) {
      continue
    }
    let against = []
    for t in f.against {
      let key = (t, gap, coped)
      let tool = match tools.get(key) {
        Some(tool) => tool
        None => {
          let tool = self.member_tool(ends, t, coped, gap)
          tools[key] = tool
          tool
        }
      }
      against.push(tool)
    }
    guard made.get(f.who) is Some(Some(shape)) else {
      raise Invalid("no member \{f.who}")
    }
    let end = self.fit_end(f.who, f.at_start)
    let far = crossed.get(f.who) == Some(true)
    match end.fitted(self.step, shape, against, gap, far) {
      Some(fitted) => made[f.who] = Some(fitted)
      None if far => {
        made[f.who] = None
        dropped[f.who] = true
      }
      None => raise cut_away(end.id)
    }
  }
}

///|
/// Whether a point lies in the members `tools`: inside one, or on two or more.
fn held(p : @values.Vec3, tools : Array[@brep.Brep]) -> Bool raise Failure {
  let mut on = 0
  for tool in tools {
    let b = outer_box(tool)
    let nearest = @values.vec3(
      fmin(fmax(p.x, b.lo.x), b.hi.x),
      fmin(fmax(p.y, b.lo.y), b.hi.y),
      fmin(fmax(p.z, b.lo.z), b.hi.z),
    )
    if !(p.dist(nearest) <= 1.0e-6) {
      continue
    }
    let mut far = @double.infinity
    for d in face_distances(tool, p) {
      far = fmin(far, d)
    }
    if far <= 1.0e-7 {
      on += 1
    } else if lies_in(tool, p) {
      return true
    }
    if on >= 2 {
      return true
    }
  }
  false
}

///|
/// Whether a point lies near enough member k's line for its tool to reach it.
fn Stock::comes_near(
  self : Stock,
  ends : Array[Array[@frame.CutEnd?]],
  k : Int32,
  p : @values.Vec3,
) -> Bool {
  guard self.members.get(k) is Some(s) else { return false }
  let mut section = 0.0
  for r in self.regions {
    for g in r.outer.segs {
      for q in [g.start(), g.point_at(0.5), g.end()] {
        for at in self.ats {
          section = fmax(section, q.dist(at))
        }
      }
    }
  }
  let mut ext = 0.0
  if ends.get(k) is Some(own) {
    for e in own {
      if e is Some(e) {
        ext = fmax(ext, e.ext)
      }
    }
  }
  @frame.dist_to_seg(p, s.a, s.b) <= 4.0 * section + ext + 1.0
}

///|
/// The chain corners of an Auto frame that stay: one no override names whose section's centre lies in
/// a member of a group or of an earlier frame is not jointed, and both its ends are free. `None` when all stay.
fn Stock::kept_chains(
  self : Stock,
  plan : @frame.Plan,
  centre : @values.Vec2,
  ends : Array[Array[@frame.CutEnd?]],
  earlier : Array[@brep.Brep],
) -> Array[@frame.ChainCorner]? raise Failure {
  guard plan.chained is [first, ..] &&
    plan.ranks.iter().find_first(r => r.who == first.a.0) is Some(rest) else {
    return None
  }
  let grouped = plan.ranks.filter(r => r.group < rest.group).map(r => r.who)
  let tools : Map[Int32, @brep.Brep] = Map([])
  let end = (e : (Int32, Bool)) => {
    self.members.get(e.0).map(s => if e.1 { s.a } else { s.b })
  }
  let kept = []
  for c in plan.chained {
    guard end(c.a) is Some(pa) && end(c.b) is Some(pb) && !c.overridden else {
      kept.push(c)
      continue
    }
    let p = (self.placed)(c.a.0, (pa + pb).scale(0.5)).to_world(centre)
    let own = earlier.copy()
    for k in grouped {
      if self.comes_near(ends, k, p) {
        let tool = match tools.get(k) {
          Some(tool) => tool
          None => {
            let tool = self.member_tool(ends, k, self.coped, 0.0)
            tools[k] = tool
            tool
          }
        }
        own.push(tool)
      }
    }
    if !held(p, own) {
      kept.push(c)
    }
  }
  if kept.length() < plan.chained.length() {
    Some(kept)
  } else {
    None
  }
}

///|
/// Each end cut to fit the members of earlier frames, a free one also this frame's members laid before
/// its own that come near it (`fit_to_earlier`). Which ends that changed.
fn Stock::fit_free_ends(
  self : Stock,
  made : Array[Shape?],
  free : Array[(Int32, Bool, Bool)],
  laid : Array[Int32],
  ends : Array[Array[@frame.CutEnd?]],
  crossed : Array[Bool],
  earlier : Earlier,
) -> Array[(Int32, Bool)] raise Failure {
  let tools : Map[Int32, @brep.Brep] = Map([])
  let place = (k : Int32) => laid.get(k).unwrap_or(@frame.LAST)
  let own_open = @frame.is_open(self.regions)
  // An open section is built on into any earlier member, a closed one only into an open one.
  let rooms = []
  for t in earlier.tubes {
    if own_open || t.open {
      rooms.push((t.a, t.b, t.reach))
    }
  }
  let refitted = []
  for one in free {
    let (m, at_start, is_free) = one
    guard made.get(m) is Some(Some(shape)) else { continue }
    let end = self.fit_end(m, at_start)
    let against = earlier.grown.copy()
    if is_free {
      for k in 0..<self.members.length() {
        if k != m && place(k) < place(m) && self.comes_near(ends, k, end.end) {
          let tool = match tools.get(k) {
            Some(tool) => tool
            None => {
              let tool = self.member_tool(ends, k, self.coped, self.gap)
              tools[k] = tool
              tool
            }
          }
          against.push(tool)
        }
      }
    }
    if against.is_empty() {
      continue
    }
    let far = crossed.get(m) == Some(true)
    let fit = (shape : Shape, against : Array[@brep.Brep]) => {
      match end.fitted(self.step, shape, against, self.gap, far) {
        None if !far => raise cut_away(end.id)
        fitted => fitted
      }
    }
    // A free end fitted to an earlier member reaches its far side first; a closed one that can't be
    // built on is fitted as drawn.
    let reached = if is_free && !earlier.tubes.is_empty() {
      self.reached(m, at_start, shape, rooms) catch {
        Invalid(_) | Kernel(_) if !own_open => shape
        e => raise e
      }
    } else {
      shape
    }
    let fitted = if reached.revision == shape.revision {
      fit(shape, against)
    } else if !own_open {
      // Fitted as drawn, unless its end as drawn meets an open member and the end built on fits
      // differently.
      let plain = fit(shape, against)
      let opens = []
      for k, t in earlier.tubes {
        if t.open {
          opens.push(earlier.grown[k])
        }
      }
      let changed = (fitted : Shape?) => {
        match fitted {
          Some(t) =>
            t.revision != shape.revision &&
            !same_solid(brep_of(t), brep_of(shape))
          None => true
        }
      }
      let meets = if opens.length() == against.length() {
        changed(plain)
      } else {
        changed(fit(shape, opens)) catch {
          Invalid(_) | Kernel(_) => false
          e => raise e
        }
      }
      let built_on = if meets {
        fit(reached, against) catch {
          Invalid(_) | Kernel(_) => None
          e => raise e
        }
      } else {
        None
      }
      match (built_on, plain) {
        (Some(b), Some(p)) =>
          if same_solid(brep_of(b), brep_of(p)) {
            plain
          } else {
            built_on
          }
        (Some(_), None) => built_on
        (None, _) => plain
      }
    } else {
      fit(reached, against)
    }
    // An end built on and then cut by nothing goes back to its body as drawn.
    let fitted = match fitted {
      Some(t) if reached.revision != shape.revision &&
        t.revision == reached.revision => Some(shape)
      fitted => fitted
    }
    if !(fitted is Some(t) && t.revision == shape.revision) &&
      !refitted.contains((m, at_start)) {
      refitted.push((m, at_start))
    }
    made[m] = fitted
  }
  refitted
}

///|
/// Whether two bodies overlap by more than touching faces do.
fn overlap(a : @brep.Brep, b : @brep.Brep) -> Bool raise Failure {
  let (p, q) = (exact_box(a), exact_box(b))
  let width = (l0 : Double, h0 : Double, l1 : Double, h1 : Double) => {
    fmin(h0, h1) - fmax(l0, l1)
  }
  if !(width(p.lo.x, p.hi.x, q.lo.x, q.hi.x) > 1.0e-6 &&
    width(p.lo.y, p.hi.y, q.lo.y, q.hi.y) > 1.0e-6 &&
    width(p.lo.z, p.hi.z, q.lo.z, q.hi.z) > 1.0e-6) {
    return false
  }
  guard boolean_brep(a, b, Intersect) is Some((c, _)) else { return false }
  stock_mass(c).0 > MIN_OVERLAP
}

///|
/// Who is laid where, and what joins whom.
priv struct Laying {
  /// Each member's place in the laying order, and its line.
  place : Array[Int32]
  lines : Array[String]
  joined : Set[(Int32, Int32)]
  /// How far each member reaches from its line.
  reach : Array[Double]
  overrides : Array[@frame.Override]
  /// Those that name an overlap.
  pending : Array[Int32]
  /// The members of earlier frames, laid before any of this one's.
  earlier : Earlier
}

///|
/// The members that still overlap, resolved: of two that nothing joins, the later in the laying order
/// gives way, or the earlier where an override says so. The member giving way is cut by the other's
/// filled shape. One piece left is a notch; of more, the first along the line stays in `made` and the
/// others come back, each with the member that cut it at its start: `-1 - k` for the k-th earlier one.
fn Stock::resolve_overlaps(
  self : Stock,
  made : Array[Shape?],
  ends : Array[Array[@frame.CutEnd?]],
  laying : Laying,
) -> Array[Array[(Int32, Shape)]] raise Failure {
  let n = self.members.length()
  let order = Array::makei(n, i => i)
  order.sort_by((a, b) => {
    let c = laying.place[a].compare(laying.place[b])
    if c != 0 {
      c
    } else {
      a.compare(b)
    }
  })
  let lines = laying.lines
  let cuts : Array[Array[Int32]] = Array::makei(n, _ => [])
  let used = laying.overrides.map(_ => false)
  let earlier = laying.earlier
  for i in order {
    guard made[i] is Some(a) else { continue }
    let s = self.members[i]
    for e, t in earlier.tubes {
      let (p, q) = @frame.closest_on_segments(s.a, s.b, t.a, t.b)
      if !(p.dist(q) > laying.reach[i] + t.reach + 1.0) &&
        overlap(brep_of(a), earlier.grown[e]) {
        cuts[i].push(-1 - e)
      }
    }
  }
  for k, i in order {
    for l in 0..<k {
      let j = order[l]
      let pair = if i < j { (i, j) } else { (j, i) }
      if lines[i] == lines[j] || laying.joined.contains(pair) {
        continue
      }
      let (s, t) = (self.members[i], self.members[j])
      let (p, q) = @frame.closest_on_segments(s.a, s.b, t.a, t.b)
      if p.dist(q) > laying.reach[i] + laying.reach[j] + 1.0 {
        continue
      }
      guard made[i] is Some(a) &&
        made[j] is Some(b) &&
        overlap(brep_of(a), brep_of(b)) else {
        continue
      }
      let mut flip = false
      for o, one in laying.overrides {
        if one.members is [a, b] &&
          ((a == lines[i] && b == lines[j]) || (a == lines[j] && b == lines[i])) {
          used[o] = true
          flip = flip || one.flip
        }
      }
      if flip {
        cuts[j].push(i)
      } else {
        cuts[i].push(j)
      }
    }
  }
  if laying.pending.any(k => used.get(k) == Some(false)) {
    raise Invalid("A corner override is not at a corner of the frame")
  }
  let tools : Map[Int32, @brep.Brep] = Map([])
  let out : Array[Array[(Int32, Shape)]] = Array::makei(n, _ => [])
  let mut members = made.filter(t => t is Some(_)).length()
  for m, by in cuts {
    guard !by.is_empty() && made[m] is Some(shape) else { continue }
    let s = self.members[m]
    let mut pieces : Array[(Int32, Shape)] = [(m, shape)]
    for c in by {
      let tool = match tools.get(c) {
        Some(tool) => tool
        None => {
          let tool = if c < 0 {
            earlier.grown[-1 - c]
          } else {
            self.member_tool(ends, c, self.coped, 0.0)
          }
          tools[c] = tool
          tool
        }
      }
      let names = made_names(tool.faces.map(_ => []), self.step)
      let next = []
      for piece in pieces {
        let (start, shape) = piece
        guard stock_boolean(self.step, shape, tool, names, Cut)
          is Some((cut, changed)) else {
          continue
        }
        if !changed {
          next.push(piece)
          continue
        }
        let along = stock_pieces(self.step, cut).map(t => {
          let b = exact_box(brep_of(t))
          let mid = (b.lo + b.hi).scale(0.5)
          ((mid - s.a).dot(s.b - s.a), t)
        })
        // The first from the drawn start keeps the piece's own start; each other starts at this member.
        along.sort_by((p, q) => p.0.compare(q.0))
        let near = 1.0e-7 * s.a.dist(s.b)
        for k in 1..<along.length() {
          if along[k].0 - along[k - 1].0 <= near && !self.tied.contains(s.id) {
            self.tied.push(s.id)
          }
        }
        for k, t in along {
          next.push((if k == 0 { start } else { c }, t.1))
        }
      }
      pieces = next
      if members + pieces.length() > @frame.MAX_MEMBERS + 1 {
        raise Invalid(@frame.too_many_pieces)
      }
    }
    // A piece wholly past its line's start or end that an earlier member split off sticks out of the
    // frame, and is gone; when every piece lies past, all are kept.
    if pieces.length() > 1 && by.any(c => c < 0) {
      let kept = []
      for piece in pieces {
        let brep = brep_of(piece.1)
        if reaches_past(
            brep,
            s.a,
            (s.b - s.a).normalized().unwrap_or(s.b),
            1.0e-6,
          ) &&
          reaches_past(
            brep,
            s.b,
            (s.a - s.b).normalized().unwrap_or(s.a),
            1.0e-6,
          ) {
          kept.push(piece)
        }
      }
      if !kept.is_empty() {
        pieces = kept
      }
    }
    match pieces {
      [] => made[m] = None
      [first, .. rest] => {
        made[m] = Some(first.1)
        out[m] = rest.to_owned()
        members += rest.length()
      }
    }
  }
  out
}
