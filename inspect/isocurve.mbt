// Ported from crates/kernel-solidcore/src/iso.rs (`iso_grid`, `iso_record`) and
// crates/engine/src/cmd/sketch_inspect.rs (`inspect.isocurve`).

///|
/// A line of a face along which one parameter is held, cut to the face.
pub struct Isocurve {
  /// Whether u runs along it.
  along_u : Bool
  /// The parameter held.
  fixed : Double
  /// The stretch of the parameter that runs.
  span : (Double, Double)
  points : Array[@values.Vec3]
}

///|
/// The curves across a face: `count` each way, evenly spaced over its extent, neither side of
/// it drawn. The faces of a body on one surface are spaced together.
pub fn isocurves(
  body : @brep.Brep,
  face : Int32,
  count? : Int32 = 8,
  spec? : @tess.Spec = Display(Normal),
) -> Array[Isocurve] raise Refused {
  if count < 1 || count > 100 {
    raise Refused("The number of curves each way must be 1 to 100.")
  }
  let trims = Trims::of(body, face)
  let extent = trims.extent()
  let mut eu = extent.0
  let mut ev = extent.1
  for i in 0..<body.faces.length() {
    if i != face && body.faces[i].parameters() == trims.surface {
      let (u, v) = Trims::of(body, i).extent()
      eu = (eu.0.fmin(u.0), eu.1.fmax(u.1))
      ev = (ev.0.fmin(v.0), ev.1.fmax(v.1))
    }
  }
  let tolerance = spec.tolerance(@tess.body_size(body))
  let out = []
  for along_u in [true, false] {
    let (lo, hi) = if along_u { ev } else { eu }
    if !(hi > lo) {
      continue
    }
    for k in 1..<=count {
      let fixed = lo + (hi - lo) * k.to_double() / (count + 1).to_double()
      for span in trims.ranges(along_u, fixed) {
        guard trims.surf.line(along_u, fixed, span) is Some((curve, over)) else {
          continue
        }
        let points = @tess.curve_points(curve, over, tolerance) catch {
          e => raise Refused(e.message())
        }
        out.push({ along_u, fixed, span, points })
      }
    }
  }
  out
}

///|
/// The curve of the surface where the other parameter is `fixed`, over `span` of the one that
/// runs; none where it is a single point.
fn Surf::line(
  self : Surf,
  along_u : Bool,
  fixed : Double,
  span : (Double, Double),
) -> (@brep.Curve, (Double, Double))? raise Refused {
  let (a, b) = span
  let straight = (start : @values.Vec3, end : @values.Vec3) => {
    Some((@brep.Curve::Line(start~, end~), (0.0, 1.0)))
  }
  let circle = (
    origin : @values.Vec3,
    x_axis : @values.Vec3,
    y_axis : @values.Vec3,
    radius : Double,
  ) => {
    if radius.abs() < 1.0e-9 {
      None
    } else {
      let turn = if radius < 0.0 { -1.0 } else { 1.0 }
      let frame : @brep.Frame = {
        origin,
        x_axis: x_axis.scale(turn),
        y_axis: y_axis.scale(turn),
      }
      Some((@brep.Curve::Circle(frame~, radius=radius.abs()), span))
    }
  }
  match self {
    Flat(o, x, y) => {
      let at = (t : Double) => {
        if along_u {
          o + x.scale(t) + y.scale(fixed)
        } else {
          o + x.scale(fixed) + y.scale(t)
        }
      }
      straight(at(a), at(b))
    }
    Turned(o~, x~, y~, z~, outline~) =>
      if along_u {
        let (far, high) = match outline {
          Straight(at~, slope~) => (at + fixed * slope, fixed)
          Round(out~, radius~, from~) => {
            let (s, c) = @det.sin_cos(fixed + from)
            (out + radius * c, radius * s)
          }
        }
        circle(o + z.scale(high), x, y, far)
      } else {
        let (s, c) = @det.sin_cos(fixed)
        let away = x.scale(c) + y.scale(s)
        match outline {
          Straight(at~, slope~) => {
            let at = (t : Double) => {
              o + away.scale(at + t * slope) + z.scale(t)
            }
            straight(at(a), at(b))
          }
          Round(out~, radius~, from~) => {
            let (s, c) = @det.sin_cos(from)
            circle(
              o + away.scale(out),
              away.scale(c) + z.scale(s),
              z.scale(c) - away.scale(s),
              radius,
            )
          }
        }
      }
    Net(net) => {
      let (ku, kv) = net.knots
      let sum = (
        basis : (Int32, FixedArray[FixedArray[Double]]),
        degree : Int32,
        at : (Int32) -> @geom.HPoint,
      ) => {
        let mut p = @geom.hpoint_zero
        for k in 0..<=degree {
          p = p + at(basis.0 + k).scale(basis.1[0][k])
        }
        p
      }
      let nv = net.rows[0].length()
      let (knots, homogeneous) = if along_u {
        guard functions(kv, net.degree.1, nv, fixed, 0) is Some(basis) else {
          raise Refused("the face's surface can't be read there")
        }
        (ku, net.rows.map(row => sum(basis, net.degree.1, j => row[j])))
      } else {
        guard functions(ku, net.degree.0, net.rows.length(), fixed, 0)
          is Some(basis) else {
          raise Refused("the face's surface can't be read there")
        }
        (
          kv,
          Array::makei(nv, j => sum(basis, net.degree.0, i => net.rows[i][j])),
        )
      }
      Some((RationalSpline(knots~, homogeneous~), span))
    }
  }
}
