// `solidcore-tess/src/mesher/grid.rs`: structured meshing of a face whose boundary runs along
// its parameter box: a grid of interior lines, spaced by the surface's own curvature, joined to
// the shared edge nodes on each side by a zipped strip.

///|
/// Most grid points of a trimmed or Coons face.
const MAX_FACE_GRID : Int32 = 150000

///|
/// Most grid points of a structured four-sided face.
const MAX_STRUCTURED_GRID : Int32 = 750000

///|
/// Keep at most `cap` grid points (`us` × `vs`) by taking evenly spaced lines in
/// both directions, the ends kept.
fn thin_grid(
  us : Array[Double],
  vs : Array[Double],
  cap : Int32,
) -> (Array[Double], Array[Double]) {
  let total = us.length().to_int64() * vs.length().to_int64()
  if total <= cap.to_int64() {
    return (us, vs)
  }
  let cap = cap.max(4)
  let f = (total.to_double() / cap.to_double()).sqrt()
  // At least the two ends in each direction (never more lines than there are).
  let keep = (len : Int32) => {
    (len.to_double() / f).floor().to_int().max(2).min(len)
  }
  let mut nu = keep(us.length())
  let mut nv = keep(vs.length())
  // Rounding can leave the product a little over: the longer direction gives up
  // the rest.
  while nu.to_int64() * nv.to_int64() > cap.to_int64() {
    if nu >= nv && nu > 2 {
      nu -= 1
    } else if nv > 2 {
      nv -= 1
    } else {
      break
    }
  }
  let pick = (d : Array[Double], n : Int32) => {
    if d.length() > n && n >= 2 {
      let last = (d.length() - 1).to_int64()
      Array::makei(n, i => {
        d[(i.to_int64() * last / (n - 1).to_int64()).to_int()]
      })
    } else {
      d
    }
  }
  (pick(us, nu), pick(vs, nv))
}

///|
/// A triangle by the numbers of its corners.
type Triangle = (Int32, Int32, Int32)

///|
/// Twice the signed area of a triangle in (u, v).
fn twice_area(uv : Array[@values.Vec2], t : Triangle) -> Double {
  let a = uv[t.0]
  let b = uv[t.1]
  let c = uv[t.2]
  (b.x - a.x) * (c.y - a.y) - (c.x - a.x) * (b.y - a.y)
}

///|
/// A face's boundary split into its four sides, bottom (v least), right (u
/// greatest), top and left: for each the boundary vertices along it, by
/// increasing parameter, corners included.
priv struct Quad {
  sides : FixedArray[Array[Int32]]
  bbox : ParamBox
}

///|
/// The parameter that runs along side `k`.
fn side_along(k : Int32) -> Int32 {
  k % 2
}

///|
/// The boundary as four sides on its parameter box, when it is one: every node on
/// the box, exactly four corner nodes, and the chains between consecutive corners
/// each on one side.
fn quad_of(boundary : Array[@values.Vec2]) -> Quad? {
  let n = boundary.length()
  if n < 4 {
    return None
  }
  let bbox = ParamBox::of(boundary)
  let ext_u = bbox.u.1 - bbox.u.0
  let ext_v = bbox.v.1 - bbox.v.0
  if !(ext_u > 0.0 && ext_v > 0.0 && ext_u.is_finite() && ext_v.is_finite()) {
    return None
  }
  let eps_u = ext_u * 1.0e-7
  let eps_v = ext_v * 1.0e-7
  let masks = boundary.map(p => {
    let mut m = 0
    if (p.y - bbox.v.0).abs() <= eps_v {
      m = m | 1
    }
    if (p.x - bbox.u.1).abs() <= eps_u {
      m = m | 2
    }
    if (p.y - bbox.v.1).abs() <= eps_v {
      m = m | 4
    }
    if (p.x - bbox.u.0).abs() <= eps_u {
      m = m | 8
    }
    m
  })
  if masks.contains(0) {
    return None
  }
  let corners = []
  for i, m in masks {
    if m.popcnt() == 2 {
      corners.push(i)
    }
  }
  if corners.length() != 4 {
    return None
  }
  let sides : FixedArray[Array[Int32]] = FixedArray::makei(4, _ => [])
  for k in 0..<4 {
    let c0 = corners[k]
    let len = (corners[(k + 1) % 4] + n - c0) % n
    let chain = Array::makei(len + 1, i => (c0 + i) % n)
    let common = chain.fold(init=0xF, (m, i) => m & masks[i])
    let mut side = -1
    for s in 0..<4 {
      if (common & (1 << s)) != 0 {
        side = s
        break
      }
    }
    if side < 0 || !sides[side].is_empty() {
      return None
    }
    let d = side_along(side)
    let coord = (i : Int32) => comp(boundary[i], d)
    if coord(chain[0]) > coord(chain[chain.length() - 1]) {
      chain.rev_in_place()
    }
    // The edge nodes must advance along the side.
    if chain.length() > 2 {
      for i in 0..<(chain.length() - 1) {
        if coord(chain[i]) >= coord(chain[i + 1]) {
          return None
        }
      }
    }
    sides[side] = chain
  }
  Some({ sides, bbox, })
}

///|
/// Lines along direction `d` taken from the boundary, when the two sides running
/// along `d` carry the same parameters: the grid then meets both sides node for
/// node. Interior values only.
fn Quad::aligned_lines(
  self : Quad,
  boundary : Array[@values.Vec2],
  d : Int32,
) -> Array[Double]? {
  let a = self.sides[d]
  let b = self.sides[d + 2]
  if a.length() != b.length() || a.length() < 3 {
    return None
  }
  let (lo, hi) = self.bbox.range(d)
  let eps = (hi - lo) * 1.0e-9
  let lines = []
  for k, i in a {
    let x = comp(boundary[i], d)
    let y = comp(boundary[b[k]], d)
    if (x - y).abs() > eps {
      return None
    }
    if x > lo + eps && x < hi - eps {
      lines.push(x)
    }
  }
  Some(lines)
}

///|
/// How far apart two nodes may lie along direction `d` and still stand at the
/// same parameter.
fn Quad::tie(self : Quad, d : Int32) -> Double {
  let (lo, hi) = self.bbox.range(d)
  (hi - lo) * 1.0e-9
}

///|
/// A face straight across direction `1 − d`: the two sides running along `d`
/// zipped straight to each other, when the other two sides are single segments.
/// Triangles counter-clockwise, or `None`.
fn Quad::strip(
  self : Quad,
  boundary : Array[@values.Vec2],
  d : Int32,
) -> Array[Triangle]? {
  // Sides along u are the bottom (low) and top (high); along v, right (high) and
  // left (low).
  let (low, high) = if d == 0 { (0, 2) } else { (3, 1) }
  if self.sides[1 - d].length() != 2 || self.sides[3 - d].length() != 2 {
    return None
  }
  let tris = []
  zip_chains(
    boundary,
    self.sides[low],
    self.sides[high],
    d,
    self.tie(d),
    d == 1,
    tris,
  )
  if tris.iter().all(t => twice_area(boundary, t) > 0.0) {
    Some(tris)
  } else {
    None
  }
}

///|
/// The interior lines of a structured face, strictly inside the box. Each
/// direction gets at least one line so every side has an inner chain to zip to.
fn interior_lines(
  lines : Array[Double],
  range : (Double, Double),
) -> Array[Double] {
  let (a, b) = range
  let inner = lines.filter(x => x > a && x < b)
  if inner.is_empty() {
    [0.5 * (a + b)]
  } else {
    inner
  }
}

///|
/// Triangulate a face whose boundary is four sides: boundary vertices come
/// first; the interior grid (`us` × `vs`, strictly inside the box) follows, row by
/// row. The interior parameters and the triangles (counter-clockwise), or `None`
/// if a strip would fold over.
fn Quad::structured(
  self : Quad,
  boundary : Array[@values.Vec2],
  us : Array[Double],
  vs : Array[Double],
) -> (Array[@values.Vec2], Array[Triangle])? {
  let nu = us.length()
  let nv = vs.length()
  if nu == 0 ||
    nv == 0 ||
    nu.to_int64() * nv.to_int64() > MAX_STRUCTURED_GRID.to_int64() {
    return None
  }
  let n = boundary.length()
  let g = (i : Int32, j : Int32) => n + j * nu + i
  let uv = boundary.copy()
  for v in vs {
    for u in us {
      uv.push({ x: u, y: v, })
    }
  }
  let tris = []
  for j in 0..<(nv - 1) {
    for i in 0..<(nu - 1) {
      let a = g(i, j)
      let b = g(i + 1, j)
      let c = g(i + 1, j + 1)
      let d = g(i, j + 1)
      tris.push((a, b, c))
      tris.push((a, c, d))
    }
  }
  for side in 0..<4 {
    let inner = match side {
      0 => Array::makei(nu, i => g(i, 0))
      1 => Array::makei(nv, j => g(nu - 1, j))
      2 => Array::makei(nu, i => g(i, nv - 1))
      _ => Array::makei(nv, j => g(0, j))
    }
    let d = side_along(side)
    // The strip lies inside the box from its side: below the top and right of the
    // left side its triangles come out clockwise.
    zip_chains(uv, self.sides[side], inner, d, self.tie(d), side >= 2, tris)
  }
  // Every triangle counter-clockwise: one that is not has folded over.
  if !tris.iter().all(t => twice_area(uv, t) > 0.0) {
    return None
  }
  Some((uv[n:].to_owned(), tris))
}

///|
/// Join a side's outer chain (edge nodes) to the inner chain (grid line), both
/// ordered along direction `d`: advance whichever chain's next node comes first
/// along the side. Nodes less than `eps` apart along the side stand at the same
/// parameter, and the outer chain advances first there.
fn zip_chains(
  uv : Array[@values.Vec2],
  outer : Array[Int32],
  inner : Array[Int32],
  d : Int32,
  eps : Double,
  flip : Bool,
  tris : Array[Triangle],
) -> Unit {
  let push = (a : Int32, b : Int32, c : Int32) => {
    tris.push(if flip { (a, c, b) } else { (a, b, c) })
  }
  let mut a = 0
  let mut b = 0
  while a + 1 < outer.length() || b + 1 < inner.length() {
    let advance_outer = if a + 1 >= outer.length() {
      false
    } else if b + 1 >= inner.length() {
      true
    } else {
      comp(uv[outer[a + 1]], d) <= comp(uv[inner[b + 1]], d) + eps
    }
    if advance_outer {
      push(outer[a], outer[a + 1], inner[b])
      a += 1
    } else {
      push(outer[a], inner[b + 1], inner[b])
      b += 1
    }
  }
}
