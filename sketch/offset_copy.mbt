// Copying offsets with their curves. An offset is more than its dimension: the sketch
// keeps a record of the curves it follows and of those it made, by id. A copy of those
// curves needs a record of its own, over the copies' ids, before a dimension can drive
// it. Ported from `crates/sketch/src/offset_copy.rs`.

///|
/// The offsets copied with their curves, still over the ids of the sketch they were
/// copied from.
pub struct CopiedOffsets {
  analytic : Array[OffsetChain]
  freeform : Array[FreeformOffset]
  freeform_chains : Array[FreeformChainOffset]
}

///|
/// Whether one of them made the curve `output`, or keeps that id for a corner arc it
/// has no room for now.
pub fn CopiedOffsets::owns_output(
  self : CopiedOffsets,
  output : String,
) -> Bool {
  self.analytic.any(o => o.owns_output(output)) ||
  self.freeform.any(o => o.output == output) ||
  self.freeform_chains.any(o => o.outputs.contains(output))
}

///|
/// The offsets whose sources and outputs are all among the curves `copied`, by id. An
/// offset copied in part is left out: its curves are then plain geometry.
pub fn Sketch::offsets_among(
  self : Sketch,
  copied : Set[String],
) -> CopiedOffsets {
  fn all(sources : Array[(String, Bool)], outputs : Array[String]) {
    sources.all(s => copied.contains(s.0)) &&
    outputs.all(id => copied.contains(id))
  }

  {
    analytic: self.offsets
    .filter(o => all(o.sources, o.outputs))
    .map(o => o.copy()),
    freeform: self.freeform_offsets.filter(o => {
      copied.contains(o.source) && copied.contains(o.output)
    }),
    freeform_chains: self.freeform_chain_offsets
    .filter(o => all(o.sources, o.outputs))
    .map(o => o.copy()),
  }
}

///|
/// The id its copy has.
fn copied_id(
  ids : Map[String, String],
  id : String,
) -> String raise SketchError {
  match ids.get(id) {
    Some(copy) => copy
    None => raise Unknown(id)
  }
}

///|
fn copied_sources(
  ids : Map[String, String],
  sources : Array[(String, Bool)],
) -> Array[(String, Bool)] raise SketchError {
  sources.map(s => (copied_id(ids, s.0), s.1))
}

///|
/// Make `copied` again on the copies of its curves, which the sketch already has.
/// `ids` gives the id each copied curve and point has here. The ids an offset keeps for
/// corner arcs it has no room for now get new ones too, which are added to `ids`.
pub fn Sketch::add_copied_offsets(
  self : Sketch,
  copied : CopiedOffsets,
  ids : Map[String, String],
) -> Unit raise SketchError {
  // The points an offset places are fixed, and the checks every refresh makes expect
  // it.
  let placed : Set[String] = Set([])
  for offset in copied.analytic {
    let offset = offset.copy()
    if offset.topology is Some(topology) {
      if self.topology_count() >= MAX_TOPOLOGIES {
        raise TooLarge
      }
      topology.id = self.next_id("o")
      for role in topology.roles {
        if role.retired {
          ids[role.output] = self.next_id(
            if role.kind == Arc {
              "a"
            } else {
              "l"
            },
          )
        }
        role.output = copied_id(ids, role.output)
        role.start = copied_id(ids, role.start)
        role.end = copied_id(ids, role.end)
        placed.insert(role.start)
        placed.insert(role.end)
      }
    }
    offset.sources = copied_sources(ids, offset.sources)
    offset.outputs = offset.outputs.map(id => copied_id(ids, id))
    self.offsets.push(offset)
  }
  let splines : Set[String] = Set([])
  for offset in copied.freeform {
    let output = copied_id(ids, offset.output)
    self.freeform_offsets.push({
      ..offset,
      source: copied_id(ids, offset.source),
      output,
    })
    splines.insert(output)
  }
  for offset in copied.freeform_chains {
    self.freeform_chain_offsets.push({
      ..offset,
      sources: copied_sources(ids, offset.sources),
      outputs: offset.outputs.map(id => copied_id(ids, id)),
    })
  }
  for curve in self.curves {
    if splines.contains(curve.id) {
      for p in curve.kind.point_ids() {
        self.points[p].fixed = true
      }
    }
  }
  for point in self.points {
    if placed.contains(point.id) {
      point.fixed = true
    }
  }
}
