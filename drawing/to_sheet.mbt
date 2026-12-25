// Ported from crates/engine/src/cmd/drawing_view.rs (`move_to_sheet`, `copy_to_sheet`) and
// crates/doc/src/drawing/view.rs (`lined_up_with`, `places_beside`): a view moved or copied to
// another sheet, with the views lined up with it.

///|
/// The views lined up with view `id`, directly or through others, by id. A view placed apart ends
/// the line.
pub fn Drawing::lined_up_with(self : Drawing, id : UInt64) -> Array[UInt64] {
  let all = Set::from_array([id])
  for _ in 0..<MAX_VIEW_DEPTH {
    let before = all.length()
    for view in self.views {
      if view.kind.parent() is Some(parent) &&
        all.contains(parent) &&
        view.place is Aligned(_) {
        all.insert(view.id)
      }
    }
    if all.length() == before {
      break
    }
  }
  self.views.filter(v => v.id != id && all.contains(v.id)).map(v => v.id)
}

///|
/// View `id` placed apart at `to`, and those lined up with it, each moved along its free axis as it
/// moved: it first, then they by id.
fn Drawing::places_beside(
  self : Drawing,
  id : UInt64,
  to : Vec2,
) -> Array[(UInt64, ViewPlace)] raise DrawingError {
  let by = to - self.view_centre(id)
  let out : Array[(UInt64, ViewPlace)] = [(id, At(to))]
  for other in self.lined_up_with(id) {
    if self.view(other)
      is Some({ place: Aligned(along), kind: Projected(_, side), .. }) {
      out.push((other, Aligned(along + side.along(by))))
    }
  }
  out
}

///|
fn place_json(place : ViewPlace) -> Json {
  match place {
    At(p) => { "at": [number(p.x), number(p.y)] }
    Aligned(along) => { "aligned": number(along) }
  }
}

///|
/// The scale a view without a parent takes from its sheet: what it would lose on another one.
fn Drawing::borrowed_scale(self : Drawing, view : View) -> Scale? {
  if view.kind.parent() is None && view.scale is None {
    self.sheet(view.sheet).bind(sheet => sheet.scale)
  } else {
    None
  }
}

///|
/// The middle of sheet `id`'s paper.
fn Drawing::sheet_middle(
  self : Drawing,
  id : UInt64,
) -> Vec2 raise DrawingError {
  guard self.sheet(id) is Some(sheet) else {
    raise Invalid("no sheet \{encode_id(id)}")
  }
  sheet.paper.size_mm().scale(0.5)
}

///|
/// The settings of a stored view with its scale given.
fn with_scale(fields : Map[String, Json], scale : Scale) -> Unit {
  let own = match fields.get("settings") {
    Some(Object(own)) => own.copy()
    _ => Map([])
  }
  own["scale"] = "\{scale}"
  fields["settings"] = Json::object(own)
}

///|
/// View `id` moved to sheet `sheet`, at `position` or where it stands on its own sheet, with the
/// views lined up with it. One lined up with its parent, which stays, must be placed `apart`; it goes
/// to the middle of the sheet when no place is given. Answers the views moved, `id` first.
pub fn Drawing::move_view_to_sheet(
  self : Drawing,
  id : UInt64,
  sheet : UInt64,
  position : Vec2?,
  apart~ : Bool = false,
) -> (Drawing, Array[UInt64]) raise DrawingError {
  let middle = self.sheet_middle(sheet)
  guard self.view(id) is Some(view) else {
    raise Invalid("no view \{encode_id(id)}")
  }
  if view.sheet == sheet {
    guard position is Some(to) else { return (self, []) }
    let moved = self.move_view(id, to, apart~)
    let went = []
    for other in self.lined_up_with(id) {
      if self.view_centre(other) != moved.view_centre(other) {
        went.push(other)
      }
    }
    return (moved, [id, ..went])
  }
  let lined = view.place is Aligned(_)
  require(
    !lined || apart,
    "it is lined up with its parent, which stays on its sheet: place it apart",
  )
  let to = match position {
    Some(to) => to
    None => if lined { middle } else { self.view_centre(id) }
  }
  let places = self.places_beside(id, to)
  let kept = self.borrowed_scale(view)
  let views = self
    .stored("views")
    .map(item => {
      guard item is Object(fields) &&
        places.iter().find_first(p => stored_id(item) == Some(p.0))
        is Some((moved, place)) else {
        return item
      }
      let fields = fields.copy()
      fields["sheet"] = id_json(sheet)
      fields["place"] = place_json(place)
      // A move resizes nothing.
      if moved == id && kept is Some(scale) {
        with_scale(fields, scale)
      }
      Json::object(fields)
    })
  (
    self.with_fields([("views", Json::array(views))]).give_letter(id),
    places.map(p => p.0),
  )
}

///|
/// A plane as a base view stores its direction: by name when it is a named view's to the bit.
fn direction_json(basis : Plane) -> Json {
  for view in named_views {
    if view.basis() == basis {
      return Json::string(view.name())
    }
  }
  let three = (v : Vec3) => {
    Json::array([number(v.x + 0.0), number(v.y + 0.0), number(v.z + 0.0)])
  }
  {
    "direction": three(basis.y.cross(basis.x)),
    "up": three(basis.y),
    "origin": three(basis.origin),
  }
}

///|
/// View `id` copied to sheet `sheet`, at `position` or in its middle, with what is on it but its
/// datums; the views lined up with it are copied too when `with_linked` says so, which must be said
/// when there are some. A view made from another, copied alone, becomes a base view looking the same
/// way; a section and a detail stay ones of their parent. Answers the copies, that of `id` first.
pub fn Drawing::copy_view_to_sheet(
  self : Drawing,
  id : UInt64,
  sheet : UInt64,
  position : Vec2?,
  with_linked : Bool?,
  ids : IdSource,
) -> (Drawing, Array[UInt64]) raise DrawingError {
  let middle = self.sheet_middle(sheet)
  guard self.view(id) is Some(_) else {
    raise Invalid("no view \{encode_id(id)}")
  }
  let linked = self.lined_up_with(id)
  let with_linked = match with_linked {
    Some(also) => also
    None => {
      require(
        linked.is_empty(),
        "views \{linked.map(encode_id).join(", ")} are lined up with it: say whether to copy them too",
      )
      false
    }
  }
  let originals = if with_linked { [id, ..linked] } else { [id] }
  let names = originals.map(encode_id)
  for key in ["sketches", "placed_symbols", "placed_images"] {
    if self.stored(key).iter().any(item => mentions(item, names)) {
      raise NotYet(
        "copying a view with something on it (\{key.replace_all(old="_", new=" ")})",
      )
    }
  }
  let places = self.places_beside(
    id,
    match position {
      Some(to) => to
      None => middle
    },
  )
  let taken = Set::from_array(self.ids())
  let fresh = () => {
    let id = ids.next(taken)
    taken.insert(id)
    id
  }
  let copies = originals.map(_ => fresh())
  let copy_of = (old : UInt64) => originals.search(old).map(i => copies[i])
  let made = []
  for i, old in originals {
    guard self.view(old) is Some(view) &&
      self.stored("views").iter().find_first(v => stored_id(v) == Some(old))
      is Some(Object(fields)) else {
      raise Invalid("no view \{encode_id(old)}")
    }
    let fields = fields.copy()
    fields["id"] = id_json(copies[i])
    fields["sheet"] = id_json(sheet)
    let place = places
      .iter()
      .find_first(p => p.0 == old)
      .map(p => p.1)
      .unwrap_or(view.place)
    fields["place"] = place_json(place)
    let mut based = false
    match view.kind {
      Projected(_, _)
      | Pictorial(_, _, _, _)
      | Auxiliary(_, _)
      | Looking(_, _) if old == id => {
        self.base_like(id, fields)
        based = true
      }
      Base(_, _) | Flat(_, _) =>
        if view.sheet != sheet && self.borrowed_scale(view) is Some(scale) {
          with_scale(fields, scale)
        }
      _ =>
        // The copy of a view follows the copy of its parent, or its parent where that isn't copied.
        if view.kind.parent().bind(copy_of) is Some(parent) &&
          fields.get("kind") is Some(Object(kind)) {
          fields["kind"] = Json::object(
            Map::from_array(
              kind
              .to_array()
              .map(entry => {
                match entry.1 {
                  Object(inner) => {
                    let inner = inner.copy()
                    inner["parent"] = id_json(parent)
                    (entry.0, Json::object(inner))
                  }
                  _ => entry
                }
              }),
            ),
          )
        }
    }
    // A copy never shares its original's letter; one that needs none has no label.
    if fields.get("label") is Some(Object(label)) {
      let lettered = (view.rotation != 0.0 && !(view.kind is Flat(_, _))) ||
        (!based && { ..view, place, }.needs_letter())
      if lettered {
        let label = label.copy()
        label.remove("letter")
        fields["label"] = Json::object(label)
      } else {
        fields.remove("label")
      }
    }
    made.push(fields)
  }
  // Letters for those that need one; the words and place of the label are kept.
  let kept = Map([])
  let bare = made.map(fields => {
    if fields.get("label") is Some(Object(label)) &&
      fields.get("id") is Some(String(own)) {
      kept[own] = label
      fields.remove("label")
    }
    Json::object(fields)
  })
  let mut out = self.with_views(bare)
  for copy in copies {
    out = out.give_letter(copy)
    if kept.get(encode_id(copy)) is Some(label) {
      out = out.with_fields([
        (
          "views",
          out.changed_view(copy, fields => {
            if fields.get("label") is Some(Object({ "letter": letter, .. })) {
              let label = label.copy()
              label["letter"] = letter
              fields["label"] = Json::object(label)
            }
          }),
        ),
      ])
    }
  }
  // What is on the views goes with them.
  let changes = []
  let dimensions : Map[String, Json] = Map([])
  for
    key in [
      "dimensions", "balloons", "centre_marks", "centre_lines", "centre_circles",
      "feature_frames",
    ] {
    let more = []
    for item in self.stored(key) {
      guard item is Object({ "view": String(on), .. } as fields) &&
        decode_id(on).bind(copy_of) is Some(view) else {
        continue
      }
      let fields = fields.copy()
      fields["id"] = id_json(fresh())
      fields["view"] = id_json(view)
      // Its original still shows the model's dimension, and each shows once.
      if key == "dimensions" {
        fields.remove("from_model")
        if item is Object({ "id": String(own), .. }) {
          dimensions[own] = needed(fields, "id")
        }
      }
      // A frame on a size goes on the copy of its dimension.
      if fields.get("controls")
        is Some(Object({ "dimension": String(size), .. })) {
        guard dimensions.get(size) is Some(size) else { continue }
        fields["controls"] = { "dimension": size }
      }
      more.push(Json::object(fields))
    }
    if !more.is_empty() {
      changes.push((key, sorted_records(self.stored(key) + more)))
    }
  }
  let more = []
  for item in self.stored("notes") {
    guard item is Object({ "anchor": anchor, .. } as fields) &&
      read_note_place(anchor) is View(on) &&
      copy_of(on) is Some(view) &&
      anchor is Object(anchor) else {
      continue
    }
    let fields = fields.copy()
    fields["id"] = id_json(fresh())
    let anchor = anchor.copy()
    for key, inner in anchor {
      if inner is Object(inner) {
        let inner = inner.copy()
        inner["view"] = id_json(view)
        anchor[key] = Json::object(inner)
      } else {
        anchor[key] = id_json(view)
      }
    }
    fields["anchor"] = Json::object(anchor)
    more.push(Json::object(fields))
  }
  if !more.is_empty() {
    changes.push(("notes", sorted_records(self.stored("notes") + more)))
  }
  if !changes.is_empty() {
    out = out.with_fields(changes)
  }
  (out, copies)
}

///|
/// Makes a stored copy of view `id` a base view looking the way it does, with the settings it had
/// from its parents as its own.
fn Drawing::base_like(
  self : Drawing,
  id : UInt64,
  fields : Map[String, Json],
) -> Unit raise DrawingError {
  let resolved = self.resolve(id)
  fields["kind"] = {
    "base": {
      "source": id_json(resolved.source),
      "view": direction_json(resolved.basis),
    },
  }
  let style = (hidden : Bool) => {
    Json::string(if hidden { "visible_hidden" } else { "visible" })
  }
  let settings : Map[String, Json] = {
    "scale": "\{resolved.scale}",
    "visual_style": style(resolved.hidden),
    "reference_style": style(resolved.reference.hidden),
    "reference_hides_model": Json::boolean(resolved.reference.hides_model),
  }
  // Those its chain doesn't give follow the drawing and the sheet it is on.
  let chain = self.chain(id)
  if chain.iter().any(v => v.tangent_edges is Some(_)) {
    settings["tangent_edges"] = if resolved.tangent_edges {
      "show"
    } else {
      "hide"
    }
  }
  if chain.iter().any(v => v.line_group is Some(_)) {
    settings["line_group"] = Json::string(resolved.line_group.name())
  }
  fields["settings"] = Json::object(settings)
}
