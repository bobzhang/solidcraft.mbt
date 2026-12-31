// The patches of a Form that is refined in places: one for each face of its base cage, fitted to the
// surface with all its refinements, and the part of it that each logical face covers. Ported from
// `crates/feature-forms/src/hierarchy/fitting.rs`.

///|
/// The part of a base face's patch that a logical face covers.
#derive(Debug)
pub(all) struct Region {
  root : Int32
  /// The leaf that it is picked as.
  owner : Int32
  /// Its boundaries in the parameters of the patch; holes run clockwise.
  wires : Array[Array[(Double, Double)]]
}

///|
/// One patch for each face of the base cage, with its refinements. Refused where a part was pulled
/// out or a crease was set on a refined level: there the patches follow the finest cage.
pub fn Hierarchy::fit_root_patches(
  self : Hierarchy,
  tolerance : Double,
) -> Fit raise FormError {
  if !self.extrusions.is_empty() {
    refuse("extruded hierarchy requires evaluator patch fitting")
  }
  if self.has_local_sharpness() {
    refuse("local sharpness requires evaluator patch fitting")
  }
  is_fit_tolerance(tolerance)
  let last = Ref(@double.infinity)
  let exact = Array::make(self.base.faces.length(), None)
  let mut kept : Array[Array[@values.Vec3]]? = None
  for level in @cmp.maximum(self.depth, 2)..<=6 {
    let grids = match kept {
      Some(grids) => grids
      None => self.patch_grids(level)
    }
    // The finer grids of one level are the grids of the next.
    let fine = self.patch_grids(level + 1)
    if fit_roots(self.base.faces, grids, fine, level, tolerance, last, exact, [])
      is Some(fit) {
      return fit
    }
    kept = Some(fine)
  }
  refuse(
    "hierarchical root fit deviation \{micro(last.val)} mm exceeds \{micro(tolerance)} mm",
  )
}

///|
/// The surface points of every base face on a grid of 2^`level` steps.
fn Hierarchy::patch_grids(
  self : Hierarchy,
  level : Int32,
) -> Array[Array[@values.Vec3]] raise FormError {
  if level < self.depth {
    refuse("root sampling cannot discard hierarchical detail")
  }
  self.base.refined_budget(level, limit=7, budget=MAX_EVAL_FACES)
  let span = 1 << level
  let width = span + 1
  let (_, tags, _) = self.tags_at(self.depth)
  let places = []
  for tag in tags {
    for corner in tag.uv {
      places.push(corner.0 * span / GRID * width + corner.1 * span / GRID)
    }
  }
  sample_grids(
    self.evaluate(),
    tags.map(tag => tag.root),
    places,
    level - self.depth,
    width,
    self.base.faces.length(),
  )
}

///|
/// The part of a patch that each logical face covers, in the order of the leaves that they are
/// picked as. Their boundaries run along leaves only, and have a corner wherever a neighbour has one.
pub fn Hierarchy::cad_regions(
  self : Hierarchy,
) -> Array[Region] raise FormError {
  let raw = self.raw_layout()
  let logical = self.layout()
  // The leaf that each leaf is picked as.
  let owners = Array::make(self.leaves.length(), -1)
  for i, leaf in raw.owners {
    if leaf >= 0 && logical.owners[i] >= 0 {
      owners[leaf] = logical.owners[i]
    }
  }
  let uv : Map[Int64, (Double, Double)] = Map([])
  let root_key = (root : Int32, id : Int32) => {
    (root.to_int64() << 32) | id.to_int64()
  }
  for k, id in self.locations().at {
    let (root, u, v) = from_grid_key(k)
    uv[root_key(root, id)] = (
      u.to_double() / GRID.to_double(),
      v.to_double() / GRID.to_double(),
    )
  }
  let groups : Map[Int64, Map[Int64, Unit]] = Map([])
  for id, leaf in self.leaves {
    guard leaf.active else { continue }
    if owners[id] < 0 {
      refuse("missing CAD region owner")
    }
    let group = root_key(owners[id], leaf.root)
    let edges = match groups.get(group) {
      Some(edges) => edges
      None => {
        let edges = Map([])
        groups[group] = edges
        edges
      }
    }
    let face = raw.faces[id]
    for i, a in face {
      let b = face[(i + 1) % face.length()]
      if edges.contains(root_key(b, a)) {
        edges.remove(root_key(b, a))
      } else if edges.contains(root_key(a, b)) {
        refuse("duplicate CAD region boundary")
      } else {
        edges[root_key(a, b)] = ()
      }
    }
  }
  let keys = groups.keys().to_array()
  keys.sort()
  let regions = []
  for group in keys {
    let root = group.to_int()
    let owner = (group >> 32).to_int()
    let place = id => {
      match uv.get(root_key(root, id)) {
        Some(p) => p
        None => refuse("missing CAD boundary parameter")
      }
    }
    let edges = groups[group].keys().to_array()
    edges.sort()
    // The edges from each point, in order.
    let from : Map[Int32, Array[Int32]] = Map([])
    for e in edges {
      let a = (e >> 32).to_int()
      match from.get(a) {
        Some(l) => l.push(e.to_int())
        None => from[a] = [e.to_int()]
      }
    }
    let wires = []
    for e in edges {
      let start = (e >> 32).to_int()
      guard from.get(start) is Some([first, .. rest]) else { continue }
      from[start] = rest.to_owned()
      let wire = [place(start)]
      let mut at = first
      while at != start {
        if wire.length() > 1024 {
          refuse("CAD region boundary budget exceeded")
        }
        wire.push(place(at))
        guard from.get(at) is Some([next]) else {
          refuse("CAD region has an open or branching boundary")
        }
        from[at] = []
        at = next
      }
      wires.push(wire)
    }
    if wires.is_empty() {
      refuse("empty CAD region")
    }
    regions.push({ root, owner, wires, })
  }
  regions
}
