// How the curves of a pipe or a profile join: into chains between junctions and free ends.
// Ported from `crates/feature-forms/src/pipe_network/source.rs` and
// `crates/doc/src/forms/pipe_network.rs`.

///|
/// A source curve: its name, and points on it from its start to its end.
pub(all) struct Edge {
  key : String
  points : Array[@values.Vec3]
}

///|
/// Curves one after another, from a junction or a free end to the next, or once round.
pub(all) struct Chain {
  /// The same whatever order the curves are given in.
  key : String
  /// Which curves, and whether the chain runs along each from its start.
  edges : Array[(Int32, Bool)]
  first : Int32
  last : Int32
  closed : Bool
}

///|
pub struct Network {
  edges : Array[Edge]
  /// Where curves end.
  nodes : Array[@values.Vec3]
  /// How many ends of curves meet at each.
  degree : Array[Int32]
  /// By key.
  chains : Array[Chain]
}

///|
/// By the code points, as the original compares its names.
fn compare_text(a : String, b : String) -> Int32 {
  let others = b.iter()
  for c in a {
    match others.next() {
      None => return 1
      Some(d) if c != d => return c.compare(d)
      _ => ()
    }
  }
  if others.next() is Some(_) {
    -1
  } else {
    0
  }
}

///|
/// The length of a text in the bytes of a file.
fn utf8_length(s : String) -> Int32 {
  let mut n = 0
  for c in s {
    let c = c.to_int()
    n += if c < 0x80 {
      1
    } else if c < 0x800 {
      2
    } else if c < 0x10000 {
      3
    } else {
      4
    }
  }
  n
}

///|
/// Join named curves. Refused when one has no length, a name comes twice, or more than six curves end
/// at one point.
pub fn Network::new(edges : Array[Edge]) -> Network raise @forms.FormError {
  let mut points = 0
  let mut letters = 0
  let mut bounded = !edges.is_empty() && edges.length() <= MAX_CURVES
  for edge in edges {
    let length = utf8_length(edge.key)
    if length == 0 ||
      length > 4096 ||
      edge.key.contains("\u{0}") ||
      edge.points.length() < 2 ||
      edge.points.length() > MAX_SOURCE_POINTS - points {
      bounded = false
      break
    }
    points += edge.points.length()
    letters += length
  }
  if !bounded || letters > 65536 {
    refuse("a pipe needs 1..128 named source edges and bounded curve samples")
  }
  let edges = edges.copy()
  edges.sort_by((a, b) => compare_text(a.key, b.key))
  for i in 1..<edges.length() {
    if edges[i - 1].key == edges[i].key {
      refuse("pipe source edge identities must be distinct")
    }
  }
  let (paths, nodes, ends) = prepared(edges.map(edge => edge.points))
  let edges = edges.mapi((i, edge) => { ..edge, points: paths[i], })
  let around : Array[Array[Int32]] = nodes.map(_ => [])
  for id, pair in ends {
    around[pair.0].push(id)
    around[pair.1].push(id)
  }
  let degree = around.map(at => at.length())
  if degree.iter().any(n => n > 6) {
    refuse("a pipe junction supports at most six branches")
  }
  let used = Array::make(edges.length(), false)
  let chains = []
  for start, count in degree {
    if count != 2 {
      for edge in around[start] {
        if !used[edge] {
          chains.push(trace(start, edge, ends, around, used, edges))
        }
      }
    }
  }
  for edge, pair in ends {
    if !used[edge] {
      chains.push(trace(pair.0, edge, ends, around, used, edges))
    }
  }
  chains.sort_by((a, b) => compare_text(a.key, b.key))
  { edges, nodes, degree, chains, }
}

///|
/// The chain that leaves the node `start` along a curve.
fn trace(
  start : Int32,
  edge : Int32,
  ends : Array[(Int32, Int32)],
  around : Array[Array[Int32]],
  used : Array[Bool],
  edges : Array[Edge],
) -> Chain {
  let path = []
  let mut node = start
  let mut edge = edge
  for ;; {
    used[edge] = true
    let (a, b) = ends[edge]
    let forward = a == node
    path.push((edge, forward))
    node = if forward { b } else { a }
    if node == start || around[node].length() != 2 {
      break
    }
    match around[node].iter().find_first(id => !used[id]) {
      Some(next) => edge = next
      None => break
    }
  }
  let names = path.map(step => edges[step.0].key)
  names.sort_by(compare_text)
  {
    key: names.map(name => "\{utf8_length(name)}:\{name}").join("|"),
    edges: path,
    first: start,
    last: node,
    closed: node == start && around[node].length() == 2,
  }
}

///|
/// One segment of a pipe as it is built.
pub(all) struct Segment {
  key : String
  diameter : Double
  samples : Int32
  /// The stations of its middle line.
  path : Array[@values.Vec3]
  /// Its faces in the cage, from the first to before the second.
  faces : (Int32, Int32)
}

///|
/// The cage of a round pipe along every chain, with a ball where more than two curves meet, and what
/// its segments are.
pub fn Network::pipe(
  self : Network,
  settings : @forms.PipeSettings,
) -> (@forms.Cage, Array[Segment]) raise @forms.FormError {
  settings.validate()
  let density = settings.section_density
  let { nodes, degree, chains, .. } = self
  let segments = chains.map(chain => {
    let own = settings.overrides.get(chain.key)
    let diameter = match own {
      Some({ diameter: Some(d), .. }) => d
      _ => settings.diameter
    }
    let samples = match own {
      Some({ samples: Some(n), .. }) => n
      _ => settings.path_samples
    }
    let path = stations(
      chain.edges.map(step => (self.edges[step.0].points, step.1)),
      samples,
      if chain.first == chain.last {
        3
      } else {
        1
      },
    )
    { key: chain.key, diameter, samples, path, faces: (0, 0), }
  })
  let chords = nodes.map(_ => [])
  for i, chain in chains {
    let { path, diameter, .. } = segments[i]
    let last = path.length() - 1
    if !chain.closed {
      if degree[chain.first] > 2 {
        chords[chain.first].push((path[0], path[1], diameter))
      }
      if degree[chain.last] > 2 {
        chords[chain.last].push((path[last], path[last - 1], diameter))
      }
    }
  }
  let clearances = chords.map(clearance)
  let points = []
  let faces : Array[Array[Int32]] = []
  let within = () => {
    if points.length() > @forms.MAX_POINTS || faces.length() > @forms.MAX_FACES {
      refuse("pipe control cage exceeds its editing budget")
    }
  }
  let ports : Array[Array[Port]] = nodes.map(_ => [])
  for i, chain in chains {
    let segment = segments[i]
    let radius = segment.diameter * 0.5
    let { closed, first, last, .. } = chain
    let path = if closed {
      segment.path
    } else {
      trimmed(segment.path, clearances[first], clearances[last])
    }
    let sweep = tube(
      path,
      radius,
      density,
      closed,
      degree[first] == 1,
      degree[last] == 1,
    )
    @forms.Cage::new(sweep.points, sweep.faces).validate()
    let offset = points.length()
    let begin = faces.length()
    points.append(sweep.points)
    faces.append(sweep.faces.map(face => face.map(v => v + offset)))
    within()
    segments[i] = { ..segment, path, faces: (begin, faces.length()), }
    if !closed {
      for
        end in [
          (first, sweep.leaves, sweep.first, false),
          (last, -sweep.arrives, sweep.last, true),
        ] {
        let (node, direction, ring, reverse) = end
        if degree[node] > 2 {
          let ring = ring.map(v => v + offset)
          ports[node].push({ direction, ring, radius, reverse, })
        }
      }
    }
  }
  for node, ports in ports {
    if !ports.is_empty() {
      add_junction(points, faces, nodes[node], ports, density)
      within()
    }
  }
  let cage = @forms.Cage::new(points, faces)
  cage.validate()
  if !cage.boundary_loops().is_empty() {
    refuse("pipe network did not close every branch")
  }
  (cage, segments)
}
