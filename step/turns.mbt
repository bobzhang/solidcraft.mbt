// New in this port: a thread's crest and root wind round their cylinder many times as one face.
// That is legal, but STEP's cylinder has one turn of angles, and many programs go wrong there: a
// file has such a face cut along the cylinder's seam at each turn.

///|
/// The parameter of a face that runs round its cylinder or cone.
priv struct Winding {
  /// Whether it is v.
  second : Bool
  /// Parameters in order and the angle at each, going on past a turn.
  angles : Array[(Double, Double)]
  /// The angle at a parameter, within half a turn of the one before.
  angle : (Double) -> Double?
  /// How much of the parameter is one tolerance along the surface.
  slack : Double
}

///|
/// Where a loop crosses a cut: at a vertex, or in an edge.
priv enum CutPlace {
  At(Int32)
  In(Int32, Double)
}

///|
priv struct CutCrossing {
  cut : Int32
  place : CutPlace
  /// The other parameter of the face there.
  along : Double
}

///|
/// What cuts a face, and where its loops cross that.
priv struct FaceCuts {
  second : Bool
  cuts : Array[Double]
  crossings : Array[CutCrossing]
  /// How much of the parameter is one tolerance along the surface, and how much a turn.
  slack : Double
  turn : Double
}

///|
/// For an edge that lies on a cut, a seam there already: the side of the cut its face is on, -1
/// for lower parameters. A face is on the left of its loops in (u, v).
fn side_along(
  interval : (Double, Double),
  u : @brep.OrientedEdge,
  second : Bool,
  cut : Double,
  slack : Double,
) -> Int32? {
  let (knots, ctrl) = pcurve_points(u.pcurve)
  let (t0, t1) = interval
  let at = (t : Double) => {
    match spline_point(knots, ctrl, t) {
      Some(p) => {
        let (w, along) = if second { (p.y, p.x) } else { (p.x, p.y) }
        if (w - cut).abs() <= slack {
          Some(along)
        } else {
          None
        }
      }
      None => None
    }
  }
  guard at(t0) is Some(a) && at(0.5 * (t0 + t1)) is Some(_) && at(t1) is Some(z) else {
    return None
  }
  Some(if ((z > a) == u.forward) == second { 1 } else { -1 })
}

///|
/// The angle about the axis of a cylinder or cone, from its x axis.
fn angle_about(s : @brep.Surface, p : Vec3) -> Double? {
  match s {
    Cylinder(frame~, ..) | Cone(frame~, ..) => {
      let d = p - frame.origin
      Some(@det.atan2(d.dot(frame.y_axis), d.dot(frame.x_axis)))
    }
    _ => None
  }
}

///|
/// `a` by whole turns as near `b` as can be.
fn turned_near(a : Double, b : Double) -> Double {
  a + TAU * ((b - a) / TAU).round()
}

///|
/// How a face runs round its axis, `None` when neither of its parameters does that alone.
fn Winding::of(face : @brep.Face, tolerance : Double) -> Winding? {
  guard face.surface is (Cylinder(..) | Cone(..)) &&
    face.nurbs is Some(form) &&
    Net::of(form) is Some(net) else {
    return None
  }
  let (u, v) = net.domain()
  let middle = (r : (Double, Double)) => r.0 + 0.4375 * (r.1 - r.0)
  let along = (second : Bool, t : Double) => {
    if second {
      net.point(middle(u), t)
    } else {
      net.point(t, middle(v))
    }
  }
  let angles_of = (second : Bool) => {
    let ts = if second {
      samples_of(net.v_knots, v, 8)
    } else {
      samples_of(net.u_knots, u, 8)
    }
    let out = []
    for t in ts {
      guard along(second, t) is Some(p) &&
        angle_about(face.surface, p) is Some(a) else {
        return None
      }
      out.push(
        (
          t,
          if out.is_empty() {
            a
          } else {
            turned_near(a, out[out.length() - 1].1)
          },
        ),
      )
    }
    Some(out)
  }
  guard angles_of(false) is Some(au) && angles_of(true) is Some(av) else {
    return None
  }
  let still = (a : Array[(Double, Double)]) => {
    a.iter().all(x => (x.1 - a[0].1).abs() < 1.0e-9)
  }
  let second = if still(au) && !still(av) {
    true
  } else if still(av) && !still(au) {
    false
  } else {
    return None
  }
  let angles = if second { av } else { au }
  let n = angles.length()
  let way = angles[n - 1].1 - angles[0].1
  for i in 1..<n {
    if !((angles[i].1 - angles[i - 1].1) * way > 0.0) {
      return None
    }
  }
  guard along(second, angles[0].0) is Some(p) &&
    face.surface is (Cylinder(frame~, ..) | Cone(frame~, ..)) else {
    return None
  }
  let d = p - frame.origin
  let radius = @det.hypot(d.dot(frame.x_axis), d.dot(frame.y_axis))
  let slack = tolerance / (radius * way.abs()) * (angles[n - 1].0 - angles[0].0)
  guard slack.is_finite() else { return None }
  let angle = (t : Double) => {
    match along(second, t) {
      Some(p) => angle_about(face.surface, p)
      None => None
    }
  }
  Some({ second, angles, angle, slack, })
}

///|
/// The angle at `t`, on from where the parameters begin.
fn Winding::at(self : Winding, t : Double) -> Double? {
  let mut near = self.angles[0].1
  for x in self.angles {
    if x.0 > t {
      break
    }
    near = x.1
  }
  match (self.angle)(t) {
    Some(a) => Some(turned_near(a, near))
    None => None
  }
}

///|
/// The parameters between `lo` and `hi` where the seam is, when there is more than a turn
/// between them.
fn Winding::seams(self : Winding, lo : Double, hi : Double) -> Array[Double] {
  let out = []
  guard self.at(lo) is Some(a) &&
    self.at(hi) is Some(b) &&
    (b - a).abs() > TAU + 1.0e-6 else {
    return out
  }
  let n = self.angles.length()
  let (from, to) = (self.angles[0].1, self.angles[n - 1].1)
  let way = if to > from { 1.0 } else { -1.0 }
  let last = (fmax(from, to) / TAU).ceil()
  let mut k = (fmin(from, to) / TAU).floor()
  while k <= last {
    let seam = k * TAU
    k += 1.0
    for i in 1..<n {
      let (t0, a0) = self.angles[i - 1]
      let (t1, a1) = self.angles[i]
      // (a seam at a sample belongs to the piece before it)
      if !((a0 - seam) * way < 0.0 && (a1 - seam) * way >= 0.0) {
        continue
      }
      let mut x = t0
      let mut y = t1
      if seam != a1 {
        for _ in 0..<100 {
          let m = 0.5 * (x + y)
          if m <= x || m >= y {
            break
          }
          guard self.at(m) is Some(am) else { return [] }
          if (am - seam) * way < 0.0 {
            x = m
          } else {
            y = m
          }
        }
      }
      if y > lo + 10.0 * self.slack && y < hi - 10.0 * self.slack {
        out.push(y)
      }
    }
  }
  out.sort()
  out
}

///|
/// The parameters of an edge to look at its pcurve at: more than one to each knot span.
fn looks(knots : Array[Double], interval : (Double, Double)) -> Array[Double] {
  samples_of(knots.filter(k => k > interval.0), interval, 4)
}

///|
/// Where a face that winds more than once is to be cut, `None` for any other face.
fn face_cuts(b : @brep.Brep, face : @brep.Face) -> FaceCuts? {
  guard Winding::of(face, b.tolerance) is Some(winding) else { return None }
  let { second, slack, .. } = winding
  let (from, to) = (
    winding.angles[0],
    winding.angles[winding.angles.length() - 1],
  )
  let turn = TAU * ((to.0 - from.0) / (to.1 - from.1)).abs()
  // Each loop as points in order: the use, the edge's parameter, and the face's two. The last
  // point of a use is the first of the next.
  let rings = []
  let mut lo = inf
  let mut hi = -inf
  for l in face.loops {
    guard l is Edges(edges~) else { return None }
    let ring = []
    for i, u in edges {
      guard b.edges.get(u.edge) is Some(e) else { return None }
      let (knots, ctrl) = pcurve_points(u.pcurve)
      let ts = looks(knots, e.interval)
      if !u.forward {
        ts.rev_in_place()
      }
      for t in ts {
        guard spline_point(knots, ctrl, t) is Some(p) else { return None }
        let (w, along) = if second { (p.y, p.x) } else { (p.x, p.y) }
        lo = fmin(lo, w)
        hi = fmax(hi, w)
        ring.push((i, t, w, along))
      }
    }
    rings.push(ring)
  }
  guard lo < hi else { return None }
  let cuts = winding.seams(lo, hi)
  guard !cuts.is_empty() else { return None }
  let crossings = []
  for li, ring in rings {
    guard face.loops[li] is Edges(edges~) else { return None }
    let n = ring.length()
    let first = (k : Int32) => k == 0 || ring[k - 1].0 != ring[k].0
    let last = (k : Int32) => k == n - 1 || ring[k + 1].0 != ring[k].0
    for ci, cut in cuts {
      let on_cut = edges.map(u => {
        side_along(b.edges[u.edge].interval, u, second, cut, slack)
      })
      let side = (k : Int32) => {
        let d = ring[k].2 - cut
        if (first(k) || last(k)) && d.abs() <= slack {
          0
        } else if on_cut[ring[k].0] is Some(side) {
          side
        } else if d < 0.0 {
          -1
        } else {
          1
        }
      }
      guard ring.mapi((k, _) => k).iter().find_first(k => side(k) != 0)
        is Some(start) else {
        return None
      }
      let mut before = start
      for j in 1..<(n + 1) {
        let k = (start + j) % n
        if side(k) == 0 {
          continue
        }
        // Between `before` and `k` nothing, or the end of one edge and the start of the next.
        let between = (k - before + n) % n - 1
        if between > 0 {
          let end = (before + 1) % n
          guard between == 2 && last(end) else { return None }
          if side(before) != side(k) {
            let u = edges[ring[end].0]
            let e = b.edges[u.edge]
            crossings.push({
              cut: ci,
              place: At(if u.forward { e.vertices.1 } else { e.vertices.0 }),
              along: ring[end].3,
            })
          }
        } else if side(before) != side(k) {
          // Not from one edge to the next: those share a point.
          guard ring[before].0 == ring[k].0 && before < k else { return None }
          let u = edges[ring[k].0]
          let (knots, ctrl) = pcurve_points(u.pcurve)
          let mut x = ring[before].1
          let mut y = ring[k].1
          let from = side(before).to_double()
          for _ in 0..<100 {
            let m = 0.5 * (x + y)
            if m == x || m == y {
              break
            }
            guard spline_point(knots, ctrl, m) is Some(p) else { return None }
            if ((if second { p.y } else { p.x }) - cut) * from > 0.0 {
              x = m
            } else {
              y = m
            }
          }
          guard spline_point(knots, ctrl, y) is Some(p) else { return None }
          crossings.push({
            cut: ci,
            place: In(u.edge, y),
            along: if second {
              p.x
            } else {
              p.y
            },
          })
        }
        before = k
      }
    }
  }
  Some({ second, cuts, crossings, slack, turn, })
}

///|
/// Knots and homogeneous points without a first and last knot span that are empty but for
/// rounding, as a cut at a knot may leave them: a point no reader can go along.
fn without_empty_ends(
  knots : Array[Double],
  ctrl : Array[HPoint],
) -> (Array[Double], Array[HPoint])? {
  let n = ctrl.length()
  let p = knots.length() - n - 1
  guard p >= 1 && n > p else { return None }
  let (lo, hi) = (knots[p], knots[n])
  let least = 1.0e-12 * fmax(1.0, fmax(lo.abs(), hi.abs()))
  let mut a = lo
  let mut z = hi
  for k in knots {
    if k > a && k <= lo + least {
      a = k
    }
    if k < z && k >= hi - least {
      z = k
    }
  }
  if (a == lo && z == hi) || !(z - a > 0.5 * (hi - lo)) {
    return None
  }
  Some(@nurbs.segment(p, knots, ctrl, a, z)) catch {
    _ => None
  }
}

///|
/// The body with its edges' curves and pcurves without empty ends.
fn without_empty_spans(b : @brep.Brep) -> @brep.Brep {
  let mut some = false
  let edges = b.edges.map(e => {
    let shorter = match e.curve {
      Spline(knots~, points~) =>
        match without_empty_ends(knots, points.map(p => hpoint(p, 1.0))) {
          Some((knots, ctrl)) =>
            Some(@brep.Curve::Spline(knots~, points=ctrl.map(h => h.xyz())))
          None => None
        }
      RationalSpline(knots~, homogeneous~) =>
        match without_empty_ends(knots, homogeneous) {
          Some((knots, homogeneous)) =>
            Some(RationalSpline(knots~, homogeneous~))
          None => None
        }
      _ => None
    }
    match shorter {
      Some(curve) => {
        some = true
        { ..e, curve, }
      }
      None => e
    }
  })
  let faces = b.faces.map(face => {
    let mut own = false
    let loops = face.loops.map(l => {
      match l {
        Edges(edges=uses) =>
          @brep.Loop::Edges(
            edges=uses.map(u => {
              let (knots, ctrl) = pcurve_points(u.pcurve)
              guard without_empty_ends(knots, ctrl) is Some((knots, ctrl)) else {
                return u
              }
              own = true
              let pcurve : @brep.Curve2 = match u.pcurve {
                Spline(..) =>
                  Spline(knots~, points=ctrl.map(h => @values.vec2(h.x, h.y)))
                RationalSpline(..) =>
                  RationalSpline(
                    knots~,
                    homogeneous=ctrl.map(h => @values.vec3(h.x, h.y, h.w)),
                  )
              }
              { ..u, pcurve, }
            }),
          )
        Vertex(..) => l
      }
    })
    if own {
      some = true
      { ..face, loops, }
    } else {
      face
    }
  })
  if some {
    { ..b, edges, faces, }
  } else {
    b
  }
}

///|
/// The body with each face that winds round a cylinder or cone more than once cut at its seam,
/// and the faces that each face became. A face that can't be cut stays whole.
fn at_each_turn(b : @brep.Brep) -> (@brep.Brep, Array[Array[Int32]]) {
  let whole = (b, Array::makei(b.faces.length(), i => [i]))
  let wound = b.faces.map(f => face_cuts(b, f))
  if wound.iter().all(w => w is None) {
    return whole
  }
  // The edges in their parts.
  let vertices = b.vertices.copy()
  let edges : Array[@brep.Edge] = []
  let parts : Array[Array[Int32]] = []
  let ends : Array[Array[(Double, Int32)]] = b.edges.map(_ => [])
  for w in wound {
    guard w is Some({ crossings, .. }) else { continue }
    for c in crossings {
      guard c.place is In(e, t) else { continue }
      let edge = b.edges[e]
      guard CurveEval::of(edge.parameters()).point(t) is Some(point) else {
        return whole
      }
      let tolerance = fmax(edge.tolerance, b.tolerance)
      // Two faces may cut an edge at one place.
      if ends[e].iter().any(x => vertices[x.1].point.dist(point) <= tolerance) {
        continue
      }
      ends[e].push((t, vertices.length()))
      vertices.push({ point, tolerance, })
    }
  }
  for i, edge in b.edges {
    ends[i].sort_by((x, y) => x.0.compare(y.0))
    let own = []
    let mut from = (edge.interval.0, edge.vertices.0)
    for to in [..ends[i], (edge.interval.1, edge.vertices.1)] {
      own.push(edges.length())
      edges.push({
        ..edge,
        interval: (from.0, to.0),
        vertices: (from.1, to.1),
        uses: [],
      })
      from = to
    }
    parts.push(own)
  }
  let faces : Array[@brep.Face] = []
  let became = []
  for i, face in b.faces {
    let loops = face.loops.map(l => {
      match l {
        Edges(edges=uses) => {
          let out : Array[@brep.OrientedEdge] = []
          for u in uses {
            let own = parts[u.edge]
            let n = own.length()
            for k in 0..<n {
              out.push({
                ..u,
                edge: own[if u.forward { k } else { n - 1 - k }],
              })
            }
          }
          @brep.Loop::Edges(edges=out)
        }
        Vertex(..) => l
      }
    })
    let face = { ..face, loops, }
    let own = []
    for piece in cut_face(face, wound[i], ends, vertices, edges, b.tolerance) {
      own.push(faces.length())
      faces.push(piece)
    }
    became.push(own)
  }
  let shells = b.shells.map(s => {
    match s {
      Faces(faces=uses, wires~) => {
        let out : Array[@brep.OrientedFace] = []
        for u in uses {
          for f in became[u.face] {
            out.push({ ..u, face: f, })
          }
        }
        @brep.Shell::Faces(
          faces=out,
          wires=wires.iter().flat_map(w => parts[w].iter()).to_array(),
        )
      }
      Wire(edges=wires) =>
        Wire(edges=wires.iter().flat_map(w => parts[w].iter()).to_array())
      Vertex(..) => s
    }
  })
  for fi, face in faces {
    for li, l in face.loops {
      guard l is Edges(edges=uses) else { continue }
      for position, u in uses {
        edges[u.edge].uses.push({
          face: fi,
          loop_: li,
          position,
          upper: !u.forward,
        })
      }
    }
  }
  ({ ..b, shells, faces, edges, vertices, }, became)
}

///|
/// The pieces of a face whose edges are parted where the cuts are, or the face whole. The cuts
/// are added to `edges`.
fn cut_face(
  face : @brep.Face,
  cuts : FaceCuts?,
  ends : Array[Array[(Double, Int32)]],
  vertices : Array[@brep.Vertex],
  edges : Array[@brep.Edge],
  tolerance : Double,
) -> Array[@brep.Face] {
  guard cuts is Some({ second, cuts, crossings, slack, turn, }) else {
    return [face]
  }
  // What bounds each strip between two cuts, with the parameter where each starts and ends: the
  // two sides of a seam share their vertices.
  let added : Array[@brep.Edge] = []
  let strips : Array[Array[(@brep.OrientedEdge, Double, Double)]] = Array::makei(
    cuts.length() + 1,
    _ => [],
  )
  let start = (u : @brep.OrientedEdge) => {
    let v = if u.edge < edges.length() {
      edges[u.edge].vertices
    } else {
      added[u.edge - edges.length()].vertices
    }
    if u.forward {
      v.0
    } else {
      v.1
    }
  }
  let end = (u : @brep.OrientedEdge) => start({ ..u, forward: !u.forward, })
  // Every cut from side to side of the face, in pairs along it.
  let across : Array[Array[(Double, Int32)]] = cuts.map(_ => [])
  let met : Set[Int32] = Set([])
  for c in crossings {
    let v = match c.place {
      At(v) => v
      In(e, t) => {
        let mut near = ends[e][0]
        for x in ends[e] {
          if (x.0 - t).abs() < (near.0 - t).abs() {
            near = x
          }
        }
        near.1
      }
    }
    across[c.cut].push((c.along, v))
    met.insert(v)
  }
  let holes : Array[Array[@brep.Loop]] = strips.map(_ => [])
  for l in face.loops {
    guard l is Edges(edges=uses) else { return [face] }
    let own = []
    for u in uses {
      let (knots, ctrl) = pcurve_points(u.pcurve)
      let interval = edges[u.edge].interval
      let at = (t : Double) => {
        match spline_point(knots, ctrl, t) {
          Some(p) => if second { p.y } else { p.x }
          None => inf
        }
      }
      let (a, z) = (at(interval.0), at(interval.1))
      let middle = at(0.5 * (interval.0 + interval.1))
      guard a < inf && z < inf && middle < inf else { return [face] }
      let mut strip = 0
      for cut in cuts {
        let above = match side_along(interval, u, second, cut, slack) {
          Some(side) => side > 0
          None => middle > cut
        }
        if above {
          strip += 1
        }
      }
      own.push((strip, if u.forward { (u, a, z) } else { (u, z, a) }))
    }
    if uses.iter().any(u => met.contains(start(u))) {
      own.each(x => strips[x.0].push(x.1))
    } else if own.iter().all(x => x.0 == own[0].0) {
      holes[own[0].0].push(l)
    } else {
      return [face]
    }
  }
  for ci, points in across {
    points.sort_by((x, y) => x.0.compare(y.0))
    guard points.length() >= 2 && points.length() % 2 == 0 else {
      return [face]
    }
    for k in 0..<(points.length() / 2) {
      let (a, z) = (points[2 * k], points[2 * k + 1])
      let (p, q) = (vertices[a.1], vertices[z.1])
      guard a.0 < z.0 && p.point.dist(q.point) > tolerance else {
        return [face]
      }
      let edge = edges.length() + added.length()
      added.push({
        curve: Line(start=p.point, end=q.point),
        nurbs: None,
        interval: (0.0, 1.0),
        vertices: (a.1, z.1),
        tolerance: fmax(p.tolerance, q.tolerance),
        uses: [],
      })
      let at = (along : Double) => {
        if second {
          @values.vec2(along, cuts[ci])
        } else {
          @values.vec2(cuts[ci], along)
        }
      }
      let pcurve = @brep.Curve2::Spline(knots=[0.0, 0.0, 1.0, 1.0], points=[
        at(a.0),
        at(z.0),
      ])
      // Counter-clockwise in (u, v), as a face's outer loop runs.
      let below = !second
      let use_ = (forward : Bool) => {
        ({ edge, forward, pcurve, } : @brep.OrientedEdge)
      }
      strips[ci].push((use_(below), cuts[ci], cuts[ci]))
      strips[ci + 1].push((use_(!below), cuts[ci], cuts[ci]))
    }
  }
  let pieces = []
  let range = if second { face.domain.1 } else { face.domain.0 }
  for s, strip in strips {
    let outer = []
    while strip.pop() is Some(first) {
      let ring = [first.0]
      let mut last = first
      let follows = (z : (@brep.OrientedEdge, Double, Double)) => {
        end(last.0) == start(z.0) && (last.2 - z.1).abs() < 0.25 * turn
      }
      for ;; {
        let next = strip.mapi((k, _) => k).filter(k => follows(strip[k]))
        if follows(first) {
          // (a loop that meets itself isn't looked at)
          guard next.is_empty() else { return [face] }
          break
        }
        guard next is [k] else { return [face] }
        last = strip.remove(k)
        ring.push(last.0)
      }
      outer.push(@brep.Loop::Edges(edges=ring))
    }
    // A hole of which of two pieces it is isn't looked at.
    guard !outer.is_empty() && (holes[s].is_empty() || outer.length() == 1) else {
      return [face]
    }
    let own = (
      if s == 0 {
        range.0
      } else {
        cuts[s - 1]
      },
      if s == cuts.length() {
        range.1
      } else {
        cuts[s]
      },
    )
    let domain = if second {
      (face.domain.0, own)
    } else {
      (own, face.domain.1)
    }
    for l in outer {
      pieces.push({ ..face, domain, loops: [l, ..holes[s]], })
    }
  }
  edges.append(added)
  pieces
}
