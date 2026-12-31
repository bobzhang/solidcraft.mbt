// The names of faces that nothing says what made: `geometric_names` of
// `crates/doc/src/naming.rs`, with `samples`, `FaceIndex`, `closest` and `vote`, for one body
// before.

///|
/// A body's triangles, by face.
fn face_triangles(
  brep : @brep.Brep,
) -> Array[Array[(@values.Vec3, @values.Vec3, @values.Vec3)]]? {
  let mesh = @tess.tessellate(brep, Display(Normal)) catch { _ => return None }
  let out : Array[Array[(@values.Vec3, @values.Vec3, @values.Vec3)]] = brep.faces.map(_ => {
      []
    },
  )
  for k, t in mesh.triangles {
    if mesh.face_of_triangle.get(k) is Some(f) &&
      out.get(f) is Some(own) &&
      mesh.positions.get(t.0) is Some(a) &&
      mesh.positions.get(t.1) is Some(b) &&
      mesh.positions.get(t.2) is Some(c) {
      own.push((a, b, c))
    }
  }
  Some(out)
}

///|
/// The point of triangle `abc` nearest `p`.
fn nearest_in(
  p : @values.Vec3,
  a : @values.Vec3,
  b : @values.Vec3,
  c : @values.Vec3,
) -> @values.Vec3 {
  let (ab, ac, ap) = (b - a, c - a, p - a)
  let (d1, d2) = (ab.dot(ap), ac.dot(ap))
  if d1 <= 0.0 && d2 <= 0.0 {
    return a
  }
  let bp = p - b
  let (d3, d4) = (ab.dot(bp), ac.dot(bp))
  if d3 >= 0.0 && d4 <= d3 {
    return b
  }
  let vc = d1 * d4 - d3 * d2
  if vc <= 0.0 && d1 >= 0.0 && d3 <= 0.0 && d1 - d3 > 0.0 {
    return a + ab.scale(d1 / (d1 - d3))
  }
  let cp = p - c
  let (d5, d6) = (ab.dot(cp), ac.dot(cp))
  if d6 >= 0.0 && d5 <= d6 {
    return c
  }
  let vb = d5 * d2 - d1 * d6
  if vb <= 0.0 && d2 >= 0.0 && d6 <= 0.0 && d2 - d6 > 0.0 {
    return a + ac.scale(d2 / (d2 - d6))
  }
  let va = d3 * d6 - d5 * d4
  if va <= 0.0 && d4 - d3 >= 0.0 && d5 - d6 >= 0.0 && d4 - d3 + (d5 - d6) > 0.0 {
    return b + (c - b).scale((d4 - d3) / (d4 - d3 + (d5 - d6)))
  }
  let den = va + vb + vc
  if den.abs() < 1.0e-300 {
    return a
  }
  a + ab.scale(vb / den) + ac.scale(vc / den)
}

///|
/// For each of the `faces` of `now`, the face of the body `before` that most of it lies on, by
/// the name its pieces share; None where it lies on none.
fn names_lain_on(
  now : @brep.Brep,
  faces : Array[Int32],
  before : @brep.Brep,
  names : Array[FaceName],
) -> Array[String?] {
  let none : Array[String?] = faces.map(_ => None)
  if faces.is_empty() {
    return none
  }
  guard (face_triangles(now), face_triangles(before))
    is (Some(own), Some(there)) else {
    return none
  }
  let tol = fmax(fmax(@tess.body_size(now), 1.0e-6) * 1.0e-4, 1.0e-6)
  let face_at = (p : @values.Vec3) => {
    let mut best : (Double, Int32)? = None
    for i, ts in there {
      for t in ts {
        let d = nearest_in(p, t.0, t.1, t.2).dist(p)
        if d <= tol && !(best is Some((least, _)) && !(d < least)) {
          best = Some((d, i))
        }
      }
    }
    best
  }
  faces.map(f => {
    guard own.get(f) is Some(ts) else { return None }
    let step = ts.length().to_double() / SAMPLES.to_double()
    let points = (if ts.length() <= SAMPLES {
      ts
    } else {
      Array::makei(SAMPLES, i => {
        ts.get((i.to_double() * step).to_int()).unwrap_or(ts[0])
      })
    }).map(t => (t.0 + t.1 + t.2).scale(1.0 / 3.0))
    let votes : Map[String, Int32] = Map([])
    for p in points {
      if face_at(p) is Some((_, i)) && names.get(i) is Some(n) && n.name != "" {
        let n = strip_piece(n.name)
        votes[n] = votes.get(n).unwrap_or(0) + 1
      }
    }
    let most = votes
      .iter()
      .fold(init=0, (m, v) => if v.1 > m { v.1 } else { m })
    let first = votes.iter().filter(v => v.1 == most).collect()
    if first is [(n, _)] && most * 2 >= points.length() {
      Some(n)
    } else {
      None
    }
  })
}
