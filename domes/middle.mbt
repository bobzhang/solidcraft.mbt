///|
/// Eight point Gauss rule on -1..1: the positive points and their weights.
let gauss_8 : ReadOnlyArray[(Double, Double)] = [
  (0.1834346424956498, 0.362683783378362),
  (0.525532409916329, 0.31370664587788727),
  (0.7966664774136267, 0.22238103445337448),
  (0.9602898564975363, 0.10122853629037626),
]

///|
/// The middle of the area of a flat face that looks along `normal`.
pub fn middle(
  brep : @brep.Brep,
  face : Int32,
  normal : @values.Vec3,
) -> @values.Vec3 raise DomeError {
  guard brep.faces.get(face) is Some(flat) else {
    raise NotCovered("a dome on a damaged body")
  }
  let x = @geom.Vec3Geom::any_perp(normal)
  let y = normal.cross(x)
  let mut from : @values.Vec3? = None
  let mut area = 0.0
  let mut mx = 0.0
  let mut my = 0.0
  for l in flat.loops {
    guard l is Edges(edges~) else { continue }
    for item in edges {
      let piece = dome_piece(brep, item).spans()
      let origin = match from {
        Some(p) => p
        None => {
          let p = piece.start()
          from = Some(p)
          p
        }
      }
      let p = piece.degree
      for start = 0; start + p < piece.points.length(); start = start + p {
        let span = piece.points[start:start + p + 1].to_owned()
        let parts = if p == 1 { 1 } else { 4 }
        for s in 0..<parts {
          let width = 1.0 / parts.to_double()
          for g in gauss_8 {
            for sign in [-1.0, 1.0] {
              let t = width * (s.to_double() + 0.5 * (1.0 + sign * g.0))
              let (left, right) = @geom.bezier_split(span, t)
              let at = h_position(right[0]) - origin
              // the slope there, by the last leg of the part up to it
              let leg = h_position(right[0]) - h_position(left[p - 1])
              let d = leg.scale(p.to_double() * left[p - 1].w / left[p].w / t)
              let w = width * 0.5 * g.1
              let (a, b) = (at.dot(x), at.dot(y))
              let (da, db) = (d.dot(x), d.dot(y))
              area += w * (a * db - b * da) * 0.5
              mx += w * a * a * db * 0.5
              my -= w * b * b * da * 0.5
            }
          }
        }
      }
    }
  }
  guard from is Some(origin) && area.abs() > 0.0 else {
    raise NotCovered("a dome on a face without area")
  }
  origin + x.scale(mx / area) + y.scale(my / area)
}
