// Joints in a design's file: what an edit of joints writes, and what goes with a deleted one.
// Ported from `apply_solution` and `delete_joints` of `crates/engine/src/cmd/joints.rs`.

///|
/// Writes the design's joints and where its occurrences stand, the four columns of each, with
/// `next_id` past the ids the joints took. An occurrence that isn't in the file is refused:
/// `write_missing_occurrences` comes first.
pub fn Design::write_joints(
  self : Design,
  assembly : Json?,
  placements : ArrayView[(UInt64, Array[Array[Double]])],
  deleted~ : ArrayView[UInt64] = [],
) -> Unit raise DesignError {
  self.settle()
  self.check_open(self.table())
  self.check_places()
  guard parse(self.text) is Object(root) else {
    raise Invalid("not a SolidCraft design (expected a JSON object)")
  }
  // What else tells where parts stand and what joints are at.
  if list_at(root, "features").any(f => {
      f is Object({ "type": String("capture_position"), .. })
    }) {
    raise Invalid(
      "the design has captured positions, which its joints go with: they can't be changed here yet",
    )
  }
  if root.get("configs") is Some(Object({ "columns": Array([_, ..]), .. })) {
    raise Invalid(
      "the design has configurations, which may set its joints: they can't be changed here yet",
    )
  }
  if !deleted.is_empty() &&
    assembly is Some(Object({ "studies": Array([_, ..]), .. })) {
    raise Invalid(
      "the design has motion studies, which may move the joint: it can't be deleted here yet",
    )
  }
  let edits = self.edits()
  let place = edits.places.root()
  let set = (name : String, value : Json) => {
    match edits.places.field(place, name) {
      Some(at) => edits.put(at, value)
      None => edits.add_fields(place, [(name, value)])
    }
  }
  let mut next = 0UL
  match assembly {
    Some(assembly) => {
      if assembly is Object(fields) {
        for name in ["joints", "rigid_groups"] {
          for item in list_at(fields, name) {
            if item is Object(item) &&
              whole(item.get("id")) is Some(id) &&
              id >= next {
              next = id + 1
            }
          }
        }
      }
      if root.get("assembly") != Some(assembly) {
        set("assembly", assembly)
      }
    }
    None => {
      let entries = edits.places.entries(place.start)
      if entries.search_by(e => e.name == "assembly") is Some(i) {
        edits.take_out(whole_fields(entries), i)
      }
    }
  }
  if next > whole(root.get("next_id")).unwrap_or(1) {
    set("next_id", Json::number(next.to_double()))
  }
  if !placements.is_empty() {
    let mut list = None
    if edits.places.field(place, "occurrences") is Some(at) {
      list = Some(edits.places.items(at.start))
    }
    let occurrences = list_at(root, "occurrences")
    for placement in placements {
      let (id, columns) = placement
      guard list is Some(items) &&
        occurrences.search_by(o => {
          o is Object(o) && whole(o.get("id")) == Some(id)
        })
        is Some(i) else {
        raise Invalid("occurrence \{id} is not in the design's file")
      }
      if occurrences[i] is Object(o) &&
        o.get("base_transform") is Some(base) &&
        base != null {
        raise Invalid(
          "a part the joints move has another place earlier in the timeline: it can't be moved here yet",
        )
      }
      let value = Json::array(
        columns.map(c => Json::array(c.map(v => Json::number(v)))),
      )
      match edits.places.field(items[i], "transform") {
        Some(at) => edits.put(at, value)
        None => edits.add_fields(items[i], [("transform", value)])
      }
    }
  }
  // Groups of the timeline list joints too.
  if !deleted.is_empty() &&
    root.get("timeline_groups") is Some(Array(groups)) &&
    edits.places.field(place, "timeline_groups") is Some(at) {
    let spans = edits.places.items(at.start)
    for i, group in groups {
      if group is Object({ "joints": Array(joints), .. }) &&
        edits.places.field(spans[i], "joints") is Some(at) {
        let kept = joints.filter(id => {
          !(whole(Some(id)) is Some(id) && deleted.contains(id))
        })
        if kept.length() < joints.length() {
          edits.put(at, Json::array(kept))
        }
      }
    }
  }
  if edits.changes.is_empty() {
    return
  }
  self.become(self.with_edits(edits))
}
