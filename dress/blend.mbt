// New in this port, not ported: puts the strips of `blend_straight.mbt` into the body. The
// original's blend engine is solidcore-ops/src/blend.rs over solidcore-blend.

///|
/// The body with the given edges blended: `(pick, edge, cut)`, one per edge.
fn blend_edges(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  curvature~ : Bool = false,
  rolling~ : Bool = false,
  sweep~ : Bool = false,
) -> Dressed raise DressError {
  let draft = Draft::hollow(body)
  let (before, _) = draft.measure()
  let (cuts, under) = if curvature {
    (cuts, 0.0)
  } else {
    draft.at_their_limit(cuts)
  }
  let strip_on : Map[Int32, Int32] = Map([])
  let once : Array[(Int32, Int32, Cut)] = []
  for c in cuts {
    if !strip_on.contains(c.1) {
      strip_on[c.1] = once.length()
      once.push(c)
    }
  }
  let strips = strips_of(draft, once)
  if curvature {
    let known : Array[(Double, Smooth)] = []
    for k, s in strips {
      guard s.cut is Round(_) && s.bent is None && !s.has_pole() else {
        raise NotCovered("a smooth round beside a curved face")
      }
      if s.arc is Some(arc) {
        let (n, _, _) = s.side_values(arc.flat)
        let (m, _, _) = s.side_values(2 - arc.flat)
        guard n.dot(m).abs() < 1.0e-9 else {
          raise NotCovered("a smooth round beside a cone")
        }
      }
      let section = match known.iter().find_first(x => x.0 == s.turn) {
        Some((_, section)) => section
        None => {
          let section = Smooth::of(s.turn)
          known.push((s.turn, section))
          section
        }
      }
      strips[k] = { ..s, smooth: Some(section), }
    }
  }
  if strips.iter().any(s => s.arc is Some(_)) {
    // the original's round makes the whole body anew, no face turned over; a chamfer's walls too
    let round = strips.iter().any(s => s.cut is Round(_))
    for i, f in draft.faces {
      if round || strips.iter().any(s => s.faces.0 == i || s.faces.1 == i) {
        let out = f.facing_out()
        if out.forward != f.forward {
          let loops : Array[Array[DUse]] = []
          for l in out.loops {
            loops.push(rotated(l, l.length() - 1))
          }
          draft.faces[i] = { ..out, loops, }
        }
      }
    }
  }
  let operand = draft.faces.copy()
  let corners = draft.corners()
  for k, s in strips {
    let (a, b) = s.vertices(draft.edges)
    for v in [a, b] {
      s.ends.push(
        strip_end(draft, strips, strip_on, at(corners, v), k, v, sweep~),
      )
    }
  }
  for k, s in strips {
    strips[k] = s.widened()
  }
  // rounds of no length, between two corners whose balls are one
  let short = strips.map(s => s.has_no_length())
  if short.contains(true) {
    return blend_in_two(body, draft, once, short, warning)
  }
  // a face taken whole: the original builds its ridge or point where each corner is a mitre of
  // two ridges at a sharp third (solidcore-ops's blend/taken_whole.rs)
  for s in strips {
    if s.comes_to_a_point() {
      let (a, b) = s.vertices(draft.edges)
      for i, e in draft.edges {
        let here = e.ends.0 == a ||
          e.ends.1 == a ||
          e.ends.0 == b ||
          e.ends.1 == b
        guard !here || draft.convex(i) == Some(true) else { raise too_large() }
      }
    }
  }
  let extents : Array[Extent] = []
  for s in strips {
    extents.push(s.extent())
  }
  let tolerance = BLEND_TOLERANCE * draft.tolerance
  // the new vertices: at a blended corner, one on each edge or face that keeps going
  let placed : Map[(Int32, Int32), Int32] = Map([])
  // where a round is as large as the arc it follows, its two ends on the flat face are one point
  let poles : Map[(Int32, Int32), (Int32, Int32)] = Map([])
  let pole_centers : Map[(Int32, Int32), @values.Vec3] = Map([])
  let side_by_side : Array[(Int32, Int32)] = []
  for s in strips {
    if s.arc is Some(arc) && s.has_pole() {
      let flat = if arc.flat == 0 { s.faces.0 } else { s.faces.1 }
      let (a, b) = s.vertices(draft.edges)
      // one that runs on into another of the same circle has its point too
      let first = match (poles.get((a, -1 - flat)), poles.get((b, -1 - flat))) {
        (None, None) => (a, -1 - flat)
        (Some(p), None) | (None, Some(p)) if pole_centers.get(p) is Some(c) &&
          (c - arc.center).len() <= 1.0e-9 => p
        _ =>
          raise NotCovered(
            "rounds as large as arcs that run on into each other",
          )
      }
      if pole_centers.contains(first) {
        // the original's two rolling balls that stand still in one place stay two faces
        side_by_side.push(first)
      }
      pole_centers[first] = arc.center
      poles[(a, -1 - flat)] = first
      poles[(b, -1 - flat)] = first
    }
  }
  let place = (key : (Int32, Int32), p : @values.Vec3) => {
    let key = poles.get(key).unwrap_or(key)
    match placed.get(key) {
      Some(v) => v
      None => {
        let v = draft.vertex(p, tolerance)
        placed[key] = v
        v
      }
    }
  }
  // where an old edge now starts or ends: by the edge and its old vertex
  let trimmed : Map[(Int32, Int32), Int32] = Map([])
  // the edge across the end of the lone strip at a vertex, for the face it ends on
  let across_at : Map[(Int32, Int32), Int32] = Map([])
  let mitres : Map[Int32, Int32] = Map([])
  let balls : Array[Int32] = []
  let ball_at : Map[Int32, (@values.Vec3, Array[(Int32, Int32)])] = Map([])
  let turns : Map[Int32, Array[(Int32, Int32)]] = Map([])
  // the corners closed by a face of their own: their strips, their ends there, and which of the two
  // cuts the third edge back
  let closings : Map[Int32, Array[(Int32, Int32, Bool)]] = Map([])
  // at a corner of three planes, the edge on from each face
  let peak_edges : Map[(Int32, Int32), Int32] = Map([])
  // caps: at a vertex, the edge across the strip and whether it runs from the shared face, the
  // two edges from its ends to the vertex, and the cap's normal
  let caps : Array[(Int32, Int32, Bool, Int32, Int32, @values.Vec3)] = []
  for k, s in strips {
    let (a, b) = s.vertices(draft.edges)
    for j, v in [a, b] {
      let end = at(s.ends, j)
      let faces = at(corners, v)
      let side_faces = [s.faces.0, s.faces.1]
      let reach = [end.reach.0, end.reach.2]
      let made : Array[Int32] = []
      for side, f in side_faces {
        // the edge between this side's face and the strip's end, or none where that is blended
        let edge = faces
          .iter()
          .filter(c => c.0 == f)
          .map(c => if c.1 == s.edge { c.2 } else { c.1 })
          .head()
        guard edge is Some(edge) else {
          raise Broken("a corner without its face")
        }
        let p = if s.arc is Some(arc) {
          let (a, b) = s.arc_ends(arc, j)
          if side == 0 {
            a
          } else {
            b
          }
        } else {
          s.point(side * 2, at(reach, side))
        }
        if (strip_on.contains(edge) && end.how is Swept) ||
          (!strip_on.contains(edge) && end.how is Closing(trims=false)) {
          // each round's own point on the flat face, or on the third edge run on
          made.push(place((-2 - v, k), p))
        } else if strip_on.contains(edge) ||
          (end.how is Cap(shared~, ..) && shared == side * 2) {
          made.push(place((v, -1 - f), p))
        } else {
          let n = place((v, edge), p)
          trimmed[(edge, v)] = n
          made.push(n)
        }
      }
      end.vertices = (at(made, 0), at(made, 1))
      match end.how {
        Face(face~) => {
          end.outward = j == 0
          end.edge = draft.edge(s.across(j, end.outward, tolerance))
          across_at[(face, v)] = end.edge
        }
        Cap(face~, shared~) => {
          end.outward = j == 0
          end.edge = draft.edge(s.across(j, end.outward, tolerance))
          let (_, d) = {
            let (section, _) = s.section_at(j)
            ((), section.d)
          }
          let on_shared = if shared == 0 {
            end.vertices.0
          } else {
            end.vertices.1
          }
          let on_other = if shared == 0 {
            end.vertices.1
          } else {
            end.vertices.0
          }
          let stub = (from : Int32) => {
            draft.edge({
              curve: Line(
                start=at(draft.vertices, from).point,
                end=at(draft.vertices, v).point,
              ),
              nurbs: None,
              interval: (0.0, 1.0),
              ends: (from, v),
              tolerance,
            })
          }
          let a = stub(on_shared)
          let b = stub(on_other)
          across_at[(if shared == 0 { s.faces.0 } else { s.faces.1 }, v)] = a
          across_at[(face, v)] = b
          // the cap looks back along the strip, or on past it where the blend adds material
          let back = if (j == 1) != s.concave { -d } else { d }
          caps.push((v, end.edge, end.outward == (shared == 0), a, b, back))
        }
        Mitre | Join => {
          // from the third edge to the face between the two strips
          let inner_first = faces
            .iter()
            .any(c => {
              c.0 == s.faces.0 &&
              strip_on.contains(c.1) &&
              strip_on.contains(c.2)
            })
          end.outward = !inner_first
          match mitres.get(v) {
            Some(e) => end.edge = e
            None => {
              end.edge = draft.edge(s.across(j, end.outward, tolerance))
              mitres[v] = end.edge
            }
          }
        }
        Peak(apex~, edges~) => {
          let top = place((-2 - v, -1), apex)
          for side, f in side_faces {
            edges.push(
              peak_edges.get_or_init((v, f), () => {
                draft.edge(straight_edge(draft, at(made, side), top, tolerance))
              }),
            )
          }
          end.edge = at(edges, 0)
        }
        Closing(trims~) => {
          end.outward = j == 0
          end.edge = draft.edge(s.across(j, end.outward, tolerance))
          closings.get_or_init(v, () => []).push((k, j, trims))
        }
        Swept => {
          end.outward = j == 0
          end.edge = draft.edge(s.across(j, end.outward, tolerance))
          turns.get_or_init(v, () => []).push((k, j))
        }
        Ball(center~) => {
          end.outward = j == 0
          end.edge = draft.edge(s.across(j, end.outward, tolerance))
          match ball_at.get(v) {
            Some((_, list)) => list.push((k, j))
            None => {
              balls.push(v)
              ball_at[v] = (center, [(k, j)])
            }
          }
        }
      }
    }
  }
  // the turns, whose edges on the flat faces come between their rounds'
  let swept : Array[(DFace, Double, Taken)] = []
  for v, list in turns {
    guard list is [(k, i), (l, j)] else {
      raise Broken("a turn of other than two rounds")
    }
    let (a, b) = (at(strips, k), at(strips, l))
    let between = shared(a.faces, b.faces)
    let (edge, face, volume, space) = draft.swept_turn(
      v,
      at(draft.vertices, v).point,
      between,
      ((a, i), (b, j)),
      at(corners, v).map(c => c.0),
      tolerance,
    )
    across_at[(between, v)] = edge
    swept.push((face, if a.concave { volume } else { -volume }, space))
  }
  // where one of them ends on the third edge run on: that way from where the edge ends now
  let closed : Array[Closing] = []
  for v, list in closings {
    closed.push(draft.closing(strips, v, list, tolerance))
  }
  let lines : Array[(Int32, Int32)] = []
  for k, s in strips {
    let v0 = at(s.ends, 0).vertices
    let v1 = at(s.ends, 1).vertices
    let x = at(extents, k)
    let a = draft.edge(s.contact(0, x, (v0.0, v1.0), tolerance))
    let b = draft.edge(s.contact(2, x, (v0.1, v1.1), tolerance))
    lines.push((a, b))
  }
  // the old edges cut back
  let cut_back : Map[Int32, Bool] = Map([])
  let gone_arcs : Map[Int32, Bool] = Map([])
  for key, v in trimmed {
    let (id, old) = key
    let e = at(draft.edges, id)
    guard e.curve is Line(start~, end~) && e.nurbs is None else {
      // a curved edge is cut to the part that is left
      let (t, whole) = e.parameter_of(at(draft.vertices, v).point)
      let (t0, t1) = e.interval
      let (interval, ends) = if e.ends.0 == old {
        ((t, t1), (v, e.ends.1))
      } else {
        ((t0, t), (e.ends.0, v))
      }
      let length = interval.1 - interval.0
      guard length > 1.0e-9 || (length > -1.0e-9 && e.curve is Circle(..)) else {
        raise too_large()
      }
      if length <= 1.0e-9 {
        // exactly all of an arc is taken: its two ends become one
        let kept = if e.ends.0 == old { e.ends.1 } else { e.ends.0 }
        gone_arcs[id] = true
        draft.edges[id] = { ..e, ends: (kept, kept), }
        for i, e in draft.edges {
          let one = (w : Int32) => if w == v { kept } else { w }
          draft.edges[i] = { ..e, ends: (one(e.ends.0), one(e.ends.1)), }
        }
        continue
      }
      let left = clipped(whole, interval.0, interval.1)
      draft.edges[id] = if e.nurbs is None {
        { ..e, curve: left, interval, ends, }
      } else {
        { ..e, nurbs: Some(left), interval, ends, }
      }
      cut_back[id] = true
      continue
    }
    let run = end - start
    let t = (at(draft.vertices, v).point - start).dot(run) / run.dot(run)
    let (t0, t1) = e.interval
    draft.edges[id] = if e.ends.0 == old {
      { ..e, interval: (t, t1), ends: (v, e.ends.1), }
    } else {
      { ..e, interval: (t0, t), ends: (e.ends.0, v), }
    }
    cut_back[id] = true
  }
  for id, _ in cut_back {
    let (t0, t1) = at(draft.edges, id).interval
    guard t1 - t0 > 1.0e-9 else {
      if t1 - t0 >= -1.0e-9 && at(draft.edges, id).curve is Line(..) {
        // both take exactly all of it: what is left is closed up below
        continue
      }
      if t1 - t0 < -1.0e-9 {
        // two rounds that take more of the edge between them than there is
        let old = at(body.edges, id).vertices
        for s in strips {
          let ends = at(body.edges, s.edge).vertices
          let meets = (v : Int32) => ends.0 == v || ends.1 == v
          let both = trimmed.contains((id, old.0)) &&
            trimmed.contains((id, old.1))
          if both && (meets(old.0) || meets(old.1)) {
            let m = Draft::hollow(body).edges
            let p = at(m, s.edge).middle()
            // some chamfers that do are built by the original, in turns
            guard s.cut is Round(_) else { raise too_large() }
            // nor is it told of two whose lines cross further in: they can swallow the edge
            guard strips
              .iter()
              .any(o => {
                let ends = at(body.edges, o.edge).vertices
                let far = if meets(old.0) { old.1 } else { old.0 }
                o.edge != s.edge &&
                (ends.0 == far || ends.1 == far) &&
                o.d.cross(s.d).len() < 1.0e-9
              }) else {
              raise too_large()
            }
            raise Refused(
              "the fillet is larger than the faces beside its edges allow, at the edge at (\{decimals(p.x, 3)}, \{decimals(p.y, 3)}, \{decimals(p.z, 3)}): one blend runs inside the band another takes off a face they share",
            )
          }
        }
      }
      raise too_large()
    }
  }
  let faces : Array[DFace] = []
  // the pick each new edge belongs to: a loop starts at its last pick's
  let new_edge_pick : Map[Int32, Int32] = Map([])
  for k, s in strips {
    let (a, b) = at(lines, k)
    for e in [a, b, at(s.ends, 0).edge, at(s.ends, 1).edge] {
      new_edge_pick[e] = k
    }
    for end in s.ends {
      if end.how is Peak(edges~, ..) {
        for e in edges {
          new_edge_pick[e] = k
        }
      }
    }
  }
  let uneven = strips.iter().any(s => s.cut is Flat(a, b) && a != b) &&
    mitres.is_empty()
  // where an arc's contact starts in its wall's parameters
  let wall_uv : Map[Int32, @values.Vec2] = Map([])
  // a hole's rim lies in a blend's way
  let mut crossed = false
  // the flat faces the blends take exactly all of somewhere
  let flats : Array[Int32] = []
  let anew = strips.iter().any(s => s.cut is Flat(_, _)) || !mitres.is_empty()
  for i, f in draft.faces {
    let loops : Array[Array[DUse]] = []
    let mut changed = false
    for l in f.loops {
      // (what comes after an edge that goes follows what comes before it)
      let first = l.iter().take_while(q => gone_arcs.contains(q.edge)).count()
      let l = if first == 0 { l } else { rotated(l, first) }
      let out : Array[DUse] = []
      for p, q in l {
        let old_end = {
          let e = at(body.edges, q.edge)
          if q.forward {
            e.vertices.1
          } else {
            e.vertices.0
          }
        }
        match strip_on.get(q.edge) {
          Some(k) => {
            let s = at(strips, k)
            let (a, b) = at(lines, k)
            let edge = if s.faces.0 == i { a } else { b }
            let forward = q.forward != s.reversed
            changed = true
            if f.surface is Plane(..) {
              if !s.has_pole() {
                out.push({
                  edge,
                  forward,
                  pcurve: plane_pcurve(f.surface, at(draft.edges, edge)),
                })
              }
            } else {
              // between the new ends of the wall's edges on either side
              let count = l.length()
              let end_of = (u : DUse, last : Bool) => {
                let (t0, t1) = at(draft.edges, u.edge).interval
                let t = if u.forward == last { t1 } else { t0 }
                pcurve_at(u.pcurve, t).0
              }
              let x = end_of(at(l, (p + count - 1) % count), true)
              let y = end_of(at(l, (p + 1) % count), false)
              let (x, y) = if forward { (x, y) } else { (y, x) }
              wall_uv[k] = x
              let new = at(draft.edges, edge)
              let pcurve = if q.pcurve is Spline(points=[_, _], ..) {
                straight2(new.interval, x, y)
              } else {
                beside_arc(
                  f.surface,
                  at(draft.edges, q.edge),
                  q.pcurve,
                  new,
                  x,
                  y,
                )
              }
              out.push({ edge, forward, pcurve, })
            }
          }
          None =>
            if gone_arcs.contains(q.edge) {
              changed = true
            } else if cut_back.contains(q.edge) {
              let e = at(draft.edges, q.edge)
              let pcurve = if f.surface is Plane(..) {
                plane_pcurve(f.surface, e)
              } else {
                recut(q.pcurve, e.interval) catch {
                  // one that runs on past what the wall had of it
                  NotCovered(_) => f.recut_use(q.pcurve, e)
                  e => raise e
                }
              }
              out.push({ ..q, pcurve, })
              changed = true
            } else {
              out.push(q)
            }
        }
        if closed.iter().find_first(c => c.face == i && c.vertex == old_end)
          is Some(c) {
          // that way, seen from whichever end comes first
          guard out.last() is Some(last) else { raise Broken("an empty loop") }
          let first = last.end(draft)
          for edge in c.way(draft, first) {
            let e = at(draft.edges, edge)
            guard out.last() is Some(last) else {
              raise Broken("an empty loop")
            }
            let here = last.end(draft)
            out.push({ edge, forward: e.ends.0 == here, pcurve: f.laid(e), })
          }
          changed = true
        }
        if across_at.get((i, old_end)) is Some(edge) {
          let e = at(draft.edges, edge)
          let next = at(l, if p + 1 == l.length() { 0 } else { p + 1 })
          guard out.last() is Some(last) else { raise Broken("an empty loop") }
          let here = last.end(draft)
          let start = match strip_on.get(next.edge) {
            // the blended edge itself, whose place its contact line takes
            Some(k) => {
              let s = at(strips, k)
              let (a, b) = at(lines, k)
              let u : DUse = {
                ..next,
                edge: if s.faces.0 == i {
                  a
                } else {
                  b
                },
                forward: next.forward != s.reversed,
              }
              u.start(draft)
            }
            None => next.start(draft)
          }
          guard start == (if e.ends.0 == here { e.ends.1 } else { e.ends.0 }) else {
            raise Broken("a corner that doesn't close")
          }
          out.push({ edge, forward: e.ends.0 == here, pcurve: f.laid(e), })
        }
      }
      if anew {
        let mut best = (-1, 0)
        for p, q in out {
          if new_edge_pick.get(q.edge) is Some(k) && k > best.0 {
            best = (k, p)
          }
        }
        // a hole's rim is a whole loop of one edge
        guard out.length() >= 2 || out.length() == l.length() else {
          raise too_large()
        }
        loops.push(rotated(out, best.1))
      } else {
        loops.push(out)
      }
    }
    if changed &&
      (
        f.surface is Plane(..) ||
        strips.iter().any(s => s.arc is Some(_) || s.bent is Some(_))
      ) {
      if draft.is_pressed({ ..f, loops, }) {
        flats.push(i)
      } else if !(loops_apart(loops, 32) || loops_apart(loops, 256)) {
        // wider than the face, or over a hole in it
        check_loops_apart([at(loops, 0)])
        crossed = true
      }
    }
    let made : DFace = { ..f, loops, }
    faces.push(if changed { made.reaching() } else { made })
  }
  let in_a_row = (arc : Arc, s : Strip) => {
    let flat = if arc.flat == 0 { s.faces.0 } else { s.faces.1 }
    let old = at(body.edges, s.edge).vertices
    poles.get((old.0, -1 - flat)) is Some(p) && side_by_side.contains(p)
  }
  for k, s in strips {
    let face = match s.arc {
      Some(arc) =>
        s.arc_face(
          arc,
          (at(operand, s.faces.0), at(operand, s.faces.1)),
          wall_uv.get(k).unwrap_or(v2(0.0, 0.0)),
          at(lines, k),
          draft.edges,
          rolling=rolling || in_a_row(arc, s),
        )
      None => s.face(at(extents, k), at(lines, k), draft.edges)
    }
    faces.push(
      if anew && s.cut is Round(_) && !s.has_pole() {
        { ..face, loops: face.loops.map(l => rotated(l, 3)), }
      } else {
        face
      },
    )
  }
  for c in caps {
    let (v, across, from_shared, a, b, normal) = c
    let corner = at(draft.vertices, v).point
    let p = at(draft.vertices, at(draft.edges, a).ends.0).point
    let q = at(draft.vertices, at(draft.edges, b).ends.0).point
    let u_axis = unit_of(p - corner)
    let surface : @brep.Surface = Plane(
      origin=corner,
      u_axis~,
      v_axis=normal.cross(u_axis),
    )
    let lay = (edge : Int32, forward : Bool) => {
      let u : DUse = {
        edge,
        forward,
        pcurve: plane_pcurve(surface, at(draft.edges, edge)),
      }
      u
    }
    // from the shared face's end across, up to the vertex and back, or the other way round
    let loop_ = if (q - p).cross(corner - p).dot(normal) > 0.0 {
      [lay(across, from_shared), lay(b, true), lay(a, false)]
    } else {
      [lay(across, !from_shared), lay(a, true), lay(b, false)]
    }
    faces.push({
      surface,
      nurbs: None,
      domain: around([loop_]),
      loops: [loop_],
      forward: true,
      from: Corner(v),
    })
  }
  let mut expected = before
  for c in closed {
    let (face, more) = c.built(draft, strips)
    faces.push(face)
    expected += more
  }
  for s in strips {
    let v = s.volume()
    expected = if s.concave { expected + v } else { expected - v }
  }
  let taken : Array[Taken] = []
  for v in balls {
    guard ball_at.get(v) is Some((center, list)) else {
      raise Broken("a ball without its rounds")
    }
    let (face, gone, space) = ball_of(draft, strips, corners, v, center, list)
    taken.push(space)
    faces.push(face)
    expected = if face.forward { expected - gone } else { expected + gone }
  }
  for t in swept {
    let (face, more, space) = t
    faces.push(face)
    taken.push(space)
    expected += more
  }
  let built = { ..draft, faces, }
  // first what says more, and says it exactly
  let taken = [..strips.map(s => s.taken()), ..taken]
  if flats.is_empty() {
    built.check_clear(taken)
  } else {
    let clear = built.pressed(flats, in_place=true)
    clear.check_clear(built.taken_beside(clear, taken))
  }
  guard !crossed else { raise too_large() }
  let built = if uneven {
    built.reordered(ends_remade(built, body, strips))
  } else if anew {
    built.reordered(built.walk_order(walk_start(built, strips, body)))
  } else {
    built
  }
  let built = if flats.is_empty() {
    built
  } else {
    let at_faces : Array[Int32] = []
    for i in flats {
      let from = at(faces, i).from
      guard place_of(built.faces, f => f.from == from) is Some(k) else {
        raise Broken("a face without its place")
      }
      at_faces.push(k)
    }
    built.pressed(at_faces)
  }
  let built = if under == 0.0 {
    built
  } else {
    // a chamfer `d` back beside a square edge takes d^2 / 2 (length - k d), its mitred ends
    // coming nearer as it grows; `k` is as at the limit
    expected = before
    for s in strips {
      guard s.cut is Flat(limit, _) else { raise too_large() }
      let e = at(body.edges, s.edge).vertices
      let length = (at(body.vertices, e.1).point - at(body.vertices, e.0).point).len()
      let d = limit - under
      let k = (length - s.volume() / (0.5 * limit * limit)) / limit
      expected -= 0.5 * d * d * (length - k * d)
    }
    built.chamfers_out(under)
  }
  // (the curves of the body's own that end there lie on a round wall to its tolerance only)
  let mut slack = 1.0e-9 * before.abs()
  for s in strips {
    slack += s.slack_across()
  }
  // Walls a hair off tangent leave a sliver along the edge between them that the blend takes with
  // it: about a point of that edge it has no volume, about the first vertex it can have more than
  // the slack.
  let as_due_at_the_edge = () => {
    let bare = Draft::hollow(body)
    let p = at(bare.edges, at(strips, 0).edge).middle()
    let (old, _) = bare.measure(from=p)
    let (new, _) = built.measure(from=p)
    (new - old - (expected - before)).abs() <= slack
  }
  built.checked(warning~, v => {
    (v - expected).abs() <= slack || (as_due_at_the_edge() catch { _ => false })
  })
}

///|
fn too_large() -> DressError {
  NotCovered("a blend larger than the faces beside its edges")
}

///|
fn[T] rotated(items : Array[T], by : Int32) -> Array[T] raise DressError {
  let out : Array[T] = []
  for i in 0..<items.length() {
    out.push(at(items, (i + by) % items.length()))
  }
  out
}

///|
/// The face a body made anew is walked from: the one the last pick's edge ran forward on, or
/// where nothing of that face's boundary is left, the last pick's own strip. (Seen in the
/// bodies SolidCraft makes; the original doesn't state it.)
fn walk_start(
  draft : Draft,
  strips : Array[Strip],
  body : @brep.Brep,
) -> Int32 raise DressError {
  let last = strips.length() - 1
  let s = at(strips, last)
  let face = if s.concave && s.cut is Round(_) { s.faces.1 } else { s.faces.0 }
  let old = body.edges.length()
  let kept = at(draft.faces, face).loops
    .iter()
    .any(l => l.iter().any(q => q.edge < old))
  if kept {
    face
  } else {
    body.faces.length() + last
  }
}

///|
/// The order of the faces when chamfers of two sizes end at flat faces: each face a chamfer
/// ends on is taken out, the last face filling its place, and put at the end; the chamfers come
/// last. (Seen in a body SolidCraft made with one such chamfer; with several it is a guess.)
fn ends_remade(
  draft : Draft,
  body : @brep.Brep,
  strips : Array[Strip],
) -> Array[Int32] {
  let order = Array::makei(body.faces.length(), i => i)
  for s in strips {
    for e in s.ends {
      guard e.how is Face(face~) && order.search(face) is Some(i) else {
        continue
      }
      guard order.pop() is Some(last) else { continue }
      if i < order.length() {
        order[i] = last
      }
      order.push(face)
    }
  }
  for i in body.faces.length()..<draft.faces.length() {
    order.push(i)
  }
  order
}

///|
/// The ball's face at vertex `v`, and the volume between it, its three planes and the corner.
fn ball_of(
  draft : Draft,
  strips : Array[Strip],
  corners : Array[Array[(Int32, Int32, Int32)]],
  v : Int32,
  center : @values.Vec3,
  list : Array[(Int32, Int32)],
) -> (DFace, Double, Taken) raise DressError {
  guard list.length() == 3 && at(strips, at(list, 0).0).cut is Round(radius) else {
    raise Broken("a ball of other than three rounds")
  }
  let concave = at(strips, at(list, 0).0).concave
  let faces = at(corners, v).map(c => c.0)
  faces.sort()
  // the pole: the lowest numbered face square to both others
  let normals : Map[Int32, @values.Vec3] = Map([])
  for f in faces {
    let (_, n) = draft.flat_face(f)
    normals[f] = if concave { -n } else { n }
  }
  let n = f => {
    guard normals.get(f) is Some(n) else {
      raise Broken("a corner without its face")
    }
    n
  }
  let mut pole : Int32? = None
  for f in faces {
    if pole is None &&
      faces.iter().all(g => g == f || n(f).dot(n(g)).abs() < 1.0e-12) {
      pole = Some(f)
    }
  }
  guard pole is Some(a) else {
    raise NotCovered("a ball at a corner that isn't square to one of its faces")
  }
  let rest = faces.filter(f => f != a)
  let (b, c) = (at(rest, 0), at(rest, 1))
  let (b, c) = if n(a).dot(n(b).cross(n(c))) < 0.0 { (b, c) } else { (c, b) }
  let arc = (f : Int32, g : Int32) => {
    let mut found : (Int32, Bool)? = None
    for pair in list {
      let s = at(strips, pair.0)
      let e = at(s.ends, pair.1)
      if s.faces == (f, g) {
        found = Some((e.edge, e.outward))
      } else if s.faces == (g, f) {
        found = Some((e.edge, !e.outward))
      }
    }
    guard found is Some(x) else { raise Broken("a ball without its arc") }
    x
  }
  let face = ball_face(
    v,
    center,
    radius,
    [n(a), n(b), n(c)],
    [arc(a, b), arc(b, c), arc(c, a)],
    concave,
  )
  let turn = @det.atan2(n(b).cross(n(c)).len(), n(b).dot(n(c)))
  let kite = radius * radius * @det.sin(0.5 * turn) / @det.cos(0.5 * turn)
  (
    face,
    radius * kite - turn * radius * radius * radius / 3.0,
    ball_taken(center, radius, [n(a), n(b), n(c)], faces),
  )
}

///|
/// A flat face's loops neither cross themselves nor each other, and its holes are in it.
fn check_loops_apart(loops : Array[Array[DUse]]) -> Unit raise DressError {
  // curves that leave a corner at a small angle can seem to cross where the steps are long
  guard loops_apart(loops, 32) || loops_apart(loops, 256) else {
    raise too_large()
  }
}

///|
/// The same with so many steps along each curved edge.
fn loops_apart(
  loops : Array[Array[DUse]],
  fine : Int32,
) -> Bool raise DressError {
  let segments : Array[(Int32, Int32, @values.Vec2, @values.Vec2)] = []
  let counts : Array[Int32] = []
  for i, l in loops {
    let points : Array[@values.Vec2] = []
    for n, q in l {
      let knots = pcurve_breaks(q.pcurve)
      let a = at(knots, 0)
      let b = at(knots, knots.length() - 1)
      let steps = if q.pcurve is Spline(points=p, ..) && p.length() == 2 {
        1
      } else {
        fine
      }
      for k in 0..<steps {
        let s = k.to_double() / steps.to_double()
        let t = if q.forward { a + (b - a) * s } else { b + (a - b) * s }
        let (p, _) = pcurve_at(q.pcurve, t)
        points.push(p)
      }
      // over a pole the next one starts at another place of the parameters
      let next = at(l, (n + 1) % l.length())
      let its = pcurve_breaks(next.pcurve)
      let from = if next.forward { 0 } else { its.length() - 1 }
      let (end, _) = pcurve_at(q.pcurve, if q.forward { b } else { a })
      let (start, _) = pcurve_at(next.pcurve, at(its, from))
      if fmax((end.x - start.x).abs(), (end.y - start.y).abs()) > 1.0e-3 {
        points.push(end)
      }
    }
    guard points.length() >= 3 && points.length() <= 12000 else {
      raise NotCovered("a face boundary too fine to check")
    }
    counts.push(points.length())
    for k in 0..<points.length() {
      let next = at(points, (k + 1) % points.length())
      segments.push((i, k, at(points, k), next))
    }
  }
  guard segments.length() <= (if fine > 32 { 12000 } else { 6000 }) else {
    raise NotCovered("a face boundary too fine to check")
  }
  for x in 0..<segments.length() {
    let (i, k, a, b) = at(segments, x)
    for y in (x + 1)..<segments.length() {
      let (j, m, c, d) = at(segments, y)
      if i == j && (m == k + 1 || (k == 0 && m + 1 == at(counts, i))) {
        continue
      }
      if segments_meet(a, b, c, d) {
        return false
      }
    }
  }
  for i in 1..<loops.length() {
    guard segments.iter().find_first(s => s.0 == i) is Some((_, _, p, _)) else {
      continue
    }
    for j in 0..<loops.length() {
      if j == i {
        continue
      }
      let mut inside = false
      for s in segments {
        let (l, _, a, b) = s
        if l == j &&
          (a.y > p.y) != (b.y > p.y) &&
          p.x < a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x) {
          inside = !inside
        }
      }
      guard inside == (j == 0) else { return false }
    }
  }
  true
}

///|
/// Whether two segments touch or cross.
fn segments_meet(
  a : @values.Vec2,
  b : @values.Vec2,
  c : @values.Vec2,
  d : @values.Vec2,
) -> Bool {
  let side = (p : @values.Vec2, q : @values.Vec2, r : @values.Vec2) => {
    (q.x - p.x) * (r.y - p.y) - (q.y - p.y) * (r.x - p.x)
  }
  let apart = fmax(a.x, b.x) < fmin(c.x, d.x) ||
    fmax(c.x, d.x) < fmin(a.x, b.x) ||
    fmax(a.y, b.y) < fmin(c.y, d.y) ||
    fmax(c.y, d.y) < fmin(a.y, b.y)
  if apart {
    return false
  }
  let s1 = side(a, b, c)
  let s2 = side(a, b, d)
  let s3 = side(c, d, a)
  let s4 = side(c, d, b)
  !((s1 > 0.0 && s2 > 0.0) ||
  (s1 < 0.0 && s2 < 0.0) ||
  (s3 > 0.0 && s4 > 0.0) ||
  (s3 < 0.0 && s4 < 0.0))
}
