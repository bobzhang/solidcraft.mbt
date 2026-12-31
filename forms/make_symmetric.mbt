// A cage made the same on both sides of a plane or round an axis: which points belong together
// comes from its faces, so the sides may differ by any distance. The creases are copied too.
// Ported from `crates/feature-forms/src/make_symmetric.rs` and
// `solidcore/crates/cad-geom/src/cage_symmetry.rs`.

///|
/// Which half a mirror keeps.
#derive(Eq)
pub(all) enum MirrorKeep {
  /// The side that the plane's normal points to.
  Positive
  Negative
  /// Neither: both halves meet in the middle.
  Average
}

///|
/// Which sector a repeat keeps.
#derive(Eq)
pub(all) enum CircularKeep {
  /// None: all meet in the middle.
  Average
  /// The one round this point.
  Sector(Int32)
}

///|
/// What was done to the points.
#derive(Eq)
pub(all) struct SymmetryReport {
  /// Mirrored pairs, or groups of one point a sector.
  groups : Int32
  /// Points that now lie on the plane or the axis.
  fixed : Int32
  /// Points that moved by more than the tolerance.
  moved : Int32
  largest_move : Double
  /// Points whose image missed their partner by more than the tolerance before.
  mismatched : Int32
  deviation : Double
}

///|
pub(all) struct MadeSymmetric {
  cage : Cage
  symmetry : Symmetry
  report : SymmetryReport
}

///|
const TOO_MUCH : String = "no pairing was found within the work limit; the cage is too large or has too many separate pieces"

///|
/// Mirror a cage about a plane and record the partners. `tolerance` only says which differences
/// the report counts.
pub fn Cage::make_mirrored(
  self : Cage,
  plane : @geom.MirrorPlane,
  keep : MirrorKeep,
  tolerance : Double,
) -> MadeSymmetric raise FormError {
  self.validate()
  let heights = self.points.map(p => plane.height(p))
  if heights.all(h => h > -ON_FIXED) || heights.all(h => h < ON_FIXED) {
    refuse("the mirror plane does not pass through the Form")
  }
  let map = @geom.SymmetryMap::Mirror(plane)
  let pairing = match pair(self, map, { left: PAIR_WORK, }) {
    Ok(p) => p
    Err(Work) => refuse(TOO_MUCH)
    Err(Layout | Places) =>
      refuse(
        "the cage layout is not mirrored about this plane; both halves need the same faces, edges and points",
      )
  }
  let kept = Array::makei(self.points.length(), v => {
    match keep {
      Positive => pairing.upper[v] || pairing.partners[v] == v
      Negative => !pairing.upper[v] || pairing.partners[v] == v
      Average => true
    }
  })
  let points = match settled(self, map, pairing, kept) {
    Ok(points) => points
    Err(Unplaced(pairs) | Folds(pairs)) =>
      refuse(
        "the mirror plane does not lie between the two halves of the cage (pairs of points that would meet on it or cross it: \{pairs}); move the plane or keep the other side",
      )
  }
  self.made(map, points, pairing.partners, kept, tolerance)
}

///|
/// Repeat a cage round an axis, as `make_mirrored`.
pub fn Cage::make_repeated(
  self : Cage,
  axis : @geom.CircularAxis,
  keep : CircularKeep,
  tolerance : Double,
) -> MadeSymmetric raise FormError {
  self.validate()
  if keep is Sector(v) && (v < 0 || v >= self.points.length()) {
    refuse("the point that names the kept sector does not exist")
  }
  if !surrounded(self, axis) {
    refuse("the circular symmetry axis does not pass through the Form")
  }
  let map = @geom.SymmetryMap::Circular(axis)
  let pairing = match pair(self, map, { left: PAIR_WORK, }) {
    Ok(p) => p
    Err(Work) => refuse(TOO_MUCH)
    Err(why) =>
      refuse(
        not_repeated(axis.sectors(), fitting_sectors(self, axis, why is Layout)),
      )
  }
  let kept = match keep {
    Average => Array::make(self.points.length(), true)
    Sector(v) => {
      if pairing.partners[v] == v || map.distance(self.points[v]) <= ON_FIXED {
        refuse(
          "the point that names the kept sector lies on the axis or belongs there; choose another one",
        )
      }
      sector(self, axis, pairing, v)
    }
  }
  let points = match settled(self, map, pairing, kept) {
    Ok(points) if !folded(self, map, pairing.partners, points) => points
    Err(Unplaced(groups)) =>
      refuse(
        "points that belong around the axis would meet their copies on it (groups of copies: \{groups}); move them off the axis, keep one sector instead of the average or move the axis",
      )
    _ =>
      refuse(
        "the result would fold (a face turned over, an edge across the axis, or the axis through a face that is not its own copy); move the axis to the middle of the cage, keep another sector or average all sectors",
      )
  }
  self.made(map, points, pairing.partners, kept, tolerance)
}

///|
/// `fits` are the numbers of sectors that would do, `None` when not all were tried.
fn not_repeated(sectors : Int32, fits : Array[Int32]?) -> String {
  let others = match fits {
    None => "; the cage is too large to try other numbers"
    Some([]) =>
      ", nor any other number of times; every sector needs the same faces, edges and points"
    Some([one]) => "; it repeats \{one} times"
    Some([.. many, last]) =>
      "; it repeats \{many.to_owned().map(n => n.to_string()).join(", ")} or \{last} times"
  }
  "the cage layout does not repeat \{sectors} times around this axis\{others}"
}

///|
/// Whether the points off the axis lie all round it.
fn surrounded(cage : Cage, axis : @geom.CircularAxis) -> Bool {
  let map = @geom.SymmetryMap::Circular(axis)
  let angles = []
  for p in cage.points {
    if map.distance(p) > ON_FIXED {
      angles.push(axis.angle(p))
    }
  }
  if angles.is_empty() {
    return false
  }
  angles.sort()
  angles.push(angles[0] + TAU)
  for i in 1..<angles.length() {
    if !(angles[i] - angles[i - 1] < PI) {
      return false
    }
  }
  true
}

///|
/// What the search for the other numbers of sectors may spend. They only word a refusal.
const FITS_WORK : Int32 = 5000000

///|
/// The other numbers of sectors that the faces repeat. Faces that repeat some number of times also
/// repeat any divisor of it times, so multiples of a number that they don't repeat aren't tried;
/// `by_layout` says that of the number asked for.
fn fitting_sectors(
  cage : Cage,
  axis : @geom.CircularAxis,
  by_layout : Bool,
) -> Array[Int32]? {
  let work = { left: FITS_WORK, }
  let fits = []
  let misfits = if by_layout { [axis.sectors()] } else { [] }
  for n in 2..<=@geom.MAX_SECTORS {
    if n == axis.sectors() || misfits.any(m => n % m == 0) {
      continue
    }
    guard @geom.CircularAxis::new(axis.point(), axis.direction(), n)
      is Some(other) else {
      return None
    }
    match pair(cage, Circular(other), work) {
      Ok(_) => fits.push(n)
      Err(Layout) => misfits.push(n)
      Err(Places) => ()
      Err(Work) => return None
    }
  }
  Some(fits)
}

///|
/// A point by its angle from the middle of a sector; the nearest comes first out of a queue.
#derive(Eq)
priv struct Nearest {
  away : Double
  id : Int32
}

///|
impl Compare for Nearest with fn compare(self, other) {
  let by = other.away.compare(self.away)
  if by != 0 {
    by
  } else {
    other.id.compare(self.id)
  }
}

///|
/// The points of the sector round `point`, and those on the axis. It grows from the point along the
/// edges, always to the point nearest by angle, and takes one copy of each group, so it stays in
/// one piece where the angles alone can't tell the copies apart. Pieces that it doesn't reach add
/// their nearest copies.
fn sector(
  cage : Cage,
  axis : @geom.CircularAxis,
  pairing : Pairing,
  point : Int32,
) -> Array[Bool] {
  // Of two copies half a sector either way, the one farther on is nearer.
  let middle = axis.angle(cage.points[point]) + 1.0e-9
  let ranked = (id : Int32) => {
    let away = wrapped(axis.angle(cage.points[id]) - middle + PI, TAU) - PI
    Nearest::{ away: away.abs(), id, }
  }
  let kept = Array::makei(cage.points.length(), v => pairing.partners[v] == v)
  let taken = kept.copy()
  let open = @priority_queue.from_array([Nearest::{ away: 0.0, id: point, }])
  let all = @priority_queue.from_array(
    Array::makei(cage.points.length(), ranked),
  )
  while (match open.pop() {
          None => all.pop()
          next => next
        })
        is Some({ id, .. }) {
    if taken[id] {
      continue
    }
    kept[id] = true
    for copy in group_of(pairing.partners, id) {
      taken[copy] = true
    }
    for w in pairing.neighbours[id] {
      if !taken[w] {
        open.push(ranked(w))
      }
    }
  }
  kept
}

///|
/// The cage with its points moved, the creases copied and the partners recorded.
fn Cage::made(
  self : Cage,
  map : @geom.SymmetryMap,
  points : Array[@values.Vec3],
  partners : Array[Int32],
  kept : Array[Bool],
  tolerance : Double,
) -> MadeSymmetric raise FormError {
  let mut fixed = 0
  let mut moved = 0
  let mut largest_move = 0.0
  let mut mismatched = 0
  let mut deviation = 0.0
  for v, p in self.points {
    let by = p.dist(points[v])
    let miss = map.point(p, 1).dist(self.points[partners[v]])
    if partners[v] == v {
      fixed += 1
    }
    if by > tolerance {
      moved += 1
    }
    if by > largest_move {
      largest_move = by
    }
    if miss > tolerance {
      mismatched += 1
    }
    if miss > deviation {
      deviation = miss
    }
  }
  let groups = groups_of(partners).filter(g => g.length() > 1).length()
  let report = { groups, fixed, moved, largest_move, mismatched, deviation, }
  let symmetry = Symmetry::of(map, partners)
  let order = symmetry.order()
  let count = (v : Int32) => if kept[v] { 1 } else { 0 }
  let corners : Map[Int32, Double] = Map([])
  for c in self.vertex_creases {
    corners[c.vertex] = c.sharpness
  }
  let copied = copied_creases(corners, order, v => partners[v], count)
  let vertex_creases = if copied == corners {
    self.vertex_creases.copy()
  } else {
    corners_of(copied)
  }
  let edges : Map[Int64, Double] = Map([])
  for c in self.edge_creases {
    edges[key(c.a, c.b)] = c.sharpness
  }
  let copied = copied_creases(
    edges,
    order,
    k => {
      let (a, b) = ends(k)
      key(partners[a], partners[b])
    },
    k => {
      let (a, b) = ends(k)
      count(a) + count(b)
    },
  )
  let edge_creases = if copied == edges {
    self.edge_creases.copy()
  } else {
    creases_of(copied)
  }
  let cage = { ..self.copy(), points, vertex_creases, edge_creases, }
  // Later edits find the partners again by where the points are; they must find these.
  if symmetry.rederive(cage).partners != partners {
    refuse("symmetry cannot distinguish coincident cage vertices")
  }
  { cage, symmetry, report, }
}

///|
/// The creases on all copies. The copies with the most ends in the kept part decide, and the
/// sharpest of them.
fn[K : Hash + Eq] copied_creases(
  given : Map[K, Double],
  order : Int32,
  next : (K) -> K,
  kept : (K) -> Int32,
) -> Map[K, Double] {
  let out : Map[K, Double] = Map([])
  for creased, _ in given {
    let copies = [creased]
    for _ in 1..<order {
      copies.push(next(copies[copies.length() - 1]))
    }
    let mut most = 0
    let mut sharpness = 0.0
    for copy in copies {
      let ends = kept(copy)
      if ends > most {
        most = ends
        sharpness = 0.0
      }
      if ends == most && given.get(copy) is Some(s) && s > sharpness {
        sharpness = s
      }
    }
    if sharpness > 0.0 {
      for copy in copies {
        out[copy] = sharpness
      }
    }
  }
  out
}
