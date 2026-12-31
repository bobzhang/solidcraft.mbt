// Arc-length sampling and branch clearances of the paths of a pipe.
// Ported from solidcore/crates/solidcore-forms/src/form_pipe.rs.

///|
/// The most curves of a path, and of a profile.
const MAX_CURVES : Int32 = 128

///|
fn[T] refuse(why : String) -> T raise @forms.FormError {
  raise FormError("subdivision: \{why}")
}

///|
/// What the operation of the kernel is refused with.
fn[T] bad(why : String) -> T raise @forms.FormError {
  refuse("Form pipe: invalid input: \{why}")
}

///|
/// The length of a sampled path.
fn path_length(points : Array[@values.Vec3]) -> Double raise @forms.FormError {
  if points.length() < 2 || points.length() > MAX_SOURCE_POINTS {
    bad("a path requires at least two bounded samples")
  }
  let mut total = 0.0
  for i in 1..<points.length() {
    total += (points[i] - points[i - 1]).length()
  }
  if !total.is_finite() {
    bad("pipe chain has no finite length")
  }
  total
}

///|
/// The paths without repeated samples, their distinct ends in the order in which they are first seen,
/// and which two of those are the ends of each path. Ends no further apart than `JOIN_TOLERANCE` are
/// one, and the paths there are moved onto it.
fn prepared(
  paths : Array[Array[@values.Vec3]],
) -> (Array[Array[@values.Vec3]], Array[@values.Vec3], Array[(Int32, Int32)]) raise @forms.FormError {
  let mut room = MAX_SOURCE_POINTS
  for path in paths {
    if path.length() < 2 || path.length() > room {
      bad("pipe path sample budget exceeded")
    }
    room -= path.length()
  }
  if paths.is_empty() || paths.length() > MAX_CURVES {
    bad("pipe path sample budget exceeded")
  }
  let out = []
  let nodes : Array[@values.Vec3] = []
  let ends = []
  let node_at = (point : @values.Vec3) => {
    let seen = nodes.search_by(node => (node - point).length() <= JOIN_TOLERANCE)
    if seen is Some(index) {
      index
    } else {
      nodes.push(point)
      nodes.length() - 1
    }
  }
  for path in paths {
    if path.iter().any(p => !p.is_finite() || p.length() > REACH) {
      bad("pipe source points must be finite and bounded")
    }
    let points : Array[@values.Vec3] = []
    for point in path {
      if !(points.last() is Some(last) && (point - last).length() <= REPEAT) {
        points.push(point)
      }
    }
    if points.length() < 2 || path_length(points) < JOIN_TOLERANCE {
      bad("pipe source edges must have positive length")
    }
    let last = points.length() - 1
    let first_node = node_at(points[0])
    let last_node = node_at(points[last])
    points[0] = nodes[first_node]
    points[last] = nodes[last_node]
    out.push(points)
    ends.push((first_node, last_node))
  }
  (out, nodes, ends)
}

///|
/// The point of a path at a distance from its start.
fn at_length(points : Array[@values.Vec3], distance : Double) -> @values.Vec3 {
  let mut left = distance
  for i in 1..<points.length() {
    let step = points[i] - points[i - 1]
    let length = step.length()
    if left <= length && length > 0.0 {
      return points[i - 1] + step.scale((left / length).clamp(min=0.0, max=1.0))
    }
    left -= length
  }
  points[points.length() - 1]
}

///|
/// The path between two distances measured from its ends.
fn trimmed(
  points : Array[@values.Vec3],
  start : Double,
  end : Double,
) -> Array[@values.Vec3] raise @forms.FormError {
  if !start.is_finite() || !end.is_finite() || start < 0.0 || end < 0.0 {
    bad("invalid pipe branch clearance")
  }
  let total = path_length(points)
  if start + end >= total * 0.9 {
    bad(
      "pipe branches are too short for this diameter; reduce the diameter or lengthen the path",
    )
  }
  let out = [at_length(points, start)]
  let mut walked = 0.0
  for i in 1..<points.length() {
    walked += (points[i] - points[i - 1]).length()
    if walked > start + 1.0e-9 && walked < total - end - 1.0e-9 {
      out.push(points[i])
    }
  }
  out.push(at_length(points, total - end))
  out
}

///|
/// The stations of the chain of `paths`, each with whether the chain runs along it from its start:
/// `average` intervals for each path, shared out by length with at least one for each, and at least
/// `minimum` in all.
fn stations(
  paths : Array[(Array[@values.Vec3], Bool)],
  average : Int32,
  minimum : Int32,
) -> Array[@values.Vec3] raise @forms.FormError {
  let lengths = paths.map(path => path_length(path.0))
  let total = lengths.fold(init=0.0, (sum, x) => sum + x)
  if !total.is_finite() || total <= 1.0e-7 {
    bad("pipe chain has no finite length")
  }
  let counts = Array::make(paths.length(), 1)
  let target = @cmp.maximum(average * paths.length(), minimum)
  for _ in paths.length()..<target {
    let mut widest = 0
    for id in 1..<paths.length() {
      // The earliest path on a tie.
      if lengths[id] / counts[id].to_double() >
        lengths[widest] / counts[widest].to_double() {
        widest = id
      }
    }
    counts[widest] += 1
  }
  let out = []
  for id, path in paths {
    let (points, forward) = path
    for i in (if out.is_empty() { 0 } else { 1 })..<=counts[id] {
      let t = i.to_double() / counts[id].to_double()
      out.push(
        at_length(points, (if forward { t } else { 1.0 - t }) * lengths[id]),
      )
    }
  }
  out
}

///|
/// The clearance of a junction, from the first chord of each branch, away from it, and the branch's
/// diameter.
fn clearance(
  chords : Array[(@values.Vec3, @values.Vec3, Double)],
) -> Double raise @forms.FormError {
  if chords.length() > 6 {
    bad("pipe junction supports at most six branches")
  }
  let mut clearance = 0.0
  let directions = []
  for chord in chords {
    let (start, next, diameter) = chord
    let way = next - start
    let len = way.length()
    if !len.is_finite() ||
      len <= 1.0e-9 ||
      !(diameter >= 0.1 && diameter <= 10000.0) {
      bad("pipe junction has no finite branch direction or diameter")
    }
    directions.push(way.over(len))
    clearance = @cmp.maximum(clearance, diameter * 1.1)
  }
  let mut sine = 1.0
  let least = @det.cos(10.0 * (@values.TAU / 2.0 / 180.0))
  for i in 0..<directions.length() {
    for j in (i + 1)..<directions.length() {
      let dot = directions[i].dot(directions[j]).clamp(min=-1.0, max=1.0)
      if dot > least {
        bad("pipe branches meet at an angle too small for a junction")
      }
      sine = @cmp.minimum(sine, @det.sqrt((1.0 - dot) * 0.5))
    }
  }
  clearance * @cmp.maximum(0.75 / sine, 1.0)
}
