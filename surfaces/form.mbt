// New in this port, not ported: curves and trims in B-spline form, cut, moved, turned round and
// recognised as circles.

///|
/// A curve in B-spline form.
priv struct Form {
  knots : Array[Double]
  points : Array[@geom.HPoint]
}

///|
fn Form::degree(self : Form) -> Int32 {
  self.knots.length() - self.points.length() - 1
}

///|
fn hp(p : @values.Vec3, w : Double) -> @geom.HPoint {
  { x: p.x * w, y: p.y * w, z: p.z * w, w, }
}

///|
fn plain(p : @geom.HPoint) -> @values.Vec3 {
  if p.w == 1.0 {
    v3(p.x, p.y, p.z)
  } else {
    v3(p.x / p.w, p.y / p.w, p.z / p.w)
  }
}

///|
fn Form::is_plain(self : Form) -> Bool {
  self.points.all(p => p.w == 1.0)
}

///|
fn Form::curve(self : Form) -> @brep.Curve {
  if self.is_plain() {
    Spline(knots=self.knots, points=self.points.map(plain))
  } else {
    RationalSpline(knots=self.knots, homogeneous=self.points)
  }
}

///|
fn Form::moved(self : Form, d : @values.Vec3) -> Form {
  {
    ..self,
    points: self.points.map(p => {
      (
        { x: p.x + d.x * p.w, y: p.y + d.y * p.w, z: p.z + d.z * p.w, w: p.w, } :
        @geom.HPoint)
    }),
  }
}

///|
/// The piece of the form on `[a, b]`.
fn Form::part(self : Form, a : Double, b : Double) -> Form raise SurfacesError {
  let n = self.points.length()
  let p = self.degree()
  guard p >= 1 && n > p else { raise Broken("a spline's knots") }
  let lo = at(self.knots, p)
  let hi = at(self.knots, n)
  let slack = 1.0e-9 * (1.0 + (hi - lo).abs() + lo.abs())
  guard a >= lo - slack && b <= hi + slack && a < b else {
    raise Broken("a curve asked for past its ends")
  }
  let a = fmax(a, lo)
  let b = fmin(b, hi)
  if a == lo && b == hi {
    return self
  }
  let (knots, points) = @nurbs.segment(p, self.knots, self.points, a, b) catch {
    e => raise NotCovered("cutting a curve: \{e.to_string()}")
  }
  { knots, points, }
}

///|
/// The knots carried from `[a, b]` onto `[c, d]`, the ends exactly.
fn rescaled(
  knots : Array[Double],
  a : Double,
  b : Double,
  c : Double,
  d : Double,
) -> Array[Double] {
  if a == c && b == d {
    return knots
  }
  knots.map(k => {
    if k <= a {
      c
    } else if k >= b {
      d
    } else {
      c + (k - a) * ((d - c) / (b - a))
    }
  })
}

///|
/// The knots of the curve run backwards over the same interval.
fn knots_back(knots : Array[Double]) -> Array[Double] {
  guard (knots.get(0), knots.last()) is (Some(a), Some(b)) else { return knots }
  let back = knots.map(k => {
    if k == a {
      b
    } else if k == b {
      a
    } else {
      a + (b - k)
    }
  })
  back.rev_in_place()
  back
}

///|
fn Form::back(self : Form) -> Form {
  { knots: knots_back(self.knots), points: self.points.rev(), }
}

///|
/// The form of a curve on `interval`. A line's runs at its own even speed.
fn form_of(
  curve : @brep.Curve,
  interval : (Double, Double),
) -> Form raise SurfacesError {
  let (a, b) = interval
  match curve {
    Line(start~, end~) => {
      let d = end - start
      {
        knots: [a, a, b, b],
        points: [hp(start + d.scale(a), 1.0), hp(start + d.scale(b), 1.0)],
      }
    }
    Spline(knots~, points~) =>
      ({ knots, points: points.map(p => hp(p, 1.0)), } : Form).part(a, b)
    RationalSpline(knots~, homogeneous~) =>
      ({ knots, points: homogeneous, } : Form).part(a, b)
    Circle(..) | Ellipse(..) =>
      raise NotCovered("an edge on a circle that isn't written as a spline")
    Polyline(..) => raise NotCovered("an edge that is a run of chords")
    SurfaceIntersection(..) =>
      raise NotCovered("an edge known only as where two surfaces meet")
  }
}

///|
fn NEdge::form(self : NEdge) -> Form raise SurfacesError {
  form_of(self.parameters(), self.interval)
}

///|
/// The points and directions of an edge at even steps of its parameter, ends included.
fn NEdge::samples(
  self : NEdge,
  steps : Int32,
) -> Array[(Double, @values.Vec3, @values.Vec3)] raise SurfacesError {
  let (a, b) = self.interval
  let c = self.parameters()
  let out = []
  for i in 0..<=steps {
    let t = if i == steps {
      b
    } else {
      a + (b - a) * (i.to_double() / steps.to_double())
    }
    let (p, d) = curve_at(c, t)
    out.push((t, p, d))
  }
  out
}

///|
fn NEdge::moved(self : NEdge, d : @values.Vec3) -> NEdge raise SurfacesError {
  let nurbs = match self.nurbs {
    Some(c) => Some(moved_curve(c, d))
    None => None
  }
  { ..self, curve: moved_curve(self.curve, d), nurbs, }
}

///|
fn moved_curve(
  c : @brep.Curve,
  d : @values.Vec3,
) -> @brep.Curve raise SurfacesError {
  match c {
    Line(start~, end~) => Line(start=start + d, end=end + d)
    Circle(frame~, radius~) =>
      Circle(frame={ ..frame, origin: frame.origin + d, }, radius~)
    Ellipse(frame~, radii~) =>
      Ellipse(frame={ ..frame, origin: frame.origin + d, }, radii~)
    Spline(knots~, points~) => Spline(knots~, points=points.map(p => p + d))
    RationalSpline(knots~, homogeneous~) =>
      RationalSpline(
        knots~,
        homogeneous=({ knots, points: homogeneous, } : Form).moved(d).points,
      )
    Polyline(points~) => Polyline(points=points.map(p => p + d))
    SurfaceIntersection(..) =>
      raise NotCovered("an edge known only as where two surfaces meet")
  }
}

///|
/// The circle a form runs along: its frame, x to its start and y the way it runs, and radius.
/// None where some of it is off the circle through its start, middle and quarter.
fn Form::round(self : Form) -> (@brep.Frame, Double)? raise SurfacesError {
  guard !self.is_plain() && self.degree() >= 2 else { return None }
  let c = self.curve()
  guard (self.knots.get(0), self.knots.last()) is (Some(a), Some(b)) else {
    return None
  }
  let (p0, d0) = curve_at(c, a)
  let (p1, _) = curve_at(c, a + (b - a) * 0.3)
  let (p2, _) = curve_at(c, a + (b - a) * 0.65)
  let u = p1 - p0
  let v = p2 - p0
  let n = u.cross(v)
  let nn = n.dot(n)
  guard nn > 1.0e-24 && nn.is_finite() else { return None }
  let to = (n.cross(u).scale(v.dot(v)) + v.cross(n).scale(u.dot(u))).scale(
    0.5 / nn,
  )
  let origin = p0 + to
  let radius = to.len()
  let x_axis = (-to).scale(1.0 / radius)
  let n = n.scale(1.0 / nn.sqrt())
  let n = if n.cross(x_axis).dot(d0) < 0.0 { -n } else { n }
  let y_axis = n.cross(x_axis)
  let slack = 1.0e-9 * (radius + origin.len()) + 1.0e-12
  for i in 0..<=48 {
    let (p, _) = curve_at(c, a + (b - a) * (i.to_double() / 48.0))
    let r = p - origin
    if !((r.len() - radius).abs() <= slack && r.dot(n).abs() <= slack) {
      return None
    }
  }
  Some(({ origin, x_axis, y_axis, }, radius))
}

///|
/// An edge along `form`, written as a line or a circle where it is one.
fn edge_along(
  form : Form,
  ends : (Int32, Int32),
  tolerance : Double,
) -> NEdge raise SurfacesError {
  guard (form.knots.get(0), form.knots.last()) is (Some(a), Some(b)) else {
    raise Broken("a curve without knots")
  }
  let curve = form.curve()
  let interval = (a, b)
  match form.round() {
    Some((frame, radius)) =>
      {
        curve: Circle(frame~, radius~),
        nurbs: Some(curve),
        interval,
        ends,
        tolerance,
      }
    None => { curve, nurbs: None, interval, ends, tolerance, }
  }
}

///|
/// The straight trim from `p` to `q` over `interval`.
fn uv_line(
  p : @values.Vec2,
  q : @values.Vec2,
  interval : (Double, Double),
) -> @brep.Curve2 {
  let (a, b) = interval
  Spline(knots=[a, a, b, b], points=[p, q])
}

///|
/// A trim as a form in the plane z = 0.
fn form2(c : @brep.Curve2) -> Form {
  match c {
    Spline(knots~, points~) =>
      { knots, points: points.map(p => hp(v3(p.x, p.y, 0.0), 1.0)), }
    RationalSpline(knots~, homogeneous~) =>
      {
        knots,
        points: homogeneous.map(h => {
          ({ x: h.x, y: h.y, z: 0.0, w: h.z, } : @geom.HPoint)
        }),
      }
  }
}

///|
fn Form::flat(self : Form) -> @brep.Curve2 {
  if self.is_plain() {
    Spline(knots=self.knots, points=self.points.map(p => v2(p.x, p.y)))
  } else {
    RationalSpline(
      knots=self.knots,
      homogeneous=self.points.map(p => v3(p.x, p.y, p.w)),
    )
  }
}

///|
/// The trim `c` carried from `from` (backwards when `back`) onto the interval `to`.
fn retimed(
  c : @brep.Curve2,
  from : (Double, Double),
  to : (Double, Double),
  back : Bool,
) -> @brep.Curve2 raise SurfacesError {
  let f = form2(c).part(from.0, from.1)
  let f = if back { f.back() } else { f }
  guard (f.knots.get(0), f.knots.last()) is (Some(a), Some(b)) else {
    raise Broken("a trim without knots")
  }
  ({ ..f, knots: rescaled(f.knots, a, b, to.0, to.1), } : Form).flat()
}

///|
/// The image of a form on the plane through `o` along the orthonormal `x` and `y`.
fn Form::on_plane(
  self : Form,
  o : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
) -> @brep.Curve2 {
  let points = self.points.map(p => {
    let q = plain(p) - o
    hp(v3(q.dot(x), q.dot(y), 0.0), p.w)
  })
  ({ knots: self.knots, points, } : Form).flat()
}
