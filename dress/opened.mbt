// New in this port, not ported: the outer body and the cavity of a shell put together where the
// cavity's outline in an opened face runs along that face's own edges, or parts it. The original
// takes the one from the other with its boolean (solidcore-ops/src/offset.rs).

///|
/// How near a corner of the cavity lies to one of the body's to be it.
const SAME_CORNER : Double = 1.0e-7

///|
/// The outer body with the cavity taken out, the opened faces cut by the cavity's outline.
/// `along`: pairs of an edge of the outer body and one of the cavity that lies on it, where a
/// step stands on the edge of an opened face. Edges between two opened faces have the cavity's
/// at the same index. `order`: the cavity's walls.
fn joined_along(
  outer : Draft,
  cavity : Draft,
  opened : Array[Int32],
  order : Array[Int32],
  along : Array[(Int32, Int32)],
) -> Draft raise DressError {
  let vertices = outer.vertices.copy()
  let edges = outer.edges.copy()
  let vertex_shift = vertices.length()
  let edge_shift = edges.length()
  vertices.append(cavity.vertices)
  // the corners of the cavity that are the body's own
  let own : Array[Int32] = Array::makei(cavity.vertices.length(), v => {
    v + vertex_shift
  })
  let open_uses = outer.edges.map(_ => 0)
  for i in opened {
    for l in at(outer.faces, i).loops {
      for q in l {
        open_uses[q.edge] = at(open_uses, q.edge) + 1
      }
    }
  }
  let on : Map[Int32, Int32] = Map([])
  for i, n in open_uses {
    if n > 1 {
      on[i] = i
    }
  }
  for pair in along {
    on[pair.0] = pair.1
  }
  // each such edge in up to three pieces: before the cavity, along it, and after it
  let pieces : Map[Int32, (Int32?, (Int32, Bool), Int32?)] = Map([])
  let places : Map[Int32, ((Int32, Double), (Int32, Double), Bool)] = Map([])
  for i, k in on {
    let e = at(outer.edges, i)
    let c = at(cavity.edges, k)
    let curve = e.nurbs.unwrap_or(e.curve)
    let (t0, t1) = e.interval
    let corners = (at(vertices, e.ends.0).point, at(vertices, e.ends.1).point)
    let where_ = (v : Int32) => {
      let p = at(cavity.vertices, v).point
      if (p - corners.0).len() < SAME_CORNER {
        return Some(t0)
      }
      if (p - corners.1).len() < SAME_CORNER {
        return Some(t1)
      }
      guard e.curve is Line(start~, end~) && e.nurbs is None else {
        return None
      }
      let run = end - start
      let t = (p - start).dot(run) / run.dot(run)
      if (p - start - run.scale(t)).len() < SAME_CORNER && t0 < t && t < t1 {
        Some(t)
      } else {
        None
      }
    }
    guard (where_(c.ends.0), where_(c.ends.1)) is (Some(a), Some(b)) else {
      raise NotCovered("a cavity that doesn't cross the opened edge inside it")
    }
    let mut a = a
    let mut b = b
    let whole = e.ends.0 == e.ends.1
    if whole {
      // a closed edge, whole
      guard c.ends.0 == c.ends.1 else {
        raise NotCovered("two opened faces with a curved edge between them")
      }
      a = t0
      b = t1
    }
    let start_of = (k : @brep.Curve, u : (Double, Double), s : Double) => {
      curve_at(k, u.0 + (u.1 - u.0) * s).0
    }
    let other = c.nurbs.unwrap_or(c.curve)
    let same = if whole {
      (start_of(curve, e.interval, 0.3) - start_of(other, c.interval, 0.3)).len() <
      SAME_CORNER
    } else {
      a < b
    }
    // the same way through, evenly
    for s in [0.25, 0.6] {
      let p = curve_at(curve, a + (b - a) * s).0
      let q = start_of(
        other,
        c.interval,
        if whole && !same {
          1.0 - s
        } else {
          s
        },
      )
      guard (p - q).len() < SAME_CORNER else {
        raise NotCovered("two opened faces with a curved edge between them")
      }
    }
    let (low, high) = if same {
      ((c.ends.0, a), (c.ends.1, b))
    } else {
      ((c.ends.1, fmin(a, b)), (c.ends.0, fmax(a, b)))
    }
    if low.1 == t0 {
      own[low.0] = e.ends.0
    }
    if high.1 == t1 {
      own[high.0] = e.ends.1
    }
    places[i] = (low, high, same)
  }
  for e in cavity.edges {
    edges.push({ ..e, ends: (at(own, e.ends.0), at(own, e.ends.1)), })
  }
  for i, place in places {
    let e = at(outer.edges, i)
    let ((v, a), (w, b), same) = place
    let piece = (from : (Double, Int32), to : (Double, Int32)) => {
      edges.push({ ..e, interval: (from.0, to.0), ends: (from.1, to.1), })
      edges.length() - 1
    }
    let before = if a > e.interval.0 {
      Some(piece((e.interval.0, e.ends.0), (a, at(own, v))))
    } else {
      None
    }
    let after = if b < e.interval.1 {
      Some(piece((b, at(own, w)), (e.interval.1, e.ends.1)))
    } else {
      None
    }
    let middle = if before is None && after is None {
      i
    } else {
      piece((a, at(own, v)), (b, at(own, w)))
    }
    pieces[i] = (before, (middle, same), after)
  }
  // which of the cavity's edges are the middles of which
  let middles : Map[Int32, Int32] = Map([])
  for i, k in on {
    middles[k] = i
  }
  let result : Array[DFace] = []
  for i, f in outer.faces {
    if !opened.contains(i) {
      result.push({
        ..f,
        loops: f.loops.map(l => {
          let list : Array[DUse] = []
          for q in l {
            match pieces.get(q.edge) {
              None => list.push(q)
              Some((before, (middle, _), after)) => {
                let run = [before, Some(middle), after]
                let run = if q.forward { run } else { run.rev() }
                for p in run {
                  if p is Some(edge) {
                    list.push(piece_of(f, q, edge, edges))
                  }
                }
              }
            }
          }
          list
        }),
      })
    }
  }
  for i in opened {
    let f = at(outer.faces, i)
    let uses : Array[DUse] = []
    for l in f.loops {
      for q in l {
        match pieces.get(q.edge) {
          None => uses.push(q)
          Some((before, _, after)) =>
            for p in [before, after] {
              if p is Some(edge) {
                uses.push(piece_of(f, q, edge, edges))
              }
            }
        }
      }
    }
    for l in at(cavity.faces, i).loops {
      for q in l {
        if middles.contains(q.edge) {
          continue
        }
        let edge = q.edge + edge_shift
        uses.push({
          edge,
          forward: !q.forward,
          pcurve: match f.surface {
            Plane(..) => plane_pcurve(f.surface, at(edges, edge))
            _ => q.pcurve
          },
        })
      }
    }
    result.append(parts_of(f, uses, edges))
  }
  for i in order {
    let f = at(cavity.faces, i)
    result.push({
      ..f,
      forward: !f.forward,
      loops: f.loops.map(l => {
        l.map(q => {
          guard middles.get(q.edge) is Some(e) &&
            pieces.get(e) is Some((_, (middle, same), _)) else {
            return { ..q, edge: q.edge + edge_shift, }
          }
          let old = at(cavity.edges, q.edge).interval
          let new = at(edges, middle).interval
          let pcurve = match f.surface {
            Plane(..) => plane_pcurve(f.surface, at(edges, middle))
            _ => {
              guard q.pcurve is Spline(points=[a, b], ..) else {
                raise NotCovered(
                  "two opened faces with a curved edge between them",
                )
              }
              ignore(old)
              if same {
                straight2(new, a, b)
              } else {
                straight2(new, b, a)
              }
            }
          }
          { edge: middle, forward: q.forward == same, pcurve, }
        })
      }),
    })
  }
  { tolerance: outer.tolerance, vertices, edges, faces: result, }
}

///|
/// What is left of a face once its outline and the cavity's are these uses, in no order: a face
/// for each part, or none.
fn parts_of(
  f : DFace,
  uses : Array[DUse],
  edges : Array[DEdge],
) -> Array[DFace] raise DressError {
  let start = (q : DUse) => {
    let e = edges[q.edge].ends
    if q.forward {
      e.0
    } else {
      e.1
    }
  }
  let end = (q : DUse) => {
    let e = edges[q.edge].ends
    if q.forward {
      e.1
    } else {
      e.0
    }
  }
  let used = Array::make(uses.length(), false)
  let loops : Array[Array[DUse]] = []
  for s in 0..<uses.length() {
    if at(used, s) {
      continue
    }
    let out : Array[DUse] = []
    let mut k = s
    while !at(used, k) {
      used[k] = true
      out.push(at(uses, k))
      let v = end(at(uses, k))
      let mut next : Int32? = None
      for j, q in uses {
        if start(q) == v {
          guard next is None else {
            raise NotCovered("an opened face whose parts touch at a corner")
          }
          next = Some(j)
        }
      }
      guard next is Some(j) else {
        raise NotCovered("an opened face whose outline doesn't close")
      }
      k = j
    }
    guard k == s else {
      raise NotCovered("an opened face whose outline doesn't close")
    }
    loops.push(out)
  }
  let outer : Array[Array[DUse]] = []
  let holes : Array[Array[DUse]] = []
  for l in loops {
    if (twice_area(l, edges) > 0.0) == f.forward {
      outer.push(l)
    } else {
      holes.push(l)
    }
  }
  if loops.is_empty() {
    return []
  }
  if outer.length() == 1 {
    check_loops_apart([outer[0], ..holes])
  } else {
    for l in outer {
      check_loops_apart([l])
    }
  }
  match (outer, holes) {
    ([one], _) => [{ ..f, loops: [one, ..holes], }]
    ([_, ..], []) => outer.map(l => { ..f, loops: [l], })
    _ => raise NotCovered("an opened face cut into pieces with holes in them")
  }
}

///|
/// Twice the area a loop goes round in a face's parameters, by points along its edges.
fn twice_area(l : Array[DUse], edges : Array[DEdge]) -> Double raise DressError {
  let points : Array[@values.Vec2] = []
  for q in l {
    let (a, b) = at(edges, q.edge).interval
    for k in 0..<16 {
      let s = k.to_double() / 16.0
      let t = if q.forward { a + (b - a) * s } else { b + (a - b) * s }
      points.push(pcurve_at(q.pcurve, t).0)
    }
  }
  let mut sum = 0.0
  for i, p in points {
    let q = at(points, (i + 1) % points.length())
    sum += p.x * q.y - p.y * q.x
  }
  sum
}

///|
/// The use of a piece of an edge, in place of the whole.
fn piece_of(
  f : DFace,
  q : DUse,
  edge : Int32,
  edges : Array[DEdge],
) -> DUse raise DressError {
  if edge == q.edge {
    return q
  }
  let e = at(edges, edge)
  let pcurve = match f.surface {
    Plane(..) => plane_pcurve(f.surface, e)
    _ => {
      guard q.pcurve is Spline(points=[_, _], ..) else {
        raise NotCovered("part of an edge that isn't straight on its face")
      }
      straight2(
        e.interval,
        pcurve_at(q.pcurve, e.interval.0).0,
        pcurve_at(q.pcurve, e.interval.1).0,
      )
    }
  }
  { ..q, edge, pcurve, }
}

///|
/// The edges of the cavity that lie on edges of the outer body in an opened face, as pairs of
/// the body's and the cavity's; not those between two opened faces.
fn Draft::laid_on(
  self : Draft,
  cavity : Draft,
  opened : Array[Int32],
) -> Array[(Int32, Int32)] raise DressError {
  let out : Array[(Int32, Int32)] = []
  for i in opened {
    for l in at(cavity.faces, i).loops {
      for q in l {
        let c = at(cavity.edges, q.edge)
        let (a, b) = (
          at(cavity.vertices, c.ends.0).point,
          at(cavity.vertices, c.ends.1).point,
        )
        let middle = c.middle()
        for r in at(self.faces, i).loops {
          for p in r {
            let (g, h) = self.edge_faces(p.edge)
            if opened.contains(g) && opened.contains(h) {
              continue
            }
            let e = at(self.edges, p.edge)
            if e.nearest(a) < SAME_CORNER &&
              e.nearest(b) < SAME_CORNER &&
              e.nearest(middle) < SAME_CORNER {
              guard !out.iter().any(o => o.0 == p.edge || o.1 == q.edge) else {
                raise NotCovered(
                  "an opened face with two openings along one edge",
                )
              }
              out.push((p.edge, q.edge))
            }
          }
        }
      }
    }
  }
  out
}

///|
/// `TANGENT_CHAIN` of crates/geom/src/mesh.rs, 2 degrees: its cosine.
const TANGENT_CHAIN_COS : Double = 0.99939082701909573

///|
/// The picked faces and every face joined to them smoothly, lowest first (`tangent_face_chain`
/// of crates/doc/src/eval.rs, which reads the normals off the mesh at each edge's middle).
fn Draft::smooth_chain(
  self : Draft,
  picked : Array[Int32],
) -> Array[Int32] raise DressError {
  let chosen = picked.copy()
  let mut k = 0
  while k < chosen.length() {
    let f = at(chosen, k)
    k += 1
    for l in at(self.faces, f).loops {
      for q in l {
        let (a, b) = self.sides_of(q.edge)
        let other = if a == f { b } else { a }
        if !chosen.contains(other) &&
          self.normal_of(f, q.edge).dot(self.normal_of(other, q.edge)) >
          TANGENT_CHAIN_COS {
          chosen.push(other)
        }
      }
    }
  }
  chosen.sort()
  chosen
}
