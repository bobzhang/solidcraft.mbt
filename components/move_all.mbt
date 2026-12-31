// Several placements moved as one, as Align Scan moves the meshes picked. Ported from the part of
// `crates/engine/src/cmd/scan_align.rs` that places occurrences.

///|
/// Refuses a placement that is also moved by another of them: it is inside that one, or inside the
/// component that one places.
fn Tree::apart(
  self : Tree,
  ids : Array[UInt64],
) -> Unit raise @timeline.Refused {
  if ids.length() < 2 {
    return
  }
  let inside : Map[UInt64, Array[(UInt64, UInt64)]] = Map([])
  for o in self.occurrences() {
    let (id, component) = (id_at(o, "id"), id_at(o, "component"))
    inside.get_or_init(id_at(o, "parent"), () => []).push((id, component))
  }
  let seen : Map[UInt64, Set[UInt64]] = Map([])
  for id in ids {
    let top = id_at(self.need_occurrence(id), "component")
    let within = seen.get_or_init(top, () => {
      let found : Set[UInt64] = Set([])
      let passed : Set[UInt64] = Set([])
      let ahead = [top]
      while ahead.pop() is Some(component) {
        if passed.contains(component) {
          continue
        }
        passed.insert(component)
        for item in inside.get(component).unwrap_or([]) {
          found.insert(item.0)
          ahead.push(item.1)
        }
      }
      found
    })
    if ids.any(other => other != id && within.contains(other)) {
      refuse(
        "cannot align an occurrence together with a nested occurrence inside a shared component definition; align the parent occurrences instead",
      )
    }
  }
}

///|
/// The most placements moved as one.
const MOST_TOGETHER : Int32 = 64

///|
/// Move the placements at the ends of these paths together, `by` in the design's axes.
pub fn move_all(
  model : @build.Model,
  paths : Array[Array[UInt64]],
  by : @joints.Mat,
  move_grounded~ : Bool = false,
) -> Unit raise @timeline.Refused {
  if !by.is_placement() {
    refuse("alignment transform exceeds supported numeric range")
  }
  let once : Array[Array[UInt64]] = []
  for path in paths {
    if path.is_empty() {
      refuse("occurrence path is empty")
    }
    if !once.contains(path) {
      once.push(path)
    }
  }
  if once.is_empty() || once.length() > MOST_TOGETHER {
    refuse("give 1 to \{MOST_TOGETHER} occurrences")
  }
  // What is under another of them goes along with it.
  let tops = once.filter(path => {
    !once
    .iter()
    .any(other => {
      other.length() < path.length() && path[:other.length()] == other[:]
    })
  })
  let ids = tops.map(path => path[path.length() - 1])
  for i, id in ids {
    if ids[:i].contains(id) {
      refuse(
        "cannot align two placements of the same shared child occurrence at once; align their parent occurrences instead",
      )
    }
  }
  @timeline.changing(model, () => {
    let placed = edit(model, tree => {
      tree.apart(ids)
      let placed = tops.map(path => {
        let id = path[path.length() - 1]
        (id, tree.moved(id, by, true, Some(path), move_grounded))
      })
      placed.map(item => {
        let (id, next) = item
        let o = tree.need_occurrence(id)
        put(o, next)
        (id, text_at(o, "name"), next)
      })
    })
    for item in placed {
      stay_moved(model, item.0, item.1, item.2)
    }
  })
}
