// Solving after an edit that attachments to an offset's old places block. Ported from
// `solve_after_offset_edit` in `crates/sketch/src/offset.rs`.

///|
/// Whether the curve `id` is a source of an offset.
fn Sketch::is_offset_source(self : Sketch, id : String) -> Bool {
  self.offsets.any(o => o.follows(id)) ||
  self.freeform_offsets.any(o => o.source == id) ||
  self.freeform_chain_offsets.any(o => o.sources.any(s => s.0 == id))
}

///|
/// Whether an offset made the curve `id`.
fn Sketch::is_offset_output(self : Sketch, id : String) -> Bool {
  self.offsets.any(o => o.owns_output(id)) || self.is_freeform_offset_output(id)
}

///|
/// Every point a constraint touches: its own and those of its curves.
pub fn Sketch::constraint_points(
  self : Sketch,
  kind : ConstraintKind,
) -> Array[Int32] {
  let (points, curves) = kind.indices()
  let out = points.copy()
  for c in curves {
    if self.curves.get(c) is Some(curve) {
      out.append(curve.kind.point_ids())
    }
  }
  out
}

///|
/// Try again a value edit that failed because something is attached to the old, fixed
/// points of an offset. The sources are solved without those attachments, the offsets
/// made again, and then every attachment is solved with the sources held. `old` are the
/// values before the edit and `reference` where the points were. `None`, and nothing
/// changed, unless the whole sketch solves with its own constraints, nothing turned
/// over.
pub fn Sketch::solve_after_offset_edit(
  self : Sketch,
  old : Map[String, Double],
  reference? : Array[@values.Vec2],
  analysis~ : Analysis = Full,
) -> SolveReport? {
  let source_points : Set[Int32] = Set([])
  let outputs : Set[Int32] = Set([])
  let output_points : Set[Int32] = Set([])
  for i, c in self.curves {
    if self.is_offset_source(c.id) {
      c.kind.point_ids().each(p => source_points.insert(p))
    }
    if self.is_offset_output(c.id) {
      outputs.insert(i)
      c.kind.point_ids().each(p => output_points.insert(p))
    }
  }
  let candidate = self.copy()
  candidate.constraints = candidate.constraints.filter(c => {
    !c.kind.indices().1.any(i => outputs.contains(i)) &&
    !self
    .constraint_points(c.kind)
    .any(p => output_points.contains(p) && !source_points.contains(p))
  })
  if candidate.constraints.length() == self.constraints.length() {
    return None
  }
  let before = reference.unwrap_or(self.points.map(p => p.pos))
  if !candidate
    .solve_after_value_edit(old, reference=before, analysis=StatusOnly)
    .keeps_orientation() {
    return None
  }
  candidate.constraints = self.constraints.map(c => { ..c, })
  candidate.refresh_offsets() catch {
    _ => return None
  }
  // The offset stays exact while what is attached to it catches up. Making it again may
  // have retired curves: find what to hold afresh.
  let hold : Hold = { points: [], radii: [], }
  for i, c in candidate.curves {
    let source = candidate.is_offset_source(c.id)
    if source {
      hold.points.append(c.kind.point_ids())
    }
    if source || candidate.is_offset_output(c.id) {
      hold.radii.push(i)
    }
  }
  if !candidate
    .solve_with(hold~, reference=before, analysis=StatusOnly)
    .keeps_orientation() &&
    !candidate.walk_attachments(hold, before, old) {
    return None
  }
  let report = candidate.solve_after_value_edit(
    old,
    reference=before,
    analysis~,
  )
  if !report.keeps_orientation() {
    return None
  }
  self.become(candidate)
  Some(report)
}

///|
/// Walk the held points from `before` to where they are, for an attachment that one jump
/// takes to another solution (a cap tangent to an arc on its other side). The held
/// geometry's own dimensions are left out of it. Whether the walk arrived.
fn Sketch::walk_attachments(
  self : Sketch,
  hold : Hold,
  before : Array[@values.Vec2],
  old : Map[String, Double],
) -> Bool {
  let held = Set(hold.points)
  let walking = self.copy()
  walking.constraints = walking.constraints.filter(c => {
    self.constraint_points(c.kind).any(p => !held.contains(p))
  })
  for i in hold.points {
    if walking.points.get(i) is Some(p) {
      p.fixed = true
    }
  }
  for i in hold.radii {
    if walking.curves.get(i) is Some(c) {
      c.fixed = true
    }
  }
  let from = walking.copy()
  from.place_points(before)
  if walking.solve_after_link_move(from, old, analysis=StatusOnly) is None {
    return false
  }
  self.place_points(walking.points.map(p => p.pos))
  for i, c in walking.curves {
    self.curves[i].kind = c.kind
  }
  true
}
