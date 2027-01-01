// Edits of a Form that is refined in places. Ported from `adopt_hierarchy` and `set_hierarchical` of
// `crates/engine/src/forms_prototype.rs`, and from `symmetry.rs` and `freeze.rs` beside it.

///|
/// The most points that are solved for at once.
const SOLVED : Int32 = 256

///|
/// Its points and moves changed as a stretch of the whole Form does.
fn Hierarchy::stretched(
  self : Hierarchy,
  map : (@values.Vec3) -> @values.Vec3,
) -> Hierarchy {
  let details = (l : Array[Detail]) => l.map(d => { ..d, delta: map(d.delta), })
  {
    ..self,
    base: { ..self.base, points: self.base.points.map(map), },
    details: self.details.map(details),
    trim_wall: match self.trim_wall {
      Some(wall) => Some({ ..wall, delta: map(wall.delta), })
      None => None
    },
    extrusions: self.extrusions.map(op => {
      ..op,
      delta: map(op.delta),
      face_offsets: op.face_offsets.map(map),
      edge_offsets: op.edge_offsets.map(map),
      details: details(op.details),
    }),
  }
}

///|
/// What the Form is refined from: itself when it isn't refined yet.
fn Form::hierarchy(self : Form) -> Hierarchy raise FormError {
  match self.definition.hierarchy {
    Some(h) => h
    None => Hierarchy::new(self.definition.cage)
  }
}

///|
/// Take a refined cage, as one step when `checkpoint`.
fn Form::adopt_hierarchy(
  self : Form,
  hierarchy : Hierarchy,
  checkpoint : Bool,
) -> Unit raise FormError {
  let cage = hierarchy.evaluate()
  let symmetry = match self.definition.symmetry {
    Some(s) => Some(s.rederive(cage))
    None => None
  }
  let levels = cage.preview_level(self.levels)
  let (surface, logical) = hierarchy.surface(cage, levels)
  if symmetry is Some(s) {
    s.validate_reflection(cage)
    same_layout(logical.faces, Some(hierarchy), s)
  }
  let frozen = self.kept_frozen(cage, symmetry, None, hierarchy~)
  if checkpoint {
    self.checkpoint()
  }
  self.definition = {
    ..self.definition.sculpted(),
    cage,
    symmetry,
    frozen: closure(frozen, symmetry),
    hierarchy: Some(hierarchy),
  }
  self.surface = surface
  self.logical = logical
  self.levels = levels
  self.drag = None
  self.changed()
}

///|
/// Put points of the cage, or those of the surface that belong to them, at `positions`.
fn Form::set_refined(
  self : Form,
  hierarchy : Hierarchy,
  ids : Array[Int32],
  positions : Array[@values.Vec3],
  checkpoint : Bool,
  surface : Bool,
) -> Unit raise FormError {
  let cage = self.definition.cage
  if ids.length() != positions.length() ||
    ids.is_empty() ||
    ids.length() > SOLVED {
    deny("select at most256 matching hierarchical targets")
  }
  if ids.any(id => id >= cage.points.length()) {
    self.set_trim_rim(hierarchy, ids, positions, checkpoint, surface)
    return
  }
  let targets : Map[Int32, @values.Vec3] = Map([])
  for i, id in ids {
    if id < 0 {
      deny("invalid Form vertex")
    }
    if targets.contains(id) {
      deny("duplicate hierarchical selection")
    }
    targets[id] = positions[i]
  }
  if self.definition.symmetry is Some(symmetry) {
    symmetry.constrain(cage, targets)
  }
  let ids = targets.keys().to_array()
  ids.sort()
  if ids.length() > SOLVED || self.solve_cost(ids.length()) > 4.0e6 {
    deny("hierarchical edit exceeds the bounded surface solve budget")
  }
  let source = if surface { self.surface.vertices } else { cage.points }
  let wanted = []
  let mut still = true
  for id in ids {
    let target = targets[id]
    if !target.is_finite() {
      deny("hierarchical targets must be finite")
    }
    let by = target - source[id]
    if !(by.len() < 1.0e-12) {
      still = false
    }
    wanted.push(by)
  }
  if still {
    return
  }
  let response = match self.response {
    Some(r) if r.surface == surface &&
      r.levels == self.levels &&
      r.vertices[:r.asked].to_owned() == ids => r
    _ => self.held_response(hierarchy, ids, surface)
  }
  while wanted.length() < response.vertices.length() {
    wanted.push(@values.vec3_zero)
  }
  let by = solve_response(response.matrix, wanted)
  self.adopt_hierarchy(hierarchy.add_deltas(response.vertices, by), checkpoint)
  // Only details changed, which the answers don't depend on.
  self.response = Some(response)
}

///|
/// How the points `asked` for answer, with every frozen point that one of them would carry along
/// solved for too, to stay where it is.
fn Form::held_response(
  self : Form,
  hierarchy : Hierarchy,
  asked : Array[Int32],
  surface : Bool,
) -> Response raise FormError {
  let mut limit = SOLVED
  let most = 4.0e6 / @cmp.maximum(self.solve_cost(1), 1.0)
  if most < limit.to_double() {
    limit = most.to_int()
  }
  let columns = asked.copy()
  let held : Map[Int32, Int32] = Map([])
  let answers = []
  while answers.length() < columns.length() {
    if columns.length() > limit {
      deny(
        "this edit would hold more than \{limit} moved and frozen points at once; unfreeze some of the frozen points near it",
      )
    }
    let basis = hierarchy.basis(columns[answers.length()])
    let at = if surface {
      basis.refined(self.levels).limit_vertices()
    } else {
      basis.points
    }
    let reached = []
    for id in self.definition.frozen {
      if id < basis.points.length() && basis.points[id].x != 0.0 {
        reached.push((id, basis.points[id].x))
        if !asked.contains(id) && !held.contains(id) {
          held[id] = columns.length()
          columns.push(id)
        }
      }
    }
    answers.push((asked.map(id => at[id].x), reached))
  }
  let n = columns.length()
  let matrix = Array::makei(n, _ => Array::make(n, 0.0))
  for column, answer in answers {
    for row, value in answer.0 {
      matrix[row][column] = value
    }
    for pair in answer.1 {
      if held.get(pair.0) is Some(row) {
        matrix[row][column] = pair.1
      }
    }
  }
  {
    vertices: columns,
    asked: asked.length(),
    levels: self.levels,
    surface,
    matrix,
  }
}

///|
/// Divide faces into `counts` parts along their two directions, powers of two up to 16, as one step.
/// With symmetry on their images are divided to match.
pub fn Form::refine(
  self : Form,
  faces : Array[Int32],
  counts : (Int32, Int32),
) -> Unit raise FormError {
  let mut hierarchy = self.hierarchy()
  if faces.is_empty() || faces.length() > MAX_LEAVES {
    deny("select logical faces to refine")
  }
  let plan : Map[Int32, (Int32, Int32)] = Map([])
  for id in faces {
    if plan.contains(id) {
      deny("select distinct logical faces")
    }
    plan[id] = counts
  }
  if self.definition.symmetry is Some(symmetry) {
    let corners = hierarchy.leaf_corners()
    for id in faces {
      let copies = self.with_images([id])
      guard corners.get(id) is Some([_, _, _, _] as own) else {
        deny("missing source leaf corners")
      }
      let source = own.copy()
      for _ in 1..<symmetry.order() {
        for i, v in source {
          source[i] = symmetry.image(v)
        }
        let at = copies
          .iter()
          .find_first(copy => {
            corners[copy].length() == 4 &&
            source.all(v => corners[copy].contains(v))
          })
        guard at is Some(copy) else { deny("missing mirrored leaf corners") }
        let other = corners[copy]
        let side = key(source[0], source[1])
        let same = side == key(other[0], other[1]) ||
          side == key(other[2], other[3])
        let wanted = if same { counts } else { (counts.1, counts.0) }
        plan[copy] = match plan.get(copy) {
          Some(n) => (@cmp.maximum(n.0, wanted.0), @cmp.maximum(n.1, wanted.1))
          None => wanted
        }
      }
    }
  }
  let groups : Array[((Int32, Int32), Array[Int32])] = []
  let ids = plan.keys().to_array()
  ids.sort()
  for id in ids {
    let counts = plan[id]
    match groups.search_by(g => g.0 == counts) {
      Some(i) => groups[i].1.push(id)
      None => groups.push((counts, [id]))
    }
  }
  groups.sort_by((a, b) => {
    match a.0.0.compare(b.0.0) {
      0 => a.0.1.compare(b.0.1)
      order => order
    }
  })
  for group in groups {
    hierarchy = hierarchy.subdivide(group.1, group.0)
  }
  self.adopt_hierarchy(hierarchy, true)
}

///|
/// How sharp edges and points of a refined Form are: those of its base there, others at the level
/// they are of.
fn Form::crease_refined(
  self : Form,
  original : Hierarchy,
  edges : Array[(Int32, Int32)],
  vertices : Array[Int32],
  sharpness : Double,
) -> Unit raise FormError {
  if !is_sharpness(sharpness) || (edges.is_empty() && vertices.is_empty()) {
    deny("select crease elements and sharpness 0..10")
  }
  if original.has_trim_wall() {
    deny("remove the derived trim wall before changing a hierarchical crease")
  }
  let mut hierarchy = original
  let known = original.base.edge_set()
  let coarse = edges.filter(e => known.contains(key(e.0, e.1)))
  let fine = edges.filter(e => !known.contains(key(e.0, e.1)))
  let count = original.base.points.length()
  let coarse_points = vertices.filter(v => v < count)
  let fine_points = vertices.filter(v => v >= count)
  if !coarse.is_empty() || !coarse_points.is_empty() {
    hierarchy = {
      ..hierarchy,
      base: original.base.with_creases(coarse, coarse_points, sharpness),
    }
  }
  if !fine.is_empty() || !fine_points.is_empty() {
    let layout = original.layout()
    let segments : Map[Int64, Unit] = Map([])
    for e in fine {
      guard layout.path(e.0, e.1) is Some(path) && path.length() >= 2 else {
        deny("select an active logical edge to change its crease")
      }
      for i in 1..<path.length() {
        segments[key(path[i - 1], path[i])] = ()
      }
    }
    if !fine_points.all(v => layout.faces.any(f => f.contains(v))) {
      deny("select an active logical point to change its crease")
    }
    let cage = hierarchy.evaluate()
    let edited = cage.with_creases(
      sorted_keys(segments).map(ends),
      fine_points,
      sharpness,
    )
    if edited != cage {
      if self.definition.symmetry is Some(s) {
        s.validate_reflection(edited)
      }
      hierarchy = hierarchy.with_evaluator(edited)
    }
  }
  if hierarchy != original {
    self.adopt_hierarchy(hierarchy, true)
  }
}

///|
/// Patches for `cage`, its finest cage, each with the leaf that it lies on.
pub fn Hierarchy::fit(
  self : Hierarchy,
  cage : Cage,
  tolerance : Double,
  stars~ : StarFit = Independent,
) -> Fit raise FormError {
  let owners = self.layout().owners
  let fit = cage.fit_patches(tolerance, stars~)
  let patches = []
  let patch_roots = []
  let charts = []
  let corners = []
  for i, patch in fit.patches {
    let owner = owners[fit.patch_roots[i]]
    if owner >= 0 {
      patches.push(patch)
      patch_roots.push(owner)
      charts.push(fit.charts[i])
      if fit.corners.length() == fit.patches.length() {
        corners.push(fit.corners[i])
      }
    }
  }
  { ..fit, patches, patch_roots, charts, corners, }
}

///|
/// Whether creases were set on a refined level.
fn Hierarchy::has_local_sharpness(self : Hierarchy) -> Bool {
  self.sharpness.any(s => s.level > 0)
}

///|
/// Move the rim of the wall on a side of a hole: its two points go together.
fn Form::set_trim_rim(
  self : Form,
  hierarchy : Hierarchy,
  ids : Array[Int32],
  positions : Array[@values.Vec3],
  checkpoint : Bool,
  surface : Bool,
) -> Unit raise FormError {
  if !hierarchy.has_trim_wall() {
    deny("missing derived trim wall")
  }
  let first : Int32 = self.definition.cage.points.length()
  if ids.length() > 2 ||
    ids.any(id => id < first || id > first + 1) ||
    (ids.length() == 2 && ids[0] == ids[1]) {
    deny("select only distinct trim wall rim controls to translate the wall")
  }
  let source = if surface { self.surface.vertices } else { self.logical.points }
  let moves = ids.mapi((i, id) => positions[i] - source[id])
  if !moves.all(m => m.is_finite()) {
    deny("trim wall rim targets must be finite")
  }
  if !(moves[moves.length() - 1].dist(moves[0]) <= 1.0e-8) {
    deny("trim wall rim controls translate together")
  }
  if moves[0].length() < 1.0e-12 {
    return
  }
  self.adopt_hierarchy(hierarchy.move_trim_rim(moves[0]), checkpoint)
}
