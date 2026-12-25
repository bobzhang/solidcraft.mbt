// The points and lines a wall scan is asked about over a rectangular plate with round or slotted holes.
// Ported from `solidcore/crates/cad-geom/src/plate_samples.rs`, its test included.

///|
/// Points round each hole's rim.
const RIM : Int32 = 16

///|
/// The farthest apart the points along a slot's straight sides lie, mm.
const SIDE_STEP : Double = 5.0

///|
/// How far inside the hole's edge its rim points lie, mm (at most half its radius), so an existing hole
/// of exactly its size reads open rather than grazing that hole's wall.
const RIM_INSET : Double = 0.05

///|
/// The widest spacing of the grid over the plate, mm.
const GRID_SPACING : Double = 20.0

///|
/// The most grid intervals along each side of the plate.
const PLATE_GRID : Int32 = 15

///|
/// The plate's own scan lines each way, evenly through it.
const PLATE_LINES : Int32 = 4

///|
/// What a plate's wall scan asks about.
pub(all) struct PlateSamples {
  /// Per hole its centre, rim and slot sides, then the grid.
  points : Array[@values.Vec2]
  /// Each hole's points, from the first to before the second, in `points`.
  holes : Array[(Int32, Int32)]
  /// The grid's.
  plate : (Int32, Int32)
  /// The plate's outline, the corner chamfers cut.
  outline : Array[@values.Vec2]
  /// Lines across the plate, then up it, inside its outline.
  lines : Array[(@values.Vec2, @values.Vec2)]
}

///|
fn whole_steps(x : Double, lo : Int32, hi : Int32) -> Int32 {
  // a cast from Rust's `f64` stops at the ends of its range
  if !(x > lo.to_double()) {
    lo
  } else if x >= hi.to_double() {
    hi
  } else {
    x.to_int()
  }
}

///|
/// The points and lines over plate `p`, whose bounds, corner chamfer, hole and slot it takes. Per hole
/// its centre, 16 points round its rim and, for a slot, points along its straight sides at most 5 mm
/// apart, as many as `cap` points in all leaves; then a grid at most 20 mm apart with its edges on the
/// plate's, the chamfered corners left out; and 4 lines each way.
pub fn plate_samples(
  p : PlateNums,
  holes : Array[HoleAt],
  cap : Int32,
) -> PlateSamples {
  let { x0, x1, y0, y1, slot, .. } = p
  let r = p.hole / 2.0
  let rim = r - fmin(RIM_INSET, r / 2.0)
  let points = []
  let ranges = []
  // What the slots' sides may ask, each side of each hole alike, within the cap after the holes'
  // centres and rims and the grid: long slots with many holes are sampled sparser.
  let fixed = holes.length() * (1 + RIM) + (PLATE_GRID + 1) * (PLATE_GRID + 1)
  let left = if cap > fixed { cap - fixed } else { 0 }
  let sides = if holes.is_empty() { 1 } else { 2 * holes.length() }
  let per_side = left / sides
  for h in holes {
    let (a, b) = slot_ends(h, slot)
    let start = points.length()
    points.push(@values.vec2(h.x, h.y))
    for i in 0..<RIM {
      let t = @values.TAU * i.to_double() / RIM.to_double()
      let (c, s) = (@det.cos(t), @det.sin(t))
      // The half circle round the slot end the direction points to.
      let end = if (if h.vertical { s } else { c }) >= 0.0 { b } else { a }
      points.push(@values.vec2(end.x + rim * c, end.y + rim * s))
    }
    if slot > 0.0 {
      let side = if h.vertical {
        @values.vec2(rim, 0.0)
      } else {
        @values.vec2(0.0, rim)
      }
      let n = whole_steps((slot / SIDE_STEP).ceil(), 2, cap)
      let n = if n > per_side + 1 { per_side + 1 } else { n }
      for i in 1..<n {
        let t = i.to_double() / n.to_double()
        let on = @values.vec2(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t)
        points.push(on + side)
        points.push(on - side)
      }
    }
    ranges.push((start, points.length()))
  }
  let c = fmax(p.corner, 0.0)
  let steps = (span : Double) => {
    whole_steps((span / GRID_SPACING).ceil(), 1, PLATE_GRID)
  }
  let (nx, ny) = (steps(x1 - x0), steps(y1 - y0))
  let start = points.length()
  for i in 0..<=nx {
    for j in 0..<=ny {
      let x = x0 + (x1 - x0) * i.to_double() / nx.to_double()
      let y = y0 + (y1 - y0) * j.to_double() / ny.to_double()
      let corner = [x - x0, x1 - x].any(dx => {
        [y - y0, y1 - y].any(dy => dx + dy < c)
      })
      if !corner {
        points.push(@values.vec2(x, y))
      }
    }
  }
  let plate = (start, points.length())
  // Lines evenly through the plate each way, short of the chamfered corners.
  let at = (lo : Double, hi : Double, i : Int32) => {
    lo + (hi - lo) * (2 * i + 1).to_double() / (2 * PLATE_LINES).to_double()
  }
  let cut = (lo : Double, hi : Double, s : Double) => {
    fmax(c - fmin(s - lo, hi - s), 0.0)
  }
  let lines = []
  for i in 0..<PLATE_LINES {
    let s = at(y0, y1, i)
    let k = cut(y0, y1, s)
    lines.push((@values.vec2(x0 + k, s), @values.vec2(x1 - k, s)))
  }
  for i in 0..<PLATE_LINES {
    let s = at(x0, x1, i)
    let k = cut(x0, x1, s)
    lines.push((@values.vec2(s, y0 + k), @values.vec2(s, y1 - k)))
  }
  let outline = if c > 0.0 {
    [
      @values.vec2(x0 + c, y0),
      @values.vec2(x1 - c, y0),
      @values.vec2(x1, y0 + c),
      @values.vec2(x1, y1 - c),
      @values.vec2(x1 - c, y1),
      @values.vec2(x0 + c, y1),
      @values.vec2(x0, y1 - c),
      @values.vec2(x0, y0 + c),
    ]
  } else {
    [
      @values.vec2(x0, y0),
      @values.vec2(x1, y0),
      @values.vec2(x1, y1),
      @values.vec2(x0, y1),
    ]
  }
  { points, holes: ranges, plate, outline, lines, }
}
