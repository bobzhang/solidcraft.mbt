// Structural members: one body per straight line of a sketch, or between two points, along a profile.
// Ported from `crates/doc/src/eval_frame.rs` (`evaluate_members`, `built`, `layout`, `placed_profile`,
// `segments`, `member_lines`, `pair_lines`, `names_with`, `group_names_with`, `profile_regions`,
// `material`) and from `ProfileSpec`, `MemberGroup`, `check_group_options` and `group_features` of
// `crates/doc/src/frame.rs`; `read_coped` and `CornerOverride` of `frame_corners.rs`.
//
// Members along arcs and continuous members are `frame_paths.mbt`'s. Ends fitted to the members
// of an earlier frame are in frame_earlier.mbt.

///|
/// The fields a frame member has here.
let frame_fields : Array[String] = [
  "path_sketch", "lines", "continuous", "profile", "anchor", "locate", "corner",
  "flip", "fit_ends", "coped", "corners", "gap", "angle", "mirror", "up", "body_name",
  "names", "pairs", "next_pair", "groups", "turns", "section_face_order",
]

///|
/// Lines whose members share a placement on the profile (`MemberGroup`).
priv struct MemberGroup {
  lines : Array[String]
  anchor : @frame.Anchor
  locate : (Double, Double)?
  angle : Double
  mirror : Bool
  body_name : String?
}

///|
/// What a frame is laid out from.
priv struct FrameLayout {
  members : Array[@frame.Member]
  drawn : @frame.DrawnLines
  regions : Array[@values.Region2]
  description : String
  /// Each line's profile point on it and turn about it, and its own further turn.
  placing : Map[String, (@values.Vec2, Double)]
  turns : Map[String, Double]
  centre : @values.Vec2
  up : @frame.UpAxis
}

///|
/// A frame's members as built: each one's body and the pieces split off it, each with the member that
/// cut it at its start.
priv struct FrameBuilt {
  members : Array[@frame.Member]
  /// The line of each, and of which line and crossing a later piece is.
  lines : Array[String]
  parts : Array[(Int32, Int32)?]
  made : Array[Shape?]
  later : Array[Array[(Int32, Shape)]]
  stock : Stock
  /// How each member's two ends were finished, and the lines before any was cut.
  finished : Array[(EndFinish, EndFinish)]
  whole_lines : Array[@frame.Member]
  /// Each member's cut ends with every corner jointed, as a later frame takes it for a tool.
  jointed : Array[Array[@frame.CutEnd?]]
  /// The earlier members it was fitted to, by body name and id.
  earlier : Array[(String, String)]
  /// Tells this build from any other: one kept and taken again keeps its number.
  number : Int32
}

///|
/// The last number given to a frame built.
let frames_built : Ref[Int32] = Ref(0)

///|
fn trimmed(text : String?) -> String? {
  match text {
    Some(t) if !t.trim().is_empty() => Some(t.trim().to_owned())
    _ => None
  }
}

///|
fn bad_frame(what : String) -> Failure {
  Invalid("damaged design: \{what}")
}

///|
fn corner_named(json : Json?) -> @frame.CornerType raise Failure {
  match json {
    None | Some(Null) => Plain
    Some(String(name)) =>
      match @frame.CornerType::named(name) {
        Some(kind) => kind
        None => raise bad_frame("a frame's corner type `\{name}`")
      }
    _ => raise bad_frame("a frame's corner type")
  }
}

///|
/// The groups of a frame member (`member_groups`); `None` for one without `groups`, whose own fields
/// are its one group.
fn Run::member_group(
  self : Run,
  fields : Map[String, Json],
) -> MemberGroup raise Failure {
  let lines = match field(fields, "lines") {
    None => []
    Some(ids) =>
      match texts(ids) {
        Some(ids) => ids
        None => raise bad_frame("a frame's `lines`")
      }
  }
  let anchor : @frame.Anchor = match field(fields, "anchor") {
    None => Origin
    Some(String(name)) =>
      match @frame.Anchor::named(name) {
        Some(anchor) => anchor
        None => raise bad_frame("a frame's `anchor`")
      }
    _ => raise bad_frame("a frame's `anchor`")
  }
  let locate = match field(fields, "locate") {
    None => None
    Some(Array([Number(x, ..), Number(y, ..)])) => {
      if !(@frame.within_profile_size(x) && @frame.within_profile_size(y)) {
        raise Invalid(
          "frame member `locate` must be two finite lengths within \{@frame.plain(@frame.MAX_PROFILE_SIZE)} mm",
        )
      }
      Some((x, y))
    }
    _ => raise bad_frame("a frame's `locate`")
  }
  let angle = if field(fields, "angle") is Some(_) {
    self.value_of(fields, "angle", Angle)
  } else {
    0.0
  }
  {
    lines,
    anchor,
    locate,
    angle,
    mirror: is_on(fields, "mirror"),
    body_name: trimmed(text_in(fields, "body_name")),
  }
}

///|
/// Refuses groups with what they can't be combined with (`check_group_options`).
fn check_groups(
  f : Feature,
  groups : Array[MemberGroup],
  joined : Bool,
) -> Unit raise Failure {
  let on = (name : String) => field(f.fields, name) is Some(_)
  if !on("path_sketch") {
    raise Invalid("frame member groups need a frame sketch")
  }
  if !list_in(f.fields, "pairs").is_empty() {
    raise Invalid(
      "not supported yet: frame member groups with point pairs; use a separate Frame Member for pairs",
    )
  }
  if joined && groups.any(g => g.mirror != groups[0].mirror) {
    raise Invalid(
      "not supported yet: corners between mirrored and unmirrored frame member groups; turn the group with `angle` instead of mirroring it",
    )
  }
  if !joined &&
    (
      is_on(f.fields, "flip") ||
      is_on(f.fields, "fit_ends") ||
      is_on(f.fields, "coped") ||
      on("gap")
    ) {
    raise Invalid(
      "frame member groups take flip, fit_ends, coped and gap only with a corner type or corner overrides",
    )
  }
  if !list_in(f.fields, "lines").is_empty() ||
    (on("anchor") && !(field(f.fields, "anchor") is Some(String("origin")))) ||
    on("locate") ||
    on("angle") ||
    is_on(f.fields, "mirror") ||
    on("body_name") {
    raise Invalid(
      "frame member groups keep lines and placement inside each group, not beside groups",
    )
  }
  let total = groups.fold(init=0, (n, g) => n + g.lines.length())
  if groups.length() > @frame.MAX_MEMBERS || total > @frame.MAX_MEMBERS {
    raise too_many_members()
  }
  let seen : Set[String] = Set([])
  for i, g in groups {
    if groups.length() > 1 && g.lines.is_empty() {
      raise Invalid("group \{i + 1} has no lines")
    }
    for l in g.lines {
      if !insert_new(seen, l) {
        raise Invalid("line `\{l}` is in two groups")
      }
    }
  }
}

///|
fn too_many_members() -> Failure {
  Invalid("at most \{@frame.MAX_MEMBERS} members in one feature")
}

///|
/// The profile of a library section (`ProfileSpec`).
fn Run::library_profile(
  self : Run,
  json : Json?,
) -> (@frame.Profile, String) raise Failure {
  guard json is Some(Object(spec)) else { raise bad_frame("a frame's profile") }
  let size = match spec.get("size") {
    None => None
    Some(String(t)) if !t.trim().is_empty() &&
      t.trim().length() <= @frame.MAX_SIZE_NAME => Some(t.trim().to_owned())
    _ =>
      raise Invalid(
        "`size` must be a standard size's name, such as `RSC 203x89` (at most \{@frame.MAX_SIZE_NAME} characters)",
      )
  }
  if size is Some(name) && spec.keys().all(k => k is ("kind" | "size")) {
    guard @frame.find_size(name) is Some(found) else {
      raise Invalid(
        "unknown size `\{name}` (frame.profile.list lists the standard sizes)",
      )
    }
    match spec.get("kind") {
      None => ()
      Some(String(k)) if k == found.kind => ()
      _ => raise Invalid("size `\{found.name}` is a \{found.kind} profile")
    }
    return (found.profile, found.name)
  }
  guard spec.get("kind") is Some(String(kind)) else {
    raise Invalid(
      "a profile needs `kind` (bar, round_bar, rect_tube, round_tube, angle, channel or i_beam) or `size`",
    )
  }
  guard @frame.profile_dimensions(kind) is Some((required, optional)) else {
    raise Invalid(
      "unknown profile kind `\{kind}` (bar, round_bar, rect_tube, round_tube, angle, channel or i_beam)",
    )
  }
  let names = []
  for name, v in spec {
    if name is ("kind" | "size") {
      continue
    }
    if !required.contains(name) && !optional.contains(name) {
      raise Invalid("a \{kind} profile has no dimension `\{name}`")
    }
    if !(v is Number(_, ..)) &&
      !(v is String(t) && !t.trim().is_empty() && t.length() <= 4096) {
      raise Invalid("profile `\{name}` must be a number or an expression")
    }
    names.push(name)
  }
  for name in required {
    if !names.contains(name) {
      raise Invalid("a \{kind} profile needs `\{name}`")
    }
  }
  names.sort()
  let dims : Map[String, Double] = Map([])
  for name in names {
    let angle = name == "flange_slope"
    let v = self.value_of(spec, name, if angle { Angle } else { Length }) catch {
      e => raise Failure::Invalid("profile `\{name}`: \{e.message()}")
    }
    // A profile holds its angles in degrees, as they are typed.
    let v = match spec.get(name) {
      Some(String(_)) if angle => @frame.to_degrees(v)
      Some(Number(_, ..)) if angle => @frame.to_degrees(@frame.to_radians(v))
      _ => v
    }
    if !@values.is_finite(v) {
      raise Invalid(
        "profile `\{name}` is not a finite \{if angle { "angle" } else { "length" }}",
      )
    }
    dims[name] = v
  }
  let profile = @frame.Profile::of(kind, dims) catch {
    e => raise frame_failure(e)
  }
  (profile, size.unwrap_or(profile.description()))
}

///|
/// The material of a profile sketch: of what was drawn, each profile inside an even number of others'
/// outlines (`material`).
fn sketch_material(ss : Solved) -> Array[@values.Region2] raise Failure {
  let drawn = @regions.find_drawn_profiles(ss.sketch)
  let ps = @regions.without_text_counters(
    ss.sketch,
    if drawn.is_empty() {
      ss.profiles
    } else {
      drawn
    },
  )
  if ps.is_empty() {
    raise no_closed_profiles(ss)
  }
  let rings = ps.map(p => {
    p.region.outer.segs.fold(init=[], (all, s) => {
      let points = @profile.Seg2Geom::polyline(s, 1.0e-3)
      for k in 0..<(points.length() - 1) {
        all.push(points[k])
      }
      all
    })
  })
  let out = []
  for i, p in ps {
    let at = p.region.interior_point()
    let mut depth = 0
    for j, ring in rings {
      if j != i && inside_outline(ring, at) {
        depth += 1
      }
    }
    if depth % 2 == 0 {
      out.push(p.region)
    }
  }
  out
}

///|
/// A member's profile, one piece of material, what its members are named after, and its own origin.
fn Run::member_profile(
  self : Run,
  f : Feature,
) -> (@values.Region2, String, @values.Vec2) raise Failure {
  guard f.fields.get("profile") is Some(Object(profile)) else {
    raise bad_frame("a frame member without a profile")
  }
  let (regions, description, origin) = match profile.get("source") {
    Some(String("library")) => {
      let (p, name) = self.library_profile(profile.get("profile"))
      let region = p.region() catch { e => raise frame_failure(e) }
      ([region], name, p.origin())
    }
    Some(String("sketch")) => {
      let ss = self.sketch_for(
        f,
        whole(profile.get("sketch")).unwrap_or(0),
        own=true,
      )
      let picked = match field(profile, "profiles") {
        None => sketch_material(ss)
        Some({ "type": "all", .. }) => sketch_material(ss)
        pick => {
          let notes = []
          let picked = select_profiles(ss, Pick::read(pick, 0), notes)
          self.notes.append(notes)
          picked
        }
      }
      (@regions.merge_regions(picked), ss.name, @values.vec2(0.0, 0.0))
    }
    _ => raise bad_frame("a frame's profile of an unknown source")
  }
  match regions {
    [region] => (region, description, origin)
    [] => raise Invalid("the member profile has no area")
    several =>
      raise Invalid(
        "the member profile is \{several.length()} separate pieces (pick one with `profiles`)",
      )
  }
}

///|
/// A curve of a 3D sketch as a straight line, where it is one.
fn space_line(curve : PathCurve) -> (@values.Vec3, @values.Vec3)? raise Failure {
  let part = curve.part()
  match (part.spans, part.points) {
    ([Line(a~, b~)], _) => Some((a, b))
    ([], [a, b]) => Some((a, b))
    _ => None
  }
}

///|
/// The lines asked for of a frame's sketch, or every straight line drawn in it, as `f` sees them
/// (`member_lines`), and each one's place in the drawing order.
fn Run::sketch_members(
  self : Run,
  f : Feature,
  sketch : UInt64,
  ids : Array[String],
) -> (Array[@frame.Member], Array[Int32], Solved) raise Failure {
  let ss = self.sketch_for(f, sketch)
  let sk = ss.sketch
  let out : Array[@frame.Member] = []
  let drawn = []
  let planar = (i : Int32) => {
    guard sk.curves.get(i) is Some(c) &&
      c.kind is Line(..) &&
      @sketch.line_or_arc_seg(sk, i) is Some(Line(a~, b~)) else {
      return None
    }
    Some((ss.plane.to_world(a), ss.plane.to_world(b)))
  }
  let wire = (id : String) => {
    match self.read_curves(f, [(sketch, id)], Live) {
      [curve] => space_line(curve)
      _ => None
    }
  }
  let count = sk.curves.length()
  if ids.is_empty() {
    for i, c in sk.curves {
      if !c.construction &&
        !c.centerline &&
        c.link is None &&
        planar(i) is Some((a, b)) &&
        a.dist(b) > MIN_MEMBER {
        out.push({ id: c.id, a, b, })
        drawn.push(i)
      }
    }
    for i, w in sk.wires {
      if w.link is None && wire(w.id) is Some((a, b)) && a.dist(b) > MIN_MEMBER {
        out.push({ id: w.id, a, b, })
        drawn.push(count + i)
      }
    }
    if out.is_empty() {
      raise Invalid("\{ss.name} has no lines for members")
    }
    if out.length() > @frame.MAX_MEMBERS {
      raise Invalid(
        "at most \{@frame.MAX_MEMBERS} members in one feature (pick the lines)",
      )
    }
    return (out, drawn, ss)
  }
  if ids.length() > @frame.MAX_MEMBERS {
    raise too_many_members()
  }
  let seen : Set[String] = Set([])
  for id in ids {
    if !insert_new(seen, id) {
      raise Invalid("line `\{id}` is listed twice")
    }
    let (line, place) = match sk.wires.search_by(w => w.id == id) {
      Some(i) => (wire(id), count + i)
      None => {
        guard sk.curve_index(id) is Some(i) else {
          raise Unknown("line `\{id}` in \{ss.name}")
        }
        (planar(i), i)
      }
    }
    guard line is Some((a, b)) else {
      raise Invalid("`\{id}` is not a straight line or an exact circular arc")
    }
    if !(a.dist(b) > MIN_MEMBER) {
      raise Invalid("line `\{id}` has no length")
    }
    out.push({ id, a, b, })
    drawn.push(place)
  }
  (out, drawn, ss)
}

///|
/// The least length of a member (`MIN_LENGTH`).
const MIN_MEMBER : Double = 1.0e-6

///|
/// Each pair's ends, its points found again.
fn Run::pair_members(
  self : Run,
  f : Feature,
) -> Array[@frame.Member] raise Failure {
  let pairs = list_in(f.fields, "pairs")
  if pairs.length() > @frame.MAX_MEMBERS {
    raise too_many_members()
  }
  pairs.map(pair => {
    guard pair is Object(pair) && pair.get("id") is Some(String(id)) else {
      raise bad_frame("a frame's `pairs`")
    }
    let end = (name : String, which : String) => {
      let p = self.spot(f, pair.get(name)) catch {
        NotCovered(what) => raise Failure::NotCovered(what)
        e =>
          raise Failure::Invalid(
            "\{id}: its \{which} point is gone (\{e.message()})",
          )
      }
      if !p.is_finite() {
        raise Failure::Invalid(
          "\{id}: its \{which} point is not a finite point",
        )
      }
      p
    }
    let a = end("a", "first")
    let b = end("b", "second")
    if !(a.dist(b) > MIN_MEMBER) {
      raise Failure::Invalid(
        "\{id}: its two points are in one place (it has no length)",
      )
    }
    ({ id, a, b, } : @frame.Member)
  })
}

///|
/// The members' lines (`segments`), its groups' lines in order.
fn Run::frame_members(
  self : Run,
  f : Feature,
  groups : Array[MemberGroup],
) -> (Array[@frame.Member], @frame.DrawnLines) raise Failure {
  let members : Array[@frame.Member] = []
  let places = []
  let planes : Array[@frame.MemberPlane] = []
  let mut sketch_x = None
  if whole(field(f.fields, "path_sketch")) is Some(sketch) {
    for g in groups {
      let (lines, drawn, ss) = self.sketch_members(f, sketch, g.lines)
      members.append(lines)
      places.append(drawn)
      let plane = if ss.sketch.wires.is_empty() {
        sketch_x = Some(ss.plane.x)
        Some((ss.plane.normal(), ss.plane.x))
      } else {
        None
      }
      planes.append(lines.map(_ => plane))
    }
  } else {
    places.clear()
  }
  let sketched = members.length()
  members.append(self.pair_members(f))
  for _ in sketched..<members.length() {
    planes.push(None)
    if field(f.fields, "path_sketch") is Some(_) {
      places.push(@frame.LAST)
    }
  }
  let seen : Set[String] = Set([])
  for s in members {
    if !insert_new(seen, s.id) {
      raise Invalid("member id `\{s.id}` is used twice")
    }
  }
  if members.is_empty() {
    raise Invalid(
      "the frame member has no members (give it a sketch or pairs of points)",
    )
  }
  if members.length() > @frame.MAX_MEMBERS {
    raise too_many_members()
  }
  (members, { planes, sketch_x, drawn: places, })
}

///|
/// The turn each line of a frame has from the Rotate steps after it, a later step replacing an earlier
/// one; one whose angle fails turns nothing.
fn Run::member_turns(self : Run, f : Feature) -> Map[String, Double] {
  let out : Map[String, Double] = Map([])
  let mut after = false
  for i, g in self.document.features {
    // a step past the marker turns nothing
    if i >= self.document.marker {
      break
    }
    if g.id == f.id {
      after = true
      continue
    }
    if after &&
      g.kind == "frame_member_turn" &&
      !g.suppressed &&
      g.fields.get("member") is Some(Object(of)) &&
      whole(of.get("feature")) == Some(f.id) &&
      of.get("line") is Some(String(line)) {
      let angle = Some(self.value_of(g.fields, "angle", Angle)) catch {
        _ => None
      }
      if angle is Some(angle) && @values.is_finite(angle) {
        out[line] = angle
      }
    }
  }
  out
}

///|
/// A Rotate step: the frame's member was built turned, so only what the step says is checked
/// (`check_turn`).
fn Run::frame_member_turn_step(self : Run, f : Feature) -> Unit raise Failure {
  guard f.fields.get("member") is Some(Object(turned)) &&
    turned.get("line") is Some(String(line)) else {
    raise bad_frame("a Rotate step's `member`")
  }
  let source = whole(turned.get("feature"))
  let mut found = false
  let mut before = true
  for g in self.document.features {
    if g.id == f.id {
      before = false
    } else if Some(g.id) == source && !g.suppressed && g.kind == "frame_member" {
      if !before {
        raise Invalid("Its frame member must come earlier in the timeline")
      }
      found = true
      break
    }
  }
  guard found && source is Some(source) else {
    raise Invalid("Its frame member is gone")
  }
  guard self.frames.get(source) is Some(lines) else {
    raise NotCovered("turning a member of a frame like this")
  }
  if !lines.contains(line) {
    raise Invalid("Line `\{line}` of its frame member is gone")
  }
  if self.document.feature(source) is Some(frame) && self.follows_paths(frame) {
    self.straight_path(frame, line)
  }
  if !@values.is_finite(self.value_of(f.fields, "angle", Angle)) {
    raise Invalid("The angle must be a finite number")
  }
}

///|
/// The frame laid out: its lines, and its section as its groups place it (`layout`).
fn Run::frame_layout(
  self : Run,
  f : Feature,
  groups : Array[MemberGroup],
  corner : @frame.CornerType,
) -> FrameLayout raise Failure {
  let (members, drawn) = self.frame_members(f, groups)
  let section = self.frame_section(f, groups, corner)
  let up = match field(f.fields, "up") {
    None => @frame.UpAxis::named("Z")
    Some(String(name)) => @frame.UpAxis::named(name)
    _ => None
  }
  guard up is Some(up) else { raise bad_frame("a frame's `up`") }
  let placing = section.lines
  for s in members {
    if !placing.contains(s.id) {
      placing[s.id] = section.place
    }
  }
  {
    members,
    drawn,
    regions: section.regions,
    description: section.description,
    placing,
    turns: section.turns,
    centre: section.centre,
    up,
  }
}

///|
/// The section as the feature places it, whatever its members follow.
priv struct PlacedSection {
  regions : Array[@values.Region2]
  description : String
  /// The profile point on a line and the turn about it: the first group's, and each line's in several.
  place : (@values.Vec2, Double)
  lines : Map[String, (@values.Vec2, Double)]
  /// Each line's own further turn.
  turns : Map[String, Double]
  centre : @values.Vec2
}

///|
/// The section placed as its groups place it (`placed_profile`).
fn Run::frame_section(
  self : Run,
  f : Feature,
  groups : Array[MemberGroup],
  corner : @frame.CornerType,
) -> PlacedSection raise Failure {
  let (region, description, origin) = self.member_profile(f)
  let first = groups[0]
  let mut regions = [region]
  if first.mirror {
    regions = regions.map(@frame.mirrored)
  }
  let place = (g : MemberGroup) => {
    let at = match g.locate {
      Some((x, y)) => {
        let p = origin + @values.vec2(x, y)
        if first.mirror {
          @values.vec2(-p.x, p.y)
        } else {
          p
        }
      }
      None => @frame.anchor_point(regions, g.anchor)
    }
    (at, g.angle)
  }
  let placing = Map([])
  let whole_frame = place(first)
  if groups.length() > 1 {
    for g in groups {
      let p = place(g)
      for l in g.lines {
        placing[l] = p
      }
    }
  }
  // Under Auto every circle keeps its seam on the section's +x as placed.
  if corner == Auto {
    regions = regions.map(r => @frame.seamed(r, -whole_frame.1))
  }
  let turns = self.member_turns(f)
  if field(f.fields, "turns") is Some(Object(own)) {
    for line, degrees in own {
      guard degrees is Number(degrees, ..) && @values.is_finite(degrees) else {
        raise Invalid(
          "the turn of frame member `\{line}` must be a finite angle",
        )
      }
      let rest = degrees % 360.0
      let turn = if rest < 0.0 { rest + 360.0 } else { rest }
      turns[line] = turns.get(line).unwrap_or(0.0) + @frame.to_radians(turn)
    }
  }
  {
    regions,
    description,
    place: whole_frame,
    lines: placing,
    turns,
    centre: @frame.anchor_point(regions, Center),
  }
}

///|
/// The corner overrides as the design has them.
fn Run::corner_records(
  self : Run,
  f : Feature,
) -> Array[@frame.CornerRecord] raise Failure {
  list_in(f.fields, "corners").map(item => {
    guard item is Object(o) && o.get("members") is Some(Array(members)) else {
      raise bad_frame("a frame's `corners`")
    }
    let lines = members.map(m => {
      match m {
        String(line) => line
        Object({ "line": String(line), "feature"? : of, .. }) => {
          if of is Some(of) &&
            !(of is Null) &&
            !(of is String(name) && name == f.name) {
            raise Failure::Invalid(
              "not supported yet: a corner with a member of another frame",
            )
          }
          line
        }
        _ => raise bad_frame("a frame's `corners`")
      }
    })
    let kind = corner_named(
      match o.get("kind") {
        None => o.get("corner")
        kind => kind
      },
    )
    let gap = if field(o, "gap") is Some(_) {
      Some(self.weld_gap(o))
    } else {
      None
    }
    let coped = match field(o, "coped") {
      Some(True) => Some(true)
      Some(False) => Some(false)
      _ => None
    }
    ({ lines, kind, gap, coped, } : @frame.CornerRecord)
  })
}

///|
fn Run::weld_gap(
  self : Run,
  fields : Map[String, Json],
) -> Double raise Failure {
  if field(fields, "gap") is None {
    return 0.0
  }
  let gap = self.value_of(fields, "gap", Length)
  @frame.checked_gap(gap, "`gap`") catch {
    e => raise frame_failure(e)
  }
}

///|
/// The bodies of a frame laid out so (`built`).
fn Run::build_frame(
  self : Run,
  f : Feature,
  laid : FrameLayout,
  corner : @frame.CornerType,
  coped : Bool,
  records : Array[@frame.CornerRecord],
  tubes : Array[EarlierTube],
) -> FrameBuilt raise {
  let regions = laid.regions
  let gap = self.weld_gap(f.fields)
  let flip = is_on(f.fields, "flip")
  let corners = @frame.overrides(corner, laid.members, laid.drawn, records, gap)
  let (plan, crossing) = @frame.plans(corner, laid.members, laid.drawn, corners)
  let cutting = match plan {
    Some(_) => plan
    None => crossing
  }
  let parts = match cutting {
    Some(p) => @frame.later_pieces(p.pieces, laid.members)
    None => laid.members.map(_ => None)
  }
  let resolving = !corner.is_none()
  let pending = @frame.overlap_overrides(
    corner,
    laid.members,
    laid.drawn.planes,
    corners,
  )
  if pending.any(k => records[k].gap is Some(_)) {
    raise Failure::Invalid(
      "A corner override of tubes that overlap takes no `gap`: an overlap is notched, not welded",
    )
  }
  let lines = @frame.member_lines(laid.members, cutting)
  let (members, drawn) = @frame.pieced(laid.members, laid.drawn, cutting)
  let crossed = match cutting {
    Some(p) => @frame.cut_pieces(p)
    None => []
  }
  let n = members.length()
  let ats = []
  let group_turns = []
  let own = []
  for l in lines {
    let (at, turn) = laid.placing
      .get(l)
      .unwrap_or((@values.vec2(0.0, 0.0), 0.0))
    let t = laid.turns.get(l).unwrap_or(0.0)
    ats.push(@frame.turned_at(at, laid.centre, t))
    group_turns.push(turn)
    own.push(t)
  }
  let (axes, plain) = @frame.section_axes(
    members,
    drawn.planes,
    plan,
    group_turns,
    own,
    laid.up,
  )
  let stock : Stock = {
    step: f.id,
    members,
    regions,
    placed: @frame.placer(axes, ats),
    plain,
    ats,
    coped,
    gap,
    numbered: is_on(f.fields, "section_face_order"),
    doubts: [],
    tied: [],
  }
  let finished = (plan : @frame.Plan?) => {
    match plan {
      Some(plan) =>
        @frame.auto_ends(
          members,
          regions,
          stock.placed,
          plan,
          drawn,
          coped,
          gap,
        )
      None if corner.is_none() && corners.is_empty() =>
        (({ ends: [], copes: [], } : @frame.CornerEnds), [])
      None =>
        @frame.corner_ends(
          members,
          regions,
          stock.placed,
          { kind: corner, flip, gap, },
          corners,
          pending,
          drawn,
          crossing,
          coped,
        )
    }
  }
  let fits = is_on(f.fields, "fit_ends") && !corner.is_none()
  let mut plan = plan
  let mut done = finished(plan)
  let jointed = done.0.ends
  let earlier = Earlier::of(tubes, coped, gap)
  if fits && plan is Some(p) && !tubes.is_empty() {
    plan = Some(stock.free_corners(p, laid.centre, earlier))
    done = finished(plan)
  }
  if fits &&
    plan is Some(p) &&
    stock.kept_chains(p, laid.centre, done.0.ends, earlier.plain) is Some(kept) {
    plan = Some({ ..p, chained: kept, })
    done = finished(plan)
  }
  let (ends, to_fit) = done
  let made = stock.cut_members(ends)
  let dropped = Array::make(n, false)
  stock.fit_members(ends.ends, to_fit, made, crossed, dropped)
  for m, s in members {
    if made[m] is None && !dropped[m] {
      made[m] = Some(stock.member_body(m, regions, 0.0, s.a.dist(s.b)))
    }
  }
  let mut refitted = []
  // The laying order for the free ends: Auto's, else the drawing order, never the pick order.
  if fits {
    let laying = Array::make(n, @frame.LAST)
    let order = match plan {
      Some(p) => p.ranks.map(r => r.who)
      None => {
        let order = Array::makei(n, i => i)
        let place = (m : Int32) => drawn.drawn.get(m).unwrap_or(m)
        order.sort_by((a, b) => {
          let c = place(a).compare(place(b))
          if c != 0 {
            c
          } else {
            a.compare(b)
          }
        })
        order
      }
    }
    for i, m in order {
      if m >= 0 && m < n {
        laying[m] = i
      }
    }
    let free = @frame.unjointed_ends(
      corner,
      members,
      match plan {
        Some(_) => plan
        None => crossing
      },
      drawn,
    )
    refitted = stock.fit_free_ends(
      made,
      free,
      laying,
      ends.ends,
      crossed,
      earlier,
    )
  }
  let later = if resolving {
    let place = Array::make(n, @frame.LAST)
    let ranked = match plan {
      Some(p) => p.ranks
      None =>
        match crossing {
          Some(p) => p.ranks
          None => @frame.ranks(members, drawn.planes, drawn.drawn)
        }
    }
    for i, r in ranked {
      if r.who >= 0 && r.who < n {
        place[r.who] = i
      }
    }
    let mut section = 0.0
    for at in ats {
      section = fmax(section, @frame.section_reach(regions, at))
    }
    let reach = Array::makei(n, m => {
      let mut ext = 0.0
      if ends.ends.get(m) is Some(own) {
        for e in own {
          if e is Some(e) {
            ext = fmax(ext, e.ext)
          }
        }
      }
      section + ext
    })
    stock.resolve_overlaps(made, ends.ends, {
      place,
      lines,
      joined: @frame.joints(members, drawn, plan, crossing),
      reach,
      overrides: corners,
      pending,
      earlier,
    })
  } else {
    Array::makei(n, _ => [])
  }
  let finished = Array::makei(n, m => {
    let at = (k : Int32) => {
      match ends.ends.get(m) {
        _ if refitted.contains((m, k == 0)) => Fitted
        Some(own) => EndFinish::of(own[k])
        None => Square
      }
    }
    (at(0), at(1))
  })
  frames_built.val += 1
  {
    members,
    lines,
    parts,
    made,
    later,
    stock,
    finished,
    whole_lines: laid.members,
    jointed: if jointed.is_empty() {
      Array::makei(n, _ => [None, None])
    } else {
      jointed
    },
    earlier: earlier.tubes.map(t => (t.body, t.id)),
    number: frames_built.val,
  }
}

///|
/// `why` with each later piece of a cut line told as the piece of its line past another.
fn told_by_line(
  why : String,
  members : Array[@frame.Member],
  parts : Array[(Int32, Int32)?],
) -> String {
  let mut out = why
  for k, part in parts {
    if part is Some((l, x)) && members.get(k) is Some(s) {
      let piece = "the piece of `\{members[l].id}` past `\{members[x].id}`"
      out = out
        .replace_all(old="the member on line `\{s.id}`", new=piece)
        .replace_all(old="line `\{s.id}`", new=piece)
    }
  }
  out
}

///|
/// The names of the members on `lines` (`names_with`): each its own from `pinned` when no other body has
/// it, else the first free one of `base`, `base (2)`…; a later piece of a cut line after its line and
/// the member it starts at.
fn Run::member_names(
  self : Run,
  lines : Array[String],
  later : Array[(Int32, Int32)?],
  pinned : Map[String, String],
  bases : Array[String],
) -> Array[String] {
  let taken = self.names()
  let reserved = Set::from_iter(pinned.values())
  let used : Set[String] = Set([])
  let out : Array[String?] = lines.map(line => {
    match trimmed(pinned.get(line)) {
      Some(n) if !taken.contains(n) && insert_new(used, n) => Some(n)
      _ => None
    }
  })
  let free = (n : String) => {
    !taken.contains(n) && !used.contains(n) && !reserved.contains(n)
  }
  let next : Map[String, Int32] = Map([])
  let number = (k : Int32) => {
    let base = trimmed(bases.get(k)).unwrap_or("Member")
    for i = next.get(base).unwrap_or(1); ; i = i + 1 {
      let name = if i == 1 { base } else { "\{base} (\{i})" }
      if free(name) {
        next[base] = i + 1
        used.insert(name)
        return Some(name)
      }
    }
  }
  // Every line and pair first, so a piece never takes a number from one.
  for k in 0..<out.length() {
    if out[k] is None && !(later.get(k) is Some(Some(_))) {
      out[k] = number(k)
    }
  }
  for k in 0..<out.length() {
    if out[k] is None && later.get(k) is Some(Some((l, x))) {
      out[k] = match (out.get(l), out.get(x)) {
        (Some(Some(l)), Some(Some(x))) if free("\{l} · \{x}") => {
          used.insert("\{l} · \{x}")
          Some("\{l} · \{x}")
        }
        _ => number(k)
      }
    }
  }
  out.mapi((k, n) => n.unwrap_or(trimmed(bases.get(k)).unwrap_or("Member")))
}

///|
/// A member's shape with its faces' names, each its own (`own_names`): under `section_face_order` they
/// begin with the member's id.
fn Run::named_member(
  self : Run,
  f : Feature,
  body : String,
  id : String,
  shape : Shape,
) -> Shape {
  guard shape.brep is Some(brep) else { return shape }
  let head = "F\{f.id}:"
  let own = (n : FaceName) => {
    // a trimmed member's faces have its id already
    if n.name.strip_prefix(head) is Some(rest) &&
      !rest.has_prefix("\{id}:") &&
      is_on(f.fields, "section_face_order") {
      { ..n, name: "\{head}\{id}:\{rest}", }
    } else {
      n
    }
  }
  let (paths, sources) = match shape.trace {
    Some(trace) => (trace.paths, trace.sources)
    None => (shape.faces.mapi((k, _) => [(0, k)]), [shape.faces])
  }
  let names = derived_names(
    paths,
    sources.map(s => s.map(own)),
    adjacent_faces(brep),
    () => face_middles(brep),
    self.document.format >= 29,
    f.id,
  )
  Shape::new(Some(brep), self.names_in(body, less_sure(names, f.id, id)))
}

///|
/// A member's names where a cut left faces whose numbers in the original's cutting body aren't known: a
/// piece there is told apart by those too, and a far side bears the number of one of the member's own
/// sides, `face:<k>`, so such names are found by their place (`FaceFinder::numbered`).
fn less_sure(
  names : Array[FaceName],
  feature : UInt64,
  id : String,
) -> Array[FaceName] {
  if names.all(n => n.verified) {
    return names
  }
  let far = names.iter().filter(n => strip_piece(n.name) == FAR_SIDE).count()
  let sides = ["F\{feature}:face:", "F\{feature}:\{id}:face:"]
  names.mapi((i, n) => {
    let stem = strip_piece(n.name)
    if stem == FAR_SIDE {
      return FaceName::unverified("F\{feature}:face:\{i}")
    }
    let shared = far > 0 && sides.iter().any(s => stem.has_prefix(s))
    if stem != n.name || shared {
      { ..n, verified: false, }
    } else {
      n
    }
  })
}

///|
/// The line or the earlier member that cut a later piece at its start, as its id names it, and that
/// one's body as its name does.
fn FrameBuilt::cutter(
  self : FrameBuilt,
  by : Int32,
  named : (String) -> String,
) -> (String, String) {
  if by >= 0 {
    let line = self.lines[by]
    (line, named(line))
  } else {
    let (body, id) = self.earlier[-1 - by]
    (id, body)
  }
}

///|
fn Run::frame_member_step(self : Run, f : Feature) -> Unit raise Failure {
  self.frame_built(f) catch {
    NotCovered(what) => {
      self.frames_left.insert(f.id)
      raise NotCovered(what)
    }
    e => {
      // Its lines are known all the same.
      if (Some(self.lines_of_frame(f)) catch { _ => None }) is Some(lines) {
        self.frames[f.id] = lines
      }
      raise e
    }
  }
}

///|
/// The lines, pieces of lines and pairs a frame has (`member_line_ids`), whether or not it can be built:
/// one with groups has its lines whole.
fn Run::lines_of_frame(self : Run, f : Feature) -> Array[String] raise Failure {
  if self.follows_paths(f) {
    return self.lines_of_paths(f)
  }
  let corner = corner_named(field(f.fields, "corner"))
  let grouped = list_in(f.fields, "groups")
  let groups = if grouped.is_empty() {
    [self.member_group(f.fields)]
  } else {
    grouped.map(g => {
      guard g is Object(g) else { raise bad_frame("a frame's `groups`") }
      self.member_group(g)
    })
  }
  let (members, drawn) = self.frame_members(f, groups)
  if !grouped.is_empty() || corner.is_none() {
    return members.map(s => s.id)
  }
  try {
    let corners = @frame.overrides(
      corner,
      members,
      drawn,
      self.corner_records(f),
      0.0,
    )
    let (plan, crossing) = @frame.plans(corner, members, drawn, corners)
    let cutting = match plan {
      Some(_) => plan
      None => crossing
    }
    @frame.pieced(members, drawn, cutting).0.map(s => s.id)
  } catch {
    Failure::Invalid(why) | @frame.FrameError::Invalid(why) =>
      raise Invalid(why)
    e => raise NotCovered("\{e}")
  }
}

///|
fn Run::frame_built(self : Run, f : Feature) -> Unit raise Failure {
  f.only("a frame member", frame_fields)
  if self.follows_paths(f) {
    self.frame_paths_built(f)
    return
  }
  let mut corner = corner_named(field(f.fields, "corner"))
  let mut coped = is_on(f.fields, "coped")
  let mut records = self.corner_records(f)
  // An older build's Coped corner type is a butt with Coped (`read_coped`).
  if corner == CopedButt || records.any(r => r.kind == CopedButt) {
    coped = true
    let plain = (kind : @frame.CornerType) => {
      if kind == CopedButt {
        @frame.CornerType::Butt
      } else {
        kind
      }
    }
    corner = plain(corner)
    records = records.map(r => { ..r, kind: plain(r.kind), })
  }
  let coped = coped && !corner.is_none()
  let grouped = list_in(f.fields, "groups")
  let joined = !corner.is_none() || !records.is_empty()
  let groups = if grouped.is_empty() {
    [self.member_group(f.fields)]
  } else {
    let groups = grouped.map(g => {
      guard g is Object(g) else { raise bad_frame("a frame's `groups`") }
      self.member_group(g)
    })
    check_groups(f, groups, joined)
    groups
  }
  let tubes = if is_on(f.fields, "fit_ends") && !corner.is_none() {
    self.earlier_tubes(f)
  } else {
    []
  }
  let pinned : Map[String, String] = Map([])
  if field(f.fields, "names") is Some(Object(names)) {
    for line, name in names {
      if name is String(name) {
        pinned[line] = name
      }
    }
  }
  // A frame with groups and no corners builds each on its own: the same bodies, but for Mirror, which
  // each then has as it says.
  let apart = !grouped.is_empty() && !joined
  let built = []
  let bases = []
  for part in (if apart { groups.map(g => [g]) } else { [groups] }) {
    let laid = self.frame_layout(f, part, corner)
    // what else it is built by is the step's own, but for the values of its gaps
    let gaps = [
      self.weld_gap(f.fields),
      ..records.map(r => r.gap.unwrap_or(-1.0)),
    ]
    let key = "\{frame_key(laid)}|\{f.id}|\{gaps.map(bits).join(",")}|\{Json::object(f.fields).stringify()}|\{earlier_key(tubes)}"
    let kept = self.keep(key, () => {
      let one = self.build_frame(f, laid, corner, coped, records, tubes) catch {
        Failure::Invalid(why) =>
          raise Invalid(told_by_cuts(self, laid, corner, records, why))
        @frame.FrameError::Invalid(why) =>
          raise Invalid(told_by_cuts(self, laid, corner, records, why))
        Failure::NotCovered(what) => raise NotCovered(what)
        @frame.FrameError::NotCovered(what) => raise NotCovered(what)
        e => raise NotCovered("a frame like this (\{e})")
      }
      Frame(one)
    })
    guard kept is Frame(one) else { raise Invalid("two results under one key") }
    built.push(one)
    for line in one.lines {
      let own = if part.length() > 1 {
        part.iter().find_first(g => g.lines.contains(line))
      } else {
        Some(part[0])
      }
      bases.push(
        match own {
          Some({ body_name: Some(name), .. }) => name
          _ => laid.description
        },
      )
    }
  }
  let ids = []
  let parts = []
  for one in built {
    let before = ids.length()
    for m, s in one.members {
      ids.push(s.id)
      parts.push(
        one.parts.get(m).unwrap_or(None).map(p => (p.0 + before, p.1 + before)),
      )
    }
  }
  self.frames[f.id] = if grouped.is_empty() {
    ids.copy()
  } else {
    built.fold(init=[], (all, one) => [..all, ..one.whole_lines.map(s => s.id)])
  }
  self.frame_builds[f.id] = built
  if !f.body_names.is_empty() {
    // A copy names its members by position.
    let mut k = 0
    for one in built {
      for m, s in one.members {
        let ends = piece_ends(one.finished[m], one.later[m].length())
        let all = []
        if one.made[m] is Some(shape) {
          all.push((s.id, shape, ends[0]))
        }
        for i, piece in one.later[m] {
          let by = one.cutter(piece.0, _ => "").0
          all.push(("\{s.id}>\{by}", piece.1, ends[i + 1]))
        }
        for part in all {
          let name = self.new_name(f, k)
          k += 1
          self.add(f, name, self.named_member(f, name, part.0, part.1))
          self.record_member(f, one, m, part.0, name, part.2)
        }
      }
    }
    return
  }
  let named = self.member_names(ids, parts, pinned, bases)
  self.frame_names[f.id] = Map::from_array(ids.mapi((k, id) => (id, named[k])))
  let mut at = 0
  for one in built {
    let first = at
    for m, s in one.members {
      let name = named[at]
      at += 1
      let ends = piece_ends(one.finished[m], one.later[m].length())
      if one.made[m] is Some(shape) {
        self.add(f, name, self.named_member(f, name, s.id, shape))
        self.record_member(f, one, m, s.id, name, ends[0])
      }
      for i, piece in one.later[m] {
        let (by, other) = one.cutter(piece.0, line => {
          match one.members.search_by(o => o.id == line) {
            Some(k) => named[first + k]
            None => ""
          }
        })
        let id = "\{s.id}>\{by}"
        let own = trimmed(pinned.get(id))
        let free = (n : String) => {
          self.find(n) is None &&
          !named.contains(n) &&
          pinned
          .iter()
          .all(p => {
            p.0 == id || !p.0.contains(">") || p.1.trim() != n || own == Some(n)
          })
        }
        let joined = "\{name} · \{other}"
        let body = match own {
          Some(n) if free(n) => n
          _ => {
            let mut body = joined
            for k in 1..<=(@frame.MAX_MEMBERS + 1) {
              let n = if k == 1 { joined } else { "\{joined} (\{k})" }
              if free(n) {
                body = n
                break
              }
            }
            body
          }
        }
        self.add(f, body, self.named_member(f, body, id, piece.1))
        self.record_member(f, one, m, id, body, ends[i + 1])
      }
    }
  }
}

///|
/// Tells what a frame is laid out as from any other layout of the same step.
fn frame_key(laid : FrameLayout) -> String {
  let out = StringBuilder()
  let num = (x : Double) => {
    out.write_string(bits(x))
    out.write_char(' ')
  }
  let flat = (p : @values.Vec2) => {
    num(p.x)
    num(p.y)
  }
  let vec = (p : @values.Vec3) => {
    num(p.x)
    num(p.y)
    num(p.z)
  }
  let name = (s : String) => out.write_string(s.escape())
  for m in laid.members {
    name(m.id)
    vec(m.a)
    vec(m.b)
  }
  out.write_char('|')
  for plane in laid.drawn.planes {
    if plane is Some((a, b)) {
      vec(a)
      vec(b)
    } else {
      out.write_char('-')
    }
  }
  if laid.drawn.sketch_x is Some(x) {
    out.write_char('x')
    vec(x)
  }
  out.write_string("|\{laid.drawn.drawn.map(k => k.to_string()).join(",")}|")
  let segs = (l : @values.Loop2) => {
    out.write_char('(')
    for s in l.segs {
      match s {
        Line(a~, b~) => {
          out.write_char('L')
          flat(a)
          flat(b)
        }
        Arc(center~, radius~, start~, sweep~) => {
          out.write_char('A')
          flat(center)
          num(radius)
          num(start)
          num(sweep)
        }
        Cubic(p0~, p1~, p2~, p3~) => {
          out.write_char('C')
          flat(p0)
          flat(p1)
          flat(p2)
          flat(p3)
        }
        Conic(a~, apex~, b~, w~) => {
          out.write_char('K')
          flat(a)
          flat(apex)
          flat(b)
          num(w)
        }
        Bezier(points) => {
          out.write_char('B')
          for p in points {
            flat(p)
          }
        }
      }
    }
    out.write_char(')')
  }
  for r in laid.regions {
    segs(r.outer)
    for h in r.holes {
      segs(h)
    }
    out.write_char(';')
  }
  for line, at in laid.placing {
    name(line)
    flat(at.0)
    num(at.1)
  }
  out.write_char('|')
  for line, turn in laid.turns {
    name(line)
    num(turn)
  }
  flat(laid.centre)
  out.to_string()
}

///|
/// A refusal with the pieces of cut lines told by their lines (`pieces_by_line`).
fn told_by_cuts(
  run : Run,
  laid : FrameLayout,
  corner : @frame.CornerType,
  records : Array[@frame.CornerRecord],
  why : String,
) -> String {
  ignore(run)
  let cut = try {
    let corners = @frame.overrides(
      corner,
      laid.members,
      laid.drawn,
      records,
      0.0,
    )
    let (plan, crossing) = @frame.plans(
      corner,
      laid.members,
      laid.drawn,
      corners,
    )
    let cutting = if plan is Some(_) { plan } else { crossing }
    match cutting {
      Some(p) =>
        Some(
          (
            @frame.pieced(laid.members, laid.drawn, cutting).0,
            @frame.later_pieces(p.pieces, laid.members),
          ),
        )
      None => None
    }
  } catch {
    _ => None
  }
  match cut {
    Some((members, parts)) => told_by_line(why, members, parts)
    None => why
  }
}
