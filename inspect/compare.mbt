// Ported from crates/geom/src/compare.rs and crates/engine/src/cmd/compare.rs
// (`inspect.compare`): two versions of one part laid over each other, how far their surfaces are
// apart and where only one of them has material.

///|
/// How the two are compared.
pub(all) struct CompareRules {
  /// Surfaces closer than this agree.
  tolerance : Double
  /// The largest piece of a face looked at in one point; larger when that takes more than
  /// `points` of them.
  spacing : Double
  points : Int32
  /// The most places listed.
  regions : Int32
  /// Whether the places are measured on the two cuts.
  exact : Bool
}

///|
pub fn CompareRules::usual() -> CompareRules {
  { tolerance: 0.01, spacing: 0.5, points: 1000000, regions: 50, exact: true, }
}

///|
/// How far one surface is from the other.
pub struct Deviation {
  /// The most, and where.
  most : Double
  at : @values.Vec3
  mean : Double
  /// The area further away than the tolerance, and all of it.
  beyond : Double
  area : Double
  points : Int32
}

///|
/// How a place's volume is known.
pub enum MeasuredBy {
  /// On the pieces of the cut that lie there.
  Cut
  /// Along lines through the two meshes, as the cut could not be made.
  Lines
  /// Not at all, and why.
  Not(String)
}

///|
/// A place where only one of the two has material.
pub struct Differing {
  /// Whether it is the first that has it.
  in_first : Bool
  by : MeasuredBy
  /// Not a number when it isn't measured.
  volume : Double
  centre : @values.Vec3
  lo : @values.Vec3
  hi : @values.Vec3
  /// The area of each that is apart from the other here.
  areas : (Double, Double)
  most : Double
  at : @values.Vec3
  /// The faces that area is on, by number, with how much of it is on each.
  faces : (Array[(Int32, Double)], Array[(Int32, Double)])
}

///|
pub struct Compared {
  /// The first from the second, and the second from the first.
  from_first : Deviation
  from_second : Deviation
  /// What the two measure; none for one that encloses nothing.
  sizes : (@tess.Measures?, @tess.Measures?)
  /// The largest first.
  regions : Array[Differing]
  /// Places past the most that are listed.
  unlisted : Int32
  /// The spacing used.
  spacing : Double
  /// How much of each face was looked at.
  face_areas : (Map[Int32, Double], Map[Int32, Double])
  warnings : Array[String]
}

///|
/// A point of one surface that is apart from the other.
priv struct Off {
  p : @values.Vec3
  d : Double
  /// The area it stands for.
  w : Double
  face : Int32
  first : Bool
  mut in_first : Bool
}

///|
/// The most pieces of one triangle.
const MOST_PIECES : Int32 = 4194304

///|
/// The most lines through a place, and the most crossings looked for.
const MOST_LINES : Double = 40000.0

///|
const MOST_LINE_WORK : Double = 2.0e8

///|
fn gap(a : @values.Vec3, b : @values.Vec3) -> Double {
  (a - b).len()
}

///|
/// Call `look` with points of the triangle and the area each stands for. It is halved across its
/// longest side until no side is longer than `h`; the middle of a piece stands for it, its
/// corners for nothing.
fn Tri::pieces(
  self : Tri,
  h : Double,
  stack : Array[Tri],
  look : (@values.Vec3, Double) -> Unit,
) -> Unit {
  stack.clear()
  stack.push(self)
  let mut n = 0
  while stack.pop() is Some(t) {
    let { a, b, c, } = t
    let ab = gap(a, b)
    let bc = gap(b, c)
    let ca = gap(c, a)
    let l = ab.fmax(bc).fmax(ca)
    n += 1
    if !(l > h) || n + stack.length() >= MOST_PIECES {
      look(a, 0.0)
      look(b, 0.0)
      look(c, 0.0)
      look((a + b + c).scale(1.0 / 3.0), 0.5 * (b - a).cross(c - a).len())
    } else if ab >= bc && ab >= ca {
      let m = (a + b).scale(0.5)
      stack.push({ a, b: m, c, })
      stack.push({ a: m, b, c, })
    } else if bc >= ca {
      let m = (b + c).scale(0.5)
      stack.push({ a, b, c: m, })
      stack.push({ a, b: m, c, })
    } else {
      let m = (c + a).scale(0.5)
      stack.push({ a, b, c: m, })
      stack.push({ a: m, b, c, })
    }
  }
}

///|
/// The spacing, `want` or more, that takes about `most` points.
fn spacing_for(tris : Array[Tri], want : Double, most : Double) -> Double {
  let fewest = 1.5 * tris.length().to_double()
  let coarser = (h : Double, n : Double) => h * (n / most).sqrt() * 1.02
  let enough = (n : Double) => n <= most || n <= fewest * 1.001
  let mut h = want
  let mut over : Double? = None
  // By estimate first, then by the count, which can be a few times more.
  for _ in 0..<40 {
    let mut n = 0.0
    for t in tris {
      let l = gap(t.a, t.b).fmax(gap(t.b, t.c)).fmax(gap(t.c, t.a))
      n += if l > h {
        let area = 0.5 * (t.b - t.a).cross(t.c - t.a).len()
        1.5 *
        (4.0 * area / (h * h))
        .fmax(2.0 * l / h)
        .fmax(1.0)
        .fmin(MOST_PIECES.to_double())
      } else {
        1.5
      }
    }
    if enough(n) {
      break
    }
    over = Some(h)
    h = coarser(h, n)
  }
  let stack = []
  let count = (h : Double) => {
    let mut n = 0
    for t in tris {
      t.pieces(h, stack, (_, w) => if w > 0.0 { n += 1 })
    }
    1.5 * n.to_double()
  }
  let mut n = count(h)
  for _ in 0..<12 {
    if enough(n) {
      break
    }
    over = Some(h)
    h = coarser(h, n)
    n = count(h)
  }
  // The count falls in steps, so the last may have gone too far.
  if over is Some(lo) && n <= most {
    let mut lo = lo
    for _ in 0..<10 {
      let middle = (lo * h).sqrt()
      if count(middle) <= most {
        h = middle
      } else {
        lo = middle
      }
    }
  }
  h
}

///|
/// How far the surface of `mesh` is from the one in `other`, its points that are apart added to
/// `off`.
fn deviate(
  mesh : @tess.BodyMesh,
  other : Tree,
  h : Double,
  tolerance : Double,
  most : Double,
  first : Bool,
  off : Array[Off],
) -> (Deviation, Map[Int32, Double]) {
  let zero = @values.vec3(0.0, 0.0, 0.0)
  let mut far = 0.0
  let mut at = zero
  let mut sum = 0.0
  let mut area = 0.0
  let mut beyond = 0.0
  let mut points = 0
  let faces : Map[Int32, Double] = Map([])
  let stack = []
  let room = []
  let seen : Set[(Int64, Int64, Int64)] = Set([])
  for i, t in mesh.triangles {
    let a = mesh.positions[t.0]
    let b = mesh.positions[t.1]
    let c = mesh.positions[t.2]
    if !(a.is_finite() && b.is_finite() && c.is_finite()) {
      continue
    }
    if i % 1024 == 0 {
      seen.clear()
    }
    let face = mesh.face_of_triangle[i]
    let mut own = 0.0
    ({ a, b, c, } : Tri).pieces(h, stack, (p, w) => {
      if w == 0.0 {
        // A corner is one of several pieces'.
        let key = (
          p.x.reinterpret_as_int64(),
          p.y.reinterpret_as_int64(),
          p.z.reinterpret_as_int64(),
        )
        if seen.contains(key) {
          return
        }
        seen.insert(key)
      }
      let d = other.distance(p, most, room)
      points += 1
      own += w
      sum += w * d
      if d > far {
        far = d
        at = p
      }
      if d > tolerance {
        beyond += w
        off.push({ p, d, w, face, first, in_first: first, })
      }
    })
    area += own
    faces[face] = faces.get_or_default(face, 0.0) + own
  }
  let mean = if area > 0.0 { sum / area } else { 0.0 }
  ({ most: far, at, mean, beyond, area, points, }, faces)
}

///|
/// The points that belong together: of one side, in the same or neighbouring cells, or in groups
/// whose boxes overlap.
fn clusters(off : Array[Off], cell : Double) -> Array[Array[Int32]] {
  let cells : Map[(Bool, Int64, Int64, Int64), Int32] = Map([])
  let place = (x : Double) => (x / cell).floor().to_int64()
  let of = off.map(o => {
    let key = (o.in_first, place(o.p.x), place(o.p.y), place(o.p.z))
    let next = cells.length()
    cells.get_or_init(key, () => next)
  })
  let parent = Array::makei(cells.length(), i => i)
  for key, id in cells {
    let (side, x, y, z) = key
    for dx in -1L..<=1 {
      for dy in -1L..<=1 {
        for dz in -1L..<=1 {
          if cells.get((side, x + dx, y + dy, z + dz)) is Some(other) {
            @union_find.union(parent, id, other)
          }
        }
      }
    }
  }
  for _ in 0..<16 {
    let boxes : Map[Int32, (Bool, Box3)] = Map([])
    for i, o in off {
      let g = @union_find.find(parent, of[i])
      let box = match boxes.get(g) {
        Some((_, box)) => box
        None => no_box
      }
      boxes[g] = (o.in_first, box.join(o.p, o.p))
    }
    let list = []
    for g, b in boxes {
      list.push((g, b.0, b.1.grown(cell)))
    }
    list.sort_by((a, b) => {
      match a.2.lo.x.compare(b.2.lo.x) {
        0 => a.0.compare(b.0)
        c => c
      }
    })
    let mut joined = false
    for k, a in list {
      for b in list[k + 1:] {
        if b.2.lo.x > a.2.hi.x {
          break
        }
        if a.1 == b.1 &&
          @union_find.find(parent, a.0) != @union_find.find(parent, b.0) &&
          a.2.meets(b.2, 3) {
          @union_find.union(parent, a.0, b.0)
          joined = true
        }
      }
    }
    if !joined {
      break
    }
  }
  let groups : Map[Int32, Array[Int32]] = Map([])
  for i in 0..<off.length() {
    groups.get_or_init(@union_find.find(parent, of[i]), () => []).push(i)
  }
  groups.values().collect()
}

///|
/// The volume only one of the two has in the box, its middle and the box around it, along lines
/// across the box's shortest side. None when that would take too long.
fn volume_between(
  trees : (Tree, Tree),
  box : Box3,
  in_first : Bool,
) -> (Double, @values.Vec3, Box3)? {
  let size = box.hi - box.lo
  let k = if size.x <= size.y && size.x <= size.z {
    0
  } else if size.y <= size.z {
    1
  } else {
    2
  }
  let ku = (k + 1) % 3
  let kv = (k + 2) % 3
  let eu = part(size, ku)
  let ev = part(size, kv)
  let step = (eu * ev / MOST_LINES).sqrt()
  let count = (e : Double) => {
    if step > 0.0 && step.is_finite() {
      (e / step).ceil().fmax(1.0).fmin(MOST_LINES).to_int()
    } else {
      1
    }
  }
  let nu = count(eu)
  let nv = count(ev)
  let du = eu / nu.to_double()
  let dv = ev / nv.to_double()
  let (u0, v0) = (part(box.lo, ku), part(box.lo, kv))
  let (t0, t1) = (part(box.lo, k), part(box.hi, k))
  // Off the middle of their cells, so that few run through the edges of a mesh.
  let (shift_u, shift_v) = (0.51372, 0.52718)
  let line = (i : Int32, from : Double, step : Double, shift : Double) => {
    from + (i.to_double() + shift) * step
  }
  let span = (
    lo : Double,
    hi : Double,
    from : Double,
    step : Double,
    shift : Double,
    n : Int32,
  ) => {
    if !(step > 0.0) {
      return (0, 0)
    }
    let a = ((lo - from) / step - shift).ceil().fmax(0.0)
    let b = ((hi - from) / step - shift).floor().fmin((n - 1).to_double())
    if a <= b {
      (a.to_int(), b.to_int())
    } else {
      (0, -1)
    }
  }
  // Each line's crossings of the first and of the second.
  let hits : Array[(Array[(Double, Int32)], Array[(Double, Int32)])?] = Array::make(
    nu * nv,
    None,
  )
  let mut work = 0.0
  for m, tree in [trees.0, trees.1] {
    for t in tree.column(box, k) {
      let way = t.way(k)
      if way == 0 {
        continue
      }
      let own = t.box()
      let (i0, i1) = span(
        part(own.lo, ku),
        part(own.hi, ku),
        u0,
        du,
        shift_u,
        nu,
      )
      let (j0, j1) = span(
        part(own.lo, kv),
        part(own.hi, kv),
        v0,
        dv,
        shift_v,
        nv,
      )
      work += (i1 - i0 + 1).to_double() * (j1 - j0 + 1).to_double()
      if work > MOST_LINE_WORK {
        return None
      }
      for i in i0..<=i1 {
        for j in j0..<=j1 {
          if t.crossed(k, line(i, u0, du, shift_u), line(j, v0, dv, shift_v))
            is Some(at) {
            let own = match hits[i * nv + j] {
              Some(own) => own
              None => {
                let own = ([], [])
                hits[i * nv + j] = Some(own)
                own
              }
            }
            (if m == 0 { own.0 } else { own.1 }).push((at, way))
          }
        }
      }
    }
  }
  let mut length = 0.0
  let mut moment = @values.vec3(0.0, 0.0, 0.0)
  let mut found = no_box
  for n, own in hits {
    guard own is Some((a, b)) else { continue }
    let all = [
      ..crossings(a).map(h => (h.0, h.1, true)),
      ..crossings(b).map(h => (h.0, h.1, false)),
    ]
    all.sort_by((x, y) => x.0.compare(y.0))
    let mut in_a = 0
    let mut in_b = 0
    let mut from = -1.0 / 0.0
    let pieces = []
    for hit in all {
      let (at, way, of_a) = hit
      let wanted = if in_first {
        in_a > 0 && in_b <= 0
      } else {
        in_b > 0 && in_a <= 0
      }
      if wanted {
        let s0 = from.fmax(t0)
        let s1 = at.fmin(t1)
        if s1 - s0 > 1.0e-9 * (1.0 + s1.abs()) {
          pieces.push((s0, s1))
        }
      }
      if of_a {
        in_a += way
      } else {
        in_b += way
      }
      from = at
    }
    // One that leaves a mesh more often than it enters ran through a gap.
    if in_a != 0 || in_b != 0 {
      continue
    }
    let u = line(n / nv, u0, du, shift_u)
    let v = line(n % nv, v0, dv, shift_v)
    for piece in pieces {
      let (s0, s1) = piece
      length += s1 - s0
      moment = moment + from_parts(k, u, v, 0.5 * (s0 + s1)).scale(s1 - s0)
      let lo = from_parts(k, u - 0.5 * du, v - 0.5 * dv, s0)
      let hi = from_parts(k, u + 0.5 * du, v + 0.5 * dv, s1)
      found = found.join(lo, lo).join(hi, hi)
    }
  }
  if length > 0.0 {
    Some((length * du * dv, moment.scale(1.0 / length), found))
  } else {
    None
  }
}

///|
/// What the group of points says of its place.
priv struct Place {
  in_first : Bool
  mut area : (Double, Double)
  mut box : Box3
  mut most : Double
  mut at : @values.Vec3
  faces : (Map[Int32, Double], Map[Int32, Double])
  mut weight : Double
}

///|
/// Lay the second body over the first.
pub fn compare(
  a : @brep.Brep,
  b : @brep.Brep,
  rules~ : CompareRules = CompareRules::usual(),
) -> Compared raise Refused {
  let within = (x : Double, lo : Double, hi : Double) => x >= lo && x <= hi
  guard within(rules.tolerance, 0.001, 10.0) &&
    within(rules.spacing, 0.01, 1000.0) &&
    rules.points >= 10000 &&
    rules.points <= 50000000 &&
    rules.regions >= 1 &&
    rules.regions <= 1000 else {
    raise Refused("a tolerance, a spacing or a count is out of its range")
  }
  // Fine enough that two meshes of one surface agree well within the tolerance.
  let spec : @tess.Spec = Tolerance({
    chord: rules.tolerance / 4.0,
    angle: None,
  })
  let meshed = (body : @brep.Brep) => {
    let mesh = @tess.tessellate(body, spec) catch {
      e => raise Refused(e.message())
    }
    if mesh.triangles.is_empty() {
      raise Refused("a body has no surface")
    }
    mesh
  }
  let mesh_a = meshed(a)
  let mesh_b = meshed(b)
  let tree_a = Tree::of(mesh_a)
  let tree_b = Tree::of(mesh_b)
  let points = rules.points.to_double()
  let h = spacing_for(tree_a.tris, rules.spacing, points).fmax(
    spacing_for(tree_b.tris, rules.spacing, points),
  )
  let around = tree_a.branches[0].box.join(
    tree_b.branches[0].box.lo,
    tree_b.branches[0].box.hi,
  )
  let most = gap(around.lo, around.hi).fmax(1.0)
  let off : Array[Off] = []
  let (from_first, faces_a) = deviate(
    mesh_a,
    tree_b,
    h,
    rules.tolerance,
    most,
    true,
    off,
  )
  let (from_second, faces_b) = deviate(
    mesh_b,
    tree_a,
    h,
    rules.tolerance,
    most,
    false,
    off,
  )
  // Outside the other, a surface bounds material its own body has; inside, the other's.
  for o in off {
    let inside = (if o.first { tree_b } else { tree_a }).holds(o.p)
    o.in_first = o.first != inside
  }
  let cell = h.fmax(3.0 * rules.tolerance)
  let places = clusters(off, cell).map(group => {
    let first = off[group[0]]
    let place : Place = {
      in_first: first.in_first,
      area: (0.0, 0.0),
      box: no_box,
      most: 0.0,
      at: first.p,
      faces: (Map([]), Map([])),
      weight: 0.0,
    }
    for i in group {
      let o = off[i]
      let faces = if o.first {
        place.area = (place.area.0 + o.w, place.area.1)
        place.faces.0
      } else {
        place.area = (place.area.0, place.area.1 + o.w)
        place.faces.1
      }
      faces[o.face] = faces.get_or_default(o.face, 0.0) + o.w
      place.box = place.box.join(o.p, o.p)
      place.weight += o.w * o.d
      if o.d > place.most {
        place.most = o.d
        place.at = o.p
      }
    }
    place
  })
  places.sort_by((x, y) => {
    match y.weight.compare(x.weight) {
      0 => y.most.compare(x.most)
      c => c
    }
  })
  let unlisted = Int32::max(0, places.length() - rules.regions)
  places.truncate(rules.regions)
  let size = (body : @brep.Brep) => {
    match (@tess.measure(body) catch { _ => return None }) {
      m if m.volume.is_finite() && m.volume > 0.0 => Some(m)
      _ => None
    }
  }
  let sizes = (size(a), size(b))
  let warnings = []
  let regions = with_volumes(
    (a, b),
    (tree_a, tree_b),
    places,
    cell,
    if !rules.exact {
      Some("the volumes were not asked for")
    } else if sizes.0 is None || sizes.1 is None {
      let why = "a body encloses no volume, so the volumes are not measured"
      if !places.is_empty() {
        warnings.push(why)
      }
      Some(why)
    } else {
      None
    },
    warnings,
  )
  {
    from_first,
    from_second,
    sizes,
    regions,
    unlisted,
    spacing: h,
    face_areas: (faces_a, faces_b),
    warnings,
  }
}

///|
/// The places with their volumes: those of the pieces of the first less the second and of the
/// second less the first, each piece given to the place that holds most of it.
fn with_volumes(
  bodies : (@brep.Brep, @brep.Brep),
  trees : (Tree, Tree),
  places : Array[Place],
  cell : Double,
  unasked : String?,
  warnings : Array[String],
) -> Array[Differing] {
  let sums : Array[(Double, @values.Vec3, Box3)?] = Array::make(
    places.length(),
    None,
  )
  let failed : Array[(Bool, String)] = []
  if unasked is None {
    for in_first in [true, false] {
      if !places.iter().any(p => p.in_first == in_first) {
        continue
      }
      let (from, less) = if in_first { bodies } else { (bodies.1, bodies.0) }
      let pieces = cut_pieces(from, less) catch {
        Refused(why) => {
          failed.push((in_first, why))
          continue
        }
      }
      for piece in pieces {
        let mut best = 0.0
        let mut to = -1
        for i, place in places {
          if place.in_first == in_first {
            let by = box_overlap(piece.2, place.box, cell)
            if by > best {
              best = by
              to = i
            }
          }
        }
        if to >= 0 {
          let (volume, centre, box) = piece
          sums[to] = Some(
            match sums[to] {
              Some((v, m, b)) =>
                (v + volume, m + centre.scale(volume), b.join(box.lo, box.hi))
              None => (volume, centre.scale(volume), box)
            },
          )
        }
      }
    }
  }
  let mut empty = 0
  let out = places.mapi((i, place) => {
    let sorted = (faces : Map[Int32, Double]) => {
      let list = faces.iter().collect()
      list.sort_by((a, b) => a.0.compare(b.0))
      list
    }
    let found = (
      by : MeasuredBy,
      volume : Double,
      centre : @values.Vec3,
      box : Box3,
    ) => {
      let region : Differing = {
        in_first: place.in_first,
        by,
        volume,
        centre,
        lo: box.lo,
        hi: box.hi,
        areas: place.area,
        most: place.most,
        at: place.at,
        faces: (sorted(place.faces.0), sorted(place.faces.1)),
      }
      region
    }
    let unknown = (why : String) => {
      let middle = (place.box.lo + place.box.hi).scale(0.5)
      found(Not(why), 0.0 / 0.0, middle, place.box)
    }
    if sums[i] is Some((v, m, box)) {
      return found(Cut, v, m.scale(1.0 / v), box)
    }
    if unasked is Some(why) {
      return unknown(why)
    }
    match failed.iter().find_first(f => f.0 == place.in_first) {
      Some((_, why)) =>
        match volume_between(trees, place.box.grown(cell), place.in_first) {
          Some((v, centre, box)) => found(Lines, v, centre, box)
          None => unknown(why)
        }
      None => {
        empty += 1
        unknown("no piece of the cut lies there")
      }
    }
  })
  for f in failed {
    let (from, less) = if f.0 {
      ("first", "second")
    } else {
      ("second", "first")
    }
    warnings.push(
      "the \{from} less the \{less} could not be cut (\{f.1}), so those volumes are estimated",
    )
  }
  if empty > 0 {
    warnings.push(
      "in \{empty} of the places lies no piece of the cut, so their volumes are not measured",
    )
  }
  // The largest first, those not measured last, by area.
  out.sort_by((x, y) => {
    match (x.by is Not(_), y.by is Not(_)) {
      (false, false) => y.volume.compare(x.volume)
      (false, true) => -1
      (true, false) => 1
      _ => (y.areas.0 + y.areas.1).compare(x.areas.0 + x.areas.1)
    }
  })
  out
}

///|
/// What is left of `from`, each piece with its volume, its middle and the box around it.
fn cut_pieces(
  from : @brep.Brep,
  less : @brep.Brep,
) -> Array[(Double, @values.Vec3, Box3)] raise Refused {
  let rest = @boolean.boolean(from, less, Difference).body catch {
      e => raise Refused(e.message())
    }
  guard rest is Some(rest) else { return [] }
  let pieces = @boolean.lumps(rest) catch { e => raise Refused(e.message()) }
  let out = []
  for piece in pieces {
    let m = @tess.measure(piece.brep) catch { e => raise Refused(e.message()) }
    if m.volume.is_finite() && m.centre.is_finite() && m.volume > 0.0 {
      out.push((m.volume, m.centre, ({ lo: m.min, hi: m.max, } : Box3)))
    }
  }
  out
}

///|
/// The volume the two boxes share, each grown by `by`.
fn box_overlap(a : Box3, b : Box3, by : Double) -> Double {
  let a = a.grown(by)
  let b = b.grown(by)
  let mut volume = 1.0
  for k in 0..<3 {
    let d = part(a.hi, k).fmin(part(b.hi, k)) -
      part(a.lo, k).fmax(part(b.lo, k))
    if !(d > 0.0) {
      return 0.0
    }
    volume *= d
  }
  volume
}

///|
/// The faces to colour for a place, those of the first and those of the second: the ones apart
/// from the other body over half their area or more, else the one that is so the most.
pub fn Compared::faces_to_show(
  self : Compared,
  region : Differing,
) -> (Array[Int32], Array[Int32]) {
  let shares = []
  for first in [true, false] {
    let (own, whole) = if first {
      (region.faces.0, self.face_areas.0)
    } else {
      (region.faces.1, self.face_areas.1)
    }
    for f in own {
      let all = whole.get_or_default(f.0, 0.0)
      shares.push((first, f.0, if all > 0.0 { f.1 / all } else { 0.0 }))
    }
  }
  let mut show = shares.filter(s => s.2 >= 0.5)
  if show.is_empty() {
    let mut best : (Bool, Int32, Double)? = None
    for s in shares {
      if best is None || (best is Some(b) && s.2 >= b.2) {
        best = Some(s)
      }
    }
    show = match best {
      Some(s) => [s]
      None => []
    }
  }
  (show.filter(s => s.0).map(s => s.1), show.filter(s => !s.0).map(s => s.1))
}

///|
/// What it comes to, in a sentence.
pub fn Compared::verdict(
  self : Compared,
  names : (String, String),
  tolerance : Double,
) -> String {
  let round = (x : Double, by : Double) => (x * by).round() / by
  if self.regions.is_empty() {
    let most = self.from_first.most.fmax(self.from_second.most)
    return "The same within \{tolerance} mm: the most they are apart is \{round(most, 1.0e4)} mm."
  }
  let only = (first : Bool, name : String) => {
    let own = self.regions.filter(r => r.in_first == first)
    if own.is_empty() {
      return None
    }
    let places = if own.length() == 1 {
      "1 place"
    } else {
      "\{own.length()} places"
    }
    let volume = if own.any(r => r.by is Not(_)) {
      "volume not measured"
    } else {
      let sum = own.iter().fold(init=0.0, (sum, r) => sum + r.volume)
      let about = if own.any(r => r.by is Lines) { "about " } else { "" }
      "\{about}\{round(sum, 1.0e3)} mm³"
    }
    Some("only `\{name}` has material in \{places} (\{volume})")
  }
  let told = [only(true, names.0), only(false, names.1)].filter_map(x => x)
  let more = if self.unlisted > 0 {
    "; \{self.unlisted} more places are not listed"
  } else {
    ""
  }
  "They differ by more than \{tolerance} mm: \{told.join(", and ")}\{more}."
}
