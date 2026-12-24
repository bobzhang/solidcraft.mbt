// The members of earlier frames as cutting tools: what a later frame's ends are fitted to. Ported from
// `crates/doc/src/frame_earlier.rs`, and `fit_to_earlier`, `free_corners`, `open_reach` and `same_solid` of
// `crates/doc/src/eval_frame.rs`.
//
// A body is known for a frame's member by the record its frame made of it; the original finds it again by the
// names. The id of a piece cut by a piece of a piece… is not cut short after 16 frames.

///|
/// A place a member's copy may have: the frame it is of, where that is taken, and which member it is.
priv struct TubePose {
  frame : UInt64
  by : Placement
  known : Int32?
}

///|
/// A body found to be a member of an earlier frame, or a copy of one.
priv struct EarlierTube {
  body : String
  id : String
  /// Its frame's members as built together, and which one it is.
  frame : FrameBuilt
  at : Int32
  /// From its frame to this one's component.
  by : Placement
  /// Where its body begins and ends along its line, when its tool is cut to that.
  span : (Double, Double)?
  /// Its line, placed, and how far it reaches from it.
  a : @values.Vec3
  b : @values.Vec3
  reach : Double
  open : Bool
}

///|
/// A frame's members one after another, over its groups built apart.
fn flat_members(built : Array[FrameBuilt]) -> Array[(FrameBuilt, Int32)] {
  let out = []
  for one in built {
    for m in 0..<one.members.length() {
      out.push((one, m))
    }
  }
  out
}

///|
/// How far a member's tool reaches from its line: its section, and its ends built past the line's.
fn FrameBuilt::reach_of(self : FrameBuilt, m : Int32) -> Double {
  let mut ext = 0.0
  if self.jointed.get(m) is Some(ends) {
    for e in ends {
      if e is Some(e) {
        ext = fmax(ext, e.ext)
      }
    }
  }
  @frame.section_reach(
    self.stock.regions,
    self.stock.ats.get(m).unwrap_or(@values.vec2(0.0, 0.0)),
  ) +
  ext
}

///|
/// How much a placement may lengthen a distance: 1 for a rigid move or a mirror, else infinite.
fn lengthening(m : Placement) -> Double {
  let v = [0, 1, 2].map(c => m.axis(c))
  if v.all(v => (v.len() - 1.0).abs() < 1.0e-9) &&
    v[0].dot(v[1]).abs() < 1.0e-9 &&
    v[1].dot(v[2]).abs() < 1.0e-9 &&
    v[2].dot(v[0]).abs() < 1.0e-9 {
    1.0
  } else {
    @double.infinity
  }
}

///|
/// How far along the line `a`…`b` a box, its corners placed by `to`, begins and ends.
fn box_span(
  a : @values.Vec3,
  b : @values.Vec3,
  box : Box,
  to : Placement,
) -> (Double, Double)? {
  guard (b - a).normalized() is Some(d) else { return None }
  let mut from = @double.infinity
  let mut upto = @double.neg_infinity
  for x in [box.lo.x, box.hi.x] {
    for y in [box.lo.y, box.hi.y] {
      for z in [box.lo.z, box.hi.z] {
        let t = (to.point(@values.vec3(x, y, z)) - a).dot(d)
        from = fmin(from, t)
        upto = fmax(upto, t)
      }
    }
  }
  if @values.is_finite(from) && @values.is_finite(upto) {
    Some((from, upto))
  } else {
    None
  }
}

///|
/// A Move step's own transform, `None` when its values don't work out.
fn Run::move_of(self : Run, g : Feature) -> Placement? {
  try {
    let t = self.triple(g.fields.get("translate"), Length)
    let angle = match field(g.fields, "angle") {
      Some(_) => self.value_of(g.fields, "angle", Angle)
      None => 0.0
    }
    let axis = match field(g.fields, "rotate_axis") {
      None => @values.vec3_z
      json => self.triple(json, Unitless)
    }
    let origin = match field(g.fields, "origin") {
      None => @values.vec3_zero
      json => self.point(json)
    }
    Some(Placement::rigid(t, origin, axis, angle))
  } catch {
    _ => None
  }
}

///|
/// The bodies that were frames' members before step `f`, each with the poses it may have, walking the
/// timeline as it was worked out.
fn Run::tracked_members(
  self : Run,
  f : Feature,
) -> Map[String, (UInt64, Array[TubePose])] raise Failure {
  let tracked : Map[String, (UInt64, Array[TubePose])] = Map([])
  let steps = (g : Feature) => {
    list_in(
      g.fields,
      if g.kind == "move" {
        "body_features"
      } else {
        "features"
      },
    ).filter_map(s => whole(Some(s)))
  }
  for g in self.document.features {
    if g.id == f.id {
      break
    }
    if g.suppressed {
      continue
    }
    let made = self.bodies.filter(b => b.feature == g.id).map(b => b.name)
    let mats = match g.kind {
      "frame_member" => {
        if self.frames_left.contains(g.id) {
          raise NotCovered("ends fitted to a frame that can't be rebuilt")
        }
        guard self.frame_builds.get(g.id) is Some(built) else { continue }
        for name in made {
          let known = match
            self.frame_members.search_by(r => {
              r.feature == g.id && r.body == name
            }) {
            // a continuous one has no record: it is the first of its lines
            None => if is_on(g.fields, "continuous") { Some(0) } else { None }
            Some(i) => {
              let r = self.frame_members[i]
              flat_members(built).search_by(m => {
                physical_equal(m.0.stock, r.stock) && m.1 == r.at
              })
            }
          }
          tracked[name] = (
            g.id,
            [{ frame: g.id, by: Placement::identity(), known, }],
          )
        }
        continue
      }
      "move" if !is_on(g.fields, "copy") => {
        let by = self.move_of(g)
        let bodies = g.names("bodies")
        let features = steps(g)
        for name, held in tracked {
          if bodies.contains(name) || features.contains(held.0) {
            // A move that can't be worked out: those bodies' places are no longer known.
            tracked[name] = (
              held.0,
              match by {
                Some(by) => held.1.map(p => { ..p, by: by.times(p.by), })
                None => []
              },
            )
          }
        }
        continue
      }
      "move" =>
        match self.move_of(g) {
          Some(by) => [by]
          None => []
        }
      "pattern" =>
        if g.fields.get("pattern") is Some(Object(p)) {
          self.pattern_places(g, p) catch {
            NotCovered(what) => raise NotCovered(what)
            _ => []
          }
        } else {
          []
        }
      "mirror" if !is_on(g.fields, "combine") => {
        let at = Some(self.plane(g, g.fields.get("plane"), 0, any_frame=true)) catch {
          NotCovered(what) => raise NotCovered(what)
          _ => None
        }
        match at {
          Some(at) => [Placement::reflection(at.plane)]
          None => []
        }
      }
      _ => continue
    }
    // The copies' poses: each source's, moved by each transform, once each.
    let features = steps(g)
    let sources = []
    for held in tracked.values() {
      if features.contains(held.0) {
        sources.append(held.1)
      }
    }
    for name in g.names("bodies") {
      if tracked.get(name) is Some(held) {
        sources.append(held.1)
      }
    }
    let seen : Set[String] = Set([])
    let poses = []
    for p in sources {
      for t in mats {
        let by = t.times(p.by)
        if poses.length() < @frame.MAX_MEMBERS &&
          insert_new(seen, "\{p.frame}|\{by.key()}") {
          poses.push({ frame: p.frame, by, known: None, })
        }
      }
    }
    if !poses.is_empty() {
      for name in made {
        tracked[name] = (g.id, poses)
      }
    }
  }
  tracked
}

///|
/// Every member made before step `f` by a frame, and every moved, mirrored or patterned copy of one
/// (`earlier_tools`), in the order of the bodies.
fn Run::earlier_tubes(
  self : Run,
  f : Feature,
) -> Array[EarlierTube] raise Failure {
  let tracked = self.tracked_members(f)
  let out = []
  guard self.document.component_transform(f.component).inverse() is Some(home) else {
    return out
  }
  for b in self.bodies {
    guard tracked.get(b.name) is Some((_, poses)) && b.shape.brep is Some(brep) else {
      continue
    }
    if b.differs() {
      raise NotCovered("ends fitted to a member that lacks a step")
    }
    let to_f = if b.component == f.component {
      Placement::identity()
    } else {
      home.times(self.world(b))
    }
    let bounds = exact_box(brep)
    for pose in poses {
      if self.earlier_tube(b, brep, bounds, pose, to_f) is Some(tube) {
        out.push(tube)
        break
      }
    }
  }
  out
}

///|
fn Run::earlier_tube(
  self : Run,
  body : Body,
  brep : @brep.Brep,
  bounds : Box,
  pose : TubePose,
  to_f : Placement,
) -> EarlierTube? raise Failure {
  guard self.frame_builds.get(pose.frame) is Some(built) else { return None }
  let members = flat_members(built)
  let m = pose.by
  let near = (lo : Double, x : Double, hi : Double) => {
    lo - 1.0e-6 <= x && x <= hi + 1.0e-6
  }
  let inside = (q : @values.Vec3) => {
    let p = m.point(q)
    near(bounds.lo.x, p.x, bounds.hi.x) &&
    near(bounds.lo.y, p.y, bounds.hi.y) &&
    near(bounds.lo.z, p.z, bounds.hi.z) &&
    lies_in(brep, p)
  }
  let length = (k : Int32) => {
    let (one, at) = members[k]
    one.members[at].a.dist(one.members[at].b)
  }
  let candidates = match pose.known {
    Some(k) => [k]
    // Longest first: a short piece past a crossing may lie wholly inside the member it crosses.
    None => {
      let all = Array::makei(members.length(), k => k)
      all.sort_by((j, k) => {
        let c = length(k).compare(length(j))
        if c != 0 {
          c
        } else {
          j.compare(k)
        }
      })
      all
    }
  }
  let record = self.frame_members.search_by(r => {
    r.feature == body.feature && r.body == body.name
  })
  for k in candidates {
    guard members.get(k) is Some((one, at)) else { continue }
    let line = one.members[at]
    guard one.stock.regions is [region, ..] else { continue }
    let middle = @profile.Region2Geom::interior_point(region)
    let points = [0.25, 0.5, 0.75].map(t => {
      (one.stock.placed)(at, line.a + (line.b - line.a).scale(t)).to_world(
        middle,
      )
    })
    let span = if pose.known is None {
      let mut all = true
      for p in points {
        if !inside(p) {
          all = false
          break
        }
      }
      if !all {
        continue
      }
      None
    } else if one.later[at].is_empty() && inside(points[1]) {
      None
    } else {
      // A piece of a member an overlap split, or one a later step left without its middle.
      let (pa, pz) = (m.point(line.a), m.point(line.b))
      guard box_span(pa, pz, bounds, Placement::identity()) is Some((lo, hi)) else {
        continue
      }
      let len = fmax(pa.dist(pz), @double.min_positive)
      let (p1, p3) = (points[0], points[2])
      let mut found = false
      for share in [0.5, 0.25, 0.75] {
        let t = ((lo + (hi - lo) * share) / len - 0.25) / 0.5
        if inside(p1 + (p3 - p1).scale(t)) {
          found = true
          break
        }
      }
      if !found {
        continue
      }
      Some((0.0, 0.0))
    }
    let by = to_f.times(m)
    let (a, b) = (by.point(line.a), by.point(line.b))
    let span = match span {
      None => None
      Some(_) =>
        match box_span(a, b, bounds, to_f) {
          Some(s) => Some(s)
          None => continue
        }
    }
    return Some({
      body: body.name,
      id: match record {
        Some(i) => "\{body.feature}:\{self.frame_members[i].line}"
        None => body.name
      },
      frame: one,
      at,
      by,
      span,
      a,
      b,
      reach: one.reach_of(at) * lengthening(by),
      open: @frame.is_open(one.stock.regions),
    })
  }
  None
}

///|
/// What tells these members from any others a frame may be fitted to.
fn earlier_key(tubes : Array[EarlierTube]) -> String {
  tubes
  .map(t => {
    let span = match t.span {
      Some((lo, hi)) => "\{bits(lo)},\{bits(hi)}"
      None => ""
    }
    "\{t.body}|\{t.id}|\{t.frame.number}|\{t.at}|\{t.by.key()}|\{span}"
  })
  .join("&")
}

///|
/// The members as cutting tools: each as its frame's corners cut it, its real shape when `coped`, else
/// filled and squared, grown by `gap`. A piece's tool is cut square where its body begins and ends; one
/// that can't be is `None`, not fitted to.
fn earlier_tools(
  tubes : Array[EarlierTube],
  coped : Bool,
  gap : Double,
) -> Array[@brep.Brep?] raise Failure {
  let built : Map[String, @brep.Brep] = Map([])
  let out = []
  for t in tubes {
    let key = "\{t.frame.number}|\{t.at}"
    let tool = match built.get(key) {
      Some(tool) => tool
      None => {
        let tool = t.frame.stock.member_tool(t.frame.jointed, t.at, coped, gap)
        built[key] = tool
        tool
      }
    }
    let placed = if t.by.is_identity() { tool } else { moved_brep(tool, t.by) }
    out.push(
      match t.span {
        None => Some(placed)
        Some((lo, hi)) =>
          Some(between(placed, t, lo, hi)) catch {
            Invalid(_) | Kernel(_) => None
            e => raise e
          }
      },
    )
  }
  out
}

///|
/// A tool cut square to its line at `lo` and `hi` along it (`span`).
fn between(
  tool : @brep.Brep,
  t : EarlierTube,
  lo : Double,
  hi : Double,
) -> @brep.Brep raise Failure {
  guard (t.b - t.a).normalized() is Some(d) else {
    raise Invalid("an earlier tube's line has no length")
  }
  let mut shape = stock_shape(tool, [])
  for one in [(lo, -d), (hi, d)] {
    let side = plane_at(
      t.a + d.scale(one.0),
      one.1,
      "an earlier piece has no span",
    )
    match stock_half(0, shape, side, false, FAR_SIDE) {
      Some(part) => shape = part
      None => raise Invalid("an earlier piece's tool is empty")
    }
  }
  brep_of(shape)
}

///|
/// What a frame's ends are fitted to: earlier members as they are and standing off by the gap, for
/// those that have a tool.
priv struct Earlier {
  tubes : Array[EarlierTube]
  plain : Array[@brep.Brep]
  grown : Array[@brep.Brep]
}

///|
let no_earlier : Earlier = { tubes: [], plain: [], grown: [], }

///|
fn Earlier::of(
  tubes : Array[EarlierTube],
  coped : Bool,
  gap : Double,
) -> Earlier raise Failure {
  if tubes.is_empty() {
    return no_earlier
  }
  let plain = earlier_tools(tubes, coped, 0.0)
  let grown = if gap > 0.0 { earlier_tools(tubes, coped, gap) } else { plain }
  let out : Earlier = { tubes: [], plain: [], grown: [], }
  for k, t in tubes {
    if plain[k] is Some(p) && grown[k] is Some(g) {
      out.tubes.push(t)
      out.plain.push(p)
      out.grown.push(g)
    }
  }
  out
}

///|
/// An Auto frame's corners whose long member's section centre lies in an earlier member are not jointed,
/// unless an override names them.
fn Stock::free_corners(
  self : Stock,
  plan : @frame.Plan,
  centre : @values.Vec2,
  earlier : Earlier,
) -> @frame.Plan raise Failure {
  if earlier.tubes.is_empty() {
    return plan
  }
  let corners = plan.corners.map(c => {
    if c.kind == Auto &&
      !c.overridden &&
      held((self.placed)(c.long.0, c.point).to_world(centre), earlier.plain) {
      { ..c, joint: Free, }
    } else {
      c
    }
  })
  { ..plan, corners, }
}

///|
/// Whether two fits of one end are taken for the same solid: the same box and volume.
fn same_solid(a : @brep.Brep, b : @brep.Brep) -> Bool raise Failure {
  let (p, q) = (exact_box(a), exact_box(b))
  let (u, v) = (stock_mass(a).0, stock_mass(b).0)
  p.lo.dist(q.lo) < 1.0e-6 &&
  p.hi.dist(q.hi) < 1.0e-6 &&
  (u - v).abs() <= 1.0e-7 * fmax(u.abs(), v.abs())
}

///|
/// Member m built on past one end until its whole section box has left the far side of the earlier
/// members `rooms` it ends in (`extend`); the member itself where it meets none.
fn Stock::reached(
  self : Stock,
  m : Int32,
  at_start : Bool,
  shape : Shape,
  rooms : Array[(@values.Vec3, @values.Vec3, Double)],
) -> Shape raise Failure {
  if rooms.is_empty() {
    return shape
  }
  let s = self.member_at(m)
  let (end, toward) = if at_start { (s.a, s.a - s.b) } else { (s.b, s.b - s.a) }
  let own = (self.placed)(m, end)
  let sections = @frame.box_corners(self.regions).map(corners => {
    corners.map(q => own.to_world(q))
  })
  let length = s.a.dist(s.b)
  let reach = @frame.reach_through_rounds(end, toward, sections, rooms, length) catch {
    e =>
      raise Invalid(
        "how far a fitted end reaches can't be measured: \{frame_failure(e).message()}",
      )
  }
  if reach <= 0.0 {
    return shape
  }
  let (from, upto) = if at_start {
    (-reach, 0.0)
  } else {
    (length, length + reach)
  }
  let more = self.member_body(m, self.regions, from, upto)
  match stock_boolean(self.step, shape, brep_of(more), more.faces, Join) {
    Some((joined, _)) => joined
    None => shape
  }
}
