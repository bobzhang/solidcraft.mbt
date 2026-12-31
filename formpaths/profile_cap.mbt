// The grid of quads that fills a flat ring of controls.
// Ported from solidcore/crates/cad-geom/src/cage_profile/cap.rs.

///|
/// A turn against the ring's direction smaller than this, in radians, is rounding.
const STRAIGHT : Double = 1.0e-9

///|
/// A grid's corner is not put where the ring turns by less than this share of the mean turn of its
/// controls when another grid avoids that: the quad at such a corner is nearly a triangle.
const WEAK : Double = 0.25

///|
/// A grid over a ring of `n` controls.
priv struct Cap {
  /// The controls inside the ring.
  points : Array[@values.Vec3]
  /// Quads running anticlockwise about the ring's normal. An index below `n` is a control of the
  /// ring, and `n` is the first of `points`.
  faces : Array[Array[Int32]]
}

///|
/// The turn from `before` through `at` to `after`, positive anticlockwise about `normal`.
fn turn_about(
  before : @values.Vec3,
  at : @values.Vec3,
  after : @values.Vec3,
  normal : @values.Vec3,
) -> Double {
  let a = at - before
  let b = after - at
  @det.atan2(a.cross(b).dot(normal), a.dot(b))
}

///|
/// The turn of `ring` at each of its controls.
fn turns_of(ring : Array[@values.Vec3], normal : @values.Vec3) -> Array[Double] {
  @geom.Ring::new(ring)
  .corners()
  .map(corner => turn_about(corner.0, corner.1, corner.2, normal))
  .collect()
}

///|
/// Whether a sharp corner of `ring`, which runs anticlockwise about `normal`, turns inward.
fn sharp_corner_turns_inward(
  ring : Array[@values.Vec3],
  sharp : Array[Bool],
  normal : @values.Vec3,
) -> Bool {
  for index, turn in turns_of(ring, normal) {
    if sharp[index] && turn < 0.0 {
      return true
    }
  }
  false
}

///|
/// Fill `ring`, an even number of controls anticlockwise about `normal`, with one grid. The grid has
/// four corners, each a single quad's corner on the ring, and its opposite sides have as many edges
/// as each other. A corner belongs where the ring turns, as at a corner of the profile: the grids are
/// tried from the one with the fewest corners on a stretch that turns by less than `WEAK` of the mean
/// turn, then the squarest, then the one that starts earliest on the ring. The first whose quads are
/// all convex is the cap; `None` when none is.
fn cap_grid(ring : Array[@values.Vec3], normal : @values.Vec3) -> Cap? {
  let count = ring.length()
  let half = count / 2
  if count < 4 || count % 2 != 0 {
    return None
  }
  let turns = turns_of(ring, normal)
  // The controls of a ring that runs once round turn by a full turn in all.
  let weak = WEAK * @values.TAU / count.to_double()
  let layouts = []
  for start in 0..<half {
    for along in 1..<half {
      let mut on_weak = 0
      for corner in [start, start + along, start + half, start + half + along] {
        if turns[corner % count] < weak {
          on_weak += 1
        }
      }
      layouts.push((on_weak, (along - (half - along)).abs(), start, along))
    }
  }
  layouts.sort()
  for layout in layouts {
    let (_, _, start, along) = layout
    if filled(ring, start, along, normal) is Some(cap) {
      return Some(cap)
    }
  }
  None
}

///|
/// The grid whose first corner is the ring's control `start` and whose bottom side runs `along` edges
/// on from it. The controls inside blend the four sides (a bilinearly blended Coons patch). `None`
/// when a quad of it is not convex.
fn filled(
  ring : Array[@values.Vec3],
  start : Int32,
  along : Int32,
  normal : @values.Vec3,
) -> Cap? {
  let count = ring.length()
  let half = count / 2
  let across = half - along
  // The ring's control `steps` on from the grid's first corner.
  let on_ring = (steps : Int32) => (start + steps) % count
  let rim = (steps : Int32) => ring[on_ring(steps)]
  let points = []
  let faces = []
  // The grid's nodes row by row, each row from the grid's left side to its right: the ring runs along
  // the bottom row, up the right side, back along the top row and down the left.
  let nodes : Array[(Int32, @values.Vec3)] = []
  let width = along + 1
  for row in 0..<=across {
    for column in 0..<=along {
      let steps = if row == 0 {
        column
      } else if column == along {
        along + row
      } else if row == across {
        half + along - column
      } else if column == 0 {
        count - row
      } else {
        -1
      }
      if steps >= 0 {
        nodes.push((on_ring(steps), rim(steps)))
      } else {
        let u = column.to_double() / along.to_double()
        let v = row.to_double() / across.to_double()
        let sides = rim(column).scale(1.0 - v) +
          rim(half + along - column).scale(v) +
          rim(count - row).scale(1.0 - u) +
          rim(along + row).scale(u)
        let corners = rim(0).scale((1.0 - u) * (1.0 - v)) +
          rim(along).scale(u * (1.0 - v)) +
          rim(half + along).scale((1.0 - u) * v) +
          rim(half).scale(u * v)
        points.push(sides - corners)
        nodes.push((count + points.length() - 1, sides - corners))
      }
      // The quad this node completes, checked at once: a grid that folds mostly does so in its first
      // row.
      if row > 0 && column > 0 {
        let below = (row - 1) * width + column
        let here = row * width + column
        let quad = [
          nodes[below - 1],
          nodes[below],
          nodes[here],
          nodes[here - 1],
        ]
        if !convex(quad.map(node => node.1), normal) {
          return None
        }
        faces.push(quad.map(node => node.0))
      }
    }
  }
  Some({ points, faces, })
}

///|
/// Whether a flat quad runs anticlockwise about `normal` without a corner that turns back.
fn convex(quad : Array[@values.Vec3], normal : @values.Vec3) -> Bool {
  @geom.Ring::new(quad).area_vector().dot(normal) > 0.0 &&
  turns_of(quad, normal).iter().all(turn => turn >= -STRAIGHT)
}
