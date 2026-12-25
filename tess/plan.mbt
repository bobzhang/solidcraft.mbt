// `solidcore-tess/src/mesher/mod.rs` (`plan_or_fill`, `plan_face`, `closed_boundary`,
// `turned_sides`): one face's triangles for display. The layout that follows the surface's
// curvature where one fits, else a constrained Delaunay triangulation; then the chord tolerance
// over whatever came out.

///|
/// Most points sag refinement and shaping may add to one face.
const MAX_REFINE : Int32 = 20000

///|
/// The smallest angle (degrees) a flat face's triangles are shaped to.
const FLAT_MIN_ANGLE_DEG : Double = 15.0

///|
/// One face's triangles: its nodes' parameters and positions, the first `fixed` of
/// them its boundary's.
priv struct FacePlan {
  uv : Array[@values.Vec2]
  pos : Array[@values.Vec3]
  fixed : Int32
  triangles : Array[Triangle]
}

///|
/// A face's plan, or the boundary sides (by their end nodes) it asks to be halved
/// first.
priv enum Planned {
  Planned(FacePlan)
  Split(Array[(@values.Vec3, @values.Vec3)])
}

///|
/// Face `fi` triangulated within its boundary.
fn plan_face(
  named : String,
  s : EvalSurface,
  boundary : Boundary,
  rules : Rules,
  size : (Double, @values.Vec2),
  may_split : Bool,
  lenient~ : Bool = false,
) -> Planned raise TessError {
  let tol = rules.tol
  let (h, speed) = size
  let reach = boundary.reach
  let fail = (why : String) => TessError::Failed("\{named}: \{why}")
  let { uvs, fixed, ranges, seamed, } = match
    polygons_of(s, boundary.loops, rules, h, reach) {
    Ok(p) => p
    Err(why) => raise fail(why)
  }
  if uvs.length() < 3 {
    raise fail("degenerate boundary")
  }
  let bbox = ParamBox::of(uvs)
  let flat = s is Plane(_, _, _)
  let bare = flat && h == inf
  if bare &&
    ranges.length() == 1 &&
    uvs.length() <= 4 &&
    corners(uvs) is Some(tris) {
    return Planned({
      uv: uvs,
      pos: fixed,
      fixed: fixed.length(),
      triangles: tris,
    })
  }
  let layout = if bare || lenient {
    None
  } else {
    curved_layout(s, uvs, fixed, ranges, seamed, bbox, rules, h, speed)
  }
  let (extra, triangles) = match layout {
    Some(r) => r
    None =>
      match fill_delaunay(s, uvs, ranges, bbox, rules, h, speed, lenient~) {
        Some(r) => r
        None => raise fail("boundary crosses itself")
      }
  }
  if lenient {
    // (its boundary is followed but for the sides that cross; the original asks no more of it)
    if !fills(ranges, uvs, extra, triangles) {
      raise fail("no triangles cover it")
    }
  } else if !closed_boundary(ranges, fixed, uvs, triangles) {
    raise fail("triangulation does not follow the boundary")
  }
  // At a pole the boundary has two copies of one node: a triangle on both copies has
  // two corners at one point and no area (its other two sides are one segment both
  // ways).
  let same = (i : Int32, j : Int32) => {
    i != j && i < fixed.length() && j < fixed.length() && fixed[i] == fixed[j]
  }
  let mut triangles = triangles.filter(t => {
    !(same(t.0, t.1) || same(t.1, t.2) || same(t.2, t.0))
  })
  // A sliver below the tolerance whose boundary nodes are few points in space, each
  // twice: the outer loop fanned from its first node.
  if triangles.is_empty() {
    triangles = fan(ranges[0], uvs, same)
  }
  let all = uvs
  all.append(extra)
  if flat {
    let pos = all.mapi((i, q) => {
      if i < fixed.length() {
        fixed[i]
      } else {
        s.point(q).unwrap_or(@values.vec3_zero)
      }
    })
    return Planned({ uv: all, pos, fixed: fixed.length(), triangles, })
  }
  if may_split {
    let sides = turned_sides(s, fixed, all, triangles)
    if !sides.is_empty() {
      return Split(sides)
    }
  }
  // Whatever the layout, refine the curvature of the support while keeping the shared
  // boundary fixed.
  let poles = Poles::new(s, reach)
  let (pos, _, sides) = refine_curved(
    s,
    tol,
    poles,
    fixed,
    all,
    triangles,
    MAX_REFINE,
    ranges,
  )
  flip_curved(s, tol, poles, pos, all, triangles, sides)
  if may_split {
    let sides = turned_sides(s, fixed, all, triangles)
    if !sides.is_empty() {
      return Split(sides)
    }
  }
  Planned({ uv: all, pos, fixed: fixed.length(), triangles, })
}

///|
/// The Delaunay triangles of a triangle or of a quadrilateral with every corner turning
/// the same way, as most flat faces are. `None` for any other.
fn corners(uvs : Array[@values.Vec2]) -> Array[Triangle]? {
  let turn = (a : @values.Vec2, b : @values.Vec2, c : @values.Vec2) => {
    orient(a.x, a.y, b.x, b.y, c.x, c.y)
  }
  match uvs {
    [a, b, c] => {
      let t = turn(a, b, c)
      if t > 0.0 {
        Some([(0, 1, 2)])
      } else if t < 0.0 {
        Some([(0, 2, 1)])
      } else {
        None
      }
    }
    [a, b, c, d] =>
      if turn(a, b, c) > 0.0 &&
        turn(b, c, d) > 0.0 &&
        turn(c, d, a) > 0.0 &&
        turn(d, a, b) > 0.0 {
        if in_circle(a.x, a.y, b.x, b.y, c.x, c.y, d.x, d.y) > 0.0 {
          Some([(0, 1, 3), (1, 2, 3)])
        } else {
          Some([(0, 1, 2), (0, 2, 3)])
        }
      } else {
        None
      }
    _ => None
  }
}

///|
/// The constrained Delaunay triangulation of a face or patch: seeded on a lattice and
/// refined to the tolerance; a flat face with no size asked of it is its boundary nodes
/// alone, shaped.
fn fill_delaunay(
  s : EvalSurface,
  uvs : Array[@values.Vec2],
  ranges : Array[(Int32, Int32)],
  bbox : ParamBox,
  rules : Rules,
  h : Double,
  speed : @values.Vec2,
  lenient~ : Bool = false,
) -> Layout? {
  let flat = s is Plane(_, _, _)
  if flat && h == inf {
    return triangulate(uvs, ranges, {
      seeds: [],
      refine: None,
      shape: false,
      flat: Some({
        min_angle: FLAT_MIN_ANGLE_DEG,
        max_points: uvs.length(),
        min_area: smallest_area(rules.tol),
      }),
      lenient,
    })
  }
  let sag : Sag = {
    eval: q => {
      match s.derivs(q.x, q.y) {
        Some((p, su, sv)) => Some((p, su.cross(sv).normalized()))
        None => None
      }
    },
    tol: rules.tol,
    h,
    turn: rules.turn,
    scale: speed,
  }
  let step : @values.Vec2 = { x: h / speed.x, y: h / speed.y, }
  triangulate(uvs, ranges, {
    seeds: lattice(bbox, step, ranges.map(r => uvs[r.0:r.1]), speed),
    refine: Some((sag, MAX_REFINE)),
    shape: !flat,
    flat: None,
    lenient,
  })
}

///|
/// The layout that follows a face's curvature: a structured grid where the boundary runs
/// along the parameter box, a Coons blend where it has four corners, else four-sided patches
/// round its holes, else the iso-line grid cut along its motorcycle traces and trimmed by its
/// boundary. `None` for a face that takes none of them.
fn curved_layout(
  s : EvalSurface,
  uvs : Array[@values.Vec2],
  fixed : Array[@values.Vec3],
  ranges : Array[(Int32, Int32)],
  seamed : Bool,
  bbox : ParamBox,
  rules : Rules,
  h : Double,
  speed : @values.Vec2,
) -> Layout? {
  // The face's grid lines, divided only as far as a layout reads them.
  let division = Division::new(s, bbox, rules, h)
  let single = ranges.length() == 1 && !seamed
  let quad = if single { quad_of(uvs) } else { None }
  let cap = if quad is Some(_) { MAX_STRUCTURED_GRID } else { MAX_FACE_GRID }
  ignore(division.thin_to(uvs, cap))
  if quad is Some(quad) &&
    grid_layout(s, uvs, quad, division, bbox, rules, h) is Some(r) {
    return Some(r)
  }
  if single {
    let fine = (a : @values.Vec2, b : @values.Vec2) => {
      fine_between(s, rules, h, a, b)
    }
    if coons(uvs, fixed, speed, MAX_FACE_GRID, h, Some(fine)) is Some(r) {
      return Some(r)
    }
  }
  if seamed {
    return None
  }
  let region : FaceRegion = {
    s,
    uvs,
    fixed,
    ranges,
    rules,
    h,
    speed,
    division,
  }
  if s is Plane(_, _, _) {
    return if ranges.length() == 1 { plan_pieces(region) } else { None }
  }
  // A curved strip, straight and within a side across one parameter (its division there
  // has no line inside) and with no room for a point of its own (a thread's root band, which
  // runs out obliquely so it has no four corners), is its boundary nodes alone, refined where
  // the surface leaves them: patches and grid lines across it would only crowd it. A strip
  // curved across (a fillet narrower than a side) keeps the layouts that follow its
  // curvature, but not the patches: with no room for a point of its own a face is narrower
  // than a side everywhere, and the butterfly's square and wings cut lengthwise through it;
  // it takes the trimmed grid, else Delaunay.
  let step : @values.Vec2 = { x: h / speed.x, y: h / speed.y, }
  let room = has_room(bbox, step, ranges.map(r => uvs[r.0:r.1]), speed)
  if !room &&
    (division.along(0).length() <= 2 || division.along(1).length() <= 2) {
    return None
  }
  if room && plan_pieces(region) is Some(r) {
    return Some(r)
  }
  let traces = traces(uvs, ranges, speed, 0.25 * h)
  cut_grid(uvs, ranges, division.along(0), division.along(1), traces, speed)
}

///|
/// The structured layout of a face whose boundary is its parameter box: the added
/// points and the triangles.
fn grid_layout(
  s : EvalSurface,
  uvs : Array[@values.Vec2],
  quad : Quad,
  division : Division,
  bbox : ParamBox,
  rules : Rules,
  h : Double,
) -> Layout? {
  // Interior lines: the boundary's own where opposite sides agree (refined where the
  // surface turns more between them inside the face), else the division.
  let lines = (d : Int32) => {
    let range = bbox.range(d)
    let all = match quad.aligned_lines(uvs, d) {
      Some(aligned) => {
        let starts = [range.0]
        starts.append(aligned)
        starts.push(range.1)
        refine_lines(s, d, starts, bbox.range(1 - d), rules, h, MAX_LINES)
      }
      None => division.along(d)
    }
    all.filter(x => x > range.0 && x < range.1)
  }
  let lu = lines(0)
  let lv = lines(1)
  let strip = match (lu.is_empty(), lv.is_empty()) {
    (false, true) => quad.strip(uvs, 0)
    (true, false) => quad.strip(uvs, 1)
    _ => None
  }
  if strip is Some(t) {
    return Some(([], t))
  }
  match
    quad.structured(uvs, interior_lines(lu, bbox.u), interior_lines(lv, bbox.v)) {
    None =>
      quad.structured(
        uvs,
        interior_lines(division.along(0), bbox.u),
        interior_lines(division.along(1), bbox.v),
      )
    r => r
  }
}

///|
/// The triangles of a fan over the loop `range` of `uvs` from its first node, leaving
/// out each one with two corners on one node (`same`) or no area in (u, v), each
/// counter-clockwise.
fn fan(
  range : (Int32, Int32),
  uvs : Array[@values.Vec2],
  same : (Int32, Int32) -> Bool,
) -> Array[Triangle] {
  let out = []
  let a = range.0
  for i in (range.0 + 1)..<(range.1 - 1) {
    let area = twice_area(uvs, (a, i, i + 1))
    if same(a, i) ||
      same(i, i + 1) ||
      same(i + 1, a) ||
      area == 0.0 ||
      !area.is_finite() {
      continue
    }
    out.push(if area > 0.0 { (a, i, i + 1) } else { (a, i + 1, i) })
  }
  out
}

///|
/// The boundary sides under a triangle turned over against the surface: its facet
/// faces away from the surface's normal at its middle, by its winding in (u, v). A
/// triangle with fewer than two boundary nodes asks for none.
fn turned_sides(
  s : EvalSurface,
  fixed : Array[@values.Vec3],
  uv : Array[@values.Vec2],
  triangles : Array[Triangle],
) -> Array[(@values.Vec3, @values.Vec3)] {
  let nb = fixed.length()
  let sides : Array[(@values.Vec3, @values.Vec3)] = []
  let at = (i : Int32) => if i < nb { Some(fixed[i]) } else { s.point(uv[i]) }
  let one = (i : Int32) => if i < nb { 1 } else { 0 }
  for t in triangles {
    if one(t.0) + one(t.1) + one(t.2) < 2 {
      continue
    }
    let area = twice_area(uv, t)
    let middle = (uv[t.0] + uv[t.1] + uv[t.2]).scale(1.0 / 3.0)
    guard at(t.0) is Some(pa) &&
      at(t.1) is Some(pb) &&
      at(t.2) is Some(pc) &&
      s.derivs(middle.x, middle.y) is Some((_, su, sv)) else {
      continue
    }
    if (pb - pa).cross(pc - pa).dot(su.cross(sv)) * area >= 0.0 {
      continue
    }
    for side in [(t.0, t.1), (t.1, t.2), (t.2, t.0)] {
      if side.0 >= nb || side.1 >= nb {
        continue
      }
      let from = fixed[side.0]
      let to = fixed[side.1]
      if from != to &&
        !sides
        .iter()
        .any(x => (x.0 == from && x.1 == to) || (x.0 == to && x.1 == from)) {
        sides.push((from, to))
      }
    }
  }
  sides
}

///|
/// Whether the triangulation covers its boundary with nothing missing or doubled, so
/// it meets its neighbours exactly. Some boundary nodes are one vertex, a side ending
/// on any of them the same side: pole copies of one node (consecutive in a loop, at one
/// point), and nodes at the very same (u, v), which the triangulation takes as one
/// point. A seam's two uses are at one point in space but a period apart in (u, v), and
/// stay two.
fn closed_boundary(
  ranges : Array[(Int32, Int32)],
  fixed : Array[@values.Vec3],
  uvs : Array[@values.Vec2],
  triangles : Array[Triangle],
) -> Bool {
  let n = fixed.length()
  let one = Array::makei(n, i => i)
  let root = (i : Int32) => {
    let mut i = i
    while i < n && one[i] != i {
      i = one[i]
    }
    i
  }
  let join = (a : Int32, b : Int32) => {
    let ra = root(a)
    let rb = root(b)
    one[ra.max(rb)] = ra.min(rb)
  }
  let segment = (r : (Int32, Int32), k : Int32) => {
    (r.0 + k, r.0 + (k + 1) % (r.1 - r.0))
  }
  for r in ranges {
    for k in 0..<(r.1 - r.0) {
      let (a, b) = segment(r, k)
      if fixed[a] == fixed[b] {
        join(a, b)
      }
    }
  }
  // Nodes at one (u, v), found by sorting.
  let order = Array::makei(n, i => i)
  order.sort_by((i, j) => {
    let a = uvs[i]
    let b = uvs[j]
    if a.x < b.x {
      -1
    } else if a.x > b.x {
      1
    } else if a.y < b.y {
      -1
    } else if a.y > b.y {
      1
    } else {
      i.compare(j)
    }
  })
  for k in 1..<n {
    if uvs[order[k - 1]] == uvs[order[k]] {
      join(order[k - 1], order[k])
    }
  }
  for i in 0..<n {
    one[i] = root(i)
  }
  let name = (i : Int32) => if i < n { one[i] } else { i }
  // Every triangle side by its two ends, with how many triangles are on it.
  let sides : Array[Int64] = []
  for t in triangles {
    let a = name(t.0)
    let b = name(t.1)
    let c = name(t.2)
    // On two copies of one vertex, its other two sides are one side both ways: it
    // bounds nothing.
    if a == b || b == c || c == a {
      continue
    }
    sides.push(side_key(a, b))
    sides.push(side_key(b, c))
    sides.push(side_key(c, a))
  }
  sides.sort()
  // The boundary's sides the same way, each with the way it is run.
  let runs : Array[(Int64, Bool, Int32, Int32)] = []
  for r in ranges {
    for k in 0..<(r.1 - r.0) {
      let (a, b) = segment(r, k)
      let ra = one[a]
      let rb = one[b]
      if ra != rb {
        runs.push((side_key(ra, rb), ra < rb, a, b))
      }
    }
  }
  runs.sort_by((x, y) => x.0.compare(y.0))
  let outside = (key : Int64, a : Int32, b : Int32) => {
    let x = 0.5 * (uvs[a].x + uvs[b].x)
    let y = 0.5 * (uvs[a].y + uvs[b].y)
    let mut crossed = 0
    for r in runs {
      if r.0 == key {
        continue
      }
      let a = uvs[r.2]
      let b = uvs[r.3]
      if (a.y > y) != (b.y > y) &&
        x < a.x + (y - a.y) * (b.x - a.x) / (b.y - a.y) {
        crossed += 1
      }
    }
    x.is_finite() && y.is_finite() && crossed % 2 == 0
  }
  // Both lists walked together, in the order of their keys.
  let mut i = 0
  let mut j = 0
  while i < sides.length() || j < runs.length() {
    let key = if j >= runs.length() ||
      (i < sides.length() && sides[i] < runs[j].0) {
      sides[i]
    } else {
      runs[j].0
    }
    let mut on = 0
    while i < sides.length() && sides[i] == key {
      on += 1
      i += 1
    }
    let first = j
    let mut forward = 0
    let mut back = 0
    while j < runs.length() && runs[j].0 == key {
      if runs[j].1 {
        forward += 1
      } else {
        back += 1
      }
      j += 1
    }
    let ok = if j == first {
      on == 2
    } else if on == 0 {
      forward == back && outside(key, runs[first].2, runs[first].3)
    } else if forward + back == 1 {
      on == 1
    } else {
      forward == back && on == forward + back
    }
    if !ok {
      return false
    }
  }
  true
}

///|
/// Not in the original: whether the triangles of a lenient fill cover as much of (u, v) as the
/// loops enclose, but for a hundredth. With a side left out, what is inside may be told wrong.
fn fills(
  ranges : Array[(Int32, Int32)],
  uvs : Array[@values.Vec2],
  extra : Array[@values.Vec2],
  triangles : Array[Triangle],
) -> Bool {
  let mut whole = 0.0
  for i, r in ranges {
    let part = polygon_area2(uvs[r.0:r.1].to_owned()).abs()
    whole += if i == 0 { part } else { -part }
  }
  let all = [..uvs, ..extra]
  let made = triangles.fold(init=0.0, (sum, t) => sum + twice_area(all, t).abs())
  (made - whole).abs() <= 1.0e-2 * whole
}
