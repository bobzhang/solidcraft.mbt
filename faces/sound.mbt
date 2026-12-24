// New in this port, not ported: whether a body put together by extending faces runs through
// itself. The original asks its kernel's checker the same (delete_face.rs, checked_locally).

///|
priv struct Tri {
  a : @values.Vec3
  b : @values.Vec3
  c : @values.Vec3
}

///|
fn Tri::ends(self : Tri) -> (@values.Vec3, @values.Vec3) {
  let lo = (x : Double, y : Double, z : Double) => fmin(x, fmin(y, z))
  let hi = (x : Double, y : Double, z : Double) => fmax(x, fmax(y, z))
  (
    v3(
      lo(self.a.x, self.b.x, self.c.x),
      lo(self.a.y, self.b.y, self.c.y),
      lo(self.a.z, self.b.z, self.c.z),
    ),
    v3(
      hi(self.a.x, self.b.x, self.c.x),
      hi(self.a.y, self.b.y, self.c.y),
      hi(self.a.z, self.b.z, self.c.z),
    ),
  )
}

///|
/// Whether two triangles go through each other by more than `slack`.
fn Tri::through(self : Tri, o : Tri, slack : Double) -> Bool {
  let n = unit_or((self.b - self.a).cross(self.c - self.a))
  let m = unit_or((o.b - o.a).cross(o.c - o.a))
  // each on both sides of the other's plane
  let heights = (t : Tri, p : @values.Vec3, n : @values.Vec3) => {
    [(t.a - p).dot(n), (t.b - p).dot(n), (t.c - p).dot(n)]
  }
  let split = (h : Array[Double]) => {
    let lo = fmin(h[0], fmin(h[1], h[2]))
    let hi = fmax(h[0], fmax(h[1], h[2]))
    lo < -slack && hi > slack
  }
  let hs = heights(self, o.a, m)
  let ho = heights(o, self.a, n)
  if !split(hs) || !split(ho) {
    return false
  }
  let d = unit_or(n.cross(m))
  // the stretch of the common line each covers
  let stretch = (t : Tri, h : Array[Double]) => {
    let pts = [t.a, t.b, t.c]
    let mut lo = 1.0e300
    let mut hi = -1.0e300
    for i in 0..<3 {
      let j = (i + 1) % 3
      if (h[i] < 0.0) != (h[j] < 0.0) {
        let f = h[i] / (h[i] - h[j])
        let x = (pts[i] + (pts[j] - pts[i]).scale(f)).dot(d)
        lo = fmin(lo, x)
        hi = fmax(hi, x)
      }
    }
    (lo, hi)
  }
  let a = stretch(self, hs)
  let b = stretch(o, ho)
  fmin(a.1, b.1) - fmax(a.0, b.0) > slack
}

///|
/// Refuses a body in which one of `changed`'s faces goes through another face, or has loops
/// that cross.
fn check_sound(
  body : @brep.Brep,
  changed : Array[Int32],
) -> Unit raise FacesError {
  for i in changed {
    if loops_cross(at(body.faces, i)) {
      raise Unsupported("neighbouring faces that run through each other")
    }
  }
  let size = @tess.body_size(body)
  let mesh = @tess.tessellate(body, Display(Fine)) catch {
    e => raise Broken("the result: \{e.message()}")
  }
  let chord = @tess.DisplayQuality::Fine.chord(size)
  let flat = body.faces.map(f => f.surface is (Plane(..) | PlaneThrough(..)))
  let tris = mesh.triangles.map(t => {
    (
      {
        a: at(mesh.positions, t.0),
        b: at(mesh.positions, t.1),
        c: at(mesh.positions, t.2),
      } : Tri)
  })
  let boxes = tris.map(Tri::ends)
  let lists : Array[Array[Int32]] = body.faces.map(_ => [])
  for k, f in mesh.face_of_triangle {
    at(lists, f).push(k)
  }
  let whole = lists.map(l => {
    let mut lo = v3(1.0e300, 1.0e300, 1.0e300)
    let mut hi = -lo
    for k in l {
      let (a, b) = boxes[k]
      lo = v3(fmin(lo.x, a.x), fmin(lo.y, a.y), fmin(lo.z, a.z))
      hi = v3(fmax(hi.x, b.x), fmax(hi.y, b.y), fmax(hi.z, b.z))
    }
    (lo, hi)
  })
  let meets = (
    a : (@values.Vec3, @values.Vec3),
    b : (@values.Vec3, @values.Vec3),
  ) => {
    a.0.x <= b.1.x &&
    b.0.x <= a.1.x &&
    a.0.y <= b.1.y &&
    b.0.y <= a.1.y &&
    a.0.z <= b.1.z &&
    b.0.z <= a.1.z
  }
  for i in changed {
    if at(lists, i).is_empty() {
      raise Unsupported("a face shrunk to nothing")
    }
    for j in 0..<body.faces.length() {
      if j == i || (changed.contains(j) && j < i) || !meets(whole[i], whole[j]) {
        continue
      }
      let slack = if flat[i] && flat[j] {
        1.0e-6 * fmax(size, 1.0)
      } else {
        3.0 * chord
      }
      let near = lists[j].filter(k => meets(boxes[k], whole[i]))
      // in order along x, the widest one telling how far back to look
      near.sort_by((a, b) => boxes[a].0.x.compare(boxes[b].0.x))
      let mut wide = 0.0
      for k in near {
        wide = fmax(wide, boxes[k].1.x - boxes[k].0.x)
      }
      for a in lists[i] {
        if !meets(boxes[a], whole[j]) {
          continue
        }
        let least = boxes[a].0.x - wide
        let mut lo = 0
        let mut hi = near.length()
        while lo < hi {
          let m = (lo + hi) / 2
          if boxes[near[m]].0.x < least {
            lo = m + 1
          } else {
            hi = m
          }
        }
        for n in lo..<near.length() {
          let b = near[n]
          if boxes[b].0.x > boxes[a].1.x {
            break
          }
          if meets(boxes[a], boxes[b]) && tris[a].through(tris[b], slack) {
            raise Unsupported(
              "neighbouring faces that would run through the rest of the part",
            )
          }
        }
      }
    }
  }
}

///|
/// Whether the face's edges cross each other in its parameters.
fn loops_cross(f : @brep.Face) -> Bool raise FacesError {
  let segments : Array[(@values.Vec2, @values.Vec2)] = []
  for l in f.loops {
    guard l is Edges(edges~) else { continue }
    for u in edges {
      let knots = match u.pcurve {
        Spline(knots~, ..) | RationalSpline(knots~, ..) => knots
      }
      let t0 = at(knots, 0)
      let t1 = at(knots, knots.length() - 1)
      let n = match u.pcurve {
        Spline(points~, ..) if points.length() == 2 => 1
        _ => 24
      }
      let mut a = pcurve_at(u.pcurve, t0).0
      for i in 1..<=n {
        let b = pcurve_at(
            u.pcurve,
            t0 + (t1 - t0) * i.to_double() / n.to_double(),
          ).0
        segments.push((a, b))
        a = b
      }
    }
  }
  let wide = f.domain.0.1 - f.domain.0.0
  let tall = f.domain.1.1 - f.domain.1.0
  let turn = (a : @values.Vec2, b : @values.Vec2, c : @values.Vec2) => {
    ((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)) / (wide * tall)
  }
  let eps = 1.0e-7
  for i in 0..<segments.length() {
    let (a, b) = segments[i]
    for j in 0..<i {
      let (c, d) = segments[j]
      if fmax(a.x, b.x) < fmin(c.x, d.x) ||
        fmax(c.x, d.x) < fmin(a.x, b.x) ||
        fmax(a.y, b.y) < fmin(c.y, d.y) ||
        fmax(c.y, d.y) < fmin(a.y, b.y) {
        continue
      }
      let p = turn(a, b, c)
      let q = turn(a, b, d)
      let r = turn(c, d, a)
      let s = turn(c, d, b)
      if ((p > eps && q < -eps) || (p < -eps && q > eps)) &&
        ((r > eps && s < -eps) || (r < -eps && s > eps)) {
        return true
      }
    }
  }
  false
}
