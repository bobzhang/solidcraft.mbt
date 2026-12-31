// Joints in a design's file: what an edit of joints writes, and what goes with a deleted one.
// Ported from `apply_solution` and `delete_joints` of `crates/engine/src/cmd/joints.rs`.

///|
/// Writes the design's joints and where its occurrences stand, the four columns of each, with
/// `next_id` past the ids the joints took. An occurrence that isn't in the file is refused:
/// `write_missing_occurrences` comes first.
///
/// With `captured`, a design with captured positions is written too, and `bases` has where
/// occurrences that have a place earlier in the timeline stood there. The caller then replays the
/// history, and puts the design back if a part would stand elsewhere than written.
pub fn Design::write_joints(
  self : Design,
  assembly : Json?,
  placements : ArrayView[(UInt64, Array[Array[Double]])],
  deleted~ : ArrayView[UInt64] = [],
  captured~ : Bool = false,
  bases~ : ArrayView[(UInt64, Array[Array[Double]])] = [],
) -> Unit raise DesignError {
  if !captured && !bases.is_empty() {
    raise Invalid(
      "places earlier in the timeline are only written with captured positions",
    )
  }
  check_matrices(placements)
  check_matrices(bases)
  self.settle()
  self.check_open(self.table())
  self.check_places()
  guard parse(self.text) is Object(root) else {
    raise Invalid("not a SolidCraft design (expected a JSON object)")
  }
  // What else tells where parts stand and what joints are at.
  if !captured &&
    list_at(root, "features").any(f => {
      f is Object({ "type": String("capture_position"), .. })
    }) {
    raise Invalid(
      "the design has captured positions, which its joints go with: they can't be changed here yet",
    )
  }
  if assembly is Some(Object(fields)) {
    for study in list_at(fields, "studies") {
      guard study is Object(study) else { continue }
      for key in list_at(study, "keys") {
        if key is Object(key) &&
          whole(key.get("joint")) is Some(id) &&
          deleted.contains(id) {
          raise Invalid(
            "a motion study still moves joint \{id}, which is deleted",
          )
        }
      }
    }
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
        for name in ["joints", "rigid_groups", "studies", "contact_sets"] {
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
  if !placements.is_empty() || !bases.is_empty() {
    let mut list = None
    if edits.places.field(place, "occurrences") is Some(at) {
      list = Some(edits.places.items(at.start))
    }
    let occurrences = list_at(root, "occurrences")
    let at = (id : UInt64) => {
      guard list is Some(items) &&
        occurrences.search_by(o => {
          o is Object(o) && whole(o.get("id")) == Some(id)
        })
        is Some(i) else {
        raise Invalid("occurrence \{id} is not in the design's file")
      }
      let based = occurrences[i] is Object(o) &&
        o.get("base_transform") is Some(base) &&
        base != null
      (items[i], based)
    }
    let matrix = (columns : Array[Array[Double]]) => {
      Json::array(columns.map(c => Json::array(c.map(v => Json::number(v)))))
    }
    for placement in placements {
      let (id, columns) = placement
      let (item, based) = at(id)
      if based && !captured {
        raise Invalid(
          "a part the joints move has another place earlier in the timeline: it can't be moved here yet",
        )
      }
      match edits.places.field(item, "transform") {
        Some(at) => edits.put(at, matrix(columns))
        None => edits.add_fields(item, [("transform", matrix(columns))])
      }
    }
    for base in bases {
      let (id, columns) = base
      let (item, based) = at(id)
      guard based && edits.places.field(item, "base_transform") is Some(at) else {
        raise Invalid(
          "occurrence \{id} has no other place earlier in the timeline",
        )
      }
      edits.put(at, matrix(columns))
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
  // So do steps that captured positions; one that captured nothing else stays.
  if !deleted.is_empty() && edits.places.field(place, "features") is Some(at) {
    let spans = edits.places.items(at.start)
    for i, step in list_at(root, "features") {
      guard step is Object({ "type": String("capture_position"), .. } as step) &&
        step.get("joints") is Some(Array(joints)) else {
        continue
      }
      let kept = joints.filter(j => {
        !(j is Object(j) &&
        whole(j.get("joint")) is Some(id) &&
        deleted.contains(id))
      })
      if kept.length() == joints.length() {
        continue
      }
      let entries = edits.places.entries(spans[i].start)
      guard entries.search_by(e => e.name == "joints") is Some(k) else {
        continue
      }
      if kept.is_empty() {
        edits.take_out(whole_fields(entries), k)
      } else if edits.places.field(spans[i], "joints") is Some(at) {
        edits.put(at, Json::array(kept))
      }
    }
  }
  let next = if edits.changes.is_empty() {
    self.copy()
  } else {
    self.with_edits(edits)
  }
  if !deleted.is_empty() {
    next.forget_columns(c => c is SuppressJoint(id) && deleted.contains(id))
  }
  self.become(next)
}

///|
/// Refuses an occurrence that is there twice and places that are not four columns of four finite
/// numbers.
fn check_matrices(
  places : ArrayView[(UInt64, Array[Array[Double]])],
) -> Unit raise DesignError {
  let seen = Set([])
  for place in places {
    let (id, columns) = place
    if !seen.insert_and_check(id) {
      raise Invalid("occurrence \{id} is given twice")
    }
    if columns.length() != 4 ||
      columns.any(c => c.length() != 4 || c.any(v => v.is_nan() || v.is_inf())) {
      raise Invalid(
        "the place of occurrence \{id} is not four columns of four finite numbers",
      )
    }
  }
}

///|
/// Writes where captured positions put occurrences, each with its four columns and, when it has
/// none yet, those it had before the first of them, with the design's joints as they are then.
/// Not a change of its own: the design is as much edited as before.
pub fn Design::place_occurrences(
  self : Design,
  placements : ArrayView[(UInt64, Array[Array[Double]], Array[Array[Double]]?)],
  assembly~ : Json? = None,
) -> Unit raise DesignError {
  guard parse(self.text) is Object(root) else {
    raise Invalid("not a SolidCraft design (expected a JSON object)")
  }
  let edits = self.edits()
  let occurrences = list_at(root, "occurrences")
  guard edits.places.field(edits.places.root(), "occurrences") is Some(at) else {
    return
  }
  let items = edits.places.items(at.start)
  let matrix = (columns : Array[Array[Double]]) => {
    Json::array(columns.map(c => Json::array(c.map(v => Json::number(v)))))
  }
  for placement in placements {
    let (id, columns, first) = placement
    guard occurrences.search_by(o => {
        o is Object(o) && whole(o.get("id")) == Some(id)
      })
      is Some(i) else {
      continue
    }
    match edits.places.field(items[i], "transform") {
      Some(at) => edits.put(at, matrix(columns))
      None => edits.add_fields(items[i], [("transform", matrix(columns))])
    }
    if first is Some(first) {
      match edits.places.field(items[i], "base_transform") {
        Some(at) => edits.put(at, matrix(first))
        None => edits.add_fields(items[i], [("base_transform", matrix(first))])
      }
    }
  }
  if assembly is Some(assembly) &&
    edits.places.field(edits.places.root(), "assembly") is Some(at) {
    edits.put(at, assembly)
  }
  let edited = self.edited
  self.become(self.with_edits(edits))
  if !edited && self.edited {
    // the file as it is from now on
    self.bytes = self.save()
    self.edited = false
  }
}
