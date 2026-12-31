// Where the opening under a new face is on the patches fitted to a refined Form. Ported from
// `crates/doc/src/forms/edge_curve.rs`.

///|
/// A part of an edge that is on one patch.
pub struct RimPiece {
  /// The number of the patch in the fit.
  patch : Int32
  /// Which part of the edge, 0 at its lower point.
  range : (Double, Double)
  /// Where it starts and ends in the patch's own parameters.
  uv : ((Double, Double), (Double, Double))
}

///|
/// The pieces of each side of an opening, from the lower point of the side on. `trimmed` says that
/// the patches are those of the base, not of the finest cage.
pub fn Definition::rim_pieces(
  self : Definition,
  fit : Fit,
  cap : QuadCap,
  trimmed~ : Bool,
) -> Array[Array[RimPiece]] raise FormError {
  let hierarchy = match self.hierarchy {
    Some(hierarchy) => hierarchy
    None => refuse("quad cap preparation requires a refined Form")
  }
  let layout = hierarchy.layout()
  let paths = cap.sides.map(side => {
    let (a, b) = @cmp.minmax(side.edge.0, side.edge.1)
    guard layout.path(a, b) is Some(path) else {
      refuse("select a visible logical edge")
    }
    path
  })
  let charts = self.cage.edge_charts(
    paths,
    i => layout.owners[i] >= 0,
    if trimmed {
      hierarchy.root_charts()
    } else {
      i => (i, unit_corners)
    },
  )
  charts.map(charts => {
    let pieces : Array[RimPiece] = []
    for chart in charts {
      for i, patch in fit.charts {
        guard patch.face == chart.face &&
          chart.overlap(patch) is Some((low, high)) else {
          continue
        }
        let (a, b) = chart.range
        let ((u0, u1), (v0, v1)) = fit.patches[i].domain()
        let place = (t : Double) => {
          let (u, v) = chart.place(patch, t)
          (u0 * (1.0 - u) + u1 * u, v0 * (1.0 - v) + v1 * v)
        }
        pieces.push({
          patch: i,
          range: (a + (b - a) * low, a + (b - a) * high),
          uv: (place(low), place(high)),
        })
      }
    }
    pieces.sort_by((a, b) => a.range.0.compare(b.range.0))
    let mut end = 0.0
    for piece in pieces {
      if piece.range.0 > end + 1.0e-12 {
        deny("fitted source edge has a missing parameter interval")
      }
      end = @cmp.maximum(end, piece.range.1)
    }
    if end < 1.0 - 1.0e-12 {
      deny("fitted source edge is incomplete")
    }
    pieces
  })
}
