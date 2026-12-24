// `crates/sketch/src/profiles.rs`, `island_loops`, its second part: the pieces the shapes are
// cut into, as the edges of a graph.

///|
/// A piece of a curve between two nodes of the profile graph.
priv struct Edge {
  seg : @values.Seg2
  mut u : Int32
  mut v : Int32
  id : String
  /// The piece of an exact free-form segment it is part of.
  tag : Piece?
  /// What it proves of a whole curve (`complete_loop`).
  mut coverage : Piece?
  /// A piece of a line, arc or circle (not one sampled from a free-form curve).
  analytic : Bool
  /// Index of the sketch curve the piece is part of.
  curve : Int32
}

///|
/// A half-edge as a loop runs over it: `2e` is edge `e` from `u` to `v`, `2e + 1` back.
priv struct Step {
  half : Int32
  from : Int32
  to : Int32
  edge : Edge
}

///|
fn Step::forward(self : Step) -> Bool {
  self.half % 2 == 0
}

///|
/// The nodes of an island's graph: merged points, and a node for each corner of joined ends.
priv struct Corners {
  nodes : Nodes
  island : IslandEnds
  groups : Array[Int32]
  /// The node of each corner of `groups` that has one.
  of_group : Array[Int32?]
}

///|
/// The node at `p`, which is the sketch's point `end` where that is given.
fn Corners::node(self : Corners, p : @values.Vec2, end : Int32?) -> Int32 {
  let group = match end {
    Some(i) => self.island.number.get(i).map(k => self.groups[k])
    None => None
  }
  guard group is Some(g) else { return self.nodes.node(p) }
  if self.of_group[g] is Some(i) {
    return i
  }
  let i = self.nodes.node(p)
  self.of_group[g] = Some(i)
  i
}

///|
/// The cuts of one shape as parameters in order. Cuts closer than a few tolerances are one cut
/// (tangent touches give near-double roots); a cut apart is one cut only with a cut within the
/// tolerance of it. A weak cut gives way to the other: it only adds a cut where there was none.
fn merged_cuts(
  sh : Shape,
  cuts : Array[(Double, Cut)],
  tol : Double,
) -> Array[Double] {
  let ts = cuts.copy()
  stable_sort(ts, (a, b) => total_cmp(a.0, b.0))
  let scale = match sh {
    Line(a~, b~) => a.dist(b)
    Round(r~, ..) => r
  }
  let close = (tol * 100.0 / scale.fmax(1.0e-12)).fmax(1.0e-9)
  let at_point = tol / scale.fmax(1.0e-12)
  // Two weak cuts are two crossings next to the same end, not a tangent's double root: a circle
  // just inside a polygon's corner crosses both sides within a fraction of a millimetre of the
  // corner, and each crossing is a corner of its own sliver region (#20661). Only cuts at one
  // point are one cut.
  let same = (a : Cut, b : Cut, gap : Double) => {
    if a == Apart || b == Apart || (a == Weak && b == Weak) {
      gap <= at_point
    } else {
      gap < close
    }
  }
  let kept : Array[(Double, Cut)] = []
  for t in ts {
    if kept is [.., last] && same(t.1, last.1, (t.0 - last.0).abs()) {
      if t.1 > last.1 {
        kept[kept.length() - 1] = t
      }
    } else {
      kept.push(t)
    }
  }
  if sh is Round(sweep~, ..) &&
    sweep >= TAU - 1.0e-12 &&
    kept is [first, _, ..] &&
    kept is [.., last] &&
    same(first.1, last.1, (first.0 + TAU - last.0).abs()) {
    if last.1 > first.1 {
      kept.remove(0) |> ignore
    } else {
      kept.pop() |> ignore
    }
  }
  kept.map(t => t.0)
}

///|
/// Cuts the shapes into edges between merged nodes. A whole circle nothing cuts makes a loop of
/// its own, added to `loops`; `given.expected` is told how many pieces a cut curve makes.
///
/// A circle drawn onto a linked circle (a hole's projected rim) bounds the same region: the
/// first of the two in sketch order makes the loop, as where the pieces of curves lie on each
/// other (`without_overlaps`). Two circles of the sketch's own drawn on each other stay a
/// profile each (#10521).
fn split(
  d : Drawing,
  given : Shapes,
  found : Cuts,
  corners : Corners,
  tol : Double,
  loops : Array[IslandLoop],
) -> Array[Edge] {
  let edges : Array[Edge] = []
  // The whole circles so far, each with whether it is linked.
  let whole_circles : Array[(@values.Vec2, Double, Bool)] = []
  for k, drawn in given.shapes {
    let ci = drawn.curve
    let sh = drawn.shape
    let ts = merged_cuts(sh, found.cuts[k], tol)
    let id = d.id(ci)
    let mut endpoints : (Int32, Int32)? = None
    let mut round = false
    let mut line = false
    if d.curves.get(ci) is Some({ kind, .. }) {
      match kind {
        Line(a~, b~) | Arc(a~, b~, ..) => {
          endpoints = Some((a, b))
          line = true
        }
        Circle(..) => round = true
        _ => ()
      }
    }
    let analytic = d.analytic(ci)
    let whole : Piece? = match drawn.tag {
      Some(_) => drawn.tag
      None =>
        if line || round {
          Some({ curve: ci, segment: 0, piece: 0, pieces: 1, })
        } else {
          None
        }
    }
    // What piece `piece` of `pieces` proves.
    let coverage = (piece : Int32, pieces : Int32) => {
      if ts.is_empty() {
        whole
      } else if analytic {
        Some(Piece::{ curve: ci, segment: 0, piece, pieces, })
      } else {
        None
      }
    }
    let add = (
      seg : @values.Seg2,
      piece : Int32,
      pieces : Int32,
      first : Bool,
      last : Bool,
    ) => {
      let (a, b) = match endpoints {
        Some((a, b)) =>
          (
            if first {
              Some(a)
            } else {
              None
            },
            if last {
              Some(b)
            } else {
              None
            },
          )
        None => (None, None)
      }
      let u = corners.node(seg.start(), a)
      let v = corners.node(seg.end(), b)
      edges.push({
        seg,
        u,
        v,
        id,
        // Pieces split by other curves keep their free-form segment's tag, so a loop that turns
        // at the crossing gets the exact sub-segment up to the true crossing (`restore_exact`)
        // rather than the polyline chord to it (#17462). A run that starts or stops at such a
        // crossing is never the whole segment there: it does not run from the segment's start
        // to its end.
        tag: drawn.tag,
        coverage: coverage(piece, pieces),
        analytic,
        curve: ci,
      })
    }
    match sh {
      Line(a~, b~) => {
        let ps = [a, ..ts.map(t => sh.point(t)), b]
        let pieces = ps.length() - 1
        if analytic && !ts.is_empty() {
          given.expected[ci] = [pieces]
        }
        for piece in 0..<pieces {
          let p = ps[piece]
          let q = ps[piece + 1]
          if p.dist(q) > MERGE_TOL {
            add(Line(a=p, b=q), piece, pieces, piece == 0, piece + 1 == pieces)
          }
        }
      }
      Round(c~, r~, start~, sweep~) => {
        let full = sweep >= TAU - 1.0e-12
        if full && ts.is_empty() {
          let linked = d.curves.get(ci) is Some({ linked: true, .. })
          if whole_circles.any(w => {
              (linked || w.2) && same_circle(c, r, w.0, w.1, tol)
            }) {
            continue
          }
          whole_circles.push((c, r, linked))
          loops.push(
            IslandLoop::new(
              @values.Loop2::circle(c, r),
              [id],
              [],
              -1 - ci,
              if given.complete {
                Some([id])
              } else {
                None
              },
              (0, ci, 0),
            ),
          )
          continue
        }
        let bounds = if full {
          [..ts, ts.get(0).unwrap_or(0.0) + TAU]
        } else {
          [0.0, ..ts, sweep]
        }
        let pieces = bounds.length() - 1
        if analytic && !ts.is_empty() {
          given.expected[ci] = [pieces]
        }
        for piece in 0..<pieces {
          let t0 = bounds[piece]
          let t1 = bounds[piece + 1]
          if (t1 - t0) * r <= MERGE_TOL {
            continue
          }
          add(
            Arc(center=c, radius=r, start=start + t0, sweep=t1 - t0),
            piece,
            pieces,
            !full && piece == 0,
            !full && piece + 1 == pieces,
          )
        }
      }
    }
  }
  edges
}

///|
/// Makes points of the pieces too short to be edges, among `n` nodes. Returns whether any piece
/// went.
fn collapse_short(n : Int32, edges : Array[Edge], tol : Double) -> Bool {
  // A piece no longer than the end join tolerance that runs beside another piece between the
  // same two nodes is a point: its ends become one node. A split next to where a line touches
  // an arc leaves such pairs, and the hairline face they close hides the profile around them
  // (#14512). A short piece with no such partner is a gap the sketch keeps open, so it stays.
  let between : Map[(Int32, Int32), Int32] = Map([])
  for e in edges {
    let key = ordered(e.u, e.v)
    between[key] = between.get(key).unwrap_or(0) + 1
  }
  let short = Array::makei(n, i => i)
  let count = edges.length()
  edges.retain(e => {
    let length = match e.seg {
      Line(a~, b~) => a.dist(b)
      Arc(radius~, sweep~, ..) => radius * sweep.abs()
      _ => @double.infinity
    }
    if length > ENDPOINT_JOIN_TOL ||
      e.u == e.v ||
      between.get(ordered(e.u, e.v)).unwrap_or(0) < 2 {
      return true
    }
    @union_find.union(short, e.u, e.v)
    false
  })
  for e in edges {
    e.u = @union_find.find(short, e.u)
    e.v = @union_find.find(short, e.v)
  }
  // A line or short arc whose ends merged into one node within `tol` is a zero-length self-loop
  // (such as a micro-step between MERGE_TOL and tol): left in the graph, its two half-edges
  // break the face walk around the enclosing loop. Longer self-loops (a full circle cut at one
  // point, or a lone piece > tol bridged only by ENDPOINT_JOIN_TOL) stay.
  edges.retain(e => {
    e.u != e.v ||
    (match e.seg {
      Line(a~, b~) => a.dist(b) > tol
      Arc(radius~, sweep~, ..) =>
        (sweep.abs() >= TAU - 1.0e-6 && radius > MERGE_TOL) ||
        radius * sweep.abs() > tol
      _ => true
    })
  })
  edges.length() != count
}

///|
/// Which edges stay in the graph: of pieces lying on top of each other between the same two
/// nodes (a side drawn onto a projected edge, which the solver puts there only up to
/// round-off), the first, so the earliest curve in sketch order names the shared edge, as when
/// the pieces lie exactly on each other. Kept both, they would bound a sliver of no area, and
/// the round-off in their directions would make the turns at their ends disagree, so the
/// regions on both sides would be lost (#635). Each piece left out is given as the kept piece
/// it lies on, so the curve it belongs to still bounds the regions beside it (#20503).
fn without_overlaps(edges : Array[Edge], tol : Double) -> Array[Int32?] {
  // Between the same nodes, two pieces of lines run along one path, and so do two pieces of
  // arcs or circles on one circle through the same middle (not the two halves of a circle). A
  // line and an arc never do, nor does a sampled piece of a free-form curve: a chord and its
  // curve bound a region, however thin.
  let same_path = (a : Edge, b : Edge) => {
    if !(a.analytic && b.analytic) {
      return false
    }
    match (a.seg, b.seg) {
      (Line(..), Line(..)) => true
      (Arc(center~, radius~, ..), Arc(center=c2, radius=r2, ..)) =>
        same_circle(center, radius, c2, r2, tol) &&
        a.seg.mid().dist(b.seg.mid()) <= 2.0 * tol
      _ => false
    }
  }
  let kept : Map[(Int32, Int32), Array[Int32]] = Map([])
  edges.mapi((i, e) => {
    let key = ordered(e.u, e.v)
    if kept.get(key) is Some(between) {
      for k in between {
        if same_path(edges[k], e) {
          return Some(k)
        }
      }
    }
    kept.add_to(key, i)
    None
  })
}

///|
/// Prune dangling edges (any alive edge with an endpoint of degree < 2) in O(N + E) by peeling,
/// returning the final degree of every node over the surviving alive edges.
fn prune_dangling_edges(
  n : Int32,
  edges : Array[Edge],
  alive : Array[Bool],
) -> Array[Int32] {
  let degree = Array::make(n, 0)
  let incident : Array[Array[Int32]] = Array::makei(n, _ => [])
  for i, e in edges {
    if !alive[i] {
      continue
    }
    degree[e.u] += 1
    degree[e.v] += 1
    incident[e.u].push(i)
    if e.v != e.u {
      incident[e.v].push(i)
    }
  }
  let queue = []
  for v, k in degree {
    if k == 1 {
      queue.push(v)
    }
  }
  while queue.pop() is Some(v) {
    for i in incident[v] {
      if !alive[i] {
        continue
      }
      alive[i] = false
      for end in [edges[i].u, edges[i].v] {
        degree[end] -= 1
        if degree[end] == 1 {
          queue.push(end)
        }
      }
    }
  }
  degree
}

///|
/// Takes back the proofs of whole curves that the graph does not bear out.
///
/// A split within an analytic curve is transparent to boundary identity only when its other
/// incident edges were dangling. Collapsed or overlapping edges cannot supply that proof.
/// Complete loop coverage still checks every piece in order.
fn check_coverage(
  d : Drawing,
  edges : Array[Edge],
  alive : Array[Bool],
  degree : Array[Int32],
  unambiguous : Bool,
) -> Unit {
  for i, e in edges {
    if !alive[i] || !e.analytic {
      continue
    }
    guard e.coverage is Some({ curve, piece, pieces, .. }) else { continue }
    let closed = d.curves.get(curve) is Some({ kind: Circle(..), .. })
    if (closed || pieces > 1) &&
      (
        !unambiguous ||
        ((closed || piece > 0) && degree[e.u] != 2) ||
        ((closed || piece + 1 < pieces) && degree[e.v] != 2)
      ) {
      e.coverage = None
    }
  }
}
