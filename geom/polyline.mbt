// `polyline.rs`: points along a polyline by length: the point a share of the way
// along it, and how far along it the point nearest a given one lies (a drawing
// leader's end on an edge).

///|
/// The polyline's length: its pieces', each from one point to the next.
fn polyline_length(line : ArrayView[@values.Vec3]) -> Double {
  let mut total = 0.0
  for i in 1..<line.length() {
    total += line[i - 1].dist(line[i])
  }
  total
}

///|
/// The point `t` of the way along polyline `line` (0 its first point, 1 its last),
/// by length; `None` for a line of no length.
pub fn polyline_point_at(
  line : ArrayView[@values.Vec3],
  t : Double,
) -> @values.Vec3? {
  let total = polyline_length(line)
  if !(total > 0.0 && t.is_finite()) {
    return None
  }
  let goal = total * t.clamp(min=0.0, max=1.0)
  let mut acc = 0.0
  for i in 1..<line.length() {
    let a = line[i - 1]
    let b = line[i]
    let l = a.dist(b)
    if l > 0.0 && acc + l >= goal {
      return Some(a + (b - a).scale((goal - acc) / l))
    }
    acc += l
  }
  line.last()
}

///|
/// Where a point `end` stops along a sampled path (`line`, with its direction
/// `tangents` at each sample), measured by length along the path:
/// `(total, stop, reached)`. `total` is the path's length; `reached` how far along it
/// sample `i - 1` lies (0 for `i == 0`). `stop` is where `end` lies when it is past
/// sample `i - 1`'s plane (square to the path there) and short of sample `i`'s, read
/// linearly between the two; `None` otherwise. A guide rail that ends between two
/// stations says how far short of the path's end it stops.
pub fn polyline_stop_between(
  line : ArrayView[@values.Vec3],
  tangents : ArrayView[@values.Vec3],
  i : Int32,
  end : @values.Vec3,
) -> (Double, Double?, Double) {
  let run : Array[Double] = []
  let mut total = 0.0
  for k, p in line {
    if k > 0 {
      total += line[k - 1].dist(p)
    }
    run.push(total)
  }
  if i < 1 {
    return (total, None, 0.0)
  }
  let along = (k : Int32) => {
    match (line.get(k), tangents.get(k)) {
      (Some(p), Some(tangent)) =>
        match tangent.normalized() {
          Some(way) => Some((end - p).dot(way))
          None => None
        }
      _ => None
    }
  }
  let stop = if along(i - 1) is Some(a) &&
    along(i) is Some(b) &&
    run.get(i - 1) is Some(ra) &&
    run.get(i) is Some(rb) &&
    a >= 0.0 &&
    b < 0.0 {
    Some(ra + (rb - ra) * a / (a - b))
  } else {
    None
  }
  (total, stop, run.get(i - 1).unwrap_or(0.0))
}

///|
/// How far along polyline `line` its point nearest `at` lies, as a part of its
/// length (0 to 1); `None` when the polyline has no length. A drawing leader picked
/// on an edge keeps this fraction so it follows the edge when the model changes.
pub fn polyline_fraction_at(
  line : ArrayView[@values.Vec3],
  at : @values.Vec3,
) -> Double? {
  let total = polyline_length(line)
  if total.is_nan() || total <= 0.0 {
    return None
  }
  let mut acc = 0.0
  let mut best : (Double, Double)? = None
  for i in 1..<line.length() {
    let a = line[i - 1]
    let b = line[i]
    let d = b - a
    let l = a.dist(b)
    if l > 0.0 {
      // How far along the segment the pick's foot is.
      let s = (affine_distance_along(a, d, at) / (l * l)).clamp(
        min=0.0,
        max=1.0,
      )
      let gap = (a + d.scale(s)).dist(at)
      if best is None || (best is Some((g, _)) && gap < g) {
        best = Some((gap, (acc + s * l) / total))
      }
    }
    acc += l
  }
  match best {
    Some((_, f)) => Some(f.clamp(min=0.0, max=1.0))
    None => None
  }
}
