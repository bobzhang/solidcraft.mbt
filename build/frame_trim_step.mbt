// Frame members trimmed or run on to other members, planes, points, lines, faces and bodies. Ported from
// `crates/doc/src/eval_frame_trim.rs`, `finished_ends` and `piece_ends` of `eval_frame.rs`, and `MemberRecord`
// and `EndCut` of `frame.rs` and `frame_corners.rs`; the arithmetic is `frame`'s (`trim.mbt`).
//
// Not covered: a target face that is neither flat nor a cylinder, a surface body as the target, and a
// body that can't be grown by the gap.

///|
/// How a member's end was finished (`EndCut`).
priv enum EndFinish {
  Square
  Cut(@frame.Cut)
  /// Cut to the shape of a member it meets, coped or fitted.
  Fitted
}

///|
fn EndFinish::of(end : @frame.CutEnd?) -> EndFinish {
  match end {
    None => Square
    Some({ cut: Some(cut), .. }) => Cut(cut)
    Some(_) => Fitted
  }
}

///|
/// The ends of a member split where `later` other members overlap it, one for each piece in order: each
/// split end is fitted to the member that cut it.
fn piece_ends(
  ends : (EndFinish, EndFinish),
  later : Int32,
) -> Array[(EndFinish, EndFinish)] {
  Array::makei(later + 1, k => {
    (
      if k == 0 {
        ends.0
      } else {
        Fitted
      },
      if k == later {
        ends.1
      } else {
        Fitted
      },
    )
  })
}

///|
/// A member as the model holds it after the features so far.
priv struct FrameRecord {
  /// The frame, and the member's line.
  feature : UInt64
  line : String
  body : String
  /// The plane each end was trimmed to, its normal out of the member.
  ends : @frame.MemberEnds
  finished : (EndFinish, EndFinish)
  /// The body its frame or a trim gave it: `None` for one coped, which no trim rebuilds.
  built : @brep.Brep?
  stock : Stock
  /// Which of the stock's members it is, or is a piece of.
  at : Int32
  /// The whole line it lies along.
  a : @values.Vec3
  b : @values.Vec3
  /// How far its ends as cut square lie past its line's, and whether an End Cap may go on each.
  shift : (Double, Double)
  open : (Bool, Bool)
}

///|
/// Notes the member just added as body `name`.
fn Run::record_member(
  self : Run,
  f : Feature,
  frame : FrameBuilt,
  at : Int32,
  line : String,
  name : String,
  finished : (EndFinish, EndFinish),
) -> Unit {
  if frame.stock.doubts.contains(frame.members[at].id) &&
    self.find(name) is Some(i) {
    self.leave(i, SIDE_HANGS_ON_ROUNDING)
  }
  if frame.stock.tied.contains(frame.members[at].id) &&
    self.find(name) is Some(i) {
    self.leave(i, ORDER_HANGS_ON_ROUNDING)
  }
  // A piece of a line split where tubes cross (`L>X`) lies along its line L.
  let mut whole_line = frame.members[at]
  let mut longest = -1
  for l in frame.whole_lines {
    if line.strip_prefix(l.id) is Some(rest) &&
      (rest.is_empty() || rest.has_prefix(">")) &&
      l.id.length() >= longest {
      longest = l.id.length()
      whole_line = l
    }
  }
  let built = match self.bodies.last() {
    Some(b) => b.shape.brep
    None => None
  }
  let own = frame.members[at]
  let (start, end) = match frame.jointed.get(at) {
    Some([start, end]) => (start, end)
    _ => (None, None)
  }
  let square = (end : @frame.CutEnd?, p : @values.Vec3) => {
    match ((own.b - own.a).normalized(), end) {
      (Some(dir), Some({ cut: Some(c), .. })) if c.normal.dot(dir).abs() >
        1.0 - 1.0e-9 => (c.origin - p).dot(dir)
      _ => 0.0
    }
  }
  let open = (end : @frame.CutEnd?) => end is (None | Some({ cap: true, .. }))
  self.frame_members.push({
    feature: f.id,
    line,
    body: name,
    ends: (None, None),
    finished,
    built,
    stock: frame.stock,
    at,
    a: whole_line.a,
    b: whole_line.b,
    shift: (square(start, own.a), square(end, own.b)),
    // A piece split off where another tube overlaps it lies along its line, never from its start.
    open: (open(start) && line == own.id, open(end)),
  })
}

///|
/// A member laid out for a trim: its section at its line's start, and what is worked out from it.
priv struct LaidMember {
  region : @values.Region2
  member_ : @frame.StraightMember
}

///|
/// The kernel's refusal of the member on line `line`, worded.
fn member_refused(line : String, why : @frame.MemberRefusal) -> Failure {
  Invalid(
    match why {
      Degenerate => "line `\{line}` has no length"
      RunsAlong => "the end of the member on line `\{line}` runs along it"
      WrongWay =>
        "the member on line `\{line}`: an end plane faces the wrong way"
      TooFar =>
        "the member on line `\{line}` would reach more than \{shown(@frame.MAX_REACH)} mm"
      EndsCross =>
        "trimming leaves nothing of the member on line `\{line}` (its ends cross)"
      FacesAway => "a side faces away from the member on line `\{line}`"
    },
  )
}

///|
fn[T] of_member(
  line : String,
  run : () -> T raise @frame.MemberRefused,
) -> T raise Failure {
  run() catch {
    MemberRefused(why) => raise member_refused(line, why)
  }
}

///|
/// The record's member at its line's start (`laid_member`).
fn FrameRecord::laid(self : FrameRecord) -> LaidMember raise Failure {
  let line = self.line
  let s = self.stock.member_at(self.at)
  let (plane, regions, _) = @frame.along(
    (self.stock.placed)(self.at, s.a),
    self.stock.regions,
    s.b - s.a,
  )
  guard regions is [region, ..] else {
    raise Invalid("the member profile has no area")
  }
  guard (self.b - self.a).normalized() is Some(dir) else {
    raise Invalid("line `\{line}` has no length")
  }
  let plane = {
    ..plane,
    origin: plane.origin - dir.scale((plane.origin - self.a).dot(dir)),
  }
  let box = exact_box(
    prism_of(@values.plane_xy, whole_arcs(region).0, 0.0, 1.0).brep,
  )
  let member_ = of_member(line, () => {
    @frame.StraightMember::along(
      plane,
      self.a,
      self.b,
      @values.vec2(box.lo.x, box.lo.y),
      @values.vec2(box.hi.x, box.hi.y),
    )
  })
  { region, member_, }
}

///|
/// The member's section run along its line, each end square at the line's end or cut in its plane.
fn FrameRecord::stock_between(
  self : FrameRecord,
  laid : LaidMember,
  ends : @frame.MemberEnds,
) -> Shape raise Failure {
  let e = of_member(self.line, () => laid.member_.extent(ends))
  let s = self.stock.member_at(self.at)
  let off = (s.a - self.a).dot(laid.member_.dir)
  let mut made = { ..self.stock, plain: [], }.member_body(
    self.at,
    self.stock.regions,
    e.from - off,
    e.to - off,
  )
  let count = section_segments(laid.region).length()
  for one in [(ends.0, e.cut.0, count), (ends.1, e.cut.1, count + 1)] {
    if one is (Some(plane), true, cap) {
      let cap = if self.stock.numbered { "face:\{cap}" } else { "" }
      match stock_half(self.stock.step, made, plane, false, cap) {
        Some(part) => made = part
        None =>
          raise Invalid(
            "trimming leaves nothing of the member on line `\{self.line}` (its ends cross)",
          )
      }
    }
  }
  made
}

///|
/// Each end as a trim starts from it: the plane of an earlier trim, else as the frame finished it; for an
/// end that is no plane, square at the body's own tip.
fn Run::current_ends(
  self : Run,
  rec : FrameRecord,
  laid : LaidMember,
) -> @frame.MemberEnds raise Failure {
  let dir = laid.member_.dir
  let origin = laid.member_.frame.origin
  let one = (end : @values.Plane?, finish : EndFinish, start : Bool) => {
    if end is Some(_) {
      return end
    }
    match finish {
      Square if !rec.line.contains(">") => None
      Cut(c) => plane_from_normal(c.origin, -c.normal)
      _ => {
        guard self.find(rec.body) is Some(i) else { return None }
        let (lo, hi) = reach_along(brep_of(self.bodies[i].shape), origin, dir)
        let (level, out) = if start { (lo, -dir) } else { (hi, dir) }
        plane_from_normal(origin + dir.scale(level), out)
      }
    }
  }
  (
    one(rec.ends.0, rec.finished.0, true),
    one(rec.ends.1, rec.finished.1, false),
  )
}

///|
/// `body`, a jointed member with its ends now `current`, with its end `k` moved to `end`: cut there where
/// the member reaches past it, else the half nearer that end replaced by stock run out to it (`recut`).
fn FrameRecord::recut(
  self : FrameRecord,
  laid : LaidMember,
  current : @frame.MemberEnds,
  end : @values.Plane,
  k : Int32,
  body : Shape,
  name : String,
) -> Shape raise Failure {
  let step = self.stock.step
  let axis = of_member(self.line, () => laid.member_.axis(current))
  let dir = laid.member_.dir
  let mid = axis.centre + dir.scale((axis.t0 + axis.t1) / 2.0)
  let out = if k == 0 { -dir } else { dir }
  let towards = plane_at(mid, out, "the member's middle plane is degenerate")
  let back = plane_at(mid, -out, "the member's middle plane is degenerate")
  let halves : @frame.MemberEnds = if k == 0 {
    (Some(end), Some(back))
  } else {
    (Some(back), Some(end))
  }
  let other = if k == 0 { current.1 } else { current.0 }
  let make_stock = () => {
    let made = self.stock_between(laid, halves)
    match other {
      Some(other) =>
        match stock_half(step, made, other, false, "") {
          Some(part) => part
          None =>
            raise Failure::Invalid(
              "`\{name}` has no length left between its ends",
            )
        }
      None => made
    }
  }
  // None where the new end lies short of the middle: there is no stock to add, only a cut.
  let stock = Some(make_stock()) catch {
    NotCovered(what) => raise NotCovered(what)
    _ => None
  }
  let now = match (if k == 0 { current.0 } else { current.1 }) {
    Some(now) => now
    None =>
      plane_at(
        axis.centre + dir.scale(if k == 0 { axis.t0 } else { axis.t1 }),
        out,
        "the member's middle plane is degenerate",
      )
  }
  let past = (shape : Shape, plane : @values.Plane) => {
    reaches_past(brep_of(shape), plane.origin, plane.normal(), 1.0e-6)
  }
  let within = match stock {
    Some(stock) => !past(stock, now)
    None => true
  }
  if within && past(body, end) {
    match stock_half(step, body, end, false, "") {
      Some(part) => return part
      None => raise Invalid("trimming leaves nothing of `\{name}`")
    }
  }
  guard stock_half(step, body, towards, false, "") is Some(kept) else {
    raise Invalid("`\{name}` has nothing at its middle")
  }
  let stock = match stock {
    Some(stock) => stock
    None => make_stock()
  }
  let (tool, names) = (brep_of(stock), self.traced_names(stock))
  guard stock_boolean(step, kept, tool, names, Join) is Some((joined, _)) &&
    stock_pieces(step, joined).length() == 1 else {
    raise Invalid("extending `\{name}` doesn't give one solid")
  }
  joined
}

///|
/// The names the faces of a piece of stock have so far.
fn FrameRecord::traced_names(
  self : FrameRecord,
  shape : Shape,
) -> Array[FaceName] raise Failure {
  let brep = brep_of(shape)
  match shape.trace {
    None => shape.faces
    Some(trace) =>
      derived_names(
        trace.paths,
        trace.sources,
        adjacent_faces(brep),
        () => face_middles(brep),
        true,
        self.stock.step,
      )
  }
}

///|
/// What a trim cuts to.
priv enum TrimTool {
  /// A member, by the place of its record, and the side of it asked for.
  Member(Int32, @frame.MemberSide?)
  Flat(@values.Plane)
  Point(@values.Vec3)
  Line(@values.Vec3, @values.Vec3)
  Cope(Cope)
}

///|
/// A body an end is coped to: cut by the surface of one of its faces, extended, or by the whole body.
priv struct Cope {
  shape : Shape
  face : @brep.Surface?
  sheet : Bool
  /// The body's name, and what the target is called in refusals.
  source : String
  name : String
}

///|
/// The place of the record a reference names. The member must be of an earlier frame of the same
/// component, with its body as that frame or an earlier trim left it (`find`).
fn Run::trimmed_member(
  self : Run,
  f : Feature,
  json : Json?,
) -> (Int32, String) raise Failure {
  guard json is Some(Object(r)) &&
    whole(r.get("feature")) is Some(id) &&
    r.get("line") is Some(String(line)) else {
    raise bad_frame("a trim's member")
  }
  let label = self.label(id)
  guard self.document.feature(id) is Some(frame) else {
    raise Unknown("feature `\{label}`")
  }
  if frame.kind != "frame_member" {
    raise Invalid("`\{label}` is not a frame member feature")
  }
  if frame.component != f.component {
    raise Invalid(
      "not supported yet: trimming members of another component (`\{label}`)",
    )
  }
  guard self.frame_members.search_by(m => m.feature == id && m.line == line)
    is Some(at) else {
    raise Unknown(
      "member on line `\{line}` of `\{label}` (it must come earlier in the timeline)",
    )
  }
  let rec = self.frame_members[at]
  guard self.find(rec.body) is Some(i) && self.bodies[i].feature == id else {
    raise Unknown("body `\{rec.body}` (member on line `\{line}` of `\{label}`)")
  }
  let body = self.bodies[i]
  let unchanged = match (body.shape.brep, rec.built) {
    (Some(now), Some(built)) => physical_equal(now, built)
    _ => false
  }
  if body.component != frame.component || !unchanged {
    raise Invalid(
      "`\{rec.body}` was changed after it was made: trim it before the features that change it",
    )
  }
  if !body.missing().is_empty() {
    raise NotCovered("trimming a member that lacks a step")
  }
  (at, line)
}

///|
fn Run::trim_tool(
  self : Run,
  f : Feature,
  json : Json,
) -> TrimTool raise Failure {
  guard json is Object(fields) else { raise bad_frame("a trim's `to`") }
  match text_in(fields, "type") {
    Some("member") => {
      let side : @frame.MemberSide? = match field(fields, "side") {
        None => None
        Some(String("right")) => Some(Right)
        Some(String("left")) => Some(Left)
        Some(String("top")) => Some(Top)
        Some(String("bottom")) => Some(Bottom)
        _ => raise bad_frame("a trim's `side`")
      }
      Member(self.trimmed_member(f, fields.get("member")).0, side)
    }
    Some("plane") => {
      let seat = self.plane(f, fields.get("plane"), 0, any_frame=true)
      if seat.left {
        raise NotCovered("the plane of a face that has moved")
      }
      Flat(seat.plane)
    }
    Some("point") => {
      let p = self.spot(f, fields.get("point")) catch {
        NotCovered(what) => raise NotCovered(what)
        e => raise Invalid("the point to trim to is gone (\{e.message()})")
      }
      if !p.is_finite() {
        raise Invalid("the point to trim to is not a finite point")
      }
      Point(p)
    }
    Some("line") => {
      let (kind, _) = reference(fields.get("line"))
      let (line, _) = self.line(f, fields.get("line")) catch {
        NotCovered(what) => raise NotCovered(what)
        e =>
          raise Invalid(
            if kind == "edge" {
              "the edge to trim to is not a straight line (\{e.message()})"
            } else {
              "the line to trim to is gone (\{e.message()})"
            },
          )
      }
      Line(line.origin, line.dir)
    }
    Some("surface") => {
      let (kind, face) = reference(fields.get("surface"))
      if kind != "face" {
        raise NotCovered("trimming to a surface picked like this")
      }
      let hit = self.found_face(f, face) catch {
        NotCovered(what) => raise NotCovered(what)
        e => raise Invalid("the face to trim to is gone (\{e.message()})")
      }
      Cope({
        shape: hit.body.shape,
        face: Some(hit.face.surface),
        sheet: hit.body.is_surface(),
        source: hit.body.name,
        name: "the face of `\{hit.body.name}`",
      })
    }
    Some("body") => {
      let name = text_in(fields, "body").unwrap_or("")
      guard self.find(name) is Some(i) else { raise Unknown("body `\{name}`") }
      let body = self.bodies[i]
      if body.shape.brep is None {
        raise Invalid(
          "not supported yet: trimming to the mesh body `\{body.name}`",
        )
      }
      if !body.missing().is_empty() {
        raise NotCovered("trimming to a body that lacks a step")
      }
      Cope({
        shape: body.shape,
        face: None,
        sheet: body.is_surface(),
        source: body.name,
        name: "`\{body.name}`",
      })
    }
    _ => raise bad_frame("a trim's `to`")
  }
}

///|
/// Which refusal of the trim's arithmetic is told how.
fn trim_refusal(
  why : @frame.TrimRefusal,
  line : String,
  name : String,
  tools : Array[TrimTool],
  tool_of : (Int32) -> Int32,
  records : Array[FrameRecord],
) -> Failure {
  match why {
    Member(target=None, why~) => member_refused(line, why)
    Member(target=Some(k), why~) =>
      match (tools.get(tool_of(k)), why) {
        (Some(Member(at, _)), FacesAway) =>
          Invalid(
            "that side of `\{records[at].body}` faces away from the member trimmed to it",
          )
        (Some(Member(at, _)), why) => member_refused(records[at].line, why)
        (Some(Line(_)), RunsAlong) =>
          Invalid(
            "the line runs along `\{name}`, so it gives no end: pick a line across it",
          )
        (_, why) => member_refused(line, why)
      }
    SameEnd(first~, second~, end~) =>
      Invalid(
        "targets \{tool_of(first) + 1} and \{tool_of(second) + 1} both trim the \{end_word(end)} of `\{name}` (trim them in separate features)",
      )
    MeetsNone => Invalid("`\{name}` meets none of the targets")
  }
}

///|
fn end_word(end : Int32) -> String {
  if end == 0 {
    "start"
  } else {
    "end"
  }
}

///|
const MAX_TRIM_TARGETS : Int32 = 256

///|
const MAX_TRIM_GAP : Double = 1000.0

///|
/// A Trim/Extend: each member rebuilt with the end that meets each target moved to it, `gap` short of it
/// (`trim`).
fn Run::frame_trim_step(self : Run, f : Feature) -> Unit raise Failure {
  let before = self.frame_members.copy()
  // A step that fails changes nothing.
  errdefer {
    self.frame_members.clear()
    self.frame_members.append(before)
  }
  self.trim_members(f)
}

///|
fn Run::trim_members(self : Run, f : Feature) -> Unit raise Failure {
  f.only("a frame trim", ["members", "to", "end", "gap"])
  let members = list_in(f.fields, "members")
  let to = list_in(f.fields, "to")
  if members.is_empty() || members.length() > @frame.MAX_MEMBERS {
    raise Invalid("a trim takes 1…\{@frame.MAX_MEMBERS} members")
  }
  if to.is_empty() || to.length() > MAX_TRIM_TARGETS {
    raise Invalid("a trim takes 1…\{MAX_TRIM_TARGETS} targets")
  }
  let gap = if field(f.fields, "gap") is Some(_) {
    self.value_of(f.fields, "gap", Length)
  } else {
    0.0
  }
  if !(gap >= 0.0 && gap <= MAX_TRIM_GAP) {
    raise Invalid("the gap must be 0…\{shown(MAX_TRIM_GAP)} mm")
  }
  let end : @frame.MovedEnd = match field(f.fields, "end") {
    None | Some(String("auto")) => Nearer
    Some(String("start")) => Start
    Some(String("end")) => End
    _ => raise bad_frame("a trim's `end`")
  }
  let tools = to.map(t => self.trim_tool(f, t))
  let seen : Set[(Int32, String)] = Set([])
  for r in members {
    let (at, line) = self.trimmed_member(f, Some(r))
    if seen.contains((at, line)) {
      raise Invalid(
        "member `\{line}` of \{self.label(self.frame_members[at].feature)} is listed twice",
      )
    }
    seen.insert((at, line))
    let rec = self.frame_members[at]
    self.trim_one(f, at, rec, rec.laid(), tools, end, gap)
  }
}

///|
fn Run::trim_one(
  self : Run,
  f : Feature,
  at : Int32,
  rec : FrameRecord,
  laid : LaidMember,
  tools : Array[TrimTool],
  end : @frame.MovedEnd,
  gap : Double,
) -> Unit raise Failure {
  let current = self.current_ends(rec, laid)
  // Its own ends are checked before its targets.
  of_member(rec.line, () => laid.member_.axis(current)) |> ignore
  let targets : Array[@frame.TrimTarget] = []
  let index = []
  let copes = []
  for k, tool in tools {
    match tool {
      Cope(c) => {
        copes.push(c)
        continue
      }
      Member(other, side) => {
        if other == at {
          raise Invalid("`\{rec.body}` can't be trimmed to itself")
        }
        // A target's ends as they are now, as its own.
        let r = self.frame_members[other]
        let target = r.laid()
        targets.push(
          Side(target=target.member_, ends=self.current_ends(r, target), side~),
        )
      }
      Flat(plane) => targets.push(ToPlane(plane))
      Point(p) => targets.push(ToPoint(p))
      Line(at, along) => targets.push(ToLine(at~, along~))
    }
    index.push(k)
  }
  let cuts : (@frame.EndPlane?, @frame.EndPlane?) = if targets.is_empty() {
    (None, None)
  } else {
    laid.member_.trim(current, end, targets, gap) catch {
      TrimRefused(why) =>
        raise trim_refusal(
          why,
          rec.line,
          rec.body,
          tools,
          k => index.get(k).unwrap_or(k),
          self.frame_members,
        )
    }
  }
  let ends : FixedArray[@values.Plane?] = [current.0, current.1]
  let moved = [cuts.0 is Some(_), cuts.1 is Some(_)]
  let cut_plane = (c : @frame.EndPlane) => {
    plane_at(c.origin, c.normal, "the cut plane is degenerate")
  }
  for k, cut in [cuts.0, cuts.1] {
    if cut is Some(cut) {
      ends[k] = Some(cut_plane(cut))
    }
  }
  // Each coped end is run on past its target, then cut there. The record keeps the ends as they were
  // before: a coped end is no plane.
  let before : @frame.MemberEnds = (ends[0], ends[1])
  let runs = []
  for c in copes {
    if rec.body == c.source {
      raise Invalid("`\{rec.body}` can't be trimmed to itself")
    }
    let box = exact_box(brep_of(c.shape))
    let grow = @values.vec3(gap, gap, gap)
    let run = of_member(rec.line, () => {
      laid.member_.run_on(
        (ends[0], ends[1]),
        end,
        box.lo - grow,
        box.hi + grow,
        @profile.Region2Geom::interior_point(laid.region),
      )
    })
    if moved[run.which] {
      raise Invalid(
        "two targets both trim the \{end_word(run.which)} of `\{rec.body}` (trim them in separate features)",
      )
    }
    moved[run.which] = true
    ends[run.which] = Some(cut_plane(run.cut))
    runs.push((c, run))
  }
  guard self.document.feature(rec.feature) is Some(frame) else {
    raise Unknown("feature `\{self.label(rec.feature)}`")
  }
  // An unjointed member is its stock, rebuilt between its ends; a jointed one is cut where it is.
  let unjointed = !rec.line.contains(">") &&
    corner_named(field(frame.fields, "corner")).is_none() &&
    list_in(frame.fields, "corners").is_empty() &&
    !is_on(frame.fields, "fit_ends") &&
    !is_on(frame.fields, "coped")
  guard self.find(rec.body) is Some(i) else {
    raise Unknown("body `\{rec.body}`")
  }
  let mut shape = if unjointed {
    rec.stock_between(laid, (ends[0], ends[1]))
  } else {
    let mut shape = self.bodies[i].shape
    for k in 0..<2 {
      if moved[k] && ends[k] is Some(end) {
        shape = rec.recut(laid, current, end, k, shape, rec.body)
      }
    }
    shape
  }
  for run in runs {
    shape = self.coped(f, rec, shape, run.0, gap, run.1)
  }
  // Its faces keep the names the frame gave them.
  self.change(i, self.named_member(frame, rec.body, rec.line, shape))
  self.frame_members[at] = {
    ..rec,
    ends: if runs.is_empty() {
      (ends[0], ends[1])
    } else {
      before
    },
    built: if runs.is_empty() {
      self.bodies[i].shape.brep
    } else {
      None
    },
  }
}

///|
/// A member coped to a target: cut by its face's surface, extended, or by the whole body, keeping the piece
/// that holds `run.keep` (`cope`).
fn Run::coped(
  self : Run,
  f : Feature,
  rec : FrameRecord,
  shape : Shape,
  target : Cope,
  gap : Double,
  run : @frame.RunOn,
) -> Shape raise Failure {
  let step = rec.stock.step
  let across = () => {
    Failure::Invalid(
      "\{target.name} doesn't cut across `\{rec.body}`: it must reach across the member's whole section",
    )
  }
  let pieces = match target.face {
    Some(surface) =>
      match flat_side(surface) {
        Some((point, normal)) => {
          // With a gap, the target moved towards the piece kept.
          let side = (run.keep - point).dot(normal)
          let at = point + normal.scale(if side < 0.0 { -gap } else { gap })
          let plane = plane_at(at, normal, "the target's plane is degenerate")
          let out = []
          for positive in [true, false] {
            if stock_half(step, shape, plane, positive, "") is Some(half) {
              out.append(stock_pieces(step, half))
            }
          }
          out
        }
        None => rec.cut_by_cylinder(shape, surface, gap, run)
      }
    None => {
      if target.sheet {
        raise NotCovered("trimming to a surface body")
      }
      let mut left = shape
      for tool in self.gap_tools(f, target, gap, run) {
        match stock_boolean(step, left, tool, no_names(tool), Cut) {
          Some((made, _)) => left = made
          None =>
            raise Invalid(
              "coping to \{target.name} leaves nothing of `\{rec.body}`",
            )
        }
      }
      stock_pieces(step, left)
    }
  }
  if pieces.length() < 2 {
    raise across()
  }
  for piece in pieces {
    let brep = brep_of(piece)
    if lies_in(brep, run.keep) {
      if lies_in(brep, run.past) {
        raise across()
      }
      return piece
    }
  }
  raise Invalid(
    "coping to \{target.name} leaves nothing of `\{rec.body}` near its other end",
  )
}

///|
/// What is cut out of a member coped to a whole body: the body, or the body grown by the gap; one that
/// can't be grown is cut out again by copies of itself moved off its flat faces and the corners between
/// them, or, without a flat face, moved back along the member by the gap.
fn Run::gap_tools(
  self : Run,
  f : Feature,
  target : Cope,
  gap : Double,
  run : @frame.RunOn,
) -> Array[@brep.Brep] raise Failure {
  let brep = brep_of(target.shape)
  if !(gap > 0.0) {
    return [brep]
  }
  let every = Array::makei(brep.faces.length(), k => k)
  let grown = Some(
    self.grown(f, target.shape, every, { offset: gap, round: None, faces: [], }),
  ) catch {
    _ => None
  }
  if grown is Some(grown) {
    return [brep_of(grown)]
  }
  let normals = []
  for shell in brep.shells {
    if shell is Faces(faces~, ..) {
      for use_ in faces {
        if brep.faces.get(use_.face) is Some(face) &&
          flat_side(face.surface) is Some((_, normal)) &&
          normal.normalized() is Some(n) {
          normals.push(if use_.forward { n } else { -n })
        }
      }
    }
  }
  let moved = by => moved_brep(brep, Placement::translation(by))
  let moves = @frame.cope_gap_moves(normals, gap)
  if moves.is_empty() {
    return [moved(-run.cut.normal.scale(gap))]
  }
  [brep, ..moves.map(moved)]
}

///|
/// The pieces of a member either side of a cylinder's whole surface.
fn FrameRecord::cut_by_cylinder(
  self : FrameRecord,
  shape : Shape,
  surface : @brep.Surface,
  gap : Double,
  run : @frame.RunOn,
) -> Array[Shape] raise Failure {
  guard analytic_of(surface) is Some(Round(at, axis, radius)) else {
    raise NotCovered("trimming to a curved face that isn't a cylinder's")
  }
  guard axis.normalized() is Some(axis) else {
    raise Invalid("the target's axis is degenerate")
  }
  let step = self.stock.step
  let from = run.keep - at
  let away = (from - axis.scale(from.dot(axis))).len()
  // With a gap, the target moved towards the piece kept.
  let radius = if away < radius { radius - gap } else { radius + gap }
  if !(radius > 1.0e-9) {
    raise NotCovered("a gap that a round target's radius doesn't leave")
  }
  let brep = brep_of(shape)
  let (lo, hi) = box_corner_levels(finite_box(brep), at, axis)
  let room = 1.0 + (hi - lo)
  let plane = plane_at(at, axis, "the target's axis is degenerate")
  let round : @values.Region2 = {
    outer: {
      segs: [
        Arc(
          center=@values.vec2(0.0, 0.0),
          radius~,
          start=0.0,
          sweep=@values.TAU,
        ),
      ],
    },
    holes: [],
  }
  let tool = prism_of(plane, round, lo - room, hi + room).brep
  let out = []
  for kind in [BooleanKind::Cut, Intersect] {
    if stock_boolean(step, shape, tool, no_names(tool), kind) is Some((made, _)) {
      out.append(stock_pieces(step, made))
    }
  }
  out
}
