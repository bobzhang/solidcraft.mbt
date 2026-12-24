// Groups: sets of curves that keep their shape while the set moves, turns and,
// when its scale is free, grows. Ported from `crates/sketch/src/group.rs`.
//
// A group's pose is its axis, a construction line of its own from the group's
// origin `O` to `X`. With `d = X − O`, a member point is held at
// `O + u·d + v·perp(d)` and a member radius at its share of the axis' length.
// The constraints wholly inside a group are kept but not solved while it is
// closed. An open group is edited in place: its members are ordinary geometry,
// and everything outside it, its axis included, stays where it is.
//
// What cannot be a member is pattern geometry, the outputs of offsets, another
// group's curves, text and curves projected from the model.

///|
/// Whether a group keeps its size.
#derive(Eq, Debug)
pub(all) enum GroupScale {
  /// Its axis keeps the length it had when the shape was captured.
  Fixed
  /// It keeps its proportions: one length sets its size.
  Free
}

///|
/// What a group open for editing keeps until it closes, by ids.
#derive(Eq, Debug)
pub(all) struct GroupOpen {
  /// The constraints inside it that drove although it was closed: they go on
  /// driving when it closes.
  mut driving : Array[String]
  /// The curves outside it when it opened, its axis among them.
  mut outside : Array[String]
  /// The points that were not its own when it opened.
  mut points : Array[String]
  /// The points that were.
  mut own : Array[String]
}

///|
/// A set of curves that keeps its shape.
#derive(Eq, Debug)
pub(all) struct SketchGroup {
  id : String
  mut name : String?
  /// The member curves, by id.
  mut curves : Array[String]
  /// The id of the group's own construction line.
  axis : String
  mut scale : GroupScale
  /// The axis' length when the shape was captured (mm).
  mut length : Double
  /// Each member point by id, with its place in the group's frame, in units of
  /// `length`.
  mut points : Array[(String, @values.Vec2)]
  /// Each member circle or ellipse by id, with its radius in units of `length`.
  mut radii : Array[(String, Double)]
  /// The constraints wholly inside, kept but not solved while it is closed.
  mut held : Array[String]
  /// The points that are members on their own, on none of its curves.
  mut loose : Array[String]
  /// Whether what it holds is drawn while it is closed.
  mut show_held : Bool
  /// Set while the group is open for editing.
  mut open : GroupOpen?
}

///|
fn SketchGroup::copy(self : SketchGroup) -> SketchGroup {
  {
    ..self,
    curves: self.curves.copy(),
    points: self.points.copy(),
    radii: self.radii.copy(),
    held: self.held.copy(),
    loose: self.loose.copy(),
    open: self.open.map(o => {
      driving: o.driving.copy(),
      outside: o.outside.copy(),
      points: o.points.copy(),
      own: o.own.copy(),
    }),
  }
}

///|
/// The group's name, or its id when it has none.
pub fn SketchGroup::label(self : SketchGroup) -> String {
  self.name.unwrap_or(self.id)
}

///|
/// Is the group open for editing.
pub fn SketchGroup::is_open(self : SketchGroup) -> Bool {
  self.open is Some(_)
}

///|
/// What releasing held constraints did: the ones that hold where the geometry is
/// drive again, the others are gone.
#derive(Eq, Debug)
pub(all) struct Released {
  restored : Array[String]
  dropped : Array[String]
}

///|
/// A constraint holds when its residual is at most this (mm, or radians).
pub const CONSISTENT : Double = 1.0e-6

///|
/// What a group's constraints may name: its curves, its points, its axis and that
/// line's points.
priv struct Reach {
  curves : Set[Int32]
  points : Set[Int32]
  axis : Int32?
  axis_points : Array[Int32]
}

///|
/// Does `k` name only what the group reaches, and a member at least.
fn Reach::holds(self : Reach, k : ConstraintKind) -> Bool {
  let (ps, cs) = k.indices()
  (ps.any(p => self.points.contains(p)) || cs.any(c => self.curves.contains(c))) &&
  ps.all(p => self.points.contains(p) || self.axis_points.contains(p)) &&
  cs.all(c => self.curves.contains(c) || Some(c) == self.axis)
}

///|
/// The points of the curves `members`, each once, in order.
fn Sketch::member_points(self : Sketch, members : Array[Int32]) -> Array[Int32] {
  let seen = Set([])
  let out = []
  for c in members {
    guard self.curves.get(c) is Some(curve) else { continue }
    for p in curve.kind.point_ids() {
      if seen.insert_and_check(p) {
        out.push(p)
      }
    }
  }
  out
}

///|
/// What constraints of the curves `members`, the points `loose` and the line
/// `axis` reach.
fn Sketch::reach(
  self : Sketch,
  members : Array[Int32],
  loose : Array[Int32],
  axis : Int32?,
) -> Reach {
  let points = Set(self.member_points(members))
  for p in loose {
    points.insert(p)
  }
  let axis_points = match axis {
    Some(a) => self.ends_of(a)
    None => []
  }
  { curves: Set(members), points, axis, axis_points, }
}

///|
/// The two ends of an open curve; empty for another or an unknown one.
fn Sketch::ends_of(self : Sketch, c : Int32) -> Array[Int32] {
  match self.curves.get(c) {
    Some(curve) =>
      match curve.kind.ends() {
        Some((a, b)) => [a, b]
        None => []
      }
    None => []
  }
}

///|
/// What the group's constraints reach as the sketch is now.
fn Sketch::group_reach(self : Sketch, b : SketchGroup) -> Reach {
  let ids = Set(b.curves)
  let members = []
  let mut axis = None
  for i, c in self.curves {
    if ids.contains(c.id) {
      members.push(i)
    }
    if axis is None && c.id == b.axis {
      axis = Some(i)
    }
  }
  self.reach(members, self.loose_points(b), axis)
}

///|
/// The points that are members of the group on their own.
fn Sketch::loose_points(self : Sketch, b : SketchGroup) -> Array[Int32] {
  let out = []
  if b.loose.is_empty() {
    return out
  }
  let ids = Set(b.loose)
  for i, p in self.points {
    if ids.contains(p.id) {
      out.push(i)
    }
  }
  out
}

///|
fn Sketch::constraint_index(self : Sketch, id : String) -> Int32? {
  self.constraints.search_by(c => c.id == id)
}

///|
/// Does the constraint hold where the geometry is.
fn Sketch::holds_now(self : Sketch, ci : Int32) -> Bool {
  self.constraint_residual(ci) is Some(r) && r <= CONSISTENT
}

///|
/// Let the constraints `ids` drive again where they hold, and remove the others.
fn Sketch::release(self : Sketch, ids : Array[String]) -> Released {
  let out : Released = { restored: [], dropped: [], }
  for id in ids {
    guard self.constraint_index(id) is Some(ci) else { continue }
    if self.holds_now(ci) {
      out.restored.push(id)
    } else {
      self.constraints.remove(ci) |> ignore
      out.dropped.push(id)
    }
  }
  out
}

///|
/// Drop from the groups what the sketch no longer has. A group whose axis is gone
/// is ungrouped, and a closed one without a curve left is dropped: the axes of
/// those are returned, for the caller to remove.
pub fn Sketch::prune_groups(self : Sketch) -> Array[String] {
  if self.groups.is_empty() {
    return []
  }
  let curves : Map[String, Curve] = Map([])
  for c in self.curves {
    curves[c.id] = c
  }
  let constraints : Map[String, ConstraintKind] = Map([])
  for c in self.constraints {
    constraints[c.id] = c.kind
  }
  let existing = Set::from_iter(self.points.iter().map(p => p.id))
  let empty = []
  let loose = []
  let kept = []
  let shrunk = []
  for b in self.groups {
    guard curves.get(b.axis) is Some({ kind: Line(a~, b=x), .. }) && a != x else {
      loose.append(b.held)
      continue
    }
    let before = (b.curves.length(), b.points.length())
    b.curves = b.curves.filter(c => curves.contains(c))
    b.loose = b.loose.filter(p => existing.contains(p))
    // The points the members that are left still use.
    let used = Set(b.loose)
    for c in b.curves {
      guard curves.get(c) is Some(c) else { continue }
      for p in c.kind.point_ids() {
        if self.points.get(p) is Some(p) {
          used.insert(p.id)
        }
      }
    }
    b.points = b.points.filter(p => used.contains(p.0))
    let members = Set(b.curves)
    b.radii = b.radii.filter(r => members.contains(r.0))
    b.held = b.held.filter(h => constraints.contains(h))
    if b.open is Some(open) {
      open.driving = open.driving.filter(h => constraints.contains(h))
      open.outside = open.outside.filter(c => curves.contains(c))
      open.points = open.points.filter(p => existing.contains(p))
      open.own = open.own.filter(p => existing.contains(p))
    }
    if b.curves.is_empty() && !b.is_open() {
      empty.push(b.axis)
    } else {
      kept.push(b)
      shrunk.push((b.curves.length(), b.points.length()) != before)
    }
  }
  self.groups = kept
  // A closed group that lost members holds only what is still wholly inside it.
  for i, b in kept {
    if !shrunk[i] || b.is_open() || b.held.is_empty() {
      continue
    }
    let reach = self.group_reach(b)
    let inside : Array[String] = []
    let out : Array[String] = []
    for h in b.held {
      if constraints.get(h) is Some(k) && !reach.holds(k) {
        out.push(h)
      } else {
        inside.push(h)
      }
    }
    b.held = inside
    loose.append(out)
  }
  self.release(loose) |> ignore
  empty
}

///|
/// Drop from the groups what the sketch no longer has, and the axes of the
/// groups that lost every member.
pub fn Sketch::prune_groups_and_axes(self : Sketch) -> Unit {
  self.remove_group_axes(self.prune_groups())
}

///|
fn Sketch::remove_group_axes(self : Sketch, axes : Array[String]) -> Unit {
  let which = axes.filter_map(a => self.curve_index(a))
  if !which.is_empty() {
    self.remove_curves(which)
  }
}

///|
/// What `close_group` did.
#derive(Eq, Debug)
pub(all) struct GroupClosed {
  /// The group as captured again; `None` when it had no curve left and went with
  /// its axis.
  made : GroupMade?
  /// The curves drawn while it was open that became members.
  added : Array[String]
  /// The curves that could not be members: they stay, outside the group.
  left_out : Array[String]
}

///|
/// What `make_group` made, by ids.
#derive(Eq, Debug)
pub(all) struct GroupMade {
  group : String
  axis : String
  origin : String
  held : Array[String]
}

///|
/// A group's rows as the solver reads them, by index: the ends of its axis, and
/// each member point and radius with its place in the frame.
priv struct FrameRows {
  o : Int32
  x : Int32
  scale : GroupScale
  length : Double
  points : Array[(Int32, @values.Vec2)]
  radii : Array[(Int32, Double)]
}

///|
/// Where a new group's origin goes.
priv enum Anchor {
  /// The middle of the box round its curves.
  Middle
  OnPoint(Int32)
  AtPosition(@values.Vec2)
}

///|
/// Each group's member points and curves, by index, looked up once.
struct GroupMembers {
  sets : Array[(Set[Int32], Set[Int32])]
}

///|
/// Is everything the constraint names in one group.
pub fn GroupMembers::hold(self : GroupMembers, k : ConstraintKind) -> Bool {
  let (ps, cs) = k.indices()
  !(ps.is_empty() && cs.is_empty()) &&
  self.sets.any(s => {
    ps.all(p => s.0.contains(p)) && cs.all(c => s.1.contains(c))
  })
}

///|
/// Most curves one group takes.
pub const MAX_GROUP_CURVES : Int32 = 200000

///|
/// Most characters in a group's name.
pub const MAX_GROUP_NAME : Int32 = 200

///|
/// A group's name as given: trimmed, none when empty, refused when too long.
fn group_name(name : String?) -> String? raise SketchError {
  guard name is Some(name) else { return None }
  let name = name.trim_by(c => c.is_whitespace()).to_owned()
  if name.is_empty() {
    return None
  }
  if name.char_length() > MAX_GROUP_NAME || name.iter().any(c => c.is_control()) {
    raise Invalid(
      "a group's name must be at most \{MAX_GROUP_NAME} characters, without control characters",
    )
  }
  Some(name)
}

///|
/// The checks of one group, apart from its id.
fn SketchGroup::check(self : SketchGroup) -> Unit raise SketchError {
  if self.curves.length() > CEILING_CURVES ||
    self.points.length() > CEILING_POINTS ||
    self.radii.length() > CEILING_CURVES ||
    self.held.length() > CEILING_CONSTRAINTS ||
    self.loose.length() > CEILING_POINTS {
    raise TooLarge
  }
  if self.open is Some(o) &&
    (
      o.driving.length() > CEILING_CONSTRAINTS ||
      o.outside.length() > CEILING_CURVES ||
      o.points.length() > CEILING_POINTS ||
      o.own.length() > CEILING_POINTS
    ) {
    raise TooLarge
  }
  if self.name is Some(n) && n.char_length() > MAX_GROUP_NAME {
    raise Invalid("group `\{self.id}` has too long a name")
  }
  check_group_length(self.id, self.length)
  fn bounded(v : Double) {
    @values.is_finite(v) && v.abs() < MAX_COORD
  }

  if !self.points.all(p => bounded(p.1.x) && bounded(p.1.y)) ||
    !self.radii.all(r => bounded(r.1)) {
    raise Invalid("group `\{self.id}` lies too far from its axis for its size")
  }
}

///|
fn check_group_length(id : String, l : Double) -> Unit raise SketchError {
  if !(@values.is_finite(l) && l > 0.0 && l < MAX_COORD) {
    raise Invalid("group `\{id}` has an invalid length")
  }
}

///|
/// A tidy length near `l`: 1, 2 or 5 times a power of ten.
fn tidy(l : Double) -> Double {
  let p = @det.powf(10.0, @det.log10(l).floor())
  let mut best = p
  for m in [2.0, 5.0, 10.0] {
    if (m * p - l).abs() < (best - l).abs() {
      best = m * p
    }
  }
  best
}

///|
/// Does the constraint tie a group to something outside whatever it names.
fn ConstraintKind::ties_outside(self : ConstraintKind) -> Bool {
  self
  is (Fix(..)
  | OffsetDistance(..)
  | Pierce(..)
  | PatternSpacing(..)
  | PatternPoint(..)
  | PatternRadius(..))
}

///|
/// Whether curves can be members, with the curves and the groups they are in
/// looked up once.
priv struct MemberCheck {
  index : Map[String, Int32]
  owner : Map[String, SketchGroup]
  /// The group being edited, whose own members may be named.
  except : String?
}

///|
fn MemberCheck::new(sk : Sketch, except : String?) -> MemberCheck {
  let owner : Map[String, SketchGroup] = Map([])
  for b in sk.groups {
    if !owner.contains(b.axis) {
      owner[b.axis] = b
    }
    for c in b.curves {
      if !owner.contains(c) {
        owner[c] = b
      }
    }
  }
  { index: first_index(sk.curves.iter().map(c => c.id)), owner, except, }
}

///|
/// The index of the curve `id` when it can be a member.
fn MemberCheck::admit(
  self : MemberCheck,
  sk : Sketch,
  id : String,
) -> Int32 raise SketchError {
  guard self.index.get(id) is Some(c) else { raise Unknown(id) }
  if self.owner.get(id) is Some(b) {
    if Some(b.id) != self.except {
      raise Invalid(
        if b.axis == id {
          "`\{id}` is the axis of group \{b.label()}"
        } else {
          "`\{id}` is already part of group \{b.label()}"
        },
      )
    }
    if b.axis == id {
      raise Invalid("`\{id}` is the group's own axis")
    }
  }
  if sk.is_text_curve(c) {
    raise Invalid("not supported yet: groups of text (`\{id}` is text)")
  }
  if sk.is_linked_curve(c) {
    raise Invalid(
      "`\{id}` is projected from the model: break the link before making a group of it",
    )
  }
  if sk.offset_distance(id) is Some(_) {
    raise Invalid(
      "`\{id}` is the output of an offset: break the offset association before making a group of it",
    )
  }
  if sk.patterns.iter().find_first(p => p.contains(id)) is Some(p) {
    raise Invalid(
      "not supported yet: groups of sketch pattern geometry (`\{id}` is part of pattern \{p.id})",
    )
  }
  c
}

///|
/// The group that has the curve `id` as a member or as its axis.
pub fn Sketch::group_of(self : Sketch, id : String) -> SketchGroup? {
  self.groups.iter().find_first(b => b.axis == id || b.curves.contains(id))
}

///|
/// The group that has the curve `id` as a member.
pub fn Sketch::group_with_member(self : Sketch, id : String) -> SketchGroup? {
  self.groups.iter().find_first(b => b.curves.contains(id))
}

///|
/// Why the curve `id` cannot be changed on its own: it is in a closed group.
pub fn Sketch::group_refusal(self : Sketch, id : String) -> String? {
  match self.group_with_member(id) {
    Some(b) if !b.is_open() =>
      Some(
        "`\{id}` is part of group \{b.label()}, which keeps its shape: open it with Edit Group Contents to change it",
      )
    _ => None
  }
}

///|
/// The constraints a group holds, or, for an open one, would hold if it closed
/// now.
pub fn Sketch::would_hold(self : Sketch, b : SketchGroup) -> Array[String] {
  if !b.is_open() {
    return b.held.copy()
  }
  let closed = self.copy().close_group(b.id) catch { _ => return [] }
  match closed.made {
    Some(made) => made.held
    None => []
  }
}

///|
/// The group open for editing.
pub fn Sketch::open_group_now(self : Sketch) -> SketchGroup? {
  self.groups.iter().find_first(b => b.is_open())
}

///|
/// The closed group that has the curve or point `id` as a member; `mid:` before a
/// line's id names its middle.
pub fn Sketch::closed_group_with(self : Sketch, id : String) -> SketchGroup? {
  if self.groups.all(b => b.is_open()) {
    return None
  }
  let curve = match id {
    [.. "mid:", .. rest] => rest.to_owned()
    _ => id
  }
  if self.group_with_member(curve) is Some(b) {
    return if b.is_open() { None } else { Some(b) }
  }
  guard self.resolve_point(id) is Some(p) else { return None }
  let pid = self.points[p].id
  self.groups
  .iter()
  .find_first(b => !b.is_open() && b.points.any(q => q.0 == pid))
}

///|
/// While a group is open: which points may move (its own or made since, and used
/// by no curve outside), and which curves are its own or drawn since. `None`
/// while none is open.
pub fn Sketch::open_contents(self : Sketch) -> (Array[Bool], Array[Bool])? {
  guard self.open_group_now() is Some({ axis, open: Some(open), .. }) else {
    return None
  }
  let outside = Set(open.outside)
  outside.insert(axis)
  let inside = self.curves.map(c => !outside.contains(c.id))
  let others = Set(open.points)
  let free = self.points.map(p => !others.contains(p.id))
  for c, curve in self.curves {
    if inside[c] {
      continue
    }
    for p in curve.kind.point_ids() {
      if p >= 0 && p < free.length() {
        free[p] = false
      }
    }
  }
  Some((free, inside))
}

///|
/// Which points a solve keeps where they are: the fixed ones, and while a group is
/// open every point outside it.
pub fn Sketch::locked_points(self : Sketch) -> Array[Bool] {
  let out = self.fixed_points()
  if self.open_contents() is Some((free, _)) {
    for i, f in free {
      if !f {
        out[i] = true
      }
    }
  }
  out
}

///|
/// Per constraint: is it held by a group. `None` when none is.
fn Sketch::held_mask(self : Sketch) -> Array[Bool]? {
  if self.groups.all(b => b.held.is_empty()) {
    return None
  }
  let held = Set([])
  for b in self.groups {
    for h in b.held {
      held.insert(h)
    }
  }
  Some(self.constraints.map(c => held.contains(c.id)))
}

///|
/// Is the constraint with this id held by a group.
pub fn Sketch::is_held(self : Sketch, id : String) -> Bool {
  self.groups.any(b => b.held.contains(id))
}

///|
/// The rows of every closed group, without what the sketch does not have.
fn Sketch::frame_rows(self : Sketch) -> Array[FrameRows] {
  let out = []
  if self.groups.is_empty() {
    return out
  }
  let points : Map[String, Int32] = Map([])
  for i, p in self.points {
    points[p.id] = i
  }
  let curves : Map[String, Int32] = Map([])
  for i, c in self.curves {
    curves[c.id] = i
  }
  for b in self.groups {
    if b.is_open() {
      continue
    }
    guard curves.get(b.axis) is Some(axis) &&
      self.curves[axis].kind is Line(a=o, b=x) &&
      o != x &&
      @values.is_finite(b.length) &&
      b.length > 0.0 else {
      continue
    }
    let member_points = []
    for entry in b.points {
      if entry.1.is_finite() &&
        points.get(entry.0) is Some(i) &&
        i != o &&
        i != x {
        member_points.push((i, entry.1))
      }
    }
    let radii = []
    for entry in b.radii {
      if @values.is_finite(entry.1) &&
        curves.get(entry.0) is Some(i) &&
        self.curves[i].kind is (Circle(..) | Ellipse(..)) {
        radii.push((i, entry.1))
      }
    }
    out.push({
      o,
      x,
      scale: b.scale,
      length: b.length,
      points: member_points,
      radii,
    })
  }
  out
}

///|
/// Make a group of the curves `ids` where they are. Its axis, a new construction
/// line, starts at the point `origin`, or in the middle of the curves, and runs
/// along +x for about half their size. The constraints wholly inside are held.
/// Refused, changing nothing: an empty set or one without size, an unknown curve,
/// and one that cannot be a member.
pub fn Sketch::make_group(
  self : Sketch,
  ids : Array[String],
  scale : GroupScale,
  origin? : Int32,
  name? : String,
) -> GroupMade raise SketchError {
  let anchor = match origin {
    Some(p) => OnPoint(p)
    None => Middle
  }
  self.all_or_nothing(() => self.make_posed_group(ids, scale, anchor, 0.0, name))
}

///|
/// `make_group` with its origin at the position `at` and its axis turned `angle`
/// from +x. The axis is as long as the curves ask for, however far `at` is.
pub fn Sketch::make_group_at(
  self : Sketch,
  ids : Array[String],
  scale : GroupScale,
  at : @values.Vec2,
  angle : Double,
  name? : String,
) -> GroupMade raise SketchError {
  if !(@values.is_finite(angle) && in_range(at)) {
    raise Invalid("the group's axis would lie out of range")
  }
  self.all_or_nothing(() => {
    self.make_posed_group(ids, scale, AtPosition(at), angle, name)
  })
}

///|
/// Run `f`, leaving the sketch as it was when it fails.
fn[T] Sketch::all_or_nothing(
  self : Sketch,
  f : () -> T raise SketchError,
) -> T raise SketchError {
  let before = self.copy()
  errdefer self.become(before)
  f()
}

///|
/// A group with nothing captured yet.
fn SketchGroup::empty(
  id : String,
  name : String?,
  axis : String,
  scale : GroupScale,
) -> SketchGroup {
  {
    id,
    name,
    curves: [],
    axis,
    scale,
    length: 0.0,
    points: [],
    radii: [],
    held: [],
    loose: [],
    show_held: false,
    open: None,
  }
}

///|
fn Sketch::make_posed_group(
  self : Sketch,
  ids : Array[String],
  scale : GroupScale,
  anchor : Anchor,
  angle : Double,
  name : String?,
) -> GroupMade raise SketchError {
  let members = self.group_members(ids, None)
  let points = self.member_points(members)
  guard self.members_box(members) is Some((lo, hi)) else {
    raise Invalid("the curves have no size to make a group of")
  }
  let diagonal = lo.dist(hi)
  if !(@values.is_finite(diagonal) && diagonal > 1.0e-6) {
    raise Invalid("the curves have no size to make a group of")
  }
  let name = group_name(name)
  let at = match anchor {
    OnPoint(p) =>
      match self.point(p) {
        Some(at) => at
        None => raise Unknown("point \{p}")
      }
    Middle => lo + (hi - lo).scale(0.5)
    AtPosition(at) => at
  }
  // From a point or the middle the axis reaches as far as the farthest member; a
  // position away from the curves keeps it their own size.
  let length = if anchor is AtPosition(_) {
    tidy(diagonal / 2.0)
  } else {
    let mut reach = 0.0
    for p in points {
      if self.point(p) is Some(p) {
        reach = fmax(reach, p.dist(at))
      }
    }
    tidy(fmax(reach, diagonal / 2.0))
  }
  let (sin, cos) = @det.sin_cos(angle)
  let end = at + @values.vec2(cos, sin).scale(length)
  if !(@values.is_finite(length) && length > 0.0) ||
    !in_range(at) ||
    !in_range(end) {
    raise Invalid("the group's axis would lie out of range")
  }
  let o = self.add_point(at)
  let x = self.add_point(end)
  let axis = self.curves[self.add_curve(Line(a=o, b=x))]
  axis.construction = true
  if anchor is OnPoint(p) && !points.contains(p) {
    self.add_constraint(Coincident(p=o, q=p)) |> ignore
  }
  self.found_group(members, axis.id, scale, name, self.points[o].id)
}

///|
/// Capture `members` into a new group on the line `axis`.
fn Sketch::found_group(
  self : Sketch,
  members : Array[Int32],
  axis : String,
  scale : GroupScale,
  name : String?,
  origin : String,
) -> GroupMade raise SketchError {
  let id = self.fresh("grp")
  let group = SketchGroup::empty(id, name, axis, scale)
  self.capture(group, members, [])
  group.check()
  self.groups.push(group)
  { group: id, axis, origin, held: group.held.copy(), }
}

///|
/// `make_group` with a line of the sketch as the axis, its start the origin.
pub fn Sketch::make_group_on(
  self : Sketch,
  ids : Array[String],
  axis : String,
  scale : GroupScale,
  name? : String,
) -> GroupMade raise SketchError {
  self.all_or_nothing(() => {
    let members = self.group_members(ids, None)
    guard self.curve_index(axis) is Some(a) else { raise Unknown(axis) }
    if members.contains(a) || self.group_of(axis) is Some(_) {
      raise Invalid("`\{axis}` cannot be a group's axis and a member")
    }
    guard self.curves[a].kind is Line(a=o, ..) else {
      raise WrongKind(axis, "a group's axis must be a line")
    }
    let origin = match self.points.get(o) {
      Some(p) => p.id
      None => ""
    }
    self.found_group(members, axis, scale, group_name(name), origin)
  })
}

///|
/// Is everything the constraint names a member of one closed group.
pub fn Sketch::inside_a_group(self : Sketch, k : ConstraintKind) -> Bool {
  !self.groups.is_empty() && self.group_members_now(false).hold(k)
}

///|
/// The first of the constraints `among` that lies wholly inside a closed group
/// that does not hold it, with the group's name: it would lock or fight the
/// shape. Passed over are reference dimensions, what ties the group to something
/// outside, and the length that sizes a group of free scale.
pub fn Sketch::loose_inside_closed(
  self : Sketch,
  among : Array[Constraint],
) -> (String, String)? {
  let among = among.filter(c => !c.driven && !c.kind.ties_outside())
  if among.is_empty() {
    return None
  }
  let closed = []
  for b in self.groups {
    if !b.is_open() {
      closed.push((b, self.group_reach(b)))
    }
  }
  for c in among {
    for entry in closed {
      let (b, reach) = entry
      let sizes = b.scale is Free &&
        c.kind.value() is Some(_) &&
        !c.kind.is_angle()
      if reach.holds(c.kind) && !sizes && !b.held.contains(c.id) {
        return Some((c.id, b.label()))
      }
    }
  }
  None
}

///|
/// Would a new driving constraint lie wholly inside a closed group.
pub fn Sketch::locks_a_closed_group(self : Sketch, k : ConstraintKind) -> Bool {
  self.loose_inside_closed([Constraint::of("", k)]) is Some(_)
}

///|
/// The member points and curves of each closed group; with `axes`, its axis too.
pub fn Sketch::group_members_now(self : Sketch, axes : Bool) -> GroupMembers {
  let curves : Map[String, Int32] = Map([])
  for i, c in self.curves {
    curves[c.id] = i
  }
  let sets = []
  for b in self.groups {
    if b.is_open() {
      continue
    }
    let members = b.curves.filter_map(c => curves.get(c))
    if axes && curves.get(b.axis) is Some(a) {
      members.push(a)
    }
    let points = Set(self.member_points(members))
    for p in self.loose_points(b) {
      points.insert(p)
    }
    sets.push((points, Set(members)))
  }
  { sets, }
}

///|
/// The ids of the groups with a member or their axis among these curves and
/// points.
pub fn Sketch::groups_touching(
  self : Sketch,
  curves : Array[Int32],
  points : Array[Int32],
) -> Array[String] {
  let curve_ids = Set(curves.filter_map(c => self.curves.get(c).map(c => c.id)))
  let point_ids = Set(points.filter_map(p => self.points.get(p).map(p => p.id)))
  fn axis_points(b : SketchGroup) {
    match self.curve_index(b.axis) {
      Some(a) => self.ends_of(a)
      None => []
    }
  }

  self.groups
  .filter(b => {
    curve_ids.contains(b.axis) ||
    b.curves.any(c => curve_ids.contains(c)) ||
    b.points.any(p => point_ids.contains(p.0)) ||
    axis_points(b).any(p => points.contains(p))
  })
  .map(b => b.id)
}

///|
/// The member curves of the groups `ids`, by index; with `axes`, their axes too.
pub fn Sketch::group_curves(
  self : Sketch,
  ids : Array[String],
  axes : Bool,
) -> Array[Int32] {
  let index = first_index(self.curves.iter().map(c => c.id))
  let out = []
  for b in self.groups {
    if !ids.contains(b.id) {
      continue
    }
    for c in b.curves {
      if index.get(c) is Some(i) {
        out.push(i)
      }
    }
    if axes && index.get(b.axis) is Some(i) {
      out.push(i)
    }
  }
  out
}

///|
/// Hold, in each of the groups `ids`, the constraints wholly inside it that are
/// not among `before`.
pub fn Sketch::hold_added(
  self : Sketch,
  ids : Array[String],
  before : Array[String],
) -> Unit {
  let before = Set(before)
  for b in self.groups {
    if ids.contains(b.id) {
      let added = self
        .inside(self.group_reach(b))
        .filter(c => !before.contains(c))
      b.held = b.held + added
    }
  }
}

///|
/// Scale the length of each of the groups `ids`, after a scale of the whole group
/// with its dimensions. Refused, changing none, when a length would go out of
/// range.
pub fn Sketch::scale_group_lengths(
  self : Sketch,
  ids : Array[String],
  factor : Double,
) -> Unit raise SketchError {
  if factor == 1.0 {
    return
  }
  let scaled = self.groups.filter(b => ids.contains(b.id))
  for b in scaled {
    check_group_length(b.id, b.length * factor)
  }
  for b in scaled {
    b.length *= factor
  }
}

///|
/// The length of the group's axis now.
fn Sketch::axis_length(self : Sketch, b : SketchGroup) -> Double? {
  guard self.curve_index(b.axis) is Some(a) &&
    self.curves[a].kind.ends() is Some((o, x)) &&
    self.point(o) is Some(o) &&
    self.point(x) is Some(x) else {
    return None
  }
  Some(o.dist(x))
}

///|
/// How much a group of free scale has grown since its shape was captured.
fn Sketch::growth(self : Sketch, b : SketchGroup) -> Double {
  if b.scale is Free &&
    self.axis_length(b) is Some(l) &&
    @values.is_finite(l) &&
    l > 0.0 &&
    b.length > 0.0 {
    l / b.length
  } else {
    1.0
  }
}

///|
/// The held constraint `id` as it would drive once released: a dimension of a
/// group of free scale that is a plain number grows with the group. `None` when
/// no group holds it.
pub fn Sketch::held_kind_now(self : Sketch, id : String) -> ConstraintKind? {
  guard self.groups.iter().find_first(b => b.held.contains(id)) is Some(b) &&
    self.constraint_index(id) is Some(ci) else {
    return None
  }
  let s = self.growth(b)
  Some(self.constraints[ci].grown(s))
}

///|
/// The constraint of a group `s` times its captured size.
fn Constraint::grown(self : Constraint, s : Double) -> ConstraintKind {
  if self.param is None &&
    (s - 1.0).abs() > 1.0e-12 &&
    !self.kind.is_angle() &&
    self.kind.value() is Some(v) {
    self.kind.with_value(v * s)
  } else {
    self.kind
  }
}

///|
/// Bring the plain dimensions a group holds to its size now, and make that size
/// its own.
fn Sketch::rescale_held(self : Sketch, b : SketchGroup) -> Unit {
  let s = self.growth(b)
  let held = Set(b.held)
  for c in self.constraints {
    if held.contains(c.id) {
      c.kind = c.grown(s)
    }
  }
  if self.axis_length(b) is Some(l) && @values.is_finite(l) && l > 0.0 {
    b.length = l
  }
}

///|
/// Hold exactly the constraints `held` of the group `id` that are wholly inside
/// it.
pub fn Sketch::set_group_held(
  self : Sketch,
  id : String,
  held : Array[String],
) -> Unit {
  guard self.group_index(id) is Some(i) else { return }
  let b = self.groups[i]
  let inside = Set(self.inside(self.group_reach(b)))
  b.held = held.filter(h => inside.contains(h))
}

///|
fn Sketch::group_index(self : Sketch, id : String) -> Int32? {
  self.groups.search_by(b => b.id == id)
}

///|
/// The group with this id.
fn Sketch::group_named(
  self : Sketch,
  id : String,
) -> SketchGroup raise SketchError {
  match self.group_index(id) {
    Some(i) => self.groups[i]
    None => raise Unknown(id)
  }
}

///|
/// Capture the curves `members` and the points `loose` into the group from where
/// they and its axis are: each point's place in the frame, each radius' share of
/// the axis, and the constraints held.
fn Sketch::capture(
  self : Sketch,
  group : SketchGroup,
  members : Array[Int32],
  loose : Array[Int32],
) -> Unit raise SketchError {
  guard self.curve_index(group.axis) is Some(axis) else {
    raise Unknown(group.axis)
  }
  guard self.curves[axis].kind is Line(a~, b~) else {
    raise WrongKind(group.axis, "a group's axis must be a line")
  }
  let o = self.point(a).unwrap_or(@values.vec2_zero)
  let d = self.point(b).unwrap_or(@values.vec2_zero) - o
  let l2 = d.dot(d)
  if !(@values.is_finite(l2) && l2 > 1.0e-18) {
    raise Invalid("the group's axis has no length")
  }
  let l = l2.sqrt()
  group.length = l
  let points = self.member_points(members)
  let on_members = Set(points)
  let loose = loose.filter(p => !on_members.contains(p) && p != a && p != b)
  points.append(loose)
  group.loose = loose.filter_map(p => self.points.get(p).map(p => p.id))
  group.curves = members.filter_map(c => self.curves.get(c).map(c => c.id))
  let places = []
  for p in points {
    if p != a && p != b && self.points.get(p) is Some(q) {
      let r = q.pos - o
      places.push((q.id, @values.vec2(r.dot(d) / l2, r.dot(d.perp()) / l2)))
    }
  }
  group.points = places
  let radii = []
  for c in members {
    if self.curves.get(c)
      is Some({ id, kind: Circle(r~, ..) | Ellipse(r~, ..), .. }) {
      radii.push((id, r / l))
    }
  }
  group.radii = radii
  let inside = self.inside(self.reach(members, loose, Some(axis)))
  // What was inside and drove while the group existed goes on driving.
  let driving = Set([])
  if self.group_index(group.id) is Some(i) {
    let old = self.groups[i]
    match old.open {
      Some(open) =>
        for c in open.driving {
          driving.insert(c)
        }
      None => {
        let held = Set(old.held)
        for c in self.inside(self.group_reach(old)) {
          if !held.contains(c) {
            driving.insert(c)
          }
        }
      }
    }
  }
  group.held = inside.filter(c => !driving.contains(c))
}

///|
/// The ids of the driving constraints wholly inside the reach.
fn Sketch::inside(self : Sketch, reach : Reach) -> Array[String] {
  let out = []
  for c in self.constraints {
    if !c.driven && !c.kind.ties_outside() && reach.holds(c.kind) {
      out.push(c.id)
    }
  }
  out
}

///|
/// Change a closed group, and capture its shape again from where its curves are:
/// its scale, its name (`Some("")` for none), curves to add and to remove, by id.
/// What became of the held constraints that are no longer inside comes with it.
pub fn Sketch::edit_group(
  self : Sketch,
  id : String,
  scale? : GroupScale,
  name? : String,
  add~ : Array[String] = [],
  remove~ : Array[String] = [],
) -> (GroupMade, Released) raise SketchError {
  let old = self.group_named(id)
  if old.is_open() {
    raise Invalid(
      "group \{old.label()} is open for editing its contents: close it first",
    )
  }
  for r in remove {
    if !old.curves.contains(r) {
      raise Invalid("`\{r}` is not a member of group \{old.label()}")
    }
  }
  let ids = old.curves.filter(c => !remove.contains(c))
  ids.append(add)
  let members = self.group_members(ids, Some(id))
  let new_name = group_name(name)
  self.rescale_held(old)
  let group = old.copy()
  if scale is Some(s) {
    group.scale = s
  }
  if name is Some(_) {
    group.name = new_name
  }
  self.capture(group, members, self.loose_points(group))
  group.check()
  let held = Set(group.held)
  let gone = old.held.filter(h => !held.contains(h))
  self.replace_group(group)
  let released = self.release(gone)
  (self.made(group), released)
}

///|
/// Put the group in the place of the one with its id.
fn Sketch::replace_group(self : Sketch, group : SketchGroup) -> Unit {
  if self.group_index(group.id) is Some(i) {
    self.groups[i] = group
  }
}

///|
fn Sketch::made(self : Sketch, b : SketchGroup) -> GroupMade {
  {
    group: b.id,
    axis: b.axis,
    origin: self.group_origin(b),
    held: b.held.copy(),
  }
}

///|
/// Say whether what a group holds is drawn while it is closed.
pub fn Sketch::set_group_show_held(
  self : Sketch,
  id : String,
  show : Bool,
) -> GroupMade raise SketchError {
  let b = self.group_named(id)
  b.show_held = show
  self.made(b)
}

///|
/// Turn a group back into plain geometry, its axis staying as a construction
/// line. What it held drives again where it holds, plain dimensions brought to
/// the group's size first; the rest is removed. The former members come back.
pub fn Sketch::ungroup(
  self : Sketch,
  id : String,
) -> (Array[String], Released) raise SketchError {
  let group = self.group_named(id)
  self.rescale_held(group)
  if self.group_index(id) is Some(i) {
    self.groups.remove(i) |> ignore
  }
  (group.curves, self.release(group.held))
}

///|
/// Open a group to edit its contents in place: its members are ordinary geometry
/// until it closes, and everything outside, its axis included, stays where it is.
/// What it held drives again where it holds; a direction in the sketch that no
/// longer holds, the group having turned, becomes the same line's direction to
/// the axis; the rest is removed. Another open group is closed first: its id
/// comes back.
pub fn Sketch::open_group(
  self : Sketch,
  id : String,
) -> (Released, String?) raise SketchError {
  if self.group_named(id).is_open() {
    return ({ restored: [], dropped: [], }, None)
  }
  let other = self.open_group_now().map(b => b.id)
  if other is Some(other) {
    self.close_group(other) |> ignore
  }
  let b = self.group_named(id)
  self.rescale_held(b)
  let held = Set(b.held)
  let driving = self.inside(self.group_reach(b)).filter(c => !held.contains(c))
  let members = Set(b.curves)
  let outside = self.curves.filter(c => !members.contains(c.id)).map(c => c.id)
  let own = b.points.map(p => p.0)
  let owned = Set(own)
  let points = self.points.filter(p => !owned.contains(p.id)).map(p => p.id)
  let released = self.release_onto(b.held, self.curve_index(b.axis))
  b.held = []
  b.open = Some({ driving, outside, points, own, })
  b.check()
  (released, other)
}

///|
/// `release`, with a line's direction in the sketch that no longer holds put onto
/// the line `axis`.
fn Sketch::release_onto(
  self : Sketch,
  ids : Array[String],
  axis : Int32?,
) -> Released {
  let out : Released = { restored: [], dropped: [], }
  for id in ids {
    guard self.constraint_index(id) is Some(ci) else { continue }
    if self.holds_now(ci) {
      out.restored.push(id)
    } else if axis is Some(a) && self.direction_on_axis(ci, a) is Some(kind) {
      self.constraints[ci].kind = kind
      out.restored.push(id)
    } else {
      self.constraints.remove(ci) |> ignore
      out.dropped.push(id)
    }
  }
  out
}

///|
/// A constraint on a line's direction in the sketch as one on its direction to
/// the line `axis`, where both are now.
fn Sketch::direction_on_axis(
  self : Sketch,
  ci : Int32,
  axis : Int32,
) -> ConstraintKind? {
  let l = match self.constraints[ci] {
    { kind: Horizontal(l~) | Vertical(l~), .. } => l
    { kind: LineAngle(l~, ..), param: None, .. } => l
    _ => return None
  }
  if l == axis || !self.is_line(l) || !self.is_line(axis) {
    return None
  }
  let rest = self.at_rest()
  let (a, b) = rest.line(l)
  let (o, x) = rest.line(axis)
  let (u, w) = (b - a, x - o)
  if u.dot(u) <= 1.0e-24 || w.dot(w) <= 1.0e-24 {
    return None
  }
  let theta = @det.atan2((u.x * w.y - u.y * w.x).abs(), u.dot(w))
  let candidates : Array[ConstraintKind] = [
    Parallel(a=l, b=axis),
    Perpendicular(a=l, b=axis),
  ]
  for value in [theta, PI - theta] {
    for flip in [false, true] {
      candidates.push(Angle(a=l, b=axis, value~, flip~))
    }
  }
  candidates.iter().find_first(k => self.kind_residual(k) <= CONSISTENT)
}

///|
/// Close an open group: capture its shape again on its axis, which did not move.
/// The curves, and the points on no curve, made while it was open join it; the
/// constraints wholly inside are held, except those that drove when it was
/// opened. A group left with no curve goes with its axis.
pub fn Sketch::close_group(
  self : Sketch,
  id : String,
) -> GroupClosed raise SketchError {
  self.close_group_taking(id, true)
}

///|
/// `close_group`; without `adopt` nothing made while it was open joins.
fn Sketch::close_group_taking(
  self : Sketch,
  id : String,
  adopt : Bool,
) -> GroupClosed raise SketchError {
  let b = self.group_named(id)
  guard b.open is Some(open) else {
    raise Invalid("group \{b.label()} is not open")
  }
  let outside = Set(open.outside)
  outside.insert(b.axis)
  let was = Set(b.curves)
  let check = MemberCheck::new(self, Some(id))
  // The members still there, then the curves drawn since, in sketch order.
  let wanted = b.curves.filter(c => check.index.contains(c))
  if adopt {
    for c in self.curves {
      // A guide line comes with its spline.
      if c.spline_guide_owner() is None &&
        !outside.contains(c.id) &&
        !was.contains(c.id) &&
        !(check.owner.get(c.id) is Some(o) && o.id != id) {
        wanted.push(c.id)
      }
    }
  }
  let members = []
  let added = []
  let left_out = []
  for c in wanted {
    let i = check.admit(self, c) catch {
      _ => {
        left_out.push(c)
        continue
      }
    }
    members.push(i)
    if !was.contains(c) {
      added.push(c)
    }
  }
  if members.is_empty() {
    if self.group_index(id) is Some(i) {
      self.groups.remove(i) |> ignore
    }
    self.remove_group_axes([b.axis])
    return { made: None, added, left_out, }
  }
  // With the guide lines of the splines, but for those of another group.
  self.add_guides_of(members, self.splines_among(members))
  members.retain(i => {
    !(check.owner.get(self.curves[i].id) is Some(o) && o.id != id)
  })
  if members.length() > MAX_GROUP_CURVES {
    raise TooLarge
  }
  // The points on no curve: the members on their own, and those made since.
  let loose = self.loose_points(b)
  if adopt {
    let known = Set(open.points)
    for p in open.own {
      known.insert(p)
    }
    let on_curve = self.points_in_use()
    for i, p in self.points {
      if !on_curve.contains(i) && !known.contains(p.id) {
        loose.push(i)
      }
    }
  }
  let group = b.copy()
  self.capture(group, members, loose)
  group.open = None
  group.check()
  self.replace_group(group)
  { made: Some(self.made(group)), added, left_out, }
}

///|
/// Close every open group with what was made while it was open. One that cannot be
/// captured is ungrouped: its curves stay, with every constraint driving.
pub fn Sketch::close_open_groups(self : Sketch) -> Unit {
  self.close_every_open(true)
}

///|
/// Close every open group with the members it lists and nothing else, as for a
/// design just read.
pub fn Sketch::close_open_groups_as_saved(self : Sketch) -> Unit {
  self.close_every_open(false)
}

///|
fn Sketch::close_every_open(self : Sketch, adopt : Bool) -> Unit {
  for id in self.groups.filter(b => b.is_open()).map(b => b.id) {
    try self.close_group_taking(id, adopt) |> ignore catch {
      _ => self.groups = self.groups.filter(b => b.id != id)
    }
  }
}

///|
/// The ids of the points and curves the constraint names, and the constraint with
/// their indices taken out.
fn Sketch::constraint_shape(
  self : Sketch,
  c : Constraint,
) -> (Constraint, Array[String?], Array[String?]) {
  let (ps, cs) = c.kind.indices()
  let kind = c.kind.remap(_ => Some(0), _ => Some(0)).unwrap_or(c.kind)
  (
    { ..c, kind, },
    ps.map(p => self.points.get(p).map(p => p.id)),
    cs.map(k => self.curves.get(k).map(k => k.id)),
  )
}

///|
/// The curve with its indices taken out, and the ids of its points.
fn Sketch::curve_shape(self : Sketch, c : Curve) -> (Curve, Array[String?]) {
  (
    { ..c, kind: c.kind.map_points(_ => 0), },
    c.kind.point_ids().map(p => self.points.get(p).map(p => p.id)),
  )
}

///|
/// The group each member and axis is in, by ids.
fn Sketch::group_owners(self : Sketch) -> Map[String, String] {
  let out = Map([])
  for b in self.groups {
    for c in b.curves {
      out[c] = b.id
    }
    out[b.axis] = b.id
  }
  out
}

///|
/// Is the constraint none of the open group's: it names the group's axis, or
/// nothing inside. `contents` is from `open_contents`.
fn Sketch::outside_group(
  self : Sketch,
  c : Constraint,
  axis : Int32?,
  contents : (Array[Bool], Array[Bool]),
) -> Bool {
  let (ps, cs) = c.kind.indices()
  let ends = match axis {
    Some(a) => self.ends_of(a)
    None => []
  }
  cs.any(k => Some(k) == axis) ||
  ps.any(p => ends.contains(p)) ||
  !(ps.any(p => contents.0.get(p) == Some(true)) ||
  cs.any(k => contents.1.get(k) == Some(true)))
}

///|
/// What an edit since `before` changed outside the group that was open there and
/// still is: the first curve, point or constraint changed, moved, removed or put
/// in a group, or a constraint added that names nothing inside, or the group's
/// axis. `None` when nothing was, or the group is no longer open.
pub fn Sketch::outside_change(self : Sketch, before : Sketch) -> String? {
  guard before.open_group_now() is Some(open) &&
    self.open_group_now() is Some(now) &&
    now.id == open.id &&
    before.open_contents() is Some((free, inside)) &&
    self.open_contents() is Some(contents_now) else {
    return None
  }
  let curves_now : Map[String, Curve] = Map([])
  for c in self.curves {
    curves_now[c.id] = c
  }
  let points_now : Map[String, SPoint] = Map([])
  for p in self.points {
    points_now[p.id] = p
  }
  let (owned, owned_now) = (before.group_owners(), self.group_owners())
  for i, c in before.curves {
    if inside[i] {
      continue
    }
    guard curves_now.get(c.id) is Some(now) &&
      before.curve_shape(c) == self.curve_shape(now) &&
      owned.get(c.id) == owned_now.get(c.id) else {
      return Some(c.id)
    }
  }
  for i, p in before.points {
    if !free[i] && points_now.get(p.id) != Some(p) {
      return Some(p.id)
    }
  }
  let constraints_now : Map[String, Constraint] = Map([])
  for c in self.constraints {
    constraints_now[c.id] = c
  }
  let had = Set([])
  let axis = before.curve_index(open.axis)
  for c in before.constraints {
    had.insert(c.id)
    if before.outside_group(c, axis, (free, inside)) {
      guard constraints_now.get(c.id) is Some(now) &&
        before.constraint_shape(c) == self.constraint_shape(now) else {
        return Some(c.id)
      }
    }
  }
  let axis = self.curve_index(open.axis)
  for c in self.constraints {
    if !had.contains(c.id) && self.outside_group(c, axis, contents_now) {
      return Some(c.id)
    }
  }
  None
}

///|
/// The id of the group's origin, the start of its axis.
fn Sketch::group_origin(self : Sketch, b : SketchGroup) -> String {
  match self.curve_index(b.axis) {
    Some(a) =>
      match self.ends_of(a) {
        [o, ..] =>
          match self.points.get(o) {
            Some(p) => p.id
            None => ""
          }
        _ => ""
      }
    None => ""
  }
}

///|
/// The curves `ids` as members of one group, each once. `except` is the group
/// being edited.
fn Sketch::group_members(
  self : Sketch,
  ids : Array[String],
  except : String?,
) -> Array[Int32] raise SketchError {
  if ids.is_empty() {
    raise Invalid("name the curves to make a group of")
  }
  if ids.length() > MAX_GROUP_CURVES {
    raise TooLarge
  }
  let check = MemberCheck::new(self, except)
  let members = []
  let seen = Set([])
  for id in ids {
    if seen.insert_and_check(id) {
      members.push(check.admit(self, id))
    }
  }
  // The guide lines of the splines, when no other group has them.
  let named = members.length()
  self.add_guides_of(members, self.splines_among(members))
  for i in members[named:] {
    check.admit(self, self.curves[i].id) |> ignore
  }
  members
}

///|
/// The box round the curves: their points, and the reach of circles and ellipses.
fn Sketch::members_box(
  self : Sketch,
  members : Array[Int32],
) -> (@values.Vec2, @values.Vec2)? {
  let mut lo = @values.vec2(@double.infinity, @double.infinity)
  let mut hi = @values.vec2(@double.neg_infinity, @double.neg_infinity)
  fn grow(p : @values.Vec2, r : Double) {
    lo = @values.vec2(fmin(lo.x, p.x - r), fmin(lo.y, p.y - r))
    hi = @values.vec2(fmax(hi.x, p.x + r), fmax(hi.y, p.y + r))
  }

  for c in members {
    guard self.curves.get(c) is Some(curve) else { continue }
    for p in curve.kind.point_ids() {
      guard self.point(p) is Some(p) else { return None }
      grow(p, 0.0)
    }
    match curve.kind {
      Circle(c~, r~) => if self.point(c) is Some(c) { grow(c, r.abs()) }
      Ellipse(c~, m~, r~) =>
        if self.point(c) is Some(c) && self.point(m) is Some(m) {
          grow(c, fmax(c.dist(m), r.abs()))
        }
      _ => ()
    }
  }
  if lo.is_finite() && hi.is_finite() {
    Some((lo, hi))
  } else {
    None
  }
}

///|
/// Do the groups check out: within the limits, ids of their own, lengths and
/// places finite, and each closed one holding only constraints wholly inside.
pub fn Sketch::validate_groups(self : Sketch) -> Unit raise SketchError {
  if self.groups.length() > CEILING_CURVES {
    raise TooLarge
  }
  let ids = Set([])
  for b in self.groups {
    if !ids.insert_and_check(b.id) {
      raise Duplicate(b.id)
    }
    b.check()
  }
  let kinds : Map[String, ConstraintKind] = Map([])
  for c in self.constraints {
    kinds[c.id] = c.kind
  }
  for b in self.groups {
    if b.is_open() || b.held.is_empty() {
      continue
    }
    let reach = self.group_reach(b)
    for h in b.held {
      if kinds.get(h) is Some(k) && !reach.holds(k) {
        raise Invalid(
          "group \{b.label()} holds `\{h}`, which is not wholly inside it",
        )
      }
    }
  }
}
