// What a placed body is called. Ported from `placed_name`, `WorldNames` and
// `occurrence_number` of `crates/doc/src/assembly.rs`.

///|
/// What naming the placed bodies of a design needs, worked out once.
priv struct WorldNames {
  by_id : Map[UInt64, Occurrence]
  by_name : Map[String, Array[Occurrence]]
  first_of : Map[UInt64, Occurrence]
  bodies : Set[String]
  /// Some name could be taken for a label or for the key that stands in for one.
  reserved : Bool
}

///|
fn WorldNames::new(document : Document, bodies : ArrayView[Body]) -> WorldNames {
  let by_id = Map([])
  let by_name : Map[String, Array[Occurrence]] = Map([])
  let first_of = Map([])
  let mut reserved = false
  for o in document.occurrences {
    if !by_id.contains(o.id) {
      by_id[o.id] = o
    }
    match by_name.get(o.name) {
      Some(list) => list.push(o)
      None => by_name[o.name] = [o]
    }
    if !first_of.contains(o.component) {
      first_of[o.component] = o
    }
    reserved = reserved || o.name.contains("/") || o.name.contains("@occ[")
  }
  let names = Set([])
  for b in bodies {
    names.insert(b.name)
    reserved = reserved || b.name.contains("@occ[")
  }
  { by_id, by_name, first_of, bodies: names, reserved, }
}

///|
/// The name of the body `source` of `component` where `path` places it: its own at the
/// component's first place, else with the names of the occurrences it goes through.
fn WorldNames::name(
  self : WorldNames,
  source : String,
  component : UInt64,
  path : Array[UInt64],
) -> String {
  let first = []
  let mut c = component
  for _ in 0..<1000 {
    guard c != 0 && self.first_of.get(c) is Some(o) else { break }
    first.push(o.id)
    c = o.parent
  }
  first.rev_in_place()
  if path == first {
    return source
  }
  let names = path.filter_map(id => self.by_id.get(id).map(o => o.name))
  let candidate = "\{source} (\{names.join("/")})"
  // How many placements the label could mean, counted up to 2.
  let mut counts : Map[UInt64, Int32] = { 0: 1 }
  for name in names {
    let next : Map[UInt64, Int32] = Map([])
    for o in self.by_name.get(name).unwrap_or([]) {
      if counts.get(o.parent) is Some(count) {
        let n = next.get(o.component).unwrap_or(0) + count
        next[o.component] = if n > 2 { 2 } else { n }
      }
    }
    counts = next
  }
  let ambiguous = counts.get(component).unwrap_or(0) > 1
  if !ambiguous && !self.reserved && !self.bodies.contains(candidate) {
    return candidate
  }
  let ids = path.map(id => id.to_string()).join("/")
  let mut key = "\{Json::string(source).stringify()}@occ[\{ids}]"
  while self.bodies.contains(key) {
    key = key + "#"
  }
  key
}
