// The joints and poses that flexible occurrences of a linked subassembly have from its design.
// Ported from `sync_doc_inner` of `crates/engine/src/cmd/component_link_tree.rs`.

///|
/// Way down from the linked component to `inner`: through the first occurrence of each component
/// between them, as a joint of the design reaches it. `None` when it isn't inside.
fn way_down(
  top : UInt64,
  at : Map[UInt64, (UInt64, UInt64)],
  first : Map[UInt64, UInt64],
  inner : UInt64,
) -> Array[UInt64]? {
  let way = []
  let mut now = inner
  for _ in 0..<=MAX_DEPTH {
    guard at.get(now) is Some((_, parent)) else { return None }
    way.push(now)
    if parent == top {
      return Some(way.rev())
    }
    guard parent != 0 && first.get(parent) is Some(up) else { return None }
    now = up
  }
  None
}

///|
/// The assembly's record, made when there is none.
fn Tree::assembly(self : Tree) -> Map[String, Json] {
  if self.root.get("assembly") is Some(Object(assembly)) {
    assembly
  } else {
    let assembly = Map([])
    self.root["assembly"] = Json::object(assembly)
    assembly
  }
}

///|
/// Take joints out with the motion links, study keys and history folders that name them.
fn Tree::remove_joints(self : Tree, gone : Set[UInt64]) -> Unit {
  let of_gone = (item : Json, name : String) => {
    item is Object(item) && gone.contains(id_at(item, name))
  }
  if self.root.get("assembly") is Some(Object(assembly)) {
    keep_items(assembly, "joints", j => !of_gone(j, "id"))
    keep_items(assembly, "links", l => !of_gone(l, "a") && !of_gone(l, "b"))
    for study in objects(assembly, "studies") {
      keep_items(study, "keys", k => !of_gone(k, "joint"))
    }
  }
  for group in objects(self.root, "timeline_groups") {
    keep_items(group, "joints", id => {
      !(whole(Some(id)) is Some(id) && gone.contains(id))
    })
  }
}

///|
/// The occurrence a side of a joint's record is on.
fn side_at(j : Map[String, Json], side : String) -> UInt64 {
  if j.get(side) is Some(Object(side)) {
    id_at(side, "occurrence")
  } else {
    0
  }
}

///|
/// Give each flexible occurrence the design's joints, each on its own copy of what is inside. A
/// joint it has already keeps its name, its values and whether it is suppressed. Answers the joints
/// by their ids in the design, and what the design holds still and what is flexible in it.
fn Tree::follow_joints(
  self : Tree,
  top : UInt64,
  source : Source,
  flexible : Array[UInt64],
  before : Map[UInt64, Map[UInt64, UInt64]],
  recorded : Set[UInt64],
  occurrences : Map[UInt64, UInt64],
  said : Array[String],
) -> (Map[UInt64, Map[UInt64, UInt64]], Set[UInt64], Set[UInt64]) raise @timeline.Refused {
  let joints : Map[UInt64, Map[UInt64, UInt64]] = Map([])
  let fixed = Set([])
  let nested = Set([])
  let at : Map[UInt64, (UInt64, UInt64)] = Map([])
  let first : Map[UInt64, UInt64] = Map([])
  let tops : Map[UInt64, String] = Map([])
  for o in self.occurrences() {
    let id = id_at(o, "id")
    let component = id_at(o, "component")
    at[id] = (component, id_at(o, "parent"))
    if !first.contains(component) {
      first[component] = id
    }
    if component == top {
      tops[id] = text_at(o, "name")
    }
  }
  // The joints this link made: in its record, and on an occurrence of the component.
  let theirs = (j : Map[String, Json]) => {
    recorded.contains(id_at(j, "id")) &&
    tops.contains(side_at(j, "a")) &&
    side_at(j, "a") == side_at(j, "b")
  }
  let staying = self.joint_list().filter(j => !theirs(j)).length()
  let carried = Set([])
  if source.joints is Some(design) && !flexible.is_empty() {
    for id in design.fixed {
      if occurrences.get(id) is Some(id) {
        fixed.insert(id)
      }
    }
    for id in design.nested {
      if occurrences.get(id) is Some(id) {
        nested.insert(id)
      }
    }
    let side = (occurrence : UInt64, o : @joints.Origin) => {
      let inside = []
      if o.occurrence != 0 {
        guard occurrences.get(o.occurrence) is Some(here) &&
          way_down(top, at, first, here) is Some(way) else {
          return None
        }
        inside.append(way)
      }
      for id in o.inside {
        guard occurrences.get(id) is Some(here) else { return None }
        inside.push(here)
      }
      if inside.length() > MAX_DEPTH {
        return None
      }
      Some({ ..o, occurrence, inside, })
    }
    let names : Names = {
      taken: Set::from_iter(
        self.joint_list().iter().map(j => text_at(j, "name")),
      ),
      next: Map([]),
    }
    let assembly = self.assembly()
    let mut full = false
    for occurrence in flexible {
      let mine : Map[UInt64, UInt64] = Map([])
      if !full {
        for j in design.joints {
          guard side(occurrence, j.a) is Some(a) &&
            side(occurrence, j.b) is Some(b) else {
            continue
          }
          let list = list_of(assembly, "joints")
          let known = match before.get(occurrence) {
            Some(had) => had.get(j.id).filter(id => !carried.contains(id))
            None => None
          }
          let place = match known {
            Some(id) =>
              list.search_by(item => {
                item is Object(item) &&
                id_at(item, "id") == id &&
                side_at(item, "a") == occurrence &&
                side_at(item, "b") == occurrence
              })
            None => None
          }
          let id = match place {
            Some(i) => {
              let here = @joints.Joint::read(list[i]) catch {
                e => refuse(e.message())
              }
              let values = if here.kind == j.kind &&
                here.values.length() == j.values.length() {
                j.clamped(here.values)
              } else {
                j.clamped(j.values)
              }
              let rest = j.rest.copy()
              if here.rest.get("captured") is Some(place) {
                rest["captured"] = place
              }
              let next = {
                ..j,
                id: here.id,
                name: here.name,
                suppressed: here.suppressed,
                a,
                b,
                values,
                rest,
              }
              list[i] = next.to_json()
              here.id
            }
            None => {
              if staying + carried.length() >= MAX_JOINTS {
                full = true
                break
              }
              let id = self.take_joint_id()
              let name = names.joint(
                tops.get(occurrence).unwrap_or(self.name(top)),
                j.name,
              )
              list.push({ ..j, id, name, a, b, }.to_json())
              id
            }
          }
          mine[j.id] = id
          carried.insert(id)
        }
      }
      joints[occurrence] = mine
    }
    if full {
      said.push(
        "\{self.name(top)}: this design has no room for all of the linked design's joints",
      )
    }
    if design.left > 0 {
      said.push(
        "\{design.left} of the linked design's joints are not carried: a side can't be found, both sides are on what moves as one, or a side is on a second place of what a flexible occurrence's joints move",
      )
    }
  }
  let dropped = Set([])
  for j in self.joint_list() {
    if theirs(j) && !carried.contains(id_at(j, "id")) {
      dropped.insert(id_at(j, "id"))
    }
  }
  if !dropped.is_empty() {
    self.remove_joints(dropped)
  }
  // The motion links between an occurrence's joints are the design's.
  if source.joints is Some(design) {
    for _, mine in joints {
      let own = Set::from_iter(mine.values())
      let assembly = self.assembly()
      keep_items(assembly, "links", l => {
        !(l is Object(l) &&
        own.contains(id_at(l, "a")) &&
        own.contains(id_at(l, "b")))
      })
      for l in design.links {
        if mine.get(l.a) is Some(a) && mine.get(l.b) is Some(b) {
          list_of(assembly, "links").push({ ..l, a, b, }.to_json())
        }
      }
    }
  }
  (joints, fixed, nested)
}

///|
/// An id that nothing has, joints included.
fn Tree::take_joint_id(self : Tree) -> UInt64 raise @timeline.Refused {
  let mut next = id_at(self.root, "next_id")
  for j in self.joint_list() {
    next = UInt64::max(next, id_at(j, "id") + 1)
  }
  self.root["next_id"] = id_json(next)
  self.take_id()
}

///|
/// A flexible occurrence keeps a pose only for what its joints still move. The poses the design has
/// for flexible subassemblies in it are taken as it has them now.
fn Tree::follow_poses(
  self : Tree,
  top : UInt64,
  source : Source,
  joints : Map[UInt64, Map[UInt64, UInt64]],
  fixed : Set[UInt64],
  nested : Set[UInt64],
  occurrences : Map[UInt64, UInt64],
  shifted : Set[UInt64],
) -> Unit raise @timeline.Refused {
  let ours = Set::from_iter(occurrences.values())
  let tops = Set([])
  for o in self.occurrences() {
    if id_at(o, "component") == top {
      tops.insert(id_at(o, "id"))
    }
  }
  // The copies that joints move.
  let moved : Array[(UInt64, Array[UInt64], UInt64)] = []
  let list = self.joint_list()
  for occurrence, mine in joints {
    let own = Set::from_iter(mine.values())
    for j in list {
      if !own.contains(id_at(j, "id")) {
        continue
      }
      for side in ["a", "b"] {
        if j.get(side) is Some(Object(side)) &&
          ids(side.get("inside")) is [.. above, inner] &&
          !fixed.contains(inner) {
          moved.push(
            (
              occurrence,
              above.to_owned().filter(id => nested.contains(id)),
              inner,
            ),
          )
        }
      }
    }
  }
  let before = if self.root.get("assembly") is Some(Object(assembly)) {
    assembly.get("poses")
  } else {
    None
  }
  if before is None && source.poses.is_empty() {
    return
  }
  let (_, now) = @joints.read_linked(self.root) catch {
    e => refuse(e.message())
  }
  let poses = now.filter(p => {
    !ours.contains(p.occurrence) &&
    !shifted.contains(p.inner) &&
    (
      !tops.contains(p.occurrence) ||
      moved.contains((p.occurrence, p.through, p.inner))
    )
  })
  for p in source.poses {
    let through = p.through.filter_map(id => occurrences.get(id))
    if occurrences.get(p.occurrence) is Some(occurrence) &&
      through.length() == p.through.length() &&
      occurrences.get(p.inner) is Some(inner) &&
      p.transform.is_placement() {
      poses.push({ occurrence, through, inner, transform: p.transform, })
    }
  }
  let poses = @joints.poses_in_order(poses)
  if poses.is_empty() {
    self.assembly().remove("poses")
  } else {
    self.assembly()["poses"] = Json::array(poses.map(p => p.to_json()))
  }
}

///|
/// Occurrence `o` no longer shows what the linked component `top` has: the joints and the pose it
/// has for itself go.
fn Tree::forget_placement(self : Tree, top : UInt64, o : UInt64) -> Unit {
  let tree = self.kept(top)
  let gone = match flexible_of(tree).get(o) {
    Some(mine) => Set::from_iter(mine.values())
    None => Set([])
  }
  if tree.get("flexible") is Some(Object(all)) {
    all.remove(o.to_string())
    // What the design holds still is kept for flexible occurrences only.
    if all.is_empty() {
      tree.remove("flexible")
      tree.remove("fixed")
    }
  }
  self.remove_joints(gone)
  if self.root.get("assembly") is Some(Object(assembly)) {
    keep_items(assembly, "poses", p => {
      !(p is Object(p) && id_at(p, "occurrence") == o)
    })
    if assembly.is_empty() {
      self.root.remove("assembly")
    }
  }
}
