// How far a trimmed spline face reaches along a direction: its poles hold it between them, and are
// brought close to it by halving. Stands for the kernel's exact box of a body.

///|
const FREE_REACH : String = "the overall size of a body with a free-form face that may bound it"

///|
/// How many points each edge round a face is followed by.
const RIM_STEPS : Int32 = 257

///|
/// How many pieces of a face are looked at.
const MAX_PIECES : Int32 = 20_000

///|
/// A piece of a spline surface with its own poles only, by rows.
priv struct Patch {
  rows : Array[Array[@geom.HPoint]]
}

///|
/// The rows' columns.
fn turned_over(rows : Array[Array[@geom.HPoint]]) -> Array[Array[@geom.HPoint]] {
  Array::makei(rows[0].length(), j => rows.map(row => row[j]))
}

///|
/// Each row cut at the knots inside: the rows of every piece.
fn cut_rows(
  knots : Array[Double],
  rows : Array[Array[@geom.HPoint]],
) -> Array[Array[Array[@geom.HPoint]]]? {
  let count = rows[0].length()
  let degree = knots.length() - count - 1
  guard degree >= 1 && count > degree && rows.all(r => r.length() == count) else {
    return None
  }
  let (from, to) = (knots[degree], knots[count])
  let spans = [from]
  for k in knots {
    if k > spans[spans.length() - 1] && k <= to {
      spans.push(k)
    }
  }
  let pieces = []
  for i in 1..<spans.length() {
    let piece = []
    for row in rows {
      let cut = Some(
        @nurbs.segment_data(degree, knots, row, spans[i - 1], spans[i]),
      ) catch {
        _ => None
      }
      guard cut is Some((_, ctrl)) && ctrl.length() == degree + 1 else {
        return None
      }
      piece.push(ctrl)
    }
    pieces.push(piece)
  }
  Some(pieces)
}

///|
/// A spline face's surface in pieces, or that of the spline that stands for it; none for another.
fn patches_of(face : @brep.Face) -> Array[Patch]? {
  let form = match face.surface {
    Spline(..) | RationalSpline(..) => face.surface
    _ => face.nurbs.unwrap_or(face.surface)
  }
  let (us, vs, rows) = match form {
    Spline(u_knots~, v_knots~, points~) =>
      (
        u_knots,
        v_knots,
        points.map(row => {
          row.map(p => {
            let h : @geom.HPoint = { x: p.x, y: p.y, z: p.z, w: 1.0, }
            h
          })
        }),
      )
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (u_knots, v_knots, homogeneous)
    _ => return None
  }
  guard !rows.is_empty() &&
    !rows[0].is_empty() &&
    rows.all(row => {
      row.length() == rows[0].length() &&
      row.all(p => p.is_finite() && p.w > 0.0)
    }) else {
    return None
  }
  let out = []
  guard cut_rows(vs, rows) is Some(strips) else { return None }
  for strip in strips {
    guard cut_rows(us, turned_over(strip)) is Some(pieces) else { return None }
    for piece in pieces {
      out.push({ rows: piece, })
    }
  }
  Some(out)
}

///|
fn Patch::halves(self : Patch) -> (Patch, Patch) {
  let first = []
  let second = []
  for row in self.rows {
    let (a, b) = @geom.bezier_split(row, 0.5)
    first.push(a)
    second.push(b)
  }
  ({ rows: first, }, { rows: second, })
}

///|
/// Its four quarters.
fn Patch::quarters(self : Patch) -> Array[Patch] {
  let (a, b) = self.halves()
  let out = []
  for half in [a, b] {
    let over : Patch = { rows: turned_over(half.rows), }
    let (c, d) = over.halves()
    out.push(c)
    out.push(d)
  }
  out
}

///|
fn place_of(p : @geom.HPoint) -> Vec3 {
  vec3(p.x / p.w, p.y / p.w, p.z / p.w)
}

///|
/// How far the one face, made of `patches` within the edges `rim`, reaches by `height`, when the
/// body reaches `known` without it. Refused where that can't be settled.
fn OnFaces::free_reach(
  self : OnFaces,
  patches : Array[Patch],
  rim : Array[Array[Vec3]],
  height : (Vec3) -> Double,
  known : (Double, Double),
) -> (Double, Double) raise DrawingError {
  let mut low = known.0
  let mut high = known.1
  let mut looked = 0
  let left = patches.copy()
  while left.pop() is Some(patch) {
    looked += 1
    if looked > MAX_PIECES {
      raise NotYet(FREE_REACH)
    }
    let past = (at : Double) => at < low - self.tol || at > high + self.tol
    let last = patch.rows.length() - 1
    let end = patch.rows[0].length() - 1
    let poles = patch.rows.map(row => row.map(place_of))
    if !poles.any(row => row.any(p => past(height(p)))) {
      continue
    }
    // Its corners are on the surface, though perhaps outside the face.
    for p in [poles[0][0], poles[0][end], poles[last][0], poles[last][end]] {
      if past(height(p)) && self.holds(p, self.tol) {
        low = fmin(low, height(p))
        high = fmax(high, height(p))
      }
    }
    let corner = poles[0][0]
    let mut radius = 0.0
    for row in poles {
      for p in row {
        radius = fmax(radius, p.dist(corner))
      }
    }
    // No edge runs through it: it is on the face as a whole or not at all.
    if clear_of(rim, corner, radius) && !self.holds(corner, self.tol) {
      continue
    }
    left.append(patch.quarters())
  }
  (low, high)
}

///|
/// Whether the lines stay farther from a point than `radius` and, as they are chords of curves,
/// than `slack` of each one's length more.
fn clear_of(
  lines : Array[Array[Vec3]],
  p : Vec3,
  radius : Double,
  slack~ : Double = 0.05,
) -> Bool {
  for line in lines {
    for i in 1..<line.length() {
      let (a, b) = (line[i - 1], line[i])
      let run = b - a
      let length = run.len()
      let along = if length > 0.0 {
        fmin(fmax((p - a).dot(run) / (length * length), 0.0), 1.0)
      } else {
        0.0
      }
      if p.dist(a + run.scale(along)) <= radius + slack * length {
        return false
      }
    }
  }
  true
}
