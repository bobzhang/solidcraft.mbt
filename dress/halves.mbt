// New in this port, not ported: rounds and chamfers that end where four stepped blocks meet at one
// corner, six edges and faces running to it. The original builds each blend's end there against
// what the corner's faces are (solidcore-blend's corner cases); here the body is cut in two through
// that corner, square to the edge, so that the blend ends at a plain corner of its half, and the
// halves are joined again. What comes of it was told from the app (packs 451100, 451200 and 454900).

///|
/// Which half a blend is made in.
priv enum Half {
  LowHalf
  HighHalf
  InBoth
}

///|
/// Whether the blends don't fit the corners they end at.
fn DressError::is_at_corners(self : DressError) -> Bool {
  self.is_a_corner() || (self is NotCovered(why) && why.contains(UNLIKE))
}

///|
/// The blends of `cuts` made in the two halves of the body to either side of a plane through a
/// corner where one of them ends and more than three faces meet. None where no plane parts them.
fn blend_by_halves(
  body : @brep.Brep,
  cuts : Array[(Int32, Int32, Cut)],
  warning : String,
  left : Int32,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed? raise DressError {
  guard left > 0 else { return None }
  let draft = Draft::hollow(body)
  let corners = draft.corners()
  let mut wide = 0.0
  for c in cuts {
    let e = at(draft.edges, c.1)
    guard e.curve is Line(..) else { return None }
    match c.2 {
      Round(r) => wide = fmax(wide, r)
      Flat(d, h) if d == h => wide = fmax(wide, d)
      _ => return None
    }
  }
  let mut size = 1.0
  for v in draft.vertices {
    size = fmax(size, (v.point - at(draft.vertices, 0).point).len())
  }
  // the planes: through each such corner, square to a blend's edge; then halfway along the other
  // edges there, which parts blends of two levels
  let planes : Array[(@values.Vec3, @values.Vec3)] = []
  let add = (p : @values.Vec3, n : @values.Vec3) => {
    if !planes
      .iter()
      .any(t => {
        (t.0 - p).dot(n).abs() < 1.0e-9 * size && t.1.cross(n).len() < 1.0e-9
      }) {
      planes.push((p, n))
    }
  }
  let wide_ends : Array[Int32] = []
  for c in cuts {
    let e = at(draft.edges, c.1)
    for v in [e.ends.0, e.ends.1] {
      if at(corners, v).length() > 3 {
        let w = if v == e.ends.0 { e.ends.1 } else { e.ends.0 }
        let p = at(draft.vertices, v).point
        // (where an earlier blend ends it is a matter of that one's width)
        guard at(corners, v).length() == 6 else { return None }
        // (of two blends that end at one such corner the original makes nothing, even in line)
        guard !wide_ends.contains(v) else { return None }
        add(p, unit_of(p - at(draft.vertices, w).point))
        wide_ends.push(v)
      }
    }
  }
  let through = planes.length()
  if cuts.length() > 1 {
    for e in draft.edges {
      if e.curve is Line(..) &&
        (wide_ends.contains(e.ends.0) || wide_ends.contains(e.ends.1)) {
        let a = at(draft.vertices, e.ends.0).point
        let b = at(draft.vertices, e.ends.1).point
        add((a + b).scale(0.5), unit_of(b - a))
      }
    }
  }
  for i, plane in planes {
    let (p, n) = plane
    guard draft.halves_about(cuts, p, n, wide, size) is Some(sides) else {
      continue
    }
    if i >= through &&
      !(sides.iter().any(s => s is LowHalf) &&
      sides.iter().any(s => s is HighHalf)) {
      continue
    }
    let made = halves_blended(
      body, draft, cuts, sides, p, n, size, warning, left, blend,
    ) catch {
      NotCovered(_) => continue
      e => raise e
    }
    return Some(made)
  }
  None
}

///|
/// The half of each cut's edge about the plane through `p` with the normal `n`, where the plane
/// goes clear of the blends or square through them.
fn Draft::halves_about(
  self : Draft,
  cuts : Array[(Int32, Int32, Cut)],
  p : @values.Vec3,
  n : @values.Vec3,
  wide : Double,
  size : Double,
) -> Array[Half]? raise DressError {
  let near = 1.0e-9 * size
  let out : Array[Half] = []
  for c in cuts {
    let e = at(self.edges, c.1)
    let a = at(self.vertices, e.ends.0).point
    let b = at(self.vertices, e.ends.1).point
    let (s, t) = ((a - p).dot(n), (b - p).dot(n))
    let (f, g) = self.edge_faces(c.1)
    if s.abs() <= near && t.abs() <= near {
      // an edge in the plane: a ridge of a wall in it lies in the half with the material
      guard self.convex(c.1) is Some(true) else { return None }
      let (m, k) = (self.normal_of(f, c.1), self.normal_of(g, c.1))
      let wall = if m.cross(n).len() < 1.0e-9 {
        m
      } else if k.cross(n).len() < 1.0e-9 {
        k
      } else {
        return None
      }
      guard m.dot(k).abs() < 1.0e-9 else { return None }
      out.push(if wall.dot(n) > 0.0 { LowHalf } else { HighHalf })
    } else if (b - a).cross(n).len() <= 1.0e-9 * (b - a).len() {
      // square to it, both its faces too
      if fmax(s, t) <= near {
        out.push(LowHalf)
      } else if fmin(s, t) >= -near {
        out.push(HighHalf)
      } else {
        out.push(InBoth)
      }
    } else {
      // beside it: a blend between walls along the plane and square to it reaches as far as it is
      // wide, others further
      let plain = [self.normal_of(f, c.1), self.normal_of(g, c.1)]
        .iter()
        .all(m => m.dot(n).abs() < 1.0e-9 || m.cross(n).len() < 1.0e-9)
      let reach = if plain { 1.05 * wide } else { 3.0 * wide }
      if fmax(s, t) <= -reach {
        out.push(LowHalf)
      } else if fmin(s, t) >= reach {
        out.push(HighHalf)
      } else {
        return None
      }
    }
  }
  // picked edges of both halves meet on the plane only end to end
  for i, c in cuts {
    for j in 0..<i {
      let o = at(cuts, j)
      let (a, b) = (at(self.edges, c.1), at(self.edges, o.1))
      let apart = match (at(out, i), at(out, j)) {
        (LowHalf, HighHalf) | (HighHalf, LowHalf) => true
        _ => false
      }
      guard apart else { continue }
      for v in [a.ends.0, a.ends.1] {
        if v == b.ends.0 || v == b.ends.1 {
          let d = at(self.vertices, a.ends.1).point -
            at(self.vertices, a.ends.0).point
          let h = at(self.vertices, b.ends.1).point -
            at(self.vertices, b.ends.0).point
          if d.cross(h).len() > 1.0e-9 * d.len() * h.len() {
            return None
          }
        }
      }
    }
  }
  Some(out)
}

///|
fn joined_solids(
  a : @brep.Brep,
  b : @brep.Brep,
  op : @boolean.Op,
) -> (@brep.Brep, Array[@boolean.Origin]) raise DressError {
  let made = @boolean.boolean(a, b, op) catch {
    _ => raise NotCovered("a body parted at a corner")
  }
  guard made.body is Some(whole) else {
    raise NotCovered("a body parted at a corner")
  }
  (whole, made.origins)
}

///|
fn halves_blended(
  body : @brep.Brep,
  draft : Draft,
  cuts : Array[(Int32, Int32, Cut)],
  sides : Array[Half],
  p : @values.Vec3,
  n : @values.Vec3,
  size : Double,
  warning : String,
  left : Int32,
  blend : (@brep.Brep, Array[(Int32, Int32, Cut)]) -> Dressed raise DressError,
) -> Dressed raise DressError {
  let half = (above : Bool) => {
    let way = if above { -n } else { n }
    // what lies past the plane, the way it doesn't keep
    let tool = @primitives.make_cylinder(p, way, 4.0 * size, 4.0 * size) catch {
      _ => raise NotCovered("a body parted at a corner")
    }
    let (part, origins) = joined_solids(body, tool.brep, Difference)
    let from : Array[Array[Int32]] = []
    for i, o in origins {
      let own = [ for f in o.faces if f.0 == 0 => f.1 ]
      if own.is_empty() {
        // the cut itself: where a blend adds to it, it carries on a wall that lies in the plane
        let out = match at(part.faces, i).surface {
          Plane(..) => way
          _ => raise NotCovered("a body parted at a corner")
        }
        for k, f in draft.faces {
          if f.surface is Plane(..) {
            let (q, m) = draft.flat_face(k)
            if (m - out).len() < 1.0e-9 && (q - p).dot(n).abs() < 1.0e-9 * size {
              own.push(k)
            }
          }
        }
      }
      from.push(own)
    }
    let now = Draft::hollow(part)
    let here : Array[(Int32, Int32, Cut)] = []
    let old : Array[Int32] = []
    for i, c in cuts {
      let mine = match at(sides, i) {
        LowHalf => !above
        HighHalf => above
        InBoth => true
      }
      if !mine {
        continue
      }
      let e = at(draft.edges, c.1)
      let a = at(draft.vertices, e.ends.0).point
      let b = at(draft.vertices, e.ends.1).point
      let middle = if at(sides, i) is InBoth {
        let end = if (a - p).dot(way) < 0.0 { a } else { b }
        let on = a + (b - a).scale((p - a).dot(n) / (b - a).dot(n))
        (end + on).scale(0.5)
      } else {
        (a + b).scale(0.5)
      }
      let mut found : Int32? = None
      for k, e in now.edges {
        if e.curve is Line(..) && e.distance(middle) < 1.0e-9 * size {
          guard found is None else {
            raise NotCovered("a body parted at a corner")
          }
          found = Some(k)
        }
      }
      guard found is Some(k) else {
        raise NotCovered("a body parted at a corner")
      }
      here.push((c.0, k, c.2))
      old.push(c.1)
    }
    if here.is_empty() {
      let faces : Array[Array[FaceFrom]] = from.map(list => {
        list.map(i => Operand(i))
      })
      (part, faces)
    } else {
      let made = blend(part, here) catch {
        NotCovered(_) as e if e.is_at_corners() =>
          match blend_by_halves(part, here, "", left - 1, blend) {
            Some(made) => made
            None => raise e
          }
        e => raise e
      }
      if made.warning != "" {
        raise NotCovered("a body parted at a corner")
      }
      let faces : Array[Array[FaceFrom]] = []
      for f in made.faces {
        faces.push(
          match f {
            Operand(i) => at(from, i).map(j => Operand(j))
            Blend(edge~, pick~) => {
              guard place_of(here, h => h.1 == edge) is Some(k) else {
                raise Broken("a blend without its edge")
              }
              [Blend(edge=at(old, k), pick~)]
            }
            Corner(v) => {
              let q = at(now.vertices, v).point
              guard place_of(draft.vertices, w => {
                  (w.point - q).len() < 1.0e-9 * size
                })
                is Some(k) else {
                raise NotCovered("a body parted at a corner")
              }
              [Corner(k)]
            }
            f => [f]
          },
        )
      }
      (made.body, faces)
    }
  }
  let (low, low_from) = half(false)
  let (high, high_from) = half(true)
  let (whole, origins) = joined_solids(low, high, Union)
  let faces : Array[FaceFrom] = []
  for o in origins {
    let mut best : FaceFrom? = None
    for f in o.faces {
      for g in at(if f.0 == 0 { low_from } else { high_from }, f.1) {
        best = match (best, g) {
          (Some(Operand(i)), Operand(j)) =>
            Some(Operand(if i < j { i } else { j }))
          (Some(Operand(_)), _) => best
          (_, Operand(_)) | (None, _) => Some(g)
          _ => best
        }
      }
    }
    guard best is Some(best) else {
      raise NotCovered("a body parted at a corner")
    }
    faces.push(best)
  }
  { body: whole, faces, warning, }
}
