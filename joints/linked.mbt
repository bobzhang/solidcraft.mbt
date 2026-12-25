// The joints of a design as another one that links to it carries them. Ported from `with_joints`
// of `crates/engine/src/cmd/component_link_tree.rs` and `sides_as_solved` of
// `crates/doc/src/joints_placed.rs`.

///|
/// What a flexible occurrence of a linked subassembly takes over from its design. The ids are that
/// design's own.
pub(all) struct Carried {
  /// Each side is a frame on what moves with it, so that nothing of the design's faces, sketches
  /// or parameters is needed.
  joints : Array[Joint]
  links : Array[MotionLink]
  /// The occurrences the design holds still.
  fixed : Array[UInt64]
  /// The occurrences that are flexible in the design, at any depth.
  nested : Array[UInt64]
  /// The number of joints that can't be carried.
  left : Int32
}

///|
/// Sides as frames on what the solve moves them with; `None` for one that isn't found.
fn Setting::sides_as_solved(
  self : Setting,
  assembly : Assembly,
  sides : Array[Origin],
) -> Array[Origin?] {
  let own = (side : Origin) => {
    let frame = Some(self.origin_frame(side)) catch { _ => None }
    frame.map(m => Origin::new(side.occurrence, m.snap()))
  }
  guard Copies::of(self, assembly, true) is Some(copies) else {
    return sides.map(own)
  }
  sides.map(side => {
    match copies.on(side) {
      Outside => own(side)
      Elsewhere(_) => None
      Within(top~, body~, inside~, from~) => {
        let on_part = Some(self.on_part(side)) catch { _ => None }
        guard on_part is Some(on_part) else { return None }
        let from = if body == top.id { 0 } else { from }
        guard copies.index.down(top, inside, from) is Some(down) else {
          return None
        }
        Some({
          occurrence: top.id,
          inside: inside[:from].to_owned(),
          snap: down.times(on_part).snap(),
        })
      }
    }
  })
}

///|
/// The joints of this design for one that links to it. `placed` are the occurrences the link
/// keeps.
pub fn Setting::carried(
  self : Setting,
  assembly : Assembly,
  placed : Set[UInt64],
) -> Carried raise JointError {
  let known = (o : Origin) => {
    (o.occurrence == 0 || placed.contains(o.occurrence)) &&
    o.inside.iter().all(id => placed.contains(id))
  }
  let seen = Set([])
  let given = assembly.joints.filter(j => {
    let first = !seen.contains(j.id)
    seen.insert(j.id)
    first
  })
  let given = given[:Int32::min(given.length(), MAX_JOINTS)].to_owned()
  let sides = []
  for j in given {
    sides.push(j.a)
    sides.push(j.b)
  }
  let solved = self.sides_as_solved(assembly, sides)
  let joints : Array[Joint] = []
  let mut left = 0
  for k, j in given {
    match (solved[2 * k], solved[2 * k + 1]) {
      (Some(a), Some(b)) if known(a) &&
        known(b) &&
        !(a.occurrence == b.occurrence && a.inside == b.inside) =>
        // A frame is no datum any more, which `flip` counts from.
        // The place captured there is that design's own.
        joints.push({
          ..j,
          a,
          b,
          flip: j.flip != both_datums(j.a, j.b),
          exprs: Exprs::none(),
          rest: j.rest.filter((name, _) => name != "captured"),
        })
      _ => left += 1
    }
  }
  let carried = Set::from_iter(joints.iter().map(j => j.id))
  let links = assembly.links
    .filter(l => carried.contains(l.a) && carried.contains(l.b))
    .map(l => {
      let cam = l.coupling is Some(Cam(_)) || l.carried_cam
      {
        ..l,
        coupling: None,
        lift: if cam {
          l.lift
        } else {
          []
        },
        carried_cam: cam,
        offset_expr: None,
      }
    })
  let nested = @sorted_set.SortedSet([])
  for tree in self.trees {
    for id in [..tree.flexible.keys(), ..tree.nested] {
      if placed.contains(id) {
        nested.insert(id)
      }
    }
  }
  let fixed = self.solve(assembly).fixed.filter(id => placed.contains(id))
  { joints, links, fixed, nested: nested.to_array(), left, }
}
