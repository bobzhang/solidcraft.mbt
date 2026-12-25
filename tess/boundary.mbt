// `solidcore-tess/src/mesher/mod.rs`: a face's boundary as closed polygons in its surface's
// (u, v): every edge's shared nodes with their parameters from the edge use's own pcurve, the
// loops opened at poles and cut where they wind round a closed surface.

///|
/// A face's loops, and for each loop's segment (from each node on) its edge and the
/// segment's place along it from its start vertex. `reach`: how near a pole a point of
/// the face is taken as one.
priv struct Boundary {
  loops : Array[UvLoop]
  segments : Array[Array[(Int32, Int32)]]
  reach : Double
}

///|
/// The oriented edges of a face, loop by loop.
fn each_use(
  face : @brep.Face,
  f : (@brep.OrientedEdge) -> Unit raise TessError,
) -> Unit raise TessError {
  for l in face.loops {
    if l is Edges(edges~) {
      for oe in edges {
        f(oe)
      }
    }
  }
}

///|
/// Vertices of a face placed so far, before they are filed in a grid.
const FEW_VERTICES : Int32 = 32

///|
/// Face `fi`'s boundary, loop by loop: the shared edge nodes (each edge's last node
/// is the next edge's first) and their parameters on the face's surface. A seam edge's
/// two uses on one face have their own pcurves, so its two sides are told apart. A
/// pcurve that starts a whole period along from where the previous one ended is moved
/// back by it, except in a direction the meeting point is a pole of: there the parameter
/// is free, and the two pcurves' own values are where the boundary runs along the pole
/// from and to.
fn boundary_of(
  b : @brep.Brep,
  fi : Int32,
  face : @brep.Face,
  s : EvalSurface,
  map : Params,
  nodes : Array[Nodes],
  rules : Rules,
) -> Boundary raise TessError {
  let dom = s.domain()
  let named = "face \{fi} (\{kind(face.surface)})"
  let fail = (e : Int32, why : String) => {
    TessError::Failed("\{named}: edge \{e}: \{why}")
  }
  let pcurve_at = (pc : EvalSpline, t : Double) => {
    match pc.derivs(t) {
      Some((q, _)) => Some(map.to_eval({ x: q.x, y: q.y, }))
      None => None
    }
  }
  // How near a pole a node is one: the tolerance of a vertex of the face that lies on
  // a patch side collapsed to within it, not to a point; at most the chord tolerance. A
  // cylinder has no poles, however short.
  let mut reach = 0.0
  if s is Nurbs(_) && !(face.surface is Cylinder(..)) {
    each_use(face, oe => {
      let edge = edge_of(b, oe.edge)
      let v = if oe.forward { edge.vertices.0 } else { edge.vertices.1 }
      guard v >= 0 && v < b.vertices.length() else { return }
      let tol = b.vertices[v].tolerance.fmin(rules.tol)
      if !(tol.is_finite() && tol > reach) {
        return
      }
      guard pcurve_of(oe.pcurve) is Some(pc) else { return }
      let (p0, p1) = pc.interval()
      if pcurve_at(pc, if oe.forward { p0 } else { p1 }) is Some(q) &&
        (s.pole(q, 0, tol) || s.pole(q, 1, tol)) {
        reach = tol
      }
    })
  }
  let poles = s.may_have_pole(reach)
  let pole_along = (q : @values.Vec2, d : Int32) => poles && s.pole(q, d, reach)
  let loops : Array[UvLoop] = []
  let segments : Array[Array[(Int32, Int32)]] = []
  // Each vertex's parameters, from the first edge use of the face to start there, then
  // any other place of the face a later use puts it (the other side of a seam through
  // it).
  let at_vertex : Map[Int32, Array[@values.Vec2]] = Map([])
  // The face's vertices placed so far; past a few, by cell of a grid as fine as the
  // chord tolerance.
  let placed : Array[Int32] = []
  let grid : Map[(Int32, Int32, Int32), Array[Int32]] = Map([])
  let cell = (p : @values.Vec3) => {
    let f = (x : Double) => {
      if rules.tol > 0.0 && rules.tol.is_finite() {
        (x / rules.tol).floor().to_int()
      } else {
        0
      }
    }
    (f(p.x), f(p.y), f(p.z))
  }
  let file = (v : Int32) => {
    let key = cell(b.vertices[v].point)
    match grid.get(key) {
      Some(list) => list.push(v)
      None => grid[key] = [v]
    }
  }
  // Whether an edge of the face joins the two vertices.
  let joined = (v : Int32, w : Int32) => {
    let mut found = false
    each_use(face, oe => {
      let e = b.edges[oe.edge].vertices
      if (e.0 == v && e.1 == w) || (e.0 == w && e.1 == v) {
        found = true
      }
    })
    found
  }
  // Another vertex of the face within the tolerance of both (and of the chord
  // tolerance), and not joined to this one by an edge, is the same point: the record's
  // corners a hair apart are one point of the face, so its loops touch there instead of
  // crossing.
  let same_place = (v : Int32) => {
    let p = b.vertices[v].point
    let tv = b.vertices[v].tolerance.fmax(0.0)
    let mut best : (Double, Int32)? = None
    let look = (w : Int32) => {
      if w == v {
        return
      }
      let d = p.dist(b.vertices[w].point)
      let near = tv.fmax(b.vertices[w].tolerance).fmin(rules.tol)
      if !(d <= near) || joined(v, w) {
        return
      }
      if best is Some((bd, bw)) && (bd < d || (bd == d && bw < w)) {
        return
      }
      best = Some((d, w))
    }
    if placed.length() <= FEW_VERTICES {
      for w in placed {
        look(w)
      }
    } else {
      let (x, y, z) = cell(p)
      for i in -1..<2 {
        for j in -1..<2 {
          for k in -1..<2 {
            if grid.get((x + i, y + j, z + k)) is Some(list) {
              for w in list {
                look(w)
              }
            }
          }
        }
      }
    }
    match best {
      Some((_, w)) => at_vertex.get(w).bind(passes => passes.get(0))
      None => None
    }
  }
  // Each loop's nodes that are another edge's node (see `snap_nodes`).
  let snapped : Array[Array[Bool]] = []
  let mut any_snapped = false
  for l in face.loops {
    guard l is Edges(edges~) else { continue }
    let pts = []
    let uvs = []
    let segs = []
    let shared = []
    // Where the previous edge ended, and the periods its pcurve was moved by.
    let mut end : @values.Vec2? = None
    let shift = FixedArray::make(2, 0.0)
    for oe in edges {
      let edge = edge_of(b, oe.edge)
      let n = nodes[oe.edge]
      let (t0, t1) = edge.interval
      guard pcurve_of(oe.pcurve) is Some(pc) else {
        raise fail(oe.edge, "a malformed pcurve")
      }
      let (p0, p1) = pc.interval()
      let slack = 1.0e-9 *
        (t1 - t0).abs().fmax(t0.abs()).fmax(t1.abs()).fmax(1.0)
      if (p0 - t0).abs() > slack || (p1 - t1).abs() > slack {
        raise fail(
          oe.edge,
          "its pcurve spans [\{p0}, \{p1}], the edge [\{t0}, \{t1}]",
        )
      }
      // The edge's own tolerance: how far its curve may stand off the face.
      let accept = (rules.tol * 10.0).fmax(1.0e-6) + edge.tolerance.fmax(0.0)
      let count = n.points.length()
      let eq = []
      for k in 0..<count {
        // (nodes in the order the loop runs)
        let i = if oe.forward { k } else { count - 1 - k }
        let t = n.params[i]
        guard pcurve_at(pc, t.within(p0, p1)) is Some(q) else {
          raise fail(oe.edge, "its pcurve does not evaluate at t = \{t}")
        }
        guard s.point(q) is Some(on) else {
          raise fail(
            oe.edge,
            "node \{i}: the surface does not evaluate at (\{q.x}, \{q.y})",
          )
        }
        if !(on.dist(n.points[i]) <= accept) {
          raise fail(
            oe.edge,
            "node \{i}: its pcurve is \{on.dist(n.points[i])} mm off the edge at t = \{t}",
          )
        }
        eq.push(q)
      }
      guard eq.length() >= 2 else { raise fail(oe.edge, "no nodes") }
      if end is Some(e) {
        for d in 0..<2 {
          if dom.period_of(d) is Some(per) &&
            !(pole_along(e, d) || pole_along(eq[0], d)) {
            shift[d] = per * round((comp(e, d) - comp(eq[0], d)) / per)
          }
        }
      }
      if shift[0] != 0.0 || shift[1] != 0.0 {
        for i in 0..<count {
          eq[i] = { x: eq[i].x + shift[0], y: eq[i].y + shift[1], }
        }
      }
      let v = if oe.forward { edge.vertices.0 } else { edge.vertices.1 }
      if v >= 0 && v < b.vertices.length() {
        let q = eq[0]
        match at_vertex.get(v) {
          // Agreeing with any earlier pass, not only the first: a vertex on a seam is
          // first met on one side of it, and two later passes on the other side are one
          // point too.
          Some(passes) => {
            let agree = (f : Double, x : Double) => {
              (f - x).abs() <= 1.0e-9 * f.abs().fmax(x.abs()).fmax(1.0)
            }
            let mut found = false
            for f in passes {
              if (agree(f.x, q.x) && agree(f.y, q.y)) ||
                one_place(s, f, q, near=b.vertices[v].tolerance.fmin(rules.tol)) {
                eq[0] = f
                found = true
                break
              }
            }
            if !found {
              passes.push(q)
            }
          }
          None => {
            if same_place(v) is Some(w) &&
              !(pole_along(w, 0) ||
              pole_along(w, 1) ||
              pole_along(q, 0) ||
              pole_along(q, 1)) {
              eq[0] = {
                x: unwrap_near(w.x, q.x, dom.period.0),
                y: unwrap_near(w.y, q.y, dom.period.1),
              }
            }
            at_vertex[v] = [eq[0]]
            placed.push(v)
            if placed.length() == FEW_VERTICES + 1 {
              for w in placed {
                file(w)
              }
            } else if placed.length() > FEW_VERTICES {
              file(v)
            }
          }
        }
      }
      // (not in the original: a pole is the very end of its patch, so that two passes of it
      // from one side meet there)
      for d in 0..<2 {
        if pole_along(eq[0], d) && dom.range_of(1 - d) is Some((lo, hi)) {
          let x = comp(eq[0], 1 - d)
          for side in [lo, hi] {
            if (x - side).abs() <= 1.0e-9 * (hi - lo) {
              eq[0] = with_comp(eq[0], 1 - d, side)
            }
          }
        }
      }
      end = Some(eq[count - 1])
      // The segment from each node on: the edge's own, counted from its start. The
      // edge's last node is the next edge's first.
      let m = count - 1
      for k in 0..<m {
        let i = if oe.forward { k } else { m - k }
        pts.push(n.points[i])
        uvs.push(eq[k])
        segs.push((oe.edge, if oe.forward { k } else { m - 1 - k }))
        let is_shared = !n.snapped.is_empty() && n.snapped.contains(n.params[i])
        any_snapped = any_snapped || is_shared
        shared.push(is_shared)
      }
    }
    let n = uvs.length()
    if poles {
      // Started at a node off the poles whose predecessor is off them too; failing that
      // (a whole sphere's seam in two segments: pole, equator, pole), one whose
      // predecessor is a pole on the same edge.
      let off = (k : Int32) => !s.any_pole(uvs[k], reach)
      let mut start = -1
      for k in 0..<n {
        if off(k) && off((k + n - 1) % n) {
          start = k
          break
        }
      }
      if start < 0 {
        for k in 0..<n {
          if off(k) && segs[(k + n - 1) % n].0 == segs[k].0 {
            start = k
            break
          }
        }
      }
      if start > 0 {
        rotate_left(uvs, start)
        rotate_left(pts, start)
        rotate_left(segs, start)
        rotate_left(shared, start)
      }
    }
    if n >= 2 {
      loops.push({ uv: uvs, pts, })
      segments.push(segs)
      snapped.push(shared)
    }
  }
  if any_snapped {
    share_snapped(dom, loops, snapped)
  }
  { loops, segments, reach, }
}

///|
fn[T] rotate_left(items : Array[T], k : Int32) -> Unit {
  let old = items.copy()
  let n = old.length()
  for i in 0..<n {
    items[i] = old[(i + k) % n]
  }
}

///|
/// Not in the original, which takes the two for different places when they are more than 1e-9
/// apart, and fills a face that crosses itself there leniently: whether two uses' parameters of
/// one vertex are one place of the face, but for `near` on the surface. (The two sides of a
/// seam aren't: half way between them is another point.)
fn one_place(
  s : EvalSurface,
  p : @values.Vec2,
  q : @values.Vec2,
  near~ : Double,
) -> Bool {
  guard s.point(p) is Some(at) && s.point(q) is Some(to) else { return false }
  let middle = @values.Vec2::{ x: 0.5 * (p.x + q.x), y: 0.5 * (p.y + q.y), }
  guard s.point(middle) is Some(half) else { return false }
  at.dist(to) <= near &&
  half.dist(at) <= near &&
  !(s.pole(p, 0, near) || s.pole(p, 1, near))
}

///|
/// A node snapped from another edge is that edge's node, the same point: where the
/// face runs that edge too, the node takes the other's parameters, so the face's
/// boundary passes one point of its (u, v) twice (a pinch) and does not cross itself
/// there.
fn share_snapped(
  dom : Domain,
  loops : Array[UvLoop],
  snapped : Array[Array[Bool]],
) -> Unit {
  for l, flags in snapped {
    for k, flag in flags {
      if !flag {
        continue
      }
      let p = loops[l].pts[k]
      let q = loops[l].uv[k]
      let mut best : (Double, @values.Vec2)? = None
      for m, other in loops {
        for i, r in other.pts {
          if snapped[m][i] || r != p {
            continue
          }
          let w = other.uv[i]
          let d = @det.hypot(w.x - q.x, w.y - q.y)
          if best is Some((bd, _)) && bd <= d {
            continue
          }
          best = Some((d, w))
        }
      }
      if best is Some((_, w)) {
        loops[l].uv[k] = {
          x: unwrap_near(w.x, q.x, dom.period.0),
          y: unwrap_near(w.y, q.y, dom.period.1),
        }
      }
    }
  }
}

///|
/// A face's boundary loops as closed polygons in its surface's (u, v), as the
/// planner triangulates them.
priv struct Polygons {
  /// Each node's (u, v).
  uvs : Array[@values.Vec2]
  /// Each node's 3D point (the shared edge node it stands for).
  fixed : Array[@values.Vec3]
  /// Each loop's nodes: from, to.
  ranges : Array[(Int32, Int32)]
  /// Whether the face was cut along a seam into one period.
  seamed : Bool
}

///|
/// Face loops made closed polygons in (u, v): a loop up a seam to a pole and back
/// down it opened at the pole; a face whose boundary winds round a closed direction
/// cut along a parameter line into one period; a loop from pole to pole and back along
/// one seam opened, and holes moved by whole periods beside the outer loop; and at a
/// pole the free parameter split into the previous node's value and the next one's, so
/// the polygon runs along the collapsed side. The word for why not, where the boundary
/// winds round the surface and cannot be cut.
fn polygons_of(
  s : EvalSurface,
  loops : Array[UvLoop],
  rules : Rules,
  h : Double,
  reach : Double,
) -> Result[Polygons, String] {
  let dom = s.domain()
  let poles = s.may_have_pole(reach)
  let closed = !(dom.period is (None, None))
  let mut projected = loops
  if poles && closed {
    projected = projected.map(l => {
      open_at_pole(s, dom, reach, start_after_pole(s, reach, l))
    })
  }
  let mut wound = -1
  for d in 0..<2 {
    if dom.period_of(d) is Some(per) && loops_wind(projected, d, per) {
      if wound >= 0 {
        return Err("boundary winds around the surface both ways")
      }
      wound = d
    }
  }
  // A face cut along a seam is a long winding strip whose sides are the cut lines and
  // the boundary in turn: Delaunay with sag refinement meshes it.
  let seamed = wound >= 0
  if seamed {
    guard dom.period_of(wound) is Some(per) &&
      cut_loops(s, projected, wound, per, rules, h) is Some(cut) else {
      return Err("boundary winds around the surface")
    }
    projected = cut
  } else if closed {
    if poles {
      projected = projected.map(l => open_pole_to_pole(s, dom, reach, l))
    }
    projected = holes_beside_outer(dom, projected)
  }
  let uvs = []
  let fixed = []
  let ranges = []
  for l in projected {
    let start = uvs.length()
    // A loop with every node within the reach of a collapsed line, though not one point,
    // has no node to split.
    let whole = poles &&
      l.uv.iter().all(q => s.any_pole(q, reach)) &&
      !l.pts.iter().all(p => p.dist(l.pts[0]) <= reach)
    if !poles || whole {
      uvs.append(l.uv)
      fixed.append(l.pts)
    } else {
      split_poles(s, dom, reach, l, uvs, fixed)
    }
    ranges.push((start, uvs.length()))
  }
  Ok({ uvs, fixed, ranges, seamed, })
}

///|
/// At a pole the parameter along the degenerate direction is free: one copy with the
/// previous node's value, one with the next node's. A node that is a pole only within
/// the reach takes a neighbour's value, but not that of a neighbour exactly at the pole,
/// whose value there is free and says nothing of where the boundary runs.
fn split_poles(
  s : EvalSurface,
  dom : Domain,
  reach : Double,
  l : UvLoop,
  uvs : Array[@values.Vec2],
  fixed : Array[@values.Vec3],
) -> Unit {
  let n = l.uv.length()
  for k in 0..<n {
    let q = l.uv[k]
    let p = l.pts[k]
    let d = if s.pole(q, 0, reach) {
      0
    } else if s.pole(q, 1, reach) {
      1
    } else {
      uvs.push(q)
      fixed.push(p)
      continue
    }
    let a = l.uv[(k + n - 1) % n]
    let b = l.uv[(k + 1) % n]
    let exact = s.pole(q, d, 0.0)
    let other = 1 - d
    let same_side = (n : @values.Vec2) => {
      let cq = comp(q, other)
      let cn = comp(n, other)
      let span = match dom.range_of(other) {
        Some((lo, hi)) if (hi - lo).abs() > 0.0 => Some((hi - lo).abs())
        _ => None
      }
      let (diff, limit) = match dom.period_of(other) {
        Some(per) => {
          let rem = (x : Double) => {
            let r = x % per
            if r < 0.0 {
              r + per
            } else {
              r
            }
          }
          let delta = (rem(cq) - rem(cn)).abs()
          (
            delta.fmin(per - delta),
            0.25 *
            (match span {
              Some(w) => w.fmin(per)
              None => per
            }),
          )
        }
        None =>
          match span {
            Some(w) => ((cq - cn).abs(), 0.25 * w)
            None => return cq == cn
          }
      }
      diff < limit
    }
    let free = (n : @values.Vec2) => {
      (!exact && s.pole(n, d, 0.0)) ||
      (!exact && s.pole(n, d, reach) && same_side(n)) ||
      (exact && s.pole(n, d, 0.0) && same_side(n))
    }
    let qa = if free(a) { q } else { with_comp(q, d, comp(a, d)) }
    let qb = if free(b) { q } else { with_comp(q, d, comp(b, d)) }
    uvs.push(qa)
    fixed.push(p)
    if (comp(qa, d) - comp(qb, d)).abs() > 1.0e-12 {
      uvs.push(qb)
      fixed.push(p)
    }
  }
}

///|
/// Each loop is projected on its own, so along a closed direction a hole can come out
/// a whole period away from the outer loop. Every other loop is moved by whole periods
/// to the copy whose middle is nearest the outer loop's (the loop of largest area).
fn holes_beside_outer(dom : Domain, loops : Array[UvLoop]) -> Array[UvLoop] {
  if loops.length() < 2 {
    return loops
  }
  let mut outer = 0
  let mut most = -1.0
  for i, l in loops {
    let a = polygon_area2(l.uv).abs()
    if total_cmp(a, most) >= 0 {
      outer = i
      most = a
    }
  }
  let mut loops = loops
  for d in 0..<2 {
    guard dom.period_of(d) is Some(per) else { continue }
    let middle = (l : UvLoop) => {
      let (lo, hi) = ParamBox::of(l.uv).range(d)
      0.5 * (lo + hi)
    }
    let centre = middle(loops[outer])
    loops = loops.mapi((i, l) => {
      let k = round((middle(l) - centre) / per)
      if i == outer || !k.is_finite() || k == 0.0 {
        l
      } else {
        { ..l, uv: l.uv.map(q => with_comp(q, d, comp(q, d) - k * per)), }
      }
    })
  }
  loops
}

///|
/// A loop through both poles that turns straight back at one of them (a whole sphere
/// bounded by its meridian) retraces that seam once projected, since the periodic
/// parameter carries on unchanged across the pole. The run from the second pole back to
/// the first is moved one period along, whichever way keeps the loop within one period
/// with a positive area: the seam's two uses then lie a period apart.
fn open_pole_to_pole(
  s : EvalSurface,
  dom : Domain,
  reach : Double,
  l : UvLoop,
) -> UvLoop {
  let n = l.uv.length()
  let poles = []
  for k in 0..<n {
    if s.any_pole(l.uv[k], reach) {
      poles.push(k)
    }
  }
  guard poles is [p0, p1] else { return l }
  for d in 0..<2 {
    guard dom.period_of(d) is Some(per) else { continue }
    let near = (a : @values.Vec2, b : @values.Vec2) => {
      (a.x - b.x).abs().fmax((a.y - b.y).abs()) <= 1.0e-9 * per
    }
    if !poles.iter().any(p => near(l.uv[(p + n - 1) % n], l.uv[(p + 1) % n])) {
      continue
    }
    // Along the seam the periodic parameter is constant between the poles.
    let mut any = false
    for sign in [1.0, -1.0] {
      let moved = l.uv.mapi((k, q) => {
        if (k > p1 || k < p0) && k != p0 && k != p1 {
          any = true
          with_comp(q, d, comp(q, d) + sign * per)
        } else {
          q
        }
      })
      if !any {
        break
      }
      // The poles as the planner splits them: one copy at each neighbour's parameter.
      let ring = []
      for k in 0..<n {
        let q = moved[k]
        if k == p0 || k == p1 {
          ring.push(with_comp(q, d, comp(moved[(k + n - 1) % n], d)))
          ring.push(with_comp(q, d, comp(moved[(k + 1) % n], d)))
        } else {
          ring.push(q)
        }
      }
      let (lo, hi) = ParamBox::of(ring).range(d)
      if hi - lo <= per * (1.0 + 1.0e-9) && polygon_area2(ring) > 0.0 {
        return { ..l, uv: moved, }
      }
    }
  }
  l
}

///|
/// A loop that starts at a pole, started instead at the first node past the pole. A
/// node at a pole carries the free parameter of the edge that leaves it, so where the
/// loop goes from one side of a seam to the other across the pole, the parameter jumps
/// on the step into the pole; a loop that started at such a pole would lose the jump.
fn start_after_pole(s : EvalSurface, reach : Double, l : UvLoop) -> UvLoop {
  let n = l.uv.length()
  if n < 2 || !s.any_pole(l.uv[0], reach) {
    return l
  }
  for k in 1..<n {
    if !s.any_pole(l.uv[k], reach) {
      let uv = l.uv.copy()
      let pts = l.pts.copy()
      rotate_left(uv, k)
      rotate_left(pts, k)
      return { uv, pts, }
    }
  }
  l
}

///|
/// A loop with one pole, where it turns straight back along a seam, that winds once
/// around the periodic direction as projected: a half sphere's rim, then its seam down
/// to the pole and up again. The face lies between the seam's two uses a period apart, so
/// the loop is unwrapped from the node after the pole round to the pole, and starts at
/// the node before it. Kept as it was unless the opened loop spans at most a period with
/// a positive area.
fn open_at_pole(
  s : EvalSurface,
  dom : Domain,
  reach : Double,
  l : UvLoop,
) -> UvLoop {
  let n = l.uv.length()
  if n < 4 {
    return l
  }
  for d in 0..<2 {
    guard dom.period_of(d) is Some(per) else { continue }
    if (l.drift(d, per).abs() - per).abs() > per * 1.0e-6 {
      continue
    }
    // The poles where the loop turns straight back along a seam: the nodes either side
    // have the same parameters.
    let turning = []
    for k in 0..<n {
      let a = l.uv[(k + n - 1) % n]
      let b = l.uv[(k + 1) % n]
      if s.any_pole(l.uv[k], reach) &&
        (a.x - b.x).abs().fmax((a.y - b.y).abs()) <= 1.0e-9 * per {
        turning.push(k)
      }
    }
    guard turning is [pole] else { continue }
    // From the node after the pole round to the pole, unwrapped along the way.
    let uv : Array[@values.Vec2] = []
    let pts = []
    for i in 1..<(n + 1) {
      let k = (pole + i) % n
      let q = l.uv[k]
      uv.push(
        match uv.last() {
          Some(p) =>
            {
              x: unwrap_near(q.x, p.x, dom.period.0),
              y: unwrap_near(q.y, p.y, dom.period.1),
            }
          None => q
        },
      )
      pts.push(l.pts[k])
    }
    // The pole's free parameter: its predecessor's (the poles are split from it later).
    uv[n - 1] = with_comp(uv[n - 1], d, comp(uv[n - 2], d))
    let (lo, hi) = ParamBox::of(uv).range(d)
    // Started at the node before the pole, so the loop closes without a jump.
    rotate_left(uv, n - 2)
    rotate_left(pts, n - 2)
    let opened : UvLoop = { uv, pts, }
    if hi - lo <= per * (1.0 + 1.0e-9) &&
      polygon_area2(uv) > 0.0 &&
      !loops_wind([opened], d, per) {
      return opened
    }
  }
  l
}
