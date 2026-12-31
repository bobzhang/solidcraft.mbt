// Ported from crates/engine/src/cmd/drawing_check.rs and crates/doc/src/drawing/coverage.rs: what
// makes a drawing wrong or incomplete, and which features of the design it says nothing about.

///|
/// What is wrong with a thing on a sheet, in the order they are listed.
#derive(Eq, @debug.Debug)
pub(all) enum FindingKind {
  /// What it points at is gone, is found more than once, can't be measured, hangs on a feature that
  /// is suppressed, or can't be drawn.
  Lost
  Ambiguous
  Unmeasurable
  Suppressed
  Failed
  /// Its text is typed over its value.
  Overridden
  /// A view of nothing.
  NothingShown
  /// A title block's field without a value.
  EmptyField
  /// A row of a parts list that no balloon points at.
  NotBallooned
  OutsideSheet
  OverlappingViews
  /// A tolerance frame names a datum the drawing doesn't have, or its standard refuses it.
  MissingDatum
  InvalidFrame
  DuplicateDatum
  /// This port can't draw or tell it; SolidCraft may.
  NotCovered
}

///|
/// Its name as SolidCraft writes it.
pub fn FindingKind::name(self : FindingKind) -> String {
  match self {
    Lost => "lost"
    Ambiguous => "ambiguous"
    Unmeasurable => "unmeasurable"
    Suppressed => "suppressed"
    Failed => "failed"
    Overridden => "overridden"
    NothingShown => "nothing_shown"
    EmptyField => "empty_field"
    NotBallooned => "not_ballooned"
    OutsideSheet => "outside_sheet"
    OverlappingViews => "overlapping_views"
    MissingDatum => "missing_datum"
    InvalidFrame => "invalid_frame"
    DuplicateDatum => "duplicate_datum"
    NotCovered => "not_covered_here"
  }
}

///|
fn FindingKind::place(self : FindingKind) -> Int32 {
  match self {
    Lost => 0
    Ambiguous => 1
    Unmeasurable => 2
    Suppressed => 3
    Failed => 4
    Overridden => 5
    NothingShown => 6
    EmptyField => 7
    NotBallooned => 8
    OutsideSheet => 9
    OverlappingViews => 10
    MissingDatum => 11
    InvalidFrame => 12
    DuplicateDatum => 13
    NotCovered => 14
  }
}

///|
/// One thing that is wrong: with which record of which sheet, and why. A title block has its sheet's
/// id; `cell`, `field` and `item` say which of its cells and fields, or which row of a parts list.
pub struct Finding {
  kind : FindingKind
  sheet : UInt64
  object : ObjectKind
  id : UInt64
  cell : String?
  field : String?
  item : String?
  why : String
}

///|
/// What the finding is about, in SolidCraft's words.
pub fn Finding::object_name(self : Finding) -> String {
  match self.object {
    PartsList | RevisionTable => "table"
    PlacedSymbol => "symbol"
    SheetImage => "image"
    kind => kind.name()
  }
}

///|
/// Where a feature of the design stands with a drawing's dimensions and notes.
#derive(Eq, @debug.Debug)
pub(all) enum Covered {
  /// One of them points at a face the feature made.
  Yes
  /// A view draws such a face, and none points at it.
  No
  /// The faces the views draw of it aren't named for certain.
  Unknown
  /// It is suppressed or rolled back, or no view draws a face it made.
  NotApplicable
}

///|
/// A feature, by which dimensions and notes it is covered, and why it is unknown or not applicable.
pub struct FeatureCoverage {
  feature : UInt64
  name : String
  covered : Covered
  by : Array[(ObjectKind, UInt64)]
  why : String?
}

///|
pub struct DrawingCheck {
  findings : Array[Finding]
  coverage : Array[FeatureCoverage]
}

///|
/// The feature that made the face with this name: that of its last copy, else the one it starts
/// with. What tells the pieces of a split face apart doesn't count.
fn face_maker(name : String) -> UInt64? {
  let chars = name.to_array()
  // The number from here, and where it ends.
  let number = (from : Int32) => {
    let digits = StringBuilder()
    let mut i = from
    while chars.get(i) is Some('0'..<='9' as d) {
      digits.write_char(d)
      i += 1
    }
    let id = @string.parse_uint64(digits.to_string()) catch { _ => 0UL }
    (if id > 0UL { Some(id) } else { None }, i)
  }
  let first = if chars is ['F', ..] { number(1) } else { (None, 0) }
  // A name has a role after its feature, and doesn't break off there.
  if first.0 is Some(_) &&
    !(chars.get(first.1) == Some(':') &&
    chars.length() > first.1 + 1 &&
    chars[chars.length() - 1] != ':') {
    return None
  }
  let mut maker = first.0
  let mut deep = 0
  for i, c in chars {
    match c {
      '(' | '[' => deep += 1
      ')' | ']' => deep -= 1
      '@' if deep == 0 && chars.get(i + 1) == Some('F') =>
        if number(i + 2).0 is Some(copy) {
          maker = Some(copy)
        }
      _ => ()
    }
  }
  maker
}

///|
/// The names of the faces an edge's name says it separates.
fn faces_of_edge(name : String) -> Array[String] {
  let out = []
  let one = StringBuilder()
  let mut deep = 0
  for c in name {
    match c {
      '(' | '[' => deep += 1
      ')' | ']' => deep -= 1
      _ => ()
    }
    if deep == 0 && c == '|' {
      out.push(one.to_string())
      one.reset()
    } else {
      one.write_char(c)
    }
  }
  out.push(one.to_string())
  out
}

///|
fn edge_makers(name : String) -> Array[UInt64] {
  faces_of_edge(name).filter_map(face_maker)
}

///|
/// The makers of the faces each reference in a stored dimension or note names: of an edge, a corner
/// (by its edges) or a face.
fn reference_makers(json : Json) -> Array[Array[UInt64]] {
  let out = []
  letrec walk = (json : Json) => {
    match json {
      Object({ "body": String(_), "name": String(name), .. }) =>
        out.push(edge_makers(name))
      Object({ "body": String(_), "edges": Array(edges), .. }) => {
        let all = []
        for edge in edges {
          if edge is String(name) {
            all.append(edge_makers(name))
          }
        }
        out.push(all)
      }
      Object(fields) =>
        for _, inner in fields {
          walk(inner)
        }
      Array(items) =>
        for inner in items {
          walk(inner)
        }
      _ => ()
    }
  }
  walk(json)
  out
}

///|
/// The views' errors that mean there is nothing to draw, rather than that drawing failed.
fn is_empty_view(why : DrawingError) -> Bool {
  why is Invalid("the view's source has no bodies") ||
  (why is Invalid(why) && why == KEEPS_NOTHING)
}

///|
/// What a check reads of the design: its steps by id, in order, and how each came out.
priv struct Steps {
  order : Map[UInt64, Int32]
  names : Array[(UInt64, String, String?)]
  outcomes : Map[UInt64, @build.Outcome]
}

///|
fn Steps::of(model : @build.Model) -> Steps raise DrawingError {
  let root = design_root(model.design)
  let order : Map[UInt64, Int32] = Map([])
  let names = []
  let marker = match root.get("marker") {
    Some(Number(n, ..)) if n >= 0.0 => n
    _ => @double.infinity
  }
  if root.get("features") is Some(Array(features)) {
    for at, feature in features {
      guard feature is Object({ "id": Number(id, ..), .. } as fields) else {
        continue
      }
      let id = id.to_uint64()
      order[id] = at
      let out = if fields.get("suppressed") is Some(True) {
        Some("it is suppressed")
      } else if at.to_double() >= marker {
        Some("it is rolled back")
      } else {
        None
      }
      let name = match fields.get("name") {
        Some(String(name)) => name
        _ => ""
      }
      names.push((id, name, out))
    }
  }
  let outcomes : Map[UInt64, @build.Outcome] = Map([])
  for one in model.features() {
    outcomes[one.id] = one.outcome
  }
  { order, names, outcomes, }
}

///|
/// How a reference stands whose thing isn't found, by the steps that made it.
fn Steps::gone(
  self : Steps,
  makers : Array[UInt64],
  why : String,
) -> (FindingKind, String) {
  let out = (id : UInt64) => {
    self.names.iter().any(n => n.0 == id && n.2 is Some(_)) ||
    self.outcomes.get(id) is Some(Suppressed)
  }
  if makers.iter().any(out) {
    return (Suppressed, "a feature it depends on is suppressed or rolled back")
  }
  for id in makers {
    match self.outcomes.get(id) {
      Some(Failed(why)) => return (Failed, why)
      Some(NotCovered(why)) =>
        return (NotCovered, NotYet("a feature it depends on: \{why}").message())
      _ => ()
    }
  }
  (Lost, why)
}

///|
/// Why a reference isn't found or can't be measured, by how it stands. `record` is what is stored.
fn Steps::stands(
  self : Steps,
  why : DrawingError,
  record : Json,
) -> (FindingKind, String) {
  guard why is Invalid(text) else { return (NotCovered, why.message()) }
  if text == NO_HARDWARE || text.has_prefix("the feature has no hardware hole ") {
    return (Lost, text)
  }
  if text.contains("in several pieces now") || text.contains("meet twice") {
    return (Ambiguous, "its reference finds more than one thing: \{text}")
  }
  if text.contains("no longer") || text.contains("made by another feature") {
    let makers = []
    for one in reference_makers(record) {
      makers.append(one)
    }
    return self.gone(makers, text)
  }
  (Unmeasurable, text)
}

///|
/// The step a reference covers: the last in the design among those that made the faces it names;
/// nothing when one of them is no longer in the design.
fn Steps::covers(self : Steps, makers : Array[UInt64]) -> UInt64? {
  let mut last : (Int32, UInt64)? = None
  for id in makers {
    guard self.order.get(id) is Some(at) else { return None }
    if last is None || (last is Some((l, _)) && at > l) {
      last = Some((at, id))
    }
  }
  last.map(l => l.1)
}

///|
/// Whether an item of a dimension lies over `area`: a straight piece passes inside it, or the box of
/// another piece shares area with it.
fn Item::over(self : Item, area : Aabb2) -> Bool {
  match self {
    Stroke(path~, ..) =>
      path
      .iter()
      .any(seg => {
        match seg {
          Line(a~, b~) => crosses_inside(a, b, area)
          _ => shares_area(seg.bounds(), area)
        }
      })
    _ =>
      shares_area(
        { object: 0UL, kind: ObjectKind::Dimension, items: [self], }.bounds(),
        area,
      )
  }
}

///|
/// The records of this kind that a drawing stores, by id.
fn Drawing::record_of(self : Drawing, kind : ObjectKind, id : UInt64) -> Json {
  let list = match kind {
    Dimension => "dimensions"
    Note => "notes"
    Balloon => "balloons"
    PlacedSymbol => "placed_symbols"
    FeatureFrame => "feature_frames"
    DatumFeature => "datum_features"
    _ => return Json::null()
  }
  self
  .stored(list)
  .iter()
  .find_first(json => stored_id(json) == Some(id))
  .unwrap_or(Json::null())
}

///|
/// What makes the drawing wrong or incomplete on these sheets, by sheet and then by record, and what
/// its dimensions and notes on them say of each step of the design. Nothing is changed.
pub fn Drawing::review(
  self : Drawing,
  sheets : Array[UInt64],
  model : @build.Model,
  bodies : () -> Result[Bodies, DrawingError],
  subject : () -> Result[Subject, DrawingError],
  lettering : Lettering,
) -> DrawingCheck raise DrawingError {
  let steps = Steps::of(model)
  let findings : Array[Finding] = []
  let seen : Array[(String, Bool)] = []
  let gdt = self.gdt_findings()
  for id in sheets {
    let picture = self.picture(id, bodies, subject, Some(lettering))
    for body in picture.bodies {
      if !seen.contains(body) {
        seen.push(body)
      }
    }
    let found : Array[Finding] = []
    let add = (
      kind : FindingKind,
      object : ObjectKind,
      own : UInt64,
      why : String,
      cell : String?,
      field : String?,
      item : String?,
    ) => {
      found.push({ kind, sheet: id, object, id: own, cell, field, item, why, })
    }
    let tell = (kind, object, own, why) => {
      add(kind, object, own, why, None, None, None)
    }
    self.check_objects(picture, id, steps, gdt, tell)
    self.check_places(picture, id, tell)
    self.check_fields(id, subject, add)
    // By record, then by kind; a sort that keeps the rest as found.
    let order = Array::makei(found.length(), i => i)
    order.sort_by((i, j) => {
      let (a, b) = (found[i], found[j])
      let mut by = a.id.compare(b.id)
      if by == 0 {
        by = a.kind.place() - b.kind.place()
      }
      for pair in [(a.cell, b.cell), (a.field, b.field), (a.item, b.item)] {
        if by == 0 {
          by = pair.0.unwrap_or("").lexical_compare(pair.1.unwrap_or(""))
        }
      }
      if by == 0 {
        i - j
      } else {
        by
      }
    })
    for i in order {
      findings.push(found[i])
    }
  }
  let undrawn = findings
    .iter()
    .any(f => f.kind is NotCovered && f.object is View)
  { findings, coverage: self.coverage(sheets, model, steps, seen, undrawn), }
}

///|
/// The views, dimensions, notes and the rest that aren't drawn or don't find what they point at.
fn Drawing::check_objects(
  self : Drawing,
  picture : SheetPicture,
  sheet : UInt64,
  steps : Steps,
  gdt : Array[(UInt64, String)],
  tell : (FindingKind, ObjectKind, UInt64, String) -> Unit,
) -> Unit {
  for view in picture.views {
    if view.failed is Some(why) {
      let kind : FindingKind = match why {
        NotYet(_) => NotCovered
        _ if is_empty_view(why) => NothingShown
        _ => Failed
      }
      tell(kind, View, view.id, why.message())
    }
  }
  for one in picture.dimensions {
    if one.text != "" && !text_pieces(one.text).contains(None) {
      tell(
        Overridden,
        Dimension,
        one.id,
        "its text is typed over its measured value",
      )
    }
  }
  let refused = (id : UInt64) => gdt.iter().any(f => f.0 == id)
  for one in picture.unshown {
    if one.why is NotYet(_) {
      tell(NotCovered, one.kind, one.id, one.why.message())
      continue
    }
    match one.kind {
      Dimension => {
        let (kind, why) = steps.stands(
          one.why,
          self.record_of(one.kind, one.id),
        )
        tell(kind, Dimension, one.id, why)
      }
      // One its standard refuses is told below.
      FeatureFrame if refused(one.id) => ()
      kind => tell(Failed, kind, one.id, one.why.message())
    }
  }
  for one in picture.loose {
    let record = self.record_of(one.kind, one.id)
    let (kind, why) = steps.stands(one.why, record)
    tell(kind, one.kind, one.id, why)
  }
  for one in gdt {
    let (id, why) = one
    let (kind, object) : (FindingKind, ObjectKind) = if why.has_prefix(
        "no datum feature on the drawing is lettered",
      ) {
      (MissingDatum, FeatureFrame)
    } else if why.has_prefix("another datum feature is lettered") {
      (DuplicateDatum, DatumFeature)
    } else {
      (InvalidFrame, FeatureFrame)
    }
    if self.record_of(object, id) is Object({ "view": String(text), .. }) &&
      decode_id(text) is Some(view) &&
      self.view(view) is Some(v) &&
      v.sheet == sheet {
      tell(kind, object, id, why)
    }
  }
}

///|
/// What lies off the paper or its drawing space, and what lies over a view.
fn Drawing::check_places(
  self : Drawing,
  picture : SheetPicture,
  sheet : UInt64,
  tell : (FindingKind, ObjectKind, UInt64, String) -> Unit,
) -> Unit raise DrawingError {
  guard self.sheet(sheet) is Some(record) else { return }
  let room = self.room(record)
  let paper = ({ min: vec2(0.0, 0.0), max: record.paper.size_mm(), } : Aabb2).inflated(
    EPS,
  )
  let off = (b : Aabb2) => {
    !b.is_empty() && !(paper.contains(b.min) && paper.contains(b.max))
  }
  let views = []
  for view in picture.views {
    if view.boundary is Some(b) {
      views.push((view.id, b))
      if !room.holds(b) {
        tell(
          OutsideSheet,
          View,
          view.id,
          "it lies outside its sheet's drawing space or over its title block",
        )
      }
    }
  }
  let marked : Set[UInt64] = Set([])
  let off_label : Set[UInt64] = Set([])
  for group in picture.scene.groups {
    match group.kind {
      CentreMark if views.iter().any(v => v.0 == group.object) =>
        if off(group.bounds()) && !marked.contains(group.object) {
          marked.insert(group.object)
          tell(
            OutsideSheet,
            View,
            group.object,
            "its automatic centre marks lie off the paper",
          )
        }
      SheetBorder
      | DrawingBorder
      | TitleBlock
      | Provenance
      | PlacedSymbol
      | View => ()
      ViewLabel =>
        if off(group.bounds()) && !off_label.contains(group.object) {
          off_label.insert(group.object)
          tell(OutsideSheet, ViewLabel, group.object, "it lies off the paper")
        }
      kind =>
        if off(group.bounds()) {
          tell(OutsideSheet, kind, group.object, "it lies off the paper")
        }
    }
  }
  for id, box in picture.labels {
    if !room.holds(box) &&
      !off_label.contains(id) &&
      self.view(id) is Some({ label: Some({ offset: None, .. }), .. }) {
      tell(
        OutsideSheet,
        ViewLabel,
        id,
        "its automatic position lies outside the drawing space or over the title block",
      )
    }
  }
  views.sort_by((a, b) => a.0.compare(b.0))
  for view in views {
    let peers = views.filter(other => {
      other.0 != view.0 && shares_area(view.1, other.1)
    })
    if !peers.is_empty() {
      let names = peers.map(p => encode_id(p.0)).join(", ")
      tell(
        OverlappingViews,
        View,
        view.0,
        "its boundary overlaps views: \{names}",
      )
    }
  }
  for group in picture.scene.groups {
    guard group.kind is Dimension &&
      picture.dimensions.iter().find_first(d => d.id == group.object)
      is Some(own) else {
      continue
    }
    let over = views.filter(v => {
      v.0 != own.view && group.items.iter().any(item => item.over(v.1))
    })
    if !over.is_empty() {
      let names = over.map(v => encode_id(v.0)).join(", ")
      tell(
        OverlappingViews,
        Dimension,
        group.object,
        "it is drawn over views: \{names}",
      )
    }
  }
}

///|
/// The fields without a value of the title block and of the symbols placed on the sheet, the cells
/// whose typed text hides one, and the rows of its parts lists that no balloon points at.
fn Drawing::check_fields(
  self : Drawing,
  id : UInt64,
  subject : () -> Result[Subject, DrawingError],
  add : (FindingKind, ObjectKind, UInt64, String, String?, String?, String?) -> Unit,
) -> Unit raise DrawingError {
  guard self.sheet(id) is Some(sheet) else { return }
  let values : FieldValues = { drawing: self, sheet, subject, }
  let empty = (content : Array[CellPart], mass_unit : String) => {
    let out = []
    for part in content {
      if part is Field(source, key) &&
        !(source is (Revision | Prompt)) &&
        values.field(source, key, mass_unit) == "" {
        out.push("\{source.name()}.\{key}")
      }
      if part is Field(Revision, key) &&
        values.newest() is Some(_) &&
        values.field(Revision, key, mass_unit) == "" {
        out.push("revision.\{key}")
      }
    }
    out
  }
  if sheet.title_block is Some(block) {
    for cell in block.cells {
      guard cell.kind is Value(text) && text.image is None else { continue }
      let own = Some(cell.name)
      try {
        match sheet.overrides.get(cell.name) {
          Some(typed) => {
            let hidden = values.text(text)
            if hidden != "" {
              add(
                Overridden,
                TitleBlock,
                id,
                "its typed text \"\{typed}\" hides its value \"\{hidden}\"",
                own,
                None,
                None,
              )
            }
          }
          None =>
            for field in empty(text.content, text.mass_unit) {
              add(
                EmptyField,
                TitleBlock,
                id,
                "\{field} has no value",
                own,
                Some(field),
                None,
              )
            }
        }
      } catch {
        e => add(NotCovered, TitleBlock, id, e.message(), own, None, None)
      }
    }
  }
  for json in self.stored("placed_symbols") {
    // One that can't be read is told as not drawn.
    let one = read_placed_symbol(json) catch { _ => continue }
    let on = match one.on {
      Sheet(on) => Some(on)
      View(view) => self.view(view).map(v => v.sheet)
    }
    guard on == Some(id) &&
      self
      .stored("symbols")
      .iter()
      .find_first(s => stored_id(s) == Some(one.symbol))
      is Some(symbol) else {
      continue
    }
    let symbol = read_symbol(symbol) catch { _ => continue }
    let fields = []
    for piece in symbol.pieces {
      guard piece is Lettered(_, content, _, _) else { continue }
      let own = empty(content, "") catch {
        e => {
          add(NotCovered, PlacedSymbol, one.id, e.message(), None, None, None)
          continue
        }
      }
      for part in content {
        if part is Field(Prompt, key) &&
          one.answers.get(key).unwrap_or("") == "" {
          own.push("prompt.\{key}")
        }
      }
      for field in own {
        if !fields.contains(field) {
          fields.push(field)
          add(
            EmptyField,
            PlacedSymbol,
            one.id,
            "\{field} has no value",
            None,
            Some(field),
            None,
          )
        }
      }
    }
  }
  for table in self.tables_on(id) {
    guard table.kind is PartsList(list) else { continue }
    // One that can't be made has no rows, and is told as not drawn.
    let (listed, tree) = self.listed(list, false, subject) catch {
      _ => continue
    }
    let balloons = self.ballooned(table, listed, tree)
    for one in listed.rows_deep() {
      let item = @bom.item_text(one.0)
      if !balloons.contains(item) {
        add(
          NotBallooned,
          PartsList,
          table.id,
          "no balloon points at row \{item}",
          None,
          None,
          Some(item),
        )
      }
    }
  }
}

///|
/// What the dimensions and notes on `sheets` say of each step of the design, in its order. `seen`
/// are the bodies the views on them draw, `undrawn` is set where this port can't draw one of the
/// views: what it shows isn't known.
fn Drawing::coverage(
  self : Drawing,
  sheets : Array[UInt64],
  model : @build.Model,
  steps : Steps,
  seen : Array[(String, Bool)],
  undrawn : Bool,
) -> Array[FeatureCoverage] {
  let by : Map[UInt64, Array[(ObjectKind, UInt64)]] = Map([])
  for
    one in (
      [(Dimension, "dimensions"), (Note, "notes")] : Array[(ObjectKind, String)]) {
    let (kind, list) = one
    for json in self.stored(list) {
      let view = match json {
        Object({ "view": String(view), .. }) => decode_id(view)
        Object({ "anchor": anchor, .. }) =>
          match (Some(read_note_anchor(anchor).0) catch { _ => None }) {
            Some(View(view)) => Some(view)
            _ => None
          }
        _ => None
      }
      guard view is Some(view) &&
        self.view(view) is Some(v) &&
        sheets.contains(v.sheet) &&
        stored_id(json) is Some(id) else {
        continue
      }
      for makers in reference_makers(json) {
        if steps.covers(makers) is Some(step) {
          let own = by.get_or_init(step, () => [])
          if !own.iter().any(o => o.1 == id) {
            own.push((kind, id))
          }
        }
      }
    }
  }
  let sure : Set[UInt64] = Set([])
  let unsure : Set[UInt64] = Set([])
  let reference : Set[UInt64] = Set([])
  for one in model.own_bodies() {
    for drawn in seen {
      guard drawn.0 == one.name else { continue }
      for face in one.shape.faces {
        // A face whose name doesn't say counts for the body's own step.
        match face_maker(face.name) {
          maker if drawn.1 => reference.insert(maker.unwrap_or(one.feature))
          Some(maker) if face.verified => sure.insert(maker)
          maker => unsure.insert(maker.unwrap_or(one.feature))
        }
      }
    }
  }
  steps.names.map(step => {
    let (feature, name, out) = step
    let by = by.get(feature).unwrap_or([])
    let (covered, why) : (Covered, String?) = if out is Some(why) {
      (NotApplicable, Some(why))
    } else if !by.is_empty() {
      (Yes, None)
    } else if sure.contains(feature) {
      (No, None)
    } else if unsure.contains(feature) {
      (
        Unknown,
        Some("the faces a view draws of it aren't named for certain here"),
      )
    } else if undrawn {
      (
        Unknown,
        Some("a view can't be drawn here, and what it shows isn't known"),
      )
    } else if reference.contains(feature) {
      (NotApplicable, Some("only reference parts draw it"))
    } else {
      (NotApplicable, Some("no view draws a face it made"))
    }
    { feature, name, covered, by, why, }
  })
}
