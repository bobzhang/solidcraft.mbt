// Ported from crates/doc/src/drawing/measure.rs and line_maths.rs: what a dimension reads on a
// view, in millimetres or radians, and points against a dimension's line on paper.

///|
fn point_of_model(p : Vec3) -> Bool {
  [p.x, p.y, p.z].all(v => v.abs() <= MAX_NUMBER)
}

///|
/// `b - a`, two points of the model on a valid basis, not one point.
fn segment(basis : Plane, a : Vec3, b : Vec3) -> Vec3 raise DrawingError {
  require(plane_is_valid(basis), "a view's basis is finite and orthonormal")
  require(
    point_of_model(a) && point_of_model(b),
    "a model point is finite and within 1e12 mm of the origin",
  )
  let d = b - a
  require(d.len() > EPS, "a segment or edge has no length")
  d
}

///|
fn seen_on(basis : Plane, d : Vec3) -> Vec2 {
  vec2(d.dot(basis.x), d.dot(basis.y))
}

///|
/// Why a length would read 0.
fn reads_zero(way : Way, shown : Vec2) -> String {
  let end_on = "the dimension would read 0: one point is behind the other in this view. Pick points that are apart in this view, or measure in another view"
  if shown.len() <= EPS {
    return end_on
  }
  match way {
    Horizontal =>
      "a horizontal dimension here would read 0: the points are one above the other in this view. Use a vertical or aligned dimension instead"
    Vertical =>
      "a vertical dimension here would read 0: the points are side by side in this view. Use a horizontal or aligned dimension instead"
    Aligned => end_on
    Along(_) =>
      "a dimension along this direction would read 0: the points line up square to it in this view. Use an aligned dimension instead"
  }
}

///|
/// The distance from `a` to `b`.
fn measure_linear(
  basis : Plane,
  a : Vec3,
  b : Vec3,
  way : Way,
  as_model : Bool,
) -> Double raise DrawingError {
  let d = segment(basis, a, b)
  let shown = seen_on(basis, d)
  let value = match (way, as_model) {
    (Aligned, true) => d.len()
    (_, true) =>
      raise Invalid("a true length is along the segment: measure it aligned")
    (Horizontal, false) => shown.x.abs()
    (Vertical, false) => shown.y.abs()
    (Aligned, false) => shown.len()
    (Along(_), false) => shown.dot(way.axis(shown)).abs()
  }
  require(value > EPS, reads_zero(way, shown))
  value
}

///|
/// The unit direction it measures along on the view, `shown` running from its first point to its
/// last there.
fn Way::axis(self : Way, shown : Vec2) -> Vec2 raise DrawingError {
  match self {
    Horizontal => vec2(1.0, 0.0)
    Vertical => vec2(0.0, 1.0)
    Aligned =>
      match shown.normalized() {
        Some(unit) => unit
        None =>
          raise Invalid(
            "the line's first and last points are one point in this view",
          )
      }
    Along(along) =>
      match along.normalized() {
        Some(unit) => unit
        None =>
          raise Invalid("the direction to measure along is zero or not finite")
      }
  }
}

///|
/// The distances from each point of a chain to the next along its line, and from its first to its
/// last.
fn measure_chain(
  basis : Plane,
  points : Array[Vec3],
  way : Way,
) -> (Array[Double], Double) raise DrawingError {
  require(
    points.length() >= 3,
    "a chain is at least 3 points: 2 make one linear dimension",
  )
  let whole = seen_on(
    basis,
    segment(basis, points[0], points[points.length() - 1]),
  )
  let axis = way.axis(whole)
  let line = if whole.dot(axis) < 0.0 { -axis } else { axis }
  let members = []
  for i in 1..<points.length() {
    let value = seen_on(basis, segment(basis, points[i - 1], points[i])).dot(
      line,
    )
    require(
      value > EPS,
      "a chain's points run one way along its line: each one past the one before",
    )
    members.push(value)
  }
  (members, whole.dot(line))
}

///|
/// The distances from an origin to each target along one line, and the farthest.
fn measure_baseline(
  basis : Plane,
  points : Array[Vec3],
  way : Way,
) -> (Array[Double], Double) raise DrawingError {
  require(points.length() >= 2, "a set has no targets")
  require(plane_is_valid(basis), "a view's basis is finite and orthonormal")
  require(
    points.all(point_of_model),
    "a model point is finite and within 1e12 mm of the origin",
  )
  let shown = points[1:].map(p => seen_on(basis, p - points[0]))
  let axis = way.axis(shown[shown.length() - 1])
  let line = if way is Aligned {
    axis
  } else {
    let far = shown.fold(init=0.0, (far, s) => {
      let along = s.dot(axis)
      if along.abs() > far.abs() {
        along
      } else {
        far
      }
    })
    require(
      far.abs() > EPS,
      "a set's targets all lie in line with its origin along the line",
    )
    if far < 0.0 {
      -axis
    } else {
      axis
    }
  }
  let members = []
  for s in shown {
    let value = s.dot(line)
    require(value >= -EPS, "a target lies before its origin along the line")
    require(
      value > EPS,
      "a target in line with its origin has no distance to dimension",
    )
    members.push(value)
  }
  (members, members.fold(init=0.0, (a, b) => if b > a { b } else { a }))
}

///|
/// The angle between two lines, from 0 to a half turn.
fn measure_angle(
  basis : Plane,
  a : (Vec3, Vec3),
  b : (Vec3, Vec3),
  as_model : Bool,
) -> Double raise DrawingError {
  let shown = (d : Vec3) => {
    if as_model {
      return d
    }
    let on = seen_on(basis, d)
    let on = vec3(on.x, on.y, 0.0)
    require(
      on.len() > PARALLEL * d.len(),
      "a line is seen end-on in this view: it has no direction there",
    )
    on
  }
  let d = segment(basis, a.0, a.1)
  let e = segment(basis, b.0, b.1)
  let (u, v) = (shown(d), shown(e))
  let sine = u.cross(v).len()
  require(
    sine > PARALLEL * u.len() * v.len(),
    "the lines are parallel: there is no angle between them",
  )
  @det.atan2(sine, u.dot(v))
}

///|
/// A dimension's line on paper: its unit direction, to the right or up, and its normal.
priv struct LineCoords {
  unit : Vec2
  normal : Vec2
}

///|
fn LineCoords::turned(dir : Vec2) -> LineCoords {
  let forward = if dir.x.abs() > 1.0e-9 { dir.x > 0.0 } else { dir.y > 0.0 }
  let unit = if forward { dir } else { -dir }
  { unit, normal: unit.perp(), }
}

///|
/// The line a dimension measuring `way` runs along, `seen` running from its first point to its last.
fn LineCoords::forward(way : Way, seen : Vec2) -> LineCoords? {
  Some(LineCoords::turned(way.axis(seen))) catch {
    _ => None
  }
}

///|
fn LineCoords::along(self : LineCoords, p : Vec2) -> Double {
  p.dot(self.unit)
}

///|
fn LineCoords::across(self : LineCoords, p : Vec2) -> Double {
  p.dot(self.normal)
}

///|
/// Whether `by` already draws `line`: the same line point for point, or a straight one along it.
fn covers(line : Array[Vec2], by : Array[Vec2], tol : Double) -> Bool {
  if line is [p, q] && by is [a, b] && (b - a).normalized() is Some(u) {
    let n = u.perp()
    return [p, q].all(x => {
      let d = x - a
      let along = d.dot(u)
      d.dot(n).abs() <= tol && along >= -tol && along <= a.dist(b) + tol
    })
  }
  line.length() == by.length() &&
  Int32::until(0, line.length()).all(i => line[i].dist(by[i]) <= tol)
}

///|
/// How near a straight segment's ends lie to a line it runs along.
const ALONG_MM : Double = 0.01

///|
/// The stretch of the line through `p` along `u` that the straight segments of `lines` in line
/// with it cover from `p`, chained end to end; None where none holds `p`.
fn in_line_reach(p : Vec2, u : Vec2, lines : Array[Seg2]) -> (Vec2, Vec2)? {
  let side = u.perp()
  let spans = lines.filter_map(seg => {
    guard seg is Line(a~, b~) &&
      side.dot(a - p).abs() <= ALONG_MM &&
      side.dot(b - p).abs() <= ALONG_MM &&
      (b - a).normalized() is Some(v) &&
      v.perp().dot(u).abs() <= 1.0e-9 else {
      return None
    }
    let (s, t) = (u.dot(a - p), u.dot(b - p))
    Some((fmin(s, t), fmax(s, t)))
  })
  let mut behind = 0.0
  let mut ahead = 0.0
  let mut held = false
  for _ in 0..<64 {
    let mut grew = false
    for span in spans {
      let (from, to) = span
      if from <= ahead + ALONG_MM && to >= behind - ALONG_MM {
        held = true
        grew = grew || from < behind || to > ahead
        behind = fmin(behind, from)
        ahead = fmax(ahead, to)
      }
    }
    if !grew {
      break
    }
  }
  if held {
    Some((p + u.scale(behind), p + u.scale(ahead)))
  } else {
    None
  }
}
