// Not a port (see error.mbt): the two boundaries cut along each other: edges where they
// meet the other body's faces and edges, then the curves in which faces cross.

///|
/// The distance, on the face, to an edge of it and beyond its ends: signed across it.
fn Work::across(
  self : Work,
  f : Fac,
  g : Edg,
) -> (@values.Vec3) -> (Double, @values.Vec3) {
  let _ = self
  let of = (s : Srf) => (p : @values.Vec3) => (s.dist(p), s.grad(p))
  match (f.srf, g.crv) {
    (Plane(n~, ..), Line(p, d)) => {
      let m = unit_or_z(n.cross(d))
      of(Plane(o=p, x=unit_or_z(d), y=n, n=m))
    }
    (Plane(..), Conic(c)) if c.a == c.b =>
      of(Cylinder({ o: c.o, x: c.x, y: c.y, z: c.x.cross(c.y), }, r=c.a))
    (Plane(..), Conic(c)) =>
      p => {
        // (the ellipse's implicit form over its slope)
        let v = p - c.o
        let (x, y) = (v.dot(c.x) / c.a, v.dot(c.y) / c.b)
        let r = @det.hypot(x, y)
        let g = along(c.x.scale(x / c.a), y / c.b, c.y)
        let l = g.len()
        if l < 1.0e-12 {
          (-dmin(c.a, c.b), c.x)
        } else {
          ((r - 1.0) * r / l, g.scale(1.0 / l))
        }
      }
    (Torus(_, ..) | Net(_) | Spun(_) | Cap(_), _) =>
      p => {
        let t = g.crv.nearest(p, g.t0, g.t1).0
        let (c, d, _) = g.crv.ders(t)
        let m = unit_or_z(f.srf.grad(c).cross(d))
        ((p - c).dot(m), m)
      }
    (_, Conic(c)) => {
      let n = c.x.cross(c.y)
      of(Plane(o=c.o, x=c.x, y=c.y, n~))
    }
    (Cylinder(a, ..) | Cone(a, ..), Line(p, d)) => {
      // the plane of the ruling and the axis
      let u = unit_or_z(d)
      let v = p - a.o
      let w = along(v, -v.dot(a.z), a.z)
      let w = if w.len() < 1.0e-9 { along(d, -d.dot(a.z), a.z) } else { w }
      let w = unit_or_z(along(w, -w.dot(u), u))
      of(Plane(o=p, x=u, y=w, n=unit_or_z(u.cross(w))))
    }
    _ =>
      p => {
        let t = g.crv.nearest(p, g.t0, g.t1).0
        let (c, d, _) = g.crv.ders(t)
        let m = unit_or_z(f.srf.grad(c).cross(d))
        ((p - c).dot(m), m)
      }
  }
}

///|
/// How deep a ball or a ring may dip into another surface and only touch it (mm), as the
/// original has it: with balls and planes among themselves, where the rim is a circle that is
/// written down, two bodies stay apart up to 5e-6, whatever their radii; where the rim is
/// traced, up to some 3e-6.
fn touch_depth(a : Srf, b : Srf) -> Double {
  match (a, b) {
    (Sphere(_, ..), Sphere(_, ..) | Plane(..)) | (Plane(..), Sphere(_, ..)) =>
      5.0e-6
    _ => 2.5e-6
  }
}

///|
/// How deep the edge may dip into the face at `p` and only touch it: where one of its own faces
/// lies along the other one there, as deep as the two surfaces may.
fn Work::shallow(self : Work, e : Edg, f : Fac, p : @values.Vec3) -> Double {
  let n = unit_or_z(f.srf.grad(p))
  let mut deep = 0.0
  for i in e.faces {
    let g = self.faces[i]
    if !(g.srf is Other(_)) && unit_or_z(g.srf.grad(p)).cross(n).len() < 0.02 {
      deep = dmax(deep, touch_depth(g.srf, f.srf))
    }
  }
  deep
}

///|
/// Whether an edge is the seam of a round face (its one face lies on both sides of it) that
/// bulges against the other face, so that a shallow dip is a small ring about it and not a
/// strip along it. (Rods across rods the original only cuts deeper than the tolerance.)
fn Work::is_bulging_seam(self : Work, e : Edg, f : Fac) -> Bool {
  guard e.faces is [i, .. rest] && rest.iter().all(j => j == i) else {
    return false
  }
  match (self.faces[i].srf, f.srf) {
    (Sphere(_, ..) | Torus(_, ..), _)
    | (Cone(_, ..), Cylinder(_, ..) | Cone(_, ..))
    | (Cylinder(_, ..), Cone(_, ..)) => true
    _ => false
  }
}

///|
/// Finds where every edge of one operand meets the other's faces and edges, and cuts there.
fn Work::cut_edges(self : Work) -> Unit raise BooleanError {
  let eps = self.eps
  let region = self.boxes[0].common(self.boxes[1], eps)
  let near = self.faces.map(f => f.box.meets(region, eps))
  // the vertices of each operand against the other's faces
  let seen : Map[(Int32, Int32), Bool] = Map([])
  for e in self.edges {
    for v in [e.v0, e.v1] {
      let p = self.verts[v]
      if !region.holds(p, eps) || seen.contains((v, e.op)) {
        continue
      }
      seen[(v, e.op)] = true
      for i, f in self.faces {
        if f.op == e.op || !near[i] || !f.box.holds(p, eps) {
          continue
        }
        if f.srf is Other(_) {
          continue
        }
        if f.srf.dist(p).abs() > eps {
          continue
        }
        match self.place(f, p) {
          Out => ()
          In => f.inside.push(v)
          On(edges) =>
            for g in edges {
              self.cut(g.0, g.1, v)
            }
        }
      }
    }
  }
  // the edges through the faces; where one only touches, or nearly, after all others
  let touches = []
  for k, e in self.edges {
    if !e.box.meets(region, eps) {
      continue
    }
    for i, f in self.faces {
      if f.op == e.op || !near[i] || !f.box.meets(e.box, eps) {
        continue
      }
      if f.srf is Other(_) {
        continue
      }
      if self.cut_over_strips(k, i) {
        continue
      }
      let seam = self.is_bulging_seam(e, f)
      let shallow = p => self.shallow(e, f, p)
      match curve_surface(e.crv, e.t0, e.t1, f.srf, eps, seam~, shallow~) {
        At(ts) =>
          for t in self.cut_strips(k, i, ts) {
            let p = e.crv.at(t)
            if self.at_end(e, p) {
              continue
            }
            // (the shallow caps of balls and rings are cut off: their crossings are flat, but
            // certain)
            let flat = if seam || f.srf is (Sphere(_, ..) | Torus(_, ..)) {
              1.0e-6
            } else {
              1.0e-3
            }
            if f.srf.grad(p).dot(unit_or_z(e.crv.ders(t).1)).abs() < flat {
              touches.push((k, i, t))
            } else {
              self.cross(k, i, t, p, true)
            }
          }
        Along => {
          // within the face: where it crosses the boundary
          let done : Array[Int32] = []
          for l in f.loops {
            for u in l {
              let g = self.edges[u.edge]
              if done.contains(u.edge) || !g.box.meets(e.box, eps) {
                continue
              }
              done.push(u.edge)
              let kind = if e.crv is Line(_, _) &&
                g.crv is Line(_, _) &&
                f.srf is Plane(..) {
                0
              } else {
                1
              }
              guard curve_field(e.crv, e.t0, e.t1, self.across(f, g), kind, eps)
                is At(ts) else {
                continue
              }
              for t in ts {
                let p = e.crv.at(t)
                let (tg, d) = g.crv.nearest(p, g.t0, g.t1)
                if d > eps {
                  continue
                }
                if self.at_end(e, p) {
                  // (an end on the boundary was found with the vertices)
                  continue
                }
                // (traced or free-form curves cross as surely as they are known)
                let slack = if e.crv is Spline(_) || g.crv is Spline(_) {
                  let (_, m) = self.across(f, g)(p)
                  self.unsure(e, t, m)
                } else {
                  0.0
                }
                let v = self.vertex(p, slack~)
                self.cut(k, t, v)
                self.cut(u.edge, tg, v)
              }
            }
          }
        }
      }
    }
  }
  for x in touches {
    let (k, i, t) = x
    let e = self.edges[k]
    let f = self.faces[i]
    let p = e.crv.at(t)
    // where a touch is so flat that its middle is uncertain, a vertex there says where
    let mut at = (t, p)
    let mut least = 0.05
    if !(e.crv is Line(_, _)) && self.touch_of(k, f, p) is Some(q) {
      at = (e.crv.nearest(q, e.t0, e.t1).0, q)
      least = 0.0
    }
    let sure = least == 0.0
    for c in e.cuts {
      let q = self.verts[c.1]
      let d = q.dist(p)
      if d < least && f.srf.dist(q).abs() <= self.eps {
        least = d
        at = (c.0, q)
      }
    }
    if at.0 == t && !sure {
      for l in f.loops {
        for u in l {
          let g = self.edges[u.edge]
          for v in [g.v0, g.v1, ..g.cuts.map(c => c.1)] {
            let q = self.verts[v]
            let d = q.dist(p)
            if d < least {
              let (s, off) = e.crv.nearest(q, e.t0, e.t1)
              if off <= self.eps {
                least = d
                at = (s, q)
              }
            }
          }
        }
      }
    }
    if !self.at_end(e, at.1) {
      self.cross(k, i, at.0, at.1, false)
    }
  }
}

///|
/// Where the edge `k`, the crossing of two faces, touches the face `f` near `p`, when one of
/// the two touches it along a line there: that line meets the other of the two at a place that
/// is known far better than the flat touch of the traced edge.
fn Work::touch_of(
  self : Work,
  k : Int32,
  f : Fac,
  p : @values.Vec3,
) -> @values.Vec3? {
  let e = self.edges[k]
  guard e.faces is [a, b, ..] else { return None }
  let (a, b) = (self.faces[a], self.faces[b])
  let region = Box::new()
  region.add(p - @values.vec3(0.1, 0.1, 0.1))
  region.add(p + @values.vec3(0.1, 0.1, 0.1))
  let mut found = None
  let mut least = 0.05
  for pair in [(a.srf, b.srf), (b.srf, a.srf)] {
    let (s, o) = pair
    if s.grad(p).cross(f.srf.grad(p)).len() > 0.05 {
      continue
    }
    let lines = sections(s, f.srf, region, [], self.eps) catch { _ => [] }
    for x in lines {
      if !x.tangent {
        continue
      }
      let ts = curve_surface(x.crv, x.t0, x.t1, o, self.eps) catch {
        _ => At([])
      }
      guard ts is At(ts) else { continue }
      for t in ts {
        let q = x.crv.at(t)
        let d = q.dist(p)
        if d < least &&
          f.srf.dist(q).abs() <= self.eps &&
          e.crv.nearest(q, e.t0, e.t1).1 <= self.eps {
          least = d
          found = Some(q)
        }
      }
    }
  }
  found
}

///|
/// How far off the place may be where an edge crosses what has the unit normal `n` there: at
/// a flat angle it is only as good as the two are over the sine of the angle.
fn Work::unsure(self : Work, e : Edg, t : Double, n : @values.Vec3) -> Double {
  let sine = n.dot(unit_or_z(e.crv.ders(t).1)).abs()
  dmin(FIT * self.eps / dmax(sine, 1.0e-3), 1.5 * self.eps)
}

///|
/// Cuts the round edges of a face that touch each other between their ends, as the two rims do
/// of a wall that narrows to nothing at one point. Whether there are any.
fn Work::cut_own_touches(self : Work) -> Bool {
  let mut any = false
  for f in self.faces {
    if f.srf is Other(_) {
      continue
    }
    let round = []
    for l in f.loops {
      for u in l {
        if !(self.edges[u.edge].crv is Line(_, _)) && !round.contains(u.edge) {
          round.push(u.edge)
        }
      }
    }
    // (a face with hundreds of them isn't one that a hand drew)
    if round.length() > 60 {
      continue
    }
    for i, k in round {
      let e = self.edges[k]
      for m in round[i + 1:] {
        let g = self.edges[m]
        if !e.box.meets(g.box, self.eps) {
          continue
        }
        guard curve_field(e.crv, e.t0, e.t1, self.across(f, g), 1, self.eps)
          is At(ts) else {
          continue
        }
        for t in ts {
          let p = e.crv.at(t)
          let (tg, d) = g.crv.nearest(p, g.t0, g.t1)
          if d > self.eps || self.at_end(e, p) || self.at_end(g, p) {
            continue
          }
          let v = self.vertex(p)
          self.cut(k, t, v)
          self.cut(m, tg, v)
          any = true
        }
      }
    }
  }
  any
}

///|
/// Marks where the edge `k`, at `t`, goes through or touches the face `i`.
fn Work::cross(
  self : Work,
  k : Int32,
  i : Int32,
  t : Double,
  p : @values.Vec3,
  through : Bool,
) -> Unit {
  let f = self.faces[i]
  let slack = if through && f.srf is (Net(_) | Wall(_) | Spun(_) | Cap(_)) {
    self.unsure(self.edges[k], t, f.srf.grad(p))
  } else {
    0.0
  }
  match self.place(f, p) {
    Out => ()
    In => {
      let v = self.vertex(p, slack~)
      self.cut(k, t, v)
      if through {
        self.pierced.push((i, v))
      }
      if !f.inside.contains(v) {
        f.inside.push(v)
      }
    }
    On(edges) => {
      let v = self.vertex(p, slack~)
      self.cut(k, t, v)
      for g in edges {
        self.cut(g.0, g.1, v)
      }
    }
  }
  if through {
    return
  }
  // a touch is found after the rest: where it is on an edge of the other body too, which this
  // one runs along, that is cut there as well
  for j, g in self.faces {
    if j == i ||
      g.op != f.op ||
      g.srf is Other(_) ||
      !g.box.holds(p, self.eps) ||
      g.srf.dist(p).abs() > self.eps {
      continue
    }
    if self.place(g, p) is On(edges) {
      let v = self.vertex(p)
      for x in edges {
        self.cut(x.0, x.1, v)
      }
    }
  }
}

///|
fn Work::at_end(self : Work, e : Edg, p : @values.Vec3) -> Bool {
  self.verts[e.v0].dist(p) <= self.eps || self.verts[e.v1].dist(p) <= self.eps
}

///|
/// Cuts an edge at a vertex, unless it ends there.
fn Work::cut(self : Work, edge : Int32, t : Double, v : Int32) -> Unit {
  let e = self.edges[edge]
  if v != e.v0 && v != e.v1 && !e.cuts.iter().any(c => c.1 == v) {
    e.cuts.push((t, v))
  }
}

///|
/// Cuts an edge where one of the other body is cut that runs along it there: each was cut by
/// what meets it, and only pieces with the same ends are one arc.
fn Work::share_cuts(self : Work) -> Unit {
  let shared = []
  for k, e in self.edges {
    if e.cuts.is_empty() {
      continue
    }
    let marks = [e.t0, ..e.cuts.map(c => c.0), e.t1]
    marks.sort()
    for c in e.cuts {
      let (t, v) = c
      let p = self.verts[v]
      // half way to the next cut on either side
      let beside = []
      for i, m in marks {
        if m == t {
          if i > 0 {
            beside.push(e.crv.at(t + (marks[i - 1] - t) * 0.5))
          }
          if i + 1 < marks.length() {
            beside.push(e.crv.at(t + (marks[i + 1] - t) * 0.5))
          }
        }
      }
      for j, g in self.edges {
        if j == k ||
          g.op == e.op ||
          !g.box.holds(p, self.eps) ||
          v == g.v0 ||
          v == g.v1 ||
          g.cuts.iter().any(x => x.1 == v) ||
          self.at_end(g, p) {
          continue
        }
        let (at, d) = g.crv.nearest(p, g.t0, g.t1)
        if d <= self.eps &&
          beside
          .iter()
          .any(q => {
            q.dist(p) > 10.0 * self.eps &&
            g.crv.nearest(q, g.t0, g.t1).1 <= self.eps
          }) {
          shared.push((j, at, v))
        }
      }
    }
  }
  for s in shared {
    self.cut(s.0, s.1, s.2)
  }
}

///|
/// Makes the arcs of the cut edges, one arc for edges that coincide.
fn Work::make_pieces(self : Work) -> Unit {
  // arcs by their ends, to find those that coincide
  let ends : Map[(Int32, Int32), Array[Int32]] = Map([])
  for k, e in self.edges {
    stable_sort(e.cuts, (a, b) => a.0.compare(b.0))
    let marks = [(e.t0, e.v0)]
    for c in e.cuts {
      marks.push(c)
    }
    marks.push((e.t1, e.v1))
    for i in 1..<marks.length() {
      let (t0, v0) = marks[i - 1]
      let (t1, v1) = marks[i]
      let arc = self.new_arc(Piece(k), e.crv, t0, t1, v0, v1)
      let key = if v0 < v1 { (v0, v1) } else { (v1, v0) }
      let mut found = None
      if ends.get(key) is Some(others) {
        for o in others {
          let other = self.arcs[o]
          if arc.same_run(other, self.eps) && other.same_run(arc, self.eps) {
            found = Some(other)
            break
          }
        }
      }
      let id = match found {
        Some(other) => other.id
        None => {
          self.arcs.push(arc)
          match ends.get(key) {
            Some(others) => others.push(arc.id)
            None => ends[key] = [arc.id]
          }
          arc.id
        }
      }
      let a = self.arcs[id]
      if e.op == 0 {
        a.on_a = true
      } else {
        a.on_b = true
      }
      let same = if v0 != v1 {
        a.v0 == v0
      } else {
        let t = a.crv.nearest(arc.middle(), a.t0, a.t1).0
        a.crv.ders(t).1.dot(arc.crv.ders(0.5 * (t0 + t1)).1) > 0.0
      }
      e.pieces.push((id, same, t0, t1))
    }
  }
}

///|
fn Work::new_arc(
  self : Work,
  src : ArcSource,
  crv : Crv,
  t0 : Double,
  t1 : Double,
  v0 : Int32,
  v1 : Int32,
  soft~ : Bool = false,
) -> Arc {
  {
    id: self.arcs.length(),
    src,
    crv,
    t0,
    t1,
    v0,
    v1,
    box: crv.bounds(t0, t1),
    on_a: false,
    on_b: false,
    soft,
  }
}

///|
/// The vertices on a face: its boundary's and those in its inside.
fn Work::vertices_on(self : Work, f : Fac) -> Array[Int32] {
  let out = f.inside.copy()
  for l in f.loops {
    for u in l {
      let e = self.edges[u.edge]
      out.push(e.v0)
      out.push(e.v1)
      for c in e.cuts {
        out.push(c.1)
      }
    }
  }
  for v in f.points {
    out.push(v)
  }
  out.sort()
  out.dedup()
  out
}

///|
/// Tells each face which corners of its own body lie inside it: a body may touch itself, and
/// the crossings drawn there are cut at them.
fn Work::own_corners(self : Work, region : Box, near : Array[Bool]) -> Unit {
  let eps = self.eps
  let corners : Array[Array[Int32]] = [[], []]
  let seen : Map[(Int32, Int32), Bool] = Map([])
  for e in self.edges {
    for v in [e.v0, e.v1, ..e.cuts.map(c => c.1)] {
      if !seen.contains((v, e.op)) && region.holds(self.verts[v], eps) {
        seen[(v, e.op)] = true
        corners[e.op].push(v)
      }
    }
  }
  for i, f in self.faces {
    if !near[i] || f.srf is Other(_) {
      continue
    }
    for v in corners[f.op] {
      let p = self.verts[v]
      if f.box.holds(p, eps) &&
        !f.inside.contains(v) &&
        !f.loops
        .iter()
        .any(l => {
          l
          .iter()
          .any(u => {
            let e = self.edges[u.edge]
            e.v0 == v || e.v1 == v || e.cuts.iter().any(c => c.1 == v)
          })
        }) &&
        f.srf.dist(p).abs() <= eps &&
        self.place(f, p) is In {
        f.inside.push(v)
      }
    }
  }
}

///|
/// Draws into each face the other operand's edges that run in it, and the curves in which
/// two faces cross.
fn Work::cut_faces(
  self : Work,
) -> Array[(Int32, Int32, Bool)] raise BooleanError {
  let eps = self.eps
  let region = self.boxes[0].common(self.boxes[1], eps)
  let near = self.faces.map(f => f.box.meets(region, eps))
  // the edges' arcs inside faces (one of both bodies may still lie inside a face, of a body
  // that touches itself there)
  for arc in self.arcs.copy() {
    if !arc.box.meets(region, eps) {
      continue
    }
    let shared = arc.on_a && arc.on_b
    let op = if arc.on_a { 0 } else { 1 }
    for i, f in self.faces {
      if (f.op == op && !shared) ||
        !near[i] ||
        f.srf is Other(_) ||
        !f.box.meets(arc.box, eps) {
        continue
      }
      let mut lies = true
      for f3 in [0.5, 0.2113, 0.7887] {
        let p = arc.crv.at(arc.t0 + f3 * (arc.t1 - arc.t0))
        if f.srf.dist(p).abs() > eps {
          lies = false
          break
        }
      }
      if lies && self.place(f, arc.middle()) is In {
        f.drawn.push(arc.id)
        for v in [arc.v0, arc.v1] {
          if !f.inside.contains(v) {
            f.inside.push(v)
          }
        }
        arc.on_a = true
        arc.on_b = true
      }
    }
  }
  self.own_corners(region, near)
  // the faces' crossings
  let same = []
  let on : Map[Int32, Array[Int32]] = Map([])
  for i, f in self.faces {
    if f.op != 0 || !near[i] {
      continue
    }
    for j in self.split..<self.faces.length() {
      let g = self.faces[j]
      if !near[j] || !f.box.meets(g.box, eps) {
        continue
      }
      if f.srf is Other(_) || g.srf is Other(_) {
        if self.apart(f, g) || self.meets_in_a_plane(f, g) {
          continue
        }
        raise NotCovered(
          "a \{f.srf.name()} face of the first body may meet a \{g.srf.name()} face of the second",
        )
      }
      // (such a pair's surfaces may also touch on the curve they share)
      if (
          f.srf is (Net(_) | Wall(_) | Spun(_) | Cap(_)) ||
          g.srf is (Net(_) | Wall(_) | Spun(_) | Cap(_))
        ) &&
        !(f.srf is Plane(..) || g.srf is Plane(..)) &&
        self.meets_in_a_plane(f, g) {
        continue
      }
      let here = f.box.common(g.box, 2.0 * eps)
      if same_within(f.srf, g.srf, here, eps) is Some(way) {
        same.push((i, j, way))
        continue
      }
      if shares_a_strip(f.srf, g.srf) {
        // one for part of the way
        same.push((i, j, true))
      }
      let rim = (f : Fac, g : Fac) => {
        f.srf is (Net(_) | Spun(_) | Cap(_)) &&
        g.srf is Plane(..) &&
        ({
          let rows = net_rows(f.rec)
          !rows.is_empty() &&
          [1.0, -1.0]
          .iter()
          .any(way => {
            stands_on(rows.map(row => row.map(q => way * g.srf.dist(q))), eps)
          })
        })
      }
      if rim(f, g) || rim(g, f) {
        // no more than an outer curve of the net is on the plane: an edge, met as edges are
        continue
      }
      if joint(f.srf, g.srf) is Some((c, t)) &&
        self.side_of(f, c, t) * self.side_of(g, c, t) < 0.0 {
        // two pieces of pipe, end to end: they share no more than their rims
        continue
      }
      let vf = on.get_or_init(i, () => self.vertices_on(f))
      let vg = on.get_or_init(j, () => self.vertices_on(g))
      let both = vf.filter(v => vg.contains(v))
      let found = try
        sections(f.srf, g.srf, here, both.map(v => self.verts[v]), eps)
      catch {
        NotCovered(_) | Ambiguous(_) if self.parted_by_a_plane(f, g) ||
          self.beside_a_twin(f, g) => continue
        e => raise e
      } noraise {
        l => l
      }
      for s in found {
        if self.beside_a_rim(f, g, s) {
          continue
        }
        if s.tangent {
          self.touches.push({ first: i, second: j, along: s, both, })
        } else {
          self.draw(i, j, s, both) |> ignore
        }
      }
    }
  }
  self.draw_seams()
  self.overlay()
  // where an edge goes through a face, one of its own faces must cross that face too
  for x in self.pierced {
    let f = self.faces[x.0]
    if !f.drawn
      .iter()
      .any(a => self.arcs[a].v0 == x.1 || self.arcs[a].v1 == x.1) {
      raise Ambiguous(
        "an edge goes through face \{f.idx} at \{show_point(self.verts[x.1])}, but no face with it",
      )
    }
  }
  same
}

///|
/// Cuts the rims at the joint of two bends where the curve in which these cross comes to
/// it. (Each rim runs along the other's surface there, and through nothing.)
fn Work::cut_elbows(self : Work) -> Unit {
  for i in 0..<self.split {
    for j in self.split..<self.faces.length() {
      let (f, g) = (self.faces[i], self.faces[j])
      guard f.box.meets(g.box, self.eps) &&
        bends(f.srf, g.srf) is Some({ c, r, e, .. }) else {
        continue
      }
      for r in [r, -r] {
        let p = along(c, r, e)
        let at = [f, g].map(h => (h, self.place(h, p)))
        if at.iter().any(h => h.1 is Out) {
          continue
        }
        let v = self.vertex(p)
        for h in at {
          match h.1 {
            On(edges) =>
              for e in edges {
                self.cut(e.0, e.1, v)
              }
            In => if !h.0.inside.contains(v) { h.0.inside.push(v) }
            Out => ()
          }
        }
      }
    }
  }
}

///|
/// Which side of the plane through `c` square to `t`, a joint of its surface's middle line,
/// a face is on: 1 or -1, or 0 when it is on both.
fn Work::side_of(
  self : Work,
  f : Fac,
  c : @values.Vec3,
  t : @values.Vec3,
) -> Double {
  // how far along the middle line from the joint
  let run = (p : @values.Vec3) => {
    match f.srf {
      Torus(a, big~, ..) => {
        let e = (c - a.o).scale(1.0 / big)
        let v = p - a.o
        big * @det.atan2(v.dot(t), v.dot(e))
      }
      _ => (p - c).dot(t)
    }
  }
  let half = match f.srf {
    Torus(_, big~, ..) => PI * big - self.eps
    _ => inf
  }
  let mut lo = inf
  let mut hi = -inf
  for l in f.loops {
    for u in l {
      let e = self.edges[u.edge]
      for k in 0..<=32 {
        let h = run(e.crv.at(e.t0 + (e.t1 - e.t0) * k.to_double() / 32.0))
        lo = dmin(lo, h)
        hi = dmax(hi, h)
      }
    }
  }
  if !(lo < hi) || lo < -half || hi > half {
    return 0.0
  }
  let m = 0.5 * (lo + hi)
  if f.srf is Torus(a, big~, r~) {
    // (its loops may as well bound the rest of the ring)
    let (s, k) = @det.sin_cos(m / big)
    let e = along((c - a.o).scale(k / big), s, t)
    let o = along(a.o, big, e)
    if !(0)
      .until(8)
      .any(i => {
        let (s, k) = @det.sin_cos(0.25 * PI * i.to_double() + 0.1)
        self.place(f, along(along(o, r * k, e), r * s, a.z)) is In
      }) {
      return 0.0
    }
  }
  if lo >= -self.eps && m > self.eps {
    1.0
  } else if hi <= self.eps && m < -self.eps {
    -1.0
  } else {
    0.0
  }
}

///|
/// Whether two faces, one of an unknown surface, are certainly apart.
fn Work::apart(self : Work, f : Fac, g : Fac) -> Bool {
  let (f, g) = if f.srf is Other(_) { (f, g) } else { (g, f) }
  self.hull_apart(f, g) || self.kept_apart(f, g)
}

///|
/// Whether the hull of the net of the first is clear of a plane or a cylinder.
fn Work::hull_apart(self : Work, f : Fac, g : Fac) -> Bool {
  let hull = net_points(f.rec)
  if hull.is_empty() {
    return false
  }
  let by = 2.0 * self.eps
  let mut lo = inf
  let mut hi = -inf
  for p in hull {
    let d = g.srf.dist(p)
    lo = dmin(d, lo)
    hi = dmax(d, hi)
  }
  match g.srf {
    Plane(..) => lo > by || hi < -by
    Cylinder(a, r~) => {
      if hi < -by {
        return true
      }
      let c = hull
        .fold(init=@values.vec3_zero, (s, p) => s + p)
        .scale(1.0 / hull.length().to_double())
      let v = c - a.o
      match unit(along(v, -v.dot(a.z), a.z)) {
        Some(u) => hull.iter().all(p => (p - a.o).dot(u) > r + by)
        None => false
      }
    }
    _ => false
  }
}

///|
/// How many cells may be looked at to tell two faces apart.
const APART : Int32 = 20000

///|
/// Whether the nets of two faces, cut finer and finer, show that they stay clear of each
/// other: by the other's equation where it has one, else by the boxes of the pieces.
fn Work::kept_apart(self : Work, f : Fac, g : Fac) -> Bool {
  let by = 2.0 * self.eps
  let pieces = (h : Fac) => {
    let found = match net_data(h.rec) {
      Some((uk, vk, rows)) => net_patches(uk, vk, rows) catch { _ => None }
      None => None
    }
    match found {
      Some((_, _, l)) => l.map(p => p.at)
      None => []
    }
  }
  let mine = pieces(f)
  if mine.is_empty() {
    return false
  }
  let mut seen = 0
  if !(g.srf is (Wall(_) | Net(_) | Spun(_) | Cap(_) | Other(_))) {
    let todo = []
    for p in mine {
      guard g.srf.equation(p) is Some(e) else { return false }
      todo.push(({ at: p, f: e, } : Cell))
    }
    while todo.pop() is Some(cell) {
      seen += 1
      if seen > APART {
        return false
      }
      if !cell.at.box().meets(g.box, by) {
        continue
      }
      let least = cell.at.w.c.fold(init=inf, (m, x) => dmin(x, m))
      guard g.srf.steep(least) is Some(k) else { return false }
      if cell.f.sign(k * by) != 0 {
        continue
      }
      let (u, v) = cell.at.spans()
      if u + v < by {
        return false
      }
      let second = v > u
      let (l, h) = cell.at.halves(second)
      let (e, i) = cell.f.halves(second)
      todo.push({ at: l, f: e, })
      todo.push({ at: h, f: i, })
    }
    return true
  }
  let theirs = pieces(g)
  if theirs.is_empty() {
    return false
  }
  let todo = []
  for p in mine {
    for q in theirs {
      todo.push((p, p.box(), q, q.box()))
    }
  }
  while todo.pop() is Some((p, a, q, b)) {
    seen += 1
    if seen > APART {
      return false
    }
    if !a.meets(b, by) || !a.meets(g.box, by) || !b.meets(f.box, by) {
      continue
    }
    if a.diagonal() + b.diagonal() < by {
      return false
    }
    // (the larger of the two)
    let first = a.diagonal() >= b.diagonal()
    let (u, v) = (if first { p } else { q }).spans()
    let (l, h) = (if first { p } else { q }).halves(v > u)
    for x in [l, h] {
      if first {
        todo.push((x, x.box(), q, b))
      } else {
        todo.push((p, a, x, x.box()))
      }
    }
  }
  true
}

///|
/// Whether a flat face's plane, or that of a round edge of either, keeps two faces
/// apart, one with a net, but for an outer curve of that surface that runs in the plane:
/// they meet nowhere but on edges, whose meetings are found as any edges' are.
fn Work::meets_in_a_plane(self : Work, f : Fac, g : Fac) -> Bool {
  let grids = [net_rows(f.rec), net_rows(g.rec)]
  if grids[0].is_empty() && grids[1].is_empty() {
    return false
  }
  let eps = self.eps
  let planes = []
  for p in self.faces {
    if p.srf is Plane(..) && p.box.meets(f.box, eps) && p.box.meets(g.box, eps) {
      planes.push(p.srf)
    }
  }
  for h in [f, g] {
    // (for a cylinder or a cone those across its axis at its corners)
    let axis = if h.srf is (Cylinder(a, ..) | Cone(a, ..)) {
      Some(a)
    } else {
      None
    }
    let heights = []
    for l in h.loops {
      for u in l {
        let e = self.edges[u.edge]
        if !e.box.meets(f.box, eps) || !e.box.meets(g.box, eps) {
          continue
        }
        if axis is Some(a) {
          for v in [e.v0, e.v1] {
            let z = (self.verts[v] - a.o).dot(a.z)
            if !heights.iter().any(y => (y - z).abs() < 0.1 * eps) {
              heights.push(z)
              planes.push(Plane(o=along(a.o, z, a.z), x=a.x, y=a.y, n=a.z))
            }
          }
        } else if e.crv is Conic(c) {
          planes.push(Plane(o=c.o, x=c.x, y=c.y, n=c.x.cross(c.y)))
        }
      }
    }
  }
  for plane in planes {
    for k, one in [f, g] {
      let other = if k == 0 { g } else { f }
      guard one.srf is (Other(_) | Net(_) | Wall(_) | Spun(_) | Cap(_)) &&
        !grids[k].is_empty() else {
        continue
      }
      for way in [1.0, -1.0] {
        let up = (q : @values.Vec3) => way * plane.dist(q)
        if stands_on(grids[k].map(row => row.map(up)), eps) &&
          (
            points_of(other, grids[1 - k]).all(q => up(q) <= eps) ||
            self.ends_under(other, plane, way)
          ) {
          return true
        }
      }
    }
  }
  false
}

///|
/// The heights of a net over a plane: none is under it, and only one outer row or column is
/// on it, or none, or that and the next, where the surface leaves the plane along its tangent.
/// (Each height of the surface is a mean of these, and some farther row has a share in it but
/// on that outer curve.)
fn stands_on(rows : Array[Array[Double]], eps : Double) -> Bool {
  let last = rows.length() - 1
  let wide = rows[0].length() - 1
  let only = (edge : (Int32, Int32) -> Bool) => {
    for i, row in rows {
      for j, h in row {
        if h < -eps || (h <= eps && !edge(i, j)) {
          return false
        }
      }
    }
    true
  }
  // (some row has to be off it)
  let (m, n) = (if last > 1 { 1 } else { 0 }, if wide > 1 { 1 } else { 0 })
  only((i, _) => i <= m) ||
  only((i, _) => i >= last - m) ||
  only((_, j) => j <= n) ||
  only((_, j) => j >= wide - n)
}

///|
/// Whether a cylinder's or a cone's face about an axis that stands on a plane lies under
/// it (`way` tells which side that is): the farthest along the axis are its edges.
fn Work::ends_under(self : Work, f : Fac, plane : Srf, way : Double) -> Bool {
  guard plane is Plane(n~, ..) &&
    f.srf is (Cylinder(a, ..) | Cone(a, ..)) &&
    a.z.cross(n).len() < 1.0e-9 &&
    !f.loops.is_empty() else {
    return false
  }
  f.loops
  .iter()
  .all(l => {
    l
    .iter()
    .all(u => {
      let e = self.edges[u.edge]
      match e.crv {
        Line(_, _) =>
          way * plane.dist(e.crv.at(e.t0)) <= self.eps &&
          way * plane.dist(e.crv.at(e.t1)) <= self.eps
        Conic(c) =>
          way * plane.dist(c.o) + @det.hypot(c.a * c.x.dot(n), c.b * c.y.dot(n)) <=
          self.eps
        Spline(c) =>
          c.ctrl.iter().all(h => way * plane.dist(vec3_of(h)) <= self.eps)
      }
    })
  })
}

///|
/// Whether a plane has two faces on its different sides, one of which reaches it only with
/// edges: they meet nowhere but on these. Such a plane is that of a flat face of either body,
/// or of a round edge of one of the two, as where a bend begins.
fn Work::parted_by_a_plane(self : Work, f : Fac, g : Fac) -> Bool {
  // a face that comes to the plane somewhere but on an edge would run along it there
  let stands = (h : Fac, n : @values.Vec3) => {
    match h.srf {
      Plane(n=m, ..) => m.cross(n).len() > 0.1
      Cylinder(a, ..) => a.z.cross(n).len() < 1.0e-9
      _ => false
    }
  }
  let parts = (plane : Srf) => {
    guard plane is Plane(n~, ..) && (stands(f, n) || stands(g, n)) else {
      return false
    }
    [1.0, -1.0]
    .iter()
    .any(way => self.lies_over(f, plane, way) && self.lies_over(g, plane, -way))
  }
  self.faces
  .iter()
  .any(p => {
    p.srf is Plane(..) &&
    p.box.meets(f.box, self.eps) &&
    p.box.meets(g.box, self.eps) &&
    parts(p.srf)
  }) ||
  [f, g]
  .iter()
  .any(h => {
    h.loops
    .iter()
    .any(l => {
      l
      .iter()
      .any(u => {
        guard self.edges[u.edge].crv is Conic(c) else { return false }
        parts(Plane(o=c.o, x=c.x, y=c.y, n=c.x.cross(c.y)))
      })
    })
  })
}

///|
/// Whether one of two faces lies within a face of the other's own body, as where a body is
/// joined with its copy. Then it meets the other only where that face does: on the edges of a
/// sound body, which are found with the edges.
fn Work::beside_a_twin(self : Work, f : Fac, g : Fac) -> Bool {
  [(f, g), (g, f)]
  .iter()
  .any(pair => {
    let (x, y) = pair
    self.faces
    .iter()
    .any(t => {
      t.op == y.op &&
      t.idx != y.idx &&
      !(t.srf is Other(_)) &&
      self.is_within(x, t)
    })
  })
}

///|
/// Whether the face `x` lies within the face `t`: on one surface with it, no point of its edges
/// outside, and none of the other's edges inside it.
fn Work::is_within(self : Work, x : Fac, t : Fac) -> Bool {
  let eps = self.eps
  let b = t.box
  if x.box.x0 < b.x0 - eps ||
    x.box.y0 < b.y0 - eps ||
    x.box.z0 < b.z0 - eps ||
    x.box.x1 > b.x1 + eps ||
    x.box.y1 > b.y1 + eps ||
    x.box.z1 > b.z1 + eps ||
    x.loops.is_empty() {
    return false
  }
  guard same_within(x.srf, t.srf, x.box, eps) is Some(_) else { return false }
  let all = (h : Fac, ok : (Place) -> Bool, other : Fac) => {
    h.loops
    .iter()
    .all(l => {
      l
      .iter()
      .all(u => {
        let e = self.edges[u.edge]
        (0)
        .until(17)
        .all(k => {
          let p = e.crv.at(e.t0 + (e.t1 - e.t0) * k.to_double() / 16.0)
          ok(self.place(other, p))
        })
      })
    })
  }
  all(x, p => !(p is Out), t) && all(t, p => !(p is In), x)
}

///|
/// Whether all of a face lies on one side of a plane, `way` telling which: its edges do, and
/// so does each point inside it where it runs level with the plane.
fn Work::lies_over(self : Work, f : Fac, plane : Srf, way : Double) -> Bool {
  guard plane is Plane(n~, ..) && !f.loops.is_empty() else { return false }
  let over = (p : @values.Vec3) => way * plane.dist(p) >= -self.eps
  for l in f.loops {
    for u in l {
      let e = self.edges[u.edge]
      if !over(e.crv.at(e.t0)) || !over(e.crv.at(e.t1)) {
        return false
      }
      match e.crv {
        Line(_, _) => ()
        Conic(c) => {
          let level = @det.atan2(c.b * c.y.dot(n), c.a * c.x.dot(n))
          for k in -4..<=4 {
            let t = level + k.to_double() * PI
            if t > e.t0 && t < e.t1 && !over(e.crv.at(t)) {
              return false
            }
          }
        }
        Spline(c) =>
          if !c.ctrl.iter().all(h => over(vec3_of(h))) {
            return false
          }
      }
    }
  }
  let level = match f.srf {
    // (straight lines run through each point of these, to an edge or a tip)
    Plane(..) | Cylinder(_, ..) => []
    Cone(a, r0~, k~, ..) => [along(a.o, -r0 / k, a.z)]
    Sphere(a, r~) => [along(a.o, r, n), along(a.o, -r, n)]
    Torus(a, big~, r~) => {
      let out = n - a.z.scale(n.dot(a.z))
      guard out.len() > 1.0e-3 && unit(out) is Some(u) else { return false }
      let l = []
      for x in [big, -big] {
        for y in [r, -r] {
          l.push(along(along(a.o, x, u), y, n))
        }
      }
      l
    }
    _ => return false
  }
  level.iter().all(p => over(p) || self.place(f, p) is Out)
}

///|
/// Points whose hull holds a face: its net's, else its box's corners.
fn points_of(f : Fac, rows : Array[Array[@values.Vec3]]) -> Array[@values.Vec3] {
  if f.srf is (Other(_) | Net(_) | Wall(_) | Spun(_) | Cap(_)) &&
    !rows.is_empty() {
    return rows.flatten()
  }
  let out = []
  for x in [f.box.x0, f.box.x1] {
    for y in [f.box.y0, f.box.y1] {
      for z in [f.box.z0, f.box.z1] {
        out.push(@values.vec3(x, y, z))
      }
    }
  }
  out
}

///|
/// Draws the parts of a crossing curve that lie in both faces, and tells which arcs they
/// are. Along a `soft` one the faces only touch: its new arcs are made and told, and those
/// already drawn along it told, no more.
fn Work::draw(
  self : Work,
  i : Int32,
  j : Int32,
  s : Section,
  both : Array[Int32],
  soft~ : Bool = false,
) -> Array[Int32] raise BooleanError {
  let ids = []
  let eps = self.eps
  let f = self.faces[i]
  let g = self.faces[j]
  let marks : Array[(Double, Int32)] = []
  for v in both {
    let p = self.verts[v]
    let (t, d) = s.crv.nearest(p, s.t0, s.t1)
    // a vertex within the tolerance of both faces may lie farther from where they cross
    let c = s.crv.at(t)
    let sine = f.srf.grad(c).cross(g.srf.grad(c)).len()
    if d <= eps * dmin(2.0 / dmax(sine, 1.0e-3), 50.0) {
      marks.push((t, v))
    }
  }
  let lies = (p : @values.Vec3) => {
    let a = self.place(f, p)
    if a is Out {
      0
    } else {
      match self.place(g, p) {
        Out => 0
        In => if a is In { 2 } else { 1 }
        On(_) => 1
      }
    }
  }
  // a curve's own ends: a closed one's start, where another branch crosses
  let own = if s.closed { [s.t0] } else { [s.t0, s.t1] }
  let bounded = s.closed || s.crv is Conic(_) || s.crv is Spline(_)
  if bounded {
    for t in own {
      let p = s.crv.at(t)
      // (a branch may come back to where it began: both ends count)
      if !marks
        .iter()
        .any(m => {
          self.verts[m.1].dist(p) <= eps &&
          (s.closed || (m.0 - t).abs() < 0.5 * (s.t1 - s.t0))
        }) &&
        lies(p) > 0 {
        let v = self.vertex(p)
        marks.push((t, v))
        for h in [f, g] {
          if !h.inside.contains(v) {
            h.inside.push(v)
          }
        }
      }
    }
  }
  let s = match s.crv {
    Spline(c) if s.traced => {
      let c = c.noded(f.srf, g.srf, marks.map(m => m.0))
      // a mark by a node is at it
      for i, m in marks {
        for k in c.knots {
          if (k - m.0).abs() < 1.0e-6 {
            marks[i] = (k, m.1)
          }
        }
      }
      { ..s, crv: Spline(c), }
    }
    _ => s
  }
  if s.closed {
    // the start as both ends
    let start = s.crv.at(s.t0)
    let near = (m : (Double, Int32)) => {
      self.verts[m.1].dist(start) <= eps ||
      m.0 - s.t0 <= 1.0e-12 ||
      s.t1 - m.0 <= 1.0e-12
    }
    let first = marks.filter(near)
    if first.is_empty() {
      stable_sort(marks, (a, b) => a.0.compare(b.0))
      if marks.length() > 0 {
        let m = marks[0]
        marks.push((m.0 + (s.t1 - s.t0), m.1))
      }
    } else {
      let v = first[0].1
      let rest = marks.filter(m => !near(m))
      marks.clear()
      marks.push((s.t0, v))
      for m in rest {
        marks.push(m)
      }
      marks.push((s.t1, v))
    }
  }
  stable_sort(marks, (a, b) => a.0.compare(b.0))
  let common = f.box.common(g.box, eps)
  // where no piece of the curve leaves a vertex it isn't in both faces, or runs by an edge of
  // one: if it is, clear of all edges, the vertex it ends at wasn't found. (Its pieces may be a
  // thousand times as long as the faces.)
  let clear = (p : @values.Vec3) => {
    [f, g]
    .iter()
    .all(h => {
      h.loops
      .iter()
      .all(l => {
        l
        .iter()
        .all(u => {
          let e = self.edges[u.edge]
          !e.box.holds(p, 4.0 * eps) ||
          e.crv.nearest(p, e.t0, e.t1).1 > 4.0 * eps
        })
      })
    })
  }
  // Where the faces only touch along the curve, or cross twice with less than the tolerance
  // between, the gap has one sign on both sides of it: nothing is lost with such a curve.
  let touches = (p : @values.Vec3, along : @values.Vec3) => {
    let w = unit_or_z(unit_or_z(f.srf.grad(p)).cross(along))
    let side = (w : @values.Vec3) => {
      let mut h = 10.0 * eps
      while h < common.diagonal() {
        let mut q = p + w.scale(h)
        for _ in 0..<4 {
          q = q - unit_or_z(f.srf.grad(q)).scale(f.srf.dist(q))
        }
        let d = g.srf.dist(q)
        if d.abs() > eps {
          return d
        }
        h = 1.25 * h
      }
      0.0
    }
    side(w) * side(-w) > 0.0
  }
  let ends = (from : Double, to : Double) => {
    let start = s.crv.at(from)
    let mut step = to - from
    for _ in 0..<48 {
      step = 0.5 * step
      let p = s.crv.at(from + step)
      if p.dist(start) <= 20.0 * eps {
        break
      }
      if common.holds(p, 0.0) &&
        lies(p) == 2 &&
        clear(p) &&
        !touches(p, s.crv.ders(from + step).1) {
        raise Ambiguous(
          "faces \{f.idx} and \{g.idx} cross beyond \{show_point(start)}, but no edge ends that",
        )
      }
    }
  }
  if !s.closed && !marks.is_empty() {
    ends(marks[0].0, s.t0)
    ends(marks[marks.length() - 1].0, s.t1)
  }
  for k in 1..<marks.length() {
    let (t0, v0) = marks[k - 1]
    let (t1, v1) = marks[k]
    if v0 == v1 && !(marks.length() == 2 && t1 - t0 > 0.5 * (s.t1 - s.t0)) {
      continue
    }
    let (p, q) = (self.verts[v0], self.verts[v1])
    if v0 != v1 &&
      p.dist(q) <= 2.0 * eps &&
      s.crv.at(t0).dist(s.crv.at(t1)) <= eps {
      self.near.push((p + q).scale(0.5))
    }
    let crv = if s.closed && t1 > s.t1 {
      match s.crv {
        // the piece over the start of a traced curve
        Spline(c) => Crv::Spline(c.rolled(t0))
        c => c
      }
    } else {
      s.crv
    }
    let mut most = 0
    let mut least = 2
    for q in [0.5, 0.2113, 0.7887, 0.0541, 0.9459] {
      let state = lies(crv.at(t0 + q * (t1 - t0)))
      most = most.max(state)
      least = least.min(state)
    }
    if most == 2 && least == 0 {
      raise Ambiguous(
        "faces \{f.idx} and \{g.idx} leave each other near \{show_point(crv.at(0.5 * (t0 + t1)))} without crossing an edge",
      )
    }
    // (a soft one may run along an edge of one of them)
    if most < 2 && !(soft && least == 1) {
      if t1 <= s.t1 {
        ends(t0, t1)
        ends(t1, t0)
      }
      continue
    }
    let arc = self.new_arc(Cut({ ..s, crv, }, i, j), crv, t0, t1, v0, v1, soft~)
    // another pair's crossing or an edge along the same run
    let mut twin = None
    for h in [f, g] {
      for a in h.drawn {
        let o = self.arcs[a]
        if ((o.v0 == v0 && o.v1 == v1) || (o.v0 == v1 && o.v1 == v0)) &&
          arc.same_run(o, 4.0 * eps) {
          twin = Some(a)
        }
      }
    }
    if soft {
      let made = (o : Arc) => {
        o.soft &&
        ((o.v0 == v0 && o.v1 == v1) || (o.v0 == v1 && o.v1 == v0)) &&
        arc.same_run(o, 4.0 * eps)
      }
      if twin is Some(a) {
        ids.push(a)
      } else if !self.arcs.iter().any(made) {
        arc.on_a = true
        arc.on_b = true
        self.arcs.push(arc)
        ids.push(arc.id)
      }
      continue
    }
    let id = match twin {
      Some(a) => a
      None => {
        self.arcs.push(arc)
        arc.id
      }
    }
    self.arcs[id].on_a = true
    self.arcs[id].on_b = true
    for h in [f, g] {
      if !h.drawn.contains(id) {
        h.drawn.push(id)
      }
    }
    ids.push(id)
  }
  ids
}

///|
/// The closed spline with its start moved to the knot span of `t`: its domain is doubled
/// so that pieces over the old start run on.
fn SplineCrv::rolled(self : SplineCrv, _t : Double) -> SplineCrv {
  let (lo, hi) = self.domain()
  let l = hi - lo
  let n = self.ctrl.length()
  let knots = self.knots.copy()
  knots.pop() |> ignore
  for i in (self.p + 1)..<self.knots.length() {
    knots.push(self.knots[i] + l)
  }
  let ctrl = self.ctrl.copy()
  for i in 1..<n {
    ctrl.push(self.ctrl[i])
  }
  match SplineCrv::new(knots, ctrl, self.rational) {
    Some(s) => s
    None => self
  }
}

///|
/// Where a body touches itself along a line, arcs drawn in one face may run together
/// between different vertices: each is cut at the others', and pieces that are then the
/// same become one arc.
fn Work::overlay(self : Work) -> Unit {
  let cuts : Map[Int32, Array[(Double, Int32)]] = Map([])
  for f in self.faces {
    if f.drawn.is_empty() {
      continue
    }
    // (an edge that runs along the other body's face goes through nothing, so a crossing may
    // end amid the face's own edge too)
    let all = f.drawn.copy()
    for l in f.loops {
      for u in l {
        for piece in self.edges[u.edge].pieces {
          if !all.contains(piece.0) {
            all.push(piece.0)
          }
        }
      }
    }
    for a in all {
      let x = self.arcs[a]
      for b in f.drawn {
        if a == b {
          continue
        }
        let y = self.arcs[b]
        if !x.box.meets(y.box, self.eps) {
          continue
        }
        for v in [y.v0, y.v1] {
          let p = self.verts[v]
          if v == x.v0 ||
            v == x.v1 ||
            !x.box.holds(p, self.eps) ||
            self.verts[x.v0].dist(p) <= self.eps ||
            self.verts[x.v1].dist(p) <= self.eps {
            continue
          }
          let (t, d) = x.crv.nearest(p, x.t0, x.t1)
          if d > self.eps {
            continue
          }
          match cuts.get(a) {
            Some(l) => if !l.iter().any(c => c.1 == v) { l.push((t, v)) }
            None => cuts[a] = [(t, v)]
          }
        }
      }
    }
  }
  if cuts.is_empty() {
    return
  }
  // what stands for each cut arc: pieces, and whether each runs its way
  let now : Map[Int32, Array[(Int32, Bool)]] = Map([])
  let ends : Map[(Int32, Int32), Array[Int32]] = Map([])
  let key = (x : Arc) => (x.v0.min(x.v1), x.v0.max(x.v1))
  for f in self.faces {
    for a in f.drawn {
      if !cuts.contains(a) {
        let l = ends.get_or_init(key(self.arcs[a]), () => [])
        if !l.contains(a) {
          l.push(a)
        }
      }
    }
  }
  for a, l in cuts {
    let x = self.arcs[a]
    l.push((x.t0, x.v0))
    l.push((x.t1, x.v1))
    stable_sort(l, (a, b) => a.0.compare(b.0))
    let out = []
    for k in 1..<l.length() {
      let (t0, v0) = l[k - 1]
      let (t1, v1) = l[k]
      let y = self.new_arc(x.src, x.crv, t0, t1, v0, v1)
      y.on_a = x.on_a
      y.on_b = x.on_b
      let others = ends.get_or_init(key(y), () => [])
      let twin = others
        .iter()
        .find_first(o => {
          let z = self.arcs[o]
          y.same_run(z, self.eps) && z.same_run(y, self.eps)
        })
      match twin {
        Some(o) => {
          let z = self.arcs[o]
          z.on_a = z.on_a || y.on_a
          z.on_b = z.on_b || y.on_b
          out.push((o, z.v0 == v0))
        }
        None => {
          self.arcs.push(y)
          others.push(y.id)
          out.push((y.id, true))
        }
      }
    }
    now[a] = out
  }
  for f in self.faces {
    if f.drawn.iter().any(a => now.contains(a)) {
      let old = f.drawn.copy()
      f.drawn.clear()
      for a in old {
        for p in now.get_or_default(a, [(a, true)]) {
          if !f.drawn.contains(p.0) {
            f.drawn.push(p.0)
          }
        }
      }
    }
  }
  for e in self.edges {
    if e.pieces.iter().any(p => now.contains(p.0)) {
      let old = e.pieces.copy()
      e.pieces.clear()
      for p in old {
        guard now.get(p.0) is Some(l) else {
          e.pieces.push(p)
          continue
        }
        let mut from = p.2
        for k in 0..<l.length() {
          let (id, way) = l[if p.1 { k } else { l.length() - 1 - k }]
          let same = way == p.1
          let a = self.arcs[id]
          let to = if k + 1 == l.length() {
            p.3
          } else {
            let v = if same { a.v1 } else { a.v0 }
            e.crv.nearest(self.verts[v], e.t0, e.t1).0
          }
          e.pieces.push((id, same, from, to))
          from = to
        }
      }
    }
  }
}

///|
/// Whether a curve round both of two such walls is no other than a rim beside it. The walls part
/// so slowly from where they cross that a whole rim of one can lie on the other within the
/// tolerance, a little above or below the curve: that rim is where the bodies meet, and the
/// curve would be the same boundary once more.
fn Work::beside_a_rim(self : Work, f : Fac, g : Fac, s : Section) -> Bool {
  guard f.srf is Cylinder(p, r~) &&
    g.srf is Cylinder(q, r=other) &&
    (r - other).abs() <= 2.0e-6 &&
    p.z.cross(q.z).len() < 0.1 &&
    s.crv is Conic(c) &&
    unit(c.x.cross(c.y)) is Some(n) &&
    n.dot(p.z).abs() > 0.9 else {
    return false
  }
  [(f, g), (g, f)]
  .iter()
  .any(pair => {
    pair.0.loops
    .iter()
    .any(l => {
      l
      .iter()
      .any(u => {
        let e = self.edges[u.edge]
        e.v0 == e.v1 &&
        e.crv is Conic(_) &&
        e.crv
        .stations(e.t0, e.t1, 24)
        .iter()
        .all(t => pair.1.srf.dist(e.crv.at(t)).abs() <= self.eps)
      })
    })
  })
}

///|
/// Cuts the edges that run on both of two round walls of one radius whose axes cross at a
/// small angle, where the walls' crossing leaves them: a hole's rim, all on the pin in it when
/// that leans about a line in the rim's plane. (Such an edge goes through nothing.)
fn Work::cut_leans(self : Work) -> Unit raise BooleanError {
  for i in 0..<self.split {
    for j in self.split..<self.faces.length() {
      let (f, g) = (self.faces[i], self.faces[j])
      guard f.srf is Cylinder(p, r~) &&
        g.srf is Cylinder(q, r=s) &&
        (r - s).abs() <= 2.0e-6 &&
        p.z.cross(q.z).len() < 0.1 &&
        f.box.meets(g.box, self.eps) else {
        continue
      }
      let mut found : Array[Section]? = None
      for h in [f, g] {
        let other = if h.op == f.op { g } else { f }
        for l in h.loops {
          for u in l {
            let e = self.edges[u.edge]
            guard e.box.meets(other.box, self.eps) &&
              curve_surface(e.crv, e.t0, e.t1, other.srf, self.eps) is Along else {
              continue
            }
            let lines = match found {
              Some(x) => x
              None => {
                let here = f.box.common(g.box, 2.0 * self.eps)
                sections(f.srf, g.srf, here, [], self.eps) catch {
                  _ => []
                }
              }
            }
            found = Some(lines)
            for line in lines {
              guard line.crv is Conic(c) && !self.beside_a_rim(f, g, line) else {
                continue
              }
              let flat = Srf::Plane(o=c.o, x=c.x, y=c.y, n=c.x.cross(c.y))
              guard curve_surface(e.crv, e.t0, e.t1, flat, self.eps) is At(ts) else {
                continue
              }
              for t in ts {
                let p = e.crv.at(t)
                if self.at_end(e, p) ||
                  line.crv.nearest(p, line.t0, line.t1).1 > self.eps {
                  continue
                }
                let at = self.place(other, p)
                if at is Out {
                  continue
                }
                let v = self.vertex(p)
                self.cut(u.edge, t, v)
                match at {
                  On(edges) =>
                    for x in edges {
                      self.cut(x.0, x.1, v)
                    }
                  _ => if !other.inside.contains(v) { other.inside.push(v) }
                }
              }
            }
          }
        }
      }
    }
  }
}
