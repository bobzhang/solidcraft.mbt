// A sketched cell of a cell grid: one closed profile of lines and arcs, repeated over the field on
// a lattice given by pitch, stagger, turn and flip. Ported from
// `crates/feature-cell-grid/src/sketch.rs`, whose comment explains the rules.

///|
/// Most segments in a cell's profile.
const MAX_CELL_SEGMENTS : Int32 = 256

///|
/// Most pieces the cells of one grid hold together.
const MAX_PLAN_PIECES : Int32 = 6_400_000

///|
/// Farthest (mm) any point of a cell may be from its origin.
const MAX_CELL_REACH : Double = 1.0e6

///|
/// Most lattice offsets a cell is tested against.
const MAX_CELL_OFFSETS : Int32 = 2_000

///|
/// Most rows of the lattice looked at for neighbours.
const MAX_OFFSET_ROWS : Int32 = 100_000

///|
/// Smallest area (mm²) of a cell.
const MIN_CELL_AREA : Double = 1.0e-6

///|
/// Two outlines this near meet.
const CELL_TOUCH : Double = 1.0e-6

///|
/// A sketched cell and its layout, in mm and radians.
priv struct SketchCell {
  profile : @values.Loop2
  origin : @values.Vec2?
  pitch_x : Double
  pitch_y : Double
  stagger : Double
  cell_angle : Double
  flip : Bool
}

///|
fn cell_refused(why : String) -> Failure {
  grid_refused("the cell sketch: \{why}")
}

///|
fn layout_refused(why : String) -> Failure {
  grid_refused("the layout: \{why}")
}

///|
/// The layout's numbers checked, as the two lattice vectors.
fn SketchCell::layout(
  self : SketchCell,
) -> (@values.Vec2, @values.Vec2) raise Failure {
  for number in [("pitch_x", self.pitch_x), ("pitch_y", self.pitch_y)] {
    let (what, v) = number
    if !in_range(v, MIN_CELL_SIZE, MAX_GRID_COORD) {
      raise cell_refused(
        "\{what} must be from \{shown(MIN_CELL_SIZE)} to \{shown(MAX_GRID_COORD)} mm, not \{shown(v)}",
      )
    }
  }
  if !in_range(self.stagger, 0.0, 1.0) {
    raise cell_refused(
      "the stagger must be from 0 to 1, not \{shown(self.stagger)}",
    )
  }
  if !in_range(self.cell_angle, -1.0e6, 1.0e6) {
    raise cell_refused(
      "the cell angle must be finite and within a million radians, not \{shown(self.cell_angle)}",
    )
  }
  if self.origin is Some(o) &&
    !(o.is_finite() &&
    o.x.abs() <= MAX_GRID_COORD &&
    o.y.abs() <= MAX_GRID_COORD) {
    raise cell_refused(
      "the origin must be a finite point within a billion mm of the profile's zero",
    )
  }
  (
    @values.vec2(self.pitch_x, 0.0),
    @values.vec2(self.stagger * self.pitch_x, self.pitch_y),
  )
}

///|
/// The profile's pieces, refused unless it is a closed loop of lines and arcs (`profile_prims`).
fn profile_pieces(profile : @values.Loop2) -> Array[GridPiece] raise Failure {
  if profile.segs.is_empty() {
    raise cell_refused("has no segments")
  }
  if profile.segs.length() > MAX_CELL_SEGMENTS {
    raise cell_refused(
      "has \{profile.segs.length()} segments, more than the \{MAX_CELL_SEGMENTS} allowed",
    )
  }
  let pieces = []
  for k, seg in profile.segs {
    @profile.Seg2Geom::check(seg, MAX_GRID_COORD) catch {
      SegmentRefused(why) => raise cell_refused("segment \{k}: \{why}")
    }
    match seg {
      Line(a~, b~) => pieces.push(GridPiece::line(a, b))
      Arc(center~, radius~, start~, sweep~) =>
        pieces.push(GridPiece::arc(center, radius, start, sweep))
      _ =>
        raise cell_refused(
          "segment \{k} is a spline or conic: a cell is made of lines and arcs",
        )
    }
  }
  if !@profile.Loop2Geom::is_closed(profile, GRID_OPEN_TOL) {
    raise cell_refused(
      "is not closed: a segment ends more than \{shown(GRID_OPEN_TOL)} mm from where the next starts",
    )
  }
  pieces
}

///|
/// A pair of pieces of the loop that cross or touch other than at the joint they share.
fn self_crossing(pieces : Array[GridPiece]) -> (Int32, Int32)? {
  let n = pieces.length()
  let boxes = pieces.map(p => p.bounds())
  for i, p in pieces {
    for j in (i + 1)..<n {
      let q = pieces[j]
      if !boxes[i].overlaps(boxes[j], 1.0e-9) {
        continue
      }
      let hits = cell_crossings(p, q)
      if hits.is_empty() {
        continue
      }
      if j != i + 1 && !(i == 0 && j + 1 == n) {
        return Some((i, j))
      }
      // Neighbours meet at their joint (or two, for a loop of two pieces) and nowhere else.
      let joints = [(p.end(), q.start()), (q.end(), p.start())]
        .filter(e => apart2(e.0, e.1) <= CELL_TOUCH)
        .map(e => e.0)
      if hits.any(h => !joints.any(t => apart2(t, h) <= CELL_TOUCH)) {
        return Some((i, j))
      }
    }
  }
  None
}

///|
/// The centroid of the region a loop of lines and arcs bounds: the polygon on the pieces' start
/// points, and each arc's circular segment.
fn cell_centroid(pieces : Array[GridPiece]) -> @values.Vec2 {
  let pts = pieces.map(p => p.start())
  let mut area = poly_area(pts)
  let mut moment = poly_centroid(pts).scale(area)
  for p in pieces {
    guard p is Arc(c~, r~, a0~, sweep~, ..) else { continue }
    let theta = sweep.abs()
    let flat = theta_minus_sin(theta)
    if !(flat > 0.0) {
      continue
    }
    let turn = if sweep.reinterpret_as_int64() < 0L { -1.0 } else { 1.0 }
    let s = 0.5 * r * r * flat * turn
    let dist = 4.0 * r * @det.powi(@det.sin(theta / 2.0), 3) / (3.0 * flat)
    let mid = a0 + sweep / 2.0
    area += s
    moment = moment +
      (c + @values.vec2(@det.cos(mid), @det.sin(mid)).scale(dist)).scale(s)
  }
  if area.abs() > 1.0e-300 {
    moment.over(area)
  } else {
    poly_centroid(pts)
  }
}

///|
/// `theta - sin theta` for `theta >= 0`: a series below 0.1, where the difference would lose its
/// digits.
fn theta_minus_sin(theta : Double) -> Double {
  if theta < 0.1 {
    let t2 = theta * theta
    theta * t2 / 6.0 * (1.0 - t2 / 20.0 * (1.0 - t2 / 42.0 * (1.0 - t2 / 72.0)))
  } else {
    theta - @det.sin(theta)
  }
}

///|
/// The farthest any point of the pieces is from the origin.
fn reach_of(pieces : Array[GridPiece]) -> Double {
  let mut m = 0.0
  for p in pieces {
    m = fmax(fmax(m, length2(p.start())), length2(p.end()))
    if p is Arc(c~, r~, ..) && p.contains_angle(angle2(c), 0.0) {
      m = fmax(m, length2(c) + r)
    }
  }
  m
}

///|
/// The piece mirrored in the vertical axis through the origin.
fn GridPiece::mirrored(self : GridPiece) -> GridPiece {
  match self {
    Line(a~, b~, lattice~) =>
      Line(a=@values.vec2(-a.x, a.y), b=@values.vec2(-b.x, b.y), lattice~)
    Arc(c~, r~, a0~, sweep~, ..) =>
      GridPiece::arc(@values.vec2(-c.x, c.y), r, @values.TAU / 2.0 - a0, -sweep)
  }
}

///|
/// The cell at the lattice origin: moved so its origin is at 0, mirrored when `flip`, turned by
/// `angle`, counter-clockwise. `None` for a coordinate that is not finite.
fn placed_cell(
  pieces : Array[GridPiece],
  origin : @values.Vec2,
  flip : Bool,
  angle : Double,
) -> GridLoop? {
  let zero = @values.vec2(0.0, 0.0)
  GridLoop::new(
    pieces.map(p => {
      let q = p.moved(0.0, -origin)
      let q = if flip { q.mirrored() } else { q }
      q.moved(angle, zero)
    }),
    false,
  ).map(l => l.oriented(true))
}

///|
/// A checked cell and layout.
priv struct PreparedCell {
  /// The cell at the lattice origin, counter-clockwise: the ordinary one and the mirrored one.
  even : GridLoop
  odd : GridLoop
  flip : Bool
  a : @values.Vec2
  b : @values.Vec2
  /// Farthest any point of the cell is from its origin.
  reach : Double
  area : Double
  web : Double
}

///|
/// The cell's outline at a lattice place: the mirrored one where `i + j` is odd.
fn PreparedCell::kind(self : PreparedCell, i : Int64, j : Int64) -> GridLoop {
  if self.flip && ((i ^ j) & 1L) == 1L {
    self.odd
  } else {
    self.even
  }
}

///|
/// Whether the clip left the cell as it was: one piece made only of the cell's own edges
/// (`unchanged`).
fn cell_unchanged(
  pieces : Array[(Array[GridPiece], Double)],
  cell : Array[GridPiece],
  area : Double,
) -> Bool {
  guard pieces is [(own, piece_area)] else { return false }
  (piece_area - area).abs() <= 1.0e-9 * area &&
  own.all(p => cell.any(c => p.lies_on(c)))
}

///|
/// Whether the piece lies on the outline piece `c`, to within `GRID_EPS`, by exact geometry
/// (`on_piece`).
fn GridPiece::lies_on(self : GridPiece, c : GridPiece) -> Bool {
  let eps = GRID_EPS
  match (self, c) {
    (Line(a~, b~, ..), Line(..)) => c.distance(a) <= eps && c.distance(b) <= eps
    (
      Arc(c=pc, r=pr, a0=pa0, sweep=ps, p0~, p1~),
      Arc(c=cc, r=cr, a0=ca0, sweep=cs, ..),
    ) => {
      if !(apart2(pc, cc) <= eps &&
        (pr - cr).abs() <= eps &&
        (ps >= 0.0) == (cs >= 0.0)) {
        return false
      }
      // How far along the outline arc, in its own direction, the piece starts; a start just
      // short of the outline's start is at its start.
      let turned = if cs >= 0.0 { pa0 - ca0 } else { ca0 - pa0 }
      let along = rem_euclid(turned, @values.TAU)
      let along = if (@values.TAU - along) * cr <= eps { 0.0 } else { along }
      let span = cs.abs()
      along * cr <= span * cr + eps &&
      (along + ps.abs()) * cr <= span * cr + eps &&
      c.distance(p0) <= eps &&
      c.distance(p1) <= eps
    }
    _ => false
  }
}

///|
/// Whether the cell `p` and its neighbour `q` overlap, given the least distance between their
/// outlines; `None` where that cannot be told (`meet`).
fn cells_overlap(
  p : GridLoop,
  q : GridLoop,
  dist : Double,
  area : Double,
  reach : Double,
) -> Bool? {
  if dist > CELL_TOUCH {
    // One lies wholly inside the other, or they are separate.
    let inside = (l : GridLoop, other : GridLoop) => {
      other.pieces.get(0) is Some(first) && l.contains(first.start())
    }
    return Some(inside(p, q) || inside(q, p))
  }
  // They touch or cross: the part of the cell inside the neighbour, exactly.
  let region = GridRegion::from_loops([q], fmax(reach, 1.0e-9))
  region.clip_cell(General(p)).map(pieces => sum_areas(pieces) > 1.0e-9 * area)
}

///|
/// The lattice offsets other than `(0, 0)` that lie within `l` of the origin.
fn cell_offsets(
  a : @values.Vec2,
  b : @values.Vec2,
  l : Double,
) -> Array[(Int64, Int64)] raise Failure {
  let jmax = (l / b.y).floor()
  if !(jmax <= MAX_OFFSET_ROWS.to_double()) {
    raise layout_refused(
      "the row pitch is small for the cell: more than \{MAX_OFFSET_ROWS} rows of cells lie within \{show_fixed(l, 1)} mm of a cell; use a larger pitch_y or a smaller cell",
    )
  }
  let jm = jmax.to_int64()
  let out = []
  for dj in -jm..<=jm {
    let shift = dj.to_double() * b.x
    // Half the chord of the disc of radius `l` at this row's height, padded by a rounding.
    let y = dj.to_double() * b.y
    let half = fmax(l * l - y * y, 0.0).sqrt() * (1.0 + 1.0e-12) + 1.0e-9
    let lo = ((-half - shift) / a.x).ceil()
    let hi = ((half - shift) / a.x).floor()
    let n = hi - lo + 1.0
    if !(n >= 1.0) {
      continue
    }
    let neighbours = if dj == 0L { n - 1.0 } else { n }
    if !(out.length().to_double() + neighbours <= MAX_CELL_OFFSETS.to_double()) {
      raise layout_refused(
        "the pitch is small for the cell: more than \{MAX_CELL_OFFSETS} neighbouring cells lie within \{show_fixed(l, 1)} mm of a cell; use a larger pitch_x or pitch_y, or a smaller cell",
      )
    }
    for k in 0..<n.to_int() {
      let di = lo.to_int64() + k.to_int64()
      if !(di == 0L && dj == 0L) {
        out.push((di, dj))
      }
    }
  }
  out
}

///|
/// Refuses a layout in which a cell overlaps a neighbour or comes nearer than the web.
fn PreparedCell::check_neighbours(self : PreparedCell) -> Unit raise Failure {
  let offsets = cell_offsets(self.a, self.b, 2.0 * self.reach + self.web)
  for kind in 0L..<(if self.flip { 2L } else { 1L }) {
    let base = self.kind(kind, 0L)
    for at in offsets {
      let (di, dj) = at
      // The neighbour is mirrored against the cell when `i + j` changes parity.
      let other = self.kind(kind + di, dj)
      let d = self.a.scale(di.to_double()) + self.b.scale(dj.to_double())
      let ob = other.bounds
      let shifted : GridBox = {
        x0: ob.x0 + d.x,
        y0: ob.y0 + d.y,
        x1: ob.x1 + d.x,
        y1: ob.y1 + d.y,
      }
      if !base.bounds.overlaps(shifted, self.web) {
        continue
      }
      let moved = other.pieces.map(q => q.moved(0.0, d))
      let dist = boundaries_apart(base.pieces, moved)
      guard GridLoop::new(moved, false) is Some(neighbour) else { continue }
      match cells_overlap(base, neighbour, dist, self.area, self.reach) {
        Some(true) =>
          raise layout_refused(
            "a cell overlaps its neighbour at lattice offset (\{di}, \{dj}): increase pitch_x or pitch_y, change the stagger, or shrink or turn the cell",
          )
        None =>
          raise layout_refused(
            "a cell touches its neighbour at lattice offset (\{di}, \{dj}) in a way that cannot be told from an overlap: change the pitch or the web",
          )
        Some(false) => ()
      }
      if dist < self.web - GRID_GRAZE {
        raise layout_refused(
          "a cell comes within \{show_fixed(dist, 6)} mm of its neighbour at lattice offset (\{di}, \{dj}), closer than the web of \{shown(self.web)} mm: increase pitch_x or pitch_y, or reduce the web",
        )
      }
    }
  }
}

///|
fn SketchCell::prepared(
  self : SketchCell,
  spec : CellGridSpec,
) -> PreparedCell raise Failure {
  if spec.clip == Snap || spec.keepout_clip is Some(Snap) {
    raise grid_refused("snap needs the cell's own chords; use whole or free")
  }
  if !in_range(spec.web, 0.0, MAX_GRID_COORD) {
    raise grid_refused(
      "the web must be from 0 to \{shown(MAX_GRID_COORD)} mm, not \{shown(spec.web)}",
    )
  }
  spec.check_placement()
  let (a, b) = self.layout()
  let pieces = profile_pieces(self.profile)
  if self_crossing(pieces) is Some((i, j)) {
    raise cell_refused(
      "segments \{i} and \{j} cross or touch: a cell may not cross itself",
    )
  }
  let origin = match self.origin {
    Some(o) => o
    None => cell_centroid(pieces)
  }
  let not_finite = cell_refused("has a coordinate that is not finite")
  if !origin.is_finite() {
    raise not_finite
  }
  guard placed_cell(pieces, origin, false, self.cell_angle) is Some(even) else {
    raise not_finite
  }
  let area = even.signed_area()
  if !(@values.is_finite(area) && area >= MIN_CELL_AREA) {
    raise cell_refused(
      "has no area: it must enclose at least \{shown(MIN_CELL_AREA)} mm2, not \{shown(area)}",
    )
  }
  let reach = reach_of(even.pieces)
  if !(@values.is_finite(reach) && reach <= MAX_CELL_REACH) {
    raise cell_refused(
      "reaches \{shown(reach)} mm from its origin, more than the \{shown(MAX_CELL_REACH)} mm allowed",
    )
  }
  let odd = if self.flip {
    guard placed_cell(pieces, origin, true, self.cell_angle) is Some(odd) else {
      raise not_finite
    }
    odd
  } else {
    even
  }
  // Cells all of one area cannot fit a lattice whose cell is smaller.
  let lattice_area = a.x * b.y
  if area > lattice_area * (1.0 + 1.0e-9) {
    raise layout_refused(
      "the cell's area, \{show_fixed(area, 6)} mm2, is larger than the \{show_fixed(lattice_area, 6)} mm2 each cell has (pitch_x * pitch_y): the cells would overlap; increase the pitch",
    )
  }
  let out : PreparedCell = {
    even,
    odd,
    flip: self.flip,
    a,
    b,
    reach,
    area,
    web: spec.web,
  }
  out.check_neighbours()
  out
}

///|
/// The lattice cells whose origin is within the reach of `b`.
fn PreparedCell::cells_in(
  self : PreparedCell,
  b : GridBox,
) -> Array[(Int64, Int64)] raise Failure {
  let pieces = fmax_int(
    fmax_int(self.even.pieces.length(), self.odd.pieces.length()),
    1,
  )
  // A cell of more pieces than a built-in one gets fewer cells.
  let room = MAX_PLAN_PIECES / pieces
  let most = if room < MAX_LATTICE_CELLS { room } else { MAX_LATTICE_CELLS }
  let r = self.reach
  let j0 = ((b.y0 - r) / self.b.y).ceil()
  let j1 = ((b.y1 + r) / self.b.y).floor()
  let rows = j1 - j0 + 1.0
  if !(rows >= 1.0) {
    return []
  }
  if !(rows <= MAX_LATTICE_CELLS.to_double() * 4.0) {
    raise too_many_cells(rows, most~)
  }
  let out = []
  for row in 0..<rows.to_int() {
    let j = j0 + row.to_double()
    let shift = j * self.b.x
    let i0 = ((b.x0 - r - shift) / self.a.x).ceil()
    let i1 = ((b.x1 + r - shift) / self.a.x).floor()
    let n = i1 - i0 + 1.0
    if n >= 1.0 {
      if !(out.length().to_double() + n <= most.to_double()) {
        raise too_many_cells(out.length().to_double() + n, most~)
      }
      for k in 0..<n.to_int() {
        out.push((i0.to_int64() + k.to_int64(), j.to_int64()))
      }
    }
  }
  out
}

///|
/// Which kinds of boundary a cell's trimmed pieces were cut by: a field edge, a keep-out edge
/// (`hit_kinds`).
fn GridRegion::cut_by(
  self : GridRegion,
  cell : Array[GridPiece],
  pieces : Array[(Array[GridPiece], Double)],
) -> (Bool, Bool) {
  let mut field = false
  let mut keepout = false
  for ring in pieces {
    for sub in ring.0 {
      let mid = sub.mid()
      if cell.any(c => c.distance(mid) <= 1.0e-7) {
        continue
      }
      let probe : GridBox = { x0: mid.x, y0: mid.y, x1: mid.x, y1: mid.y, }
      let mut best : (Int32, Double)? = None
      for k in self.near(probe.grown(1.0e-6)) {
        let d = self.pieces[k].distance(mid)
        if d <= 1.0e-6 && !(best is Some((_, least)) && least <= d) {
          best = Some((k, d))
        }
      }
      if best is Some((k, _)) {
        if self.keepout[k] {
          keepout = true
        } else {
          field = true
        }
      }
    }
  }
  (field || !keepout, keepout)
}

///|
/// The cells of a sketched cell on a lattice over a field given as closed loops (`plan_sketch`).
fn CellGridSpec::plan_sketched(
  self : CellGridSpec,
  field : Array[@values.Loop2],
  cell : SketchCell,
) -> CellGridPlan raise Failure {
  let prep = cell.prepared(self)
  let warnings : Array[String] = []
  let out : CellGridPlan = { cells: [], warnings, }
  let (loops, edges, flattened) = self.lattice_loops(field, warnings)
  let pitch = fmax(prep.a.x, prep.b.y)
  let keepout = keepout_loops(loops)
  let region = GridRegion::from_loops(loops, pitch)
  let field_clip = self.clip
  let keepout_clip = self.keepout_clip.unwrap_or(self.clip)
  // A cell clear of every edge may still be dropped for being near a curve or inside a margin,
  // but only by the edges whose mode is `Whole`.
  let exact = if flattened || self.margin > 0.0 {
    let field_edges = []
    let keepout_edges = []
    let mut at = 0
    for k, ring in field {
      for _ in ring.segs {
        if keepout[k] {
          keepout_edges.push(edges[at])
        } else {
          field_edges.push(edges[at])
        }
        at += 1
      }
    }
    Some(
      (
        ExactField::new(field_edges, pitch),
        ExactField::new(keepout_edges, pitch),
      ),
    )
  } else {
    None
  }
  guard region.bounds() is Some(bounds) else { return out }
  for at in prep.cells_in(bounds) {
    let (i, j) = at
    let c = prep.a.scale(i.to_double()) + prep.b.scale(j.to_double())
    guard GridLoop::new(prep.kind(i, j).pieces.map(p => p.moved(0.0, c)), false)
      is Some(cl) else {
      continue
    }
    let mut pieces : Array[(Array[GridPiece], Double)] = []
    let full = if region.near(cl.bounds.grown(GRID_EPS)).is_empty() {
      // No edge in reach: the cell is wholly inside the field or wholly outside it.
      guard cl.pieces.get(0) is Some(first) && region.contains(first.start()) else {
        continue
      }
      true
    } else {
      guard region.clip_cell(General(cl)) is Some(trimmed) else {
        warnings.push(
          "cell (\{i}, \{j}) could not be trimmed to the field and was left solid",
        )
        continue
      }
      pieces = trimmed
      cell_unchanged(pieces, cl.pieces, prep.area)
    }
    if full {
      if exact is Some((field_exact, keepout_exact)) {
        let margin = self.margin
        let limit = if margin > 0.0 { margin - GRID_GRAZE } else { 0.0 }
        let close = (e : ExactField) => {
          e.within_pieces(cl.pieces, cl.bounds, limit, margin <= 0.0)
        }
        if (field_clip == Whole && close(field_exact)) ||
          (keepout_clip == Whole && close(keepout_exact)) {
          continue
        }
      }
      out.push(self, at, true, [cl.pieces], prep.area)
      continue
    }
    if pieces.is_empty() {
      continue
    }
    let (on_field, on_keepout) = region.cut_by(cl.pieces, pieces)
    let mode = match (on_field, on_keepout) {
      (false, true) => keepout_clip
      (_, false) => field_clip
      (true, true) =>
        if field_clip == Whole || keepout_clip == Whole {
          Whole
        } else {
          Free
        }
    }
    if mode != Free {
      continue
    }
    let area = sum_areas(pieces)
    if area > 1.0e-9 {
      out.push(self, at, false, pieces.map(p => p.0), area)
    }
  }
  out
}
