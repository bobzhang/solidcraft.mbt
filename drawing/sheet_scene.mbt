// Ported from crates/engine/src/drawing_scene.rs: a sheet of a drawing as curves on paper, its
// border and title block, then its views from the top of the sheet down.

///|
/// The least a line's chord may stray from its curve in the model, in millimetres.
const MIN_MODEL_CHORD_MM : Double = 0.0001

///|
/// The most views a design's bodies keep.
const MAX_KEPT_VIEWS : Int32 = 64

///|
/// How far a view's label stands above it.
const LABEL_GAP_MM : Double = 2.0

///|
/// The size of a view that shows nothing, each way.
const PLACEHOLDER_MM : Double = 20.0

///|
/// A view's lines round the origin of the paper, and the box it takes.
priv struct ViewPicture {
  items : Array[Item]
  boundary : Aabb2
}

///|
/// A view as it is on its sheet.
pub struct ShownView {
  id : UInt64
  name : String
  kind : String
  centre : Vec2
  /// The box it takes on the sheet, when it could be drawn.
  boundary : Aabb2?
  /// Why it isn't drawn.
  failed : DrawingError?
}

///|
/// A sheet as it is drawn.
pub struct SheetPicture {
  scene : Scene
  views : Array[ShownView]
  /// What is on the sheet that this port doesn't draw, in words.
  missing : Array[String]
  /// What the sheet is without by its own design, which doesn't keep it from being written: the
  /// leader of a note that stands on what it points at, a dimension whose edge is gone.
  left_out : Array[String]
  /// What is drawn but needs a look, in words: a dimension whose edge was told from others of like
  /// names by its size alone, a tolerance frame its standard refuses.
  to_check : Array[String]
  dimensions : Array[ShownDimension]
  centres : Array[ShownCentre]
  notes : Array[ShownNote]
  tables : Array[ShownTable]
  balloons : Array[ShownBalloon]
  gdt : Array[ShownGdt]
  /// The wide line of each view's line group, by its id, and that of the sheet.
  priv wide : Map[UInt64, Double]
  priv sheet_wide : Double
  /// What isn't drawn, by its record.
  priv unshown : Array[Unshown]
  /// What is drawn but doesn't find what it points at.
  priv loose : Array[Unshown]
  /// The boxes round the views' labels.
  priv labels : Map[UInt64, Aabb2]
  /// The bodies its views draw, by name, and whether as reference parts.
  priv bodies : Array[(String, Bool)]
}

///|
/// A dimension that is drawn: its view, the box round it, its decimals and its own text, "" when
/// it shows its number alone.
pub struct ShownDimension {
  id : UInt64
  view : UInt64
  box : Aabb2
  decimals : Int32
  text : String
  /// Its extension lines, its dimension lines up to the arrows' tips, and the corners of the boxes
  /// round its texts.
  extensions : Array[Array[Vec2]]
  lines : Array[Array[Vec2]]
  boxes : Array[Array[Vec2]]
}

///|
/// Sheet `id` as this port draws it. `bodies` are the design's, or why it has none to draw; they
/// are asked for only when the sheet has a view, as `subject` is only for a title block that tells
/// of the design. Without `lettering` the sheet's texts are named as missing.
pub fn Drawing::picture(
  self : Drawing,
  id : UInt64,
  bodies : () -> Result[Bodies, DrawingError],
  subject : () -> Result[Subject, DrawingError],
  lettering : Lettering?,
) -> SheetPicture raise DrawingError {
  guard self.sheet(id) is Some(sheet) else {
    raise Invalid("no sheet \{encode_id(id)}")
  }
  let old = self.old_names()
  if old > 0 && bodies() is Ok(built) {
    let now = self.with_present_names(built)
    if now.old_names() < old {
      return now.picture(id, bodies, subject, lettering)
    }
  }
  let layout = self.layout(sheet)
  let missing = []
  let left_out = []
  let to_check = []
  if self.other_font() is Some(font) {
    to_check.push(
      "the drawing's font `\{font}` isn't here: its text is set in \{BUILT_IN_FONT}",
    )
  }
  if given(self.record, "updates") is Some(String("deferred")) &&
    self.views.iter().any(v => v.sheet == id) {
    to_check.push(
      "the drawing is set to change only when it is updated: its views are drawn here from the model as it is now",
    )
  }
  let built = if self.any_naming(s => s is ToCheck) {
    bodies().to_option()
  } else {
    None
  }
  for one in self.to_confirm(bodies?=built) {
    if one.view is Some(view) &&
      self.views.iter().any(v => v.id == view && v.sheet == id) {
      to_check.push(one.why)
    }
  }
  let gaps : Omitted = { missing, left_out, unshown: [], loose: [], }
  let groups : Array[(Int32, Group)] = []
  let join = (group : Group) => groups.push((group.kind.band(), group))
  let mut unset = false
  let block = match (layout, sheet.title_block) {
    (Some(layout), Some(block)) => Some(block.layout(layout))
    _ => None
  }
  let (pictures, logos) = self.pictures_on(sheet, block, missing)
  pictures.each(join)
  if layout is Some(layout) {
    let border = layout.paper(id)
    // The border's letters belong to its first group.
    if !layout.frame_labels().is_empty() {
      match lettering {
        Some(lettering) => border[0].items.append(lettering.frame_text(layout))
        None => unset = true
      }
    }
    border.each(join)
    if sheet.title_block is Some(block) {
      let placed = block.layout(layout)
      // Logos lie under the lines.
      let items = [..logos, ..block.lines(placed)]
      for cell in placed.cells {
        if cell.symbol is Some(h) {
          let width = if sheet.paper.is_iso_a() {
            sheet.line_group.unwrap_or(self.line_group).narrow()
          } else {
            h / 20.0
          }
          items.append(
            projection_symbol(
              self.projection,
              h,
              cell.value_box.center(),
              width,
            ),
          )
        }
      }
      match lettering {
        Some(lettering) =>
          items.append(
            lettering.block_text(
              block,
              placed,
              { drawing: self, sheet, subject, },
              missing,
            ),
          )
        None => unset = true
      }
      join({ object: id, kind: TitleBlock, items, })
    }
  }
  let shown = []
  let seen : Array[(String, Bool)] = []
  let wide : Map[UInt64, Double] = Map([])
  let on_views : Map[UInt64, (ResolvedView, ViewPicture)] = Map([])
  let drawn : Array[((Double, Double), Group)] = []
  for view in self.views {
    if view.sheet != id {
      continue
    }
    let centre = self.view_centre(view.id)
    let one = {
      id: view.id,
      name: view.name,
      kind: view.kind.name(),
      centre,
      boundary: None,
      failed: None,
    }
    try {
      let resolved = self.resolve(view.id)
      let drawn = self.source_bodies(resolved, bodies)
      let picture = drawn.picture(resolved)
      let notes = match resolved.flat {
        Some(of) => {
          let flat = drawn.flat_lines(resolved, of)
          for what in flat.unshown {
            to_check.push(
              "a flat pattern view of `\{of.body}` doesn't show \{what}",
            )
          }
          let (_, mm) = self.length_unit(drawn.unit)
          let texts = { ..drawn, unfolded: false, }.bend_texts(
            of.body,
            mm,
            to_check,
          )
          if texts.is_empty() {
            []
          } else {
            match lettering {
              Some(lettering) =>
                flat.notes(
                  drawn.view_frame(resolved, vec2(0.0, 0.0)),
                  texts,
                  lettering,
                )
              None => {
                unset = true
                []
              }
            }
          }
        }
        None => []
      }
      let under = drawn.shadings(
        view.id,
        resolved,
        centre,
        fmin(sheet.dpi, MAX_PICTURE_DPI),
      )
      for body in drawn.bodies {
        if resolved.flat is Some(of) && of.body != body.name {
          continue
        }
        if !seen.contains((body.name, body.reference)) {
          seen.push((body.name, body.reference))
        }
      }
      (resolved, picture, under, notes)
    } catch {
      e => {
        if is_empty_view(e) {
          left_out.push("the lines of a view (\{e.message()})")
        }
        shown.push({ ..one, failed: Some(e), })
      }
    } noraise {
      (resolved, picture, under, notes) => {
        wide[view.id] = resolved.line_group.wide()
        on_views[view.id] = (resolved, picture)
        drawn.push(
          (
            (centre.y, centre.x),
            {
              object: view.id,
              kind: View,
              items: [
                ..under,
                ..[..picture.items, ..notes].filter_map(item => {
                  moved(item, centre)
                }),
              ],
            },
          ),
        )
        shown.push({ ..one, boundary: Some(shifted(picture.boundary, centre)), })
      }
    }
  }
  // Views arrive by id, and ids are random: they are painted by place.
  let order = Array::makei(drawn.length(), i => i)
  order.sort_by((a, b) => {
    let (p, q) = (drawn[a].0, drawn[b].0)
    match q.0.compare(p.0) {
      0 =>
        match p.1.compare(q.1) {
          0 =>
            match box_order(drawn[a].1, drawn[b].1) {
              0 => a - b
              c => c
            }
          c => c
        }
      c => c
    }
  })
  for i in order {
    join(drawn[i].1)
  }
  // The boxes of each view's dimensions, which its label keeps clear of.
  let beside : Map[UInt64, Array[Aabb2]] = Map([])
  let shown_dimensions = []
  // The dimensions and notes on views, which are painted by view and id.
  let annotations : Array[(UInt64, UInt64, Group)] = []
  let marks = self.centre_groups(sheet, on_views, bodies, gaps)
  let strokes : Map[UInt64, Array[(Vec2, Vec2)]] = Map([])
  for mark in marks {
    let (view, group) = mark
    let lines = straight_strokes([group])
    match strokes.get(view) {
      Some(on) => on.append(lines)
      None => strokes[view] = lines
    }
  }
  let obstacles : GapObstacles = { lines: [], boxes: [], }
  let measured_lines : Map[UInt64, Array[Array[Vec2]]] = Map([])
  for one in self.dimensions_on(id) {
    let (view, read, own) = one
    // One on a view that isn't drawn goes with it.
    guard on_views.get(view) is Some((resolved, picture)) else { continue }
    guard lettering is Some(lettering) else {
      unset = true
      continue
    }
    let made = try {
      let d = read.unwrap_or_error()
      let bodies = self.source_bodies(resolved, bodies)
      let laid = self.dimension_items(
        d,
        resolved,
        bodies,
        picture.items,
        strokes.get(view).unwrap_or([]),
        lettering,
        if d.kind is Ordinate(_, _, _) {
          self.neighbours(sheet, view, self.view_centre(view), shown)
        } else {
          []
        },
      )
      let centre = self.view_centre(view)
      obstacles.add(laid, centre)
      measured_lines[d.id] = laid.measured
      if laid.by_size {
        to_check.push(
          "the edge of dimension \{encode_id(d.id)} was found again by its size alone, among edges with like names: check it",
        )
      }
      if laid.by_place {
        to_check.push(
          "what dimension \{encode_id(d.id)} measures on its flat pattern was found again by its place alone: check it",
        )
      }
      (d, laid, centre)
    } catch {
      e => {
        gaps.add(e, "a dimension", Dimension, own)
        continue
      }
    }
    let (d, laid, centre) = made
    let items = laid.items.filter_map(item => moved(item, centre))
    let placed = (lines : Array[Array[Vec2]]) => {
      lines.map(line => line.map(p => p + centre))
    }
    let group = { object: d.id, kind: Dimension, items, }
    let whole = group.bounds()
    shown_dimensions.push({
      id: d.id,
      view,
      box: whole,
      decimals: d.decimals,
      text: d.override_text.unwrap_or(""),
      extensions: placed(laid.extensions),
      lines: placed(laid.measured),
      boxes: placed(laid.boxes.map(b => [b.0, b.1, b.2, b.3])),
    })
    let box = shifted(whole, -centre)
    match beside.get(view) {
      Some(boxes) => boxes.push(box)
      None => beside[view] = [box]
    }
    annotations.push((view, d.id, group))
  }
  let shown_notes : Array[ShownNote] = []
  let values : FieldValues = { drawing: self, sheet, subject, }
  for one in self.notes_on(id) {
    let (view, own, read) = one
    let on = match view {
      Some(view) =>
        match on_views.get(view) {
          Some((resolved, _)) => Some((view, resolved))
          // One on a view that isn't drawn goes with it.
          None => continue
        }
      None => None
    }
    guard lettering is Some(lettering) else {
      unset = true
      continue
    }
    let (items, text, text_box, fields) = try {
      let note = read.unwrap_or_error()
      let seen = on.map(on => (on.1, self.source_bodies(on.1, bodies)))
      let text = self.note_says(note, values, seen.map(on => on.1))
      let (items, why, lost) = self.note_items(
        note, text, seen, sheet, lettering,
      )
      if why is Some(why) {
        left_out.push("a leader of a note (\{why})")
      }
      // The first may be what the note is on, the others are its branches.
      let own_end = note.ends.length() - note.branches
      for one in lost {
        let (i, gone) = one
        let why = if i < own_end {
          gone
        } else {
          "branch \{i - own_end + 1}: \{gone}"
        }
        gaps.loose.push({ kind: Note, id: own, why: Invalid(why), })
      }
      let middle = match on {
        Some((view, _)) => self.view_centre(view)
        None => vec2(0.0, 0.0)
      }
      (
        items.filter_map(item => moved(item, middle)),
        text,
        note.text_box(text, lettering).map(box => shifted(box, middle)),
        note.content.iter().any(part => part is Field(_, _)),
      )
    } catch {
      e => {
        gaps.add(e, "a note", Note, own)
        continue
      }
    }
    if items.is_empty() {
      continue
    }
    let group = { object: own, kind: Note, items, }
    let box = group.bounds()
    shown_notes.push({ id: own, view, box, text_box, text, fields, })
    match view {
      Some(view) => {
        let box = shifted(box, -self.view_centre(view))
        match beside.get(view) {
          Some(boxes) => boxes.push(box)
          None => beside[view] = [box]
        }
        annotations.push((view, own, group))
      }
      None => join(group)
    }
  }
  let shown_balloons : Array[ShownBalloon] = []
  for one in self.balloons_on(id) {
    let (view, own, read) = one
    // One on a view that isn't drawn goes with it.
    guard on_views.get(view) is Some((resolved, _)) else { continue }
    guard lettering is Some(lettering) else {
      unset = true
      continue
    }
    let (items, item, why, lost) = self.balloon_items(
      read.unwrap_or_error(),
      resolved,
      self.source_bodies(resolved, bodies),
      subject,
      sheet,
      lettering,
    ) catch {
      e => {
        gaps.add(e, "a balloon", Balloon, own)
        continue
      }
    }
    if why is Some(why) {
      left_out.push("the number or the leader of a balloon (\{why})")
    }
    if lost is Some(gone) {
      gaps.loose.push({ kind: Balloon, id: own, why: Invalid(gone), })
    }
    let centre = self.view_centre(view)
    let items = items.filter_map(item => moved(item, centre))
    if items.is_empty() {
      continue
    }
    let group = { object: own, kind: Balloon, items, }
    let whole = group.bounds()
    shown_balloons.push({ id: own, view, box: whole, item, })
    let box = shifted(whole, -centre)
    match beside.get(view) {
      Some(boxes) => boxes.push(box)
      None => beside[view] = [box]
    }
    annotations.push((view, own, group))
  }
  annotations.sort_by((a, b) => {
    match a.0.compare(b.0) {
      0 => a.1.compare(b.1)
      by => by
    }
  })
  for one in annotations {
    groups.push((3, one.2))
  }
  let sheet_group = sheet.line_group.unwrap_or(self.line_group)
  for tag in self.revisions().tags {
    if tag.sheet != id {
      continue
    }
    guard lettering is Some(lettering) else {
      unset = true
      continue
    }
    let (items, why) = tag.items(sheet_group.narrow(), lettering)
    if why is Some(why) {
      missing.push("the text of a revision tag (\{why})")
    }
    join({ object: tag.id, kind: RevisionTag, items, })
  }
  let shown_tables = []
  for table in self.tables_on(id) {
    guard lettering is Some(lettering) else {
      unset = true
      continue
    }
    let (kind, name) : (ObjectKind, String) = match table.kind {
      PartsList(_) => (PartsList, "parts list")
      Revisions => (RevisionTable, "revision table")
    }
    try {
      let rows = self.rows_of(table, subject)
      let (items, shown, why) = table.items(
        rows,
        self.room(sheet).space,
        lettering,
      )
      if why is Some(why) {
        missing.push("a text of a \{name} (\{why})")
      }
      (items, shown)
    } catch {
      e => gaps.add(e, "a \{name}", kind, table.id)
    } noraise {
      (items, shown) => {
        shown_tables.push(shown)
        join({ object: table.id, kind, items, })
      }
    }
  }
  let centres : Array[ShownCentre] = []
  let shown_gdt = []
  let framed = self.gdt_groups(
    sheet,
    view => self.view_marked(sheet, view, on_views, bodies),
    measured_lines,
    bodies,
    gaps,
    to_check,
  )
  framed.sort_by((a, b) => a.group.object.compare(b.group.object))
  let mut next = 0
  // Frames and datums are painted with the centre marks, by id, and never cut.
  let frames_before = (id : UInt64?) => {
    while next < framed.length() &&
          (id is None || (id is Some(id) && framed[next].group.object <= id)) {
      let one = framed[next]
      next += 1
      let centre = self.view_centre(one.view)
      let drawn = {
        ..one.group,
        items: one.group.items.filter_map(item => moved(item, centre)),
      }
      join(drawn)
      shown_gdt.push({
        id: drawn.object,
        view: one.view,
        datum: drawn.kind is DatumFeature,
        box: drawn.bounds(),
        text: one.text,
        attention: one.attention,
      })
    }
  }
  for mark in marks {
    let (view, group) = mark
    frames_before(
      if group.kind is CentreLine {
        None
      } else {
        Some(group.object)
      },
    )
    let centre = self.view_centre(view)
    let items = obstacles.cut_items(
      group.items.filter_map(item => moved(item, centre)),
    ) catch {
      e => {
        gaps.add(e, "a centre mark", group.kind, group.object)
        continue
      }
    }
    if items.is_empty() {
      continue
    }
    let drawn = { ..group, items, }
    join(drawn)
    if group.object != view {
      let kind = match (group.kind, items) {
        (CentreMark, _) => "mark"
        (_, [Stroke(path=[Arc(..)], ..), ..]) => "circle"
        _ => "line"
      }
      centres.push({ id: group.object, view, kind, box: drawn.bounds(), })
    }
  }
  frames_before(None)
  let labels : Map[UInt64, Aabb2] = Map([])
  for view in shown {
    guard self.label_text(view.id) is Some(text) else { continue }
    guard lettering is Some(lettering) else {
      unset = true
      continue
    }
    let cap = self.label_cap()
    try lettering.text(text, cap) catch {
      e => missing.push("the label of a view (\{e.message()})")
    } noraise {
      set => {
        let offset = self.view(view.id).bind(v => v.label).bind(l => l.offset)
        let at = match (offset, view.boundary) {
          (Some(offset), _) => view.centre + offset
          (None, Some(b)) => {
            // Over the view, reckoned from its middle as its lines are.
            let b = shifted(b, -view.centre)
            let x = b.center().x
            let under = beside
              .get(view.id)
              .unwrap_or([])
              .filter(o => o.min.x < x + set.half.x && o.max.x > x - set.half.x)
            under.sort_by((p, q) => p.min.y.compare(q.min.y))
            let mut bottom = b.max.y + LABEL_GAP_MM
            for o in under {
              if o.min.y < bottom + 2.0 * set.half.y && o.max.y > bottom {
                bottom = o.max.y + LABEL_GAP_MM
              }
            }
            view.centre + vec2(x, bottom + set.half.y)
          }
          (None, None) =>
            view.centre +
            vec2(0.0, PLACEHOLDER_MM / 2.0 + LABEL_GAP_MM + set.half.y)
        }
        let items = set
          .placed(cap, vec2(0.0, 0.0), vec2(1.0, 0.0))
          .filter_map(item => moved(item, at))
        let group = { object: view.id, kind: ObjectKind::ViewLabel, items, }
        labels[view.id] = group.bounds()
        join(group)
      }
    }
  }
  // Every view is placed by now: on its parent, the outline and the letter of a detail, or a
  // section's cutting line with an arrow and its letter at the ends.
  for view in self.views {
    let parent = match (view.kind, view.label) {
      (Detail(parent, _, _), Some({ show_letter: true, .. })) if self.label_text(
          view.id,
        )
        is Some(_) => parent
      (Section(parent, _), Some({ shown: true, show_letter: true, .. })) =>
        parent
      _ => continue
    }
    guard on_views.get(parent) is Some((on, _)) &&
      view.label is Some({ letter, .. }) else {
      continue
    }
    guard lettering is Some(lettering) else {
      unset = true
      continue
    }
    let mark = try {
      let drawn = self.resolve(view.id)
      let frame = self.source_bodies(on, bodies).view_frame(on, vec2(0.0, 0.0))
      let cap = self.label_cap()
      match view.kind {
        Section(_, line) =>
          line.mark(frame, drawn.line_group, letter, cap, lettering)
        Detail(_, region, _) => {
          guard detail_mark(frame, region.checked(), drawn.scale)
            is Some((outline, anchor)) else {
            continue
          }
          let set = lettering.text(letter, cap)
          let out = from_angle(PI / 4.0)
          let at = anchor + vec2(out.x * set.half.x, out.y * set.half.y)
          let items = set
            .placed(cap, vec2(0.0, 0.0), vec2(1.0, 0.0))
            .filter_map(item => moved(item, at))
          let line = Item::Stroke(
            path=outline.path(),
            closed=true,
            width=drawn.line_group.narrow(),
            pattern=None,
          )
          [line, ..items]
        }
        _ => continue
      }
    } catch {
      e => {
        let what = if view.kind is Section(_, _) {
          "the cutting line of a section view"
        } else {
          "the outline of a detail view"
        }
        missing.push("\{what} (\{e.message()})")
        continue
      }
    }
    let centre = self.view_centre(parent)
    let items = mark.filter_map(item => moved(item, centre))
    join({ object: view.id, kind: ViewLabel, items, })
  }
  for group in self.sketched(sheet, on_views, bodies, subject, missing) {
    join(group)
  }
  let (symbols, waits) = self.symbol_groups(
    sheet, on_views, bodies, values, lettering, missing, to_check, gaps,
  )
  symbols.each(join)
  unset = unset || waits
  if unset {
    missing.push("its texts, as the drawing fonts aren't loaded")
  }
  let in_order = []
  for band in 0..<8 {
    for group in groups {
      if group.0 == band {
        in_order.push(group.1)
      }
    }
  }
  let scene = { size: sheet.paper.size_mm(), groups: in_order, }
  scene.validate()
  {
    scene,
    views: shown,
    missing,
    left_out,
    to_check,
    dimensions: shown_dimensions,
    centres,
    notes: shown_notes,
    tables: shown_tables,
    balloons: shown_balloons,
    gdt: shown_gdt,
    wide,
    sheet_wide: sheet.line_group.unwrap_or(self.line_group).wide(),
    unshown: gaps.unshown,
    loose: gaps.loose,
    labels,
    bodies: seen,
  }
}

///|
/// The bodies a view draws: those of the design the drawing is in.
fn Drawing::source_bodies(
  self : Drawing,
  view : ResolvedView,
  bodies : () -> Result[Bodies, DrawingError],
) -> Bodies raise DrawingError {
  guard self.sources.iter().find_first(s => s.id == view.source)
    is Some({ path: None, .. }) else {
    // SolidCraft can't either, and says so.
    raise Invalid("not supported yet: reading a linked design (#3890)")
  }
  let bodies = bodies().unwrap_or_error()
  if view.flat is Some(_) {
    return { ..bodies, unfolded: true, }
  }
  match view.cut {
    Some(cut) => bodies.cut(cut)
    None => bodies
  }
}

///|
/// The order of two views' lines at one place: by the boxes round them, then their sizes.
fn box_order(a : Group, b : Group) -> Int32 {
  let key = (group : Group) => {
    let mut all = Aabb2::from_iter(Iter::empty())
    for item in group.items {
      if item is Stroke(path~, ..) {
        for seg in path {
          all = all.union(seg.bounds())
        }
      }
    }
    [all.min.y, all.min.x, all.max.y, all.max.x, group.records().to_double()]
  }
  let (a, b) = (key(a), key(b))
  for i in 0..<a.length() {
    let c = a[i].compare(b[i])
    if c != 0 {
      return c
    }
  }
  0
}

///|
fn shifted(b : Aabb2, by : Vec2) -> Aabb2 {
  { min: b.min + by, max: b.max + by, }
}

///|
/// An item moved `by` on paper: each point plus `by`, exactly. A piece whose points the shift
/// rounds to one is left out, and with it a stroke that has no other.
fn moved(item : Item, by : Vec2) -> Item? {
  let shift = (path : Array[Seg2]) => {
    path.filter_map(was => {
      let now = moved_seg(was, by)
      if !holds(now, @double.max_value) && holds(was, MAX_COORDINATE_MM) {
        None
      } else {
        Some(now)
      }
    })
  }
  match item {
    Stroke(path~, closed~, width~, pattern~) => {
      let kept = shift(path)
      if kept.is_empty() && !path.is_empty() {
        return None
      }
      let closed = closed &&
        (kept.length() == path.length() || !(kept is [Line(..)]))
      Some(Stroke(path=kept, closed~, width~, pattern~))
    }
    Fill(loops) => Some(Fill(loops.map(shift)))
    Text(run) => Some(Text({ ..run, origin: run.origin + by, }))
    // A view has its pictures where they belong from the start.
    Picture(_) => Some(item)
  }
}

///|
fn holds(seg : Seg2, limit : Double) -> Bool {
  try {
    seg.check(limit)
    true
  } catch {
    _ => false
  }
}

///|
fn moved_seg(seg : Seg2, by : Vec2) -> Seg2 {
  match seg {
    Line(a~, b~) => Line(a=a + by, b=b + by)
    Arc(center~, radius~, start~, sweep~) =>
      Arc(center=center + by, radius~, start~, sweep~)
    _ =>
      match Similarity2::new(1.0, 0.0, by) {
        Some(map) => seg.similar(map)
        None => seg
      }
  }
}

///|
/// The box a view takes on paper with the middle of its model at the origin.
pub fn Bodies::boundary(
  self : Bodies,
  view : ResolvedView,
) -> Aabb2 raise DrawingError {
  self.boundary_at(view, vec2(0.0, 0.0))
}

///|
/// The box on paper of a view whose middle is at `at`.
fn Bodies::boundary_at(
  self : Bodies,
  view : ResolvedView,
  at : Vec2,
) -> Aabb2 raise DrawingError {
  let frame = self.view_frame(view, at)
  let whole = frame.boundary(self.shown_box(view))
  match view.broken(frame) {
    Some(broken) => broken.boundary(whole)
    None => whole
  }
}

///|
/// The frame a view is drawn through, its middle at `at` on paper: the middle of the bodies, or
/// of a detail's region.
fn Bodies::view_frame(
  self : Bodies,
  view : ResolvedView,
  at : Vec2,
) -> ViewFrame raise DrawingError {
  if view.flat is Some(of) {
    let box = self.flat_lines(view, of).box
    return ViewFrame::new(
      view.drawn(),
      view.scale,
      (box.min + box.max).scale(0.5),
      at,
    )
  }
  match view.detail {
    Some((region, _)) =>
      ViewFrame::new(view.basis, view.scale, region.centre(), at)
    None => self.frame(view.drawn(), view.scale, at)
  }
}

///|
/// The box on its plane of what a view shows.
fn Bodies::shown_box(
  self : Bodies,
  view : ResolvedView,
) -> Aabb2 raise DrawingError {
  if view.flat is Some(of) {
    return self.flat_lines(view, of).box
  }
  match view.detail {
    Some((region, _)) => region.bounds()
    None => self.shows(view.drawn(), view.reference.shown_percent)
  }
}

///|
/// What the lines of a view depend on, for the same bodies.
fn ResolvedView::key(self : ResolvedView) -> String {
  let { origin, x, y, } = self.drawn()
  [
    [origin.x, origin.y, origin.z, x.x, x.y, x.z, y.x, y.y, y.z]
    .map(v => v.to_string())
    .join(","),
    "\{self.scale}",
    self.style.name(),
    self.tangent_edges.to_string(),
    self.line_group.name(),
    "\{self.reference_style.name()} \{self.reference.hides_model} \{self.reference.shown_percent}",
    match self.detail {
      Some((region, border)) => "\{region.to_json().stringify()} \{border}"
      None => ""
    },
    match self.breaks {
      Some(breaks) => breaks.to_json().stringify()
      None => ""
    },
    match self.flat {
      Some(of) => "\{of.body} \{of.turn} \{self.rotation}"
      None => ""
    },
  ].join(";")
}

///|
/// The lines of a view, worked out once for the same view.
fn Bodies::picture(
  self : Bodies,
  view : ResolvedView,
) -> ViewPicture raise DrawingError {
  let key = view.key()
  if self.drawn.get(key) is Some(kept) {
    return kept.unwrap_or_error()
  }
  let made : Result[ViewPicture, DrawingError] = Ok(self.draw(view)) catch {
    e => Err(e)
  }
  if self.drawn.length() >= MAX_KEPT_VIEWS {
    self.drawn.clear()
  }
  self.drawn[key] = made
  made.unwrap_or_error()
}

///|
/// The chord its curves are cut to, on paper.
fn ResolvedView::chord(self : ResolvedView) -> Double {
  fmax(CHORD_MM, MIN_MODEL_CHORD_MM * self.scale.factor() * (1.0 + 1.0e-9))
}

///|
fn Bodies::draw(
  self : Bodies,
  view : ResolvedView,
) -> ViewPicture raise DrawingError {
  let frame = self.view_frame(view, vec2(0.0, 0.0))
  if view.flat is Some(of) {
    let items = self.flat_lines(view, of).items(frame, view.line_group)
    return { items, boundary: self.boundary(view), }
  }
  view.unshaded()
  let chord = view.chord()
  let lines = view_lines(
    self.bodies,
    frame,
    hidden=view.hidden,
    tangent_edges=view.tangent_edges,
    chord~,
    references=(
      view.reference,
      self.shows(view.drawn(), view.reference.shown_percent),
    ),
  )
  // A body shaded without lines still hides those behind it.
  let drawn = (body : Int32) => {
    let style = if self.bodies[body].reference {
      view.reference_style
    } else {
      view.style
    }
    style != Shaded
  }
  let lines = {
    ..lines,
    lines: lines.lines.filter(line => drawn(line.body)),
    threads: lines.threads.filter(piece => drawn(piece.body)),
  }
  let all = self.hatching(frame, view.line_group)
  all.append(lines.strokes(view.line_group).map(stroke => stroke.0))
  let items = match view.detail {
    None => all
    Some((region, border)) => {
      let window = region.mapped(frame.map)
      let cut = window.cut(all)
      if border {
        cut.push(
          Stroke(
            path=window.path(),
            closed=true,
            width=view.line_group.narrow(),
            pattern=None,
          ),
        )
      }
      cut
    }
  }
  let items = match view.broken(frame) {
    Some(broken) => broken.items(items, view.line_group.wide(), chord)
    None => items
  }
  { items, boundary: self.boundary(view), }
}

///|
/// A record of a sheet that isn't drawn, and why.
priv struct Unshown {
  kind : ObjectKind
  id : UInt64
  why : DrawingError
}

///|
/// What isn't on a sheet, in words and by record.
priv struct Omitted {
  missing : Array[String]
  left_out : Array[String]
  unshown : Array[Unshown]
  /// Those drawn that don't find what they point at.
  loose : Array[Unshown]
}

///|
/// Says why `what` isn't on the sheet: SolidCraft leaves it out too and writes the sheet, unless it
/// is this port that can't draw it.
fn Omitted::add(
  self : Omitted,
  why : DrawingError,
  what : String,
  kind : ObjectKind,
  id : UInt64,
) -> Unit {
  let list = if why is NotYet(_) { self.missing } else { self.left_out }
  list.push("\{what} (\{why.message()})")
  self.unshown.push({ kind, id, why, })
}

///|
/// Refuses a sheet that isn't drawn whole: a file must not lack something without a word. A view of
/// nothing is told in `left_out`.
fn SheetPicture::whole(self : SheetPicture) -> Unit raise DrawingError {
  let failed = self.views.filter_map(view => {
    match view.failed {
      Some(why) if !is_empty_view(why) =>
        Some("\{encode_id(view.id)} (\{why.message()})")
      _ => None
    }
  })
  if !failed.is_empty() {
    raise Invalid(
      "not written: views on the sheet failed: \{failed.join(", ")}",
    )
  }
  if !self.missing.is_empty() {
    raise NotYet("a file of a sheet with \{self.missing.join(", ")}")
  }
}

///|
/// The sheet as an SVG file.
pub fn SheetPicture::to_svg(self : SheetPicture) -> String raise DrawingError {
  self.whole()
  self.scene.to_svg()
}

///|
/// The sheet as a DXF file.
pub fn SheetPicture::to_dxf(self : SheetPicture) -> String raise DrawingError {
  self.whole()
  self.scene.to_dxf(object => self.wide.get(object).unwrap_or(self.sheet_wide))
}
