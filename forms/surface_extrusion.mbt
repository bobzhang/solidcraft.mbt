// Extrusions that move the surface: the new cap comes to lie where the surface was, plus the move.
// Ported from `crates/engine/src/forms_prototype/surface_extrusion.rs`.

///|
/// How far the cap's surface may miss its place.
const TARGET_MISS : Double = 1.0e-7

///|
/// `drag_extrusion` by where the surface goes. A new face changes how the points around it shape the
/// surface, so that moving the points of the cap doesn't move its surface as far.
fn Form::drag_surface_extrusion(
  self : Form,
  faces : Array[Int32],
  edges : Array[(Int32, Int32)],
  by : @values.Vec3,
  checkpoint : Bool,
) -> Unit raise FormError {
  let original = if checkpoint {
    self.definition
  } else {
    guard self.drag is Some(drag) else {
      deny("start a surface extrusion gesture first")
    }
    if drag.revision != self.revision ||
      drag.faces != faces ||
      drag.edges != edges {
      deny("surface extrusion gesture is stale")
    }
    guard drag.source is Surface(original) else {
      deny("continue the extrusion with its original control mode")
    }
    original
  }
  let fine_cap = original.is_coarse_box(faces, edges)
  let source = Form::new(
    if fine_cap {
      // One division keeps the surface as it is and gives the cap a middle and middles of its sides.
      let h = Hierarchy::new(original.cage)
      let h = { ..h, depth: 1, details: [..h.details, []], }
      { ..original, cage: h.evaluate(), hierarchy: Some(h), }
    } else {
      original
    },
    levels=self.levels,
  )
  let next = source.copy()
  next.drag_extrusion(faces, edges, by)
  guard next.drag is Some({ front, .. }) else {
    deny("missing extrusion topology source")
  }
  let targets = if fine_cap {
    source.fine_cap_targets(next, faces[0], original.placement.local_vector(by))
  } else {
    source.surface_targets(next, faces)
  }
  let ids = targets.keys().to_array()
  ids.sort()
  if fine_cap {
    next.solve_cap(ids, targets)
  } else {
    next.put_surface(ids, ids.map(id => targets[id]), false)
  }
  for id in ids {
    if id >= next.surface.vertices.length() ||
      !(next.surface.vertices[id].dist(targets[id]) <= TARGET_MISS) {
      deny(
        "surface extrusion could not reach its evaluated targets while preserving the source constraints",
      )
    }
  }
  let { cage, symmetry, hierarchy, .. } = next.definition
  if symmetry is Some(s) {
    s.validate_reflection(cage)
    same_layout(next.logical.faces, hierarchy, s)
  }
  // Its frozen points were looked at against the source already.
  if hierarchy is Some(h) {
    self.kept_frozen(cage, None, None, hierarchy=h) |> ignore
  }
  if checkpoint {
    self.checkpoint()
  }
  self.definition = next.definition
  self.levels = next.levels
  self.surface = next.surface
  self.logical = next.logical
  self.changed()
  self.drag = Some({
    source: Surface(original),
    faces: faces.copy(),
    edges: edges.copy(),
    front,
    revision: self.revision,
  })
}

///|
/// Whether one face is extruded of a box that has one face on each side: four corners alone wouldn't
/// keep the shape of its cap.
fn Definition::is_coarse_box(
  self : Definition,
  faces : Array[Int32],
  edges : Array[(Int32, Int32)],
) -> Bool raise FormError {
  let { cage, parameters, .. } = self
  faces.length() == 1 &&
  edges.is_empty() &&
  parameters.kind == "box" &&
  parameters.segments == (1, 1, 1) &&
  self.hierarchy is None &&
  self.symmetry is None &&
  self.imported is None &&
  self.pipe is None &&
  cage.points.length() == 8 &&
  cage.edge_creases.is_empty() &&
  cage.vertex_creases.is_empty() &&
  cage.faces == parameters.build().faces
}

///|
/// Note that a new point stands for an old one.
fn pair_up(
  pairs : Map[Int32, Int32],
  new : Int32,
  old : Int32,
  conflict : String,
) -> Unit raise FormError {
  if pairs.get(new) is Some(other) && other != old {
    deny(conflict)
  }
  pairs[new] = old
}

///|
/// Where the surface of the points of a divided cap has to go.
fn Form::fine_cap_targets(
  self : Form,
  next : Form,
  face : Int32,
  by : @values.Vec3,
) -> Map[Int32, @values.Vec3] raise FormError {
  let pairs : Map[Int32, Int32] = Map([])
  let before = self.definition.cage.faces
  let after = next.definition.cage.faces
  for cell, owner in self.hierarchy().layout().owners {
    if owner == face {
      if before[cell].length() != 4 || after[cell].length() != 4 {
        deny("refined extrusion changed a cap cell's corner correspondence")
      }
      for k, new in after[cell] {
        pair_up(
          pairs,
          new,
          before[cell][k],
          "refined cap has conflicting source stations",
        )
      }
    }
  }
  let targets = Map([])
  for new, old in pairs {
    targets[new] = self.surface.vertices[old] + by
  }
  targets
}

///|
/// Where the surface of the moved points has to go: as far from where it was as the points were moved.
fn Form::surface_targets(
  self : Form,
  next : Form,
  faces : Array[Int32],
) -> Map[Int32, @values.Vec3] raise FormError {
  let pairs : Map[Int32, Int32] = Map([])
  if !faces.is_empty() {
    for face in self.with_images(faces) {
      let old = self.logical.faces[face]
      let cap = next.logical.faces[face]
      if old.length() != cap.length() {
        deny("extrusion cap changed its logical corner correspondence")
      }
      for k, new in cap {
        pair_up(
          pairs,
          new,
          old[k],
          "extrusion cap has conflicting source identities",
        )
      }
    }
  } else {
    // Each wall has its foot first and its edge at the front after it.
    let walls = if next.definition.hierarchy is Some(h) && h.has_trim_wall() {
      next.logical.faces[self.logical.faces.length():]
    } else {
      next.definition.cage.faces[self.definition.cage.faces.length():]
    }
    for wall in walls {
      guard wall is [a, b, v, u] else { deny("extrusion wall is not a quad") }
      for pair in [(u, a), (v, b)] {
        pair_up(
          pairs,
          pair.0,
          pair.1,
          "extrusion rim has conflicting source identities",
        )
      }
    }
  }
  if pairs.is_empty() || pairs.length() > 256 {
    deny("surface extrusion needs 1..256 translated logical points")
  }
  let targets = Map([])
  for new, old in pairs {
    targets[new] = self.surface.vertices[old] +
      (next.logical.points[new] - self.logical.points[old])
  }
  targets
}

///|
/// Move the nine points of a divided cap so that its surface goes through `targets`. They are details of
/// the finest level: the cage below stays as it is, and the middle isn't a point to pick.
fn Form::solve_cap(
  self : Form,
  ids : Array[Int32],
  targets : Map[Int32, @values.Vec3],
) -> Unit raise FormError {
  let n = ids.length()
  if n != 9 || self.solve_cost(n) > 4.0e6 {
    deny("coarse extrusion cap exceeds its surface solve budget")
  }
  let cage = self.definition.cage
  let matrix = Array::makei(n, _ => Array::make(n, 0.0))
  for column, control in ids {
    let points = Array::make(cage.points.length(), @values.vec3_zero)
    points[control] = @values.vec3(1, 0, 0)
    let limit = { ..cage, points, }.refined(self.levels).limit_vertices()
    for row, id in ids {
      matrix[row][column] = limit[id].x
    }
  }
  let wanted = ids.map(id => targets[id] - self.surface.vertices[id])
  if !wanted.all(by => by.is_finite()) {
    deny("coarse extrusion cap target must be finite")
  }
  let by = solve_response(matrix, wanted)
  let points = cage.points.copy()
  for i, id in ids {
    points[id] += by[i]
  }
  self.adopt_hierarchy(
    self.hierarchy().with_evaluator({ ..cage, points, }),
    false,
  )
}
