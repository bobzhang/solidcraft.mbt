// Ported from crates/geom/src/paper/grid.rs: a scene on a writer's number grid, the one walk
// every writer formats, so each format draws the same joints, closures and merges.

///|
/// The largest number put on a grid, in millimetres either way.
const MAX_NUMBER_MM : Double = 9.0e9

///|
/// Pieces ending this many steps or fewer from where the path is are merged into the next.
const SLIVER_STEPS : Int64 = 10

///|
/// How far a conic's or a higher Bézier's cubics may be from it before rounding, in millimetres.
const CURVE_ERROR_MM : Double = 1.0e-4

///|
/// The most pieces a scene makes on a grid.
const MAX_GRID_PIECES : Int32 = 4_194_304

///|
/// `v` millimetres as whole steps of `per_mm` to the millimetre, halves away from zero.
fn steps(per_mm : Double, v : Double) -> Int64 raise DrawingError {
  let n = (v * per_mm).abs()
  // Halves away from zero, without the error of adding a half to the number below it.
  let whole = n.floor()
  let n = if n - whole >= 0.5 { whole + 1.0 } else { whole }
  paper_require(
    n <= MAX_NUMBER_MM * per_mm,
    "a number too large (or not a number) for the grid",
  )
  if v < 0.0 {
    -n.to_int64()
  } else {
    n.to_int64()
  }
}

///|
type GridPoint = (Int64, Int64)

///|
/// One piece of a path on the grid, from where the path is to `to`.
priv enum GridPiece {
  LineTo(GridPoint)
  /// An arc of about a quarter turn, clockwise (y up) when `clockwise`.
  ArcTo(radius~ : Int64, clockwise~ : Bool, to~ : GridPoint)
  CubicTo(GridPoint, GridPoint, GridPoint)
  /// A parabola with its control point.
  QuadraticTo(GridPoint, GridPoint)
}

///|
/// A path on the grid. A closed one ends on `start`, its closing line left to the writer.
priv struct GridPath {
  start : GridPoint
  pieces : Array[GridPiece]
  closed : Bool
}

///|
/// A scene being put on a grid.
priv struct GridWalk {
  per_mm : Double
  mut placed : Int32
}

///|
fn GridWalk::point(self : GridWalk, p : Vec2) -> GridPoint raise DrawingError {
  (steps(self.per_mm, p.x), steps(self.per_mm, p.y))
}

///|
/// `segs` on the grid, `None` when it has no pieces.
fn GridWalk::path(
  self : GridWalk,
  segs : Array[Seg2],
  closed : Bool,
) -> GridPath? raise DrawingError {
  guard segs.get(0) is Some(first) else { return None }
  let start = self.point(first.start())
  let pieces : Array[GridPiece] = []
  let mut at = start
  let merged = (end : GridPoint, keep : Bool) => {
    if keep {
      end == at
    } else {
      let (dx, dy) = (end.0 - at.0, end.1 - at.1)
      dx.abs() <= SLIVER_STEPS &&
      dy.abs() <= SLIVER_STEPS &&
      dx * dx + dy * dy <= SLIVER_STEPS * SLIVER_STEPS
    }
  }
  let count = segs.length()
  for i, seg in segs {
    let last = i == count - 1
    let closing = closed && last
    if closing && seg is Line(..) {
      break
    }
    let end = if closing { start } else { self.point(seg.end()) }
    match seg {
      Line(..) =>
        if !merged(end, last) {
          pieces.push(LineTo(end))
          at = end
        }
      Arc(center~, radius~, start~, sweep~) => {
        let r = steps(self.per_mm, radius)
        let ends = arc_pieces(center, radius, start, sweep)
        for k, p in ends {
          let final_piece = k == ends.length() - 1
          let to = if final_piece { end } else { self.point(p) }
          if !merged(to, last && final_piece) {
            pieces.push(ArcTo(radius=r, clockwise=sweep < 0.0, to~))
            at = to
          }
        }
      }
      Cubic(p1~, p2~, ..) => {
        pieces.push(CubicTo(self.point(p1), self.point(p2), end))
        at = end
      }
      Conic(apex~, w~, ..) if (w - 1.0).abs() <= 1.0e-12 => {
        pieces.push(QuadraticTo(self.point(apex), end))
        at = end
      }
      Conic(..) | Bezier(_) => {
        let cubics = cubic_pieces(seg, CURVE_ERROR_MM)
        for k, cubic in cubics {
          guard cubic is Cubic(p1~, p2~, p3~, ..) else { continue }
          let to = if k == cubics.length() - 1 { end } else { self.point(p3) }
          pieces.push(CubicTo(self.point(p1), self.point(p2), to))
          at = to
        }
      }
    }
  }
  self.placed += pieces.length()
  paper_require(
    self.placed <= MAX_GRID_PIECES,
    "a sheet's lines, fills and letters are more than 4,194,304 pieces on paper: put some of them (its text, most likely) on another sheet",
  )
  Some({ start, pieces, closed, })
}

///|
fn at_least_one(n : Int64) -> Int64 {
  if n == 0L {
    1L
  } else {
    n
  }
}

///|
/// A stroke's dash pattern on the grid, to stroke with round caps: the lengths, where a dash
/// may be 0 (a dot), and the phase.
fn GridWalk::dashes(
  self : GridWalk,
  pattern : Dashes,
  width : Double,
) -> (Array[Int64], Int64) raise DrawingError {
  let d = pattern.under_round_caps(width)
  let lengths : Array[Int64] = []
  let mut period = 0L
  for i, l in d.lengths {
    let n = steps(self.per_mm, l)
    let n = if i % 2 == 0 { n } else { at_least_one(n) }
    lengths.push(n)
    period += n
  }
  (lengths, steps(self.per_mm, d.phase) % period)
}
