// The patches of a Form as one body by the corners they share, without a search for the sides that
// run together. New in this port: the original sews them.

///|
/// How far apart two sides may run and still be one edge.
const SEAM : Double = 1.0e-7

///|
/// An edge between two corners, as the first patch at it has it.
priv struct Seam {
  sheet : Int32
  /// Its number in that patch's sheet.
  side : Int32
  /// The corners that the curve runs between.
  ends : (Int32, Int32)
  uses : Array[@brep.EdgeUseRef]
  mut tolerance : Double
}

///|
/// The body of `patches` with these corners and the patch of each of its faces, each shell facing
/// out of what it encloses; `None` when it has to be sewn: for tiles, for patches with charts of
/// their own, where two sides at the same corners run apart, or where parts that share no corner
/// may touch.
fn joined(
  patches : Array[@nurbs.NurbsSurface],
  corners : Array[Array[Int32]],
) -> (@brep.Brep, Array[Int32])? raise @forms.FormError {
  if corners.length() != patches.length() {
    return None
  }
  let sheets = []
  for patch in patches {
    guard patch_sheets(patch) is [sheet] else { return None }
    sheets.push(sheet)
  }
  // The side of a sheet from its corner i to the next, and the corners its curve runs between.
  let ends = (sheet : Int32, side : Int32) => {
    let c = corners[sheet]
    match side {
      0 => (c[0], c[1])
      1 => (c[1], c[2])
      2 => (c[3], c[2])
      _ => (c[0], c[3])
    }
  }
  let key = (e : (Int32, Int32)) => if e.0 < e.1 { e } else { (e.1, e.0) }
  let at_edge : Map[(Int32, Int32), Array[Int32]] = Map([])
  for i in 0..<sheets.length() {
    for side in 0..<4 {
      let k = key(ends(i, side))
      match at_edge.get(k) {
        Some(l) => l.push(i)
        None => at_edge[k] = [i]
      }
    }
  }
  let rims = []
  for i in 0..<sheets.length() {
    for side in 0..<4 {
      if at_edge[key(ends(i, side))].length() == 1 {
        rims.push((patches[i], side, ends(i, side)))
      }
    }
  }
  if meets_itself(patches, corners, rims) {
    return None
  }
  let shells = pieces(sheets.length(), at_edge)
  let order = shells.flatten()
  let faces : Array[@brep.Face] = []
  let seams : Array[Seam] = []
  let numbers : Map[(Int32, Int32), Int32] = Map([])
  let shell_faces = []
  let regions : Array[@brep.Region] = [
    { shells: Array::makei(shells.length(), i => i), void_: false, },
  ]
  let closed_shells = []
  for s, shell in shells {
    let closed = shell.all(i => {
      (0).until(4).all(side => at_edge[key(ends(i, side))].length() == 2)
    })
    let outward = if closed {
      closed_shells.push(shell)
      regions.push({ shells: [s], void_: false, })
      match facing(shell.map(i => patches[i])) {
        Some(outward) => outward
        None => return None
      }
    } else {
      true
    }
    let list : Array[@brep.OrientedFace] = []
    for i in shell {
      let face = faces.length()
      list.push({ face, forward: outward, })
      guard sheets[i].faces[0].loops is [Edges(edges~)] else { return None }
      let loop_ = Array::make(4, edges[0])
      for n in 0..<4 {
        let position = if outward { n } else { 3 - n }
        let use_ = edges[position]
        let ends = ends(i, position)
        let k = key(ends)
        let forward = position < 2
        match numbers.get(k) {
          None => {
            let edge = seams.length()
            numbers[k] = edge
            seams.push({
              sheet: i,
              side: position,
              ends,
              uses: [{ face, loop_: 0, position, upper: !forward, }],
              tolerance: sheets[i].tolerance,
            })
            loop_[position] = { ..use_, edge, }
          }
          Some(edge) => {
            let seam = seams[edge]
            let same = seam.ends == ends
            let curve = sheets[seam.sheet].edges[seam.side].curve
            guard on_curve(
                use_.pcurve,
                sheets[i].edges[position].curve,
                curve,
                same,
              )
              is Some(pcurve) else {
              return None
            }
            let pcurve = match plane_axes(sheets[i].faces[0].surface) {
              Some(plane) => {
                guard on_plane_curve(curve, plane) is Some(p) else {
                  return None
                }
                p
              }
              None => pcurve
            }
            let forward = forward == same
            seam.uses.push({ face, loop_: 0, position, upper: !forward, })
            seam.tolerance = @cmp.maximum(seam.tolerance, sheets[i].tolerance)
            loop_[position] = { edge, forward, pcurve, }
          }
        }
      }
      faces.push({ ..sheets[i].faces[0], loops: [Edges(edges=loop_)], })
    }
    shell_faces.push((Faces(faces=list, wires=[]) : @brep.Shell))
  }
  if closed_shells.length() > 1 {
    apart(closed_shells.map(shell => shell.map(i => patches[i])))
  }
  let vertex : Map[Int32, Int32] = Map([])
  let vertices : Array[@brep.Vertex] = []
  let edges : Array[@brep.Edge] = []
  let mut tolerance = 0.0
  for seam in seams {
    let sheet = sheets[seam.sheet]
    let edge = sheet.edges[seam.side]
    let number = (corner : Int32, old : Int32) => {
      match vertex.get(corner) {
        Some(n) => {
          vertices[n] = {
            ..vertices[n],
            tolerance: @cmp.maximum(vertices[n].tolerance, seam.tolerance),
          }
          n
        }
        None => {
          let n = vertices.length()
          vertex[corner] = n
          vertices.push({ ..sheet.vertices[old], tolerance: seam.tolerance, })
          n
        }
      }
    }
    let a = number(seam.ends.0, edge.vertices.0)
    let b = number(seam.ends.1, edge.vertices.1)
    tolerance = @cmp.maximum(tolerance, seam.tolerance)
    edges.push({
      ..edge,
      vertices: (a, b),
      tolerance: seam.tolerance,
      uses: seam.uses,
    })
  }
  let body : @brep.Brep = {
    version: @brep.VERSION,
    tolerance,
    regions,
    shells: shell_faces,
    faces,
    edges,
    vertices,
  }
  body.validate_built() catch {
    e => no("Forms CAD solid failed validation: \{e}")
  }
  Some((body, order))
}

///|
/// Whether two corners of different numbers are at one place, or one of a rim may be on another rim:
/// sewing closes such seams too.
fn meets_itself(
  patches : Array[@nurbs.NurbsSurface],
  corners : Array[Array[Int32]],
  rims : Array[(@nurbs.NurbsSurface, Int32, (Int32, Int32))],
) -> Bool {
  // The point of a patch at these shares of its domain; one that it hasn't is left to the sewing.
  let at = (patch : @nurbs.NurbsSurface, u : Double, v : Double) => {
    let ((u0, u1), (v0, v1)) = patch.domain()
    try patch.eval(u0 + (u1 - u0) * u, v0 + (v1 - v0) * v) catch {
      _ => None
    } noraise {
      p => Some(p)
    }
  }
  let places : Map[Int32, @values.Vec3] = Map([])
  for i, patch in patches {
    for k, corner in corners[i] {
      if !places.contains(corner) {
        guard at(
            patch,
            if k == 1 || k == 2 {
              1.0
            } else {
              0.0
            },
            if k >= 2 {
              1.0
            } else {
              0.0
            },
          )
          is Some(p) else {
          return true
        }
        places[corner] = p
      }
    }
  }
  let near = SEAM * 10.0
  let sorted = places.values().to_array()
  sorted.sort_by((a, b) => a.x.compare(b.x))
  for i in 0..<sorted.length() {
    for j = i + 1
        j < sorted.length() && sorted[j].x - sorted[i].x <= near
        j = j + 1 {
      if (sorted[j] - sorted[i]).length() <= near {
        return true
      }
    }
  }
  let steps = 8
  let on_rims : Set[Int32] = Set([])
  for rim in rims {
    on_rims.insert(rim.2.0)
    on_rims.insert(rim.2.1)
  }
  for rim in rims {
    let line = []
    for i in 0..<=steps {
      let t = i.to_double() / steps.to_double()
      let (u, v) = match rim.1 {
        0 => (t, 0.0)
        1 => (1.0, t)
        2 => (t, 1.0)
        _ => (0.0, t)
      }
      guard at(rim.0, u, v) is Some(p) else { return true }
      line.push(p)
    }
    // How far the curve may be from the line through these points.
    let mut reach = near
    for i in 1..<steps {
      let bow = (line[i] - (line[i - 1] + line[i + 1]).scale(0.5)).length()
      reach = @cmp.maximum(reach, bow)
    }
    for corner in on_rims {
      if corner == rim.2.0 || corner == rim.2.1 {
        continue
      }
      let p = places[corner]
      for i in 0..<steps {
        if p.dist_to_segment(line[i], line[i + 1]) <= reach {
          return true
        }
      }
    }
  }
  false
}

///|
/// The faces that hang together, each piece in order and the pieces by their first face.
fn pieces(
  count : Int32,
  at_edge : Map[(Int32, Int32), Array[Int32]],
) -> Array[Array[Int32]] {
  let root = Array::makei(count, i => i)
  let find = (i : Int32) => {
    let mut i = i
    while root[i] != i {
      root[i] = root[root[i]]
      i = root[i]
    }
    i
  }
  for faces in at_edge.values() {
    if faces is [a, b, ..] {
      let (a, b) = (find(a), find(b))
      if a < b {
        root[b] = a
      } else {
        root[a] = b
      }
    }
  }
  let place : Map[Int32, Int32] = Map([])
  let out : Array[Array[Int32]] = []
  for i in 0..<count {
    let r = find(i)
    match place.get(r) {
      Some(k) => out[k].push(i)
      None => {
        place[r] = out.length()
        out.push([i])
      }
    }
  }
  out
}

///|
/// Whether the closed skin of `patches` faces out as they lie, by the volume it holds; None when it
/// holds next to nothing. One whose outermost side faces the other way crosses itself so much that it
/// holds less than nothing, and is refused.
fn facing(patches : Array[@nurbs.NurbsSurface]) -> Bool? raise @forms.FormError {
  let steps = 6
  let mut volume = 0.0
  let mut area = 0.0
  guard patches[0].point(0, 0).project() is Some(origin) else { return None }
  let corners : Array[(@values.Vec3, @values.Vec3, @values.Vec3)] = []
  for patch in patches {
    let ((u0, u1), (v0, v1)) = patch.domain()
    let grid = []
    for i in 0..<=steps {
      for j in 0..<=steps {
        let u = u0 + (u1 - u0) * i.to_double() / steps.to_double()
        let v = v0 + (v1 - v0) * j.to_double() / steps.to_double()
        grid.push((patch.eval(u, v) catch { _ => return None }) - origin)
      }
    }
    for i in 0..<steps {
      for j in 0..<steps {
        let at = i * (steps + 1) + j
        let a = grid[at]
        let c = grid[at + steps + 2]
        corners.push((a, grid[at + steps + 1], c))
        corners.push((a, c, grid[at + 1]))
      }
    }
  }
  for t in corners {
    let n = (t.1 - t.0).cross(t.2 - t.0)
    area += n.length() * 0.5
    volume += t.0.dot(n) / 6.0
  }
  if volume.abs() <= 1.0e-6 * area * area.sqrt() {
    return None
  }
  let outward = volume > 0.0
  let (out, inward) = seen_from_outside(corners)
  let wrong = if outward { inward } else { out }
  if wrong * 10 > out + inward {
    no(
      "Forms CAD solid failed validation: much of it is turned inside out, where it crosses itself",
    )
  }
  Some(outward)
}

///|
/// How many of the sides that are seen from outside a closed skin of triangles face out and in: of
/// those first met by lines through a hundred of the triangles, from both ends.
fn seen_from_outside(
  corners : Array[(@values.Vec3, @values.Vec3, @values.Vec3)],
) -> (Int32, Int32) {
  let tries = 100
  let mut out = 0
  let mut inward = 0
  for k in 0..<tries {
    let t = corners[(corners.length() - 1) * k / (tries - 1)]
    let n = (t.1 - t.0).cross(t.2 - t.0)
    guard n.normalized() is Some(way) else { continue }
    let through = (t.0 + t.1 + t.2).scale(1.0 / 3.0)
    // Where each triangle is met along `way`; the first and the last are those seen.
    let mut first = (@double.infinity, 0.0)
    let mut last = (@double.neg_infinity, 0.0)
    for c in corners {
      let n = (c.1 - c.0).cross(c.2 - c.0)
      let slope = n.dot(way)
      if slope.abs() <= 1.0e-9 * n.length() {
        continue
      }
      let at = (c.0 - through).dot(n) / slope
      if at >= first.0 && at <= last.0 {
        continue
      }
      let p = through + way.scale(at)
      if (c.1 - c.0).cross(p - c.0).dot(n) < 0.0 ||
        (c.2 - c.1).cross(p - c.1).dot(n) < 0.0 ||
        (c.0 - c.2).cross(p - c.2).dot(n) < 0.0 {
        continue
      }
      let lean = slope / n.length()
      if at < first.0 {
        first = (at, -lean)
      }
      if at > last.0 {
        last = (at, lean)
      }
    }
    for seen in [first.1, last.1] {
      if seen > 0.1 {
        out += 1
      } else if seen < -0.1 {
        inward += 1
      }
    }
  }
  (out, inward)
}

///|
/// Refuse closed pieces that may be inside one another.
fn apart(
  pieces : Array[Array[@nurbs.NurbsSurface]],
) -> Unit raise @forms.FormError {
  let boxes = pieces.map(patches => {
    let low = Array::make(3, @double.infinity)
    let high = Array::make(3, @double.neg_infinity)
    for patch in patches {
      for h in patch.homogeneous() {
        if h.project() is Some(p) {
          for k, x in [p.x, p.y, p.z] {
            low[k] = @cmp.minimum(low[k], x)
            high[k] = @cmp.maximum(high[k], x)
          }
        }
      }
    }
    (low, high)
  })
  for i, a in boxes {
    for j in 0..<i {
      let b = boxes[j]
      if (0).until(3).all(k => a.0[k] <= b.1[k] && b.0[k] <= a.1[k]) {
        no(
          "a Form in closed pieces beside or inside one another isn't built here yet",
        )
      }
    }
  }
}

///|
/// The point of a side's curve at `t` of the way.
fn point_on(curve : @brep.Curve, t : Double) -> @values.Vec3? {
  let (knots, points) : (Array[Double], Array[@geom.HPoint]) = match curve {
    Spline(knots~, points~) =>
      (
        knots,
        points.map(p => ({ x: p.x, y: p.y, z: p.z, w: 1, } : @geom.HPoint)),
      )
    RationalSpline(knots~, homogeneous~) => (knots, homogeneous)
    _ => return None
  }
  let space = @nurbs.Space::new(knots.length() - points.length() - 1, knots) catch {
    _ => return None
  }
  let (a, b) = space.domain()
  let at = space.eval(points, a + (b - a) * t, 0) catch { _ => return None }
  at.project()
}

///|
/// The trim that a side has along `curve`, which another patch has there; `None` when the two run
/// apart.
fn on_curve(
  trim : @brep.Curve2,
  own : @brep.Curve,
  curve : @brep.Curve,
  same : Bool,
) -> @brep.Curve2? {
  if !(own == curve && same) {
    for i in 0..<=8 {
      let t = i.to_double() / 8.0
      guard point_on(own, t) is Some(p) &&
        point_on(curve, if same { t } else { 1.0 - t }) is Some(q) else {
        return None
      }
      if !(p.dist(q) <= SEAM) {
        return None
      }
    }
  }
  match trim {
    Spline(knots~, points=[a, b]) if !same =>
      Some(Spline(knots~, points=[b, a]))
    _ => Some(trim)
  }
}

///|
fn plane_axes(
  surface : @brep.Surface,
) -> (@values.Vec3, @values.Vec3, @values.Vec3)? {
  match surface {
    Plane(origin~, u_axis~, v_axis~) => Some((origin, u_axis, v_axis))
    _ => None
  }
}
