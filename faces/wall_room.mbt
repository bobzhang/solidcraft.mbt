// Ported from solidcore-offset's offset/wall_room.rs (`face_offset_room_of_proved` with its
// `wall_room`, `sample_wall`, `planar_climb_direction` and `certified`): whether there is room in
// the body behind a flat face moved in. Left out: shells, several faces, faces that aren't flat,
// `sample_planar_trim`. The distances are from the body's fine mesh, exact at flat faces.
//
// New in this port: where the original refuses for want of room, though the body with the face moved
// is sound, `offset_faces_in_doubt` gives that body and says so; it refuses only the others.
//
// The original proves each step of its climb by the distance from the whole of each face's surface,
// not only the part its edges keep: a plane made for the cap of an extrusion is a square round the
// cap (`Canvas::cap`), so that a way past the ceiling of a pocket may not count.

///|
/// The piece of a plane that a flat face was made on, which it may fill only in part.
pub(all) struct Canvas {
  centre : @values.Vec3
  /// From the centre to the middles of two of its sides, square to each other.
  half : (@values.Vec3, @values.Vec3)
}

///|
/// That of the cap of an extrusion along `normal`, whose curves lie in the box from `lo` to `hi`: a
/// square as wide as the sphere round the box and a tenth more
/// (`Surface::create_plane_with_3d_curves`, solidcore-kernel's surface/surface/p2.rs).
pub fn Canvas::cap(
  lo : @values.Vec3,
  hi : @values.Vec3,
  normal : @values.Vec3,
) -> Canvas {
  let x = normal.scale(1.0 / normal.len())
  let mut z = x.cross(@values.vec3(0.0, 1.0, 0.0))
  if z.len() < 1.0e-9 {
    z = x.cross(@values.vec3(0.0, 0.0, 1.0))
  }
  let z = z.scale(1.0 / z.len())
  let half = 1.1 * 0.5 * (hi - lo).len()
  {
    centre: (lo + hi).scale(0.5),
    half: (z.cross(x).scale(half), z.scale(half)),
  }
}

///|
fn Canvas::distance(self : Canvas, p : @values.Vec3) -> Double {
  let d = p - self.centre
  let (a, b) = self.half
  let over = (h : @values.Vec3) => {
    let l = h.len()
    let t = d.dot(h) / l
    let out = fmax(t.abs() - l, 0.0)
    (h.scale(t / l), out)
  }
  let (x, out_x) = over(a)
  let (y, out_y) = over(b)
  let up = (d - x - y).len()
  (up * up + out_x * out_x + out_y * out_y).sqrt()
}

///|
/// Whether a flat face lies on it as a whole.
fn Canvas::holds(
  self : Canvas,
  model : Model,
  f : MFace,
) -> Bool raise FacesError {
  let near = 1.0e-6 * fmax(model.size, 1.0)
  for l in f.loops {
    for u in l {
      let path = model.edge(u.edge).path
      for i in 0..<8 {
        if self.distance(path.at(i.to_double() / 8.0).0) > near {
          return false
        }
      }
    }
  }
  true
}

///|
/// Per face, the one of its `made` canvases that a flat face lies on as a whole; `None` where that
/// isn't one for each flat face.
fn Model::canvases(
  self : Model,
  made : Array[Array[Canvas]],
) -> Array[Canvas?]? raise FacesError {
  let out : Array[Canvas?] = []
  for i, f in self.faces {
    guard f is Some(f) && f.sup is Plane(_, _) else {
      out.push(None)
      continue
    }
    guard made.get(i) is Some(all) else { return None }
    let under = []
    for c in all {
      if c.holds(self, f) {
        under.push(c)
      }
    }
    guard under is [c] else { return None }
    out.push(Some(c))
  }
  Some(out)
}

///|
/// The triangles of a body, to ask for the nearest point of its boundary.
priv struct Boundary {
  triangles : Array[(@values.Vec3, @values.Vec3, @values.Vec3)]
  /// The same without those of flat faces, and these faces' whole planes.
  curved : Array[(@values.Vec3, @values.Vec3, @values.Vec3)]
  canvases : Array[Canvas]
}

///|
fn Boundary::of(
  body : @brep.Brep,
  canvases : Array[Canvas?],
) -> Boundary raise FacesError {
  let mesh = @tess.tessellate(body, Display(Fine)) catch {
    e => raise Broken("the body: \{e.message()}")
  }
  let triangles = []
  let curved = []
  for k, t in mesh.triangles {
    let corners = (
      at(mesh.positions, t.0),
      at(mesh.positions, t.1),
      at(mesh.positions, t.2),
    )
    triangles.push(corners)
    if !(canvases.get(at(mesh.face_of_triangle, k)) is Some(Some(_))) {
      curved.push(corners)
    }
  }
  { triangles, curved, canvases: canvases.filter_map(c => c), }
}

///|
fn Boundary::nearest(
  self : Boundary,
  p : @values.Vec3,
) -> (Double, @values.Vec3) {
  let mut best = 1.0e300
  let mut found = p
  for t in self.triangles {
    let q = on_triangle(p, t.0, t.1, t.2)
    let d = (q - p).len()
    if d < best {
      best = d
      found = q
    }
  }
  (best, found)
}

///|
/// The point of a triangle nearest to `p`.
fn on_triangle(
  p : @values.Vec3,
  a : @values.Vec3,
  b : @values.Vec3,
  c : @values.Vec3,
) -> @values.Vec3 {
  let ab = b - a
  let ac = c - a
  let n = ab.cross(ac)
  let nn = n.dot(n)
  if nn > 0.0 {
    let ap = p - a
    let v = ap.cross(ac).dot(n) / nn
    let w = ab.cross(ap).dot(n) / nn
    if v >= 0.0 && w >= 0.0 && v + w <= 1.0 {
      return p - n.scale(ap.dot(n) / nn)
    }
  }
  let mut best = a
  for side in [(a, b), (b, c), (c, a)] {
    let (q, r) = side
    let d = r - q
    let l = d.dot(d)
    let t = if l > 0.0 { fmin(fmax((p - q).dot(d) / l, 0.0), 1.0) } else { 0.0 }
    let x = q + d.scale(t)
    if (x - p).len() < (best - p).len() {
      best = x
    }
  }
  best
}

///|
/// Whether the original finds a point of the body more than `far` behind the flat face `f` that is
/// reached from it through the body by balls that touch no other face.
fn Model::has_room(
  self : Model,
  body : @brep.Brep,
  f : MFace,
  far : Double,
  own : Canvas,
  canvases : Array[Canvas?],
) -> Bool raise FacesError {
  guard f.sup is Plane(_, n) else { return true }
  let into = n.scale(-f.outward())
  // (a body's own tolerance there)
  let tol = 1.0e-5
  let min_seed = 10.0 * tol
  let step = far + min_seed
  let enough = far + 0.5 * min_seed
  let all = Boundary::of(body, canvases)
  let samples = self.samples_on(f, own)
  // first a straight step from each
  for s in samples {
    let (r, _) = all.nearest(s + into.scale(step))
    if r >= step * (1.0 - 1.0e-9) {
      return true
    }
  }
  // then climbing from a small ball at each
  for s in samples {
    let mut seed = 1.0e3 * tol
    let mut ball : (@values.Vec3, Double, @values.Vec3)? = None
    while true {
      let c = s + into.scale(seed)
      let (r, q) = all.nearest(c)
      if r >= seed * (1.0 - 1.0e-9) {
        ball = Some((c, r, q))
        break
      }
      if seed <= min_seed {
        break
      }
      seed = fmax(0.5 * seed, min_seed)
    }
    guard ball is Some((c, r, q)) else { continue }
    let mut c = c
    let mut r = r
    let mut q = q
    let mut d = (c - s).dot(into)
    let mut stride = 0.9
    let mut steps = 0
    let mut halvings = 0
    let chain = [c]
    let mut tried = 0
    while steps < 48 {
      if d >= enough && tried == 0 {
        tried = chain.length()
        if all.proves(chain) {
          return true
        }
      }
      if stride * r < 0.1 * tol {
        break
      }
      let next = c +
        climb_direction(into, c - q, fmax(enough - d, 0.0)).scale(stride * r)
      let (rn, qn) = all.nearest(next)
      guard rn > 0.0 && rn < 1.0e299 else { break }
      let dn = (next - s).dot(into)
      if dn <= d + fmin(1.0e-9 * d, 0.01 * tol) {
        halvings += 1
        if halvings > 64 {
          break
        }
        stride = stride * 0.5
        continue
      }
      steps += 1
      c = next
      r = rn
      q = qn
      d = dn
      chain.push(c)
    }
    if d >= enough && tried != chain.length() && all.proves(chain) {
      return true
    }
  }
  false
}

///|
/// Whether each point of a climb is farther from every whole surface than its step goes.
fn Boundary::proves(self : Boundary, chain : Array[@values.Vec3]) -> Bool {
  for i in 1..<chain.length() {
    let a = chain[i - 1]
    let step = (chain[i] - a).len()
    if self.canvases.any(c => c.distance(a) <= step) ||
      self.curved.any(t => (on_triangle(a, t.0, t.1, t.2) - a).len() <= step) {
      return false
    }
  }
  true
}

///|
/// Straight in where the nearest boundary leaves room for what remains, else half away from it.
fn climb_direction(
  into : @values.Vec3,
  away : @values.Vec3,
  remaining : Double,
) -> @values.Vec3 {
  let clearance = away.len()
  if !(clearance > 0.0) {
    return into
  }
  let gradient = away.scale(1.0 / clearance)
  if -into.dot(gradient) * remaining <= clearance {
    return into
  }
  let sum = into + gradient
  let long = sum.len()
  if long > 0.0 {
    sum.scale(1.0 / long)
  } else {
    into
  }
}

///|
/// The points of a 5 by 5 grid over a flat face's whole plane that lie on the face; of finer ones
/// where none does.
fn Model::samples_on(
  self : Model,
  f : MFace,
  own : Canvas,
) -> Array[@values.Vec3] raise FacesError {
  let out : Array[@values.Vec3] = []
  let mut side = 5
  while out.is_empty() && side <= 40 {
    let part = (i : Int32) => {
      (2.0 * i.to_double() + 1.0) / side.to_double() - 1.0
    }
    for i in 0..<side {
      for j in 0..<side {
        let p = own.centre +
          own.half.0.scale(part(i)) +
          own.half.1.scale(part(j))
        if self.holds(f, p) {
          out.push(p)
        }
      }
    }
    side = side * 2
  }
  out
}

///|
/// Why SolidCraft may refuse a move that is right here.
pub(all) enum Doubt {
  /// Its search finds no point of the body far enough behind the face.
  NoRoom
  /// The face ends level with another flat face it reaches: its result, which leaves the two apart,
  /// fails its check.
  Level
}

///|
/// `offset_faces`, and why SolidCraft may refuse it, if it may. A single flat face moved in needs a
/// point of the body behind it that its search can reach. `canvases` lists, per face, the pieces of
/// planes it may have been made on; without one for every flat face nothing is known of that. Where
/// there may be no such point, the result must be sound (`Model::sound_after`), or it is refused.
pub fn offset_faces_in_doubt(
  body : @brep.Brep,
  faces : Array[Int32],
  distance : Double,
  canvases : Array[Array[Canvas]],
  apart~ : Array[Int32] = [],
) -> (Edited, Doubt?) raise FacesError {
  let picked = check_faces(body, faces)
  let made = offset_faces(body, faces, distance, apart~)
  if distance.abs() < 1.0e-9 {
    return (made, None)
  }
  let model = Model::of(body)
  let all = model.with_same_surface(picked, apart)
  if distance < 0.0 &&
    all is [i] &&
    !canvases.is_empty() &&
    model.canvases(canvases) is Some(known) &&
    known[i] is Some(own) &&
    !model.has_room(body, model.face(i), -distance, own, known) {
    if !model.sound_after(body, i, -distance, made.body) {
      raise Refused(NO_ROOM)
    }
    return (made, Some(NoRoom))
  }
  if made.ends_level(all) {
    return (made, Some(Level))
  }
  (made, None)
}

///|
/// Whether a flat face made of those moved has become one with another, or meets one in its plane
/// along a line.
fn Edited::ends_level(
  self : Edited,
  moved : Array[Int32],
) -> Bool raise FacesError {
  let now = Model::of(self.body)
  let flat : Array[(Bool, @values.Vec3, @values.Vec3, MFace)] = []
  for k, f in now.faces {
    guard f is Some({ sup: Plane(o, n), .. } as f) else { continue }
    let from = at(self.faces, k)
    let mine = from.iter().any(i => moved.contains(i))
    if mine && from.iter().any(i => !moved.contains(i)) {
      return true
    }
    flat.push((mine, o, n.scale(f.outward()), f))
  }
  let near = 1.0e-7 * fmax(now.size, 1.0)
  for a in flat {
    for b in flat {
      if a.0 &&
        !b.0 &&
        a.2.dot(b.2) > 1.0 - 1.0e-12 &&
        (b.1 - a.1).dot(a.2).abs() <= near &&
        now.outlines_touch(a.3, b.3, 10.0 * near) {
        return true
      }
    }
  }
  false
}

///|
/// Whether the outlines of two faces in one plane, neither of which runs into the other, touch in
/// more than a point: at two ends of edges of theirs. Where a round one only touches a wall in one
/// point SolidCraft builds the move (19 of 19 recorded).
fn Model::outlines_touch(
  self : Model,
  f : MFace,
  g : MFace,
  near : Double,
) -> Bool raise FacesError {
  let mut first : @values.Vec3? = None
  for l in [..f.loops, ..g.loops] {
    for u in l {
      let ends = self.edge(u.edge).ends
      for v in [ends.0, ends.1] {
        let p = at(self.vertices, v).point
        let on = (k : MFace) => {
          self.has_corner(k, p, near) || self.on_outline(k, p, near)
        }
        if on(f) && on(g) {
          match first {
            None => first = Some(p)
            Some(q) => if (p - q).len() > 10.0 * near { return true }
          }
        }
      }
    }
  }
  false
}

///|
/// Whether `made`, the body with the flat face `i` moved in by `far`, has no crossing edges, and has
/// lost the volume of what stood behind the face: only told where all walls round the face stand
/// square on it.
fn Model::sound_after(
  self : Model,
  body : @brep.Brep,
  i : Int32,
  far : Double,
  made : @brep.Brep,
) -> Bool raise FacesError {
  let f = self.face(i)
  guard f.sup is Plane(origin, n) else { return false }
  let users = self.users()
  for l in f.loops {
    for u in l {
      let p = self.edge(u.edge).path.at(0.5).0
      for g in at(users, u.edge) {
        if g != i && self.face(g).sup.grad(p).dot(n).abs() > 1.0e-9 {
          return false
        }
      }
    }
  }
  if crossed_edges(made) is Some(_) {
    return false
  }
  let lost = volume_of(body) - volume_of(made)
  let into = n.scale(-f.outward())
  let mesh = @tess.tessellate(body, Display(Fine)) catch {
    e => raise Broken("the body: \{e.message()}")
  }
  let x = square_to(n)
  let y = n.cross(x)
  let flat = (p : @values.Vec3) => {
    let d = p - origin
    (d.dot(x), d.dot(y), d.dot(into))
  }
  let spots = mesh.positions.map(flat)
  // the material under each triangle seen from the face: what of it lies no deeper than `far`
  let mut lo = (1.0e300, 1.0e300)
  let mut hi = (-1.0e300, -1.0e300)
  for l in f.loops {
    for u in l {
      let path = self.edge(u.edge).path
      for k in 0..<16 {
        let (a, b, _) = flat(path.at(k.to_double() / 16.0).0)
        lo = (fmin(lo.0, a), fmin(lo.1, b))
        hi = (fmax(hi.0, a), fmax(hi.1, b))
      }
    }
  }
  let side = 48
  let (da, db) = (
    (hi.0 - lo.0) / side.to_double(),
    (hi.1 - lo.1) / side.to_double(),
  )
  let mut held = 0.0
  let mut whole = 0.0
  for r in 0..<side {
    for c in 0..<side {
      let a = lo.0 + (r.to_double() + 0.5) * da
      let b = lo.1 + (c.to_double() + 0.5) * db
      if !self.holds(f, origin + x.scale(a) + y.scale(b)) {
        continue
      }
      whole += far
      // the depths at which the line in from here leaves (+) and enters (-) the body
      for t in mesh.triangles {
        let (p, q, s) = (at(spots, t.0), at(spots, t.1), at(spots, t.2))
        let turn = (p.0 - q.0) * (s.1 - q.1) - (p.1 - q.1) * (s.0 - q.0)
        if turn == 0.0 {
          continue
        }
        let u = ((s.1 - q.1) * (a - q.0) - (s.0 - q.0) * (b - q.1)) / turn
        let v = ((q.1 - p.1) * (a - q.0) + (p.0 - q.0) * (b - q.1)) / turn
        if u < 0.0 || v < 0.0 || u + v > 1.0 {
          continue
        }
        let depth = u * p.2 + v * s.2 + (1.0 - u - v) * q.2
        if depth > 1.0e-7 * fmax(self.size, 1.0) {
          let deep = fmin(depth, far)
          held += if turn > 0.0 { deep } else { -deep }
        }
      }
    }
  }
  let held = held.abs() * da * db
  (held - lost).abs() <= 0.05 * whole * da * db
}
