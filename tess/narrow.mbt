// `solidcore-tess/src/mesher/mod.rs` (`keep_narrow_faces_open`, `relax_crowded_faces`,
// `split_thin_loops`): edges sampled again where a face is narrower than its
// chords' sag, or has more small holes than are worth drawing round.

///|
/// Segments an edge loop needs to enclose an area in its face's (u, v).
const MIN_LOOP_SEGMENTS : Int32 = 3

///|
/// The share of a narrow band's width its edges' chords may sag: half, so the chords
/// of its two sides, each sagging toward the other, can't cross.
const NARROW_SHARE : Double = 0.5

///|
/// The finest chord tolerance a narrow edge is sampled at, as a share of the
/// tolerance.
const NARROW_FLOOR : Double = 0.0625

///|
/// The largest share of its face's extent a loop may have and still count as small: a
/// hole.
const SMALL_LOOP : Double = 0.25

///|
/// The edges of each loop of a face, by index.
fn loop_edges(face : @brep.Face) -> Array[Array[Int32]] {
  let out = []
  for l in face.loops {
    if l is Edges(edges~) {
      out.push(edges.map(oe => oe.edge))
    }
  }
  out
}

///|
fn is_line(b : @brep.Brep, e : Int32) -> Bool {
  b.edges[e].curve is Line(..)
}

///|
fn segments_in(nodes : Array[Nodes], edges : Array[Int32]) -> Int32 {
  edges.fold(init=0, (n, e) => n + nodes[e].segments())
}

///|
/// Every edge loop with fewer than three segments has its edges' segments halved until
/// it has them: two short arcs (a lens), each within the chord tolerance and so one
/// segment, would otherwise be two chords on one line.
fn split_thin_loops(
  b : @brep.Brep,
  loops : Array[Array[Array[Int32]]],
  nodes : Array[Nodes],
) -> Unit raise TessError {
  for face in loops {
    for edges in face {
      if edges.is_empty() {
        continue
      }
      for _ in 0..<MIN_LOOP_SEGMENTS {
        if segments_in(nodes, edges) >= MIN_LOOP_SEGMENTS {
          break
        }
        for e in sorted_once(edges.copy()) {
          split_segments(b, e, nodes[e])
        }
      }
    }
  }
}

///|
/// Every curved edge closer than twice the chord tolerance to another edge of one of
/// its faces is sampled again with its chords within half that gap, so the chords of the
/// band's two sides can't cross. The resample is taken only when it has at least the
/// first sampling's nodes and no bound stopped it. Returns every edge's gap, measured on
/// the first nodes.
fn keep_narrow_faces_open(
  b : @brep.Brep,
  loops : Array[Array[Array[Int32]]],
  sizes : Array[Double],
  rules : Rules,
  nodes : Array[Nodes],
) -> Array[Double] {
  let reach = 2.0 * rules.tol
  let gaps = edge_gaps(b, loops, nodes, reach)
  // The loops `split_thin_loops` splits: a node added to one edge of a lens would make
  // it a triangle with one straight side, which can cross the bent one.
  let thin = Array::make(nodes.length(), false)
  for face in loops {
    for edges in face {
      if segments_in(nodes, edges) < MIN_LOOP_SEGMENTS {
        for e in edges {
          thin[e] = true
        }
      }
    }
  }
  for e, gap in gaps {
    if thin[e] ||
      !(gap < reach) ||
      gap * NARROW_SHARE < rules.tol * NARROW_FLOOR {
      continue
    }
    let tight = {
      ..rules,
      tol: (gap * NARROW_SHARE).fmax(rules.tol * NARROW_FLOOR),
    }
    // An edge whose finer sampling fails keeps the nodes it has.
    let finer = sample_edge(b, e, tight, sizes[e]) catch { _ => continue }
    if finer.capped is None && finer.points.length() >= nodes[e].points.length() {
      nodes[e] = finer
    }
  }
  gaps
}

///|
/// Bounded work for the facet angle: a face whose boundary would get more than
/// `MAX_ANGLE_BOUNDARY` segments has the curved edges of its small loops sampled again
/// at twice the angle, as often as it takes, down to the tolerance alone.
fn relax_crowded_faces(
  b : @brep.Brep,
  loops : Array[Array[Array[Int32]]],
  sizes : Array[Double],
  rules : Rules,
  gaps : Array[Double],
  nodes : Array[Nodes],
) -> Unit {
  guard rules.turn is Some(turn) else { return }
  let crowded_face = (face : Array[Array[Int32]]) => {
    face.fold(init=0, (n, l) => n + segments_in(nodes, l)) > MAX_ANGLE_BOUNDARY
  }
  if !loops.iter().any(crowded_face) {
    return
  }
  // The edges on a loop at most `SMALL_LOOP` of its face's extent.
  let small = Array::make(nodes.length(), false)
  let extent = (edges : Array[Int32]) => {
    let bounds = Bounds::new()
    for e in edges {
      for p in nodes[e].points {
        bounds.add(p)
      }
    }
    let d = bounds.diagonal()
    if d.is_finite() {
      d
    } else {
      0.0
    }
  }
  for face in loops {
    let whole = extent(face.flatten())
    for edges in face {
      if extent(edges) <= SMALL_LOOP * whole {
        for e in edges {
          small[e] = true
        }
      }
    }
  }
  let level = Array::make(nodes.length(), 0)
  for l in 1..<(MAX_RELAX + 1) {
    let crowded = []
    for face in loops {
      if crowded_face(face) {
        for edges in face {
          for e in edges {
            if level[e] < l && small[e] && !is_line(b, e) {
              crowded.push(e)
            }
          }
        }
      }
    }
    let crowded = sorted_once(crowded)
    if crowded.is_empty() {
      break
    }
    for e in crowded {
      // A coarser angle lets a chord sag up to the tolerance; each chord keeps to half
      // the edge's gap to its faces' other edges.
      let relaxed = {
        ..rules,
        turn: turn.relaxed(l),
        tol: rules.tol.fmin(
          (gaps[e] * NARROW_SHARE).fmax(rules.tol * NARROW_FLOOR),
        ),
      }
      level[e] = l
      let n = sample_edge(b, e, relaxed, sizes[e]) catch { _ => continue }
      if n.capped is None {
        nodes[e] = n
      }
    }
  }
}

///|
/// Every curved edge's gap: the least distance, up to `reach`, from one of its nodes to
/// a chord of another edge of a face it bounds, leaving out the edges that share a vertex
/// with it; `reach` for a line and for an edge with nothing nearer. (The original finds
/// the near chords in a grid, `ChordIndex`; here by the edges' boxes. The gaps are the
/// same.)
fn edge_gaps(
  b : @brep.Brep,
  loops : Array[Array[Array[Int32]]],
  nodes : Array[Nodes],
  reach : Double,
) -> Array[Double] {
  let gaps = Array::make(nodes.length(), reach)
  if !(reach > 0.0) {
    return gaps
  }
  for face in loops {
    let edges = sorted_once(face.flatten())
    if edges.iter().all(e => is_line(b, e)) {
      continue
    }
    let all = edges.map(e => {
      let bounds = Bounds::new()
      for p in nodes[e].points {
        bounds.add(p)
      }
      EdgeChords::{ edge: e, points: nodes[e].points, bounds, }
    })
    for one in all {
      if is_line(b, one.edge) {
        continue
      }
      let own = b.edges[one.edge].vertices
      let mut gap = gaps[one.edge]
      for other in all {
        if other.edge == one.edge || apart(one.bounds, other.bounds) >= gap {
          continue
        }
        let v = b.edges[other.edge].vertices
        if v.0 != own.0 && v.0 != own.1 && v.1 != own.0 && v.1 != own.1 {
          gap = nearest(one.points, other, gap)
        }
      }
      gaps[one.edge] = gap
    }
  }
  gaps
}

///|
/// The chords of one edge of a face, with the box round them.
priv struct EdgeChords {
  edge : Int32
  points : Array[@values.Vec3]
  bounds : Bounds
}

///|
/// How far apart two boxes are along the axis they are farthest apart on.
fn apart(a : Bounds, b : Bounds) -> Double {
  (a.lo.x - b.hi.x)
  .fmax(b.lo.x - a.hi.x)
  .fmax(a.lo.y - b.hi.y)
  .fmax(b.lo.y - a.hi.y)
  .fmax(a.lo.z - b.hi.z)
  .fmax(b.lo.z - a.hi.z)
}

///|
/// The least distance, up to `gap`, from one of `points` to a chord of `other`. A
/// chord whose box is farther than the least so far is not measured.
fn nearest(
  points : Array[@values.Vec3],
  other : EdgeChords,
  gap : Double,
) -> Double {
  let mut gap = gap
  let { lo, hi, } = other.bounds
  for p in points {
    if p.x < lo.x - gap ||
      p.x > hi.x + gap ||
      p.y < lo.y - gap ||
      p.y > hi.y + gap ||
      p.z < lo.z - gap ||
      p.z > hi.z + gap {
      continue
    }
    for i in 1..<other.points.length() {
      let a = other.points[i - 1]
      let b = other.points[i]
      if p.x < a.x.fmin(b.x) - gap ||
        p.x > a.x.fmax(b.x) + gap ||
        p.y < a.y.fmin(b.y) - gap ||
        p.y > a.y.fmax(b.y) + gap ||
        p.z < a.z.fmin(b.z) - gap ||
        p.z > a.z.fmax(b.z) + gap {
        continue
      }
      gap = gap.fmin(p.dist_to_segment(a, b))
    }
  }
  gap
}
