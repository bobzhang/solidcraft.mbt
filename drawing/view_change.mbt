// Ported from crates/engine/src/cmd/drawing_view.rs (drawing.view.edit).

///|
/// Parts typed over a view's label; what is `None` stays.
pub(all) struct LabelChanges {
  /// One to three capitals no other view has.
  letter : String?
  /// The words before its letter, and before its scale.
  words : String?
  scale_words : String?
  /// A line under its letter's; "" for the view's own name.
  name : String?
  show_letter : Bool?
  show_scale : Bool?
  shown : Bool?
  /// Where its middle is from the view's, in millimetres on paper; `Some(None)`: above the view.
  offset : Vec2??
}

///|
pub fn LabelChanges::none() -> LabelChanges {
  {
    letter: None,
    words: None,
    scale_words: None,
    name: None,
    show_letter: None,
    show_scale: None,
    shown: None,
    offset: None,
  }
}

///|
/// Changes of a view; what is `None` stays. `Some(None)` takes a setting of its own away, so that
/// it follows its parent, its sheet or the drawing again.
pub(all) struct ViewChanges {
  name : String?
  scale : Scale??
  style : VisualStyle??
  reference_style : VisualStyle??
  reference_hides_model : Bool??
  /// How far its box grows for reference parts, 0 to 100.
  reference_shown_percent : Double?
  tangent_edges : Bool??
  line_group : LineGroup??
  /// A view made from another one: all its display settings follow that one's (true), or are its own
  /// at the values they have now (false).
  linked : Bool?
  /// Degrees anticlockwise about its centre. What is on it turns with it, and the views lined up with
  /// it are placed apart where they are.
  rotation : Double?
  /// A flat pattern view's: the rotation that lays an edge or a bend of the flat level or upright.
  lay : FlatLie?
  place : ViewPlace?
  /// A base view's direction.
  direction : NamedView?
  /// A pictorial view's.
  axonometry : Axonometry?
  /// A section's cutting line and a detail's region, on the plane of the view they are on; with
  /// `on_paper` as drawn on the sheet.
  line : CuttingLine?
  region : Region?
  on_paper : Bool
  /// Whether a detail draws its region's outline round itself.
  border : Bool?
  label : LabelChanges
}

///|
/// No changes, for `{ ..ViewChanges::none(), rotation: … }`.
pub fn ViewChanges::none() -> ViewChanges {
  {
    name: None,
    scale: None,
    style: None,
    reference_style: None,
    reference_hides_model: None,
    reference_shown_percent: None,
    tangent_edges: None,
    line_group: None,
    linked: None,
    rotation: None,
    lay: None,
    place: None,
    direction: None,
    axonometry: None,
    line: None,
    region: None,
    on_paper: false,
    border: None,
    label: LabelChanges::none(),
  }
}

///|
/// What a view without a parent is called, for a refusal.
fn ViewKind::unparented(self : ViewKind) -> String? {
  match self {
    Base(_, _) => Some("a base view")
    Flat(_, _) => Some("a flat pattern view")
    _ => None
  }
}

///|
fn Axonometry::to_json(self : Axonometry) -> Json {
  match self {
    Isometric => "isometric"
    Dimetric => "dimetric"
    Scales(x, y, z) => { "scales": [number(x), number(y), number(z)] }
  }
}

///|
fn ViewPlace::to_json(self : ViewPlace) -> Json {
  match self {
    At(p) => { "at": [number(p.x), number(p.y)] }
    Aligned(along) => { "aligned": number(along) }
  }
}

///|
/// Sets a field, or removes it.
fn put(fields : Map[String, Json], key : String, value : Json?) -> Unit {
  match value {
    Some(value) => fields[key] = value
    None => fields.remove(key)
  }
}

///|
fn shown_or_hidden(on : Bool) -> Json {
  if on {
    "show"
  } else {
    "hide"
  }
}

///|
/// The view's own settings as stored, with the changes.
fn ViewChanges::settings(
  self : ViewChanges,
  stored : Json?,
  now : ResolvedView,
) -> Json? {
  let own : Map[String, Json] = match stored {
    Some(Object(own)) => own.copy()
    _ => Map([])
  }
  let style = (style : VisualStyle) => Json::string(style.name())
  let group = (group : LineGroup) => Json::string(group.name())
  if self.linked is Some(linked) {
    let set = (key : String, value : Json) => {
      put(own, key, if linked { None } else { Some(value) })
    }
    set("visual_style", style(now.style))
    set("reference_style", style(now.reference_style))
    set("reference_hides_model", Json::boolean(now.reference.hides_model))
    set("tangent_edges", shown_or_hidden(now.tangent_edges))
    set("line_group", group(now.line_group))
  }
  if self.scale is Some(scale) {
    put(own, "scale", scale.map(s => Json::string("\{s}")))
  }
  if self.style is Some(new) {
    put(own, "visual_style", new.map(style))
  }
  if self.reference_style is Some(new) {
    put(own, "reference_style", new.map(style))
  }
  if self.reference_hides_model is Some(new) {
    put(own, "reference_hides_model", new.map(on => Json::boolean(on)))
  }
  if self.tangent_edges is Some(new) {
    put(own, "tangent_edges", new.map(shown_or_hidden))
  }
  if self.line_group is Some(new) {
    put(own, "line_group", new.map(group))
  }
  if own.is_empty() {
    None
  } else {
    Some(Json::object(own))
  }
}

///|
/// The view's kind as stored, with the changes of what only that kind has.
fn ViewChanges::kind(
  self : ViewChanges,
  stored : Json,
  view : View,
  line : CuttingLine?,
  region : Region?,
) -> Json raise DrawingError {
  guard stored is Object(kinds) else { return stored }
  let kinds = kinds.copy()
  let with_inner = (name : String, change : (Map[String, Json]) -> Unit) => {
    if kinds.get(name) is Some(Object(inner)) {
      let inner = inner.copy()
      change(inner)
      kinds[name] = Json::object(inner)
    }
  }
  if self.direction is Some(direction) {
    require(
      view.kind is Base(_, _),
      if view.kind is Flat(_, _) {
        "a flat pattern view looks straight at its flat: only a base view's direction changes"
      } else {
        "a projected view looks from its side of its parent: only a base view's direction changes"
      },
    )
    with_inner("base", inner => inner["view"] = Json::string(direction.name()))
  }
  if line is Some(line) {
    require(
      view.kind is Section(_, _),
      "only a section view has a cutting line, and this \{view.kind.name()} view has none",
    )
    with_inner("section", inner => inner["line"] = line.to_json())
  }
  if self.axonometry is Some(axonometry) {
    require(
      view.kind is Pictorial(_, _, _, _),
      "only a pictorial view has an axonometry",
    )
    with_inner("pictorial", inner => {
      put(
        inner,
        "axonometry",
        if axonometry is Isometric {
          None
        } else {
          Some(axonometry.to_json())
        },
      )
    })
  }
  if region is Some(_) || self.border is Some(_) {
    require(
      view.kind is Detail(_, _, _),
      "only a detail view has a region and a border",
    )
    with_inner("detail", inner => {
      if region is Some(region) {
        inner["boundary"] = region.to_json()
      }
      if self.border is Some(on) {
        put(inner, "border", if on { Some(true) } else { None })
      }
    })
  }
  Json::object(kinds)
}

///|
/// The cutting line and region of the changes on the plane of the view they are on.
fn Drawing::on_plane(
  self : Drawing,
  view : View,
  changes : ViewChanges,
  bodies : Bodies,
) -> (CuttingLine?, Region?) raise DrawingError {
  let parent = match view.kind {
    Section(parent, _) | Detail(parent, _, _) => parent
    // Refused by name with the kind.
    _ => return (changes.line, changes.region)
  }
  if changes.line is None && changes.region is None {
    return (None, None)
  }
  let (line, region) = if changes.on_paper {
    let resolved = self.resolve(parent)
    let own = self.source_bodies(resolved, () => Ok(bodies))
    let map = own.view_frame(resolved, self.view_centre(parent)).map
    let line = match changes.line {
      Some(line) =>
        Some(
          CuttingLine::new(
            line.kind,
            line.points.map(p => map.unapply(p)),
            line.left,
          ),
        )
      None => None
    }
    let region = match changes.region {
      Some(Region::Circle(centre~, radius~)) =>
        Some(
          Region::Circle(centre=map.unapply(centre), radius=radius / map.scale),
        )
      Some(Rectangle(min~, max~)) =>
        Some(Rectangle(min=map.unapply(min), max=map.unapply(max)))
      None => None
    }
    (line, region)
  } else {
    (changes.line, changes.region)
  }
  if line is Some({ kind: Aligned, .. }) {
    raise NotYet("aligned section views")
  }
  let region = match region {
    Some(region) => Some(region.checked())
    None => None
  }
  (line, region)
}

///|
/// The drawing with view `id` changed. No other view is moved: `Drawing::review` tells which lie
/// outside after it.
pub fn Drawing::change_view(
  self : Drawing,
  id : UInt64,
  changes : ViewChanges,
  bodies : Bodies,
) -> Drawing raise DrawingError {
  guard self.view(id) is Some(view) else {
    raise Invalid("the drawing has no view \{encode_id(id)}")
  }
  let now = self.resolve(id)
  let rotation = match changes.lay {
    None => changes.rotation
    Some(lay) => {
      require(
        changes.rotation is None,
        "give a rotation or a line to lay, not both",
      )
      guard view.kind is Flat(_, of) else {
        raise Invalid("alignment belongs to a flat pattern view")
      }
      require(
        !(lay is Turned(_)),
        "only a new flat pattern view is turned by quarters: give a rotation",
      )
      let own = self.source_bodies(now, () => Ok(bodies))
      Some(
        lay.rotation(
          own.flat_drawing(of.body),
          quarter=of.turn.to_double(),
          rotation=view.rotation,
        ),
      )
    }
  }
  if changes.label.letter is Some(letter) {
    for other in self.views {
      if other.id != id && other.label is Some(label) && label.letter == letter {
        raise Invalid("view \{encode_id(other.id)} has the letter \{letter}")
      }
    }
  }
  if view.kind.unparented() is Some(what) {
    require(
      changes.linked is None,
      "\{what} has no parent to follow: `linked` is a projected view's",
    )
    require(
      !(changes.scale is Some(None)) ||
      self.sheet(view.sheet) is Some({ scale: Some(_), .. }),
      "\{what} has no parent to follow, and its sheet has no scale: it keeps a scale",
    )
  }
  let (line, region) = self.on_plane(view, changes, bodies)
  if changes.reference_shown_percent is Some(percent) {
    require(finite(percent), "its reference_shown_percent is 0 to 100")
  }
  let records = self.stored("views")
  for i, record in records {
    guard record is Object(fields) && stored_id(record) == Some(id) else {
      continue
    }
    let fields = fields.copy()
    put(fields, "settings", changes.settings(fields.get("settings"), now))
    fields["kind"] = changes.kind(needed(fields, "kind"), view, line, region)
    if changes.reference_shown_percent is Some(percent) {
      put(
        fields,
        "reference_shown_percent",
        if percent == 0.0 {
          None
        } else {
          Some(number(percent))
        },
      )
    }
    if changes.name is Some(name) {
      let name = name.trim().to_owned()
      put(
        fields,
        "name",
        if name.is_empty() {
          None
        } else {
          Some(Json::string(name))
        },
      )
    }
    if changes.place is Some(place) {
      fields["place"] = place.to_json()
    }
    // It is turned below, once the places of the views lined up with it are known.
    if rotation is Some(_) {
      fields.remove("rotation")
    }
    records[i] = Json::object(fields)
  }
  let mut d = self.with_fields([("views", Json::array(records))])
  if region is Some(_) || changes.scale is Some(_) {
    if d.view(id) is Some({ kind: Detail(_, region, _), .. }) {
      require(
        region.fits(d.resolve(id).scale),
        "a detail is at least 0.01 mm across on its paper: make the region or the scale larger",
      )
    }
  }
  if rotation is Some(degrees) {
    require(finite(degrees), "a view's rotation is a number of degrees")
    d = d.turned(id, view.rotation, kept_turn(degrees))
  }
  d.give_letter(id).label_changed(id, changes.label)
}

///|
/// The drawing with view `id`, which stands unturned in it but was turned by `was`, at `degrees`:
/// what is on it goes with it, and each view lined up with it is placed apart where it is.
fn Drawing::turned(
  self : Drawing,
  id : UInt64,
  was : Double,
  degrees : Double,
) -> Drawing raise DrawingError {
  let apart = []
  if degrees != 0.0 {
    // The turned view first, so that it takes the first free letter.
    apart.push(id)
    for view in self.views {
      if view.kind is Projected(parent, _) &&
        parent == id &&
        view.place is Aligned(_) {
        apart.push(view.id)
      }
    }
  }
  let places : Map[UInt64, Vec2] = Map([])
  for view in apart {
    places[view] = self.view_centre(view)
  }
  let views = self
    .stored("views")
    .map(record => {
      guard record is Object(fields) && stored_id(record) is Some(own) else {
        return record
      }
      let fields = fields.copy()
      if places.get(own) is Some(at) {
        fields["place"] = ViewPlace::At(at).to_json()
      }
      if own == id && degrees != 0.0 {
        fields["rotation"] = number(degrees)
      }
      Json::object(fields)
    })
  let fields : Array[(String, Json)] = [("views", Json::array(views))]
  let by = kept_turn(degrees - was)
  if by != 0.0 {
    let (sin, cos) = turn_sin_cos(by)
    let turned = (place : Json) => {
      match place {
        Array([Number(x, ..), Number(y, ..)]) =>
          Json::array([number(x * cos - y * sin), number(x * sin + y * cos)])
        _ => place
      }
    }
    for
      key in [
        "notes", "balloons", "feature_frames", "datum_features", "placed_symbols",
      ] {
      let records = self.stored(key)
      let mut any = false
      for i, record in records {
        guard record is Object(fields) && is_on_view(fields, id) else {
          continue
        }
        let fields = fields.copy()
        for name in ["at", "tip"] {
          if fields.get(name) is Some(place) {
            fields[name] = turned(place)
          }
        }
        // A face's leader ends at a place from the view's centre too.
        if fields.get("controls") is Some(Object({ "face": Object(face), .. })) &&
          face.get("end") is Some(end) {
          let face = face.copy()
          face["end"] = turned(end)
          fields["controls"] = { "face": Json::object(face) }
        }
        records[i] = Json::object(fields)
        any = true
      }
      if any {
        fields.push((key, Json::array(records)))
      }
    }
  }
  let mut d = self.with_fields(fields)
  for view in apart {
    d = d.give_letter(view)
  }
  d
}

///|
/// Whether a stored note, balloon, frame or symbol is on view `id`.
fn is_on_view(fields : Map[String, Json], id : UInt64) -> Bool {
  match (fields.get("view"), fields.get("anchor")) {
    (Some(String(view)), _) => decode_id(view) == Some(id)
    (_, Some(Object({ "view": String(view), .. }))) =>
      decode_id(view) == Some(id)
    _ => false
  }
}

///|
/// The drawing with parts of view `id`'s label typed over.
fn Drawing::label_changed(
  self : Drawing,
  id : UInt64,
  changes : LabelChanges,
) -> Drawing raise DrawingError {
  let texts = [
    ("letter", changes.letter),
    ("words", changes.words),
    ("scale_words", changes.scale_words),
    ("name", changes.name),
  ]
  let flags = [
    ("show_letter", changes.show_letter),
    ("show_scale", changes.show_scale),
    ("shown", changes.shown),
  ]
  if texts.iter().all(t => t.1 is None) &&
    flags.iter().all(f => f.1 is None) &&
    changes.offset is None {
    return self
  }
  require(
    self.view(id) is Some({ label: Some(_), .. }),
    "it has no label: a view placed apart from its projection place has one",
  )
  if changes.offset is Some(Some(p)) {
    require(p.is_finite(), LABEL_TOO_FAR)
  }
  self.with_fields([
    (
      "views",
      self.changed_view(id, fields => {
        guard fields.get("label") is Some(Object(label)) else { return }
        let label = label.copy()
        for text in texts {
          if text.1 is Some(to) {
            label[text.0] = Json::string(to)
          }
        }
        for flag in flags {
          if flag.1 is Some(on) {
            label[flag.0] = Json::boolean(on)
          }
        }
        if changes.offset is Some(to) {
          put(
            label,
            "offset",
            to.map(p => Json::array([number(p.x), number(p.y)])),
          )
        }
        fields["label"] = Json::object(label)
      }),
    ),
  ])
}

///|
const LABEL_TOO_FAR : String = "its label's offset is at most 5000 mm from the view's centre"

///|
/// The rules of a view's name and label.
fn View::check_words(self : View) -> Unit raise DrawingError {
  let plain = (text : String) => !text.iter().any(c => is_control(c))
  let bytes = (text : String) => @utf8.encode(text).length()
  require(
    bytes(self.name) <= MAX_NAME_BYTES &&
    plain(self.name) &&
    self.name.trim() == self.name[:],
    "its name is one line of at most \{MAX_NAME_BYTES} bytes, with no space at either end",
  )
  guard self.label is Some(label) else { return }
  require(
    label.letter.length() >= 1 &&
    label.letter.length() <= 3 &&
    label.letter.iter().all(c => c is ('A'..<='Z')),
    "its letter is one to three capital letters A to Z",
  )
  for text in [label.words, label.scale_words, label.name] {
    require(
      bytes(text) <= 4096 && plain(text),
      "a label is one line of at most 4096 bytes",
    )
  }
  if label.offset is Some(p) {
    require(is_paper_coordinate(p.x) && is_paper_coordinate(p.y), LABEL_TOO_FAR)
  }
}
