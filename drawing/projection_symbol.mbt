// Ported from crates/doc/src/drawing/projection_symbol.rs: the projection symbol of a title block
// (ISO 5456-2), a truncated cone and the cone seen end on.

///|
/// The symbol `h` across the cone's smaller end, centred on `centre`, its centre lines `width`
/// wide. The centre lines come first, so the outlines are drawn over them.
fn projection_symbol(
  projection : Projection,
  h : Double,
  centre : Vec2,
  width : Double,
) -> Array[Item] {
  let past = h / 4.0
  let left = centre.x - (4.0 * h + h) / 2.0
  let (cone_at, circles_at) = match projection {
    First => (left, left + 3.0 * h + h)
    Third => (left + 2.0 * h + h, left + h)
  }
  let y = centre.y
  let corners = [
    vec2(cone_at, y - h / 2.0),
    vec2(cone_at + 2.0 * h, y - h),
    vec2(cone_at + 2.0 * h, y + h),
    vec2(cone_at, y + h / 2.0),
  ]
  let cone = corners.mapi((i, a) => {
    Seg2::Line(a~, b=corners[(i + 1) % corners.length()])
  })
  let center = vec2(circles_at, y)
  let stroke = (path : Array[Seg2]) => {
    Item::Stroke(path~, closed=true, width=h / 10.0, pattern=None)
  }
  let circle = (radius : Double) => {
    [
      Seg2::Arc(center~, radius~, start=0.0, sweep=PI),
      Arc(center~, radius~, start=PI, sweep=PI),
    ]
  }
  let centre_line = (a : Vec2, b : Vec2, at : Double) => {
    Item::Stroke(
      path=[Line(a~, b~)],
      closed=false,
      width~,
      pattern=Some(chain(width, at)),
    )
  }
  [
    centre_line(
      vec2(left - past, y),
      vec2(left + 4.0 * h + h + past, y),
      circles_at - (left - past),
    ),
    centre_line(
      vec2(circles_at, y - h - past),
      vec2(circles_at, y + h + past),
      h + past,
    ),
    stroke(cone),
    stroke(circle(h)),
    stroke(circle(h / 2.0)),
  ]
}

///|
/// The pattern of a chain line `d` wide with the middle of a long dash `at` along its path.
fn chain(d : Double, at : Double) -> Dashes {
  let long = 24.0 * d
  let period = long + 7.0 * d
  let phase = rem_euclid(long / 2.0 - at, period)
  {
    lengths: [long, 3.0 * d, d, 3.0 * d],
    phase: if phase < period {
      phase
    } else {
      0.0
    },
  }
}
