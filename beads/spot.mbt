// The bodies of one spot weld through a stack of sheets: marks on the outer faces, a ball or a pin
// between them. They are for the eye only. Ported from `crates/feature-weld/src/weld_spot.rs`.

///|
/// The top of a spot's marks: how high off the face it stands, as shares of the diameter.
priv enum MarkTop {
  Level(Double)
  /// A sphere's cap, so high at the rim and in the middle.
  Dish(rim~ : Double, middle~ : Double)
}

///|
/// What a spot is drawn with, every size a share of its diameter.
priv struct SpotStyle {
  /// Three rings on each outer face, by their outer diameters.
  marks : (Double, Double, Double)
  /// The upper marks' top, and the lower ones'.
  top : (MarkTop, MarkTop)
  ball : Double?
  /// The marks only on a face the ball doesn't reach.
  where_hidden : Bool
  /// A pin's diameter, and how deep its ends are dished as a share of the sheet.
  pin : (Double, Double?)?
}

///|
/// The style of a named look; `dimple` is a projection's, pressed into the first sheet.
fn SpotStyle::of(look : String) -> SpotStyle {
  let plain : SpotStyle = {
    marks: (0.55, 1.0, 1.05),
    top: (Level(0.006), Level(0.006)),
    ball: None,
    where_hidden: false,
    pin: None,
  }
  let dished = Dish(rim=0.04, middle=0.004)
  match look {
    "ball" => { ..plain, ball: Some(1.0), where_hidden: true, }
    "marks_ball" => { ..plain, ball: Some(0.6), }
    "marks_pin" => { ..plain, pin: Some((0.55, None)), }
    "pin" => { ..plain, pin: Some((1.0, Some(0.3))), }
    "dent" => { ..plain, top: (dished, dished), }
    "dimple" => { ..plain, top: (Level(0.006), dished), }
    _ => plain
  }
}

///|
/// The same with the outer ring held to the room there is to the faces' edges.
fn SpotStyle::within(
  self : SpotStyle,
  diameter : Double,
  room : Double,
) -> SpotStyle {
  let (core, band, edge) = self.marks
  { ..self, marks: (core, band, edge.min(2.0 * room / diameter).max(band)), }
}

///|
/// Where a spot sits: on the face between the first two sheets, its line from the first into the
/// next.
priv struct SpotFrame {
  at : Vec3
  normal : Vec3
}

///|
/// Every size of a spot along its line: the face between the first two sheets at 0, the outer faces
/// at `upper` and `-lower`.
priv struct SpotLayout {
  upper : Double
  lower : Double
  /// Where the ball is centred.
  ball_at : Double
  /// The radii of the marks' rings.
  rings : FixedArray[Double]
  /// The upper marks' top, and the lower ones'.
  top : (MarkTop, MarkTop)
  /// Whether the upper and the lower face are marked.
  marked : (Bool, Bool)
  ball : Double?
  /// A pin's radius, and how deep its upper and lower ends are dished.
  pin : (Double, Double?, Double?)?
}

///|
/// How far from the origin a model reaches.
const FARTHEST = 1.0e7

///|
/// The sizes of a spot of `diameter` through sheets this thick, `gaps` apart.
fn SpotLayout::of(
  at : Vec3,
  thicknesses : Array[Double],
  gaps : Array[Double],
  diameter : Double,
  style : SpotStyle,
) -> SpotLayout raise Refusal {
  if thicknesses.length() < 2 {
    refuse("fewer than two sheets")
  }
  if !thicknesses.iter().all(t => t.is_finite() && t > 0.0) {
    refuse("a sheet thickness that is not finite and positive")
  }
  if !(diameter.is_finite() && diameter > 0.0) {
    refuse("a spot diameter that is not finite and positive")
  }
  if style.ball is Some(_) && thicknesses.length() > 2 {
    refuse("a spot ball on more than two sheets")
  }
  let first = thicknesses[0]
  let last = thicknesses[thicknesses.length() - 1]
  let sum = (xs : ArrayView[Double]) => xs.fold(init=0.0, (a, b) => a + b)
  let upper = sum(thicknesses[1:]) + sum(gaps)
  let ball_at = gaps.get(0).unwrap_or(0.0) / 2.0
  let ball = style.ball.map(b => b * diameter / 2.0)
  let hidden = (t : Double) => !(style.where_hidden && ball is Some(r) && r > t)
  let (core, band, edge) = style.marks
  let rings : FixedArray[Double] = [
    0.0,
    core * diameter / 2.0,
    band * diameter / 2.0,
    edge * diameter / 2.0,
  ]
  if rings[3] - rings[2] < ZONE {
    rings[3] = rings[2]
  }
  let top = (top : MarkTop) => {
    match top {
      Level(h) => MarkTop::Level(h * diameter)
      Dish(rim~, middle~) => Dish(rim=rim * diameter, middle=middle * diameter)
    }
  }
  let out : SpotLayout = {
    upper,
    lower: first,
    ball_at,
    rings,
    top: (top(style.top.0), top(style.top.1)),
    marked: (hidden(upper - ball_at), hidden(first + ball_at)),
    ball,
    pin: style.pin.map(p => {
      let r = p.0 * diameter / 2.0
      let end = (t : Double) => p.1.map(f => (f * t).min(r))
      (r, end(last), end(first))
    }),
  }
  out.check(at, thicknesses)
  out
}

///|
/// Refuses sizes a model can't hold.
fn SpotLayout::check(
  self : SpotLayout,
  at : Vec3,
  thicknesses : Array[Double],
) -> Unit raise Refusal {
  let lengths = [
    self.lower,
    ..thicknesses,
    self.rings[1],
    self.rings[2] - self.rings[1],
    self.rings[3],
  ]
  if self.rings[3] > self.rings[2] {
    lengths.push(self.rings[3] - self.rings[2])
  }
  for top in [self.top.0, self.top.1] {
    match top {
      Level(h) => lengths.push(h)
      Dish(rim~, middle~) => lengths.append([rim, middle, rim - middle])
    }
  }
  if self.ball is Some(r) {
    lengths.push(r)
  }
  if self.pin is Some((r, a, b)) {
    lengths.push(r)
    for end in [a, b] {
      if end is Some(c) {
        lengths.push(c)
      }
    }
  }
  let largest = lengths.fold(init=self.upper.abs(), (a, b) => a.max(b))
  let reach = at.x.abs().max(at.y.abs()).max(at.z.abs()) + largest
  if !(reach <= FARTHEST) {
    refuse(
      "a spot diameter or sheet so large that the spot passes the model's size limit",
    )
  }
  if self.upper < ZONE {
    refuse(
      "a spot fit whose overlaps put the last sheet's outer face inside the first sheet",
    )
  }
  if self.pin is Some((_, a, b)) &&
    self.upper - a.unwrap_or(0.0) - (b.unwrap_or(0.0) - self.lower) < ZONE {
    refuse("a spot pin whose dished ends meet or cross on its axis")
  }
  if lengths.iter().any(l => l < ZONE) {
    refuse(
      "a spot diameter or sheet so small that a piece of the spot is thinner than the zone tolerance",
    )
  }
}

///|
/// The directions square to a spot's line its half sections are drawn along.
fn beside_line(n : Vec3) -> Vec3 {
  across(vec3(1.0, 0.0, 0.0), n).unwrap_or(vec3(0.0, 1.0, 0.0))
}

///|
/// The body a half section turned round the line at `at` along `n` makes; x out from the line, y
/// along it.
fn turned_round(at : Vec3, n : Vec3, segs : Array[Seg2]) -> Part raise Refusal {
  let area = segs.fold(init=0.0, (sum, seg) => {
    match seg {
      Line(a~, b~) => sum + a.x * b.y - a.y * b.x
      Arc(center~, radius~, start~, sweep~) => {
        let end = start + sweep
        let (a, b) = (
          (@det.cos(start), @det.sin(start)),
          (@det.cos(end), @det.sin(end)),
        )
        sum +
        radius * radius * sweep +
        radius * (center.x * (b.1 - a.1) - center.y * (b.0 - a.0))
      }
      _ => sum
    }
  })
  let segs = if area >= 0.0 {
    segs
  } else {
    segs
    .rev()
    .map(seg => {
      match seg {
        Line(a~, b~) => Line(a=b, b=a)
        Arc(center~, radius~, start~, sweep~) =>
          Arc(center~, radius~, start=start + sweep, sweep=-sweep)
        other => other
      }
    })
  }
  Part::new(
    "",
    made(() => {
      @primitives.revolve_region(
        { origin: at, x: beside_line(n), y: n, },
        { outer: { segs, }, holes: [], },
        { x: 0.0, y: 0.0, },
        { x: 0.0, y: 1.0, },
        2.0 * PI,
      ).brep
    }),
  )
}

///|
/// The part of a circle round (0, `centre`) from distance `a` to distance `b` off the line, on the
/// side of the centre that `away` points to.
fn dish_arc(
  centre : Double,
  radius : Double,
  away : Double,
  a : Double,
  b : Double,
) -> Seg2 {
  let angle = (x : Double) => {
    let y = away * (radius * radius - x * x).max(0.0).sqrt()
    @det.atan2(y, x)
  }
  Arc(
    center={ x: 0.0, y: centre, },
    radius~,
    start=angle(a),
    sweep=angle(b) - angle(a),
  )
}

///|
/// How far from its centre a dish `deep` and `half` wide each way is round.
fn dish_radius(half : Double, deep : Double) -> Double {
  (half * half + deep * deep) / (2.0 * deep)
}

///|
/// The cylinder round the line at `at` along `n`, `from` to `to` along it.
fn column(
  at : Vec3,
  n : Vec3,
  radius : Double,
  from : Double,
  to : Double,
) -> Part raise Refusal {
  Part::new(
    "",
    made(() => {
      @primitives.make_cylinder(at + n.scale(from), n, radius, to - from).brep
    }),
  )
}

///|
fn sphere(centre : Vec3, radius : Double) -> Part raise Refusal {
  Part::new("", made(() => @primitives.make_sphere(centre, radius).brep))
}

///|
/// The spot's bodies between and on flat sheets; its upper marks on `tilted`, where the last
/// sheet's outer face leans.
fn SpotLayout::pieces(
  self : SpotLayout,
  frame : SpotFrame,
  tilted : SpotFrame?,
) -> Array[Part] raise Refusal {
  let out = []
  let { at, normal: n, } = frame
  if self.ball is Some(r) {
    let ball = sphere(at + n.scale(self.ball_at), r)
    out.push(
      if r > self.upper - self.ball_at || r > self.lower + self.ball_at {
        match
          combined(
            ball,
            column(at, n, 2.0 * r, -self.lower, self.upper),
            Intersection,
          ) {
          Some(cut) => cut
          None =>
            refuse("a spot ball that came out empty between the outer faces")
        }
      } else {
        ball
      },
    )
  }
  if self.pin is Some((r, top, bottom)) {
    let (hi, lo) = (self.upper, -self.lower)
    let segs : Array[Seg2] = [Line(a={ x: r, y: lo, }, b={ x: r, y: hi, })]
    let (high, low) = (hi - top.unwrap_or(0.0), lo + bottom.unwrap_or(0.0))
    segs.push(
      match top {
        None => Line(a={ x: r, y: hi, }, b={ x: 0.0, y: hi, })
        Some(c) => {
          let round = dish_radius(r, c)
          dish_arc(high + round, round, -1.0, r, 0.0)
        }
      },
    )
    segs.push(Line(a={ x: 0.0, y: high, }, b={ x: 0.0, y: low, }))
    segs.push(
      match bottom {
        None => Line(a={ x: 0.0, y: lo, }, b={ x: r, y: lo, })
        Some(c) => {
          let round = dish_radius(r, c)
          dish_arc(low - round, round, 1.0, 0.0, r)
        }
      },
    )
    out.push(turned_round(at, n, segs))
  }
  let above = match tilted {
    Some(face) => (face, 0.0)
    None => (frame, self.upper)
  }
  for
    side in [
      (above, 1.0, self.marked.0, self.top.0),
      ((frame, -self.lower), -1.0, self.marked.1, self.top.1),
    ] {
    let ((place, face), up, drawn, top) = side
    if drawn {
      for i in 0..<3 {
        let (a, b) = (self.rings[i], self.rings[i + 1])
        if b > a {
          out.push(
            turned_round(
              place.at,
              place.normal,
              ring_section(top, self.rings[3], face, up, a, b),
            ),
          )
        }
      }
    }
  }
  out
}

///|
/// Half the section of a mark's ring from `a` to `b` off the line, on the face at `face`, standing
/// out along `up`.
fn ring_section(
  top : MarkTop,
  rim_radius : Double,
  face : Double,
  up : Double,
  a : Double,
  b : Double,
) -> Array[Seg2] {
  let line = (x0, y0, x1, y1) => {
    Seg2::Line(a={ x: x0, y: y0, }, b={ x: x1, y: y1, })
  }
  match top {
    Level(h) => {
      let z = face + up * h
      [
        line(a, face, b, face),
        line(b, face, b, z),
        line(b, z, a, z),
        line(a, z, a, face),
      ]
    }
    Dish(rim~, middle~) => {
      let round = dish_radius(rim_radius, rim - middle)
      let centre = face + up * (middle + round)
      let height = (x : Double) => centre - up * (round * round - x * x).sqrt()
      [
        line(a, face, b, face),
        line(b, face, b, height(b)),
        dish_arc(centre, round, -up, b, a),
        line(a, height(a), a, face),
      ]
    }
  }
}
