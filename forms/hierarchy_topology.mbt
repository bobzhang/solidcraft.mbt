// Faces of a refined cage deleted and joined; every point keeps its number. Ported from
// `crates/feature-forms/src/hierarchy/topology.rs`.

///|
/// Faces joined across these edges, which are no longer there.
fn Layout::dissolved(
  self : Layout,
  edges : Array[(Int32, Int32)],
) -> Layout raise FormError {
  if edges.is_empty() {
    return self
  }
  if edges.length() > MAX_LEAVES * 4 {
    refuse("dissolved seam budget exceeded")
  }
  let refused = (why : MergeRefusal) => {
    match why {
      Duplicate => "duplicate dissolved seam"
      NotInterior(_, _) => "dissolve requires interior logical edges"
      Branching(_) => "dissolved region has a branching boundary"
      Corners => "dissolved region requires one boundary within 256 corners"
      Open => "dissolved boundary is open"
      Hole => "dissolved region cannot contain holes"
    }
  }
  let merge = match Merge::across(self.faces, edges) {
    Ok(merge) => merge
    Err(why) => refuse(refused(why))
  }
  let faces = self.faces.copy()
  let into : Map[Int32, Int32] = Map([])
  for group in merge.groups {
    let boundary = match merge.boundary(group, 3, 256) {
      Ok(boundary) => boundary
      Err(why) => refuse(refused(why))
    }
    for id in group {
      into[id] = group[0]
      faces[id] = []
    }
    faces[group[0]] = boundary
  }
  let visible = edge_uses(faces)
  {
    faces,
    owners: self.owners.map(id => into.get(id).unwrap_or(id)),
    paths: self.paths.filter(p => visible.contains(p.0)),
  }
}

///|
pub fn Hierarchy::delete_faces(
  self : Hierarchy,
  selected : Array[Int32],
) -> Hierarchy raise FormError {
  if selected.iter().find_first(id => self.is_quad_cap_face(id)) is Some(cap) {
    if selected.length() != 1 {
      refuse("select only the quad cap face to delete it")
    }
    return self.retire_quad_cap(cap)
  }
  if self.has_trim_wall() && selected == [self.leaves.length()] {
    return { ..self, trim_wall: None, }
  }
  self.check_no_trim_wall()
  let layout = self.layout()
  let distinct = selected.copy()
  distinct.sort()
  distinct.dedup()
  if selected.is_empty() ||
    distinct.length() != selected.length() ||
    selected.any(id => {
      id < 0 || id >= layout.faces.length() || layout.faces[id].is_empty()
    }) {
    refuse("select existing logical faces to delete")
  }
  let raw = self.raw_layout()
  let leaves = self.leaves.copy()
  for cell, owner in layout.owners {
    if owner >= 0 && distinct.binary_search(owner) is Ok(_) {
      let id = raw.owners[cell]
      leaves[id] = { ..leaves[id], active: false, }
    }
  }
  if !leaves.any(leaf => leaf.active) {
    refuse("deleting every face would leave an empty Form")
  }
  let out = { ..self, leaves, }
  let uses = edge_uses(out.raw_layout().faces)
  {
    ..out,
    dissolved_edges: self.dissolved_edges.filter(e => {
      uses.get(key(e.0, e.1)) is Some([_, _])
    }),
  }.with_visible_controls()
}

///|
/// Take edges away from between two faces each without a change of shape.
pub fn Hierarchy::dissolve_edges(
  self : Hierarchy,
  edges : Array[(Int32, Int32)],
) -> Hierarchy raise FormError {
  self.check_no_trim_wall()
  let uses = edge_uses(self.layout().faces)
  if edges.is_empty() ||
    edges.any(e => !(uses.get(key(e.0, e.1)) is Some([_, _]))) {
    refuse("select interior logical edges to dissolve")
  }
  let all = self.dissolved_edges.map(e => key(e.0, e.1))
  for e in edges {
    all.push(key(e.0, e.1))
  }
  all.sort()
  all.dedup()
  { ..self, dissolved_edges: all.map(ends), }.with_visible_controls()
}

///|
/// Only points at corners of its faces can be picked.
fn Hierarchy::with_visible_controls(
  self : Hierarchy,
) -> Hierarchy raise FormError {
  let used : Map[Int32, Unit] = Map([])
  for face in self.layout().faces {
    for v in face {
      used[v] = ()
    }
  }
  { ..self, controls: self.controls.filter(c => used.contains(c.0)), }
}

///|
/// The finest cage as an ordinary one, without the cells that were deleted.
pub fn Hierarchy::materialize(self : Hierarchy) -> Edited raise FormError {
  self.check_no_trim_wall()
  if !self.detached_leaves.is_empty() || self.has_collapse() {
    refuse("Bridge cannot rebase a retained Unweld or Collapse source")
  }
  let cage = self.evaluate()
  let layout = self.layout()
  let faces = []
  for cell, owner in layout.owners {
    if owner >= 0 {
      faces.push(cage.faces[cell])
    }
  }
  { ..cage, faces, }.finish_edit()
}

///|
/// Of each active leaf the points at its corners.
pub fn Hierarchy::leaf_corners(
  self : Hierarchy,
) -> Array[Array[Int32]] raise FormError {
  let locations = self.locations()
  let out = []
  for leaf in self.leaves {
    let corners = []
    if leaf.active {
      for corner in leaf.corners() {
        corners.push(
          locations.find(
            leaf.root,
            corner.0,
            corner.1,
            "missing parametric leaf corner",
          ),
        )
      }
    }
    out.push(corners)
  }
  out
}
