// Tools for cages of four-sided faces: seams, openings, loops of edges and bridges. Ported from
// `crates/feature-forms/src/topology_tools.rs`.

///|
/// How an opening is closed.
#derive(Eq)
pub(all) enum FillMode {
  /// One face where it has four edges, else a star.
  Automatic
  /// One face, for four edges only.
  Single
  /// The fewest faces, without a new point.
  Minimal
  /// Faces round a new point in the middle.
  Star
}

///|
fn Cage::edit_budget(self : Cage) -> Unit raise FormError {
  if self.faces.length() > MAX_FACES || self.points.length() > MAX_POINTS {
    refuse("edited cage exceeds the editing budget")
  }
}

///|
/// Cut a closed cage in two along a seam; each part gets the seam's points.
pub fn Cage::split_seam(
  self : Cage,
  selected : Array[(Int32, Int32)],
) -> (Edited, Edited) raise FormError {
  self.validate()
  if self.faces.any(f => f.length() != 4) || !self.boundary_loops().is_empty() {
    refuse("Unweld requires a closed all-quad base cage")
  }
  let topology = self.topology()
  let seam : Map[Int32, Unit] = Map([])
  for e in selected {
    guard topology.edge(e.0, e.1) is Some(ei) &&
      topology.edges[ei].second >= 0 &&
      !seam.contains(ei) else {
      refuse("select distinct interior seam edges to unweld")
    }
    seam[ei] = ()
  }
  if seam.is_empty() {
    refuse("select distinct interior seam edges to unweld")
  }
  let beside = Array::makei(self.faces.length(), _ => [])
  for ei, e in topology.edges {
    if !seam.contains(ei) && e.second >= 0 {
      beside[e.first].push(e.second)
      beside[e.second].push(e.first)
    }
  }
  let region = Array::make(self.faces.length(), -1)
  let mut parts = 0
  for first in 0..<region.length() {
    if region[first] >= 0 {
      continue
    }
    if parts == 2 {
      refuse("the selected seam must separate exactly two face regions")
    }
    let pending = [first]
    while pending.pop() is Some(id) {
      if region[id] < 0 {
        region[id] = parts
        pending.append(beside[id])
      }
    }
    parts += 1
  }
  if parts != 2 {
    refuse("the selected seam does not separate the cage")
  }
  let part = (which : Int32) => {
    let faces = []
    for id, f in self.faces {
      if region[id] == which {
        faces.push(f)
      }
    }
    { ..self, faces, }.finish_edit()
  }
  let first = part(0)
  let second = part(1)
  for ei, e in topology.edges {
    if seam.contains(ei) && region[e.first] == region[e.second] {
      refuse("each selected seam edge must separate the two face regions")
    }
  }
  (first, second)
}

///|
/// The loop of free edges that has this edge.
fn Cage::opening(
  self : Cage,
  edge : (Int32, Int32),
) -> Array[Int32] raise FormError {
  let k = key(edge.0, edge.1)
  for ring in self.boundary_loops() {
    for i, a in ring {
      if key(a, ring[(i + 1) % ring.length()]) == k {
        return ring
      }
    }
  }
  refuse("select a free boundary edge on each Form")
}

///|
/// The loop started `by` places later.
fn turned(ring : Array[Int32], by : Int32) -> Array[Int32] {
  Array::makei(ring.length(), i => ring[(i + by) % ring.length()])
}

///|
/// Join two cages at openings of as many edges, whose points become one in the middle of each two.
pub fn Cage::weld_openings(
  self : Cage,
  other : Cage,
  first_edge : (Int32, Int32),
  second_edge : (Int32, Int32),
) -> Cage raise FormError {
  self.validate()
  other.validate()
  if self.faces.any(f => f.length() != 4) ||
    other.faces.any(f => f.length() != 4) {
    refuse("Weld requires all-quad base cages")
  }
  let a = self.opening(first_edge)
  let b = other.opening(second_edge)
  let n = b.length()
  if a.length() != n || n > 256 {
    refuse("Weld requires equal openings within256 controls")
  }
  b.rev_in_place()
  let mut best = 0
  let mut least = @double.infinity
  for offset in 0..<n {
    let mut score = 0.0
    for i, v in a {
      score += (self.points[v] - other.points[b[(i + offset) % n]]).len2()
    }
    if score < least {
      best = offset
      least = score
    }
  }
  let b = turned(b, best)
  let out = self.copy()
  let new_of = Array::make(other.points.length(), -1)
  for i, source in b {
    new_of[source] = a[i]
    out.points[a[i]] = (self.points[a[i]] + other.points[source]).scale(0.5)
  }
  for id, p in other.points {
    if new_of[id] < 0 {
      new_of[id] = out.points.length()
      out.points.push(p)
    }
  }
  let existing : Map[Array[Int32], Unit] = Map([])
  let corners = (f : Array[Int32]) => {
    let f = f.copy()
    f.sort()
    f
  }
  for f in self.faces {
    existing[corners(f)] = ()
  }
  for f in other.faces {
    let f = f.map(v => new_of[v])
    let set = corners(f)
    if existing.contains(set) {
      refuse("Weld would create faces with identical controls")
    }
    existing[set] = ()
    out.faces.push(f)
  }
  let edges : Map[Int64, Double] = Map([])
  for c in self.edge_creases {
    edges[key(c.a, c.b)] = c.sharpness
  }
  for c in other.edge_creases {
    sharpen(edges, key(new_of[c.a], new_of[c.b]), c.sharpness)
  }
  let points : Map[Int32, Double] = Map([])
  for c in self.vertex_creases {
    points[c.vertex] = c.sharpness
  }
  for c in other.vertex_creases {
    sharpen(points, new_of[c.vertex], c.sharpness)
  }
  out.edit_budget()
  {
    ..out,
    edge_creases: creases_of(edges),
    vertex_creases: corners_of(points),
  }.finish_edit().cage
}

///|
/// Both cages as one, not joined.
pub fn Cage::disjoint_union(self : Cage, other : Cage) -> Cage raise FormError {
  self.validate()
  other.validate()
  let out = self.copy()
  let n = self.points.length()
  out.points.append(other.points)
  for f in other.faces {
    out.faces.push(f.map(v => v + n))
  }
  for c in other.edge_creases {
    out.edge_creases.push({ a: c.a + n, b: c.b + n, sharpness: c.sharpness, })
  }
  for c in other.vertex_creases {
    out.vertex_creases.push({ vertex: c.vertex + n, sharpness: c.sharpness, })
  }
  out.edit_budget()
  out.finish_edit().cage
}

///|
/// Close the openings at these edges.
pub fn Cage::fill_boundaries(
  self : Cage,
  selected : Array[(Int32, Int32)],
  mode : FillMode,
) -> Edited raise FormError {
  let loops = self.boundary_loops()
  let free : Map[Int64, Int32] = Map([])
  for id, ring in loops {
    for i, a in ring {
      free[key(a, ring[(i + 1) % ring.length()])] = id
    }
  }
  let asked = Array::make(loops.length(), false)
  for e in selected {
    match free.get(key(e.0, e.1)) {
      Some(id) => asked[id] = true
      None => refuse("select free boundary edges to fill")
    }
  }
  if selected.is_empty() {
    refuse("select free boundary edges to fill")
  }
  let out = self.copy()
  for id, fill in loops {
    if !asked[id] {
      continue
    }
    let n = fill.length()
    if n < 4 || n % 2 != 0 || n > 256 {
      refuse("quad filling requires an even boundary within4..256 vertices")
    }
    fill.rev_in_place()
    if n == 4 && mode != Star {
      out.faces.push(fill)
      continue
    }
    match mode {
      Single => refuse("single-face filling requires four boundary edges")
      Minimal =>
        for i = 1; i < n - 2; i = i + 2 {
          out.faces.push([fill[0], fill[i], fill[i + 1], fill[i + 2]])
        }
      Automatic | Star => {
        let middle = out.points.length()
        out.points.push(centroid(fill.map(v => self.points[v])))
        for i = 0; i < n; i = i + 2 {
          out.faces.push([fill[i], fill[i + 1], fill[(i + 2) % n], middle])
        }
      }
    }
  }
  out.edit_budget()
  out.finish_edit()
}

///|
/// Take faces away and close what is left open with as few as possible.
pub fn Cage::erase_and_fill(
  self : Cage,
  selected : Array[Int32],
) -> Edited raise FormError {
  let topology = self.topology()
  let gone = self.selected_faces(selected)
  if selected.length() == self.faces.length() {
    refuse("erasing every face would leave an empty Form")
  }
  if topology.edges.any(e => e.second < 0 && gone[e.first]) {
    refuse("the erased region must stay clear of existing openings")
  }
  let rim = topology.edges.filter(e => {
    e.second >= 0 && gone[e.first] != gone[e.second]
  })
  if rim.is_empty() {
    refuse("the erased region must border retained faces")
  }
  let left = self.delete_faces(selected)
  let filled = left.cage.fill_boundaries(
    rim.map(e => (left.kept[e.a], left.kept[e.b])),
    Minimal,
  )
  // This only adds faces, so the points keep their numbers.
  { cage: filled.cage, kept: left.kept, }
}

///|
/// Cut a row of faces lengthwise, from the edge `seed` over to the edge opposite and on, a
/// `fraction` of the way from its lower point. Gives the new edges too. Points keep their numbers.
pub fn Cage::insert_edge_ring(
  self : Cage,
  seed : (Int32, Int32),
  fraction : Double,
) -> (Cage, Array[(Int32, Int32)]) raise FormError {
  let topology = self.topology()
  if !(fraction >= 1.0e-6 && fraction <= 1.0 - 1.0e-6) ||
    self.faces.any(f => f.length() != 4) {
    refuse("edge-ring insertion requires quads and an interior fraction")
  }
  guard topology.edge(seed.0, seed.1) is Some(start) else {
    refuse("select an existing control edge")
  }
  // The way each cut edge is gone along.
  let directions : Map[Int64, (Int32, Int32)] = Map([])
  let first = topology.edges[start]
  directions[key(first.a, first.b)] = (first.a, first.b)
  let pending = [(first.a, first.b)]
  let crossed : Map[Int32, Unit] = Map([])
  while pending.pop() is Some(at) {
    guard topology.edge(at.0, at.1) is Some(ei) else {
      refuse("missing ring edge")
    }
    for id in topology.edges[ei].sides() {
      crossed[id] = ()
      let f = self.faces[id]
      let mut k = 0
      while key(f[k], f[(k + 1) % 4]) != key(at.0, at.1) {
        k += 1
      }
      let next = if at == (f[k], f[(k + 1) % 4]) {
        (f[(k + 3) % 4], f[(k + 2) % 4])
      } else {
        (f[(k + 2) % 4], f[(k + 3) % 4])
      }
      match directions.get(key(next.0, next.1)) {
        Some(before) =>
          if before != next {
            refuse("the ring reverses its parameter direction")
          }
        None => {
          directions[key(next.0, next.1)] = next
          pending.push(next)
        }
      }
    }
  }
  if self.points.length() + directions.length() > MAX_POINTS ||
    self.faces.length() + crossed.length() > MAX_FACES {
    refuse("edge-ring insertion exceeds the editing budget")
  }
  let out = self.copy()
  let corners = Array::make(self.points.length(), 0.0)
  for c in self.vertex_creases {
    corners[c.vertex] = c.sharpness
  }
  let inserted : Map[Int64, Int32] = Map([])
  for k in sorted_keys(directions) {
    guard directions.get(k) is Some((a, b)) else { continue }
    let id = out.points.length()
    inserted[k] = id
    out.points.push(self.points[a].lerp(self.points[b], fraction))
    let sharpness = corners[a] * (1.0 - fraction) + corners[b] * fraction
    if sharpness > 0.0 {
      out.vertex_creases.push({ vertex: id, sharpness, })
    }
  }
  out.faces.clear()
  let seams = []
  for f in self.faces {
    let cuts = []
    for k in 0..<4 {
      if inserted.get(key(f[k], f[(k + 1) % 4])) is Some(id) {
        cuts.push((k, id))
      }
    }
    match cuts {
      [] => out.faces.push(f.copy())
      [(k, p), (opposite, q)] if opposite == k + 2 => {
        out.faces.push([f[k], p, q, f[(k + 3) % 4]])
        out.faces.push([p, f[(k + 1) % 4], f[(k + 2) % 4], q])
        seams.push(if p < q { (p, q) } else { (q, p) })
      }
      _ => refuse("the ring crosses one face more than once")
    }
  }
  out.edge_creases.clear()
  for c in self.edge_creases {
    match inserted.get(key(c.a, c.b)) {
      Some(b) =>
        for a in [c.a, c.b] {
          out.edge_creases.push({ a, b, sharpness: c.sharpness, })
        }
      None => out.edge_creases.push(c)
    }
  }
  out.edit_budget()
  (out.finish_edit().cage, seams)
}

///|
/// Faces between the openings at two points. With `unequal` they may have different numbers of
/// edges, together an even one.
pub fn Cage::bridge(
  self : Cage,
  first : Int32,
  second : Int32,
  unequal~ : Bool = false,
) -> Cage raise FormError {
  let loops = self.boundary_loops()
  guard loops.search_by(l => l.contains(first)) is Some(one) else {
    refuse("pick the first boundary")
  }
  guard loops.search_by(l => l.contains(second)) is Some(two) else {
    refuse("pick the second boundary")
  }
  let a = loops[one]
  let b = loops[two]
  let m = a.length()
  let n = b.length()
  if one == two ||
    m > 256 ||
    n > 256 ||
    (!unequal && m != n) ||
    (m + n) % 2 != 0 {
    refuse("bridge requires separate compatible boundaries within256 controls")
  }
  b.rev_in_place()
  let mut best = 0
  let mut least = @double.infinity
  for shift in 0..<n {
    let mut score = 0.0
    for i, v in a {
      score += self.points[v].dist(self.points[b[(i * n / m + shift) % n]])
    }
    if score < least {
      best = shift
      least = score
    }
  }
  let b = turned(b, best)
  let out = self.copy()
  let mut i = 0
  let mut j = 0
  while i < m || j < n {
    let from_i = i
    let from_j = j
    // Two steps, each on the loop that is behind.
    let on_a = Array::makei(2, _ => {
      let on = i < m && (j == n || (i + 1) * n <= (j + 1) * m)
      if on {
        i += 1
      } else {
        j += 1
      }
      on
    })
    out.faces.push(
      match on_a {
        [true, true] =>
          [a[i % m], a[(from_i + 1) % m], a[from_i % m], b[from_j % n]]
        [false, false] =>
          [a[from_i % m], b[from_j % n], b[(from_j + 1) % n], b[j % n]]
        _ => [a[i % m], a[from_i % m], b[from_j % n], b[j % n]]
      },
    )
  }
  out.edit_budget()
  out.finish_edit().cage
}
