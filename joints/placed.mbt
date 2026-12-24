// Linked subassemblies in the solve, and the poses that flexible occurrences of them have of the
// parts inside. Ported from `crates/doc/src/joints_placed.rs`.
//
// The joints of the linked design are joints of this design too, once for each flexible
// occurrence, with sides `{occurrence, inside}`. What they move gets a place of its own in the
// solve, a copy, for each such occurrence; where a copy stands is kept as a pose. A rigid
// occurrence moves as one.

///|
/// What a link keeps of the design it links to, by the ids here.
#derive(Eq, Debug)
pub(all) struct LinkTree {
  /// The component that is linked.
  component : UInt64
  occurrences : Array[UInt64]
  /// The occurrences of the component that are flexible, with the joints each has.
  flexible : Map[UInt64, Array[UInt64]]
  /// Occurrences its own design holds still.
  fixed : Array[UInt64]
  /// Occurrences that are flexible in its own design, at any depth.
  nested : Array[UInt64]
}

///|
/// Where one occurrence shows another one inside it.
#derive(Eq, Debug)
pub(all) struct PlacedPose {
  occurrence : UInt64
  /// The flexible occurrences between the two, the outermost first.
  through : Array[UInt64]
  inner : UInt64
  /// In the parent of `inner`.
  transform : Mat
}

///|
/// A copy of an inner occurrence, placed in the world.
#derive(Eq, Debug)
pub(all) struct PlacedCopy {
  occurrence : UInt64
  through : Array[UInt64]
  inner : UInt64
  world : Mat
}

///|
/// Whether the ids of `through` come in their order among `path`.
fn follows(through : ArrayView[UInt64], path : ArrayView[UInt64]) -> Bool {
  let mut k = 0
  for id in path {
    if k < through.length() && through[k] == id {
      k += 1
    }
  }
  k == through.length()
}

///|
/// Ids as a list is ordered: by the first that differs, a shorter one first.
fn compare_ids(a : ArrayView[UInt64], b : ArrayView[UInt64]) -> Int32 {
  let n = if a.length() < b.length() { a.length() } else { b.length() }
  for i in 0..<n {
    let c = a[i].compare(b[i])
    if c != 0 {
      return c
    }
  }
  a.length().compare(b.length())
}

///|
/// Which copy a pose is of, in the order they are kept in.
fn PlacedPose::compare_copy(self : PlacedPose, other : PlacedPose) -> Int32 {
  let c = self.occurrence.compare(other.occurrence)
  if c != 0 {
    return c
  }
  let c = self.inner.compare(other.inner)
  if c != 0 {
    return c
  }
  compare_ids(self.through, other.through)
}

///|
/// Poses in their order, the first of each copy.
pub fn poses_in_order(poses : Array[PlacedPose]) -> Array[PlacedPose] {
  let at = Array::makei(poses.length(), i => (i, poses[i]))
  at.sort_by((a, b) => {
    let c = a.1.compare_copy(b.1)
    if c != 0 {
      c
    } else {
      a.0.compare(b.0)
    }
  })
  let out = []
  for one in at {
    if !(out.last() is Some(last) && one.1.compare_copy(last) == 0) {
      out.push(one.1)
    }
  }
  out
}

///|
fn PlacedPose::is_of(
  self : PlacedPose,
  occurrence : UInt64,
  through : Array[UInt64],
  inner : UInt64,
) -> Bool {
  self.occurrence == occurrence &&
  self.inner == inner &&
  self.through == through
}

///|
/// Poses by the occurrence they are for.
struct Poses {
  by : Map[UInt64, Array[PlacedPose]]
}

///|
pub fn Poses::of(poses : Array[PlacedPose]) -> Poses {
  let by = Map([])
  for p in poses {
    by.get_or_init(p.occurrence, () => []).push(p)
  }
  { by, }
}

///|
/// The transform of the last occurrence of `path` in its parent: as the outermost occurrence
/// above it that has a pose for it says, else its own (`Poses::local`).
pub fn Poses::in_parent(
  self : Poses,
  path : ArrayView[UInt64],
  own : Mat,
) -> Mat {
  let above = path.length() - 1
  if self.by.is_empty() || above < 0 {
    return own
  }
  for i in 0..<above {
    let mut best : PlacedPose? = None
    for p in self.by.get(path[i]).unwrap_or([]) {
      if p.inner == path[above] && follows(p.through, path[i + 1:above]) {
        // The last of the longest.
        if !(best is Some(b) && b.through.length() > p.through.length()) {
          best = Some(p)
        }
      }
    }
    if best is Some(p) {
      return p.transform
    }
  }
  own
}

///|
/// An occurrence and the first occurrences of the components above it, the outermost first
/// (`first_chain`).
fn Index::chain(self : Index, occurrence : UInt64) -> Array[Part] {
  let chain = []
  let mut at = self.by_id.get(occurrence)
  for _ in 0..<=MAX_PLACEMENT_DEPTH {
    guard at is Some(p) else { break }
    chain.push(p)
    if p.parent == 0 {
      break
    }
    at = self.first(p.parent)
  }
  chain.rev()
}

///|
/// The world transform at the end of occurrences that lead from the root down.
fn Index::along(self : Index, chain : Array[Part]) -> Mat {
  let ids = chain.map(p => p.id)
  let mut m = Mat::identity()
  for i, p in chain {
    m = m.times(self.poses.in_parent(ids[:i + 1], p.transform))
  }
  m
}

///|
/// The occurrences below `top` down to the copy of `inner` under `through`; through the first
/// occurrence of a component that none of those shows (`way_through`).
fn Index::way_through(
  self : Index,
  top : Part,
  through : Array[UInt64],
  inner : UInt64,
) -> Array[UInt64]? {
  let way = []
  guard self.by_id.get(inner) is Some(start) else { return None }
  let mut at = start
  for _ in 0..<=MAX_PLACEMENT_DEPTH {
    way.push(at.id)
    if at.parent == top.component {
      return Some(way.rev())
    }
    if at.parent == 0 {
      return None
    }
    let mut next = None
    for id in through {
      if self.by_id.get(id) is Some(p) && p.component == at.parent {
        next = Some(p)
        break
      }
    }
    if next is None {
      next = self.first(at.parent)
    }
    guard next is Some(p) else { return None }
    at = p
  }
  None
}

///|
/// From the frame of `inside[from - 1]`, or of `top`, down to the last of `inside`.
fn Index::down(
  self : Index,
  top : Part,
  inside : Array[UInt64],
  from : Int32,
) -> Mat? {
  let mut component = top.component
  if from > 0 {
    guard self.by_id.get(inside[from - 1]) is Some(p) else { return None }
    component = p.component
  }
  let path = [top.id, ..inside[:from]]
  let mut m = Mat::identity()
  for id in inside[from:] {
    guard self.by_id.get(id) is Some(p) && p.parent == component else {
      return None
    }
    path.push(id)
    m = m.times(self.poses.in_parent(path, p.transform))
    component = p.component
  }
  Some(m)
}

///|
/// Where the placement `path` is, occurrences from the root down (`path_placement`).
pub fn Setting::path_world(self : Setting, path : ArrayView[UInt64]) -> Mat? {
  let index = Index::of(self)
  let chain = []
  let mut component = 0UL
  for id in path {
    guard index.by_id.get(id) is Some(p) && p.parent == component else {
      return None
    }
    chain.push(p)
    component = p.component
  }
  Some(index.along(chain))
}

///|
/// Which of the occurrences above a copy it is under.
fn LinkTree::context(
  self : LinkTree,
  above : ArrayView[UInt64],
) -> Array[UInt64] {
  above.iter().filter(id => self.nested.contains(id)).to_array()
}

///|
/// A copy the solve places on its own.
priv struct Body {
  id : UInt64
  occurrence : UInt64
  through : Array[UInt64]
  inner : UInt64
}

///|
/// Where a joint side is.
priv enum On {
  Outside
  /// Inside `top`, at `inside` from it down, on what the solve moves as `body`: a copy, or `top`
  /// itself. That is above `inside[from:]`.
  Within(top~ : Part, body~ : UInt64, inside~ : Array[UInt64], from~ : Int32)
  /// On another place of something that `top`'s joints move.
  Elsewhere(Part)
}

///|
/// Where a joint side is, for the commands (`Inside`).
#derive(Eq, Debug)
pub(all) enum Inside {
  /// Not in a linked subassembly.
  Apart
  /// It moves as one with the occurrence `top`.
  With(top~ : UInt64)
  /// On a copy that `top`'s joints move.
  Moved(top~ : UInt64, inner~ : UInt64, copy~ : UInt64)
  /// On another place of what they move than the first, where no joint can go.
  OtherPlace(top~ : UInt64)
}

///|
/// The linked subassemblies of a design as the solve needs them.
priv struct Copies {
  index : Index
  /// The occurrences of linked components that keep components.
  tops : Map[UInt64, LinkTree]
  /// All occurrences that links keep.
  kept : Set[UInt64]
  bodies : Array[Body]
}

///|
fn Setting::structured(self : Setting) -> Map[UInt64, LinkTree] {
  let trees = Map([])
  for tree in self.trees {
    if !tree.occurrences.is_empty() {
      trees[tree.component] = tree
    }
  }
  trees
}

///|
/// `None` without linked subassemblies; without `every` also when the joints can be solved as
/// they are.
fn Copies::of(setting : Setting, assembly : Assembly, every : Bool) -> Copies? {
  let trees = setting.structured()
  if trees.is_empty() {
    return None
  }
  let kept = Set([])
  let mut flexible = false
  for _, tree in trees {
    for o in tree.occurrences {
      kept.insert(o)
    }
    flexible = flexible || !tree.flexible.is_empty()
  }
  if !every &&
    !flexible &&
    !assembly.joints
    .iter()
    .any(j => kept.contains(j.a.occurrence) || kept.contains(j.b.occurrence)) {
    return None
  }
  let tops = Map([])
  for p in setting.parts {
    if trees.get(p.component) is Some(tree) {
      tops[p.id] = tree
    }
  }
  let copies = { index: Index::of(setting), tops, kept, bodies: [], }
  if flexible {
    copies.find_bodies(setting, assembly)
  }
  Some(copies)
}

///|
/// What a way down from `top` ends at, when the solve has that copy by it (`copy_at`).
fn Copies::copy_at(
  self : Copies,
  top : Part,
  tree : LinkTree,
  way : ArrayView[UInt64],
) -> (Array[UInt64], UInt64)? {
  guard way.last() is Some(last) else { return None }
  let through = tree.context(way[:way.length() - 1])
  if self.index.way_through(top, through, last) is Some(first) &&
    compare_ids(first, way) == 0 {
    Some((through, last))
  } else {
    None
  }
}

///|
/// The copies that the joints of each flexible occurrence move.
fn Copies::find_bodies(
  self : Copies,
  setting : Setting,
  assembly : Assembly,
) -> Unit {
  // Joints recorded as an occurrence's own, that are on it.
  let own : Map[UInt64, Array[Joint]] = Map([])
  let mut taken = 0
  for j in assembly.joints {
    let o = j.a.occurrence
    if j.suppressed || o != j.b.occurrence {
      continue
    }
    if taken >= MAX_JOINTS {
      break
    }
    taken += 1
    if self.tops.get(o) is Some(tree) &&
      tree.flexible.get(o) is Some(ids) &&
      ids.contains(j.id) {
      own.get_or_init(o, () => []).push(j)
    }
  }
  if own.is_empty() {
    return
  }
  let mut next = 0UL
  for p in setting.parts {
    if p.id > next {
      next = p.id
    }
  }
  next += 1
  for top in setting.parts {
    guard self.tops.get(top.id) is Some(tree) && own.get(top.id) is Some(mine) else {
      continue
    }
    let end = (side : Origin) => {
      match side.inside.last() {
        Some(last) if !tree.fixed.contains(last) =>
          self.copy_at(top, tree, side.inside)
        _ => None
      }
    }
    for copy in moving(mine.map(j => (end(j.a), end(j.b)))) {
      let (through, inner) = copy
      self.bodies.push({ id: next, occurrence: top.id, through, inner, })
      next += 1
    }
  }
}

///|
fn Copies::body(
  self : Copies,
  occurrence : UInt64,
  through : Array[UInt64],
  inner : UInt64,
) -> UInt64? {
  match
    self.bodies
    .iter()
    .find_first(b => {
      b.occurrence == occurrence && b.inner == inner && b.through == through
    }) {
    Some(b) => Some(b.id)
    None => None
  }
}

///|
/// The lowest copy on the way `inside` down from `top`, and its place on it.
fn Copies::lowest(
  self : Copies,
  top : Part,
  tree : LinkTree,
  inside : Array[UInt64],
) -> (Int32, UInt64)? {
  for q = inside.length() - 1; q >= 0; q = q - 1 {
    if self.body(top.id, tree.context(inside[:q]), inside[q]) is Some(body) {
      return Some((q, body))
    }
  }
  None
}

///|
fn Copies::on(self : Copies, side : Origin) -> On {
  let index = self.index
  let found : (Part, Array[UInt64])? = if !side.inside.is_empty() &&
    self.tops.contains(side.occurrence) {
    match index.by_id.get(side.occurrence) {
      Some(top) => Some((top, side.inside))
      None => None
    }
  } else if self.kept.contains(side.occurrence) {
    // Named alone: through the first occurrence of each component above.
    let chain = index.chain(side.occurrence)
    match chain.search_by(p => self.tops.contains(p.id)) {
      Some(i) =>
        Some((chain[i], [..chain[i + 1:].map(p => p.id), ..side.inside]))
      None => None
    }
  } else {
    // On an ordinary occurrence, through a flexible one inside it.
    match side.inside.search_by(id => self.tops.contains(id)) {
      Some(i) => {
        guard index.by_id.get(side.inside[i]) is Some(top) else {
          return Outside
        }
        let below = side.inside[i + 1:].to_owned()
        let way = [side.occurrence, ..side.inside[:i + 1]]
        if index.chain(top.id).map(p => p.id) == way && !below.is_empty() {
          Some((top, below))
        } else if below
          .iter()
          .any(inner => {
            self.bodies
            .iter()
            .any(b => b.occurrence == top.id && b.inner == inner)
          }) {
          return Elsewhere(top)
        } else {
          None
        }
      }
      None => None
    }
  }
  guard found is Some((top, inside)) &&
    !inside.is_empty() &&
    inside.length() <= MAX_PLACEMENT_DEPTH &&
    self.tops.get(top.id) is Some(tree) else {
    return Outside
  }
  match self.lowest(top, tree, inside) {
    Some((q, body)) =>
      if self.copy_at(top, tree, inside[:q + 1]) is Some(_) {
        Within(top~, body~, inside~, from=q + 1)
      } else {
        Elsewhere(top)
      }
    None => Within(top~, body=top.id, inside~, from=0)
  }
}

///|
/// The design as the solve takes it.
priv struct Expanded {
  assembly : Assembly
  copies : Copies
  start : Start
  refused : Array[Report]
}

///|
/// What the joints solved no longer say of the design's own.
priv struct Start {
  /// The occurrence held when nothing joined is fixed.
  anchor : UInt64?
  /// Whether a side is on a plane or an axis; by the joints solved for `None`.
  datum : Bool?
}

///|
let no_start : Start = { anchor: None, datum: None, }

///|
/// The joints with each side inside a subassembly on what the solve moves; `None` when they can
/// be solved as they are (`expand`).
fn Setting::expand(
  self : Setting,
  assembly : Assembly,
) -> Expanded? raise JointError {
  guard Copies::of(self, assembly, false) is Some(copies) else { return None }
  let joints = assembly.joints.copy()
  let refused = []
  let mut same = true
  let mut has_datum = false
  let mut seen = 0
  for at, j in assembly.joints {
    if j.suppressed {
      continue
    }
    if seen < MAX_JOINTS {
      has_datum = has_datum || j.a.snap.is_datum() || j.b.snap.is_datum()
    }
    seen += 1
    let mut now = j
    let mut why : String? = None
    let refuse = (words : String) => {
      refused.push(j.report(words))
      why = Some(words)
    }
    let side = (side : Origin) => {
      match copies.on(side) {
        Outside => side
        Elsewhere(top) => {
          refuse(
            "a side is on a second place of an occurrence that the joints of `\{top.name}` move: join to the first place of it",
          )
          side
        }
        Within(top~, body~, ..) if body == top.id && side.occurrence == top.id =>
          side
        Within(top~, body~, inside~, from~) => {
          let on_part = Some(self.on_part(side)) catch {
            NotCovered(why) => raise JointError::NotCovered(why)
            _ => None
          }
          match (on_part, copies.index.down(top, inside, from)) {
            (Some(on_part), Some(carried)) =>
              Origin::new(body, carried.times(on_part).snap())
            _ => {
              if body != top.id {
                refuse(
                  "a side's origin can't be found on the part of `\{top.name}` that its joints move: pick the origin again",
                )
              }
              side
            }
          }
        }
      }
    }
    let a = side(j.a)
    let b = side(j.b)
    if why is Some(_) {
      joints[at] = { ..j, suppressed: true, }
      same = false
      continue
    }
    if a != j.a || b != j.b {
      now = { ..j, a, b, }
      if both_datums(j.a, j.b) != both_datums(a, b) {
        now = { ..now, flip: !now.flip, }
      }
      joints[at] = now
      same = false
    }
  }
  if same {
    return None
  }
  let anchor = match joints.iter().find_first(j => !j.suppressed) {
    Some(j) =>
      match copies.bodies.iter().find_first(body => body.id == j.a.occurrence) {
        Some(body) => Some(body.occurrence)
        None => Some(j.a.occurrence)
      }
    None => None
  }
  Some({
    assembly: { ..assembly, joints, },
    copies,
    start: { anchor, datum: Some(has_datum), },
    refused,
  })
}

///|
fn both_datums(a : Origin, b : Origin) -> Bool {
  a.snap.is_datum() && b.snap.is_datum()
}

///|
/// The solution for the design itself: the copies as `placed`, and what is said of a copy said of
/// what it is a copy of (`fold`).
fn Expanded::fold(
  self : Expanded,
  setting : Setting,
  sol : Solution,
) -> Solution {
  let world = sol.world.copy()
  let dof = sol.dof.copy()
  let ungrounded = sol.ungrounded.copy()
  let bodies = self.copies.bodies
  let from_fixed = Set([])
  for body in bodies {
    if world.contains(body.id) && !ungrounded.contains(body.id) {
      from_fixed.insert(body.occurrence)
    }
  }
  let placed = sol.placed.copy()
  let dofs = []
  for body in bodies {
    let { id, occurrence, through, inner, } = body
    if world.get(id) is Some(m) {
      world.remove(id)
      placed.push({ occurrence, through, inner, world: m, })
    }
    if dof.get(id) is Some(n) {
      dof.remove(id)
      dofs.push((body, n))
    }
    if ungrounded.contains(id) {
      ungrounded.remove(id)
      ungrounded.insert(occurrence)
    }
  }
  for occurrence in from_fixed {
    ungrounded.remove(occurrence)
  }
  let mut fixed = sol.fixed
  let mut errors = sol.errors
  if bodies is [first, ..] {
    fixed = fixed.filter(o => o < first.id)
    errors = errors.map(e => {
      match bodies.iter().find_first(b => e.why.has_prefix(misplaced(b.id))) {
        Some(b) =>
          {
            ..e,
            why: "\{WOULD_PLACE}\{b.occurrence}'s own copy of occurrence \{b.inner}" +
            e.why[misplaced(b.id).length() - 1:].to_owned(),
          }
        None => e
      }
    })
  }
  setting.kept_dof(
    {
      ..sol,
      world,
      dof,
      ungrounded,
      placed,
      fixed,
      errors: [..errors, ..self.refused],
    },
    dofs,
  )
}

///|
/// How the error about a placement of `id` out of range starts, with the space after it.
fn misplaced(id : UInt64) -> String {
  "\{WOULD_PLACE}\{id} "
}

///|
/// What links keep has the freedom of what carries it: a copy, or the subassembly's occurrence
/// (`kept_dof`).
fn Setting::kept_dof(
  self : Setting,
  sol : Solution,
  copies : Array[(Body, Int32)],
) -> Solution {
  let trees = self.structured()
  if sol.dof.is_empty() || trees.is_empty() {
    return sol
  }
  let index = Index::of(self)
  let dof = sol.dof.copy()
  for _, all in trees {
    for kept in all.occurrences {
      let chain = index.chain(kept)
      guard chain.search_by(p => trees.contains(p.component)) is Some(i) &&
        trees.get(chain[i].component) is Some(tree) else {
        continue
      }
      let top = chain[i].id
      let below = chain[i + 1:].map(p => p.id)
      let mut carried = None
      for q = below.length() - 1; q >= 0 && carried is None; q = q - 1 {
        let through = tree.context(below[:q])
        for one in copies {
          let (body, n) = one
          if body.occurrence == top &&
            body.inner == below[q] &&
            body.through == through {
            carried = Some(n)
            break
          }
        }
      }
      if carried is None {
        carried = dof.get(top)
      }
      if carried is Some(n) {
        dof[kept] = n
      }
    }
  }
  { ..sol, dof, }
}

///|
/// What the solve moves for the occurrence at the end of `path` (by its first places when that is
/// empty), and from its frame to that one's (`stand_in`).
fn Setting::stand_in(
  self : Setting,
  expanded : Expanded?,
  occurrence : UInt64,
  path : Array[UInt64],
) -> (UInt64, Mat) {
  let same = (occurrence, Mat::identity())
  let trees = self.structured()
  if trees.is_empty() {
    return same
  }
  let index = Index::of(self)
  let mut chain = []
  if path.last() == Some(occurrence) && path.length() <= MAX_PLACEMENT_DEPTH + 1 {
    for id in path {
      guard index.by_id.get(id) is Some(p) else { return same }
      chain.push(p)
    }
  } else {
    chain = index.chain(occurrence)
  }
  guard chain.search_by(p => trees.contains(p.component)) is Some(i) else {
    return same
  }
  let top = chain[i]
  let inside = chain[i + 1:].map(p => p.id)
  // Another place of the subassembly is not what the solve moves.
  if inside.is_empty() ||
    index.chain(top.id).map(p => p.id) != chain[:i + 1].map(p => p.id) {
    return same
  }
  let mut body = top.id
  let mut from = 0
  if expanded is Some(x) &&
    trees.get(top.component) is Some(tree) &&
    x.copies.lowest(top, tree, inside) is Some((q, id)) {
    if x.copies.copy_at(top, tree, inside[:q + 1]) is None {
      return same
    }
    body = id
    from = q + 1
  }
  match index.down(top, inside, from) {
    Some(carry) => (body, carry)
    None => same
  }
}

///|
/// The copies that joints between `sides` move: those joined, through any number of joints, to
/// what stays (`None`). Where nothing stays the first side does. In the order of copies
/// (`moving`).
fn moving(
  sides : Array[((Array[UInt64], UInt64)?, (Array[UInt64], UInt64)?)],
) -> Array[(Array[UInt64], UInt64)] {
  let next : Map[(Array[UInt64], UInt64), Array[(Array[UInt64], UInt64)]] = Map([],
  )
  let todo = []
  let mut first = None
  for side in sides {
    match side {
      (Some(a), Some(b)) =>
        if a != b {
          next.get_or_init(a, () => []).push(b)
          next.get_or_init(b, () => []).push(a)
          if first is None {
            first = Some(a)
          }
        }
      (Some(inner), None) | (None, Some(inner)) => todo.push(inner)
      (None, None) => ()
    }
  }
  let mut still = None
  if todo.is_empty() {
    guard first is Some(a) else { return [] }
    still = first
    todo.append(next.get(a).unwrap_or([]))
  }
  let reached = Set([])
  while todo.pop() is Some(inner) {
    if Some(inner) != still && !reached.contains(inner) {
      reached.insert(inner)
      todo.append(next.get(inner).unwrap_or([]))
    }
  }
  let out = reached.to_array()
  out.sort_by((a, b) => {
    let c = compare_ids(a.0, b.0)
    if c != 0 {
      c
    } else {
      a.1.compare(b.1)
    }
  })
  out
}

///|
/// The poses after a solve placed copies, `None` when none moved (`apply_placed`). `self` has its
/// occurrences where the solve put them.
fn Setting::posed(
  self : Setting,
  placed : Array[PlacedCopy],
) -> Array[PlacedPose]? {
  if placed.is_empty() {
    return None
  }
  let index = Index::of(self)
  // Each with the copies above it inside its occurrence: their ids, what they are under and where
  // they are shown now. The outer ones first, as a pose is in the frame of the one above.
  let entries = []
  for copy in placed {
    guard index.by_id.get(copy.occurrence) is Some(top) &&
      index.way_through(top, copy.through, copy.inner) is Some(way) else {
      continue
    }
    let path = [top.id]
    let above = []
    for id in way[:way.length() - 1] {
      guard index.by_id.get(id) is Some(p) else { continue }
      let under = path[1:].filter(o => copy.through.contains(o))
      path.push(id)
      above.push((id, under, index.poses.in_parent(path, p.transform)))
    }
    entries.push((copy, above, index.world(top.id)))
  }
  entries.sort_by((a, b) => a.1.length().compare(b.1.length()))
  let poses = self.poses.copy()
  let before = poses.length()
  let mut changed = false
  let find = (o : UInt64, through : Array[UInt64], inner : UInt64) => {
    poses.search_by(p => p.is_of(o, through, inner))
  }
  for entry in entries {
    let (copy, above, top) = entry
    let mut parent = top
    for step in above {
      let (id, under, shown) = step
      let in_parent = match find(copy.occurrence, under, id) {
        Some(i) => poses[i].transform
        None => shown
      }
      parent = parent.times(in_parent)
    }
    guard parent.inverse() is Some(inverse) else { continue }
    let in_parent = inverse.times(copy.world)
    if !in_parent.is_placement() {
      continue
    }
    let at = find(copy.occurrence, copy.through, copy.inner)
    if at is Some(i) && !placement_moved(poses[i].transform, in_parent) {
      continue
    }
    let pose = {
      occurrence: copy.occurrence,
      through: copy.through,
      inner: copy.inner,
      transform: in_parent,
    }
    match at {
      Some(i) => poses[i] = pose
      None => poses.push(pose)
    }
    changed = true
  }
  if !changed {
    None
  } else if poses.length() > before {
    Some(poses_in_order(poses))
  } else {
    Some(poses)
  }
}

///|
/// The assembly with other poses.
pub fn Assembly::posed(self : Assembly, poses : Array[PlacedPose]?) -> Assembly {
  guard poses is Some(poses) else { return self }
  let rest = self.rest.copy()
  rest["poses"] = Json::array(poses.map(p => p.to_json()))
  { ..self, rest, }
}

///|
/// A side that names an occurrence inside a linked subassembly alone, through the occurrence of
/// that (`through_subassembly`).
fn Setting::through_subassembly(self : Setting, side : Origin) -> Origin {
  let trees = self.structured()
  if trees.is_empty() {
    return side
  }
  let chain = Index::of(self).chain(side.occurrence)
  guard chain.search_by(p => trees.contains(p.component)) is Some(i) else {
    return side
  }
  let below = chain[i + 1:].map(p => p.id)
  if below.is_empty() ||
    below.length() + side.inside.length() > MAX_PLACEMENT_DEPTH {
    return side
  }
  {
    occurrence: chain[i].id,
    inside: [..below, ..side.inside],
    snap: side.snap,
  }
}

///|
/// Where joint sides are in linked subassemblies.
pub fn Setting::sides_inside(
  self : Setting,
  assembly : Assembly,
  sides : Array[Origin],
) -> Array[Inside] {
  guard Copies::of(self, assembly, true) is Some(copies) else {
    return sides.map(_ => Inside::Apart)
  }
  sides.map(side => {
    match copies.on(side) {
      Outside => Apart
      Elsewhere(top) => OtherPlace(top=top.id)
      Within(top~, body~, inside~, from~) =>
        if body != top.id && from > 0 {
          Moved(top=top.id, inner=inside[from - 1], copy=body)
        } else {
          With(top=top.id)
        }
    }
  })
}

///|
/// Refuses sides in linked subassemblies that no joint can move against each other; whether that
/// says the two may be on one occurrence (`check_sides_inside`).
fn Setting::check_inside(
  self : Setting,
  assembly : Assembly,
  a : Origin,
  b : Origin,
) -> Bool raise JointError {
  if self.trees.is_empty() {
    return false
  }
  let inside = self.sides_inside(assembly, [a, b])
  for on in inside {
    if on is OtherPlace(top~) {
      let name = match self.parts.iter().find_first(p => p.id == top) {
        Some(p) => p.name
        None => ""
      }
      raise Invalid(
        "an origin is on a second place of a component that the joints of the flexible occurrence `\{name}` move: a joint here can be made to its first place only",
      )
    }
  }
  if a.occurrence != b.occurrence {
    return false
  }
  match (inside[0], inside[1]) {
    (Moved(copy=x, ..), Moved(copy=y, ..)) =>
      if x == y {
        raise Invalid(
          "both origins are on components that one joint of the linked subassembly moves together: they can't move against each other",
        )
      } else {
        true
      }
    (Moved(..), With(..)) | (With(..), Moved(..)) => true
    (With(top~), With(..)) =>
      raise Invalid(
        if self.trees.iter().any(t => t.flexible.contains(top)) {
          "both origins are on components that the joints of this flexible occurrence do not move: they move with it as one"
        } else {
          "both origins are inside one rigid occurrence of a linked subassembly, which moves as one: make it flexible (component.link_mode) to join them"
        },
      )
    _ => false
  }
}

///|
/// Refuses to change or delete a joint that a flexible occurrence has from its own design
/// (`linked_joint_refusal`).
fn Setting::free_joint(
  self : Setting,
  assembly : Assembly,
  id : UInt64,
  deleting~ : Bool = false,
) -> Unit raise JointError {
  let owner = self.trees
    .iter()
    .find_first(t => t.flexible.values().any(ids => ids.contains(id)))
  guard owner is Some(tree) else { return }
  let top = self.names.get(tree.component).unwrap_or("")
  let name = match assembly.joint(id) {
    Some(j) => j.name
    None => ""
  }
  raise Invalid(
    if deleting {
      "joint \{name} is the linked subassembly \{top}'s own: delete it in that design (Open Linked Design), then use Update Links (component.update_links); or make the occurrence rigid (component.link_mode), which takes that occurrence's joints from the linked design out of this assembly"
    } else {
      "joint \{name} is the linked subassembly \{top}'s own: change it in that design (Open Linked Design), then use Update Links (component.update_links)"
    },
  )
}

///|
/// Refuses to change how two joints of one flexible occurrence move together, both from its own
/// design (`linked_coupling_refusal`).
fn Setting::free_link(
  self : Setting,
  a : UInt64,
  b : UInt64,
) -> Unit raise JointError {
  let owner = self.trees
    .iter()
    .find_first(t => {
      t.flexible.values().any(ids => ids.contains(a) && ids.contains(b))
    })
  if owner is Some(tree) {
    let top = self.names.get(tree.component).unwrap_or("")
    raise Invalid(
      "both joints are the linked subassembly \{top}'s own, in one occurrence of it: that design says how they move together. Change it there, then use Update Links",
    )
  }
}

///|
/// Where an origin picked on the placement `path` goes (`origin_anchor`): the deepest occurrence
/// that its first placement shows there, and the ones below it.
fn Index::anchor(
  self : Index,
  path : ArrayView[UInt64],
) -> (UInt64, Array[UInt64]) {
  if path.is_empty() {
    return (0, [])
  }
  let last = path.length() - 1
  let mut k = 0
  while k < last {
    guard self.by_id.get(path[k]) is Some(p) &&
      self.first_of.get(p.component) is Some(first) &&
      first == path[k] else {
      break
    }
    k += 1
  }
  (path[k], path[k + 1:].to_owned())
}

///|
/// The origin `make` gives for the part that `path` places: occurrences from the root down.
/// `make` works on the part's first placement and gets what takes the picked one there.
pub fn Setting::on_copy(
  self : Setting,
  path : Array[UInt64],
  make : (UInt64, Mat) -> Origin raise JointError,
) -> Origin raise JointError {
  guard path.last() is Some(part) else { return make(0, Mat::identity()) }
  guard self.path_world(path) is Some(placed) else {
    raise Invalid("that occurrence path is not in the design")
  }
  let (occurrence, inside) = Index::of(self).anchor(path)
  if inside.is_empty() {
    return make(occurrence, Mat::identity())
  }
  guard placed.inverse() is Some(inverse) else {
    raise Invalid("invalid occurrence placement")
  }
  let on = make(part, self.world(part).times(inverse))
  { occurrence, inside, snap: on.snap, }
}

///|
/// The origin a pick is kept as, on the part that `path` places. The pick is in the coordinates
/// of the world.
pub fn Setting::pick_on(
  self : Setting,
  path : Array[UInt64],
  pick : Pick,
) -> Origin raise JointError {
  self.on_copy(path, (part, carry) => self.pick(part, pick.carried(carry)))
}

///|
fn Pick::carried(self : Pick, m : Mat) -> Pick {
  let point = (p : @values.Vec3?) => p.map(p => m.point(p))
  let vector = (d : @values.Vec3?) => d.map(d => m.vector(d))
  match self {
    AtFrame(origin~, z~, x~) =>
      AtFrame(origin=m.point(origin), z=m.vector(z), x=vector(x))
    AtPoint(point=at, z~, x~) =>
      AtPoint(point=m.point(at), z=vector(z), x=vector(x))
    OnPlane(name~, pick~, x~) => OnPlane(name~, pick=point(pick), x=vector(x))
    OnAxis(name~, pick~, x~) => OnAxis(name~, pick=point(pick), x=vector(x))
    OnPart(_) => self
  }
}
