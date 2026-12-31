// Which points of a refined Form may be smoothed, and in which level each finds its neighbours.
// Ported from `crates/feature-forms/src/smooth.rs`.

///|
/// Where the sharp edges at each point lead: for each rim edge and crease that ends there whether it
/// is a crease, and the first point of the finest cage along it.
fn branches(
  faces : Array[Array[Int32]],
  creases : Array[EdgeCrease],
  finer : Int32,
  first : (Int32, Int32) -> Int32,
) -> Map[Int32, Array[(Bool, Int32)]] {
  let out : Map[Int32, Array[(Bool, Int32)]] = Map([])
  let add = (crease : Bool, a : Int32, b : Int32) => {
    let branch = (crease, first(a, b))
    match out.get(a) {
      Some(at) => if !at.contains(branch) { at.push(branch) }
      None => out[a] = [branch]
    }
  }
  for k, at in edge_uses(faces) {
    if at.length() == 1 {
      let (a, b) = ends(k)
      add(false, a, b)
      add(false, b, a)
    }
  }
  // A crease loses sharpness with every level.
  for c in creases {
    let mut sharpness = c.sharpness
    for _ in 0..<finer {
      sharpness = decay_sharpness(sharpness)
    }
    if sharpness > 0.0 {
      add(true, c.a, c.b)
      add(true, c.b, c.a)
    }
  }
  out
}

///|
fn same_branches(a : Array[(Bool, Int32)]?, b : Array[(Bool, Int32)]?) -> Bool {
  let a = a.unwrap_or([])
  let b = b.unwrap_or([])
  a.length() == b.length() && a.all(x => b.contains(x))
}

///|
/// The faces of a level that lie under leaves, and along each of its edges the first point of the
/// finest cage.
fn Hierarchy::level_faces(
  self : Hierarchy,
  level : Int32,
) -> (Array[Array[Int32]], Map[(Int32, Int32), Int32]) raise FormError {
  let (cage, tags, _) = self.tags_at(level)
  let at = if level < self.depth { self.locations().at } else { Map([]) }
  let finer = 1 << @cmp.maximum(self.depth - level, 0)
  let toward = (from : (Int32, Int32), to : (Int32, Int32)) => {
    (
      (from.0 * (finer - 1) + to.0) / finer,
      (from.1 * (finer - 1) + to.1) / finer,
    )
  }
  let active : Map[Int32, Array[(Int32, Int32, Int32, Int32)]] = Map([])
  for leaf in self.leaves {
    if leaf.active {
      match active.get(leaf.root) {
        Some(at) => at.push(leaf.domain)
        None => active[leaf.root] = [leaf.domain]
      }
    }
  }
  let faces = []
  let first : Map[(Int32, Int32), Int32] = Map([])
  for i, face in cage.faces {
    let { root, uv, } = tags[i]
    let mut u = GRID
    let mut v = GRID
    let mut x = 0
    let mut y = 0
    for corner, a in face {
      let next = (corner + 1) % 4
      let b = face[next]
      let one = toward(uv[corner], uv[next])
      let other = toward(uv[next], uv[corner])
      if at.get(grid_key(root, one.0, one.1)) is Some(point) {
        first[(a, b)] = point
      }
      if at.get(grid_key(root, other.0, other.1)) is Some(point) {
        first[(b, a)] = point
      }
      u = @cmp.minimum(u, uv[corner].0)
      v = @cmp.minimum(v, uv[corner].1)
      x = @cmp.maximum(x, uv[corner].0)
      y = @cmp.maximum(y, uv[corner].1)
    }
    if active
      .get(root)
      .unwrap_or([])
      .any(domain => {
        let (a, b, c, d) = domain
        a < x && u < c && b < y && v < d
      }) {
      faces.push(face)
    }
  }
  (faces, first)
}

///|
/// As `Cage::smooth` for `cage`, its finest cage: a point finds its neighbours in the level it is
/// edited at, so that faces of other depths beside it don't pull it. It stays where that level
/// doesn't show the rims and creases that the Form shows, and at the corners of a collapsed side.
fn Hierarchy::smooth(
  self : Hierarchy,
  cage : Cage,
  points : Array[@values.Vec3],
  moving : Array[(Int32, Double)],
  mode : Smoothing,
  strength : Double,
  iterations : Int32,
) -> Array[(Int32, @values.Vec3)] raise FormError {
  let layout = self.layout()
  // The rim of an opening that is closed stays a rim: the new face follows it.
  for cap in self.quad_caps {
    layout.faces[cap.face] = []
  }
  let along = (a : Int32, b : Int32) => {
    match layout.path(a, b) {
      Some(path) if path.length() > 1 =>
        if a < b {
          path[1]
        } else {
          path[path.length() - 2]
        }
      _ => b
    }
  }
  let shown = branches(layout.faces, cage.edge_creases, 0, along)
  let pinned = (cage : Cage, id : Int32) => {
    cage.vertex_creases.any(c => c.vertex == id && c.sharpness > 0.0)
  }
  let levels = []
  for level in 0..<=self.depth {
    let wanted = moving.filter(m => self.control(m.0) == Some(level))
    if wanted.is_empty() {
      continue
    }
    let (faces, first) = self.level_faces(level)
    let own = if level < self.depth { self.evaluate_at(level) } else { cage }
    let here = branches(faces, own.edge_creases, self.depth - level, (a, b) => {
      first.get((a, b)).unwrap_or(b)
    })
    let creased = []
    for c in own.edge_creases {
      if c.sharpness > 0.0 {
        creased.push((c.a, c.b))
      }
    }
    levels.push({
      faces,
      creased,
      moving: wanted.filter(m => {
        !pinned(cage, m.0) &&
        !pinned(own, m.0) &&
        !(self.collapse is Some(site) && site.boundary.contains(m.0)) &&
        same_branches(here.get(m.0), shown.get(m.0))
      }),
    })
  }
  smooth_levels(points, levels, mode, strength, iterations)
}
