// Which sheets are sewn to each other where more than two meet along an edge:
// solidcore-kernel's heal/stitch/p2.rs (`do_stitching`'s vertex order, `glue_edges_at_vertex`,
// `RadialGlue`) and p1.rs (`sort_by_param`).

///|
/// `sort_by_param`: indices of `param` in rising order, one that ties put before its equals
/// unless they are the last.
fn sorted_by_insertion(param : Array[Double]) -> Array[Int32] {
  let sorted : Array[Int32] = []
  for i, t in param {
    if sorted.is_empty() || t >= param[sorted[sorted.length() - 1]] {
      sorted.push(i)
    } else if t <= param[sorted[0]] {
      sorted.insert(0, i)
    } else {
      let mut low = 0
      let mut high = sorted.length() - 1
      while low != high - 1 && low != high {
        let mid = (low + high) / 2
        if t > param[sorted[mid]] {
          low = mid
        } else {
          high = mid
        }
      }
      sorted.insert(high, i)
    }
  }
  sorted
}

///|
/// The vertices as the record in canonical order lists them (first met walking the edges, those
/// as first met walking the faces, backwards on one turned over).
fn Net::listed_vertices(self : Net) -> Array[Int32] raise SurfacesError {
  let met = self.edges.map(_ => false)
  let known = self.vertices.map(_ => false)
  let out = []
  for f in self.faces {
    for l in f.loops {
      for k in 0..<l.length() {
        let u = at(l, if f.forward { k } else { l.length() - 1 - k })
        if at(met, u.edge) {
          continue
        }
        put(met, u.edge, true)
        let e = at(self.edges, u.edge)
        for v in [e.ends.0, e.ends.1] {
          if !at(known, v) {
            put(known, v, true)
            out.push(v)
          }
        }
      }
    }
  }
  out
}

///|
/// The edges at each vertex in the order the sewing goes through them, the vertices themselves
/// in its order: vertices within `tol` of each other are one, the first along (1, 1, 1) and then
/// those its search finds, unless a later one has more edges.
fn Net::edges_at_joints(
  self : Net,
  tol : Double,
) -> Array[Array[Int32]] raise SurfacesError {
  let touching : Array[Array[Int32]] = self.vertices.map(_ => [])
  for f in self.faces {
    for l in f.loops {
      for u in l {
        let e = at(self.edges, u.edge)
        for v in [e.ends.0, e.ends.1] {
          if !at(touching, v).contains(u.edge) {
            at(touching, v).push(u.edge)
          }
        }
      }
    }
  }
  let listed = self.listed_vertices()
  let way = unit_of(v3(1.0, 1.0, 1.0))
  let param = listed.map(v => way.dot(self.vertices[v].point))
  let sorted = sorted_by_insertion(param)
  let done = listed.map(_ => false)
  let kept : Array[Array[Int32]?] = listed.map(_ => None)
  for i, s in sorted {
    if at(done, s) {
      continue
    }
    put(done, s, true)
    let p = at(self.vertices, at(listed, s)).point
    let near = []
    for j in (i + 1)..<sorted.length() {
      let r = at(sorted, j)
      if at(done, r) {
        continue
      }
      if at(param, r) - at(param, s) > tol {
        break
      }
      if p.dist(at(self.vertices, at(listed, r)).point) < tol {
        near.push(r)
        put(done, r, true)
      }
    }
    let mut stays = s
    let mut edges = at(touching, at(listed, s))
    for r in near {
      let more = at(touching, at(listed, r))
      if more.length() > edges.length() {
        stays = r
        edges = [..more, ..edges]
      } else {
        edges = [..edges, ..more]
      }
    }
    put(kept, stays, Some(edges))
  }
  kept.filter_map(x => x)
}

///|
/// Whether `p` is a point that sums and halves reach without rounding (multiples of 1/1024 mm).
fn exact_point(p : @values.Vec3) -> Bool {
  let short = (x : Double) => {
    x.abs() < 1.0e9 && (x * 1024.0).floor() == x * 1024.0
  }
  short(p.x) && short(p.y) && short(p.z)
}

///|
/// For each edge, whether the order at one of its ends hangs on rounding: vertices there that
/// are one within `tol` and equally far along (1, 1, 1) but for rounding. The original's corners
/// come rounded another way, so even equal ones count, unless nothing was rounded.
fn Net::unsteady(self : Net, tol : Double) -> Array[Bool] raise SurfacesError {
  let way = unit_of(v3(1.0, 1.0, 1.0))
  let mut size = 1.0
  for v in self.vertices {
    size = fmax(size, v.point.len())
  }
  let noise = size * 1.0e-11
  let count = self.uses()
  let ends = []
  for i, e in self.edges {
    if count[i] == 1 {
      for v in [e.ends.0, e.ends.1] {
        ends.push((i, at(self.vertices, v).point, v))
      }
    }
  }
  let out = self.edges.map(_ => false)
  for i, a in ends {
    for b in ends[:i] {
      let apart = (way.dot(a.1) - way.dot(b.1)).abs()
      if a.2 != b.2 &&
        apart < noise &&
        a.1.dist(b.1) < tol &&
        !(a.1 == b.1 && exact_point(a.1)) {
        put(out, a.0, true)
        put(out, b.0, true)
      }
    }
  }
  out
}

///|
/// Whether faces `f` and `g` lie in one plane.
fn Net::level_with(
  self : Net,
  f : Int32,
  g : Int32,
) -> Bool raise SurfacesError {
  match (at(self.faces, f).surface, at(self.faces, g).surface) {
    (Plane(origin=p, u_axis=a, v_axis=b), Plane(origin=q, u_axis=c, v_axis=d)) => {
      let n = unit_of(a.cross(b))
      n.cross(unit_of(c.cross(d))).len() < 1.0e-6 &&
      (q - p).dot(n).abs() < 1.0e-4
    }
    (Plane(..), _) | (_, Plane(..)) => false
    _ => true
  }
}

///|
/// The boundary edges to sew to each other, where more than two run together somewhere; `None`
/// where none do. The vertices within `tol` are already one, `at_joints` as they were before.
fn Net::pairs_round_lines(
  self : Net,
  at_joints : Array[Array[Int32]],
  unsteady : Array[Bool],
  tol : Double,
) -> Array[(Int32, Int32)]? raise SurfacesError {
  let count = self.uses()
  // the boundary edges running the same course as each
  let same : Array[Array[Int32]] = self.edges.map(_ => [])
  let mut many = false
  for a in 0..<self.edges.length() {
    if count[a] != 1 {
      continue
    }
    let ea = self.edges[a]
    for b in 0..<a {
      if count[b] != 1 {
        continue
      }
      let eb = self.edges[b]
      let turned = ea.ends == (eb.ends.1, eb.ends.0)
      if (ea.ends == eb.ends || turned) &&
        !(course(ea, eb, turned, tol) is Apart) {
        same[a].push(b)
        same[b].push(a)
        if same[a].length() > 1 || same[b].length() > 1 {
          many = true
        }
      }
    }
  }
  if !many {
    return None
  }
  let face_of : Array[Int32] = self.edges.map(_ => -1)
  for i, f in self.faces {
    for l in f.loops {
      for u in l {
        put(face_of, u.edge, i)
      }
    }
  }
  // which two are sewn is told only where rounding has no say in it, or makes no difference:
  // three sheets, none level with another
  for a, others in same {
    if others.length() > 1 && [a, ..others].iter().any(e => at(unsteady, e)) {
      let faces = [a, ..others].map(e => face_of[e])
      let mut alike = faces.length() > 3
      for i, f in faces {
        for g in faces[:i] {
          alike = alike || self.level_with(f, g)
        }
      }
      if alike {
        raise NotCovered(
          "sewing more than two sheets along one edge, where rounding decides which two",
        )
      }
    }
  }
  let taken = self.edges.map(_ => false)
  let out = []
  for edges in at_joints {
    for a in edges {
      if at(taken, a) || at(count, a) != 1 {
        continue
      }
      for b in edges {
        if b == a || at(taken, b) || !at(same, a).contains(b) {
          continue
        }
        // each pair once, in the list's order
        let mut later = false
        for x in edges {
          if x == a {
            later = true
          }
          if x == b {
            break
          }
        }
        let others = at(same, a).filter(o => {
          o != b && !taken[o] && edges.contains(o)
        })
        if later && !self.crosses(face_of, a, b, others) {
          put(taken, a, true)
          put(taken, b, true)
          out.push((a, b))
          break
        }
      }
    }
  }
  Some(out)
}

///|
/// `RadialGlue::crosses`: whether sewing `a` to `b` leaves one of the `others` on each side of
/// them round their line.
fn Net::crosses(
  self : Net,
  face_of : Array[Int32],
  a : Int32,
  b : Int32,
  others : Array[Int32],
) -> Bool raise SurfacesError {
  if others.length() < 2 {
    return false
  }
  let faces = []
  for e in [a, b, ..others] {
    let f = at(face_of, e)
    if faces.contains(f) {
      return false
    }
    faces.push(f)
  }
  let edge = at(self.edges, a)
  let (t0, t1) = edge.interval
  let (p, along) = curve_at(edge.parameters(), (t0 + t1) / 2.0)
  let axis = unit_of(along)
  let into = (e : Int32) => {
    let f = at(self.faces, at(face_of, e))
    let mut way = v3(0.0, 0.0, 0.0)
    for l in f.loops {
      for u in l {
        if u.edge == e {
          let own = at(self.edges, e)
          let (t, _) = nearest_on(own.parameters(), own.interval, p)
          let (_, d) = curve_at(own.parameters(), t)
          // the face lies left of its loop, seen from where its surface's own normal points
          let left = f.facing(p).cross(d)
          way = if u.forward == f.forward { left } else { left.scale(-1.0) }
        }
      }
    }
    way - axis.scale(way.dot(axis))
  }
  let start = into(a)
  let side = axis.cross(start)
  let angle = (e : Int32) => {
    let w = into(e)
    let r = @det.atan2(w.dot(side), w.dot(start))
    if r < 0.0 {
      r + @values.TAU
    } else {
      r
    }
  }
  let to = angle(b)
  let mut inside = false
  let mut outside = false
  for o in others {
    let r = angle(o)
    inside = inside || (r > 0.0 && r < to)
    outside = outside || r > to
  }
  inside && outside
}
