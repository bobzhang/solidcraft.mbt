// When a band of one face or more between two others may be closed by running the two on until
// they meet, and where the corners round a gap in a part turn may go. Ported from
// solidcore-blend/src/blend/feature_executive/annular.rs (`Closure::of`: a groove),
// solidcore-blend/src/blend/fillet_removal/ring.rs (`ring_chamfer` with `chamfer_like`,
// `apex_past_rails_but`, `bevel_beside_wall`, `shorter_than_neighbours_but`: a chamfer) and
// crates/kernel-solidcore/src/delete_face.rs (`Gap::new`: the nearest corner in reach).

///|
/// The tangency within which a round is one: the sine of `TANGENCY_TOL_DEG`.
const ROUND_TANGENT : Double = 0.0349

///|
/// How far two walls run on over a groove, in radii of its rim. The original takes twice the size
/// of the box round the rim's edges (`extension_distance`), so 4; the box round a chamfer's
/// edges is looser, and there it goes 4.101 (f900207).
const MOST_RUN : Double = 4.2

///|
/// How many times its volume a body may grow to where cones close a gap in a part turn. The most
/// the original was seen to accept is 2.8; the least it refused, 4.05.
const MOST_GROWTH : Double = 4.0

///|
/// A face beside a band in the half plane of the axis: where its rim is, as (radius, height),
/// the unit direction from there into the face, and how far the face goes that way. `back` is
/// how far it goes the other way.
priv struct Meridian {
  r : Double
  z : Double
  dr : Double
  dz : Double
  ahead : Double
  back : Double
}

///|
/// The common axis of two faces, the curved one's.
fn axis_of(a : Sup, b : Sup) -> (@values.Vec3, @values.Vec3)? {
  let of = (s : Sup) => {
    match s {
      Cyl(o, z, _) | Cone(o, z, _) => Some((o, z))
      _ => None
    }
  }
  match of(a) {
    Some(x) => Some(x)
    None => of(b)
  }
}

///|
/// The meridian of a flat, cylindrical or conical face about an axis, from its edges `rim`.
/// `None` where the face isn't turned about it or the rim isn't a whole circle round it.
fn Model::meridian(
  self : Model,
  f : MFace,
  rim : Array[Int32],
  o : @values.Vec3,
  axis : @values.Vec3,
) -> Meridian? raise FacesError {
  let tol = 1.0e-6 * fmax(self.size, 1.0)
  let on_axis = (p : @values.Vec3) => (p - o).cross(axis).len() <= tol
  let (dr, dz) = match f.sup {
    Plane(_, n) if n.cross(axis).len() <= 1.0e-9 => (1.0, 0.0)
    Cyl(p, d, _) if d.cross(axis).len() <= 1.0e-9 && on_axis(p) => (0.0, 1.0)
    Cone(p, d, k) if d.cross(axis).len() <= 1.0e-9 && on_axis(p) => {
      let s = (1.0 + k * k).sqrt()
      ((if d.dot(axis) > 0.0 { k } else { -k }) / s, 1.0 / s)
    }
    _ => return None
  }
  let profile = (p : @values.Vec3) => {
    let from = p - o
    let z = from.dot(axis)
    ((from - axis.scale(z)).len(), z)
  }
  guard rim.get(0) is Some(first) else { return None }
  let (r, z) = profile(self.edge(first).path.at(0.0).0)
  let mut turn = 0.0
  for e in rim {
    let path = self.edge(e).path
    let mut was = path.at(0.0).0 - o
    for i in 0..<=16 {
      let p = path.at(i.to_double() / 16.0).0
      let (pr, pz) = profile(p)
      if (pr - r).abs() > tol || (pz - z).abs() > tol {
        return None
      }
      let now = p - o
      let a = was - axis.scale(was.dot(axis))
      let b = now - axis.scale(now.dot(axis))
      turn = turn + @det.atan2(a.cross(b).len(), a.dot(b))
      was = now
    }
  }
  if turn < 1.999 * PI {
    return None
  }
  let mut most = 0.0
  let mut least = 0.0
  let mut other = false
  for l in f.loops {
    for u in l {
      if rim.contains(u.edge) {
        continue
      }
      other = true
      for t in [0.0, 0.5, 1.0] {
        let (pr, pz) = profile(self.edge(u.edge).path.at(t).0)
        let along = (pr - r) * dr + (pz - z) * dz
        most = fmax(most, along)
        least = fmin(least, along)
      }
    }
  }
  if !other {
    // a disc: to the axis
    return if dr.abs() > 0.0 && f.sup is Plane(_, _) {
      Some({ r, z, dr: -1.0, dz: 0.0, ahead: r, back: 0.0, })
    } else {
      None
    }
  }
  if most >= -least {
    Some({ r, z, dr, dz, ahead: most, back: -least, })
  } else {
    Some({ r, z, dr: -dr, dz: -dz, ahead: -least, back: most, })
  }
}

///|
/// Where two meridians' lines meet, as (radius, height).
fn Meridian::meets(self : Meridian, other : Meridian) -> (Double, Double)? {
  let det = self.dr * other.dz - self.dz * other.dr
  if det.abs() < 1.0e-9 {
    return None
  }
  let t = ((other.r - self.r) * other.dz - (other.z - self.z) * other.dr) / det
  Some((self.r + self.dr * t, self.z + self.dz * t))
}

///|
/// Whether two round walls either side of a groove close over it: each runs away from it, and
/// they are one surface or meet inside the gap between their rims, no farther on than the
/// original's walls reach.
fn Meridian::closes_groove(
  self : Meridian,
  other : Meridian,
  tol : Double,
) -> Bool {
  let (lo, hi) = if self.z <= other.z { (self, other) } else { (other, self) }
  let gap = hi.z - lo.z
  if gap <= tol ||
    lo.dz >= 0.0 ||
    hi.dz <= 0.0 ||
    lo.back > tol ||
    hi.back > tol ||
    lo.ahead <= tol ||
    hi.ahead <= tol {
    return false
  }
  let off = (hi.r - lo.r) * lo.dz - (hi.z - lo.z) * lo.dr
  match lo.meets(hi) {
    None => off.abs() <= tol
    Some((r, z)) => {
      let to = (m : Meridian) => @det.hypot(r - m.r, z - m.z)
      z > lo.z + tol &&
      z < hi.z - tol &&
      r > tol &&
      to(lo) <= MOST_RUN * lo.r &&
      to(hi) <= MOST_RUN * hi.r
    }
  }
}

///|
/// How a face looks between its two rims, both whole circles, and two turned faces: the two
/// meridians and where they meet. `chamfer_shape`.
fn Closing::chamfer_shape(
  self : Closing,
  face : Int32,
) -> (Meridian, Meridian, (Double, Double))? raise FacesError {
  let c : Closing = { ..self, gone: [face], tries: 1, }
  guard c.rings() is [x, y] && x.sides is [a] && y.sides is [b] else {
    return None
  }
  c.shape_between(a, b)
}

///|
fn Closing::shape_between(
  self : Closing,
  a : Side,
  b : Side,
) -> (Meridian, Meridian, (Double, Double))? raise FacesError {
  guard axis_of(self.sup(a), self.sup(b)) is Some((o, z)) else { return None }
  let rim = (s : Side) => s.arc.map(k => at(self.walks.nodes, k).use_.edge)
  guard self.model.meridian(self.model.face(a.face), rim(a), o, z) is Some(ma) &&
    self.model.meridian(self.model.face(b.face), rim(b), o, z) is Some(mb) &&
    ma.meets(mb) is Some(apex) else {
    return None
  }
  Some((ma, mb, apex))
}

///|
/// The neighbours of `face` that its removal leaves with no area: `bands_left_without_area`
/// (ring.rs). `face` is a cylinder's or cone's with two neighbours about its axis, in a part
/// turn (all round, the gap has two edges, and the original closes only one then). One of them run on over its place reaches the other's far edge, so nothing of the
/// other is left: the second side of a V groove.
fn Model::without_area(
  self : Model,
  face : Int32,
) -> Array[Int32] raise FacesError {
  let tol = 1.0e-6 * fmax(self.size, 1.0)
  guard self.face(face).sup is (Cyl(o, axis, _) | Cone(o, axis, _)) else {
    return []
  }
  let profile = (p : @values.Vec3) => {
    let from = p - o
    let z = from.dot(axis)
    ((from - axis.scale(z)).len(), z)
  }
  // the direction of a neighbour's line, `None` for one that isn't turned about the axis
  let line = (s : Sup) => {
    match s {
      Plane(_, n) if n.cross(axis).len() <= 1.0e-9 => Some((1.0, 0.0))
      Cyl(p, d, _) if d.cross(axis).len() <= 1.0e-9 && profile(p).0 <= tol =>
        Some((0.0, 1.0))
      Cone(p, d, k) if d.cross(axis).len() <= 1.0e-9 && profile(p).0 <= tol => {
        let l = (1.0 + k * k).sqrt()
        Some(((if d.dot(axis) > 0.0 { k } else { -k }) / l, 1.0 / l))
      }
      _ => None
    }
  }
  let users = self.users()
  // the neighbour, the edge between and the neighbour's meridian from there
  let rails : Array[(Int32, Int32, Meridian)] = []
  for l in self.face(face).loops {
    for u in l {
      if at(users, u.edge).all(g => g == face) {
        // its seam: it goes all round
        return []
      }
      for g in at(users, u.edge) {
        guard g != face && line(self.face(g).sup) is Some((dr, dz)) else {
          continue
        }
        let (r, z) = profile(self.edge(u.edge).path.at(0.5).0)
        let mut most = 0.0
        let mut least = 0.0
        for v in self.corners(self.face(g)) {
          let (pr, pz) = profile(self.point(v))
          let t = (pr - r) * dr + (pz - z) * dz
          most = fmax(most, t)
          least = fmin(least, t)
        }
        let m : Meridian = if most >= -least {
          { r, z, dr, dz, ahead: most, back: -least, }
        } else {
          { r, z, dr: -dr, dz: -dz, ahead: -least, back: most, }
        }
        rails.push((g, u.edge, m))
      }
    }
  }
  guard rails is [a, b] && a.0 != b.0 && a.2.meets(b.2) is Some(apex) else {
    return []
  }
  let out = []
  for pair in [(a, b), (b, a)] {
    let ((band, rail, m), (_, _, other)) = pair
    let past = (apex.0 - other.r) * other.dr + (apex.1 - other.z) * other.dz
    guard apex.0 > tol && other.r > tol && past < -tol else { continue }
    // every other edge of the band between the rail and where the two meet, one of them there
    let long = (apex.0 - m.r) * m.dr + (apex.1 - m.z) * m.dz
    guard long > tol else { continue }
    let mut there = false
    let mut inside = true
    for l in self.face(band).loops {
      for u in l {
        if u.edge == rail {
          continue
        }
        let path = self.edge(u.edge).path
        let mut whole = true
        for i in 0..<=8 {
          let (pr, pz) = profile(path.at(i.to_double() / 8.0).0)
          let t = (pr - m.r) * m.dr + (pz - m.z) * m.dz
          let off = (pr - m.r) * m.dz - (pz - m.z) * m.dr
          if off.abs() > tol || t < -tol || t > long + tol {
            inside = false
          }
          whole = whole && t >= long - tol
        }
        there = there || whole
      }
    }
    if inside && there {
      out.push(band)
    }
  }
  out
}

///|
/// Whether the one face that goes is a chamfer round between `a` and `b`: they meet off the
/// axis past both its rims, it is narrower than both, and it is the slanted one where a
/// neighbour looks like a chamfer too. A neighbour that ends just where they meet goes whole.
fn Closing::is_chamfer(
  self : Closing,
  a : Side,
  b : Side,
) -> Bool raise FacesError {
  guard self.gone is [i] && self.shape_between(a, b) is Some((ma, mb, apex)) else {
    return false
  }
  let tol = 1.0e-6 * fmax(self.model.size, 1.0)
  let past = (m : Meridian) => (apex.0 - m.r) * m.dr + (apex.1 - m.z) * m.dz
  let width = @det.hypot(ma.r - mb.r, ma.z - mb.z)
  if apex.0 <= tol || ma.r <= tol || mb.r <= tol {
    return false
  }
  let mut whole = 0
  for m in [ma, mb] {
    if past(m) < -tol {
      if width + tol >= m.ahead {
        return false
      }
    } else if (past(m) - m.ahead).abs() <= tol {
      whole = whole + 1
    } else {
      return false
    }
  }
  if whole > 1 {
    return false
  }
  let slanted = self.model.face(i).sup is Cone(_, _, _)
  for s in [a, b] {
    if self.chamfer_shape(s.face) is Some((na, nb, tip)) {
      let past = (m : Meridian) => {
        (tip.0 - m.r) * m.dr + (tip.1 - m.z) * m.dz < -tol
      }
      if tip.0 > tol &&
        past(na) &&
        past(nb) &&
        !(slanted && self.sup(s) is (Cyl(_, _, _) | Plane(_, _))) {
        return false
      }
    }
  }
  true
}

///|
/// Whether a groove of whole circles closes between two round walls: `annular_supports`.
fn Closing::is_groove(
  self : Closing,
  a : Side,
  b : Side,
) -> Bool raise FacesError {
  let sa = self.sup(a)
  let sb = self.sup(b)
  guard sa is (Cyl(_, _, _) | Cone(_, _, _)) &&
    sb is (Cyl(_, _, _) | Cone(_, _, _)) &&
    a.face != b.face &&
    axis_of(sa, sb) is Some((o, z)) else {
    return false
  }
  let rim = (s : Side) => s.arc.map(k => at(self.walks.nodes, k).use_.edge)
  guard self.model.meridian(self.model.face(a.face), rim(a), o, z) is Some(ma) &&
    self.model.meridian(self.model.face(b.face), rim(b), o, z) is Some(mb) else {
    return false
  }
  ma.closes_groove(mb, 1.0e-6 * fmax(self.model.size, 1.0))
}

///|
/// Whether a round (`sup`) meets the face `s` smoothly along the gap.
fn Closing::smooth_to(
  self : Closing,
  sup : Sup,
  s : Side,
) -> Bool raise FacesError {
  let other = self.sup(s)
  if other is Other(_) {
    return true
  }
  for k in s.arc {
    let path = self.model.edge(at(self.walks.nodes, k).use_.edge).path
    for t in [0.0, 0.37, 0.71] {
      let p = path.at(t).0
      if unit_of(sup.grad(p)).cross(unit_of(other.grad(p))).len() >
        ROUND_TANGENT {
        return false
      }
    }
  }
  true
}

///|
/// The point three planes meet in.
fn three_planes(
  a : (@values.Vec3, @values.Vec3),
  b : (@values.Vec3, @values.Vec3),
  c : (@values.Vec3, @values.Vec3),
) -> @values.Vec3? {
  let w = a.1.cross(b.1)
  let det = w.dot(c.1)
  if det.abs() < 1.0e-9 {
    return None
  }
  Some(
    (b.1.cross(c.1).scale(a.0.dot(a.1)) +
    c.1.cross(a.1).scale(b.0.dot(b.1)) +
    w.scale(c.0.dot(c.1))).scale(1.0 / det),
  )
}

///|
/// A flat face beside a gap in a part turn that the original leaves without edges: it moves
/// each corner to the nearest place where three faces round the gap meet, and both ends of the
/// gap's edge on that face go to one, nearer than the corners `points` this closing found.
fn Closing::loses_flat(
  self : Closing,
  r : Ring,
  near : Reach,
  points : Array[@values.Vec3],
) -> Int32? raise FacesError {
  // a chamfer between a flat face and a cylinder is taken off before corners are moved
  if self.gone is [i] &&
    self.model.face(i).sup is Cone(_, _, _) &&
    r.sides.iter().all(s => self.sup(s) is (Plane(_, _) | Cyl(_, _, _))) {
    return None
  }
  let tol = 1.0e-6 * fmax(self.model.size, 1.0)
  let flats : Array[(Int32, (@values.Vec3, @values.Vec3))] = []
  for s in r.sides {
    if self.sup(s) is Plane(p, n) && !flats.any(x => x.0 == s.face) {
      flats.push((s.face, (p, n)))
    }
  }
  let n = r.sides.length()
  for i, s in r.sides {
    guard self.sup(s) is Plane(p, m) else { continue }
    let ends = []
    for k in [(i + n - 1) % n, i] {
      let other = r.sides[if k == i { (i + 1) % n } else { k }]
      guard self.sup(other) is Plane(q, w) && other.face != s.face else {
        break
      }
      let from = self.model.point(r.spokes[k].tip)
      let mut best : (Double, @values.Vec3)? = None
      for f in flats {
        guard f.0 != s.face &&
          f.0 != other.face &&
          three_planes((p, m), (q, w), f.1) is Some(x) &&
          near.holds(x) else {
          continue
        }
        let far = (x - from).len()
        if best is None || (best is Some(b) && far < b.0) {
          best = Some((far, x))
        }
      }
      guard best is Some((far, x)) else { break }
      let ours = points.filter(y => {
        (y - p).dot(m).abs() <= tol && (y - q).dot(w).abs() <= tol
      })
      if ours.any(y => (y - from).len() <= far + tol) {
        break
      }
      ends.push(x)
    }
    if ends is [x, y] && (x - y).len() <= tol {
      return Some(s.face)
    }
  }
  None
}

///|
/// The original's words for a flat face left without edges (`loses_its_boundary`), without the
/// place on it that the original gives.
fn Model::loses_words(self : Model, i : Int32) -> String raise FacesError {
  let f = self.face(i)
  let facing = match f.sup {
    Plane(_, n) => {
      let n = if f.out { n } else { -n }
      if n.x.abs() > 1.0 - 1.0e-9 {
        if n.x > 0.0 {
          "+X"
        } else {
          "-X"
        }
      } else if n.y.abs() > 1.0 - 1.0e-9 {
        if n.y > 0.0 {
          "+Y"
        } else {
          "-Y"
        }
      } else if n.z.abs() > 1.0 - 1.0e-9 {
        if n.z > 0.0 {
          "+Z (up)"
        } else {
          "-Z (down)"
        }
      } else {
        "another way"
      }
    }
    _ => "another way"
  }
  "the flat face facing \{facing} would be left with no edges, because every face around it is deleted and it is not. Add that face to the selection, keep a face next to it, or delete the whole body instead"
}

///|
/// Refuses a closing that lays an edge of a flat face along another of the same face: the gap's
/// neighbours cut through the part there.
fn Model::whole_faces(
  self : Model,
  old : Model,
  gone : Array[Int32],
) -> Unit raise FacesError {
  let tol = 1.0e-6 * fmax(self.size, 1.0)
  let first = old.edges.length()
  for f in self.faces {
    guard f is Some(f) && f.sup is Plane(_, _) else { continue }
    let lines = []
    for l in f.loops {
      for u in l {
        let path = self.edge(u.edge).path
        if path.shape is Line(_, _) {
          lines.push((u.edge, path.at(0.0).0, path.at(1.0).0))
        }
      }
    }
    for a in lines {
      if a.0 < first {
        continue
      }
      let run = a.2 - a.1
      let long = run.len()
      if long <= tol {
        continue
      }
      let d = run.scale(1.0 / long)
      for b in lines {
        if a.0 == b.0 {
          continue
        }
        let p = b.1 - a.1
        let q = b.2 - a.1
        if p.cross(d).len() > tol || q.cross(d).len() > tol {
          continue
        }
        let lo = fmax(0.0, fmin(p.dot(d), q.dot(d)))
        let hi = fmin(long, fmax(p.dot(d), q.dot(d)))
        if hi - lo > tol {
          raise Refused(
            "closing the gap left by face \{gone[0]} would run its neighbouring faces through the rest of the part. Edit the feature that made the face in the timeline instead",
          )
        }
      }
    }
  }
}

///|
/// The first face with an edge to a new corner of `p` that the original keeps as a spline
/// (`stiff`). A round is taken off another way there, which stretches nothing.
fn Closing::stretches(
  self : Closing,
  rings : Array[Ring],
  p : Plan,
  stiff : (Int32, Int32) -> Bool,
) -> Int32? raise FacesError {
  for i in self.gone {
    if !(self.model.face(i).sup is Plane(_, _)) {
      return None
    }
  }
  let first = self.model.vertices.length()
  let mut found : Int32? = None
  for r in rings {
    let n = r.sides.length()
    for i, s in r.spokes {
      let a = r.sides[i].face
      let b = r.sides[(i + 1) % n].face
      if a != b && p.edges.any(e => e.1 == s.tip && e.2 >= first) && stiff(a, b) {
        for f in [a, b] {
          if found is None || (found is Some(k) && f < k) {
            found = Some(f)
          }
        }
      }
    }
  }
  found
}

///|
/// Whether a cone beside a band narrows towards a flat face on its other side: the original
/// runs the cone on through that face or to its tip, which isn't ported.
fn Closing::narrows_to_flat(
  self : Closing,
  a : Side,
  b : Side,
) -> Bool raise FacesError {
  let (cone, flat) = match (self.sup(a), self.sup(b)) {
    (Cone(_, _, _), Plane(_, _)) => (a, b)
    (Plane(_, _), Cone(_, _, _)) => (b, a)
    _ => return false
  }
  self.shape_between(cone, flat) is Some((m, _, _)) && m.dr > 0.0
}

///|
/// Refuses a closing by cones in a part turn that makes the body several times larger: they
/// opened out over the gap. Two that meet all round may (6.5 times in f900207). New in this port: the original refuses all of these seen, by other rules.
fn Model::stays_near(
  self : Model,
  before : @brep.Brep,
  after : @brep.Brep,
  gone : Array[Int32],
) -> Unit raise FacesError {
  guard self.curved_beside(gone) is Some(f) else { return }
  let c : Closing = { model: self, walks: self.walks(), gone, tries: 1, }
  guard c.rings() is [r] && r.sides.length() > 1 else { return }
  let mut cone = false
  for fs in self.users() {
    if fs.iter().any(i => gone.contains(i)) {
      for i in fs {
        if !gone.contains(i) && self.face(i).sup is Cone(_, _, _) {
          cone = true
        }
      }
    }
  }
  if !cone {
    return
  }
  let volume = (b : @brep.Brep) => {
    @tess.measure(b).volume.abs() catch {
      e => raise Broken("the volume: \{e.message()}")
    }
  }
  if volume(after) > MOST_GROWTH * volume(before) {
    raise Refused(self.curved_refusal(gone, f))
  }
}

///|
/// Whether a point is the tip of a cone beside the gap: the cones would meet past their axis.
fn Closing::at_a_tip(
  self : Closing,
  r : Ring,
  q : @values.Vec3,
) -> Bool raise FacesError {
  for s in r.sides {
    if self.sup(s) is Cone(tip, _, _) &&
      (q - tip).len() <= 1.0e-6 * fmax(self.model.size, 1.0) {
      return true
    }
  }
  false
}
