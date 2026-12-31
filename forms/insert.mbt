// New loops and new points on edges. On a refined Form the new points are put on the patches that
// the Form is finished with. Ported from `crates/engine/src/forms_prototype.rs`,
// `forms_prototype/topology.rs` and `crates/doc/src/forms/edge_curve.rs`.

///|
/// A place on an edge: how far along it, 0 to 1.
type EdgePlace = ((Int32, Int32), Double)

///|
/// A place given from the first point of its edge, as seen from the lower one.
fn from_lower(at : EdgePlace) -> EdgePlace {
  let (edge, fraction) = at
  if edge.0 <= edge.1 {
    at
  } else {
    ((edge.1, edge.0), 1.0 - fraction)
  }
}

///|
/// How far two fractions may differ that stand for one place.
const SAME_PLACE : Double = 8.881784197001252e-16

///|
/// Cut a ring of edges across the faces beside `edge`, at `fraction` of it from its first point; on
/// a Form without refinements, from its lower point. Gives the new edges.
///
/// On a refined Form the ring's points are put on the patches that fit it within `tolerance`. Where
/// its faces are divided to different depths the ring has to follow their grid.
pub fn Form::insert_loop(
  self : Form,
  edge : (Int32, Int32),
  fraction : Double,
  tolerance~ : Double = 0.01,
) -> Array[(Int32, Int32)] raise FormError {
  let { cage, symmetry, hierarchy, .. } = self.definition
  guard hierarchy is Some(hierarchy) else {
    let (cut, seams) = match symmetry {
      Some(s) => cage.insert_mirrored_edge_ring(edge, fraction, s)
      None => cage.insert_edge_ring(edge, fraction)
    }
    self.replace_cage(cut, None)
    return seams.map(s => ends(key(s.0, s.1)))
  }
  let places = self.trace_loop(hierarchy, edge, fraction)
  if symmetry is Some(symmetry) &&
    edge.0 >= 0 &&
    edge.0 < symmetry.partners.length() &&
    symmetry.partners[edge.0] == edge.1 &&
    (fraction - 0.5).abs() > SAME_PLACE {
    deny(
      "this edge crosses the mirror plane, so on a refined Form a loop can only cut it in the middle",
    )
  }
  match places {
    Some(places) => self.insert_regular_loop(places, tolerance)
    None =>
      self.insert_aligned_loop(tolerance, image => {
        let (a, b) = edge
        hierarchy.aligned_loop((image(a), image(b)), fraction)
      })
  }
  self.new_loop(hierarchy)
}

///|
/// Cut a ring of edges through the middle of a face of a refined Form, across its u (`axis` 0) or
/// its v (1). Gives the new edges.
pub fn Form::insert_loop_across(
  self : Form,
  face : Int32,
  axis : Int32,
  tolerance~ : Double = 0.01,
) -> Array[(Int32, Int32)] raise FormError {
  if axis != 0 && axis != 1 {
    deny("insert axis must be U or V")
  }
  guard self.definition.hierarchy is Some(hierarchy) else {
    deny("a face/axis loop requires a Form hierarchy")
  }
  guard hierarchy.sided_leaves().iter().find_first(leaf => leaf.id == face)
    is Some(leaf) else {
    deny("select an active rectangular logical face")
  }
  let (low, high) = reach_of(leaf.domain, axis)
  if high - low < 2 || (high - low) % 2 != 0 {
    deny("the requested midpoint is outside the aligned dyadic depth budget")
  }
  if leaf.sides.all(side => side.length() == 1) &&
    self.trace_loop(hierarchy, leaf.sides[axis][0].edge, 0.5) is Some(places) {
    self.insert_regular_loop(places, tolerance)
    return self.new_loop(hierarchy)
  }
  self.insert_aligned_loop(tolerance, image => {
    let corners = hierarchy.leaf_corners()
    guard corners[face] is [a, b, _, d] else {
      deny("missing source leaf corners")
    }
    let side = if axis == 0 { b } else { d }
    let reflected = key(image(a), image(side))
    if reflected == key(a, side) {
      return hierarchy.aligned_loop_from_leaf(face, axis)
    }
    let copies = self.with_images([face])
    let copy = copies.iter().find_first(id => id != face).unwrap_or(face)
    guard corners[copy] is [a, b, c, d] else {
      deny("missing mirrored leaf corners")
    }
    let axis = if reflected == key(a, b) || reflected == key(c, d) {
      0
    } else if reflected == key(b, c) || reflected == key(d, a) {
      1
    } else {
      deny("the reflected loop axis leaves its mirrored parameter side")
    }
    hierarchy.aligned_loop_from_leaf(copy, axis)
  })
  self.new_loop(hierarchy)
}

///|
/// Join two to 32 places on edges, each with the next across one face, by new edges. A place is how
/// far from the lower point of its edge, whichever way that is given. The points are put on the patches that fit the Form within `tolerance`. A Form that was not refined in places is
/// so afterwards.
pub fn Form::insert_points(
  self : Form,
  places : Array[((Int32, Int32), Double)],
  tolerance~ : Double = 0.01,
) -> Unit raise FormError {
  if self.definition.symmetry is Some(_) ||
    places.length() < 2 ||
    places.length() > 32 {
    deny("Insert Point needs 2..32 edge positions with symmetry off")
  }
  self.insert_chains([places], tolerance, false)
}

///|
/// The places where a loop through a place cuts the edges, from one end to the other or round, where
/// every face that it crosses has four sides with one edge each. `None` where a neighbour is finer.
fn Form::trace_loop(
  self : Form,
  hierarchy : Hierarchy,
  edge : (Int32, Int32),
  fraction : Double,
) -> Array[EdgePlace]? raise FormError {
  if !(fraction >= 1.0e-6 && fraction <= 1.0 - 1.0e-6) || edge.0 == edge.1 {
    deny("insert positions must be inside a nondegenerate logical edge")
  }
  if hierarchy.has_trim_wall() || !hierarchy.dissolved_edges.is_empty() {
    deny("remove the trim wall or dissolved logical regions before Insert Loop")
  }
  let faces = self.logical.faces
  let beside : Map[Int64, Array[Int32]] = Map([])
  for id, face in faces {
    for i, a in face {
      let k = key(a, face[(i + 1) % face.length()])
      match beside.get(k) {
        Some(l) => {
          l.push(id)
          if l.length() > 2 {
            deny("Insert Loop requires manifold logical edges")
          }
        }
        None => beside[k] = [id]
      }
    }
  }
  let seed = key(edge.0, edge.1)
  guard beside.get(seed) is Some(sides) else {
    deny("select a source logical edge")
  }
  let crossed : Set[Int32] = Set([])
  let directions : Map[Int64, (Int32, Int32)] = Map([])
  directions[seed] = edge
  // Goes on from the seed through a face until there is none, or the seed again.
  let walk = (first : Int32) => {
    let out = []
    let mut current = edge
    let mut at = first
    while true {
      if crossed.contains(at) {
        deny("Insert Loop cannot cross the same logical face twice")
      }
      crossed.insert(at)
      let face = faces[at]
      if face.length() != 4 {
        return None
      }
      let mut side = 0
      while key(face[side], face[(side + 1) % 4]) != key(current.0, current.1) {
        side += 1
      }
      let corner = i => face[(side + i) % 4]
      let next = if current == (corner(0), corner(1)) {
        (corner(3), corner(2))
      } else {
        (corner(2), corner(3))
      }
      let k = key(next.0, next.1)
      if directions.get(k) is Some(previous) {
        if k != seed || previous != next {
          deny(
            "Insert Loop repeats an edge or reverses its parameter direction",
          )
        }
        out.push(from_lower((next, fraction)))
        return Some((out, true))
      }
      if directions.length() >= 256 {
        deny("Insert Loop exceeds 256 unique source edge positions")
      }
      directions[k] = next
      out.push(from_lower((next, fraction)))
      match beside[k].filter(id => id != at) {
        [] => return Some((out, false))
        [other, ..] => at = other
      }
      current = next
    }
    None
  }
  guard walk(sides[0]) is Some((first, closed)) else { return None }
  let start = from_lower((edge, fraction))
  if closed {
    return Some([start, ..first])
  }
  let out = first.rev()
  out.push(start)
  if sides is [_, second] {
    guard walk(second) is Some((second, closed)) else { return None }
    if closed {
      deny("Insert Loop has inconsistent boundary continuation")
    }
    out.append(second)
  }
  Some(out)
}

///|
fn only_mirrored(symmetry : Symmetry) -> Unit raise FormError {
  if symmetry.circular is Some(_) {
    deny(
      "Insert Loop on a refined Form supports mirror symmetry only; turn circular symmetry off first",
    )
  }
}

///|
/// Insert a loop that crosses whole faces only, and its image.
fn Form::insert_regular_loop(
  self : Form,
  places : Array[EdgePlace],
  tolerance : Double,
) -> Unit raise FormError {
  let chains = [places]
  if self.definition.symmetry is Some(symmetry) {
    only_mirrored(symmetry)
    chains.push(
      places.map(at => {
        let (edge, fraction) = at
        from_lower(((symmetry.image(edge.0), symmetry.image(edge.1)), fraction))
      }),
    )
  }
  self.insert_chains(chains, tolerance, true)
}

///|
/// Divide the faces between the places of each chain, and put the new points where the places are on
/// the Form's patches.
fn Form::insert_chains(
  self : Form,
  chains : Array[Array[EdgePlace]],
  tolerance : Double,
  loops : Bool,
) -> Unit raise FormError {
  if chains.any(c => c.length() < 2 || c.length() > 257) {
    deny("Insert Loop needs one or two bounded source strips")
  }
  let places = chains.flatten()
  if loops {
    let wanted : Map[(Int32, Int32), Double] = Map([])
    for at in places {
      let (edge, fraction) = from_lower(at)
      if wanted.get(edge) is Some(other) &&
        (other - fraction).abs() > SAME_PLACE {
        deny(
          "mirrored Insert Loop requests different stations on the same source edge",
        )
      }
      wanted[edge] = fraction
    }
    if wanted.length() < 2 || wanted.length() > 256 {
      deny(
        "Insert Loop needs 2..256 unique source edge positions across both mirror strips",
      )
    }
  }
  if self.definition.cage.faces.any(f => f.length() != 4) {
    deny("Insert Point requires a quad source cage")
  }
  if !places.all(at => at.1 >= 1.0e-6 && at.1 <= 1.0 - 1.0e-6) {
    deny("insert positions must be inside their edges")
  }
  let targets = self.definition.edge_points(tolerance, places)
  let before = self.hierarchy()
  let (after, inserted) = before.with_chains(chains)
  if loops &&
    inserted.any(v => before.control(v) is Some(_) || after.control(v) is None) {
    deny(
      "Insert Loop must expose new controls without moving an existing authored control",
    )
  }
  let positions : Map[Int32, @values.Vec3] = Map([])
  for i, vertex in inserted {
    if positions.get(vertex) is Some(other) && other.dist(targets[i]) > 1.0e-8 {
      deny("Insert Point chain has incompatible shared endpoints")
    }
    positions[vertex] = targets[i]
  }
  let next = self.copy()
  next.adopt_hierarchy(after, false)
  let stations = places.mapi((i, at) => (at, inserted[i], targets[i]))
  next.check_mirrored(self.definition, stations, tolerance)
  let ids = positions.keys().to_array()
  ids.sort()
  next.set_surface_points(ids, ids.map(id => positions[id]), checkpoint=false)
  let now = next.surface_points()
  for i, vertex in inserted {
    if now[vertex].dist(targets[i]) > @cmp.maximum(tolerance, 1.0e-8) {
      deny("Match could not retain the inserted point within the CAD tolerance")
    }
  }
  next.check_mirrored(self.definition, stations, tolerance)
  self.take(next)
}

///|
/// Become an edited copy of this Form, as one step.
fn Form::take(self : Form, next : Form) -> Unit raise FormError {
  let { cage, symmetry, hierarchy, .. } = next.definition
  self.kept_frozen(cage, symmetry, None, hierarchy?) |> ignore
  self.checkpoint()
  self.definition = next.definition
  self.levels = next.levels
  self.surface = next.surface
  self.logical = next.logical
  self.drag = None
  self.changed()
}

///|
/// The points put in by a loop have the images that were planned, and those lie where the plane
/// carries them.
fn Form::check_mirrored(
  self : Form,
  source : Definition,
  stations : Array[(EdgePlace, Int32, @values.Vec3)],
  tolerance : Double,
) -> Unit raise FormError {
  guard (source.symmetry, self.definition.symmetry) is (Some(old), Some(new)) else {
    return
  }
  for i, partner in old.partners {
    if new.partners[i] != partner {
      deny("Insert Loop changed an existing mirror partner identity")
    }
  }
  let on_edge : Map[Int64, Array[(Double, Int32, @values.Vec3)]] = Map([])
  for station in stations {
    let ((edge, fraction), vertex, target) = (
      from_lower(station.0),
      station.1,
      station.2,
    )
    let k = key(edge.0, edge.1)
    match on_edge.get(k) {
      Some(l) => l.push((fraction, vertex, target))
      None => on_edge[k] = [(fraction, vertex, target)]
    }
  }
  for station in stations {
    let ((a, b), fraction) = station.0
    let (edge, fraction) = from_lower(
      ((old.partners[a], old.partners[b]), fraction),
    )
    let reflected = source.placement.point(
      old.reflect(source.placement.local_point(station.2)),
    )
    let mut found = false
    for other in on_edge.get(key(edge.0, edge.1)).unwrap_or([]) {
      guard (other.0 - fraction).abs() <= SAME_PLACE else { continue }
      if other.1 != new.partners[station.1] {
        deny("inserted controls do not retain the planned mirror identities")
      }
      if reflected.dist(other.2) > @cmp.maximum(tolerance, 1.0e-8) {
        deny(
          "original CAD insertion targets are incompatible with the mirror plane",
        )
      }
      found = true
    }
    if !found {
      deny("missing mirrored insertion target")
    }
  }
  new.validate_reflection(self.definition.cage)
  same_layout(self.logical.faces, self.definition.hierarchy, new)
}

///|
/// The leaf between two opposite edges, and whether they cross its u (0) or its v (1).
fn Hierarchy::between(
  faces : Array[Array[Int32]],
  sided : Map[Int32, SidedLeaf],
  first : (Int32, Int32),
  second : (Int32, Int32),
) -> (Int32, Int32) raise FormError {
  let first = @cmp.minmax(first.0, first.1)
  let second = @cmp.minmax(second.0, second.1)
  let found = []
  for id, face in faces {
    let has = (edge : (Int32, Int32)) => {
      face.contains(edge.0) && face.contains(edge.1)
    }
    guard has(first) && has(second) && sided.get(id) is Some(leaf) else {
      continue
    }
    let side = (edge : (Int32, Int32)) => {
      leaf.sides.search_by(side => side.any(s => s.edge == edge))
    }
    if (side(first), side(second)) is (Some(a), Some(b)) && (a + 2) % 4 == b {
      found.push((id, a % 2))
    }
  }
  guard found is [only] else {
    refuse("Insert Point needs opposite edges of one unambiguous logical face")
  }
  only
}

///|
/// The leaves between the places of each chain cut in two, and the point that each place became.
fn Hierarchy::with_chains(
  self : Hierarchy,
  chains : Array[Array[EdgePlace]],
) -> (Hierarchy, Array[Int32]) raise FormError {
  let sided = Map::from_iter(self.sided_leaves().iter().map(l => (l.id, l)))
  let faces = self.layout().faces
  // Of each face its axis and the edges that are joined across it.
  let cut : Map[Int32, (Int32, Int64, Int64)] = Map([])
  let plans = []
  for places in chains {
    let plan : Array[(Int32, Int32)] = []
    for i in 1..<places.length() {
      let (first, second) = (places[i - 1].0, places[i].0)
      let (face, axis) = Hierarchy::between(faces, sided, first, second)
      if plan.any(p => p.0 == face) {
        deny("an Insert Point chain cannot cross the same logical face twice")
      }
      let (a, b) = @cmp.minmax(key(first.0, first.1), key(second.0, second.1))
      if cut.get(face) is Some(other) && other != (axis, a, b) {
        deny("mirrored Insert Loop strips overlap with different parent seams")
      }
      cut[face] = (axis, a, b)
      plan.push((face, axis))
    }
    plans.push(plan)
  }
  let mut refined = self
  let ids = cut.keys().to_array()
  ids.sort()
  for face in ids {
    refined = refined.subdivide(
      [face],
      if cut[face].0 == 0 {
        (2, 1)
      } else {
        (1, 2)
      },
    )
  }
  let locations = refined.locations()
  let beside : Map[Int64, Unit] = Map([])
  for path in refined.layout().paths {
    beside[path.0] = ()
  }
  let out = []
  for c, places in chains {
    let vertices = Array::make(places.length(), -1)
    for i, step in plans[c] {
      let (face, axis) = step
      let leaf = self.leaves[face]
      let (low, high) = reach_of(leaf.domain, axis)
      let (from, to) = reach_of(leaf.domain, 1 - axis)
      let end = (other : Int32) => {
        let (u, v) = on_axis(axis, (low + high) / 2, other)
        locations.find(leaf.root, u, v, "missing inserted endpoint")
      }
      let (a, b) = (end(from), end(to))
      let (p, q) = places[i].0
      let near = beside.contains(key(a, p)) || beside.contains(key(a, q))
      let pair = if near { [a, b] } else { [b, a] }
      for k, vertex in pair {
        if vertices[i + k] >= 0 && vertices[i + k] != vertex {
          deny("Insert Point chain has incompatible endpoint identities")
        }
        vertices[i + k] = vertex
      }
    }
    out.append(vertices)
  }
  (refined, out)
}

///|
/// Insert a loop that follows the grid of leaves of different depths, and its image. `trace` finds
/// its way with the points that it begins at, carried by the function given.
fn Form::insert_aligned_loop(
  self : Form,
  tolerance : Double,
  trace : ((Int32) -> Int32 raise FormError) -> AlignedLoop raise FormError,
) -> Unit raise FormError {
  let source = self.definition
  let before = self.hierarchy()
  let plans = [trace(id => id)]
  if source.symmetry is Some(symmetry) {
    only_mirrored(symmetry)
    plans.push(trace(id => symmetry.image(id)))
  }
  let cuts = plans.map(plan => plan.cuts).flatten()
  if cuts.is_empty() {
    return
  }
  let after = before.split_at(cuts)
  let points = plans.map(plan => plan.points).flatten()
  let inserted = after.loop_vertices(points)
  if Set::from_array(inserted).length() > 256 {
    deny("aligned Insert Loop exceeds 256 unique stations")
  }
  let paths = before.layout().paths
  let places : Array[EdgePlace] = []
  let vertices = []
  for i, point in points {
    let vertex = inserted[i]
    match point.existing {
      Some(id) =>
        // The patches on every edge that ends there have to agree.
        for path in paths {
          let (a, b) = ends(path.0)
          if a == id || b == id {
            places.push(((a, b), if a == id { 0.0 } else { 1.0 }))
            vertices.push(vertex)
          }
        }
      None => {
        if before.control(vertex) is Some(_) {
          deny("aligned Insert Loop changed its control birth provenance")
        }
        places.push((point.edge, point.fraction))
        vertices.push(vertex)
      }
    }
    if places.length() > 4096 {
      deny("aligned Insert Loop exceeds its exact restriction budget")
    }
  }
  let on_patches = source.edge_points(tolerance, places)
  let targets : Map[Int32, @values.Vec3] = Map([])
  for i, vertex in vertices {
    if targets.get(vertex) is Some(other) && other.dist(on_patches[i]) > 1.0e-7 {
      deny("original CAD restrictions disagree at a reused T-control")
    }
    targets[vertex] = on_patches[i]
  }
  let next = self.copy()
  next.adopt_hierarchy(after, false)
  let now = next.surface_points()
  for vertex, target in targets {
    if now[vertex].dist(target) > @cmp.maximum(tolerance, 1.0e-8) {
      deny(
        "aligned mixed-depth insertion needs an unsupported constrained CAD correction",
      )
    }
  }
  next.check_mirrored(
    source,
    places.mapi((i, at) => (at, vertices[i], on_patches[i])),
    tolerance,
  )
  self.take(next)
}

///|
/// The edges that a loop put in, seen from the leaves that it cut in two.
fn Form::new_loop(
  self : Form,
  before : Hierarchy,
) -> Array[(Int32, Int32)] raise FormError {
  let after = self.hierarchy()
  let sides = Map::from_iter(after.sided_leaves().iter().map(l => (l.id, l)))
  let seams : Map[Int64, Unit] = Map([])
  for id = before.leaves.length(); id + 1 < after.leaves.length(); id = id + 2 {
    let low = after.leaves[id].domain
    let high = after.leaves[id + 1].domain
    // Cut across u, their common side is u1 of the first; else v1.
    let side = if low.2 == high.0 { 1 } else { 2 }
    guard sides.get(id) is Some(leaf) else { continue }
    for segment in leaf.sides[side] {
      seams[key(segment.edge.0, segment.edge.1)] = ()
    }
  }
  sorted_keys(seams).map(k => ends(k))
}

///|
/// A piece of an edge on a face that patches were fitted for: where it runs in the face's
/// parameters, and which part of the edge it is.
priv struct EdgeChart {
  face : Int32
  uv : ((Double, Double), (Double, Double))
  range : (Double, Double)
}

///|
/// Where places, each given from the lower point of its edge, are on the patches that fit the Form
/// within `tolerance`, as it is placed.
fn Definition::edge_points(
  self : Definition,
  tolerance : Double,
  places : Array[EdgePlace],
) -> Array[@values.Vec3] raise FormError {
  let paths = []
  let (fit, charts) = match self.hierarchy {
    Some(hierarchy) => {
      let layout = hierarchy.layout()
      for at in places {
        guard layout.path(at.0.0, at.0.1) is Some(path) else {
          refuse("select a visible logical edge")
        }
        paths.push(path)
      }
      let owned = (i : Int32) => layout.owners[i] >= 0
      let roots = try {
        let fit = hierarchy.fit_root_patches(tolerance)
        hierarchy.cad_regions() |> ignore
        Some(fit)
      } catch {
        _ => None
      }
      match roots {
        Some(fit) =>
          (fit, self.cage.edge_charts(paths, owned, hierarchy.root_charts()))
        None =>
          (
            self.cage.fit_patches(tolerance),
            self.cage.edge_charts(paths, owned, i => (i, unit_corners)),
          )
      }
    }
    None => {
      for at in places {
        let (a, b) = @cmp.minmax(at.0.0, at.0.1)
        paths.push([a, b])
      }
      (
        self.cage.fit_patches(tolerance),
        self.cage.edge_charts(paths, _ => true, i => (i, unit_corners)),
      )
    }
  }
  let of_face : Map[Int32, Array[Int32]] = Map([])
  for i, chart in fit.charts {
    match of_face.get(chart.face) {
      Some(l) => l.push(i)
      None => of_face[chart.face] = [i]
    }
  }
  places.mapi((i, at) => {
    let (_, fraction) = at
    let mut point : @values.Vec3? = None
    for chart in charts[i] {
      for patch in of_face.get(chart.face).unwrap_or([]) {
        guard chart.on_patch(fit.charts[patch], fraction) is Some((u, v)) else {
          continue
        }
        let surface = fit.patches[patch]
        let ((u0, u1), (v0, v1)) = surface.domain()
        let next = surface.eval(
          u0 * (1.0 - u) + u1 * u,
          v0 * (1.0 - v) + v1 * v,
        ) catch {
          e => deny(e.to_string())
        }
        match point {
          Some(other) =>
            if other.dist(next) > 1.0e-7 {
              deny(
                "fitted source edge restrictions disagree at the requested parameter",
              )
            }
          None => point = Some(next)
        }
      }
    }
    guard point is Some(p) else {
      deny("source edge has no fitted curve at the requested parameter")
    }
    self.placement.point(p)
  })
}

///|
let unit_corners : Array[(Double, Double)] = [(0, 0), (1, 0), (1, 1), (0, 1)]

///|
/// Of each face of the finest cage the face of the base that it is a part of, and where its corners
/// are on that.
fn Hierarchy::root_charts(
  self : Hierarchy,
) -> ((Int32) -> (Int32, Array[(Double, Double)])) raise FormError {
  let (_, tags, _) = self.tags_at(self.depth)
  let scale = GRID.to_double()
  i => {
    let tag = tags[i]
    (
      tag.root,
      tag.uv.map(p => (p.0.to_double() / scale, p.1.to_double() / scale)),
    )
  }
}

///|
/// The pieces of each path on the faces beside it. `chart` says on which face patches were fitted
/// for a face of this cage, and where its corners are on that.
fn Cage::edge_charts(
  self : Cage,
  paths : Array[Array[Int32]],
  shown : (Int32) -> Bool,
  chart : (Int32) -> (Int32, Array[(Double, Double)]),
) -> Array[Array[EdgeChart]] raise FormError {
  let spans : Map[Int64, Array[(Int32, Int32)]] = Map([])
  for p, path in paths {
    for i in 1..<path.length() {
      let k = key(path[i - 1], path[i])
      match spans.get(k) {
        Some(l) => l.push((p, i - 1))
        None => spans[k] = [(p, i - 1)]
      }
    }
  }
  let out = Array::makei(paths.length(), _ => [])
  let covered = paths.map(path => Array::make(path.length() - 1, false))
  for f, face in self.faces {
    guard shown(f) else { continue }
    for side, a in face {
      let b = face[(side + 1) % face.length()]
      guard spans.get(key(a, b)) is Some(entries) else { continue }
      if face.length() != 4 {
        refuse("source edge charts require quad faces")
      }
      let (root, uv) = chart(f)
      let (from, to) = (uv[side], uv[(side + 1) % 4])
      for entry in entries {
        let (path, span) = entry
        let count = (paths[path].length() - 1).to_double()
        out[path].push({
          face: root,
          uv: if paths[path][span] == a {
            (from, to)
          } else {
            (to, from)
          },
          range: (span.to_double() / count, (span + 1).to_double() / count),
        })
        covered[path][span] = true
      }
    }
  }
  if !covered.all(c => c.all(on => on)) {
    refuse("logical edge is not on the visible source topology")
  }
  out
}

///|
/// Which part of this piece of the edge, 0 to 1, is on a patch.
fn EdgeChart::overlap(
  self : EdgeChart,
  patch : PatchChart,
) -> (Double, Double)? {
  let (p, q) = self.uv
  let mut low = 0.0
  let mut high = 1.0
  for axis in [(p.0, q.0, patch.u), (p.1, q.1, patch.v)] {
    let (from, to, (first, last)) = axis
    let delta = to - from
    if delta.abs() < 1.0e-15 {
      if from < first - 1.0e-12 || from > last + 1.0e-12 {
        return None
      }
    } else {
      let x = (first - from) / delta
      let y = (last - from) / delta
      low = @cmp.maximum(low, @cmp.minimum(x, y))
      high = @cmp.minimum(high, @cmp.maximum(x, y))
    }
  }
  if high - low <= 1.0e-14 {
    None
  } else {
    Some((low, high))
  }
}

///|
/// Where the part `t` of this piece of the edge is on a patch, 0 to 1 along both its directions.
fn EdgeChart::place(
  self : EdgeChart,
  patch : PatchChart,
  t : Double,
) -> (Double, Double) {
  let (p, q) = self.uv
  let place = (from : Double, to : Double, range : (Double, Double)) => {
    let at = if from == to { from } else { from * (1.0 - t) + to * t }
    ((at - range.0) / (range.1 - range.0)).clamp(min=0.0, max=1.0)
  }
  (place(p.0, q.0, patch.u), place(p.1, q.1, patch.v))
}

///|
/// Where `fraction` of the edge is on a patch, 0 to 1 along both its directions; `None` when this
/// piece of the edge on that patch doesn't reach it.
fn EdgeChart::on_patch(
  self : EdgeChart,
  patch : PatchChart,
  fraction : Double,
) -> (Double, Double)? {
  let (a, b) = self.range
  guard self.overlap(patch) is Some((low, high)) &&
    fraction >= a + (b - a) * low - 1.0e-12 &&
    fraction <= a + (b - a) * high + 1.0e-12 else {
    return None
  }
  let t = ((fraction - a) / (b - a)).clamp(min=0.0, max=1.0)
  Some(self.place(patch, t))
}
