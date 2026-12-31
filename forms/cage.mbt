// The control cage of a freeform body: points, faces and creases, with the checks that every
// edit ends with. Ported from `crates/feature-forms/src/lib.rs`.

///|
extend @values.Vec3 with @geom.Vec3Geom::{
  cross,
  dist,
  dist_to_segment,
  distance,
  dot,
  len,
  len2,
  length,
  lerp,
  normalized,
}

///|
/// Why a cage, or an edit of one, is refused.
pub(all) suberror FormError {
  FormError(String)
}

///|
fn[T] refuse(why : String) -> T raise FormError {
  raise FormError("subdivision: \{why}")
}

///|
/// The most points and faces of a cage that is edited.
pub const MAX_POINTS : Int32 = 40000

///|
pub const MAX_FACES : Int32 = 30000

///|
/// The most times a cage is refined for the display.
pub const MAX_LEVELS : Int32 = 4

///|
/// The most points and faces of a cage refined to work something out.
const MAX_EVAL_POINTS : Int32 = 600000

///|
const MAX_EVAL_FACES : Int32 = 500000

///|
/// A crease this sharp never softens.
const FOR_GOOD : Double = 10.0

///|
#derive(Eq)
pub(all) struct EdgeCrease {
  a : Int32
  b : Int32
  sharpness : Double
}

///|
#derive(Eq)
pub(all) struct VertexCrease {
  vertex : Int32
  sharpness : Double
}

///|
#derive(Eq)
pub(all) struct Cage {
  points : Array[@values.Vec3]
  /// The corners of each face, all faces wound the same way round.
  faces : Array[Array[Int32]]
  edge_creases : Array[EdgeCrease]
  vertex_creases : Array[VertexCrease]
}

///|
pub fn Cage::new(
  points : Array[@values.Vec3],
  faces : Array[Array[Int32]],
) -> Cage {
  { points, faces, edge_creases: [], vertex_creases: [], }
}

///|
pub fn Cage::copy(self : Cage) -> Cage {
  {
    points: self.points.copy(),
    faces: self.faces.map(f => f.copy()),
    edge_creases: self.edge_creases.copy(),
    vertex_creases: self.vertex_creases.copy(),
  }
}

///|
/// An edge between the points `a` and `b`, `a` the lower one.
priv struct Edge {
  a : Int32
  b : Int32
  /// The face that met it first.
  first : Int32
  /// The one on its other side, -1 at a boundary.
  mut second : Int32
  /// The first face goes from `a` to `b`.
  forward : Bool
}

///|
fn Edge::other(self : Edge, v : Int32) -> Int32 {
  if self.a == v {
    self.b
  } else {
    self.a
  }
}

///|
/// The faces on its sides.
fn Edge::sides(self : Edge) -> Array[Int32] {
  if self.second < 0 {
    [self.first]
  } else {
    [self.first, self.second]
  }
}

///|
priv struct Topology {
  /// In the order that the faces meet them.
  edges : Array[Edge]
  /// The edges at each point.
  incident : Array[Array[Int32]]
}

///|
/// The same for an edge from either end.
fn key(a : Int32, b : Int32) -> Int64 {
  let (low, high) = if a < b { (a, b) } else { (b, a) }
  (low.to_int64() << 32) | high.to_int64()
}

///|
fn Topology::edge(self : Topology, a : Int32, b : Int32) -> Int32? {
  if a < 0 ||
    b < 0 ||
    a >= self.incident.length() ||
    b >= self.incident.length() {
    None
  } else {
    find_edge(self.edges, self.incident, a, b)
  }
}

///|
fn find_edge(
  edges : Array[Edge],
  incident : Array[Array[Int32]],
  a : Int32,
  b : Int32,
) -> Int32? {
  let (a, b) = if incident[a].length() <= incident[b].length() {
    (a, b)
  } else {
    (b, a)
  }
  for e in incident[a] {
    if edges[e].other(a) == b {
      return Some(e)
    }
  }
  None
}

///|
fn is_sharpness(s : Double) -> Bool {
  s >= 0.0 && s <= FOR_GOOD
}

///|
/// The edges of the cage and what meets where; refused unless the faces make one side of a
/// surface everywhere.
fn Cage::topology(self : Cage) -> Topology raise FormError {
  let n = self.points.length()
  if n == 0 ||
    n > MAX_EVAL_POINTS ||
    self.faces.is_empty() ||
    self.faces.length() > MAX_EVAL_FACES {
    refuse("empty cage or mesh budget exceeded")
  }
  for p in self.points {
    if !p.is_finite() ||
      p.x.abs() > 100000.0 ||
      p.y.abs() > 100000.0 ||
      p.z.abs() > 100000.0 {
      refuse("coordinates must be finite and within 100000 mm")
    }
  }
  let edges : Array[Edge] = []
  let incident : Array[Array[Int32]] = Array::makei(n, _ => [])
  let around = Array::make(n, 0)
  // The faces met so far by their lowest corner: the last one, and for each the one before.
  let last = Array::make(n, -1)
  let before = Array::make(self.faces.length(), -1)
  let corners : Array[Array[Int32]] = []
  for fi, face in self.faces {
    let sides = face.length()
    if sides < 3 || sides > 32 {
      refuse("faces require 3..32 distinct vertices")
    }
    let sorted = face.copy()
    sorted.sort()
    for i in 1..<sides {
      if sorted[i] == sorted[i - 1] {
        refuse("repeated vertex or duplicate face")
      }
    }
    let known = sorted[0] >= 0 && sorted[0] < n
    let mut other = if known { last[sorted[0]] } else { -1 }
    while other >= 0 {
      if corners[other] == sorted {
        refuse("repeated vertex or duplicate face")
      }
      other = before[other]
    }
    corners.push(sorted)
    if known {
      before[fi] = last[sorted[0]]
      last[sorted[0]] = fi
    }
    for v in face {
      if v < 0 || v >= n {
        refuse("invalid vertex")
      }
      around[v] += 1
      if around[v] > 64 {
        refuse("vertex valence exceeds 64")
      }
    }
    for i in 0..<sides {
      let a = face[i]
      let b = face[(i + 1) % sides]
      match find_edge(edges, incident, a, b) {
        Some(ei) => {
          let e = edges[ei]
          if e.second >= 0 || e.forward == (a < b) {
            refuse("nonmanifold edge or inconsistent winding")
          }
          e.second = fi
        }
        None => {
          incident[a].push(edges.length())
          incident[b].push(edges.length())
          edges.push({
            a: if a < b {
              a
            } else {
              b
            },
            b: if a < b {
              b
            } else {
              a
            },
            first: fi,
            second: -1,
            forward: a < b,
          })
        }
      }
    }
  }
  // Each point has one fan of faces round it, open or closed.
  for v, at in incident {
    let mut open = 0
    for ei in at {
      if edges[ei].second < 0 {
        open += 1
      }
    }
    if around[v] == 0 || !(open is (0 | 2)) {
      refuse("unused or nonmanifold vertex")
    }
    let reached = [edges[at[0]].first]
    let mut i = 0
    while i < reached.length() {
      let f = reached[i]
      for ei in at {
        let e = edges[ei]
        if e.second >= 0 && (e.first == f || e.second == f) {
          let next = if e.first == f { e.second } else { e.first }
          if !reached.contains(next) {
            reached.push(next)
          }
        }
      }
      i += 1
    }
    if reached.length() != around[v] {
      refuse("disconnected vertex fan")
    }
  }
  let creased : Map[Int64, Unit] = Map([])
  for c in self.edge_creases {
    let k = key(c.a, c.b)
    if !is_sharpness(c.sharpness) ||
      c.a < 0 ||
      c.b < 0 ||
      c.a >= n ||
      c.b >= n ||
      find_edge(edges, incident, c.a, c.b) is None ||
      creased.contains(k) {
      refuse("invalid or duplicate edge crease")
    }
    creased[k] = ()
  }
  let creased : Map[Int32, Unit] = Map([])
  for c in self.vertex_creases {
    if !is_sharpness(c.sharpness) ||
      c.vertex < 0 ||
      c.vertex >= n ||
      creased.contains(c.vertex) {
      refuse("invalid or duplicate vertex crease")
    }
    creased[c.vertex] = ()
  }
  { edges, incident, }
}

///|
/// Refuse the cage unless it can be edited and refined.
pub fn Cage::validate(self : Cage) -> Unit raise FormError {
  if self.points.length() > MAX_POINTS || self.faces.length() > MAX_FACES {
    refuse("editable cage budget exceeded")
  }
  self.topology() |> ignore
}

///|
/// The two points of every edge, the lower one first, in the order that the faces meet them.
pub fn Cage::edges(self : Cage) -> Array[(Int32, Int32)] raise FormError {
  self.topology().edges.map(e => (e.a, e.b))
}

///|
fn Cage::point(self : Cage, i : Int32) -> @values.Vec3 raise FormError {
  match self.points.get(i) {
    Some(p) if i >= 0 => p
    _ => refuse("invalid vertex")
  }
}

///|
/// The cage with these edges and points creased, 0 to take their creases away.
pub fn Cage::with_creases(
  self : Cage,
  edges : Array[(Int32, Int32)],
  vertices : Array[Int32],
  sharpness : Double,
) -> Cage raise FormError {
  if !is_sharpness(sharpness) || edges.length() + vertices.length() == 0 {
    refuse("select crease elements and sharpness 0..10")
  }
  let keys = edges.map(e => key(e.0, e.1))
  keys.sort()
  keys.dedup()
  let vertices = vertices.copy()
  vertices.sort()
  vertices.dedup()
  let out = self.copy()
  out.edge_creases.retain(c => keys.binary_search(key(c.a, c.b)) is Err(_))
  out.vertex_creases.retain(c => vertices.binary_search(c.vertex) is Err(_))
  if sharpness > 0.0 {
    for k in keys {
      out.edge_creases.push({ a: (k >> 32).to_int(), b: k.to_int(), sharpness, })
    }
    for vertex in vertices {
      out.vertex_creases.push({ vertex, sharpness, })
    }
  }
  out.validate()
  out
}
