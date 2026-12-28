// Surface Chamfer: `round_seam`, `round_to_solid_face`, `one_reference_along_each_seam` of
// crates/doc/src/eval_surface.rs, `sewn_seams`, `sewn_seam_changing_chamfer_side` and
// `check_round_picks` of crates/kernel-solidcore/src, for flat faces and cylinders' walls that
// meet along straight lines and circles. By other means here: the original blends the sewn body
// with its kernel's chamfer; here every face is cut back to where the bevel starts, and flat and
// conical bevels are put between. A bevel's distance is the straight one from the seam, as in
// `chamfer_section.rs`. Not covered: seams along other curves, a line that meets an arc at an
// angle, faces that leave an arc at a slant, bevels larger than the faces beside them (the
// original names the largest that fits), and extending a surface to the other.

///|
/// How far a bevel reaches along the two faces beside a seam.
pub(all) enum BevelSide {
  /// As far along both.
  Equal
  /// So far along the second.
  Distance(Double)
  /// At this angle (radians) to the first.
  Angle(Double)
}

///|
/// Two surfaces bevelled where they meet.
pub(all) struct SeamBevel {
  /// The two surfaces trimmed by each other and sewn, over them (operands 0 and 1).
  sewn : Made
  /// Over `sewn` (operand 0): both cut back and sewn to the bevels.
  both : Made
  /// The first cut back and sewn to the bevels.
  first : Made
  /// The bevels of each seam alone.
  bevels : Array[Made]
  /// One of them ends at a slant along a cubic, with the point both its feet are square to past
  /// one of the faces: the app's is a little different.
  rough : Bool
  /// Such an end runs a little over its own side: the app's check refuses some of them.
  over : Bool
}

///|
/// An edge of a seam: the face of the first surface at it and that of the second, how far the
/// bevel reaches along each, and which seam it is of.
priv struct SeamEdge {
  edge : Int32
  faces : (Int32, Int32)
  mut reach : (Double, Double)
  mut seam : Int32
}

///|
/// What a net's seams need to be cut back.
priv struct Bevelling {
  net : Net
  seams : Array[SeamEdge]
  /// The new corner of a face where it had this vertex.
  corners : Map[(Int32, Int32), Int32]
  /// Where another edge ends now: its parameter and the new vertex at its start and end.
  cuts : Map[Int32, ((Double, Int32)?, (Double, Int32)?)]
  /// How many corners of faces ask for each of those cuts.
  asked : Map[(Int32, Int32), Int32]
  /// The edges square to a seam's end where a face runs on past it.
  squares : Map[(Int32, Int32), Int32]
  /// The way the edge beside a seam runs where the face's new corner is, back to the seam,
  /// and whether that edge is straight.
  sides : Map[(Int32, Int32), (@values.Vec3, Bool)]
  /// A face of the first surface runs on past a seam's end.
  mut past : Bool
}

///|
fn seam_too_large() -> SurfacesError {
  NotCovered("a bevel larger than the faces beside it")
}

///|
/// The surfaces cut by each other, each keeping the side its point is on, and sewn; each face
/// is that of its operand.
fn sewn_pair(
  a : @brep.Brep,
  b : @brep.Brep,
  at_a : @values.Vec3,
  at_b : @values.Vec3,
  extend_ : Bool,
) -> Made raise SurfacesError {
  let (ta, tb) = mutual_trim(a, b, Side(at_a), Side(at_b), extend_)
  let raw = stitch([ta.body, tb.body], 0.0)
  let faces = raw.faces.map(h => {
    guard h.origins is [Face(operand~, face~)] else {
      raise Broken("a sewn face from nowhere")
    }
    let own = at((if operand == 0 { ta } else { tb }).faces, face)
    let origins = own.origins.map(o => {
      match o {
        Face(face~, ..) => @brep.FaceOrigin::Face(operand~, face~)
        o => o
      }
    })
    ({ ..own, origins, } : @brep.FaceHistory)
  })
  { ..raw, faces, }
}

///|
/// Which of the two surfaces each face of `sewn` is of.
fn operand_of(sewn : Made, face : Int32) -> Int32 raise SurfacesError {
  for o in at(sewn.faces, face).origins {
    if o is Face(operand~, ..) {
      return operand
    }
  }
  raise Broken("a sewn face from nowhere")
}

///|
/// The edges between a face of one surface and a face of the other, those that share a vertex
/// one seam: `sewn_seams`.
fn Net::seam_edges(
  self : Net,
  sewn : Made,
) -> Array[SeamEdge] raise SurfacesError {
  let beside : Array[Array[Int32]] = self.edges.map(_ => [])
  for i, f in self.faces {
    for l in f.loops {
      for u in l {
        at(beside, u.edge).push(i)
      }
    }
  }
  let out : Array[SeamEdge] = []
  for e, fs in beside {
    guard fs is [f, g] && f != g else { continue }
    let (of, og) = (operand_of(sewn, f), operand_of(sewn, g))
    if of != og {
      let faces = if of == 0 { (f, g) } else { (g, f) }
      out.push({ edge: e, faces, reach: (0.0, 0.0), seam: out.length(), })
    }
  }
  for ;; {
    let mut changed = false
    for s in out {
      let (a, b) = at(self.edges, s.edge).ends
      for t in out {
        let (c, d) = at(self.edges, t.edge).ends
        if (a == c || a == d || b == c || b == d) && s.seam < t.seam {
          t.seam = s.seam
          changed = true
        }
      }
    }
    if !changed {
      break
    }
  }
  // numbered in the order of their first edges
  let roots : Array[Int32] = []
  for s in out {
    if !roots.contains(s.seam) {
      roots.push(s.seam)
    }
  }
  for s in out {
    s.seam = roots.search(s.seam).unwrap_or(0)
  }
  out
}

///|
/// The unit direction an edge leaves its vertex `v` in; of a closed one, where it starts.
fn Net::leaves(
  self : Net,
  e : Int32,
  v : Int32,
) -> @values.Vec3 raise SurfacesError {
  let edge = at(self.edges, e)
  let (a, b) = edge.interval
  if edge.ends.0 == v {
    unit_of(curve_at(edge.parameters(), a).1)
  } else {
    unit_of(-curve_at(edge.parameters(), b).1)
  }
}

///|
/// The unit direction from the point `t` of edge `e` into face `f`, square to the edge.
fn Net::into(
  self : Net,
  f : Int32,
  e : Int32,
  t : Double,
) -> @values.Vec3 raise SurfacesError {
  let face = at(self.faces, f)
  for l in face.loops {
    for u in l {
      if u.edge == e {
        let (p, d) = curve_at(at(self.edges, e).parameters(), t)
        let d = if u.forward { d } else { -d }
        // loops run counter-clockwise about the surface's own normal
        let n = if face.forward { face.facing(p) } else { -face.facing(p) }
        return unit_of(n.cross(unit_of(d)))
      }
    }
  }
  raise Broken("a face without its seam")
}

///|
fn NEdge::middle(self : NEdge) -> Double {
  (self.interval.0 + self.interval.1) / 2.0
}

///|
/// The face a two-sided bevel's first distance is along at each of `seams`: of the two at an
/// edge the one facing up most (down with `flip`), kept on one side where the seam runs
/// smoothly on over faces they share (`sides_kept_along_chains_tied` of `chamfer_side.rs`). None
/// where nothing but the order the original's sewn body has them in tells them apart.
fn Net::first_faces(
  self : Net,
  seams : Array[SeamEdge],
  flip : Bool,
) -> Array[Int32?] raise SurfacesError {
  let up = if flip { -1.0 } else { 1.0 }
  let first : Array[Int32?] = seams.map(s => {
    let edge = at(self.edges, s.edge)
    let p = curve_at(edge.parameters(), edge.middle()).0
    let (f, g) = s.faces
    let lean = (at(self.faces, f).facing(p) - at(self.faces, g).facing(p)).z *
      up
    // `SIDES_LEAN_APART`
    if lean.abs() <= 1.0e-9 {
      None
    } else if lean > 0.0 {
      Some(f)
    } else {
      Some(g)
    }
  })
  let set = first.map(_ => false)
  for root in 0..<seams.length() {
    if at(set, root) || at(first, root) is None {
      continue
    }
    put(set, root, true)
    let queue = [root]
    let mut next = 0
    while queue.get(next) is Some(i) {
      next += 1
      let s = at(seams, i)
      guard at(first, i) is Some(fi) else { continue }
      let second = if fi == s.faces.0 { s.faces.1 } else { s.faces.0 }
      let (a, b) = at(self.edges, s.edge).ends
      for j, t in seams {
        if at(set, j) {
          continue
        }
        let (g0, g1) = t.faces
        let side = if g0 == fi || g1 == fi {
          fi
        } else if g0 == second {
          g1
        } else if g1 == second {
          g0
        } else {
          continue
        }
        let (c, d) = at(self.edges, t.edge).ends
        for v in [a, b] {
          if (v == c || v == d) &&
            !at(set, j) &&
            self.leaves(s.edge, v).dot(self.leaves(t.edge, v)) <
            -@det.cos(PI / 90.0) {
            put(first, j, Some(side))
            put(set, j, true)
            queue.push(j)
          }
        }
      }
    }
  }
  first
}

///|
/// Three places at most, as the original's words for a point of a seam have it.
fn seam_point(p : @values.Vec3) -> String {
  let mm = (x : Double) => {
    let x = (x * 1000.0).round() / 1000.0 + 0.0
    x.to_string()
  }
  "[\{mm(p.x)}, \{mm(p.y)}, \{mm(p.z)}]"
}

///|
/// How far a bevel reaches along the second face when it leaves the first, `distance` from the
/// seam, at `angle` to its tangent there (`chamfer_section.rs`), in the section square to the
/// seam.
fn Net::by_angle(
  self : Net,
  s : SeamEdge,
  first : Int32,
  distance : Double,
  angle : Double,
) -> Double raise SurfacesError {
  let second = if first == s.faces.0 { s.faces.1 } else { s.faces.0 }
  let edge = at(self.edges, s.edge)
  let t = edge.middle()
  let o = curve_at(edge.parameters(), t).0
  let x = self.into(first, s.edge, t)
  let way = self.into(second, s.edge, t)
  let y = unit_of(way - x.scale(way.dot(x)))
  let flat = (d : @values.Vec3) => v2(d.dot(x), d.dot(y))
  // a wall is cut in its circle: the centre, from the seam, and the radius
  let circle = (f : Int32) => {
    match at(self.faces, f).chart() {
      Flat(_, _, _) => None
      Wall(w) =>
        if !(edge.curve is Line(..)) {
          None
        } else {
          guard w.round is Some((frame, r)) else {
            raise NotCovered("a bevel by its angle beside a free-form wall")
          }
          Some((flat(frame.origin - o), r))
        }
      Bent(_) => raise NotCovered("a bevel beside a spline surface")
    }
  }
  let miss = NotCovered("a chamfer angle that never reaches the other face")
  // the foot on the first face and the unit tangent there, back to the seam
  let (foot, back) = match circle(first) {
    None => (v2(distance, 0.0), v2(-1.0, 0.0))
    Some((c, r)) => {
      guard distance < r else { raise seam_too_large() }
      // the chord from the seam, `distance` long
      let turn = 2.0 * @det.asin(distance / (2.0 * r))
      let turn = if c.y > 0.0 { turn } else { -turn }
      let d = v2(0.0, 0.0) - c
      let (cos, sin) = (@det.cos(turn), @det.sin(turn))
      let p = v2(d.x * cos - d.y * sin, d.x * sin + d.y * cos)
      let across = v2(p.y, -p.x).scale(1.0 / r)
      (c + p, if turn > 0.0 { across } else { across.scale(-1.0) })
    }
  }
  // into the corner
  let side = v2(back.y, -back.x)
  let leave = back.scale(@det.cos(angle)) + side.scale(@det.sin(angle))
  let along = flat(way)
  match circle(second) {
    None => {
      let n = leave.cross2(along)
      guard n.abs() > 1.0e-9 else { raise miss }
      let reach = leave.cross2(foot) / n
      guard reach > 0.0 && along.cross2(foot) / n > 0.0 else { raise miss }
      reach
    }
    Some((c, r)) => {
      let d = foot - c
      let b = d.dot2(leave)
      let root = b * b - (d.dot2(d) - r * r)
      guard root > 0.0 else { raise miss }
      let mut best = @double.infinity
      for k in [-1.0, 1.0] {
        let far = -b + k * root.sqrt()
        let p = foot + leave.scale(far)
        // on the side the face leaves the seam to
        if far > 1.0e-9 && p.dot2(along) > 0.0 {
          best = fmin(best, @det.hypot(p.x, p.y))
        }
      }
      guard best.is_finite() else { raise miss }
      best
    }
  }
}

///|
/// Sets how far the bevel reaches along the faces of each seam.
fn Net::set_reach(
  self : Net,
  seams : Array[SeamEdge],
  distance : Double,
  side : BevelSide,
  flip : Bool,
) -> Unit raise SurfacesError {
  if side is Equal {
    for s in seams {
      s.reach = (distance, distance)
    }
    return
  }
  let set = self.first_faces(seams, flip)
  if set.contains(None) {
    // where one is as far as the other it doesn't matter which is first
    let other = match side {
      Distance(d) => Some(d)
      Angle(angle) => {
        let mut far = Some(distance)
        for s in seams {
          for f in [s.faces.0, s.faces.1] {
            if (self.by_angle(s, f, distance, angle) - distance).abs() > 1.0e-9 {
              far = None
            }
          }
        }
        far
      }
      Equal => Some(distance)
    }
    guard other is Some(d) && (d - distance).abs() <= 1.0e-9 else {
      raise NotCovered(
        "two distances along surfaces that face up alike, which SolidCraft tells apart by how it sewed them,",
      )
    }
  }
  let first = []
  for i, f in set {
    first.push(f.unwrap_or(at(seams, i).faces.0))
  }
  let count = seams.fold(init=0, (n, s) => {
    if s.seam >= n {
      s.seam + 1
    } else {
      n
    }
  })
  if self.faces.length() > 2 {
    for k in 0..<count {
      let own = Array::makei(seams.length(), i => i).filter(i => {
        seams[i].seam == k
      })
      let faces = []
      for i in own {
        for f in [seams[i].faces.0, seams[i].faces.1] {
          if !faces.contains(f) {
            faces.push(f)
          }
        }
      }
      let sides = own.map(i => first[i] == seams[i].faces.0)
      if faces.length() > 2 && sides.contains(true) && sides.contains(false) {
        let edge = at(self.edges, at(seams, at(own, 0)).edge)
        let p = curve_at(edge.parameters(), edge.middle()).0
        let way = if flip { "downward (-Z)" } else { "upward (+Z)" }
        raise Unfit(
          "Surface Chamfer: along the seam through \{seam_point(p)} mm the reference surface (the one whose normal points most \{way}, chosen at each edge of the seam) is one surface at some edges and the other at the rest, so the two distances would swap sides partway along the seam: give `distance` alone for an equal bevel, which builds it",
        )
      }
    }
  }
  for i, s in seams {
    let second = match side {
      Distance(d) => d
      Angle(angle) => self.by_angle(s, at(first, i), distance, angle)
      Equal => distance
    }
    s.reach = if at(first, i) == s.faces.0 {
      (distance, second)
    } else {
      (second, distance)
    }
  }
}

///|
fn SeamEdge::along(self : SeamEdge, face : Int32) -> Double {
  if face == self.faces.0 {
    self.reach.0
  } else {
    self.reach.1
  }
}

///|
/// How far points of face `f` lie from seam edge `e`, straight: from its line, or inside or
/// outside its circle, or along the axis from it.
fn Net::from_seam(
  self : Net,
  f : Int32,
  e : Int32,
) -> ((@values.Vec3) -> Double) raise SurfacesError {
  let edge = at(self.edges, e)
  let form = edge.form()
  let start = plain(at(form.points, 0))
  if edge.curve is Line(..) {
    let way = unit_of(plain(at(form.points, form.points.length() - 1)) - start)
    return p => (p - start).cross(way).len()
  }
  guard form.round() is Some((frame, radius)) else {
    raise NotCovered("bevelling a seam along a curve that is no circle")
  }
  let z = unit_of(frame.x_axis.cross(frame.y_axis))
  match at(self.faces, f).chart() {
    Flat(_, x, y) => {
      guard x.cross(y).cross(z).len() <= 1.0e-9 else {
        raise NotCovered("bevelling an arc beside a face at a slant to it")
      }
      let out = if self.into(f, e, edge.interval.0).dot(start - frame.origin) >
        0.0 {
        1.0
      } else {
        -1.0
      }
      p => ((p - frame.origin).cross(z).len() - radius) * out
    }
    Wall(w) => {
      guard unit_of(w.rise).cross(z).len() <= 1.0e-9 else {
        raise NotCovered("bevelling an arc across a wall")
      }
      p => (p - frame.origin).dot(z).abs()
    }
    Bent(_) => raise NotCovered("a bevel beside a spline surface")
  }
}

///|
/// Where edge `e`, leaving `v`, is `reach` away from the seam that ends there.
fn Net::reach_on(
  self : Net,
  e : Int32,
  v : Int32,
  far : (@values.Vec3) -> Double,
  straight : Bool,
  reach : Double,
) -> Double raise SurfacesError {
  let edge = at(self.edges, e)
  let c = edge.parameters()
  let (a, b) = edge.interval
  let (from, to) = if edge.ends.0 == v { (a, b) } else { (b, a) }
  let at_ = (s : Double) => far(curve_at(c, from + (to - from) * s).0)
  if straight && edge.curve is Line(..) {
    let whole = at_(1.0)
    guard whole > reach * (1.0 + 1.0e-9) else { raise seam_too_large() }
    return from + (to - from) * (reach / whole)
  }
  let mut lo = 0.0
  let mut hi = -1.0
  for i in 1..<=64 {
    let s = i.to_double() / 64.0
    if at_(s) >= reach {
      hi = s
      break
    }
    lo = s
  }
  guard hi > 0.0 && (hi < 1.0 || at_(1.0) > reach * (1.0 + 1.0e-9)) else {
    raise seam_too_large()
  }
  for _ in 0..<80 {
    let s = (lo + hi) / 2.0
    if at_(s) >= reach {
      hi = s
    } else {
      lo = s
    }
  }
  from + (to - from) * hi
}

///|
/// The new corner of face `f` where its loop goes from one use to the next at `v`.
fn Bevelling::corner(
  self : Bevelling,
  f : Int32,
  one : (Int32, SeamEdge?),
  two : (Int32, SeamEdge?),
  v : Int32,
) -> Unit raise SurfacesError {
  let net = self.net
  let old = at(net.vertices, v)
  let new_vertex = (p : @values.Vec3) => {
    net.vertices.push({ ..old, point: p, })
    net.vertices.length() - 1
  }
  // square to the seam from its end
  let square = (s : SeamEdge) => {
    let edge = at(net.edges, s.edge)
    let t = if edge.ends.0 == v { edge.interval.0 } else { edge.interval.1 }
    old.point + net.into(f, s.edge, t).scale(s.along(f))
  }
  let settle = (n : Int32) => {
    if self.corners.get((f, v)) is Some(m) && m != n {
      raise NotCovered("a face that meets a seam's corner twice")
    }
    self.corners[(f, v)] = n
  }
  match (one.1, two.1) {
    (None, None) => ()
    (Some(s), Some(t)) => {
      if self.corners.contains((f, v)) {
        raise NotCovered("a face that meets a seam's corner twice")
      }
      let (ds, dt) = (net.leaves(s.edge, v), net.leaves(t.edge, v))
      let smooth = s.edge == t.edge ||
        (ds.cross(dt).len() <= 1.0e-6 && ds.dot(dt) < 0.0)
      if smooth {
        if (s.along(f) - t.along(f)).abs() > 1.0e-9 {
          raise NotCovered("a bevel that changes its size along a seam")
        }
        settle(new_vertex(square(s)))
        return
      }
      guard at(net.edges, s.edge).curve is Line(..) &&
        at(net.edges, t.edge).curve is Line(..) &&
        at(net.faces, f).surface is Plane(..) else {
        raise NotCovered("bevels that meet at an angle along an arc")
      }
      // both offset lines: square(s) + a ds = square(t) + b dt
      let (p, q) = (square(s), square(t))
      let n = ds.cross(dt)
      let a = (q - p).cross(dt).dot(n) / n.dot(n)
      settle(new_vertex(p + ds.scale(a)))
    }
    (Some(s), None) | (None, Some(s)) => {
      let e = if one.1 is Some(_) { two.0 } else { one.0 }
      let away = net.leaves(e, v)
      let seam = net.leaves(s.edge, v)
      if seam.cross(away).len() <= 1.0e-6 && seam.dot(away) < 0.0 {
        // the face runs on past the seam's end, and its bevel ends square
        if at(net.uses(), e) != 1 {
          raise NotCovered(
            "a bevel that ends inside a surface of several faces",
          )
        }
        if at(net.faces, f).chart() is Wall(_) &&
          at(net.edges, s.edge).curve is Line(..) {
          raise NotCovered("a bevel that ends inside a round wall")
        }
        let n = new_vertex(square(s))
        settle(n)
        self.squares[(f, v)] = net.edges.length()
        net.edges.push({
          curve: Line(start=old.point, end=at(net.vertices, n).point),
          nurbs: None,
          interval: (0.0, 1.0),
          ends: (v, n),
          tolerance: net.tolerance,
        })
        if f == s.faces.0 {
          self.past = true
        }
        return
      }
      let straight = at(net.edges, s.edge).curve is Line(..)
      let t = net.reach_on(e, v, net.from_seam(f, s.edge), straight, s.along(f))
      let edge = at(net.edges, e)
      let (lo, hi) = self.cuts.get(e).unwrap_or((None, None))
      let at_start = edge.ends.0 == v
      let run = curve_at(edge.parameters(), t).1
      self.sides[(f, v)] = (
        if at_start {
          -run
        } else {
          run
        },
        edge.curve is Line(..),
      )
      let had = if at_start { lo } else { hi }
      let p = curve_at(edge.parameters(), t).0
      let n = match had {
        Some((t0, n)) => {
          let there = curve_at(edge.parameters(), t0).0
          if there.dist(p) > 1.0e-7 {
            raise NotCovered("bevels that meet a fold at two heights")
          }
          n
        }
        None => {
          let n = new_vertex(p)
          self.cuts[e] = if at_start {
            (Some((t, n)), hi)
          } else {
            (lo, Some((t, n)))
          }
          n
        }
      }
      self.asked[(e, v)] = self.asked.get((e, v)).unwrap_or(0) + 1
      settle(n)
    }
  }
}

///|
/// The edge of face `f` where the bevel at seam edge `s` starts, running as the seam does.
fn Bevelling::foot(
  self : Bevelling,
  f : Int32,
  s : SeamEdge,
) -> (Int32, @brep.Curve2) raise SurfacesError {
  let net = self.net
  let edge = at(net.edges, s.edge)
  let chart = at(net.faces, f).chart()
  let corner = (v : Int32) => {
    guard self.corners.get((f, v)) is Some(n) else {
      raise Broken("a face without a corner")
    }
    n
  }
  let ends = (corner(edge.ends.0), corner(edge.ends.1))
  let p = at(net.vertices, ends.0).point
  let q = at(net.vertices, ends.1).point
  let (a, _) = edge.interval
  let made : (NEdge, @brep.Curve2) = if edge.curve is Line(..) {
    if (q - p).dot(curve_at(edge.parameters(), a).1) <= 1.0e-9 {
      raise seam_too_large()
    }
    (
      {
        curve: Line(start=p, end=q),
        nurbs: None,
        interval: (0.0, 1.0),
        ends,
        tolerance: net.tolerance,
      },
      uv_line(chart.own(chart.find(p)), chart.own(chart.find(q)), (0.0, 1.0)),
    )
  } else {
    let form = edge.form()
    guard form.round() is Some((frame, _)) else {
      raise NotCovered("bevelling a seam along a curve that is no circle")
    }
    match chart {
      Flat(o, x, y) => {
        let c = frame.origin
        let angle = (p : @values.Vec3) => {
          @det.atan2((p - c).dot(frame.y_axis), (p - c).dot(frame.x_axis))
        }
        let radius = (p - c).len()
        let into = net.into(f, s.edge, a)
        if radius <= 1.0e-6 ||
          (
            into.dot(p - c) < 0.0 &&
            s.along(f) >= (plain(at(form.points, 0)) - c).len()
          ) {
          raise seam_too_large()
        }
        let start = angle(p)
        let mut sweep = angle(q) - start
        while sweep <= 1.0e-9 {
          sweep = sweep + 2.0 * PI
        }
        let sweep = if ends.0 == ends.1 { 2.0 * PI } else { sweep }
        let form = arc_form(
          { origin: c, x: frame.x_axis, y: frame.y_axis, },
          v2(0.0, 0.0),
          radius,
          start,
          sweep,
        )
        (edge_along(form, ends, net.tolerance), form.on_plane(o, x, y))
      }
      Wall(w) => {
        // the same circle further along the axis
        let was = at(net.vertices, edge.ends.0).point
        let up = p - was
        let other = q - at(net.vertices, edge.ends.1).point
        if other.dist(up) > 1.0e-7 ||
          up.cross(w.rise).len() > 1.0e-7 * w.rise.len() {
          raise NotCovered("a bevel along an arc that ends at a slant")
        }
        let moved = { ..edge.moved(up), ends, tolerance: net.tolerance, }
        let lift = up.dot(w.rise) / w.rise.dot(w.rise) * (w.v1 - w.v0)
        let d = if w.crossed { v3(lift, 0.0, 0.0) } else { v3(0.0, lift, 0.0) }
        let mut pcurve : @brep.Curve2? = None
        for l in at(net.faces, f).loops {
          for u in l {
            if u.edge == s.edge {
              pcurve = Some(form2(u.pcurve).moved(d).flat())
            }
          }
        }
        guard pcurve is Some(pcurve) else {
          raise Broken("a face without its seam")
        }
        (moved, pcurve)
      }
      Bent(_) => raise NotCovered("a bevel beside a spline surface")
    }
  }
  net.edges.push(made.0)
  (net.edges.length() - 1, made.1)
}

///|
/// Whether the loops of a face neither cross themselves nor each other, by their chords.
fn Net::loops_clear(self : Net, f : NFace) -> Bool raise SurfacesError {
  let chords = []
  for l in f.loops {
    let ring = self.ring(l, 24)
    let n = ring.length()
    for i in 0..<n {
      chords.push((at(ring, i), at(ring, (i + 1) % n)))
    }
  }
  let side = (a : @values.Vec2, b : @values.Vec2, p : @values.Vec2) => {
    (b - a).cross2(p - a)
  }
  for i in 0..<chords.length() {
    let (a, b) = at(chords, i)
    for j in 0..<i {
      let (c, d) = at(chords, j)
      if side(a, b, c) * side(a, b, d) < 0.0 &&
        side(c, d, a) * side(c, d, b) < 0.0 {
        return false
      }
    }
  }
  true
}

///|
/// Every face at a seam cut back to its bevel.
fn Bevelling::cut_back(self : Bevelling) -> Unit raise SurfacesError {
  let net = self.net
  let seam_at = (e : Int32) => self.seams.iter().find_first(s => s.edge == e)
  let touched = []
  for f, face in net.faces {
    for l in face.loops {
      let n = l.length()
      for i in 0..<n {
        let u = at(l, i)
        let w = at(l, (i + 1) % n)
        let v = net.use_ends(u).1
        self.corner(f, (u.edge, seam_at(u.edge)), (w.edge, seam_at(w.edge)), v)
      }
      if l.iter().any(u => seam_at(u.edge) is Some(_)) && !touched.contains(f) {
        touched.push(f)
      }
    }
  }
  let uses = net.uses()
  for k, n in self.asked {
    if at(uses, k.0) != n {
      raise NotCovered("a seam that ends at another face")
    }
  }
  // the edges beside the seams end at the bevels
  let trims : Map[Int32, (Double, Double)] = Map([])
  for e, cut in self.cuts {
    let edge = at(net.edges, e)
    let (a, b) = edge.interval
    let (t0, v0) = cut.0.unwrap_or((a, edge.ends.0))
    let (t1, v1) = cut.1.unwrap_or((b, edge.ends.1))
    guard t1 - t0 > 1.0e-9 * (b - a) else { raise seam_too_large() }
    let nurbs = match edge.nurbs {
      Some(c) => Some(form_of(c, (t0, t1)).curve())
      None => None
    }
    put(net.edges, e, { ..edge, nurbs, interval: (t0, t1), ends: (v0, v1), })
    trims[e] = (t0, t1)
  }
  for f in touched {
    let face = at(net.faces, f)
    let chart = face.chart()
    let loops = []
    for l in face.loops {
      let out : Array[NUse] = []
      let n = l.length()
      for i in 0..<n {
        let u = at(l, i)
        let next = at(l, (i + 1) % n)
        match seam_at(u.edge) {
          Some(s) => {
            let (edge, pcurve) = self.foot(f, s)
            out.push({ edge, forward: u.forward, pcurve, })
          }
          None =>
            match trims.get(u.edge) {
              Some((a, b)) =>
                out.push({ ..u, pcurve: form2(u.pcurve).part(a, b).flat(), })
              None => out.push(u)
            }
        }
        let on = seam_at(u.edge) is Some(_)
        if on != (seam_at(next.edge) is Some(_)) {
          let ends = at(net.edges, u.edge).ends
          for v in [ends.0, ends.1] {
            guard self.squares.get((f, v)) is Some(q) else { continue }
            // only at the end this use arrives at
            let arrives = if u.forward { ends.1 } else { ends.0 }
            if v != arrives {
              continue
            }
            let edge = at(net.edges, q)
            let p0 = chart.own(chart.find(at(net.vertices, edge.ends.0).point))
            let p1 = chart.own(chart.find(at(net.vertices, edge.ends.1).point))
            out.push({
              edge: q,
              forward: !on,
              pcurve: uv_line(p0, p1, (0.0, 1.0)),
            })
          }
        }
      }
      loops.push(out)
    }
    let new : NFace = {
      ..face,
      loops,
      from: { ..face.from, change: Modified, },
    }
    if !net.loops_clear(new) {
      raise seam_too_large()
    }
    let was = face.loops.fold(init=0.0, (sum, l) => {
      sum + ring_area(net.ring(l, 24))
    })
    let now = loops.fold(init=0.0, (sum, l) => sum + ring_area(net.ring(l, 24)))
    guard now > 1.0e-9 * was && now < was else { raise seam_too_large() }
    put(net.faces, f, new)
  }
}

///|
/// One bevel: the seam edges it is made from, in their order, and its corners: on the first
/// surface at the start and the end of the seam and on the second.
priv struct Strip {
  edges : Array[Int32]
  seam : Int32
  face : Made
  /// How far a point is from it.
  far : (@values.Vec3) -> Double raise SurfacesError
  /// The app's is a little different (`SeamBevel::rough`).
  rough : Bool
  /// `SeamBevel::over`
  over : Bool
}

///|
fn segment_distance(
  p : @values.Vec2,
  a : @values.Vec2,
  b : @values.Vec2,
) -> Double {
  let d = b - a
  let s = fmax(
    0.0,
    fmin(1.0, ((p - a).x * d.x + (p - a).y * d.y) / a.dist2(b) / a.dist2(b)),
  )
  p.dist2(a + d.scale(s))
}

///|
/// The conical bevel at an arc of a seam.
fn Bevelling::cone(
  self : Bevelling,
  s : SeamEdge,
  way : @values.Vec3,
) -> Strip raise SurfacesError {
  let net = self.net
  let edge = at(net.edges, s.edge)
  guard edge.form().round() is Some((frame, _)) else {
    raise NotCovered("bevelling a seam along a curve that is no circle")
  }
  let z = unit_of(frame.x_axis.cross(frame.y_axis))
  let point = (f : Int32, v : Int32) => {
    guard self.corners.get((f, v)) is Some(n) else {
      raise Broken("a face without a corner")
    }
    at(net.vertices, n).point - frame.origin
  }
  let (v0, v1) = edge.ends
  let flat = (d : @values.Vec3) => {
    let h = d.dot(z)
    v2((d - z.scale(h)).len(), -h)
  }
  let angle = (d : @values.Vec3) => {
    @det.atan2(d.dot(frame.y_axis), d.dot(frame.x_axis))
  }
  let (f0, g0) = (point(s.faces.0, v0), point(s.faces.1, v0))
  let (f1, g1) = (point(s.faces.0, v1), point(s.faces.1, v1))
  let turn = (a : Double, b : Double) => {
    let d = (a - b).abs()
    fmin(d, 2.0 * PI - d)
  }
  if turn(angle(f0), angle(g0)) > 1.0e-7 || turn(angle(f1), angle(g1)) > 1.0e-7 {
    raise NotCovered("a bevel along an arc that ends at a slant")
  }
  let start = angle(f0)
  let mut sweep = angle(f1) - start
  while sweep <= 1.0e-9 {
    sweep = sweep + 2.0 * PI
  }
  let sweep = if v0 == v1 { 2.0 * PI } else { sweep }
  let radial = unit_of(f0 - z.scale(f0.dot(z)))
  let (p, q) = (flat(f0), flat(g0))
  let made = revolve_sheet(
    { origin: frame.origin, x: radial, y: -z, },
    [[Line(a=p, b=q)]],
    v2(0.0, 0.0),
    v2(0.0, 1.0),
    0.0,
    sweep,
  )
  let mid = frame.origin + (f0 + g0).scale(0.5)
  let far = (x : @values.Vec3) => {
    let d = x - frame.origin
    let mut a = angle(d) - start
    while a < 0.0 {
      a = a + 2.0 * PI
    }
    if a <= sweep {
      segment_distance(flat(d), p, q)
    } else {
      let at_end = (b : Double) => {
        let r = frame.x_axis.scale(@det.cos(b)) +
          frame.y_axis.scale(@det.sin(b))
        let on = segment_distance(v2(d.dot(r), -d.dot(z)), p, q)
        @det.hypot(on, d.dot(z.cross(r)))
      }
      fmin(at_end(start), at_end(start + sweep))
    }
  }
  {
    edges: [s.edge],
    seam: s.seam,
    face: made.facing_along(mid, way),
    far: p => far(p),
    rough: false,
    over: false,
  }
}

///|
/// For a run of seam edges in line from vertex `v0` to `v1`, bevelled: the larger distance of
/// the two faces from the point both feet are square to, and how far past its ends the bevel's
/// trace is continued at least where an edge beside the seam leans back over it (0 where none
/// does): `extend_trace_to_its_rails` and `oblique_end_reach` of `trace_reach.rs`; and whether
/// that point lies past one of the faces.
fn Bevelling::trace_reach(
  self : Bevelling,
  head : (SeamEdge, Bool),
  tail : (SeamEdge, Bool),
  v0 : Int32,
  v1 : Int32,
) -> (Double, Double, Bool) raise SurfacesError {
  let net = self.net
  let s = head.0
  let t = at(net.edges, s.edge).middle()
  let (a, b) = (net.into(s.faces.0, s.edge, t), net.into(s.faces.1, s.edge, t))
  let (cos, sin) = (a.dot(b), a.cross(b).len())
  let across = (s.reach.1 - s.reach.0 * cos) / sin
  let other = s.reach.0 * sin - across * cos
  // both feet are square to one point, `across` and `other` from the faces
  let size = fmax(across.abs(), other.abs())
  let least = fmin(across.abs(), other.abs())
  let angle = fmax(@det.acos(fmin(1.0, cos.abs())), PI / 180.0)
  let rail = size / @det.tan(angle / 2.0)
  let mut most = 0.0
  for end in [(head.0, v0), (tail.0, v1)] {
    let (s, v) = end
    let seam = net.leaves(s.edge, v)
    for f in [s.faces.0, s.faces.1] {
      guard self.sides.get((f, v)) is Some((run, true)) else { continue }
      let side = unit_of(-run)
      let back = -side.dot(seam)
      let lean = side.cross(seam).len()
      // `EFF_ZERO_RAD`, `MIN_SLOPE_SIN`
      if back > 0.0 && lean > 1.0e-4 * PI / 180.0 {
        most = fmax(most, rail * (back / fmax(lean, 1.0e-3)))
      }
    }
  }
  let reach = if most > 0.0 { 2.0 * most + size } else { 0.0 }
  (least, reach, across < 0.0 || other < 0.0)
}

///|
/// The end of a bevel from the foot `a` on one face to the foot `b` on the other, where the
/// edges beside the seam run `p` and `q` back to it: `calc_fillet_end` (`fillet_geom/p6.rs`).
/// It is `interpolate_endpts_and_tangents` (`fillet_geom/p1.rs`) in the parameters of the
/// bevel's surface, `scale` of its lengths along the seam and across: a line, the arc or the
/// parabola whose control point is where the two tangents meet, or a cubic where that point is
/// too near a foot.
fn bevel_end(
  a : @values.Vec2,
  p : @values.Vec2,
  b : @values.Vec2,
  q : @values.Vec2,
  scale : @values.Vec2,
) -> @values.Seg2 raise SurfacesError {
  let zero = 1.0e-12
  let into = (d : @values.Vec2) => v2(d.x * scale.x, d.y * scale.y)
  let unit = (d : @values.Vec2) => {
    let d = into(d)
    let l = @det.hypot(d.x, d.y)
    if l < zero {
      raise NotCovered("a bevel beside an edge square to it")
    }
    d.scale(1.0 / l)
  }
  let (start, end) = (unit(p), unit(-q))
  let chord = into(b - a)
  let far = @det.hypot(chord.x, chord.y)
  guard far > zero else { raise Broken("a bevel without a width") }
  let way = chord.scale(1.0 / far)
  if 1.0 - way.dot2(start).abs() < zero && 1.0 - way.dot2(end).abs() < zero {
    return Line(a~, b~)
  }
  let n = start.cross2(end)
  guard n.abs() >= zero else {
    raise NotCovered("a bevel whose two sides end in line")
  }
  // a + t1 start = b + t2 end
  let t1 = chord.cross2(end) / n
  let t2 = chord.cross2(start) / n
  let out = (d : @values.Vec2) => v2(d.x / scale.x, d.y / scale.y)
  if t1 * t2 < -zero && t1.abs() > 0.1 * far && t2.abs() > 0.1 * far {
    let apex = a + out(start.scale(t1))
    // `EFF_ZERO_SQRT`
    return if (t1 + t2).abs() < 1.0e-6 {
      Conic(a~, apex~, b~, w=way.dot2(start))
    } else {
      Bezier([a, apex, b])
    }
  }
  let (l1, l2) = (t1.abs(), t2.abs())
  let l1 = if l1 < l2 / 10.0 { l2 / 10.0 } else { l1 }
  let l2 = if l2 < l1 / 10.0 { l1 / 10.0 } else { l2 }
  let sum = l1 + l2
  Cubic(
    p0=a,
    p1=a + out(start.scale(far * l1 / sum / 3.0)),
    p2=b - out(end.scale(far * l2 / sum / 3.0)),
    p3=b,
  )
}

///|
/// How far a bevel's end that is a parabola or a cubic runs out over the bevel's two sides,
/// which run from `low.0` to `low.1` at the height 0 and from `high.0` to `high.1` at `height`.
fn runs_over(
  end : @values.Seg2,
  low : (Double, Double),
  high : (Double, Double),
  height : Double,
) -> Double {
  let points = match end {
    Cubic(p0~, p1~, p2~, p3~) => [p0, p1, p2, p3]
    Bezier(points) => points
    _ => return 0.0
  }
  let mut most = 0.0
  let steps = 1000
  for i in 1..<steps {
    let t = i.to_double() / steps.to_double()
    let mut row = points
    while row.length() > 1 {
      let last = row
      row = Array::makei(last.length() - 1, k => {
        last[k].scale(1.0 - t) + last[k + 1].scale(t)
      })
    }
    let p = row[0]
    if p.y < 0.0 && p.x > low.0 && p.x < low.1 {
      most = fmax(most, -p.y)
    }
    if p.y > height && p.x > high.0 && p.x < high.1 {
      most = fmax(most, p.y - height)
    }
  }
  most
}

///|
/// The flat bevel along the straight edges `run` of a seam, one after another between level
/// faces: `run` holds each with whether it goes the way of the first.
fn Bevelling::flat(
  self : Bevelling,
  run : Array[(SeamEdge, Bool)],
  way : @values.Vec3,
) -> Strip raise SurfacesError {
  let net = self.net
  let (head, tail) = (at(run, 0), at(run, run.length() - 1))
  let end = (x : (SeamEdge, Bool), last : Bool) => {
    let ends = at(net.edges, x.0.edge).ends
    if x.1 == last {
      ends.1
    } else {
      ends.0
    }
  }
  let (v0, v1) = (end(head, false), end(tail, true))
  let point = (f : Int32, v : Int32) => {
    guard self.corners.get((f, v)) is Some(n) else {
      raise Broken("a face without a corner")
    }
    at(net.vertices, n).point
  }
  let f0 = point(head.0.faces.0, v0)
  let g0 = point(head.0.faces.1, v0)
  let f1 = point(tail.0.faces.0, v1)
  let g1 = point(tail.0.faces.1, v1)
  let x = unit_of(at(net.vertices, v1).point - at(net.vertices, v0).point)
  let up = g0 - f0
  let y = unit_of(up - x.scale(up.dot(x)))
  let plane : @values.Plane = { origin: f0, x, y, }
  let place = p => in_plane(plane, p)
  for p in [f1, g1] {
    if (p - f0).dot(x.cross(y)).abs() > 1.0e-7 {
      raise Broken("a bevel that is not flat")
    }
  }
  let (a, b, c, d) = (place(f0), place(f1), place(g1), place(g0))
  // the app traces the bevel from the farther of the seam's end and the two feet to the other's
  let seam = (v : Int32) => place(at(net.vertices, v).point).x
  let lo = fmin(seam(v0), fmin(a.x, d.x))
  let hi = fmax(seam(v1), fmax(b.x, c.x))
  let (least, reach, past) = self.trace_reach(head, tail, v0, v1)
  // the bevel's surface runs over [0, 1] both ways: across, and along its trace continued
  let scale = v2(
    1.0 / (hi - lo + 2.0 * fmax(0.5 * (hi - lo), reach)),
    1.0 / c.y,
  )
  let closing = (
    v : Int32,
    from : (Int32, @values.Vec2),
    to : (Int32, @values.Vec2),
  ) => {
    let mitre = self.seams
      .iter()
      .any(s => {
        let ends = net.edges[s.edge].ends
        !run.iter().any(r => r.0.edge == s.edge) && (ends.0 == v || ends.1 == v)
      })
    let middle = place(at(net.vertices, v).point)
    if mitre ||
      (
        (from.1.x - middle.x).abs() <= 1.0e-9 &&
        (to.1.x - middle.x).abs() <= 1.0e-9
      ) {
      return @values.Seg2::Line(a=from.1, b=to.1)
    }
    guard (self.sides.get((from.0, v)), self.sides.get((to.0, v)))
      is (Some((p, _)), Some((q, _))) else {
      raise NotCovered("a bevel that ends inside one surface and at a slant")
    }
    // there the app's bevel comes out square or slanted as its last bits fall
    guard least > 1.0e-7 * (1.0 + c.y) else {
      raise NotCovered(
        "a bevel square to one of its surfaces that ends at a slant",
      )
    }
    let flat = (w : @values.Vec3) => v2(w.dot(x), w.dot(y))
    bevel_end(from.1, flat(p), to.1, flat(q), scale)
  }
  let ends = [
    closing(v1, (tail.0.faces.0, b), (tail.0.faces.1, c)),
    closing(v0, (head.0.faces.1, d), (head.0.faces.0, a)),
  ]
  let mut over = 0.0
  for e in ends {
    let run = runs_over(e, (a.x, b.x), (d.x, c.x), c.y)
    // the app's check of the result finds its edges off by twice that much, and allows 0.005
    if e is Bezier(_) && 2.0 * run > 0.005 {
      raise Refused(
        "the chamfer ends at a slanted edge there, and its end would run over its own side; use a smaller distance",
      )
    }
    over = fmax(over, run)
  }
  let made = patch(plane, {
    outer: { segs: [Line(a~, b~), ends[0], Line(a=c, b=d), ends[1]], },
    holes: [],
  })
  let made = made.facing_along(f0, way)
  let own = Net::of(made.body, 0)
  let far = p => own.distance_to(at(own.faces, 0), p)
  {
    edges: run.map(r => r.0.edge),
    seam: head.0.seam,
    face: made,
    far,
    // there the app's own differs from this by up to some 1e-6
    rough: past && ends.iter().any(e => e is Cubic(..)),
    over: over > 1.0e-7,
  }
}

///|
/// The bevels, one for each stretch of a seam between the same two surfaces.
fn Bevelling::strips(self : Bevelling) -> Array[Strip] raise SurfacesError {
  let net = self.net
  let way = (s : SeamEdge) => {
    let edge = at(net.edges, s.edge)
    let p = curve_at(edge.parameters(), edge.interval.0).0
    at(net.faces, s.faces.0).facing(p) + at(net.faces, s.faces.1).facing(p)
  }
  let out = []
  let done = []
  for s in self.seams {
    if done.contains(s.edge) {
      continue
    }
    if !(at(net.edges, s.edge).curve is Line(..)) {
      done.push(s.edge)
      out.push(self.cone(s, way(s)))
      continue
    }
    // the edges in line with it between faces level with its own
    let run = [(s, true)]
    let edge = at(net.edges, s.edge)
    let (p0, p1) = (
      at(net.vertices, edge.ends.0).point,
      at(net.vertices, edge.ends.1).point,
    )
    let x = unit_of(p1 - p0)
    let side = (t : SeamEdge) => {
      let m = at(net.edges, t.edge).middle()
      (net.into(t.faces.0, t.edge, m), net.into(t.faces.1, t.edge, m))
    }
    let (ia, ib) = side(s)
    let mut grown = true
    while grown {
      grown = false
      for t in self.seams {
        if t.seam != s.seam ||
          run.iter().any(r => r.0.edge == t.edge) ||
          !(at(net.edges, t.edge).curve is Line(..)) {
          continue
        }
        let (a, b) = at(net.edges, t.edge).ends
        let (q0, q1) = (at(net.vertices, a).point, at(net.vertices, b).point)
        let d = unit_of(q1 - q0)
        if d.cross(x).len() > 1.0e-7 || (q0 - p0).cross(x).len() > 1.0e-6 {
          continue
        }
        let (ja, jb) = side(t)
        if ia.dist(ja) > 1.0e-7 ||
          ib.dist(jb) > 1.0e-7 ||
          (s.reach.0 - t.reach.0).abs() > 1.0e-9 ||
          (s.reach.1 - t.reach.1).abs() > 1.0e-9 {
          continue
        }
        let forward = d.dot(x) > 0.0
        let (start, stop) = if forward { (a, b) } else { (b, a) }
        let ends = (r : (SeamEdge, Bool)) => {
          let e = net.edges[r.0.edge].ends
          if r.1 {
            e
          } else {
            (e.1, e.0)
          }
        }
        if ends(at(run, run.length() - 1)).1 == start {
          run.push((t, forward))
          grown = true
        } else if ends(at(run, 0)).0 == stop {
          run.insert(0, (t, forward))
          grown = true
        }
      }
    }
    for r in run {
      done.push(r.0.edge)
    }
    out.push(self.flat(run, way(s)))
  }
  out
}

///|
/// The faces of the net from `side` (both surfaces' for None), sewn to `strips`.
fn Net::with_strips(
  self : Net,
  sewn : Made,
  side : Int32?,
  strips : Array[Strip],
) -> Made raise SurfacesError {
  let faces = []
  for i, f in self.faces {
    if side is None || Some(operand_of(sewn, i)) == side {
      faces.push(f)
    }
  }
  let own : Net = { ..self, faces, }
  sewn_parts([own.made(), ..strips.map(s => s.face)])
}

///|
/// The surfaces `a` and `b` cut each other, keeping the sides the points are on, are sewn, and
/// every seam between them is bevelled: `distance` along both, or by `side` along the first
/// (the one facing up most, the other with `flip`) and the second.
pub fn bevel_seams(
  a : @brep.Brep,
  b : @brep.Brep,
  at_a : @values.Vec3,
  at_b : @values.Vec3,
  distance : Double,
  side : BevelSide,
  flip : Bool,
  extend_ : Bool,
) -> SeamBevel raise SurfacesError {
  bevel_between(a, b, at_a, at_b, distance, side, flip, extend_).0
}

///|
/// The sizes the original's `chamfer` and `chamfer_sides` refuse.
fn check_bevel(distance : Double, side : BevelSide) -> Unit raise SurfacesError {
  let good = (d : Double) => d.is_finite() && d > 0.0
  guard good(distance) else { raise Refused("chamfer size must be positive") }
  match side {
    Equal => ()
    Distance(d) =>
      if !good(d) {
        raise Refused("the chamfer's second distance must be positive")
      }
    Angle(a) =>
      if !(a.is_finite() && a > 1.0e-3 && a < PI - 1.0e-3) {
        raise Refused(
          "the chamfer angle must be more than 0° and less than 180°",
        )
      }
  }
  if distance < 1.0e-3 || (side is Distance(d) && d < 1.0e-3) {
    raise NotCovered("bevelling a seam by next to nothing")
  }
}

///|
/// `bevel_seams`, and whether the first surface runs on past an end of a seam.
fn bevel_between(
  a : @brep.Brep,
  b : @brep.Brep,
  at_a : @values.Vec3,
  at_b : @values.Vec3,
  distance : Double,
  side : BevelSide,
  flip : Bool,
  extend_ : Bool,
) -> (SeamBevel, Bool) raise SurfacesError {
  let sewn = sewn_pair(a, b, at_a, at_b, extend_)
  let net = Net::of(sewn.body, 0)
  if net.edges.length() != sewn.body.edges.length() {
    raise Broken("edges that no face has")
  }
  let seams = net.seam_edges(sewn)
  if seams.is_empty() {
    raise Unfit(
      "Surface Fillet and Chamfer: the two surfaces don't meet along an edge",
    )
  }
  check_bevel(distance, side)
  net.set_reach(seams, distance, side, flip)
  let work : Bevelling = {
    net,
    seams,
    corners: Map([]),
    cuts: Map([]),
    asked: Map([]),
    squares: Map([]),
    sides: Map([]),
    past: false,
  }
  // the bevels are read off the faces as they were
  let before = Net::of(sewn.body, 0)
  work.cut_back()
  let strips = { ..work, net: { ..net, faces: before.faces, }, }.strips()
  // a point nearer a bevel than its own surface can't tell which it is on
  for p in [at_a, at_b] {
    let mut own = @double.infinity
    for f in net.faces {
      own = fmin(own, net.distance_to(f, p))
    }
    for s in strips {
      if (s.far)(p) < own - 1.0e-9 {
        raise Refused(
          "pick a point on each surface that is farther from the seam than the radius",
        )
      }
    }
  }
  let strips = strips.map(s => {
    let named : @brep.FaceHistory = {
      origins: s.edges.map(e => @brep.FaceOrigin::Edge(operand=0, edge=e)),
      change: Generated,
    }
    {
      ..s,
      face: { ..s.face, faces: s.face.faces.map(_ => named), notes: [], },
    }
  })
  let bevels = []
  for k in 0..<seams.length() {
    let own = strips.filter(s => s.seam == k)
    if !own.is_empty() {
      bevels.push(sewn_parts(own.map(s => s.face)))
    }
  }
  (
    {
      sewn,
      both: net.with_strips(sewn, None, strips),
      first: net.with_strips(sewn, Some(0), strips),
      bevels,
      rough: strips.iter().any(s => s.rough),
      over: strips.iter().any(s => s.over),
    },
    work.past,
  )
}

///|
/// The sheet `a` and the face of the solid `b` at `at_b`, bevelled where they meet, or, where
/// the seam runs on past that face, the faces level with it too. The solid is left as it was.
pub fn bevel_seams_on_solid(
  a : @brep.Brep,
  b : @brep.Brep,
  at_a : @values.Vec3,
  at_b : @values.Vec3,
  distance : Double,
  side : BevelSide,
  flip : Bool,
  extend_ : Bool,
) -> SeamBevel raise SurfacesError {
  guard face_on(b, at_b) is Some(face) else {
    raise NotCovered("a pick away from its body")
  }
  let run = (faces : Array[Int32]) => {
    let faces = faces.copy()
    faces.sort()
    let taken = open_sheet(b, i => {
      if faces.contains(i) {
        Some(same_face(0, i, Kept))
      } else {
        None
      }
    })
    let (made, past) = bevel_between(
      a,
      taken.body,
      at_a,
      at_b,
      distance,
      side,
      flip,
      extend_,
    )
    // its faces' numbers are the solid's
    let named = made.sewn.faces.map(h => {
      guard h.origins is [Face(operand=1, face=k)] else { return h }
      let own = at(faces, k)
      ({ ..h, origins: [Face(operand=1, face=own)], } : @brep.FaceHistory)
    })
    ({ ..made, sewn: { ..made.sewn, faces: named, }, }, past)
  }
  let mut why : SurfacesError = Broken("a seam without its face")
  let alone = Some(run([face])) catch {
    Broken(m) => raise Broken(m)
    e => {
      why = e
      None
    }
  }
  if alone is Some((made, false)) {
    return made
  }
  let level = Net::of(b, 0).level_faces(face)
  if cuts_beside(a, b, level) {
    raise NotCovered("a seam that runs on round the corner of a solid")
  }
  if level.length() == 1 {
    // it ends partway along the longer edge
    guard alone is Some((made, _)) else { raise why }
    return made
  }
  run(level).0
}

///|
/// Whether the sheet `a` cuts through a face of the solid `b` beside its faces `level`, so that
/// the seam runs on across that one: `faces_crossed_from`.
fn cuts_beside(
  a : @brep.Brep,
  b : @brep.Brep,
  level : Array[Int32],
) -> Bool raise SurfacesError {
  let net = Net::of(b, 0)
  let tools = sheet_tools(a)
  for k, g in net.faces {
    if level.contains(k) ||
      !g.loops
      .iter()
      .any(l => {
        l
        .iter()
        .any(u => {
          level
          .iter()
          .any(f => {
            net.faces[f].loops
            .iter()
            .any(m => m.iter().any(w => w.edge == u.edge))
          })
        })
      }) {
      continue
    }
    let own = Net::of(
      open_sheet(b, i => if i == k { Some(same_face(0, i, Kept)) } else { None }).body,
      0,
    )
    let parted = own.cut_by(tools, meeting_tol(a, b))
    let of = own.regions(parted.seams)
    if of.iter().any(r => r != of[0]) {
      return true
    }
  }
  false
}

///|
/// The faces level with `face`, one beside the other.
fn Net::level_faces(
  self : Net,
  face : Int32,
) -> Array[Int32] raise SurfacesError {
  let level = [face]
  let mut i = 0
  while i < level.length() {
    for l in at(self.faces, level[i]).loops {
      for u in l {
        for k, g in self.faces {
          if !level.contains(k) &&
            g.loops.iter().any(m => m.iter().any(w => w.edge == u.edge)) &&
            self.level_with(face, k) {
            level.push(k)
          }
        }
      }
    }
    i += 1
  }
  level
}
