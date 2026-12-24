// `solidcore-nurbs/src/grid.rs`: a rectangular net of values: a surface's
// control points, a sample grid. Rectangular by construction, so code that walks
// it never meets a missing cell: a grid is made from a function of `(i, j)`, from
// one row, or from rows checked once (`Grid::from_u_rows`).

///|
/// `count.0` values along u by `count.1` along v; value `(i, j)` (i along u) is
/// stored at `j·count.0 + i`, u fastest.
#derive(Eq, Debug)
struct Grid[T] {
  count : (Int32, Int32)
  cells : Array[T]
}

///|
/// A grid of `f(i, j)` for every cell; `None` when `count.0·count.1` is past
/// what an array holds, or a count is negative.
pub fn[T] Grid::from_fn(
  count : (Int32, Int32),
  f : (Int32, Int32) -> T,
) -> Grid[T]? {
  guard cells_of(count) is Some(total) else { return None }
  let cu = count.0.max(1)
  Some({ count, cells: Array::makei(total, k => f(k % cu, k / cu)), })
}

///|
/// `count.0·count.1`, `None` when it is past the integers or a count is
/// negative.
fn cells_of(count : (Int32, Int32)) -> Int32? {
  let (u, v) = count
  if u < 0 || v < 0 {
    return None
  }
  let total = u.to_int64() * v.to_int64()
  if total > 0x7fff_ffffL {
    None
  } else {
    Some(total.to_int())
  }
}

///|
/// One row of values along u: `count` is `(cells.length(), 1)` (a curve's
/// control points seen as a net).
pub fn[T] Grid::row(cells : Array[T]) -> Grid[T] {
  { count: (cells.length(), 1), cells, }
}

///|
/// A grid whose caller already holds `count.0·count.1` cells (a checked
/// surface's net).
fn[T] Grid::checked(count : (Int32, Int32), cells : Array[T]) -> Grid[T] {
  { count, cells, }
}

///|
/// Values along u and along v.
pub fn[T] Grid::count(self : Grid[T]) -> (Int32, Int32) {
  self.count
}

///|
pub fn[T] Grid::is_empty(self : Grid[T]) -> Bool {
  self.cells.is_empty()
}

///|
/// Value `(i, j)`, i along u.
pub fn[T] Grid::get(self : Grid[T], i : Int32, j : Int32) -> T? {
  let (cu, cv) = self.count
  if i >= 0 && i < cu && j >= 0 && j < cv {
    self.cells.get(j * cu + i)
  } else {
    None
  }
}

///|
/// The values, u fastest.
pub fn[T] Grid::cells(self : Grid[T]) -> ArrayView[T] {
  self.cells
}

///|
/// The runs along u, one per v index: run `j` holds values `(0, j)`, `(1, j)`, ….
pub fn[T] Grid::lines(self : Grid[T]) -> Array[ArrayView[T]] {
  self.cells.chunks(self.count.0.max(1))
}

///|
/// The grid with u and v swapped: value `(i, j)` becomes value `(j, i)`.
pub fn[T] Grid::transposed(self : Grid[T]) -> Grid[T] {
  let (cu, cv) = self.count
  let cells = []
  for i in 0..<cu {
    for j in 0..<cv {
      if self.get(i, j) is Some(v) {
        cells.push(v)
      }
    }
  }
  { count: (cv, cu), cells, }
}

///|
/// The values to change in place; the grid keeps its shape.
pub fn[T] Grid::cells_mut(self : Grid[T]) -> MutArrayView[T] {
  self.cells.mut_view()
}

///|
/// A grid of `f` of each value; a failure of `f` is the grid's.
pub fn[T, U] Grid::map(self : Grid[T], f : (T) -> U raise?) -> Grid[U] raise? {
  { count: self.count, cells: self.cells.map(f), }
}

///|
/// The grid as rows, one per u index: `rows[i][j]` is value `(i, j)`.
pub fn[T] Grid::to_u_rows(self : Grid[T]) -> Array[Array[T]] {
  let rows : Array[Array[T]] = Array::makei(self.count.0, _ => [])
  for k, v in self.cells {
    rows[k % self.count.0].push(v)
  }
  rows
}

///|
/// A grid from rows, one per u index: `rows[i][j]` is value `(i, j)`. `None`
/// when the rows differ in length, the one check rows from elsewhere need.
pub fn[T] Grid::from_u_rows(rows : ArrayView[Array[T]]) -> Grid[T]? {
  let cv = match rows {
    [first, ..] => first.length()
    [] => 0
  }
  if rows.any(r => r.length() != cv) {
    return None
  }
  let cells = []
  for j in 0..<cv {
    for r in rows {
      cells.push(r[j])
    }
  }
  Some({ count: (rows.length(), cv), cells, })
}
