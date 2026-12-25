// The bodies of a design for another one that links to it. Ported from `session_bodies` of
// `crates/engine/src/cmd/component_link.rs`, `world_state_placed` of `crates/doc/src/eval.rs` and
// `placements` of `crates/doc/src/assembly.rs`.

///|
/// Why a design can't be linked.
pub(all) suberror LinkError {
  CantLink(String)
  /// SolidCraft does it; this package does not.
  NotLinkedYet(String)
}

///|
/// A solid or surface body of a linked design.
pub struct SourceBody {
  /// The name the design shows it under.
  name : String
  /// Its own name in its component.
  own : String
  component : UInt64
  /// Its shape where the design has it.
  brep : @brep.Brep
  /// The names of its faces there.
  faces : Array[String]
  surface : Bool
  /// From where the design has it into its component.
  back : Placement
}

///|
/// The places of a design in the order SolidCraft lists them: what a component holds is noted
/// where it is found, and followed from the last one on.
fn Document::listed_placements(
  self : Document,
  left_out : Set[UInt64],
) -> Array[(UInt64, Array[UInt64], Placement)] {
  let by_path = self.placements(left_out)
  let inside : Map[UInt64, Array[Occurrence]] = Map([])
  for o in self.occurrences {
    if !left_out.contains(o.id) {
      match inside.get(o.parent) {
        Some(list) => list.push(o)
        None => inside[o.parent] = [o]
      }
    }
  }
  let out = [(0UL, [], Placement::identity())]
  let todo = [(0UL, [])]
  while todo.pop() is Some((component, path)) {
    if path.length() >= MAX_PLACEMENT_DEPTH || out.length() > MAX_SHOWN {
      continue
    }
    for o in inside.get(component).unwrap_or([]) {
      let path = [..path, o.id]
      if by_path.get(o.component) is Some(places) &&
        places.iter().find_first(p => p.0 == path) is Some((_, at)) {
        out.push((o.component, path, at))
        todo.push((o.component, path))
      }
    }
  }
  out
}

///|
/// The bodies of this design for a link to it. With `parts` each body once, in the component that
/// has it, where the design was made with it; else every body the design shows.
pub fn Model::source_bodies(
  self : Model,
  shown : String,
  parts~ : Bool,
) -> Array[SourceBody] raise LinkError {
  for f in self.features() {
    match f.outcome {
      Failed(why) =>
        raise CantLink(
          "\{shown}: the design has a feature that fails (\{why}); fix it before linking it",
        )
      NotCovered(why) => raise NotLinkedYet("linking a design with \{why}")
      _ => ()
    }
  }
  let document = self.run.document
  let bodies = self.own_bodies()
  let names = WorldNames::new(document, bodies)
  let out = []
  let left_out = self.run.unplaced_at(self.marker)
  let mut places = document.listed_placements(left_out)
  if parts {
    // As the design was made: without the poses it has for flexible subassemblies in it.
    places = places
      .filter(p => p.1 == document.first_way(p.0))
      .map(p => {
        let at = if p.0 == 0 {
          Placement::identity()
        } else {
          document.component_transform(p.0)
        }
        (p.0, p.1, at)
      })
  }
  for place in places {
    let (component, path, at) = place
    for body in bodies {
      if body.component != component {
        continue
      }
      let name = names.name(body.name, component, path)
      if body.differs() || body.not_final is [_, ..] {
        raise NotLinkedYet("linking a design in which `\{name}` isn't finished")
      }
      guard body.shape.brep is Some(own) else {
        raise NotLinkedYet("linking a design with the mesh body `\{name}`")
      }
      if own.regions.length() > 2 {
        raise NotLinkedYet(
          "linking a design in which `\{name}` is in several pieces",
        )
      }
      let stands = match document.offset(body.name) {
        Some(own) => at.times(own)
        None => at
      }
      let shape = body.shape.at(stands) catch {
        e => raise NotLinkedYet("linking `\{name}`: \{e.message()}")
      }
      guard at.inverse() is Some(back) else {
        raise CantLink(
          "\{shown}: the placement of linked body \{name} can't be inverted",
        )
      }
      out.push({
        name,
        own: body.name,
        component,
        brep: shape.brep.unwrap_or(own),
        faces: body.shape.faces.map(f => f.name),
        surface: body.is_surface() || own.regions.length() <= 1,
        back,
      })
    }
  }
  if out.is_empty() {
    raise CantLink("\{shown}: the design has no solid bodies to link")
  }
  out
}

///|
/// The occurrences that lead to the first place of a component.
fn Document::first_way(self : Document, component : UInt64) -> Array[UInt64] {
  let out = []
  let mut at = component
  for _ in 0..<1000 {
    guard at != 0 &&
      self.occurrences.iter().find_first(o => o.component == at) is Some(o) else {
      break
    }
    out.push(o.id)
    at = o.parent
  }
  out.rev()
}
