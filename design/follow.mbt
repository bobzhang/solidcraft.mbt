// The sketches of a design after its parameters changed: each takes the new values and
// is solved again. Ported from `solve_sketch_once` in `crates/doc/src/document.rs` and
// `settle_own_driven` in `crates/doc/src/driven_own.rs`.
//
// The features made from the sketches are not worked out here, so nothing that is
// projected onto a sketch from a body moves. SolidCraft does both when it opens the
// file, and solves these sketches again.

///|
/// What a change of parameters did to the sketches of a design.
#derive(Eq, Debug)
pub(all) struct Followed {
  /// The sketches that changed, by their place in `Design::sketches`.
  changed : Array[Int32]
  /// The sketches in which only points placed by expressions move, and what hangs on
  /// them. As in SolidCraft the design keeps these as they were drawn, and every solve
  /// starts from there: `Design::solved` has them as they are now.
  placed : Array[Int32]
  /// The ones that should have and are as they were, wholly or in part, and why.
  left : Array[(Int32, String)]
}

///|
/// Is a point somewhere else than in `from`.
fn moved_since(sketch : @sketch.Sketch, from : @sketch.Sketch) -> Bool {
  for i, p in sketch.points {
    if from.points.get(i) is Some(q) && p.pos != q.pos {
      return true
    }
  }
  false
}

///|
/// Is a point that is held where it is somewhere else than in `from`.
fn given_moved(sketch : @sketch.Sketch, from : @sketch.Sketch) -> Bool {
  for i, p in sketch.points {
    if p.fixed && from.points.get(i) is Some(q) && p.pos != q.pos {
      return true
    }
  }
  false
}

///|
/// Give `sketch` the values and solve it, from `from`, the same sketch as it was
/// solved before, for the values `stored`.
fn solve_once(
  sketch : @sketch.Sketch,
  from : @sketch.Sketch,
  stored : Map[String, Double],
  values : Map[String, @expr.Value],
) -> @sketch.SolveReport raise @sketch.SketchError {
  sketch.apply_values(values)
  solve_given(sketch, from, stored)
}

///|
/// Solve `sketch`, which has its values, from `from`.
fn solve_given(
  sketch : @sketch.Sketch,
  from : @sketch.Sketch,
  stored : Map[String, Double],
) -> @sketch.SolveReport raise @sketch.SketchError {
  let moved = moved_since(sketch, from)
  let given = given_moved(sketch, from)
  let positions = from.points.map(p => p.pos)
  let solve = () => {
    if moved {
      sketch.solve_after_value_edit(stored, reference=positions)
    } else {
      sketch.solve_after_value_edit(stored)
    }
  }
  let mut report = solve()
  if given {
    let flips = if report.ok() { sketch.flips_from_stored(from) } else { [] }
    if !report.keeps_orientation() || !flips.is_empty() {
      if sketch.solve_after_link_move(from, stored) is Some(walked) {
        report = walked
      } else if !flips.is_empty() {
        let sides = sketch.side_flips_from_stored(from)
        if !sides.is_empty() {
          raise Invalid(
            "the new values would flip the sketch over (\{sides.join(", ")} would change orientation)",
          )
        }
      }
    }
  }
  if !sketch.offsets.is_empty() ||
    !sketch.freeform_offsets.is_empty() ||
    !sketch.freeform_chain_offsets.is_empty() {
    // Dimensions may have moved the curves that offsets are of.
    sketch.refresh_offsets()
    report = if report.ok() { sketch.solve_with() } else { solve() }
    // An offset something is fastened to can keep its source from moving at all.
    if !report.ok() && report.oversized is None {
      let retried = if moved {
        sketch.solve_after_offset_edit(stored, reference=positions)
      } else {
        sketch.solve_after_offset_edit(stored)
      }
      if retried is Some(retried) {
        report = retried
      }
    }
  }
  report
}

///|
fn close(a : Double, b : Double) -> Bool {
  let larger = if a.abs() > b.abs() { a.abs() } else { b.abs() }
  (a - b).abs() <= 1.0e-9 * (1.0 + larger)
}

///|
/// The sketch `was` of the feature `at` with the parameters' values, solved; or why it
/// can't be. Its 3D curves come after what lies in its plane. They stay as they were saved when a
/// constraint holds them to something whose place is not in `places`.
fn Table::solved(
  self : Table,
  was : @sketch.Sketch,
  at : Int32,
  places~ : @sketch.WirePlaces = @sketch.WirePlaces::default(),
) -> @sketch.Sketch raise DesignError {
  let flat = self.solved_flat(was, at)
  if flat.wire_constraints.is_empty() {
    return flat
  }
  let values = self.values.copy()
  values[@sketch.DESIGN_LEN] = @expr.Value::length(doc_len(self.units))
  let sketch = flat.copy()
  let report = sketch.follow_new_values(values, places~) catch {
    e => raise Invalid(said(e))
  }
  if !report.ok && report.unplaced.is_empty() {
    raise Invalid(
      report.failure(names => "the 3D sketch constraints conflict (\{names})"),
    )
  }
  sketch
}

///|
/// `solved`, without the 3D curves.
fn Table::solved_flat(
  self : Table,
  was : @sketch.Sketch,
  at : Int32,
) -> @sketch.Sketch raise DesignError {
  let run = (sketch, from : @sketch.Sketch, stored, values) => {
    let report = solve_once(sketch, from, stored, values) catch {
      e => raise Invalid(said(e))
    }
    if !report.ok() || !report.keeps_orientation() {
      raise Invalid(
        report.failure(names => "the sketch constraints conflict (\{names})"),
      )
    }
  }
  // A sketch's expressions read bare lengths in the design's unit.
  let first = self.values.copy()
  first[@sketch.DESIGN_LEN] = @expr.Value::length(doc_len(self.units))
  let sketch = was.copy()
  // It has these values already, solved or as someone wants it.
  sketch.apply_values(first) catch {
    e => raise Invalid(said(e))
  }
  if sketch == was {
    return was
  }
  run(sketch, was, was.driving_values(), first)
  if !self.driven.any(d => d.feature == at) {
    return sketch
  }
  // Dimensions may use what the sketch's own driven dimensions measure: solve again
  // with that until it settles.
  let users = own_users(
    sketch,
    self.features[at].other_expressions(),
    self.reads(),
  )
  if self_dependence(sketch, users) is Some(why) {
    raise Invalid(why)
  }
  let mut values = first
  let mut failed = None
  for pass in 1..<=MAX_PASSES {
    let now = Map([])
    let mut stale = false
    for name, value in measured(sketch) {
      if users.any(user => user.driven == name) {
        now[name] = value
        if !(values.get(name) is Some(had) && close(had.v, value.v)) {
          stale = true
        }
      }
    }
    if !stale {
      if failed is Some(why) {
        raise Invalid(why)
      }
      return sketch
    }
    if pass == MAX_PASSES {
      break
    }
    let (next, why) = self.with_driven(values, now)
    values = next
    failed = why
    let from = sketch.copy()
    run(sketch, from, sketch.driving_values(), values)
  }
  let names = users.map(user => user.driven)
  names.dedup()
  raise Invalid(
    "driven dimension `\{names.join("`, `")}` does not settle: the dimensions that use it keep changing what it measures",
  )
}

///|
/// Do the dimensions and patterns have the same values: then the design keeps the sketch
/// as it is (`edited_sketches` in `crates/doc/src/eval.rs`).
fn keeps_values(sketch : @sketch.Sketch, was : @sketch.Sketch) -> Bool {
  sketch.driving_values() == was.driving_values() &&
  sketch.patterns == was.patterns
}

///|
/// The sketch as it is with the values the parameters have now. That is the one the
/// design has, but where points are placed by expressions, or the design was saved
/// without solving it. Its 3D curves go with the planes of the model in `places`. Raises when it
/// can't be solved.
pub fn Design::solved(
  self : Design,
  index : Int32,
  places~ : @sketch.WirePlaces = @sketch.WirePlaces::default(),
) -> @sketch.Sketch raise DesignError {
  self.settle()
  let saved = self.at(index)
  self.table().solved(self.original(saved).sketch, saved.feature, places~)
}

///|
/// Whether 3D curves of the sketch stay as they were saved although a parameter that holds them has
/// another value: they are also held to something of the model, whose place is not known here.
pub fn Design::wires_wait(
  self : Design,
  index : Int32,
) -> Bool raise DesignError {
  self.settle()
  let saved = self.at(index)
  if !self.text_of(saved).contains("\"wire_constraints\"") {
    return false
  }
  let table = self.table()
  let values = table.values.copy()
  values[@sketch.DESIGN_LEN] = @expr.Value::length(doc_len(table.units))
  let sketch = self.original(saved).sketch
  sketch.wires_wait(values) catch {
    e => raise Invalid(said(e))
  }
}

///|
/// `solved`, but a sketch the new values can't be met in is given as the solver leaves it,
/// with what is wrong: SolidCraft warns there and builds on.
pub fn Design::evaluated(
  self : Design,
  index : Int32,
  places~ : @sketch.WirePlaces = @sketch.WirePlaces::default(),
) -> (@sketch.Sketch, String?) raise DesignError {
  let why = try {
    return (self.solved(index, places~), None)
  } catch {
    e => e
  }
  let table = self.table()
  let was = self.original(self.at(index)).sketch
  let sketch = was.copy()
  let values = table.values.copy()
  values[@sketch.DESIGN_LEN] = @expr.Value::length(doc_len(table.units))
  sketch.apply_values(values) catch {
    _ => raise why
  }
  let report = solve_given(sketch, was, was.driving_values()) catch {
    e => return (sketch, Some(said(e)))
  }
  if report.keeps_orientation() {
    raise why
  }
  (
    sketch,
    Some(report.failure(names => "the sketch constraints conflict (\{names})")),
  )
}

///|
/// The sketch as features are made from it, and what is wrong with it if anything is. The
/// original solves each sketch once more there, so points that miss their constraints a
/// little in a file, such as the ends of an arc at two distances from its centre, are
/// brought together first (`eval_sketch` in `crates/doc/src/eval.rs`).
pub fn settled(sketch : @sketch.Sketch) -> (@sketch.Sketch, String?) {
  let now = sketch.copy()
  let report = solve_given(now, sketch, sketch.driving_values()) catch {
    e => return (sketch, Some(said(e)))
  }
  if report.keeps_orientation() {
    (now, None)
  } else {
    (
      now,
      Some(
        report.failure(names => "the sketch constraints conflict (\{names})"),
      ),
    )
  }
}

///|
/// The names of parameters that have another value, or text, than in `before`, or have
/// one now.
fn Table::changed_since(self : Table, before : Table) -> Array[String] {
  let out = []
  for name, value in self.values {
    if before.values.get(name) != Some(value) {
      out.push(name)
    }
  }
  for name in before.values.keys() {
    if !self.values.contains(name) {
      out.push(name)
    }
  }
  for p in self.texts {
    let text = Some(self.text_value(p)) catch { _ => None }
    let was = match before.text(p.name) {
      Some(i) => Some(before.text_value(before.texts[i])) catch { _ => None }
      None => None
    }
    if text != was {
      out.push(p.name)
    }
  }
  out
}

///|
/// Let the sketches that read a parameter with another value than `before` follow. The
/// design must be settled. What a sketch can't take leaves it as it was.
fn Design::follow(self : Design, before : Table) -> Followed raise DesignError {
  let done = { changed: [], placed: [], left: [], }
  let edits = []
  // What a driven dimension measures may change with its sketch, and then what is
  // worked out from it changes later sketches.
  let mut table = self.table()
  let names = table.changed_since(before)
  for index in 0..<self.sketches.length() {
    let saved = self.sketches[index]
    guard table.features.get(saved.feature) is Some(holder) &&
      holder.saved.get("sketch") is Some(json) else {
      continue
    }
    if saved.suppressed || !mentions(json, names) {
      continue
    }
    let opened = self.original(saved)
    let reads = opened.sketch.parameters_read()
    guard names.any(name => reads.contains(name)) else { continue }
    let sketch = table.solved(opened.sketch, saved.feature) catch {
      Invalid(why) => {
        done.left.push((index, why))
        continue
      }
    }
    if sketch != opened.sketch && !keeps_values(sketch, opened.sketch) {
      let text = self.written(saved, opened, sketch) catch {
        Invalid(why) => {
          done.left.push((index, why))
          continue
        }
      }
      edits.push((saved.place, text))
      done.changed.push(index)
      if table.driven.any(d => d.feature == saved.feature) {
        let design = self.with_text(spliced(self.text, edits))
        let next = design.table()
        for name in next.changed_since(table) {
          if !names.contains(name) {
            names.push(name)
          }
        }
        table = next
      }
    }
    let out_of_date = []
    if sketch != opened.sketch && !done.changed.contains(index) {
      done.placed.push(index)
      let was = measured(opened.sketch)
      for name, value in measured(sketch) {
        if !(was.get(name) is Some(had) && close(had.v, value.v)) {
          out_of_date.push("what `\{name}` measures")
        }
      }
    }
    for part in sketch.unfollowed() {
      if part.reads.any(name => names.contains(name)) {
        out_of_date.push("\{part.id} (\{part.inputs.join(", ")})")
      }
    }
    if !out_of_date.is_empty() {
      done.left.push(
        (
          index,
          "only SolidCraft works these out, when it opens the design: \{out_of_date.join(", ")}",
        ),
      )
    }
  }
  if !edits.is_empty() {
    self.become(self.with_text(spliced(self.text, edits)))
  }
  done
}

///|
/// Does a string in `value` have one of the names in it: a quick look, which finds more
/// than reads them.
fn mentions(value : Json, names : Array[String]) -> Bool {
  if names.is_empty() {
    return false
  }
  let left = [value]
  while left.pop() is Some(value) {
    match value {
      String(s) => if names.any(name => s.contains(name)) { return true }
      Array(items) => left.append(items)
      Object(fields) =>
        for item in fields.values() {
          left.push(item)
        }
      _ => ()
    }
  }
  false
}
