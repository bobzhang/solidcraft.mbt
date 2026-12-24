// What a step that worked says about what it did to the bodies. Ported from
// `note_join_apart` (its Combine part), `note_cut_cavity` and `note_cut_removed` of
// `crates/doc/src/eval.rs`; copies of features aren't rebuilt yet, so neither are their notes.

///|
/// Says what the step did to the bodies there were `before`.
fn Run::note_changes(self : Run, f : Feature, before : Array[Body]) -> Unit {
  let operation = f.text("operation", "")
  let cuts = operation == "cut"
  let joins = f.kind == "combine" && !cuts && operation != "intersect"
  if !cuts && !joins {
    return
  }
  let gone = []
  for was in before {
    // Of a body a step is missing from, this can't be told.
    guard !was.differs() else { continue }
    guard self.find(was.name) is Some(i) else {
      gone.push(was.name)
      continue
    }
    let now = self.bodies[i]
    guard !now.differs() &&
      now.shape.revision != was.shape.revision &&
      (was.shape.brep, now.shape.brep) is (Some(old), Some(new)) else {
      continue
    }
    if joins {
      let pieces = material_regions(new)
      if was.name == f.text("target", "") && pieces > 1 {
        self.notes.push(
          "Combine Join keeps the \{pieces} separate pieces of `\{now.name}` in one body",
        )
      }
    } else if closed_voids(new) > closed_voids(old) {
      // The volumes before and after: the cavity's when the cut took nothing else.
      let removed = match (volume_of(old), volume_of(new)) {
        (Some(a), Some(b)) if a > b && (a - b).is_finite() =>
          ", taking \{show_mm(((a - b) * 100.0).round() / 100.0)} mm³"
        _ => ""
      }
      self.notes.push(
        "the cut leaves a closed cavity inside `\{now.name}` that opens on no face\{removed} (extend the tool through the face to open it)",
      )
    }
  }
  // A Hole says it itself; a Combine takes its tools away unless it keeps them, and a Boundary
  // Fill does where it is asked to.
  if cuts && f.kind != "hole" {
    let gone = if f.kind == "combine" {
      gone.filter(name => name == f.text("target", ""))
    } else if f.kind == "boundary_fill" && is_on(f.fields, "remove_tools") {
      let tools = f.names("tools") catch { _ => [] }
      gone.filter(name => !tools.contains(name))
    } else {
      gone
    }
    if !gone.is_empty() {
      self.notes.push(
        "the cut removes all of \{gone.map(name => "`\{name}`").join(", ")}",
      )
    }
  }
}

///|
/// The spaces shut inside a body. The first region is the space around it.
fn closed_voids(brep : @brep.Brep) -> Int32 {
  let mut n = 0
  for r, region in brep.regions {
    if r > 0 && region.void_ {
      n += 1
    }
  }
  n
}

///|
/// The bodies measured last and their volumes: one step's result is the next one's start.
let measured : Array[(@brep.Brep, Double?)] = []

///|
/// A body's volume; the same record (not one like it) isn't measured again while it is among the
/// last few.
fn volume_of(brep : @brep.Brep) -> Double? {
  for i, known in measured {
    if physical_equal(known.0, brep) {
      if i + 1 < measured.length() {
        measured.push(measured.remove(i))
      }
      return known.1
    }
  }
  let volume = Some(@boolean.measure(brep).0) catch { _ => None }
  if measured.length() >= 16 {
    ignore(measured.remove(0))
  }
  measured.push((brep, volume))
  volume
}
