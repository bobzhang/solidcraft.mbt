// The order of the timeline and its folders. Ported from `timeline.reorder`, `reorder_many`,
// `move_many`, `group`, `ungroup`, `rename_group` and `move_to_group` of
// `crates/engine/src/cmd/edit.rs`, and `non_contiguous_timeline_group` and
// `common_timeline_group` of `crates/doc/src/document.rs`.
//
// A `History` is taken from a design, changed, and given back. What a new order does to the
// bodies is not looked at here: package timeline does.

///|
/// A folder of the timeline. Folders may be in one another; a feature or a joint is in one at most.
#derive(Eq)
pub struct Folder {
  id : UInt64
  mut name : String
  mut parent : UInt64?
  mut features : Array[UInt64]
  mut joints : Array[UInt64]
}

///|
/// The features of a design in their order, and its folders.
pub struct History {
  mut order : Array[UInt64]
  mut folders : Array[Folder]
  /// How many features count, when not all do.
  marker : Int32?
  priv names : Map[UInt64, String]
  priv mut next_id : UInt64
}

///|
fn Folder::copy(self : Folder) -> Folder {
  { ..self, features: self.features.copy(), joints: self.joints.copy(), }
}

///|
/// A timeline of its own, for changes that may not be kept.
pub fn History::copy(self : History) -> History {
  {
    ..self,
    order: self.order.copy(),
    folders: self.folders.map(f => f.copy()),
  }
}

///|
/// What a feature is called.
pub fn History::name(self : History, id : UInt64) -> String {
  self.names.get(id).unwrap_or("")
}

///|
/// The place of a feature, from 0.
pub fn History::place(self : History, id : UInt64) -> Int32 raise DesignError {
  guard self.order.search(id) is Some(i) else {
    raise Invalid("no feature `\{id}`")
  }
  i
}

///|
fn ids_at(fields : Map[String, Json], name : String) -> Array[UInt64] {
  items_at(fields, name).filter_map(id => whole(Some(id)))
}

///|
/// The order of the design's features and its folders.
pub fn Design::history(self : Design) -> History raise DesignError {
  self.settle()
  guard parse(self.text) is Object(root) else {
    raise Invalid("not a SolidCraft design (expected a JSON object)")
  }
  let order = []
  let names = Map([])
  let mut next_id = UInt64::max(1, whole(root.get("next_id")).unwrap_or(1))
  let past = id => if id >= next_id { next_id = id + 1 }
  for list in ["components", "occurrences"] {
    for item in items_at(root, list) {
      if item is Object(item) && whole(item.get("id")) is Some(id) {
        past(id)
      }
    }
  }
  for joint in joints_of(root) {
    if whole(joint.get("id")) is Some(id) {
      past(id)
    }
  }
  for i, item in items_at(root, "features") {
    guard item is Object(fields) && whole(fields.get("id")) is Some(id) else {
      raise Invalid("damaged design: feature \{i + 1} is not whole")
    }
    past(id)
    order.push(id)
    names[id] = text_at(fields, "name")
  }
  let folders = []
  for item in items_at(root, "timeline_groups") {
    guard item is Object(fields) && whole(fields.get("id")) is Some(id) else {
      raise Invalid("damaged design: a timeline folder is not whole")
    }
    past(id)
    folders.push({
      id,
      name: text_at(fields, "name"),
      parent: fields.get("parent").bind(id => whole(Some(id))),
      features: ids_at(fields, "features"),
      joints: ids_at(fields, "joints"),
    })
  }
  let marker = root
    .get("marker")
    .bind(n => whole(Some(n)))
    .map(n => n.to_int().clamp(min=0, max=order.length()))
  { order, folders, marker, names, next_id, }
}

///|
/// Give the design a timeline taken from it and changed since: the same features in another
/// order, and its folders.
pub fn Design::take_history(
  self : Design,
  history : History,
) -> Unit raise DesignError {
  let had = self.history()
  if self.newer {
    raise Invalid(
      "a later version of SolidCraft saved this design: its timeline can't be changed here",
    )
  }
  guard history.order.length() == had.order.length() &&
    history.order.iter().all(id => had.names.contains(id)) &&
    Set::from_array(history.order).length() == had.order.length() else {
    raise Invalid("this is the timeline of another design")
  }
  let edits = self.edits()
  if history.order != had.order {
    let texts = Map([])
    let places = edits.places.items(edits.find([Key("features")]).start)
    for i, place in places {
      texts[had.order[i]] = self.text[place.start:place.end].to_owned()
    }
    for i, place in places {
      if history.order[i] != had.order[i] &&
        texts.get(history.order[i]) is Some(text) {
        edits.changes.push((place, text))
      }
    }
  }
  let removed = had.folders
    .filter(f => !history.folders.any(o => o.id == f.id))
    .map(f => f.id)
  if history.folders != had.folders {
    if history.folders.is_empty() {
      edits.thin_object([], name => name == "timeline_groups")
    } else {
      edits.set_field(
        [],
        "timeline_groups",
        Json::array(
          history.folders.map(f => {
            let ids = (list : Array[UInt64]) => Json::array(list.map(id_json))
            let fields = Map([
              ("id", id_json(f.id)),
              ("name", Json::string(f.name)),
              ("parent", f.parent.map_or(Json::null(), id_json)),
              ("features", ids(f.features)),
            ])
            if !f.joints.is_empty() {
              fields["joints"] = ids(f.joints)
            }
            Json::object(fields)
          }),
        ),
      )
    }
    if history.next_id != had.next_id {
      edits.set_field([], "next_id", id_json(history.next_id))
    }
  }
  if !edits.changes.is_empty() {
    self.become(self.with_edits(edits))
  }
  if !removed.is_empty() {
    self.forget_columns(c => c is SuppressFolder(id) && removed.contains(id))
  }
}

///|
/// Take the columns of configurations out that `gone` takes, with their cells.
fn Design::forget_columns(
  self : Design,
  gone : (Column) -> Bool,
) -> Unit raise DesignError {
  guard parse(self.text) is Object(root) && root.contains("configs") else {
    return
  }
  let configs = configs_of(root)
  let places = []
  for i, column in configs.columns() {
    if gone(column) {
      places.push(i)
    }
  }
  if places.is_empty() {
    return
  }
  let edits = self.edits()
  let take = (path : Array[@inputs.Step]) => {
    edits.take_all_out(edits.places.items(edits.find(path).start), places)
  }
  take([Key("configs"), Key("columns")])
  for i, _ in items_at(configs.table, "rows") {
    take([Key("configs"), Key("rows"), At(i), Key("cells")])
  }
  self.become(self.with_edits(edits))
}

///|
fn History::folder(self : History, id : UInt64) -> Folder raise DesignError {
  guard self.folders.iter().find_first(f => f.id == id) is Some(folder) else {
    raise Invalid("no timeline folder \{id}")
  }
  folder
}

///|
/// The folders `roots` with all those in them, and the features they hold.
fn History::inside(
  self : History,
  roots : Array[UInt64],
) -> (Set[UInt64], Set[UInt64]) {
  let seen : Set[UInt64] = Set([])
  let features : Set[UInt64] = Set([])
  let pending = roots.copy()
  while pending.pop() is Some(id) {
    guard !seen.contains(id) else { continue }
    seen.insert(id)
    for folder in self.folders {
      if folder.id == id {
        for feature in folder.features {
          features.insert(feature)
        }
      }
      if folder.parent == Some(id) {
        pending.push(folder.id)
      }
    }
  }
  (seen, features)
}

///|
/// Whether `folder` is one of `moved` or in one, so that they can't go into it.
fn History::would_cycle(
  self : History,
  folder : UInt64,
  moved : Array[UInt64],
) -> Bool {
  let mut at = Some(folder)
  for _ in self.folders {
    guard at is Some(id) else { return false }
    if moved.contains(id) {
      return true
    }
    at = self.folders.iter().find_first(f => f.id == id).bind(f => f.parent)
  }
  at is Some(_)
}

///|
/// Put the features of each folder in the order of the timeline.
fn History::sort_folders(self : History) -> Unit {
  let places = Map([])
  for i, id in self.order {
    places[id] = i
  }
  for folder in self.folders {
    folder.features.sort_by_key(id => places.get(id).unwrap_or(2147483647))
  }
}

///|
/// The first folder whose features, with those of the folders in it, are not next to one another.
fn History::split_folder(self : History) -> Folder? {
  let places = Map([])
  for i, id in self.order {
    places[id] = i
  }
  // How many each folder holds, and the first and the last.
  let runs : Map[UInt64, (Int32, Int32, Int32)] = Map([])
  let inner : Map[UInt64, Int32] = Map([])
  for folder in self.folders {
    let mut run = (0, 2147483647, 0)
    for id in folder.features {
      if places.get(id) is Some(i) {
        run = (run.0 + 1, Int32::min(run.1, i), Int32::max(run.2, i))
      }
    }
    runs[folder.id] = run
    if !inner.contains(folder.id) {
      inner[folder.id] = 0
    }
    if folder.parent is Some(parent) {
      inner[parent] = inner.get(parent).unwrap_or(0) + 1
    }
  }
  let pending = self.folders.filter(f => inner.get(f.id) == Some(0))
  while pending.pop() is Some(folder) {
    let (count, first, last) = runs.get(folder.id).unwrap_or((0, 0, 0))
    if count > 0 && last - first + 1 != count {
      return Some(folder)
    }
    if folder.parent is Some(parent) &&
      runs.get(parent) is Some((n, a, b)) &&
      inner.get(parent) is Some(left) {
      if count > 0 {
        runs[parent] = (n + count, Int32::min(a, first), Int32::max(b, last))
      }
      inner[parent] = left - 1
      if left == 1 &&
        self.folders.iter().find_first(f => f.id == parent) is Some(outer) {
        pending.push(outer)
      }
    }
  }
  None
}

///|
fn History::check_folders(self : History) -> Unit raise DesignError {
  if self.split_folder() is Some(folder) {
    raise Invalid(
      "timeline folder `\{folder.name}` must contain one contiguous run of features",
    )
  }
}

///|
/// Where a move goes.
pub(all) enum Slot {
  /// Before the feature that is now at this place.
  Position(Int32)
  After(UInt64)
  Before(UInt64)
}

///|
/// The slot as a number, counted before the features that move are taken out.
fn History::slot(
  self : History,
  slot : Slot,
  moving : Array[UInt64],
) -> Int32 raise DesignError {
  let (word, id, more) = match slot {
    Position(n) => return Int32::max(0, n)
    After(id) => ("after", id, 1)
    Before(id) => ("before", id, 0)
  }
  let place = self.place(id)
  if moving.contains(id) {
    raise Invalid(
      "`\{word}` names \{self.name(id)}, which this call moves: name a feature that stays in place",
    )
  }
  place + more
}

///|
/// Move one feature: with a `Position` that is its new place, past the end the last one. Gives
/// the place it had and the one it has.
pub fn History::reorder(
  self : History,
  id : UInt64,
  slot : Slot,
) -> (Int32, Int32) raise DesignError {
  let from = self.place(id)
  let at = self.slot(slot, [id])
  let asked = if !(slot is Position(_)) && from < at { at - 1 } else { at }
  let to = Int32::min(asked, self.order.length() - 1)
  self.order.remove(from) |> ignore
  self.order.insert(to, id)
  self.sort_folders()
  self.check_folders()
  (from, to)
}

///|
/// Move features to a slot, in the order they have.
fn History::place_at(self : History, ids : Array[UInt64], slot : Int32) -> Unit {
  let slot = Int32::min(slot, self.order.length())
  let before = self.order[:slot].iter().filter(id => ids.contains(id)).count()
  let moving = self.order.filter(id => ids.contains(id))
  let rest = self.order.filter(id => !ids.contains(id))
  let at = Int32::min(slot - before, rest.length())
  self.order = [..rest[:at], ..moving, ..rest[at:]]
  self.sort_folders()
}

///|
/// Move several features together.
pub fn History::reorder_many(
  self : History,
  ids : Array[UInt64],
  slot : Slot,
) -> Unit raise DesignError {
  if ids.is_empty() {
    raise Invalid("`features` must list at least one feature")
  }
  for id in ids {
    self.place(id) |> ignore
  }
  self.place_at(ids, self.slot(slot, ids))
  self.check_folders()
}

///|
/// The features and folders of a call, looked up and each named once.
fn History::given(
  self : History,
  features : Array[UInt64],
  folders : Array[UInt64],
) -> (Array[UInt64], Array[UInt64]) raise DesignError {
  let once = (ids : Array[UInt64]) => {
    let out = []
    for id in ids {
      if !out.contains(id) {
        out.push(id)
      }
    }
    out
  }
  for id in features {
    self.place(id) |> ignore
  }
  for id in folders {
    self.folder(id) |> ignore
  }
  (once(features), once(folders))
}

///|
/// Move features and folders to a slot and into the folder `into`, or out of all folders.
pub fn History::move_many(
  self : History,
  features : Array[UInt64],
  folders : Array[UInt64],
  into : UInt64?,
  slot : Slot,
) -> Unit raise DesignError {
  let (features, folders) = self.given(features, folders)
  if features.is_empty() && folders.is_empty() {
    raise Invalid("list at least one feature or folder")
  }
  self.check_into(into, folders)
  let (_, nested) = self.inside(folders)
  let features = features.filter(id => !nested.contains(id))
  let moving = self.order.filter(id => {
    nested.contains(id) || features.contains(id)
  })
  let slot = self.slot(slot, moving)
  self.put_into(features, [], folders, into)
  self.place_at(moving, slot)
  self.check_folders()
}

///|
fn History::check_into(
  self : History,
  into : UInt64?,
  folders : Array[UInt64],
) -> Unit raise DesignError {
  if into is Some(into) {
    self.folder(into) |> ignore
    if self.would_cycle(into, folders) {
      raise Invalid(
        "a folder cannot be moved into itself or one of its descendants",
      )
    }
  }
}

///|
/// Take features, joints and folders out of the folders they are in and put them into another.
fn History::put_into(
  self : History,
  features : Array[UInt64],
  joints : Array[UInt64],
  folders : Array[UInt64],
  into : UInt64?,
) -> Unit {
  for folder in self.folders {
    folder.features = folder.features.filter(id => !features.contains(id))
    folder.joints = folder.joints.filter(id => !joints.contains(id))
    if Some(folder.id) == into {
      folder.features.append(features)
      folder.joints.append(joints)
    }
    if folders.contains(folder.id) {
      folder.parent = into
    }
  }
}

///|
/// Put features, joints and folders into the folder `into`, or out of all folders. Out of them
/// they go right after the folder they would split. Gives the names of those folders.
pub fn History::move_to_folder(
  self : History,
  features : Array[UInt64],
  joints : Array[UInt64],
  folders : Array[UInt64],
  into : UInt64?,
) -> Array[String] raise DesignError {
  let (features, folders) = self.given(features, folders)
  if features.is_empty() && joints.is_empty() && folders.is_empty() {
    raise Invalid("list at least one feature, joint or folder")
  }
  self.check_into(into, folders)
  let (_, leaving) = self.inside(folders)
  for id in features {
    leaving.insert(id)
  }
  self.put_into(features, joints, folders, into)
  self.sort_folders()
  let split = []
  if into is None {
    // Each turn mends one of the outermost folders.
    for _ in self.folders {
      guard self.split_folder() is Some(folder) else { break }
      let mut outer = folder
      for _ in self.folders {
        guard outer.parent is Some(parent) &&
          self.folders.iter().find_first(f => f.id == parent) is Some(next) else {
          break
        }
        outer = next
      }
      let (_, kept) = self.inside([outer.id])
      guard self.order.search_by(id => kept.contains(id)) is Some(first) &&
        self.order.rev().search_by(id => kept.contains(id)) is Some(back) else {
        break
      }
      let last = self.order.length() - 1 - back
      let run = self.order[first:last + 1].to_owned()
      if run.iter().any(id => !kept.contains(id) && !leaving.contains(id)) {
        break
      }
      if self.marker is Some(marker) && marker <= last {
        let back = run[:Int32::max(0, marker - first)]
          .iter()
          .filter(id => !kept.contains(id))
          .map(id => "`\{self.name(id)}`")
          .collect()
        if !back.is_empty() {
          let them = if back.length() == 1 { "it" } else { "them" }
          raise Invalid(
            "moving \{and_list(back)} out of timeline folder `\{outer.name}` would put \{them} after the history marker, which rolls \{them} back: move the history marker past the folder first",
          )
        }
      }
      self.order = [
        ..self.order[:first],
        ..run.filter(id => kept.contains(id)),
        ..run.filter(id => !kept.contains(id)),
        ..self.order[last + 1:],
      ]
      self.sort_folders()
      split.push(outer.name)
    }
  }
  self.check_folders()
  split
}

///|
/// "A, B and C".
pub fn and_list(names : Array[String]) -> String {
  match names {
    [] => ""
    [one] => one
    [.. rest, last] => "\{rest.to_owned().join(", ")} and \{last}"
  }
}

///|
/// The innermost folder that holds all of these, itself or in one of its own
/// (`common_timeline_group`).
fn History::common(
  self : History,
  features : Array[UInt64],
  folders : Array[UInt64],
) -> UInt64? {
  let parent = (id : UInt64) => {
    self.folders
    .iter()
    .find_first(f => f.id == id)
    .bind(f => f.parent)
    .filter(p => self.folders.any(f => f.id == p))
  }
  let around = (start : UInt64?) => {
    let out = []
    let mut at = start
    while at is Some(id) && !out.contains(id) {
      out.push(id)
      at = parent(id)
    }
    out
  }
  let all = [
    ..features.map(id => {
      around(
        self.folders
        .iter()
        .find_first(f => f.features.contains(id))
        .map(f => f.id),
      )
    }),
    ..folders.map(id => around(parent(id))),
  ]
  guard all.get(0) is Some(first) else { return None }
  first.iter().find_first(id => all.all(list => list.contains(id)))
}

///|
/// Where a new folder goes.
pub(all) enum Place {
  /// Into the folder that all of its features are in already.
  Around
  Top
  Inside(UInt64)
}

///|
/// Make a folder of features, joints and folders. Without a `name` it is called `Folder` and a
/// number. Gives its id.
pub fn History::group(
  self : History,
  features : Array[UInt64],
  joints : Array[UInt64],
  folders : Array[UInt64],
  name~ : String = "",
  place~ : Place = Around,
) -> UInt64 raise DesignError {
  if self.folders.length() >= MAX_FEATURES {
    raise Invalid("a design holds at most \{MAX_FEATURES} timeline folders")
  }
  let (features, folders) = self.given(features, folders)
  let name = name.trim().to_owned()
  if name.iter().count() > 128 {
    raise Invalid("`name` must be 1…128 characters")
  }
  let name = if name != "" {
    name
  } else {
    let mut n = self.folders.length() + 1
    while self.folders.any(f => f.name == "Folder\{n}") {
      n += 1
    }
    "Folder\{n}"
  }
  let parent = match place {
    Around => self.common(features, folders)
    Top => None
    Inside(id) => {
      self.folder(id) |> ignore
      Some(id)
    }
  }
  if parent is Some(parent) && self.would_cycle(parent, folders) {
    raise Invalid("a new folder cannot contain an ancestor of its parent")
  }
  let (inner, nested) = self.inside(folders)
  let nested_joints = self.folders
    .filter(f => inner.contains(f.id))
    .iter()
    .flat_map(f => f.joints.iter())
    .collect()
  let features = features.filter(id => !nested.contains(id))
  let joints = joints.filter(id => !nested_joints.contains(id))
  let id = self.next_id
  self.next_id += 1
  self.folders.push({ id, name, parent, features: [], joints: [], })
  self.put_into(features, joints, folders, Some(id))
  self.sort_folders()
  if self.split_folder() is Some(broken) {
    // One around the new one was given features that are apart; another one lost some from
    // between those it keeps.
    let mut at = Some(id)
    let mut around = false
    for _ in self.folders {
      guard at is Some(one) else { break }
      if one == broken.id {
        around = true
      }
      at = self.folders.iter().find_first(f => f.id == one).bind(f => f.parent)
    }
    if !around {
      raise Invalid(
        "grouping these features would split timeline folder `\{broken.name}`: it would keep features on both sides of them. Make the new folder inside `\{broken.name}` instead (`parent`: \{broken.id})",
      )
    }
  }
  self.check_folders()
  id
}

///|
/// Take folders away; what they hold goes into the folder they are in.
pub fn History::ungroup(
  self : History,
  ids : Array[UInt64],
) -> Unit raise DesignError {
  if ids.is_empty() {
    raise Invalid("`groups` must list 1…10000 timeline folder ids")
  }
  let (_, ids) = self.given([], ids)
  let staying = (parent : UInt64?) => {
    let mut at = parent
    for _ in self.folders {
      guard at is Some(id) && ids.contains(id) else { return at }
      at = self.folders.iter().find_first(f => f.id == id).bind(f => f.parent)
    }
    None
  }
  let moved = self.folders
    .filter(f => ids.contains(f.id))
    .map(f => (staying(f.parent), f.features, f.joints))
  let parents = self.folders.map(f => staying(f.parent))
  for i, folder in self.folders {
    guard !ids.contains(folder.id) else { continue }
    folder.parent = parents[i]
    for one in moved {
      if one.0 == Some(folder.id) {
        folder.features.append(one.1)
        folder.joints.append(one.2)
      }
    }
  }
  self.folders = self.folders.filter(f => !ids.contains(f.id))
  self.sort_folders()
  self.check_folders()
}

///|
/// Give a folder another name.
pub fn History::rename_folder(
  self : History,
  id : UInt64,
  name : String,
) -> Unit raise DesignError {
  let folder = self.folder(id)
  let name = name.trim().to_owned()
  if name == "" || name.iter().count() > 128 {
    raise Invalid("`name` must be 1…128 characters")
  }
  folder.name = name
}

///|
/// The names of the fields by which one feature uses another.
let uses_by_id : Array[String] = [
  "sketch", "path_sketch", "cell_sketch", "profile", "feature", "axis_feature", "source",
  "features", "target_features", "tool_features", "tool_body_features", "body_features",
  "carry", "leave", "sources",
]

///|
fn used_in(value : Json, out : Set[UInt64], named : Set[String]) -> Unit {
  match value {
    Array(items) =>
      for item in items {
        used_in(item, out, named)
      }
    Object(fields) =>
      for name, value in fields {
        match (uses_by_id.contains(name), value) {
          (true, Number(_)) =>
            if whole(Some(value)) is Some(id) {
              out.insert(id)
            }
          (true, Array(items)) =>
            for item in items {
              match item {
                Number(_) => if whole(Some(item)) is Some(id) { out.insert(id) }
                _ => used_in(item, out, named)
              }
            }
          (true, String(text)) => if name == "feature" { named.insert(text) }
          _ => used_in(value, out, named)
        }
      }
    _ => ()
  }
}

///|
/// The features that come before one they use in `after` and did not in the design, each with the
/// names of those (`ahead_of_what_they_use`). What a sketch's own links use is left out, and so is
/// what is used by the name of a body or a face.
pub fn Design::ahead_of_used(
  self : Design,
  after : History,
) -> Array[(UInt64, Array[String])] raise DesignError {
  let before = self.history()
  guard parse(self.text) is Object(root) else { return [] }
  let was = Map([])
  let now = Map([])
  for i, id in before.order {
    was[id] = i
  }
  for i, id in after.order {
    now[id] = i
  }
  let found = Map([])
  for item in items_at(root, "features") {
    guard item is Object(fields) && whole(fields.get("id")) is Some(id) else {
      continue
    }
    let used : Set[UInt64] = Set([])
    let named : Set[String] = Set([])
    if text_at(fields, "type") != "sketch" {
      used_in(item, used, named)
    } else if fields.get("plane") is Some(plane) {
      used_in(plane, used, named)
    }
    for name in named {
      let ids = before.order.filter(id => before.name(id) == name)
      if ids is [one] {
        used.insert(one)
      }
    }
    let ahead = used
      .iter()
      .filter(other => {
        other != id &&
        was.get(id) is Some(a) &&
        was.get(other) is Some(b) &&
        now.get(id) is Some(c) &&
        now.get(other) is Some(d) &&
        b < a &&
        d > c
      })
      .collect()
    ahead.sort_by_key(id => now.get(id).unwrap_or(0))
    if !ahead.is_empty() {
      found[id] = ahead.map(id => before.name(id))
    }
  }
  after.order.filter_map(id => found.get(id).map(names => (id, names)))
}

///|
/// Write down the names the bodies of features have now, so that they keep them wherever the
/// features go: `names` has them by the feature that made them, in the order it made them
/// (`pin_body_names`).
pub fn Design::keep_body_names(
  self : Design,
  names : Map[UInt64, Array[String]],
) -> Unit raise DesignError {
  self.settle()
  guard parse(self.text) is Object(root) else {
    raise Invalid("not a SolidCraft design (expected a JSON object)")
  }
  let edits = self.edits()
  let kept = items_at(root, "reserved_body_names")
  let reserved = kept.copy()
  for i, item in items_at(root, "features") {
    guard item is Object(fields) &&
      whole(fields.get("id")) is Some(id) &&
      names.get(id) is Some(made) else {
      continue
    }
    for name in made {
      if name == "Body\{number_after("Body", name)}" &&
        !reserved.contains(Json::string(name)) {
        reserved.push(Json::string(name))
      }
    }
    let had = items_at(fields, "body_names")
    let now = had.copy()
    // An import's bodies that are left out keep the names stored for them.
    let skip = items_at(fields, "skip").filter_map(k => whole(Some(k)))
    let mut k = 0
    for name in made {
      while skip.contains(k.to_uint64()) {
        k += 1
      }
      while now.length() <= k {
        now.push(Json::string(""))
      }
      now[k] = Json::string(name)
      k += 1
    }
    if now != had {
      edits.set_field([Key("features"), At(i)], "body_names", Json::array(now))
    }
  }
  if reserved.length() > kept.length() {
    let words = reserved.filter_map(name => {
      if name is String(name) {
        Some(name)
      } else {
        None
      }
    })
    words.sort_by((a, b) => a.lexical_compare(b))
    edits.set_field(
      [],
      "reserved_body_names",
      Json::array(words.map(w => Json::string(w))),
    )
  }
  if !edits.changes.is_empty() {
    self.become(self.with_edits(edits))
  }
}

///|
/// After how many features the history is rolled back to, if it is.
pub fn Design::rolled_to(self : Design) -> Int32? raise DesignError {
  let history = self.history()
  history.marker.filter(n => n < history.order.length())
}

///|
/// Roll the history back to its first `n` features, or with all of them on to its end.
pub fn Design::roll_to(self : Design, n : Int32) -> Unit raise DesignError {
  let history = self.history()
  let edits = self.edits()
  if n < history.order.length() {
    edits.set_field([], "marker", Json::number(Int32::max(n, 0).to_double()))
  } else {
    edits.thin_object([], name => name == "marker")
  }
  self.become(self.with_edits(edits))
}
