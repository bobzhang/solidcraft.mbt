// `solidcore-tess/src/mesher/cutgrid.rs`: a trimmed face as an iso-line T-mesh: full-length
// grid lines from the size rules plus the face's motorcycle traces (which run only as far as
// they reach), whose rectangles that lie well inside the face are meshed directly. The band
// between those rectangles (a staircase) and the face's boundary nodes is triangulated with
// both kept as constraints and no point added. The boundary stays exactly the shared edge
// nodes, so the face meets its neighbours exactly, and only the band next to the boundary is
// irregular (cut-cell meshing). `segment_meets_box` is `cad-geom/src/label_place.rs`'s.

///|
/// A cell is kept when the boundary stays at least this fraction of its smaller side
/// away from it (in the metric): closer, the band triangle between them would be a sliver.
const CELL_CLEARANCE : Double = 0.35

///|
/// Two lines closer than this fraction of a grid cell would leave a strip of slivers
/// between them: a grid line that close to a trace moves onto the trace, and a trace that
/// close to an earlier one joins it.
const LINE_SNAP : Double = 0.25

///|
/// The least normal double.
const LEAST_NORMAL : Double = 2.2250738585072014e-308

///|
/// One direction's lines: positions (increasing) and whether each runs the whole face.
priv struct GridLines {
  at : Array[Double]
  full : Array[Bool]
}

///|
/// How many of the increasing `xs` are below `x`.
fn count_below(xs : Array[Double], x : Double) -> Int32 {
  let mut lo = 0
  let mut hi = xs.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    if xs[mid] < x {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  lo
}

///|
/// The full lines `grid` plus the traces' lines in this direction (see `LINE_SNAP`; the
/// first and last grid lines, the face's parameter box, never move). The lines and, per
/// trace (in order), its line's index.
fn grid_lines(
  grid : Array[Double],
  traces : Array[Double],
) -> (GridLines, Array[Int32]) {
  let at = grid.copy()
  let full = Array::make(at.length(), true)
  let place = []
  let last = grid.length() - 1
  for c in traces {
    // The full-grid cell around c, and every line inside it.
    let k = count_below(grid, c)
    let lo = grid[(k - 1).max(0)]
    let hi = grid[k.min(last)]
    let w = (hi - lo).fmax(LEAST_NORMAL)
    let mut near = -1
    for i, x in at {
      if (x - c).abs() < LINE_SNAP * w &&
        (near < 0 || total_cmp((x - c).abs(), (at[near] - c).abs()) < 0) {
        near = i
      }
    }
    if near < 0 {
      at.push(c)
      full.push(false)
      place.push(at.length() - 1)
    } else {
      // An earlier trace, or a box edge: join it. An inner grid line moves onto the
      // trace.
      if full[near] && near != 0 && near != last {
        at[near] = c
      }
      place.push(near)
    }
  }
  // Sort, carrying the trace indices along.
  let order = Array::makei(at.length(), i => i)
  stable_sort(order, (a, b) => total_cmp(at[a], at[b]))
  let rank = Array::make(at.length(), 0)
  for r, i in order {
    rank[i] = r
  }
  (
    { at: order.map(i => at[i]), full: order.map(i => full[i]), },
    place.map(i => rank[i]),
  )
}

///|
/// The rectangles of a T-mesh over fine cells: per cell its rectangle, and per
/// rectangle its corners as grid indices (i0, j0, i1, j1).
priv struct Rects {
  of : Array[Int32]
  boxes : Array[(Int32, Int32, Int32, Int32)]
}

///|
/// The rectangles of `cu` × `cv` fine cells, joined across sides that are no line.
/// `None` if a face of the T-mesh is not a rectangle.
fn rectangles(
  cu : Int32,
  cv : Int32,
  vert : Array[Bool],
  horiz : Array[Bool],
) -> Rects? {
  let nu = cu + 1
  let of = Array::make(cu * cv, -1)
  let boxes = []
  for j0 in 0..<cv {
    for i0 in 0..<cu {
      if of[j0 * cu + i0] >= 0 {
        continue
      }
      // Grow right while no line separates, then up while the whole row is open.
      let mut i1 = i0 + 1
      while i1 < cu && !vert[j0 * nu + i1] {
        i1 += 1
      }
      let mut j1 = j0 + 1
      let open = (j : Int32) => {
        for i in i0..<i1 {
          if horiz[j * cu + i] {
            return false
          }
        }
        true
      }
      while j1 < cv && open(j1) {
        j1 += 1
      }
      for j in j0..<j1 {
        for i in i0..<i1 {
          if of[j * cu + i] >= 0 {
            return None
          }
          of[j * cu + i] = boxes.length()
        }
      }
      boxes.push((i0, j0, i1, j1))
    }
  }
  // A rectangle: no line inside it, and lines all round it.
  for b in boxes {
    let (i0, j0, i1, j1) = b
    for j in j0..<j1 {
      for i in (i0 + 1)..<i1 {
        if vert[j * nu + i] {
          return None
        }
      }
      if (i0 > 0 && !vert[j * nu + i0]) || (i1 < cu && !vert[j * nu + i1]) {
        return None
      }
    }
    for i in i0..<i1 {
      for j in (j0 + 1)..<j1 {
        if horiz[j * cu + i] {
          return None
        }
      }
      if (j0 > 0 && !horiz[j0 * cu + i]) || (j1 < cv && !horiz[j1 * cu + i]) {
        return None
      }
    }
  }
  Some({ of, boxes, })
}

///|
/// Whether the segment `a`-`b` meets the closed box `lo`-`hi` (Liang-Barsky clipping).
fn segment_meets_box(
  a : @values.Vec2,
  b : @values.Vec2,
  lo : @values.Vec2,
  hi : @values.Vec2,
) -> Bool {
  let mut t0 = 0.0
  let mut t1 = 1.0
  let clip = (p : Double, q : Double) => {
    if p == 0.0 {
      return !(q < 0.0)
    }
    let r = q / p
    if p < 0.0 {
      t0 = t0.fmax(r)
    } else {
      t1 = t1.fmin(r)
    }
    !(t0 > t1)
  }
  let dx = b.x - a.x
  let dy = b.y - a.y
  clip(-dx, a.x - lo.x) &&
  clip(dx, hi.x - a.x) &&
  clip(-dy, a.y - lo.y) &&
  clip(dy, hi.y - a.y)
}

///|
/// Per rectangle: kept when every fine cell in it is inside the region and clear of the
/// boundary (see `CELL_CLEARANCE`). `gx`, `gy`: the lines in the metric; `segs`: the
/// boundary.
fn clear_cells(
  gx : Array[Double],
  gy : Array[Double],
  segs : Array[(@values.Vec2, @values.Vec2)],
  rects : Rects,
) -> Array[Bool] {
  let cu = gx.length() - 1
  let cv = gy.length() - 1
  // The clearance of the rectangle a cell belongs to, not of the (possibly thin) cell.
  let pads = rects.boxes.map(b => {
    CELL_CLEARANCE * (gx[b.2] - gx[b.0]).fmin(gy[b.3] - gy[b.1])
  })
  let maxpad = pads.fold(init=0.0, (m, x) => m.fmax(x))
  // Cells the boundary comes near: each segment marks the cells whose padded box it
  // touches.
  let near = Array::make(cu * cv, false)
  let span = (g : Array[Double], lo : Double, hi : Double) => {
    let a = (count_below(g, lo - maxpad) - 1).max(0)
    let mut b = count_below(g, hi + maxpad)
    while b < g.length() && g[b] <= hi + maxpad {
      b += 1
    }
    (a, (b + 1).min(g.length() - 1))
  }
  for s in segs {
    let (a, b) = s
    let (i0, i1) = span(gx, a.x.fmin(b.x), a.x.fmax(b.x))
    let (j0, j1) = span(gy, a.y.fmin(b.y), a.y.fmax(b.y))
    for j in j0..<j1 {
      for i in i0..<i1 {
        let pad = pads[rects.of[j * cu + i]]
        if segment_meets_box(a, b, { x: gx[i] - pad, y: gy[j] - pad, }, {
            x: gx[i + 1] + pad,
            y: gy[j + 1] + pad,
          }) {
          near[j * cu + i] = true
        }
      }
    }
  }
  // The other cells are wholly inside or wholly outside: even-odd along each row's
  // middle.
  let keep = Array::make(rects.boxes.length(), true)
  for j in 0..<cv {
    let ym = 0.5 * (gy[j] + gy[j + 1])
    let cross = []
    for s in segs {
      let (a, b) = s
      if (a.y > ym) != (b.y > ym) {
        cross.push(a.x + (ym - a.y) / (b.y - a.y) * (b.x - a.x))
      }
    }
    cross.sort_by((x, y) => total_cmp(x, y))
    for i in 0..<cu {
      let k = j * cu + i
      let xm = 0.5 * (gx[i] + gx[i + 1])
      if near[k] || count_below(cross, xm) % 2 != 1 {
        keep[rects.of[k]] = false
      }
    }
  }
  keep
}

///|
/// Mesh the region bounded by `loops` (ranges of `boundary`, each closed; even-odd, so
/// inner loops are holes) with the full grid lines `us` × `vs` (increasing, spanning the
/// region's parameter box) and the motorcycle `traces`, measured in the metric `scale`.
/// Boundary vertices keep their indices; grid points follow. Triangles counter-clockwise in
/// (u, v). `None` when no cell is kept or the band cannot be triangulated (the face then goes
/// to Delaunay).
fn cut_grid(
  boundary : Array[@values.Vec2],
  loops : Array[(Int32, Int32)],
  us : Array[Double],
  vs : Array[Double],
  traces : Array[Trace],
  scale : @values.Vec2,
) -> (Array[@values.Vec2], Array[Triangle])? {
  if us.length() < 2 ||
    vs.length() < 2 ||
    !(scale.is_finite() && scale.x > 0.0 && scale.y > 0.0) {
    return None
  }
  // Traces on u = c (axis 0) are lines in u; on v = c, lines in v.
  let tu = traces.filter(t => t.axis == 0)
  let tv = traces.filter(t => t.axis == 1)
  // Room for the traces' lines among the grid's: the full lines are thinned (as the
  // face's grid is) until the cells fit.
  let mut us = us
  let mut vs = vs
  for _ in 0..<64 {
    let cells = (us.length() + tu.length() - 1).to_int64() *
      (vs.length() + tv.length() - 1).to_int64()
    if cells <= MAX_FACE_GRID.to_int64() ||
      (us.length() <= 2 && vs.length() <= 2) {
      break
    }
    let cap = (us.length().to_int64() * vs.length().to_int64() * 9L / 10L).to_int()
    let (a, b) = thin_grid(us, vs, cap)
    us = a
    vs = b
  }
  let (lu, pu) = grid_lines(us, tu.map(t => t.at))
  let (lv, pv) = grid_lines(vs, tv.map(t => t.at))
  let nu = lu.at.length()
  let nv = lv.at.length()
  let cu = nu - 1
  let cv = nv - 1
  if cu.to_int64() * cv.to_int64() > MAX_FACE_GRID.to_int64() {
    return None
  }
  // Which sides of the fine cells are lines: the vertical side at column i in row j, the
  // horizontal side at row j in column i. A trace covers a side it runs at least half
  // along.
  let covers = (t : Trace, a : Double, b : Double) => {
    t.to.fmin(b) - t.from.fmax(a) >= 0.5 * (b - a)
  }
  let vert = Array::make(nu * cv, false)
  let horiz = Array::make(nv * cu, false)
  for i in 0..<nu {
    for j in 0..<cv {
      vert[j * nu + i] = lu.full[i]
    }
  }
  for j in 0..<nv {
    for i in 0..<cu {
      horiz[j * cu + i] = lv.full[j]
    }
  }
  for n, t in tu {
    for j in 0..<cv {
      if covers(t, lv.at[j], lv.at[j + 1]) {
        vert[j * nu + pu[n]] = true
      }
    }
  }
  for n, t in tv {
    for i in 0..<cu {
      if covers(t, lu.at[i], lu.at[i + 1]) {
        horiz[pv[n] * cu + i] = true
      }
    }
  }
  // A T-mesh's faces are rectangles; anything else (a trace ending in the open after
  // snapping) falls back to every line running the whole face.
  let rects = match rectangles(cu, cv, vert, horiz) {
    Some(r) => r
    None => {
      vert.fill(true)
      horiz.fill(true)
      guard rectangles(cu, cv, vert, horiz) is Some(r) else { return None }
      r
    }
  }
  // In the metric, so clearances are lengths on the surface.
  let gx = lu.at.map(u => u * scale.x)
  let gy = lv.at.map(v => v * scale.y)
  let metric = (i : Int32) => @values.Vec2::{
    x: boundary[i].x * scale.x,
    y: boundary[i].y * scale.y,
  }
  let segs = loop_sides(loops).map(s => (metric(s.0), metric(s.1)))
  let keep = clear_cells(gx, gy, segs, rects)
  if !keep.contains(true) {
    return None
  }
  let kept = (i : Int32, j : Int32) => {
    i >= 0 && j >= 0 && i < cu && j < cv && keep[rects.of[j * cu + i]]
  }
  // Grid points on the kept rectangles' corners, numbered after the boundary.
  let used = Array::make(nu * nv, false)
  for r, b in rects.boxes {
    if keep[r] {
      used[b.1 * nu + b.0] = true
      used[b.1 * nu + b.2] = true
      used[b.3 * nu + b.2] = true
      used[b.3 * nu + b.0] = true
    }
  }
  let n = boundary.length()
  let id = Array::make(nu * nv, -1)
  let extra : Array[@values.Vec2] = []
  let node = (i : Int32, j : Int32) => {
    let slot = j * nu + i
    if id[slot] < 0 {
      id[slot] = n + extra.length()
      extra.push({ x: lu.at[i], y: lv.at[j], })
    }
    id[slot]
  }
  let tris : Array[Triangle] = []
  // The staircase: pieces of kept rectangles' sides with no kept rectangle across,
  // counter-clockwise around the kept region (so the band lies to their right).
  let stairs : Array[(Int32, Int32)] = []
  for r, b in rects.boxes {
    if !keep[r] {
      continue
    }
    let (i0, j0, i1, j1) = b
    // The perimeter counter-clockwise, each point with whether the cell across the side
    // that leaves it is kept.
    let poly = []
    let across = []
    let add = (i : Int32, j : Int32, ci : Int32, cj : Int32) => {
      if used[j * nu + i] {
        poly.push(node(i, j))
        across.push(kept(ci, cj))
      }
    }
    for i in i0..<i1 {
      add(i, j0, i, j0 - 1)
    }
    for j in j0..<j1 {
      add(i1, j, i1, j)
    }
    for i = i1; i > i0; i = i - 1 {
      add(i, j1, i - 1, j1)
    }
    for j = j1; j > j0; j = j - 1 {
      add(i0, j, i0 - 1, j - 1)
    }
    let m = poly.length()
    if m == 4 {
      tris.push((poly[0], poly[1], poly[2]))
      tris.push((poly[0], poly[2], poly[3]))
    } else {
      // Hanging nodes from neighbours: a fan from the rectangle's centre.
      let c = n + extra.length()
      extra.push({
        x: 0.5 * (lu.at[i0] + lu.at[i1]),
        y: 0.5 * (lv.at[j0] + lv.at[j1]),
      })
      for k in 0..<m {
        tris.push((c, poly[k], poly[(k + 1) % m]))
      }
    }
    for k in 0..<m {
      if !across[k] {
        stairs.push((poly[k], poly[(k + 1) % m]))
      }
    }
  }
  let all = boundary.copy()
  all.append(extra)
  guard band(all, loops, stairs, scale) is Some(rest) else { return None }
  tris.append(rest)
  // Every triangle counter-clockwise with some area: one that is not has folded.
  if tris.iter().any(t => !(twice_area(all, t) > 0.0)) {
    return None
  }
  Some((extra, tris))
}
