// Ported from solidcore-kernel/src/topology/trimming_tools.rs (`order_curves_into_loops`),
// surface/surface/p2.rs (`create_plane_with_3d_curves`) and surface/plane/p2.rs
// (`is_nurb_surface_plane`): the plane under a cap.

///|
/// A box, empty until a point is added.
priv struct Bounds {
  mut min : Vec3
  mut max : Vec3
}

///|
fn Bounds::of(points : ArrayView[Vec3]) -> Bounds {
  let first = points.get(0).unwrap_or(vec_z)
  let out : Bounds = { min: first, max: first, }
  for p in points {
    out.add(p)
  }
  out
}

///|
fn Bounds::add(self : Bounds, p : Vec3) -> Unit {
  let lo = (a : Double, b : Double) => if a < b { a } else { b }
  let hi = (a : Double, b : Double) => if a > b { a } else { b }
  let (m, n) = (self.min, self.max)
  self.min = { x: lo(p.x, m.x), y: lo(p.y, m.y), z: lo(p.z, m.z), }
  self.max = { x: hi(p.x, n.x), y: hi(p.y, n.y), z: hi(p.z, n.z), }
}

///|
fn Bounds::at(self : Bounds, t : Double) -> Vec3 {
  let (m, n) = (self.min, self.max)
  let one = (lo : Double, hi : Double) => ({ lo, hi, } : Span).at(t)
  { x: one(m.x, n.x), y: one(m.y, n.y), z: one(m.z, n.z), }
}

///|
/// A sum over the pairs of points round one or more loops.
priv struct LoopSums {
  mut normal : Vec3
  mut area : Vec3
  mut area_scale : Double
  mut newell_scale : Double
  mut pairs : Int32
}

///|
/// The points a loop is judged by, two for each step: three on each curve, and the way back
/// for a curve that closes on itself.
fn loop_points(curves : ArrayView[EdgeCurve]) -> Array[Vec3] {
  let out = []
  for c in curves {
    let span = c.span()
    let (start, end) = (c.eval(span.lo), c.eval(span.hi))
    if dist(start, end) < BODY_TOL {
      let (a, b) = (c.eval(span.at(0.3)), c.eval(span.at(0.6)))
      out.append([start, a, a, b, b, start])
    } else {
      let mid = c.eval(span.at(0.5))
      out.append([start, mid, mid, end])
    }
  }
  out
}

///|
/// One loop's normal and its area vector, with the area's rounding scale.
fn loop_normal(points : Array[Vec3], radius : Double) -> (Vec3, LoopSums)? {
  let s : LoopSums = {
    normal: { x: 0.0, y: 0.0, z: 0.0, },
    area: { x: 0.0, y: 0.0, z: 0.0, },
    area_scale: 0.0,
    newell_scale: 0.0,
    pairs: 0,
  }
  guard points.get(0) is Some(base) else { return None }
  for pair in points.chunks(2) {
    guard pair is [p, q] else { continue }
    let n = s.normal
    s.normal = {
      x: n.x + (p.y - q.y) * (p.z + q.z),
      y: n.y + (p.z - q.z) * (p.x + q.x),
      z: n.z + (p.x - q.x) * (p.y + q.y),
    }
    let ax = p.x.abs() + q.x.abs()
    let ay = p.y.abs() + q.y.abs()
    let az = p.z.abs() + q.z.abs()
    s.newell_scale += ay * az + az * ax + ax * ay
    let (d, e) = (p - base, q - base)
    s.area = s.area + d.cross(e)
    s.area_scale += @geom.vector_length(d) * @geom.vector_length(e)
    s.pairs += 1
  }
  let rounding = 3.0.sqrt() * gamma(s.pairs + 5) * s.area_scale
  if @geom.vector_length_and_unit(s.area) is Some((area_len, area_unit)) &&
    area_len > 2.0 * rounding {
    let newell = gamma(s.pairs + 3) * s.newell_scale
    if @geom.vector_unit(s.normal) is Some(n) &&
      @geom.vector_length_and_unit(s.normal) is Some((len, _)) &&
      len > 2.0 * newell &&
      2.0 * newell * radius < len * BODY_TOL &&
      n.dot(area_unit) > 0.0 &&
      @geom.vector_length(n.cross(area_unit)) <=
      2.0 * (newell / len + rounding / area_len) {
      return Some((n, s))
    }
    return Some((area_unit, s))
  }
  @geom.vector_unit(s.normal).map(n => (n, s))
}

///|
/// The plane through the loops of `loops`, its rectangle a tenth wider than the ball round
/// them, facing the side the first loop runs counter-clockwise about.
fn cap_plane(loops : Array[Array[EdgeCurve]]) -> Flat? {
  let mut bounds : Bounds? = None
  for curves in loops {
    for c in curves {
      match bounds {
        None => bounds = Some(c.bounds())
        Some(b) => {
          let own = c.bounds()
          // the box so far is the second operand of each union
          own.add(b.min)
          own.add(b.max)
          bounds = Some(own)
        }
      }
    }
  }
  guard bounds is Some(bounds) else { return None }
  let center = bounds.at(0.5)
  let radius = dist(bounds.at(1.0), center)
  let mut normal = vec_z
  let mut area : Vec3 = { x: 0.0, y: 0.0, z: 0.0, }
  let mut area_scale = 0.0
  let mut base : Vec3 = { x: 0.0, y: 0.0, z: 0.0, }
  let mut count = 0
  for i, curves in loops {
    let points = loop_points(curves)
    for j, p in points {
      if j % 2 == 0 {
        base = base + p
        count += 1
      }
    }
    guard loop_normal(points, radius) is Some((n, s)) else { return None }
    area_scale += s.area_scale
    if i == 0 {
      normal = n
      area = s.area
    } else {
      normal = if normal.dot(n) < 0.0 {
        (normal - n).scale(0.5)
      } else {
        (normal + n).scale(0.5)
      }
      area = if area.dot(s.area) < 0.0 {
        area + s.area.scale(-1.0)
      } else {
        area + s.area
      }
    }
  }
  if loops.length() > 1 {
    let rounding = 3.0.sqrt() * gamma(count + loops.length() + 4) * area_scale
    if @geom.vector_length_and_unit(area) is Some((len, n)) &&
      len > 2.0 * rounding {
      normal = n
    }
  }
  base = base.over(count.to_double())
  guard @geom.vector_unit(normal) is Some(normal) else { return None }
  let (_, px, py) = @geom.unit_ortho_vectors(normal, None) catch {
    _ => return None
  }
  let py = if normal.dot(px.cross(py)) < 0.0 { -py } else { py }
  let half = 1.1 * radius
  let (px, py) = (px.scale(half), py.scale(half))
  let middle = center - normal.scale((center - base).dot(normal))
  plane_of_corners(
    middle - px - py,
    middle + px - py,
    middle - px + py,
    middle + px + py,
  )
}

///|
/// The plane of a bilinear net from its corners at (0, 0), (1, 0), (0, 1) and (1, 1)
/// (`is_nurb_surface_plane`).
fn plane_of_corners(p00 : Vec3, p10 : Vec3, p01 : Vec3, p11 : Vec3) -> Flat? {
  // the bilinear net's point and derivatives at its first corner, summed as the
  // evaluator sums them
  let blend = (a : Double, b : Double, c : Double, d : Double) => {
    let one = (p : Double, q : Double, r : Double, s : Double) => {
      0.0 + a * p + b * q + c * r + d * s
    }
    (
      {
        x: one(p00.x, p01.x, p10.x, p11.x),
        y: one(p00.y, p01.y, p10.y, p11.y),
        z: one(p00.z, p01.z, p10.z, p11.z),
      } : Vec3)
  }
  let origin = blend(1.0, 0.0, 0.0, 0.0)
  let du = blend(-1.0, -0.0, 1.0, 0.0)
  let dv = blend(-1.0, 1.0, -0.0, 0.0)
  let (scale_u, scale_v) = (@geom.vector_length(du), @geom.vector_length(dv))
  let x = @geom.unit_or_z(du)
  let mut y = @geom.unit_or_z(dv)
  if x.dot(y).abs() > EFF_ZERO {
    guard @geom.vector_unit(x.cross(y).cross(x)) is Some(v) else { return None }
    y = v
  }
  let origin = origin -
    x.scale(0.0).scale(scale_u) -
    y.scale(0.0).scale(scale_v)
  Some(Flat::new(origin, x, y, scale_u, scale_v))
}
