// Which point of a cage a symmetry carries onto which, read from its faces. One face and its image
// decide the images of the faces beside it, so one start decides a whole shell or carries it onto
// another one. Where the points are only chooses between the starts that the faces allow: a cage
// with one side pulled far out still pairs every point with its counterpart. Ported from
// `solidcore/crates/cad-geom/src/cage_symmetry/pairing.rs`.

///|
/// Faces of each shell tried as the image of a start, nearest first.
const IMAGES : Int32 = 8

///|
/// A point this close to the plane or the axis lies on it.
const ON_FIXED : Double = 1.0e-9

///|
/// Pairings are compared by how many points miss their partner by more than this.
const MISSED : Double = 0.01

///|
/// What one command may spend: faces looked at, corners visited and links undone.
const PAIR_WORK : Int32 = 200000000

///|
/// `a` modulo a positive `b`, never below 0.
fn wrapped(a : Double, b : Double) -> Double {
  let r = a % b
  if r < 0.0 {
    r + b
  } else {
    r
  }
}

///|
priv struct Pairing {
  /// Where each point is carried; itself for one that belongs on the plane or the axis.
  partners : Array[Int32]
  /// The points of the half that a mirror has on the side of its normal, by the faces.
  upper : Array[Bool]
  /// The points joined to each point by an edge, in order.
  neighbours : Array[Array[Int32]]
}

///|
/// Why no pairing was found.
priv enum Unpaired {
  /// The faces have no such symmetry.
  Layout
  /// They have a turn of as many steps, but the points don't lie round the axis that way.
  Places
  /// The limit was reached first.
  Work
}

///|
/// What is left to spend, -1 once a step didn't fit.
priv struct Work {
  mut left : Int32
}

///|
/// False when it doesn't fit.
fn Work::spend(self : Work, units : Int32) -> Bool {
  self.left = if self.left >= units { self.left - units } else { -1 }
  self.left >= 0
}

///|
/// Which item goes onto which, -1 for none. The log lets a trial be taken back.
priv struct Links {
  image : Array[Int32]
  source : Array[Int32]
  /// The links of a mirror run both ways.
  both_ways : Bool
  log : Array[(Int32, Int32)]
}

///|
fn Links::new(count : Int32, both_ways : Bool) -> Links {
  {
    image: Array::make(count, -1),
    source: Array::make(count, -1),
    both_ways,
    log: [],
  }
}

///|
fn Links::set(self : Links, from : Int32, to : Int32) -> Unit {
  self.image[from] = to
  self.source[to] = from
  self.log.push((from, to))
}

///|
/// Link `from` to `to`: whether that is new, `None` when one of them goes elsewhere.
fn Links::link(self : Links, from : Int32, to : Int32) -> Bool? {
  if self.image[from] == to {
    return Some(false)
  }
  if self.image[from] >= 0 || self.source[to] >= 0 {
    return None
  }
  self.set(from, to)
  if self.both_ways && from != to {
    self.set(to, from)
  }
  Some(true)
}

///|
fn Links::undo(self : Links) -> Unit {
  while self.log.pop() is Some((from, to)) {
    self.image[from] = -1
    self.source[to] = -1
  }
}

///|
/// A pairing of one shell that fits.
priv struct Trial {
  points : Array[(Int32, Int32)]
  faces : Array[(Int32, Int32)]
  missed : Int32
  miss : Double
  upper : Array[Int32]
  /// The halves meet beside the plane.
  aside : Bool
}

///|
/// The points round an axis: the angle and the distance of each, and the mean distance.
priv struct Around {
  places : Array[(Double, Double)]
  mean_distance : Double
}

///|
fn Around::new(cage : Cage, axis : @geom.CircularAxis) -> Around {
  let map = @geom.SymmetryMap::Circular(axis)
  let places = cage.points.map(p => (axis.angle(p), map.distance(p)))
  let mut total = 0.0
  for place in places {
    total += place.1
  }
  { places, mean_distance: total / places.length().to_double(), }
}

///|
priv struct Search {
  cage : Cage
  map : @geom.SymmetryMap
  mirror : Bool
  work : Work
  /// An edge in a direction to the face that has it so and the corner that it starts from.
  half_edges : Map[Int64, (Int32, Int32)]
  neighbours : Array[Array[Int32]]
  centres : Array[@values.Vec3]
  /// The shell of each face, and its centre from the middle of the shell.
  shell : Array[Int32]
  arm : Array[@values.Vec3]
  /// How many faces meet at each corner of a face, ascending. A symmetry keeps it.
  valences : Array[Array[Int32]]
  /// Each point after one step.
  carried : Array[@values.Vec3]
  /// Where the points lie round the axis of a turn, and round the one beside it through the middle
  /// of the cage.
  around : Array[Around]
  points : Links
  faces : Links
  /// Of the trial at hand.
  mut missed : Int32
  mut miss : Double
  /// A trial of the shell at hand was a turn of the faces, but not round the axis.
  mut elsewhere : Bool
}

///|
fn directed(a : Int32, b : Int32) -> Int64 {
  (a.to_int64() << 32) | b.to_int64()
}

///|
fn Search::new(cage : Cage, map : @geom.SymmetryMap, work : Work) -> Search {
  let n = cage.points.length()
  let half_edges = Map([])
  let neighbours = Array::makei(n, _ => [])
  let valence = Array::make(n, 0)
  for id, f in cage.faces {
    for at, a in f {
      let b = f[(at + 1) % f.length()]
      half_edges[directed(a, b)] = (id, at)
      neighbours[a].push(b)
      neighbours[b].push(a)
      valence[a] += 1
    }
  }
  for joined in neighbours {
    joined.sort()
    joined.dedup()
  }
  let mirror = map is Mirror(_)
  let around = match map {
    Mirror(_) => []
    Circular(axis) =>
      [
        Around::new(cage, axis),
        Around::new(cage, axis.at(centroid(cage.points))),
      ]
  }
  {
    cage,
    map,
    mirror,
    work,
    half_edges,
    neighbours,
    centres: cage.faces.map(f => centroid(f.map(v => cage.points[v]))),
    shell: Array::make(cage.faces.length(), 0),
    arm: Array::make(cage.faces.length(), @values.vec3(0, 0, 0)),
    valences: cage.faces.map(f => sorted_corners(f.map(v => valence[v]))),
    carried: cage.points.map(p => map.point(p, 1)),
    around,
    points: Links::new(n, mirror),
    faces: Links::new(cage.faces.length(), mirror),
    missed: 0,
    miss: 0.0,
    elsewhere: false,
  }
}

///|
/// Pair the points of a valid cage, shell by shell. Of the pairings that the faces allow the one
/// with the fewest points that miss their partner wins, then the one with the smallest miss in
/// all. When the halves of that one meet beside the plane, the cage is mirrored about another
/// plane and not about this one.
fn pair(
  cage : Cage,
  map : @geom.SymmetryMap,
  work : Work,
) -> Result[Pairing, Unpaired] {
  let search = Search::new(cage, map, work)
  let upper = Array::make(cage.points.length(), false)
  let shells = search.shells()
  for id, shell in shells {
    let middle = centroid(shell.map(f => search.centres[f]))
    for f in shell {
      search.shell[f] = id
      search.arm[f] = search.centres[f] - middle
    }
  }
  for shell in shells {
    // A mirror that carries one shell onto another has decided both.
    if search.faces.image[shell[0]] >= 0 {
      continue
    }
    let best = search.best(shell)
    if search.work.left < 0 {
      return Err(Work)
    }
    match best {
      Some(best) if !best.aside => {
        for v in best.upper {
          upper[v] = true
        }
        search.points.keep(best.points)
        search.faces.keep(best.faces)
      }
      _ => return Err(if search.elsewhere { Places } else { Layout })
    }
  }
  let partners = search.points.image
  if partners.any(v => v < 0) {
    return Err(Layout)
  }
  Ok({ partners, upper, neighbours: search.neighbours, })
}

///|
fn Links::keep(self : Links, links : Array[(Int32, Int32)]) -> Unit {
  for link in links {
    self.set(link.0, link.1)
  }
  self.log.clear()
}

///|
/// The faces joined through edges, shell by shell.
fn Search::shells(self : Search) -> Array[Array[Int32]] {
  let faces = self.cage.faces
  let seen = Array::make(faces.length(), false)
  let out = []
  for first in 0..<faces.length() {
    if seen[first] {
      continue
    }
    let shell = []
    let open = [first]
    while open.pop() is Some(id) {
      if seen[id] {
        continue
      }
      seen[id] = true
      shell.push(id)
      let f = faces[id]
      for i, a in f {
        if self.half_edges.get(directed(f[(i + 1) % f.length()], a))
          is Some((twin, _)) {
          open.push(twin)
        }
      }
    }
    out.push(shell)
  }
  out
}

///|
/// Whether a shell can be its own image: for a mirror it has points on both sides.
fn Search::astride(self : Search, shell : Array[Int32]) -> Bool {
  guard self.map is Mirror(plane) else { return true }
  let mut above = false
  let mut below = false
  for id in shell {
    for v in self.cage.faces[id] {
      let h = plane.height(self.cage.points[v])
      above = above || h > ON_FIXED
      below = below || h < -ON_FIXED
    }
  }
  above && below
}

///|
/// By the first number that differs.
fn before(a : Array[Int32], b : Array[Int32]) -> Bool {
  for i in 0..<@cmp.minimum(a.length(), b.length()) {
    if a[i] != b[i] {
      return a[i] < b[i]
    }
  }
  a.length() < b.length()
}

///|
/// The faces by a distance, the lowest of equals first.
fn by_distance(
  faces : Array[Int32],
  distance : (Int32) -> Double,
) -> Array[Int32] {
  let sorted = faces.map(f => (distance(f), f))
  sorted.sort()
  sorted.map(s => s.1)
}

///|
/// The best pairing of a shell. It starts from the faces with the rarest corners, which have the
/// fewest images: the one nearest the plane or the axis and the farthest one.
fn Search::best(self : Search, shell : Array[Int32]) -> Trial? {
  let alike : Map[Array[Int32], Array[Int32]] = Map([])
  for f in shell {
    let corners = self.valences[f]
    match alike.get(corners) {
      Some(faces) => faces.push(f)
      None => alike[corners] = [f]
    }
  }
  let mut corners = []
  let mut rarest = []
  for c, faces in alike {
    if rarest.is_empty() ||
      faces.length() < rarest.length() ||
      (faces.length() == rarest.length() && before(c, corners)) {
      corners = c
      rarest = faces
    }
  }
  let starts = by_distance(rarest, id => self.map.distance(self.centres[id]))
  let astride = self.astride(shell)
  let mut best : Trial? = None
  self.elsewhere = false
  for at, face in starts {
    if at > 0 && at + 1 < starts.length() {
      continue
    }
    guard self.images(face, corners) is Some(images) else { return None }
    for image in images {
      let own = self.shell[image] == self.shell[face]
      if own && !astride {
        continue
      }
      // Between two points of the shell a link of a mirror stands for both.
      let both = own && self.mirror
      for offset in 0..<corners.length() {
        let limit = match best {
          Some(b) => b.missed
          None => @int.MAX_VALUE
        }
        if self.grow(face, image, offset, both, limit) &&
          !(best is Some(b) &&
          (
            b.missed < self.missed ||
            (b.missed == self.missed && b.miss <= self.miss)
          )) {
          let upper = match self.map {
            Mirror(plane) => self.halves(plane)
            Circular(axis) =>
              match self.goes_around(axis) {
                Some(true) => Some([])
                Some(false) => {
                  self.elsewhere = true
                  None
                }
                None => None
              }
          }
          if upper is Some(upper) {
            best = Some({
              points: self.points.log.copy(),
              faces: self.faces.log.copy(),
              missed: self.missed,
              miss: self.miss,
              aside: self.aside(upper, !own),
              upper,
            })
          }
        }
        if !self.work.spend(self.points.log.length() + self.faces.log.length()) {
          return None
        }
        self.points.undo()
        self.faces.undo()
        self.missed = 0
        self.miss = 0.0
      }
    }
  }
  best
}

///|
/// Faces with the same corners that nothing goes to yet, first those that lie in their shell
/// where `face` is carried: a part that was moved as a whole keeps its place there.
fn Search::images(
  self : Search,
  face : Int32,
  corners : Array[Int32],
) -> Array[Int32]? {
  if !self.work.spend(self.centres.length()) {
    return None
  }
  let arm = self.map.vector(self.arm[face], 1)
  let open = []
  for id in 0..<self.centres.length() {
    if self.faces.source[id] < 0 && self.valences[id] == corners {
      open.push(id)
    }
  }
  let tried : Map[Int32, Int32] = Map([])
  let out = []
  for id in by_distance(open, id => self.arm[id].dist(arm)) {
    let shell = self.shell[id]
    let count = tried.get(shell).unwrap_or(0) + 1
    tried[shell] = count
    if count <= IMAGES {
      out.push(id)
    }
  }
  Some(out)
}

///|
/// Link everything that a start decides: `face` goes onto `image`, its corner `i` onto corner
/// `offset + i`, or `offset - i` for a mirror. False when the faces contradict it, when more than
/// `limit` points miss, or at the limit of the work.
fn Search::grow(
  self : Search,
  face : Int32,
  image : Int32,
  offset : Int32,
  both : Bool,
  limit : Int32,
) -> Bool {
  let faces = self.cage.faces
  let open = [(face, image, offset)]
  let mut next = 0
  while next < open.length() {
    let (face, image, offset) = open[next]
    next += 1
    match self.faces.link(face, image) {
      None => return false
      Some(false) => continue
      Some(true) => ()
    }
    let corners = faces[face]
    let onto = faces[image]
    let n = corners.length()
    if onto.length() != n || !self.work.spend(2 * n) {
      return false
    }
    for i, from in corners {
      let at = if self.mirror { offset + n - i } else { offset + i }
      if !self.assign(from, onto[at % n], both, limit) {
        return false
      }
    }
    for i, a in corners {
      let b = corners[(i + 1) % n]
      let a_image = self.points.image[a]
      let b_image = self.points.image[b]
      let across = if self.mirror {
        directed(a_image, b_image)
      } else {
        directed(b_image, a_image)
      }
      match (self.half_edges.get(directed(b, a)), self.half_edges.get(across)) {
        (Some((face, at_b)), Some((image, at))) => {
          // The corner `at_b` goes onto `at`, or onto the end of that edge for a mirror.
          let offset = if self.mirror {
            at + 1 + at_b
          } else {
            at + faces[face].length() - at_b
          }
          open.push((face, image, offset))
        }
        (None, None) => ()
        _ => return false
      }
    }
  }
  true
}

///|
fn Search::assign(
  self : Search,
  from : Int32,
  to : Int32,
  both : Bool,
  limit : Int32,
) -> Bool {
  match self.points.link(from, to) {
    None => return false
    Some(false) => return true
    Some(true) => ()
  }
  let count = if both && from != to { 2 } else { 1 }
  let miss = self.carried[from].dist(self.cage.points[to])
  self.miss += miss * count.to_double()
  if miss > MISSED {
    self.missed += count
  }
  self.missed <= limit
}

///|
/// The upper one of two in the middle.
fn median(values : Array[Double]) -> Double {
  let values = values.copy()
  values.sort()
  values[values.length() / 2]
}

///|
/// The half of the points of a trial on the side of the normal. A mirror splits a cage along the
/// points and edges that it carries onto themselves; `None` when they don't split it, or when the
/// halves lie beside each other along the plane instead of on either side of it.
fn Search::halves(self : Search, plane : @geom.MirrorPlane) -> Array[Int32]? {
  let height = (v : Int32) => plane.height(self.cage.points[v])
  let image = self.points.image
  let first : Map[Int32, Bool] = Map([])
  let upper = []
  let lower = []
  for link in self.points.log {
    let (start, onto) = link
    if start == onto || first.contains(start) {
      continue
    }
    let half = [start]
    let images = [onto]
    first[start] = true
    first[onto] = false
    let mut next = 0
    while next < half.length() {
      let v = half[next]
      next += 1
      for w in self.neighbours[v] {
        let to = image[w]
        if to < 0 {
          return None
        }
        if to == w || to == v {
          continue
        }
        match first.get(w) {
          Some(true) => ()
          Some(false) => return None
          None => {
            first[w] = true
            first[to] = false
            half.push(w)
            images.push(to)
          }
        }
      }
    }
    let mut above = 0
    for i, v in half {
      let a = height(v)
      let b = height(images[i])
      if a > b {
        above += 1
      } else if a < b {
        above -= 1
      }
    }
    if above < 0 {
      upper.append(images)
      lower.append(half)
    } else {
      upper.append(half)
      lower.append(images)
    }
  }
  if upper.is_empty() {
    return None
  }
  // Each half starts at the plane, so most of it lies closer to its median distance than the
  // medians lie to each other.
  let above = upper.map(height)
  let below = lower.map(v => -height(v))
  let a = median(above)
  let b = median(below)
  let depths = above.map(d => (d - a).abs())
  depths.append(below.map(d => (d - b).abs()))
  if a + b > median(depths) {
    Some(upper)
  } else {
    None
  }
}

///|
/// Whether the halves of the trial meet beside the plane. They meet where a point is joined to its
/// partner or to a point that is its own partner; two separate shells (`apart`) meet nowhere, so
/// all their points count. When of those points the upper half has one above the plane and the
/// lower half none below it, or the other way round, the pairing would move one half instead of
/// mirroring it.
fn Search::aside(self : Search, upper : Array[Int32], apart : Bool) -> Bool {
  guard self.map is Mirror(plane) else { return false }
  let image = self.points.image
  let mut above = false
  let mut below = false
  for v in upper {
    if apart || self.neighbours[v].any(w => w == image[v] || image[w] == w) {
      above = above || plane.height(self.cage.points[v]) > ON_FIXED
      below = below || plane.height(self.cage.points[image[v]]) < -ON_FIXED
    }
  }
  above != below
}

///|
/// Whether the trial turns the points round the axis: each group of copies closes after one or all
/// steps, or may still do so, and most of them go round once, a sector at a time. The faces have
/// other turns: a cube's about its diagonal, a tube's round its own section. `None` when the trial
/// is no turn of the faces in as many steps, or leaves every point where it is without all of them
/// being on the axis.
fn Search::goes_around(self : Search, axis : @geom.CircularAxis) -> Bool? {
  let order = axis.sectors()
  let step = TAU / order.to_double()
  let { image, source, log, .. } = self.points
  let seen : Map[Int32, Unit] = Map([])
  let groups = []
  let mut turns = false
  for link in log {
    let start = link.0
    if seen.contains(start) {
      continue
    }
    let mut first = start
    for _ in 0..<order {
      let v = source[first]
      if v < 0 || v == start {
        break
      }
      first = v
    }
    let group = [first]
    let mut last = first
    while group.length() <= order {
      let v = image[last]
      if v < 0 || v == first {
        break
      }
      group.push(v)
      last = v
    }
    let closed = image[last] == first
    let count = group.length()
    if count > order || (closed && count != 1 && count != order) {
      return None
    }
    turns = turns || count > 1
    for v in group {
      seen[v] = ()
    }
    if closed {
      group.push(first)
    }
    groups.push(group)
  }
  // About the given axis, or the one beside it through the middle of the cage.
  let around = self.around.any(about => {
    // All groups and those that go round, all links and those out of place, each weighed by its
    // distance from the axis: a point that drifted near it says little.
    let mut all = 0.0
    let mut once = 0.0
    let mut links = 0.0
    let mut misplaced = 0.0
    for group in groups {
      let places = group.map(v => about.places[v])
      if group is [v, w] && v == w {
        // It belongs on the axis and to every sector. Far off it was only dragged away.
        let d = places[0].1
        all += order.to_double() *
          (if d < about.mean_distance { d } else { about.mean_distance })
        continue
      }
      let mut turned = 0.0
      let mut opposite = true
      for i in 1..<places.length() {
        let (a, from) = places[i - 1]
        let (b, to) = places[i]
        let angle = wrapped(b - a + PI, TAU) - PI
        turned += angle
        opposite = opposite && angle.abs() > PI / 2.0 - 1.0e-9
        let far = if from > to { from } else { to }
        links += far
        if (wrapped(b - a, TAU) - step).abs() >= 0.5 * step - 1.0e-9 {
          misplaced += far
        }
      }
      let mut weight = 0.0
      for i in 0..<@cmp.minimum(order, places.length()) {
        weight += places[i].1
      }
      all += weight
      // Half a turn has no direction, so for two sectors the angles don't add up.
      let steps = (group.length() - 1).to_double()
      if (order == 2 && opposite) ||
        (order != 2 && (turned - steps * step).abs() < 0.5 * step) {
        once += weight
      }
    }
    4.0 * once >= 3.0 * all && 2.0 * misplaced <= links
  })
  if around || turns {
    Some(around)
  } else {
    None
  }
}
