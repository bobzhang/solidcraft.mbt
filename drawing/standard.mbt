// Ported from crates/engine/src/cmd/drawing_view.rs (`drawing.view.standard`): the main view of a
// design, those above and beside it and an isometric one, spaced out on a sheet.

///|
/// The standard views at one scale, in two columns and two rows: the size of each one's box, in
/// the order main, top, right and isometric, and the sides the projection puts them on.
priv struct Grid {
  size : Array[Vec2]
  side_left : Bool
  side_below : Bool
}

///|
/// The main column's and the side column's widths.
fn Grid::widths(self : Grid) -> (Double, Double) {
  let s = self.size
  (fmax(s[0].x, s[1].x), fmax(s[2].x, s[3].x))
}

///|
/// The main row's and the side row's heights.
fn Grid::heights(self : Grid) -> (Double, Double) {
  let s = self.size
  (fmax(s[0].y, s[2].y), fmax(s[1].y, s[3].y))
}

///|
/// The columns' widths, left to right.
fn Grid::cols(self : Grid) -> (Double, Double) {
  let (main, side) = self.widths()
  if self.side_left {
    (side, main)
  } else {
    (main, side)
  }
}

///|
/// The rows' heights, bottom to top.
fn Grid::rows(self : Grid) -> (Double, Double) {
  let (main, side) = self.heights()
  if self.side_below {
    (side, main)
  } else {
    (main, side)
  }
}

///|
/// Three gaps: before, between and after.
priv struct Gaps {
  low : Double
  between : Double
  high : Double
}

///|
/// The middle of each view's box with these gaps from `origin`.
fn Grid::middles(
  self : Grid,
  origin : Vec2,
  gx : Gaps,
  gy : Gaps,
) -> Array[Vec2] {
  let (main_col, side_col) = self.widths()
  let (main_row, side_row) = self.heights()
  let size = self.size
  let x0 = origin.x + gx.low
  let y0 = origin.y + gy.low
  let x1 = x0 + self.cols().0 + gx.between
  let y1 = y0 + self.rows().0 + gy.between
  let (main_x0, side_x0) = if self.side_left { (x1, x0) } else { (x0, x1) }
  let (main_y0, side_y0) = if self.side_below { (y1, y0) } else { (y0, y1) }
  let main = vec2(main_x0 + main_col / 2.0, main_y0 + main_row / 2.0)
  let top_y = if self.side_below {
    side_y0 + side_row - size[1].y / 2.0
  } else {
    side_y0 + size[1].y / 2.0
  }
  let right_x = if self.side_left {
    side_x0 + side_col - size[2].x / 2.0
  } else {
    side_x0 + size[2].x / 2.0
  }
  [
    main,
    vec2(main.x, top_y),
    vec2(right_x, main.y),
    vec2(side_x0 + side_col / 2.0, side_y0 + side_row / 2.0),
  ]
}

///|
/// The views' boxes for their middles.
fn Grid::boxes(self : Grid, middles : Array[Vec2]) -> Array[Aabb2] {
  middles.mapi((i, at) => {
    let half = self.size[i].scale(1.0 / 2.0)
    ({ min: at - half, max: at + half, } : Aabb2)
  })
}

///|
/// The views centred in `space`, `between` apart.
fn Grid::centred(self : Grid, space : Aabb2, between : Double) -> Array[Vec2] {
  let (cols, rows) = (self.cols(), self.rows())
  let total = vec2(cols.0 + cols.1 + between, rows.0 + rows.1 + between)
  let gaps : Gaps = { low: 0.0, between, high: 0.0, }
  self.middles(space.center() - total.scale(1.0 / 2.0), gaps, gaps)
}

///|
/// The spare room on an axis shared out: one part, `BETWEEN_PER_EDGE` parts and one part.
fn share(free : Double) -> Gaps {
  let r = BETWEEN_PER_EDGE
  {
    low: free / (2.0 + r),
    between: free * r / (2.0 + r),
    high: free / (2.0 + r),
  }
}

///|
/// The gaps, across and up, that keep `edge` from every view to the border and the title block
/// and twice that between the views; `None` when none do.
fn gaps_for(grid : Grid, room : Room, edge : Double) -> (Gaps, Gaps)? {
  let r = BETWEEN_PER_EDGE
  let space = room.space
  let (cols, rows) = (grid.cols(), grid.rows())
  let free_x = space.size().x - (cols.0 + cols.1)
  let free_y = space.size().y - (rows.0 + rows.1)
  let slack_x = free_x - (2.0 + r) * edge
  let slack_y = free_y - (2.0 + r) * edge
  if !(slack_x >= 0.0 && slack_y >= 0.0) {
    return None
  }
  guard room.inset(edge).block is Some(clear) else {
    return Some((share(free_x), share(free_y)))
  }
  let low = clear.center().y < space.center().y
  let left = clear.center().x < space.center().x
  // The views pressed to the low side or the high side, the slack on the other.
  let pressed = (slack : Double, to_low : Bool) => {
    if to_low {
      ({ low: edge, between: r * edge, high: edge + slack, } : Gaps)
    } else {
      { low: edge + slack, between: r * edge, high: edge, }
    }
  }
  let drawn = (b : Aabb2) => b.size().x > 0.0 && b.size().y > 0.0
  // Up or down: the gap at the block's side grows until every view level with it clears it.
  let mut short = 0.0
  for
    b in grid.boxes(
      grid.middles(space.min, share(free_x), pressed(slack_y, low)),
    ) {
    if drawn(b) && b.max.x > clear.min.x && b.min.x < clear.max.x {
      short = fmax(
        short,
        if low {
          clear.max.y - b.min.y
        } else {
          b.max.y - clear.min.y
        },
      )
    }
  }
  if short <= slack_y {
    // At least so much on the block's side, the rest shared between and beyond.
    let near = fmax(share(free_y).low, edge + short)
    let rest = free_y - near
    let between = rest * r / (1.0 + r)
    let far = rest / (1.0 + r)
    return Some(
      (
        share(free_x),
        if low {
          { low: near, between, high: far, }
        } else {
          { low: far, between, high: near, }
        },
      ),
    )
  }
  // Or sideways, away from the block.
  let mut past = @double.neg_infinity
  for
    b in grid.boxes(
      grid.middles(space.min, pressed(slack_x, !left), share(free_y)),
    ) {
    if drawn(b) && b.max.y > clear.min.y && b.min.y < clear.max.y {
      past = fmax(
        past,
        if left {
          clear.max.x - b.min.x
        } else {
          b.max.x - clear.min.x
        },
      )
    }
  }
  if !(past <= 0.0) {
    return None
  }
  let far = fmin(share(free_x).low, edge - past / (1.0 + r))
  let near = free_x - (1.0 + r) * far
  Some(
    (
      if left {
        { low: near, between: r * far, high: far, }
      } else {
        { low: far, between: r * far, high: near, }
      },
      share(free_y),
    ),
  )
}

///|
/// Each view's middle with the largest gap the room allows; `None` when it is under `floor`.
fn spread(grid : Grid, room : Room, floor : Double) -> Array[Vec2]? {
  let mut fits = 0.0
  let mut too_big = fmin(room.space.size().x, room.space.size().y)
  if gaps_for(grid, room, fits) is None {
    return None
  }
  for _ in 0..<50 {
    let mid = (fits + too_big) / 2.0
    if gaps_for(grid, room, mid) is Some(_) {
      fits = mid
    } else {
      too_big = mid
    }
  }
  guard gaps_for(grid, room, fmax(fits, floor)) is Some((gx, gy)) else {
    return None
  }
  // The gap between the views on an axis is at most twice the other's.
  let capped = (g : Gaps, between : Double) => {
    let freed = fmax(g.between - between, 0.0)
    let outside = g.low + g.high
    let low = if outside > 0.0 { freed * g.low / outside } else { freed / 2.0 }
    (
      {
        low: g.low + low,
        between: g.between - freed,
        high: g.high + freed - low,
      } : Gaps)
  }
  Some(
    grid.middles(
      room.space.min,
      capped(gx, MAX_GAP_RATIO * gy.between),
      capped(gy, MAX_GAP_RATIO * gx.between),
    ),
  )
}

///|
/// The views `between` apart and centred above or below the title block, else beside it.
fn packed(grid : Grid, room : Room, between : Double) -> Array[Vec2]? {
  let (cols, rows) = (grid.cols(), grid.rows())
  let group = vec2(cols.0 + cols.1 + between, rows.0 + rows.1 + between)
  let rooms = match room.block {
    None => [room.space]
    Some(_) => room.off_block()
  }
  rooms
  .iter()
  .find_first(r => r.size().x >= group.x && r.size().y >= group.y)
  .map(r => grid.centred(r, between))
}

///|
/// The drawing with the standard views of its design on a sheet: the main view, those above and
/// to the right of it (below and to the left in first angle) and an isometric one. With no scale
/// they take the largest preset one that leaves room round them. Gives the main view's id too.
pub fn Drawing::add_standard(
  self : Drawing,
  sheet : UInt64,
  direction : NamedView,
  scale : Scale?,
  bodies : Bodies,
  ids : IdSource,
) -> (Drawing, UInt64) raise DrawingError {
  guard self.sheet(sheet) is Some(on) else {
    raise Invalid("no sheet \{encode_id(sheet)}")
  }
  guard self.sources is [{ id: source, .. }, ..] else {
    raise Invalid("the drawing draws no design")
  }
  let paper = on.paper.size_mm()
  let middle = paper.scale(0.5)
  let (top_side, right_side, diagonal) : (ProjectedSide, ProjectedSide, String) = match
    self.projection {
    Third => (Above, Right, "above_right")
    First => (Below, Left, "below_left")
  }
  let used = Set::from_array(self.ids())
  let made = Array::makei(4, _ => {
    let id = ids.next(used)
    used.insert(id)
    id
  })
  let main = made[0]
  let none = Json::object(Map([]))
  let views = (scale : Scale, at : Array[Vec2]) => {
    let projected = (i : Int32, side : ProjectedSide) => {
      view_json(
        made[i],
        sheet,
        {
          "projected": {
            "parent": id_json(main),
            "side": Json::string(side.name()),
          },
        },
        Aligned(side.along(at[i])),
        none,
      )
    }
    self.with_views([
      view_json(
        main,
        sheet,
        {
          "base": {
            "source": id_json(source),
            "view": Json::string(direction.name()),
          },
        },
        At(at[0]),
        { ..ViewSettings::none(), scale: Some(scale), }.write(Map([])),
      ),
      projected(1, top_side),
      projected(2, right_side),
      view_json(
        made[3],
        sheet,
        {
          "pictorial": {
            "parent": id_json(main),
            "diagonal": Json::string(diagonal),
          },
        },
        At(at[3]),
        none,
      ),
    ])
  }
  // Measured at 1:1 round the sheet's middle: each view's size and how far its box's middle is
  // from its centre.
  let staged = views(Scale::new(1.0, 1.0), [middle, middle, middle, middle])
  let size = []
  let off = []
  for id in made {
    let b = staged.boundary(id, bodies)
    size.push(b.size())
    off.push(b.center() - staged.view_centre(id))
  }
  let room = self.room(on)
  let grid = (factor : Double) => {
    (
      {
        size: size.map(s => s.scale(factor)),
        side_left: right_side is Left,
        side_below: top_side is Below,
      } : Grid)
  }
  let centres = (factor : Double, middles : Array[Vec2]) => {
    middles.mapi((i, at) => at - off[i].scale(factor))
  }
  if scale is Some(scale) {
    let factor = scale.factor()
    let middles = match spread(grid(factor), room, 0.0) {
      Some(middles) => middles
      None => grid(factor).centred(room.space, ROW_MM * BETWEEN_PER_EDGE)
    }
    return (views(scale, centres(factor, middles)), main)
  }
  // The views at a scale, when they stay in the room.
  let place = (scale : Scale, middles : Array[Vec2]) => {
    try views(scale, centres(scale.factor(), middles)) catch {
      _ => None
    } noraise {
      staged => {
        let mut inside = true
        for id in made {
          inside = inside && room.holds(staged.boundary(id, bodies))
        }
        if inside {
          Some(staged)
        } else {
          None
        }
      }
    }
  }
  let presets = preset_scales
    .iter()
    .filter(s => grid(s.factor()).size[0].x <= MAX_VIEW_SHARE * paper.x)
    .collect()
  // Packed with no room round them they set how small the views may go.
  let mut tight = None
  for scale in presets {
    if packed(grid(scale.factor()), room, DEFAULT_GAP_MM) is Some(middles) &&
      place(scale, middles) is Some(staged) {
      tight = Some((scale, staged))
      break
    }
  }
  let least = match tight {
    Some((scale, _)) => ALLOWED_SHRINK * scale.factor()
    None => 0.0
  }
  for scale in presets {
    if scale.factor() + EPS < least {
      break
    }
    if spread(grid(scale.factor()), room, ROW_MM) is Some(middles) &&
      place(scale, middles) is Some(staged) {
      return (staged, main)
    }
  }
  match tight {
    Some((_, staged)) => (staged, main)
    None =>
      raise Invalid(
        "the views fit the sheet's drawing area, even \{DEFAULT_GAP_MM} mm apart with no room round them, at no preset scale from \{preset_scales[0]} to \{preset_scales[preset_scales.length() - 1]}: give a scale, a smaller gap_mm or a larger sheet",
      )
  }
}
