// The lattices of a cell grid in their own frame: where the cells lie, what the chords between
// their vertices cut them into, and the lattice lines. Ported from
// `crates/feature-cell-grid/src/lattice.rs`.

///|
const SQRT_3 : Double = 1.7320508075688772

///|
const SQRT_2 : Double = 1.4142135623730951

///|
/// Direction tolerance (radians) for an edge to count as running along a lattice line.
const GRID_ANGLE_TOL : Double = 1.0e-7

///|
/// Circles are tested against their circumscribed polygon of this many sides.
const GRID_CIRCLE_SIDES : Int32 = 64

///|
/// Most lattice cells a field may reach.
const MAX_LATTICE_CELLS : Int32 = 100_000

///|
/// Most sides of a polygon cell.
const MAX_CELL_SIDES : Int32 = 64

///|
#derive(Eq)
priv enum CellShape {
  Hexagon
  Square
  Triangle
  Circle
  Polygon
  Voronoi
}

///|
/// A regular polygon with inscribed radius `r_in` and `n` sides, counter-clockwise, with one
/// edge horizontal at `y = -r_in`.
fn regular_polygon(r_in : Double, n : Int32) -> Array[@values.Vec2] {
  let nf = n.to_double()
  let pi = @values.TAU / 2.0
  let rc = r_in / @det.cos(pi / nf)
  let a0 = -pi / 2.0 + pi / nf
  Array::makei(n, k => {
    let a = a0 + 2.0 * pi * k.to_double() / nf
    @values.vec2(rc * @det.cos(a), rc * @det.sin(a))
  })
}

///|
/// The distance between neighbouring centres of a grid of copies of `poly` that keeps them at
/// least `web` apart (`polygon_pitch`).
fn polygon_pitch(
  poly : Array[@values.Vec2],
  square : Bool,
  web : Double,
) -> Double {
  let pi = @values.TAU / 2.0
  let width = (angle : Double) => {
    let u = @values.vec2(@det.cos(angle), @det.sin(angle))
    let mut lo = @double.max_value
    let mut hi = @double.min_value
    for q in poly {
      let t = q.dot(u)
      lo = fmin(lo, t)
      hi = fmax(hi, t)
    }
    hi - lo
  }
  let ways = if square {
    [(0.0, 1.0), (pi / 2.0, 1.0), (pi / 4.0, SQRT_2), (-(pi / 4.0), SQRT_2)]
  } else {
    [(pi / 2.0, 1.0), (pi / 6.0, 1.0), (-(pi / 6.0), 1.0)]
  }
  let mut pitch = 0.0
  for way in ways {
    pitch = fmax(pitch, (width(way.0) + web) / way.1)
  }
  pitch
}

///|
priv enum LatticeKind {
  Hex(h~ : Double, r~ : Double)
  Square
  Triangle(r~ : Double, rt~ : Double, l~ : Double, ht~ : Double)
  Dot(square~ : Bool, rc~ : Double)
}

///|
/// The outline of one kind of cell and what the chords cut it into.
priv struct CellPieces {
  outline : Array[@values.Vec2]
  tiles : Array[Array[@values.Vec2]]
  /// Its single-chord pieces, the largest first.
  parts : Array[Array[@values.Vec2]]
}

///|
priv struct Lattice {
  kind : LatticeKind
  /// The cell's inscribed diameter, and the web between cells.
  s : Double
  w : Double
  /// The distance between neighbouring cell centres.
  p : Double
  cell_area : Double
  /// Whether cells are circles: the outline is then the circumscribed polygon.
  round : Bool
  step : Double
  ways : Int32
  keys : Array[CellPieces]
}

///|
fn Lattice::new(
  shape : CellShape,
  size : Double,
  web : Double,
  square : Bool,
  sides : Int32,
) -> Lattice raise Failure {
  let (s, w) = (size, web)
  let p = s + w
  let r_in = s / 2.0
  let pi = @values.TAU / 2.0
  let v = (x : Double, y : Double) => @values.vec2(x, y)
  let make = (
    kind : LatticeKind,
    p : Double,
    step : Double,
    ways : Int32,
    cell_area : Double,
    round : Bool,
    outlines : Array[Array[@values.Vec2]],
  ) => {
    let bare : Lattice = {
      kind,
      s,
      w,
      p,
      cell_area,
      round,
      step,
      ways,
      keys: [],
    }
    let chords = bare.chord_lines()
    let keys = outlines.map(outline => {
      (
        {
          outline,
          tiles: chord_tiles(outline, chords),
          parts: chord_parts(outline, chords),
        } : CellPieces)
    })
    ({ ..bare, keys, } : Lattice)
  }
  match shape {
    Hexagon | Voronoi => {
      let r = s / SQRT_3
      let hex = Array::makei(6, k => {
        let a = k.to_double() * (pi / 3.0)
        v(r * @det.cos(a), r * @det.sin(a))
      })
      make(
        Hex(h=p * SQRT_3 / 2.0, r~),
        p,
        pi / 6.0,
        6,
        SQRT_3 / 2.0 * s * s,
        false,
        [hex],
      )
    }
    Square =>
      make(Square, p, pi / 4.0, 4, s * s, false, [
        [v(-r_in, -r_in), v(r_in, -r_in), v(r_in, r_in), v(-r_in, r_in)],
      ])
    Triangle => {
      let rt = r_in + w / 2.0
      let up = [
        v(-SQRT_3 * r_in, -r_in),
        v(SQRT_3 * r_in, -r_in),
        v(0.0, 2.0 * r_in),
      ]
      let down = [
        v(SQRT_3 * r_in, r_in),
        v(-SQRT_3 * r_in, r_in),
        v(0.0, -2.0 * r_in),
      ]
      make(
        Triangle(r=r_in, rt~, l=2.0 * SQRT_3 * rt, ht=3.0 * rt),
        p,
        pi / 3.0,
        3,
        3.0 * SQRT_3 * r_in * r_in,
        false,
        [up, down],
      )
    }
    Circle | Polygon => {
      let round = shape == Circle
      if !round && !(sides >= 3 && sides <= MAX_CELL_SIDES) {
        raise Invalid(
          "cell grid: a polygon cell has 3 to \{MAX_CELL_SIDES} sides, not \{sides}",
        )
      }
      let poly = regular_polygon(
        r_in,
        if round {
          GRID_CIRCLE_SIDES
        } else {
          sides
        },
      )
      let mut rc = 0.0
      for q in poly {
        rc = fmax(rc, length2(q))
      }
      make(
        Dot(square~, rc~),
        if round {
          p
        } else {
          polygon_pitch(poly, square, w)
        },
        pi / 6.0,
        6,
        if round {
          pi * r_in * r_in
        } else {
          poly_area(poly)
        },
        round,
        [poly],
      )
    }
  }
}

///|
/// Whether field edges can move onto lattice lines (the tilings).
fn Lattice::snappable(self : Lattice) -> Bool {
  !(self.kind is Dot(..))
}

///|
fn Lattice::center(self : Lattice, i : Int64, j : Int64) -> @values.Vec2 {
  let (fi, fj) = (i.to_double(), j.to_double())
  match self.kind {
    Hex(h~, ..) => @values.vec2(fi * h, fi * self.p / 2.0 + fj * self.p)
    Triangle(rt~, l~, ht~, ..) =>
      @values.vec2(
        fi * l / 2.0,
        fj * ht + (if self.key(i, j) == 1 { rt } else { 0.0 }),
      )
    Square | Dot(square=true, ..) => @values.vec2(fi * self.p, fj * self.p)
    Dot(..) =>
      @values.vec2(fi * self.p * SQRT_3 / 2.0, fi * self.p / 2.0 + fj * self.p)
  }
}

///|
/// Which outline cell `(i, j)` uses (triangles point up and down).
fn Lattice::key(self : Lattice, i : Int64, j : Int64) -> Int32 {
  if self.kind is Triangle(..) && ((i ^ j) & 1L) == 1L {
    1
  } else {
    0
  }
}

///|
/// The lines through two non-adjacent vertices of a cell, as `(normal, offset)`.
fn Lattice::chord_lines(self : Lattice) -> Array[(@values.Vec2, Double)] {
  match self.kind {
    Hex(r~, ..) => {
      let out = []
      for k in 0..<6 {
        let normal = self.normal(k)
        if k % 2 == 0 {
          out.push((normal, 0.0))
        } else {
          out.push((normal, r / 2.0))
          out.push((normal, -r / 2.0))
        }
      }
      out
    }
    Square => [(self.normal(1), 0.0), (self.normal(3), 0.0)]
    _ => []
  }
}

///|
fn too_many_cells(n : Double, most~ : Int32 = MAX_LATTICE_CELLS) -> Failure {
  let shown = if @values.is_finite(n) && n < 18446744073709551615.0 {
    n.to_uint64().to_string()
  } else {
    "18446744073709551615"
  }
  Invalid(
    "cell grid: the field reaches \{shown} lattice cells, more than the \{most} allowed: use larger cells or a smaller field",
  )
}

///|
/// The `(i, j)` of every lattice cell whose bounding circle meets `b` (more is fine).
fn Lattice::cells_in(
  self : Lattice,
  b : GridBox,
) -> Array[(Int64, Int64)] raise Failure {
  let most = MAX_LATTICE_CELLS.to_double()
  let out : Array[(Int64, Int64)] = []
  // The columns `dx` apart, each a run of rows a pitch apart that begins half a pitch on.
  let columns = (dx : Double, side : Double, up : Double, rows : Double) => {
    let i0 = ((b.x0 - side) / dx).ceil()
    let i1 = ((b.x1 + side) / dx).floor()
    let columns = i1 - i0 + 1.0
    if !(columns * rows <= most * 4.0) {
      raise too_many_cells(columns * rows)
    }
    for i = i0; i <= i1; i = i + 1.0 {
      let base = i * self.p / 2.0
      let j1 = ((b.y1 + up - base) / self.p).floor()
      for j = ((b.y0 - up - base) / self.p).ceil(); j <= j1; j = j + 1.0 {
        out.push((i.to_int64(), j.to_int64()))
        if out.length() > MAX_LATTICE_CELLS {
          raise too_many_cells(out.length().to_double())
        }
      }
    }
  }
  match self.kind {
    Hex(h~, r~) =>
      columns(h, r, self.s / 2.0, (b.y1 - b.y0 + self.s) / self.p + 2.0)
    Dot(square=false, rc~) =>
      columns(
        self.p * SQRT_3 / 2.0,
        rc,
        rc,
        (b.y1 - b.y0 + 2.0 * rc) / self.p + 2.0,
      )
    Square | Dot(..) => {
      let a = match self.kind {
        Dot(rc~, ..) => rc
        _ => self.s / 2.0
      }
      let i0 = ((b.x0 - a) / self.p).ceil()
      let i1 = ((b.x1 + a) / self.p).floor()
      let j0 = ((b.y0 - a) / self.p).ceil()
      let j1 = ((b.y1 + a) / self.p).floor()
      let n = fmax(i1 - i0 + 1.0, 0.0) * fmax(j1 - j0 + 1.0, 0.0)
      if !(n <= most) {
        raise too_many_cells(n)
      }
      for i = i0; i <= i1; i = i + 1.0 {
        for j = j0; j <= j1; j = j + 1.0 {
          out.push((i.to_int64(), j.to_int64()))
        }
      }
    }
    Triangle(r~, rt~, l~, ht~) => {
      let rc = 2.0 * r
      let j0 = ((b.y0 - rc - rt) / ht).ceil()
      let j1 = ((b.y1 + rc) / ht).floor()
      let i0 = ((b.x0 - rc) / (l / 2.0)).ceil()
      let i1 = ((b.x1 + rc) / (l / 2.0)).floor()
      let n = fmax(j1 - j0 + 1.0, 0.0) * fmax(i1 - i0 + 1.0, 0.0)
      if !(n <= most) {
        raise too_many_cells(n)
      }
      for j = j0; j <= j1; j = j + 1.0 {
        for i = i0; i <= i1; i = i + 1.0 {
          out.push((i.to_int64(), j.to_int64()))
        }
      }
    }
  }
  out
}

///|
/// `k` for an edge direction along `k * step`, else `None`.
fn Lattice::direction_index(self : Lattice, angle : Double) -> Int32? {
  let k = (angle / self.step).round()
  if !(@values.is_finite(k) && (angle - k * self.step).abs() <= GRID_ANGLE_TOL) {
    return None
  }
  Some(rem_euclid(k, (2 * self.ways).to_double()).to_int())
}

///|
/// The left normal of direction `k * step`.
fn Lattice::normal(self : Lattice, k : Int32) -> @values.Vec2 {
  let a = k.to_double() * self.step
  @values.vec2(-@det.sin(a), @det.cos(a))
}

///|
/// The lattice lines along `normal(k)`: how far apart, and from which offsets.
fn Lattice::family(self : Lattice, k : Int32) -> (Double, Array[Double]) {
  let k = k % (2 * self.ways)
  let base = k % self.ways
  let (period, phases) = match self.kind {
    Hex(h~, r~) =>
      if base % 2 == 0 {
        (self.p / 2.0, [0.0])
      } else {
        (h, [r / 2.0, -r / 2.0])
      }
    Square =>
      if base % 2 == 0 {
        (self.p, [self.s / 2.0, -self.s / 2.0])
      } else {
        (self.p / SQRT_2, [0.0])
      }
    Triangle(rt~, ht~, ..) => {
      let t = if base == 1 { rt } else { -rt }
      (ht, [t - self.w / 2.0, t + self.w / 2.0])
    }
    Dot(..) => (self.p, [0.0])
  }
  // The opposite direction has the negated normal.
  if k >= self.ways {
    (period, phases.map(p => -p))
  } else {
    (period, phases)
  }
}

///|
/// The smallest lattice-line offset at least `c - tol` for direction `k`.
fn Lattice::snap_up(
  self : Lattice,
  k : Int32,
  c : Double,
  tol : Double,
) -> Double {
  let (period, phases) = self.family(k)
  let mut out = @double.infinity
  for ph in phases {
    out = fmin(out, ph + period * ((c - ph - tol) / period).ceil())
  }
  out
}

///|
fn Lattice::on_line(
  self : Lattice,
  k : Int32,
  c : Double,
  tol : Double,
) -> Bool {
  let (period, phases) = self.family(k)
  phases.any(ph => (ph + ((c - ph) / period).round() * period - c).abs() <= tol)
}

///|
/// The two sides of the chord `normal . x = c` in `poly`.
fn chord_sides(
  poly : Array[@values.Vec2],
  normal : @values.Vec2,
  c : Double,
) -> Array[Array[@values.Vec2]] {
  [clip_halfplane(poly, normal, c), clip_halfplane(poly, -normal, -c)].filter(p => {
    p.length() >= 3
  })
}

///|
/// The convex faces the chords cut `outline` into.
fn chord_tiles(
  outline : Array[@values.Vec2],
  chords : Array[(@values.Vec2, Double)],
) -> Array[Array[@values.Vec2]] {
  let area = poly_area(outline)
  let mut faces = [outline]
  for chord in chords {
    let next = []
    for f in faces {
      for part in chord_sides(f, chord.0, chord.1) {
        if poly_area(part) > 1.0e-12 * area {
          next.push(part)
        }
      }
    }
    faces = next
  }
  faces
}

///|
/// The pieces one chord leaves of `outline`, the largest first (`candidates_of`).
fn chord_parts(
  outline : Array[@values.Vec2],
  chords : Array[(@values.Vec2, Double)],
) -> Array[Array[@values.Vec2]] {
  let pieces = []
  for chord in chords {
    pieces.append(chord_sides(outline, chord.0, chord.1))
  }
  stable_sort(pieces, (a, b) => total_cmp(poly_area(b), poly_area(a)))
  pieces
}
