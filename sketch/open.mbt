// What opening a design does to each of its sketches: what is out of bounds is
// refused, what older versions left damaged is repaired and told of. Ported from
// `crates/doc/src/format.rs` (`finish_decode`, `repair_cut_pieces`,
// `repair_spline_handles`) and the part on sketches of
// `crates/doc/src/format_stream.rs`.
//
// Not ported: what is asked of links, 3D curves and their constraints beyond their
// form (`validate_wires`, `prune_wire_constraints`), and bringing the design around a
// sketch up to date.

///|
/// The largest number a design has.
pub const MAX_REAL : Double = 1.0e9

///|
/// How deep a design nests.
const MAX_DEPTH : Int32 = 64

///|
/// Points of splines, in all.
const MAX_REFERENCES : Int32 = 1000000

///|
/// A sketch read from a design.
#derive(Debug)
pub(all) struct Opened {
  sketch : Sketch
  /// What was repaired, as the original words it.
  notes : Array[String]
  /// The fields of the file that nothing here knows, by where they are: saving the
  /// sketch leaves them out. The first hundred.
  unknown : Array[String]
}

///|
/// A design's own numbers, wherever they are: those with a point or an exponent, and
/// those too large to be whole.
fn check_numbers(value : Json) -> Unit raise SketchError {
  let left = [value]
  while left.pop() is Some(v) {
    match v {
      Number(x, repr~) =>
        if !@values.is_finite(x) ||
          (
            x.abs() > MAX_REAL &&
            (
              !(repr is Some(text) &&
              text.iter().all(c => c is ('0'..<='9' | '-'))) ||
              x.abs() >= 18446744073709551616.0
            )
          ) {
          raise Invalid("the number \{number_text(v)} is out of range")
        }
      Array(items) => left.append(items)
      Object(fields) =>
        for item in fields.values() {
          left.push(item)
        }
      _ => ()
    }
  }
}

///|
/// Is it an id that a record of an offset may name.
fn plain_id(id : String) -> Bool {
  id_ok(id) &&
  id.iter().all(c => !(c is ('\u{0}'..<='\u{1F}' | '\u{7F}'..<='\u{9F}')))
}

///|
/// The bounds a design has for a sketch, however large the original lets one grow.
fn Sketch::check_saved_size(self : Sketch) -> Unit raise SketchError {
  let too_large = Invalid("sketch too large")
  if self.points.length() > CEILING_POINTS ||
    self.curves.length() > CEILING_CURVES ||
    self.constraints.length() > CEILING_CONSTRAINTS ||
    self.wire_constraints.length() > CEILING_CONSTRAINTS {
    raise too_large
  }
  let mut references = 0
  for c in self.curves {
    if c.kind is Spline(pts~, handles~, ..) {
      references += pts.length() + handles.length()
      if pts.length() > MAX_SPLINE_POINTS ||
        handles.length() > MAX_SPLINE_POINTS {
        raise too_large
      }
    }
    for id in [c.spline_handle_of, c.spline_control_polygon_of, c.cut_from] {
      if id is Some(id) && byte_length(id) > 512 {
        raise too_large
      }
    }
  }
  if references > MAX_REFERENCES {
    raise too_large
  }
  let mut points = 0
  let mut curves = 0
  let mut constraints = 0
  for p in self.patterns {
    if p.entities.length() > CEILING_CURVES + CEILING_POINTS ||
      p.instances.length() >= 500 {
      raise too_large
    }
    for i in p.instances {
      points += i.points.length()
      curves += i.curves.length()
      constraints += i.constraints.length()
    }
  }
  if points > CEILING_POINTS ||
    curves > CEILING_CURVES ||
    constraints > CEILING_CONSTRAINTS {
    raise too_large
  }
  // The rest of what their records are held to, the validators ask.
  if !self.freeform_offsets.all(r => plain_id(r.source) && plain_id(r.output)) {
    raise Invalid("invalid free-form offset metadata")
  }
  if !self.freeform_chain_offsets.all(r => {
      r.sources.all(s => plain_id(s.0)) && r.outputs.all(plain_id)
    }) {
    raise Invalid("invalid trimmed chain offset metadata")
  }
}

///|
/// Make the guide lines whose spline is gone construction lines; how many there were.
fn Sketch::release_orphan_guides(self : Sketch) -> Int32 {
  let splines = Set([])
  for c in self.curves {
    if c.kind is Spline(..) {
      splines.insert(c.id)
    }
  }
  let gone = (owner : String?) => owner is Some(id) && !splines.contains(id)
  let mut orphaned = 0
  for c in self.curves {
    let (handle, side) = (
      gone(c.spline_handle_of),
      gone(c.spline_control_polygon_of),
    )
    if handle {
      c.spline_handle_of = None
    }
    if side {
      c.spline_control_polygon_of = None
    }
    if handle || side {
      c.construction = true
      orphaned += 1
    }
  }
  orphaned
}

///|
/// The spline alone with its points and guide lines, to look at by itself. A point
/// the sketch does not have stays one it does not have.
/// The original puts these points after a sketch origin of their own and counts them
/// from it, so it looks at each point's neighbour in the list; not so here.
fn Sketch::spline_alone(
  self : Sketch,
  spline : Curve,
  guides : Array[Curve],
) -> Sketch {
  let out = Sketch::new()
  out.points = []
  let places : Map[Int32, Int32] = Map([])
  for p in spline.kind.point_ids() {
    if !places.contains(p) && self.points.get(p) is Some(point) {
      places[p] = out.points.length()
      out.points.push(point)
    }
  }
  out.curves = [spline, ..guides].map(c => {
    ..c,
    kind: c.kind.map_points(p => places.get(p).unwrap_or(2147483647)),
  })
  out
}

///|
/// Draw again the tangent lines that are missing, without moving a point. A spline
/// that cannot be put right loses its handles only. What was done, in words.
pub fn Sketch::repair_spline_handles(
  self : Sketch,
) -> Array[String] raise SketchError {
  let notes = []
  let orphaned = self.release_orphan_guides()
  if orphaned > 0 {
    let noun = if orphaned == 1 {
      "line belonged to no spline; it was"
    } else {
      "lines belonged to no spline; they were"
    }
    notes.push("\{orphaned} tangent \{noun} kept as a construction line")
  }
  let guides : Map[String, Array[Int32]] = Map([])
  for i, c in self.curves {
    if c.spline_guide_owner() is Some(owner) {
      match guides.get(owner) {
        Some(lines) => lines.push(i)
        None => guides[owner] = [i]
      }
    }
  }
  let undirected = (a : Int32, b : Int32) => {
    if a <= b {
      (a, b)
    } else {
      (b, a)
    }
  }
  let mut work = 0
  let added : Array[Curve] = []
  let removed = []
  for spline in self.curves {
    guard spline.kind is Spline(pts~, control=false, handles~, ..) else {
      continue
    }
    let own = guides.get(spline.id).unwrap_or([])
    if handles.is_empty() && own.is_empty() {
      continue
    }
    work += pts.length() + handles.length() + own.length()
    if work > MAX_REFERENCES {
      raise Invalid("spline handle repair exceeds the 1000000 work budget")
    }
    let lines = own.map(i => self.curves[i])
    let drawn = Set([])
    for line in lines {
      if line.kind is Line(a~, b~) {
        drawn.insert(undirected(a, b))
      }
    }
    let missing = []
    for
      i in 0..<(if pts.length() < handles.length() {
        pts.length()
      } else {
        handles.length()
      }) {
      let (a, b) = (pts[i], handles[i])
      if !drawn.contains(undirected(a, b)) {
        let line = Curve::of("", Line(a~, b~))
        line.construction = true
        line.spline_handle_of = Some(spline.id)
        missing.push(line)
      }
    }
    let alone = self.spline_alone(spline, [..lines, ..missing])
    let sound = try alone.validate_spline_handles() catch {
      _ => false
    } noraise {
      _ =>
        self.curves.length() + added.length() + missing.length() <=
        CEILING_CURVES
    }
    if sound {
      let count = missing.length()
      if count > 0 {
        let noun = if count == 1 { "line; it was" } else { "lines; they were" }
        notes.push(
          "spline \{spline.id} was missing \{count} tangent \{noun} restored",
        )
        added.append(missing)
      }
    } else {
      removed.append(own)
      spline.drop_handles()
      notes.push(
        "spline \{spline.id} had invalid tangent handles; its handles and tangent lines were removed, leaving a fit-point spline",
      )
    }
  }
  if !added.is_empty() {
    // Past every id there is, those about to go too.
    let taken = self.ids_in_use()
    for i, line in added {
      let id = self.next_id("h", taken~)
      taken.insert(id)
      added[i] = { ..line, id, }
    }
  }
  if !removed.is_empty() {
    self.drop_curves(removed)
  }
  self.curves.append(added)
  notes
}

///|
/// Raise when the records of the sketch do not fit together.
fn Sketch::validate_records(self : Sketch) -> Unit raise SketchError {
  self.validate_freeform_offsets()
  self.validate_freeform_chain_offsets()
  self.validate_patterns()
  self.validate_groups()
  self.validate_periodic_splines()
  self.validate_spline_knots()
  self.validate_spline_handles()
  self.validate_offset_topologies()
}

///|
fn open_checked(text : String) -> Opened raise SketchError {
  if @jsontext.depth(text) > MAX_DEPTH {
    raise Invalid("nested too deeply")
  }
  let value = @json.parse(
    text,
    reject_duplicate_keys=true,
    preserve_number_repr=true,
  ) catch {
    e => raise Invalid(e.to_string())
  }
  check_numbers(value)
  let unknown = []
  let place : Place = { path: "", unknown, strict: true, }
  let sketch = place.sketch(value)
  sketch.check_saved_size()
  // A group saved while its contents were edited opens closed.
  let groups_hold = try sketch.validate_groups() catch {
    _ => false
  } noraise {
    _ => true
  }
  if groups_hold {
    sketch.close_open_groups_as_saved()
  }
  sketch.release_cut_pieces()
  let notes = sketch.repair_spline_handles()
  sketch.validate_records()
  { sketch, notes, unknown, }
}

///|
/// The sketch in `text`, the JSON a design has for it, as opening the design leaves
/// it. Raises for text that is no sketch, or a damaged one.
pub fn Sketch::open(text : String) -> Opened raise SketchError {
  open_checked(text) catch {
    Invalid(why) => raise Invalid("damaged design: \{why}")
    e => raise Invalid("damaged design: \{e.text()}")
  }
}
