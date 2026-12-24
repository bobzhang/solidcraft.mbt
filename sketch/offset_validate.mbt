// Checking the records of convex offsets: who owns which id, and that no offset
// follows itself. Ported from `validate_offset_topologies` in
// `crates/sketch/src/offset_topology.rs`.

///|
/// What the records are checked against.
priv struct OffsetIds {
  points : Map[String, Int32]
  curves : Map[String, Int32]
  /// Ids of points and constraints.
  others : Set[String]
  /// The ids of the curves that use each point.
  owners : Map[Int32, Set[String]]
  /// The associations and the curves seen so far.
  groups : Set[String]
  outputs : Set[String]
}

///|
fn OffsetIds::of(sk : Sketch) -> OffsetIds {
  let ids : OffsetIds = {
    points: Map([]),
    curves: Map([]),
    others: Set([]),
    owners: Map([]),
    groups: Set([]),
    outputs: Set([]),
  }
  for i, p in sk.points {
    ids.points[p.id] = i
    ids.others.insert(p.id)
  }
  for c in sk.constraints {
    ids.others.insert(c.id)
  }
  for l in sk.links {
    ids.others.insert(l.id)
  }
  for w in sk.wires {
    ids.others.insert(w.id)
  }
  for i, c in sk.curves {
    ids.curves[c.id] = i
    for p in c.kind.point_ids() {
      match ids.owners.get(p) {
        Some(users) => users.insert(c.id)
        None => ids.owners[p] = Set([c.id])
      }
    }
  }
  ids
}

///|
fn id_ok(id : String) -> Bool {
  !id.is_empty() && byte_length(id) <= 512
}

///|
/// Check who owns the curves and points of convex offsets, without looking at any
/// geometry.
pub fn Sketch::validate_offset_topologies(
  self : Sketch,
) -> Unit raise SketchError {
  if self.topology_count() == 0 {
    return
  }
  let ids = OffsetIds::of(self)
  let mut total = 0
  for record in self.offsets {
    guard record.topology is Some(topology) else { continue }
    let count = topology.roles.length()
    if count > MAX_TOTAL_ROLES || total + count > MAX_TOTAL_ROLES {
      raise Invalid("damaged convex offset topology")
    }
    total += count
    self.validate_offset_topology(record, topology, ids)
  }
  if ids.groups.iter().any(id => ids.outputs.contains(id)) {
    raise Invalid("offset group/output identity alias")
  }
  self.validate_offset_order()
}

///|
fn Sketch::validate_offset_topology(
  self : Sketch,
  record : OffsetChain,
  topology : OffsetTopology,
  ids : OffsetIds,
) -> Unit raise SketchError {
  let count = topology.roles.length()
  if topology.version != 1 ||
    !record.closed ||
    !id_ok(topology.id) ||
    count < 3 ||
    count > MAX_ROLES ||
    count != record.sources.length() ||
    !@values.is_finite(record.distance) ||
    record.distance.abs() <= 1.0e-9 ||
    record.distance.abs() >= 1.0e9 ||
    ids.groups.contains(topology.id) ||
    ids.groups.length() >= MAX_TOPOLOGIES ||
    ids.curves.contains(topology.id) ||
    ids.others.contains(topology.id) {
    raise Invalid("damaged convex offset topology")
  }
  ids.groups.insert(topology.id)
  let active = topology.roles.filter(r => !r.retired).map(r => r.output)
  if active.length() < 3 || record.outputs != active {
    raise Invalid("damaged offset active role order")
  }
  let made = Set(topology.roles.map(r => r.output))
  let sources = Set([])
  for i, role in topology.roles {
    let (source, forward) = record.sources[i]
    if !id_ok(source) ||
      sources.contains(source) ||
      !id_ok(role.output) ||
      !id_ok(role.start) ||
      !id_ok(role.end) ||
      role.start == role.end ||
      role.output == source ||
      ids.outputs.contains(role.output) ||
      ids.others.contains(role.output) {
      raise Invalid("damaged offset reserved identity")
    }
    sources.insert(source)
    ids.outputs.insert(role.output)
    self.validate_offset_role(source, forward, role, made, ids)
  }
  if record.sources.any(s => made.contains(s.0)) {
    raise Invalid("offset source/output alias")
  }
}

///|
fn Sketch::validate_offset_role(
  self : Sketch,
  source : String,
  forward : Bool,
  role : OffsetRole,
  made : Set[String],
  ids : OffsetIds,
) -> Unit raise SketchError {
  let source = or_invalid(ids.curves.get(source), "missing offset source role")
  let centre = match (self.curves[source].kind, role.kind) {
    (Line(..), Line) => None
    (Arc(c~, ..), Arc) => Some(c)
    _ => raise Invalid("offset source changed role kind")
  }
  if role.retired && role.kind != Arc {
    raise Invalid("only offset arcs may retire")
  }
  let end = (id : String) => {
    or_invalid(ids.points.get(id), "missing offset endpoint role")
  }
  let (a, b) = (end(role.start), end(role.end))
  for p in [a, b] {
    if p == 0 ||
      !self.points[p].fixed ||
      self.points[p].link is Some(_) ||
      !(ids.owners.get(p) is Some(users) &&
      !users.is_empty() &&
      users.iter().all(id => made.contains(id))) {
      raise Invalid("offset endpoints must be fixed private group roles")
    }
  }
  if role.retired {
    if ids.curves.contains(role.output) {
      raise Invalid("retired offset curve is still active")
    }
    return
  }
  let output = or_invalid(
    ids.curves.get(role.output),
    "missing active offset curve",
  )
  let valid = match self.curves[output].kind {
    Line(a=pa, b=pb) => role.kind == Line && pa == a && pb == b
    Arc(c~, a=pa, b=pb) =>
      role.kind == Arc &&
      centre == Some(c) &&
      (if forward { pa == a && pb == b } else { pa == b && pb == a })
    _ => false
  }
  if !valid || self.curves[output].link is Some(_) {
    raise Invalid("active offset curve has incompatible point roles")
  }
}

///|
/// Refuse offsets that follow each other round, and curves two offsets made.
fn Sketch::validate_offset_order(self : Sketch) -> Unit raise SketchError {
  let analytic = self.offsets.length()
  let count = analytic + self.freeform_offsets.length()
  let mut budget = count + 2 * self.freeform_offsets.length()
  for r in self.offsets {
    budget += r.sources.length() +
      (match r.topology {
        Some(t) => t.roles.length()
        None => r.outputs.length()
      })
    if budget > MAX_TOPOLOGY_WORK {
      break
    }
  }
  if budget > MAX_TOPOLOGY_WORK {
    raise Invalid("offset dependency work limit")
  }
  let producer : Map[String, Int32] = Map([])
  let produces = (id : String, index : Int32) => {
    if producer.contains(id) {
      raise SketchError::Invalid("offset output has multiple producers")
    }
    producer[id] = index
  }
  for index, record in self.offsets {
    match record.topology {
      Some(t) =>
        for r in t.roles {
          produces(r.output, index)
        }
      None =>
        for id in record.outputs {
          produces(id, index)
        }
    }
  }
  for index, record in self.freeform_offsets {
    produces(record.output, analytic + index)
  }
  let edges = Array::makei(count, index => {
    let parents = Set([])
    let follow = (id : String) => {
      if producer.get(id) is Some(parent) {
        parents.insert(parent)
      }
    }
    if index < analytic {
      self.offsets[index].sources.each(s => follow(s.0))
    } else {
      follow(self.freeform_offsets[index - analytic].source)
    }
    parents
  })
  // 1 while what it follows is looked at, 2 once done.
  let colour = Array::make(count, 0)
  for start in 0..<count {
    if colour[start] != 0 {
      continue
    }
    let stack = [(start, false)]
    while stack.pop() is Some((node, finish)) {
      if finish {
        colour[node] = 2
        continue
      }
      if colour[node] == 2 {
        continue
      }
      if colour[node] == 1 {
        raise Invalid("cyclic offset association")
      }
      colour[node] = 1
      stack.push((node, true))
      for parent in edges[node] {
        stack.push((parent, false))
      }
    }
  }
}
