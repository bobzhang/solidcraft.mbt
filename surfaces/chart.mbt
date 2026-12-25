// New in this port, not ported: the faces this package cuts and continues (flat ones, and walls
// swept straight along a curve square to the sweep), their parameters, and their surfaces as
// signed distances.

///|
/// How a point of a face is found from its parameters and back.
priv enum Chart {
  /// Origin, and the unit axes of u and v.
  Flat(@values.Vec3, @values.Vec3, @values.Vec3)
  Wall(Wall)
  /// Any other spline surface, by its own parameters.
  Bent(Finder)
}

///|
/// A wall: the curve `form` (parameter s) at the height `v0`, carried by `rise` to `v1`.
priv struct Wall {
  form : Form
  rise : @values.Vec3
  v0 : Double
  v1 : Double
  /// The face's u is the height and its v runs along the curve.
  crossed : Bool
  /// The wall of a cylinder: its frame there (x to the curve's start, y the way it runs).
  round : (@brep.Frame, Double)?
}

///|
fn kind_of(s : @brep.Surface) -> String {
  match s {
    Plane(..) | PlaneThrough(..) => "a plane"
    Cylinder(..) => "a cylinder"
    Cone(..) => "a cone"
    Sphere(..) => "a sphere"
    Torus(..) => "a torus"
    BallPatch(..) => "a ball patch"
    Spline(..) | RationalSpline(..) => "a spline surface"
    PlacedRevolution(..) => "a surface of revolution"
    Blend(..) => "a blend"
    Sweep(..) => "a swept surface"
  }
}

///|
fn NFace::chart(self : NFace) -> Chart raise SurfacesError {
  let (u, v, net) = match self.parameters() {
    Plane(origin~, u_axis~, v_axis~) => {
      let flat = (u_axis.dot(u_axis) - 1.0).abs() <= 1.0e-9 &&
        (v_axis.dot(v_axis) - 1.0).abs() <= 1.0e-9 &&
        u_axis.dot(v_axis).abs() <= 1.0e-9
      guard flat else { raise NotCovered("a flat face on skew axes") }
      return Flat(origin, u_axis, v_axis)
    }
    Spline(u_knots~, v_knots~, points~) =>
      (u_knots, v_knots, points.map(r => r.map(p => hp(p, 1.0))))
    RationalSpline(u_knots~, v_knots~, homogeneous~) =>
      (u_knots, v_knots, homogeneous)
    s => raise NotCovered("a face on \{kind_of(s)} here")
  }
  let is_cylinder = self.surface is Cylinder(..)
  if wall_of(u, v, net, false, is_cylinder) is Some(w) {
    return Wall(w)
  }
  let width = match net.get(0) {
    Some(r) => r.length()
    None => 0
  }
  let turned = []
  for j in 0..<width {
    turned.push(net.map(r => at(r, j)))
  }
  if wall_of(v, u, turned, true, is_cylinder) is Some(w) {
    return Wall(w)
  }
  raise NotCovered(
    if is_cylinder {
      "a cylinder's face that isn't a wall straight along its axis"
    } else {
      "a face on a spline surface that isn't a straight wall"
    },
  )
}

///|
/// `chart`, and for a spline surface that is no wall its own parameters.
fn NFace::any_chart(self : NFace) -> Chart raise SurfacesError {
  self.chart() catch {
    NotCovered(_) as e =>
      match self.parameters() {
        Spline(..) | RationalSpline(..) as g => Bent(Finder::of(g))
        _ => raise e
      }
    e => raise e
  }
}

///|
/// The parameters of the point of the surface nearest `p`.
fn Finder::at_nearest(
  self : Finder,
  p : @values.Vec3,
) -> @values.Vec2 raise SurfacesError {
  guard self.nearest(p) is Some((uv, _)) else {
    raise NotCovered("a point no place of the surface is nearest to")
  }
  uv
}

///|
fn wall_of(
  along : Array[Double],
  up : Array[Double],
  net : Array[Array[@geom.HPoint]],
  crossed : Bool,
  is_cylinder : Bool,
) -> Wall? raise SurfacesError {
  guard up is [v0, _, _, v1] && v1 > v0 else { return None }
  let low = []
  let mut rise : @values.Vec3? = None
  for r in net {
    guard r is [a, b] else { return None }
    guard (a.w - b.w).abs() <= 1.0e-12 * a.w.abs() else { return None }
    let d = plain(b) - plain(a)
    match rise {
      None => rise = Some(d)
      Some(h) =>
        if d.dist(h) > 1.0e-9 * (1.0 + h.len() + plain(a).len()) {
          return None
        }
    }
    low.push(a)
  }
  guard rise is Some(rise) && rise.len() > 1.0e-9 else { return None }
  let form : Form = { knots: along, points: low, }
  let z = unit_of(rise)
  let base = plain(at(low, 0))
  for p in low {
    if (plain(p) - base).dot(z).abs() > 1.0e-7 {
      return None
    }
  }
  let round = if is_cylinder { form.round() } else { None }
  if is_cylinder && round is None {
    return None
  }
  Some({ form, rise, v0, v1, crossed, round, })
}

///|
fn Wall::ends(self : Wall) -> (Double, Double) raise SurfacesError {
  let k = self.form.knots
  (at(k, 0), at(k, k.length() - 1))
}

///|
/// The face's parameters as (along the curve, up), and back.
fn Chart::own(self : Chart, uv : @values.Vec2) -> @values.Vec2 {
  match self {
    Wall({ crossed: true, .. }) => v2(uv.y, uv.x)
    _ => uv
  }
}

///|
/// The point at `(s, v)` of the chart's own order.
fn Chart::point(
  self : Chart,
  q : @values.Vec2,
) -> @values.Vec3 raise SurfacesError {
  match self {
    Flat(o, x, y) => o + x.scale(q.x) + y.scale(q.y)
    Wall(w) =>
      curve_at(w.form.curve(), q.x).0 +
      w.rise.scale((q.y - w.v0) / (w.v1 - w.v0))
    Bent(f) => f.run_on(q).0
  }
}

///|
/// The parameters (own order) of the point of the surface nearest `p`.
fn Chart::find(
  self : Chart,
  p : @values.Vec3,
) -> @values.Vec2 raise SurfacesError {
  match self {
    Flat(o, x, y) => v2((p - o).dot(x), (p - o).dot(y))
    Wall(w) => {
      let share = (p - plain(at(w.form.points, 0))).dot(w.rise) /
        w.rise.dot(w.rise)
      let foot = p - w.rise.scale(share)
      let (s, _) = nearest_on(w.form.curve(), w.ends(), foot)
      v2(s, w.v0 + share * (w.v1 - w.v0))
    }
    Bent(f) => f.at_nearest(p)
  }
}

///|
/// A surface as a signed distance.
priv enum Support {
  /// A point and the unit normal.
  Plane(@values.Vec3, @values.Vec3)
  /// A point of the axis, its direction and the radius.
  Round(@values.Vec3, @values.Vec3, Double)
  /// A curve, its ends, and the unit direction it is swept along, square to it.
  Swept(Form, (Double, Double), @values.Vec3)
  /// Any other spline surface.
  Bent(Finder)
}

///|
fn Chart::support(self : Chart) -> Support raise SurfacesError {
  match self {
    Flat(o, x, y) => Plane(o, unit_of(x.cross(y)))
    Wall(w) => {
      let z = unit_of(w.rise)
      match w.round {
        Some((frame, r)) => Round(frame.origin, z, r)
        None => Swept(w.form, w.ends(), z)
      }
    }
    Bent(f) => Bent(f)
  }
}

///|
/// The signed distance of `p`: positive the way a plane's normal goes, away from an axis, and
/// on the side of a swept curve its direction crossed with the sweep points to.
fn Support::field(
  self : Support,
  p : @values.Vec3,
) -> Double raise SurfacesError {
  match self {
    Plane(o, n) => (p - o).dot(n)
    Round(o, z, r) => {
      let d = p - o
      (d - z.scale(d.dot(z))).len() - r
    }
    Swept(form, ends, z) => {
      let foot = p - z.scale((p - plain(at(form.points, 0))).dot(z))
      let c = form.curve()
      let (t, far) = nearest_on(c, ends, foot)
      let (q, d) = curve_at(c, t)
      if (foot - q).dot(d.cross(z)) >= 0.0 {
        far
      } else {
        -far
      }
    }
    Bent(f) => {
      // far from the surface only the side is of use
      let q = if f.outside(p) > 0.05 * f.high.dist(f.low) {
        let mut best = (@double.infinity, v2(0.0, 0.0))
        for x in f.starts {
          let d = x.0 - p
          let far = d.dot(d)
          if far < best.0 {
            best = (far, x.1)
          }
        }
        best.1
      } else {
        f.at_nearest(p)
      }
      let (s, su, sv) = surface_at(f.surface, q.x, q.y)
      if (p - s).dot(su.cross(sv)) >= 0.0 {
        p.dist(s)
      } else {
        -p.dist(s)
      }
    }
  }
}

///|
/// Raises where the side `p` lies on isn't known: past the ends of a swept curve, which isn't
/// carried on here as the original does.
fn Support::sure(self : Support, p : @values.Vec3) -> Unit raise SurfacesError {
  guard self is Swept(form, ends, z) else { return }
  let foot = p - z.scale((p - plain(at(form.points, 0))).dot(z))
  let (t, far) = nearest_on(form.curve(), ends, foot)
  let rim = 1.0e-9 * (ends.1 - ends.0)
  if far > 1.0e-9 && (t <= ends.0 + rim || t >= ends.1 - rim) {
    raise NotCovered("a cut by a spline wall carried on past its ends")
  }
}

///|
/// Where a surface meets a face, in the face's own parameters.
priv enum Section {
  /// They lie apart or on one another.
  Nowhere
  /// Straight lines along this unit direction of a flat face.
  Lines(@values.Vec2)
  /// A circle of a flat face.
  Ring(@values.Vec2, Double)
  /// A curve in a flat face's plane.
  Trace(Form)
  /// The curve of a wall at this height.
  Level(Double)
  /// Straight lines up a wall.
  Posts
  /// Curves followed point by point, on the tool too.
  Drawn(Array[Trail], Reach)
}

///|
/// Where `tool` meets the face `f`, whose parameters are `chart`'s.
fn Section::on(
  f : NFace,
  chart : Chart,
  tool : Support,
  tol : Double,
) -> Section raise SurfacesError {
  let exact : Section? = if chart is Bent(_) || tool is Bent(_) {
    None
  } else {
    Some(Section::of(chart, tool)) catch {
      NotCovered(_) => None
      e => raise e
    }
  }
  if exact is Some(x) {
    return x
  }
  guard uv_box(f.loops) is Some(((u0, u1), (v0, v1))) else { return Nowhere }
  let (lo, hi) = (chart.own(v2(u0, v0)), chart.own(v2(u1, v1)))
  // a little past the face where its surface goes on
  let (dx, dy) = ((hi.x - lo.x) * 1.0e-3, (hi.y - lo.y) * 1.0e-3)
  let wide = ((lo.x - dx, hi.x + dx), (lo.y - dy, hi.y + dy))
  let within = (a : (Double, Double), b : (Double, Double)) => {
    (fmax(a.0, b.0), fmin(a.1, b.1))
  }
  let box = match chart {
    Flat(_, _, _) => wide
    Wall(w) => (within(wide.0, w.ends()), wide.1)
    Bent(s) => {
      // not past a side that is one point
      let ((a, b), (c, d)) = s.box
      let side = (p : @values.Vec2, q : @values.Vec2) => {
        let o = chart.point(p)
        o.dist(chart.point(q)) > tol ||
        o.dist(chart.point(p + (q - p).scale(0.37))) > tol
      }
      let part = (
        (
          if side(v2(a, c), v2(a, d)) {
            wide.0.0
          } else {
            fmax(wide.0.0, a)
          },
          if side(v2(b, c), v2(b, d)) {
            wide.0.1
          } else {
            fmin(wide.0.1, b)
          },
        ),
        (
          if side(v2(a, c), v2(b, c)) {
            wide.1.0
          } else {
            fmax(wide.1.0, c)
          },
          if side(v2(a, d), v2(b, d)) {
            wide.1.1
          } else {
            fmin(wide.1.1, d)
          },
        ),
      )
      part
    }
  }
  let reach = Reach::of(tool)
  Drawn(trails(chart, reach, box, tol), reach)
}

///|
fn Section::of(f : Chart, tool : Support) -> Section raise SurfacesError {
  let slack = 1.0e-9
  match (f, tool) {
    (Flat(_, x, y), Plane(_, n)) => {
      // the direction both planes hold
      let d = v2(-y.dot(n), x.dot(n))
      let l = @det.hypot(d.x, d.y)
      if l <= slack {
        Nowhere
      } else {
        Lines(d.over(l))
      }
    }
    (Flat(o, x, y), Round(c, z, r)) => {
      let n = x.cross(y)
      if n.cross(z).len() <= slack {
        let c = c + z.scale((o - c).dot(z))
        Ring(v2((c - o).dot(x), (c - o).dot(y)), r)
      } else if n.dot(z).abs() <= slack {
        Lines(v2(z.dot(x), z.dot(y)))
      } else {
        raise NotCovered("a cut where a plane meets a cylinder at a slant")
      }
    }
    (Flat(o, x, y), Swept(form, _, z)) => {
      let n = x.cross(y)
      if n.cross(z).len() <= slack {
        Trace(form.moved(z.scale((o - plain(at(form.points, 0))).dot(z))))
      } else if n.dot(z).abs() <= slack {
        Lines(v2(z.dot(x), z.dot(y)))
      } else {
        raise NotCovered("a cut where a plane meets a wall at a slant")
      }
    }
    (Wall(w), Plane(o, n)) => {
      let z = unit_of(w.rise)
      if n.cross(z).len() <= slack {
        let share = (o - plain(at(w.form.points, 0))).dot(w.rise) /
          w.rise.dot(w.rise)
        Level(w.v0 + share * (w.v1 - w.v0))
      } else if n.dot(z).abs() <= slack {
        Posts
      } else {
        raise NotCovered("a cut where a plane meets a wall at a slant")
      }
    }
    (Wall(w), Round(_, z, _) | Swept(_, _, z)) =>
      if unit_of(w.rise).cross(z).len() <= slack {
        Posts
      } else {
        raise NotCovered("a cut where two curved walls cross")
      }
    _ => raise NotCovered("a cut across a spline surface")
  }
}

///|
/// The arc of a circle in the plane `plane` from angle `a` on by `sweep`, at `[0, 1]`.
fn arc_form(
  plane : @values.Plane,
  centre : @values.Vec2,
  radius : Double,
  a : Double,
  sweep : Double,
  arcs~ : (Double) -> Int32 = quarter_arcs,
) -> Form raise SurfacesError {
  let (curve, _) = seg_curve(
    plane,
    Arc(center=centre, radius~, start=a, sweep~),
    arcs~,
  )
  form_of(curve, (0.0, 1.0))
}
