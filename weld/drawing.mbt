// A weld's symbol as lines and lettering on paper, by the convention asked for. Ported from
// `Weld::draw` of `crates/feature-weld/src/symbol_drawing.rs` and `weld_symbol.rs`.

///|
using @values {type Vec2, type Seg2, vec2}

///|
/// ISO 2553 system A has a dashed line beside the reference line, above or below it.
#derive(Eq, Debug)
pub(all) enum Convention {
  IsoA(above~ : Bool)
  IsoB
  Aws
}

///|
/// The convention that a weld's `symbol_standard` names.
pub fn Convention::named(standard : String) -> Convention {
  match standard {
    "iso2553_2019_b" => IsoB
    "aws_a2_4_2020" => Aws
    _ => IsoA(above=false)
  }
}

///|
/// A stroke has `dashes` where it is broken: the lengths of a dash and a gap, and where along
/// them it starts.
#derive(Eq, Debug)
pub(all) enum Mark {
  Stroke(
    Array[Seg2],
    closed~ : Bool,
    width~ : Double,
    dashes~ : (Double, Double, Double)?,
  )
  Fill(Array[Seg2])
}

///|
#derive(Eq, Debug)
pub(all) enum Role {
  SizeText
  LengthText
  /// A groove's root gap, inside its sign.
  GapText
  /// A groove's included angle, outside its sign.
  AngleText
  TailText
}

///|
/// Lettering from the left end of its baseline.
#derive(Eq, Debug)
pub(all) struct Lettering {
  role : Role
  /// Whether it belongs to the other side; no matter for the tail.
  other : Bool
  text : String
  baseline : Vec2
  height : Double
  width : Double
}

///|
/// A symbol in millimetres on paper, from its elbow at (0, 0) along +x.
#derive(Eq, Debug)
pub(all) struct SymbolDrawing {
  marks : Array[Mark]
  letters : Array[Lettering]
  /// Where the reference line ends, and the tail starts.
  length : Double
}

///|
/// How far the dashed line lies from the reference line, in heights of the lettering.
const DASHED_AT = 0.6

///|
/// The heights of a root gap and of an angle, in heights of the lettering.
const GAP_HEIGHT = 0.6

///|
const ANGLE_HEIGHT = 0.7

///|
const HALF_PI = 1.5707963267948966

///|
const PI = 3.141592653589793

///|
fn line(x1 : Double, y1 : Double, x2 : Double, y2 : Double) -> Seg2 {
  Line(a=vec2(x1, y1), b=vec2(x2, y2))
}

///|
/// Whether it lies on the middle of the reference line, on whichever side it is given.
fn Kind::is_centred(self : Kind) -> Bool {
  self is (ResistanceSpot | ResistanceSeam)
}

///|
fn sign_of(x : Double) -> Double {
  if x < 0.0 {
    -1.0
  } else {
    1.0
  }
}

///|
/// The width and height of a shape's sign. AWS has none for a stake: a seam's stands for it.
fn Kind::extent(self : Kind, aws : Bool, g : Double) -> (Double, Double) {
  let v = g * 3.0.sqrt() / 2.0
  match (self, aws) {
    (Fillet, _) => (g, g)
    (SquareButt, true) => (0.6 * g, 1.2 * g)
    (SquareButt, false) => (0.5 * g, g)
    (SingleVButt, true) => (2.0 * g, g)
    (SingleVButt, false) => (g, v)
    (SingleBevelButt, true) => (g, g)
    (SingleBevelButt, false) => (0.75 * g, v)
    (VBroadRootButt, _) => (g, 1.3 * v)
    (BevelBroadRootButt, _) => (0.75 * g, 1.3 * v)
    (SingleUButt, _) => (g, 1.1 * g)
    (SingleJButt, _) => (0.5 * g, 1.1 * g)
    (FlareVButt, _) => (2.0 * g, 0.75 * g)
    (FlareBevelButt, _) => (1.25 * g, 0.75 * g)
    (Edge, _) => (0.6 * g, g)
    (Plug | BackingStrip, _) => (1.2 * g, 0.6 * g)
    (Stake, false) => (0.5 * g, g)
    (Spot | ResistanceSpot | Seam | ResistanceSeam | Stud | Stake, _) => (g, g)
    (Surfacing, _) => (1.6 * g, 0.4 * g)
    (BackingRun, _) => (g, 0.5 * g)
  }
}

///|
/// The strokes of a shape's sign in the box from (x, y), `h` negative downward: each a path, and
/// whether it is closed.
fn Kind::strokes(
  self : Kind,
  aws : Bool,
  x : Double,
  y : Double,
  w : Double,
  h : Double,
) -> Array[(Array[Seg2], Bool)] {
  let sign = sign_of(h)
  let open = (segs : Array[Seg2]) => (segs, false)
  let arc = (
    cx : Double,
    cy : Double,
    radius : Double,
    start : Double,
    sweep : Double,
  ) => Seg2::Arc(center=vec2(cx, cy), radius~, start~, sweep~)
  match self {
    Fillet =>
      [
        (
          [line(x, y, x, y + h), line(x, y + h, x + w, y), line(x + w, y, x, y)],
          true,
        ),
      ]
    SquareButt =>
      [open([line(x, y, x, y + h)]), open([line(x + w, y, x + w, y + h)])]
    SingleVButt =>
      [
        open([
          line(x, y + h, x + w / 2.0, y),
          line(x + w / 2.0, y, x + w, y + h),
        ]),
      ]
    SingleBevelButt => [open([line(x, y + h, x, y), line(x, y, x + w, y + h)])]
    VBroadRootButt => {
      let (middle, root) = (x + w / 2.0, y + 0.35 * h)
      [
        open([line(middle, y, middle, root)]),
        open([line(x, y + h, middle, root), line(middle, root, x + w, y + h)]),
      ]
    }
    BevelBroadRootButt =>
      [
        open([line(x, y, x, y + h)]),
        open([line(x, y + 0.35 * h, x + w, y + h)]),
      ]
    SingleUButt => {
      let (middle, radius) = (x + w / 2.0, w / 2.0)
      let stem = h * (3.0 / 11.0)
      let centre = y + stem + sign * radius
      [
        open([line(middle, y, middle, y + stem)]),
        open([
          line(x, y + h, x, centre),
          arc(middle, centre, radius, PI, sign * PI),
          line(x + w, centre, x + w, y + h),
        ]),
      ]
    }
    SingleJButt => {
      let stem = h * (3.0 / 11.0)
      let centre = y + stem + sign * w
      [
        open([line(x, y, x, y + h)]),
        open([
          arc(x, centre, w, -sign * HALF_PI, sign * HALF_PI),
          line(x + w, centre, x + w, y + h),
        ]),
      ]
    }
    FlareVButt | FlareBevelButt => {
      let radius = h.abs()
      let quarter = -sign * HALF_PI
      [
        open([
          if self is FlareVButt {
            arc(x, y, radius, sign * HALF_PI, quarter)
          } else {
            line(x, y, x, y + h)
          },
        ]),
        open([arc(x + w, y, radius, PI, quarter)]),
      ]
    }
    Edge => [x, x + w / 2.0, x + w].map(at => open([line(at, y, at, y + h)]))
    Plug =>
      [
        open([
          line(x, y, x, y + h),
          line(x, y + h, x + w, y + h),
          line(x + w, y + h, x + w, y),
        ]),
      ]
    BackingStrip =>
      [
        (
          [
            line(x, y, x, y + h),
            line(x, y + h, x + w, y + h),
            line(x + w, y + h, x + w, y),
            line(x + w, y, x, y),
          ],
          true,
        ),
      ]
    Stake if !aws =>
      [
        (
          [
            line(x, y + h, x + w / 2.0, y),
            line(x + w / 2.0, y, x + w, y + h),
            line(x + w, y + h, x, y + h),
          ],
          true,
        ),
      ]
    Spot | ResistanceSpot | Seam | ResistanceSeam | Stud | Stake => {
      let (radius, cx, cy) = (w / 2.0, x + w / 2.0, y + h / 2.0)
      let strokes = [([arc(cx, cy, radius, 0.0, 2.0 * PI)], true)]
      if self is (Seam | ResistanceSeam | Stake) {
        for off in [-0.2 * w, 0.2 * w] {
          strokes.push(
            open([line(x - 0.25 * w, cy + off, x + 1.25 * w, cy + off)]),
          )
        }
      }
      if self is Stud {
        let reach = radius * 0.7071067811865476
        strokes.push(
          open([line(cx - reach, cy - reach, cx + reach, cy + reach)]),
        )
        strokes.push(
          open([line(cx - reach, cy + reach, cx + reach, cy - reach)]),
        )
      }
      strokes
    }
    Surfacing => {
      let radius = w / 4.0
      [x + radius, x + 3.0 * radius].map(cx => {
        open([arc(cx, y, radius, 0.0, sign * PI)])
      })
    }
    BackingRun => [open([arc(x + w / 2.0, y, w / 2.0, 0.0, sign * PI)])]
  }
}

///|
/// The mark of a face's shape: a flat chord 0.5 g off the face, or an arc of 60 degrees over it.
/// ISO's sign for blended toes is two cups and a stem. `tangent` runs along the face, `outward`
/// off it.
fn Contour::strokes(
  self : Contour,
  aws : Bool,
  face : Vec2,
  tangent : Vec2,
  outward : Vec2,
  g : Double,
) -> Array[Array[Seg2]] {
  let length = (v : Vec2) => (v.x * v.x + v.y * v.y).sqrt()
  let sign = sign_of(tangent.x * outward.y - tangent.y * outward.x)
  if self is ToesBlended && !aws {
    let tangent = tangent.scale(1.0 / length(tangent))
    let outward = outward.scale(1.0 / length(outward))
    let radius = 0.25 * g
    let middle = face + outward.scale(0.2 * g + radius)
    let start = @det.atan2(tangent.y, tangent.x) + PI
    let cup = (center : Vec2) => {
      Seg2::Arc(center~, radius~, start~, sweep=sign * PI)
    }
    return [
      [cup(middle - tangent.scale(radius)), cup(middle + tangent.scale(radius))],
      [Line(a=middle, b=middle + outward.scale(0.7 * g))],
    ]
  }
  let unit = (v : Vec2) => {
    let l = length(v)
    vec2(v.x / l, v.y / l)
  }
  let (tangent, outward) = (unit(tangent), unit(outward))
  let radius = 1.5 * g
  let offset = radius * 3.0.sqrt() / 2.0
  let middle = face + outward.scale(0.5 * g + radius - offset)
  if self is Flush {
    return [
      [
        Line(
          a=middle - tangent.scale(0.75 * g),
          b=middle + tangent.scale(0.75 * g),
        ),
      ],
    ]
  }
  let bulge = if self is Concave { -1.0 } else { 1.0 }
  let third = PI / 3.0
  [
    [
      Arc(
        center=middle - outward.scale(bulge * offset),
        radius~,
        start=sign * (bulge * 2.0 * third) + @det.atan2(tangent.y, tangent.x),
        sweep=-sign * bulge * third,
      ),
    ],
  ]
}

///|
/// The text before a sign and that after it. `written` gives a number's text and the value that
/// text says.
fn SymbolSide::callout(
  self : SymbolSide,
  aws : Bool,
  written : (Double) -> (String, Double),
) -> (String, String) raise Refused {
  let number = (v : Double) => {
    let (text, rounded) = written(v)
    invalid(
      finite(rounded) && rounded > 0.0,
      "formatted dimension must remain finite and positive",
    )
    invalid(
      bytes(text) is (1..<=128) &&
      text.iter().any(c => c is ('0'..<='9')) &&
      text
      .iter()
      .all(c => c is ('0'..<='9' | '.' | ',' | ' ' | '\u{202f}' | '\'')),
      "formatted dimension must be bounded numeric text",
    )
    (text, rounded)
  }
  let size = match self.size {
    None => ""
    Some(Leg(v)) => "\{if aws { "" } else { "z" }}\{number(v).0}"
    Some(Throat(v)) if !aws => "a\{number(v).0}"
    Some(DeepPenetrationThroat(total~, nominal~)) if !aws => {
      let (total, whole) = number(total)
      let (nominal, part) = number(nominal)
      invalid(
        whole > part,
        "formatted total throat must exceed the formatted nominal throat",
      )
      "s\{total} a\{nominal}"
    }
    Some(ButtPenetration(v)) =>
      if aws {
        "(\{number(v).0})"
      } else {
        number(v).0
      }
    Some(Nominal(v)) => number(v).0
    Some(UnequalLegs(first~, second~)) => {
      let (first, second) = (number(first).0, number(second).0)
      if aws {
        "(\{first}×\{second})"
      } else {
        "z\{first}×\{second}"
      }
    }
    Some(_) =>
      refuse(
        "welding symbol: this size meaning has no supported AWS callout; no automatic conversion",
      )
  }
  let length = match (self.length_mm, self.intermittent) {
    (None, Some({ count: Some(n), pitch_mm, })) if self.kind.is_spot() => {
      invalid(
        !aws,
        "spots in series have no supported AWS callout; use one symbol per spot",
      )
      "\{n} (\{number(pitch_mm).0})"
    }
    (None, _) => ""
    (Some(l), None) => number(l).0
    (Some(l), Some({ count: None, pitch_mm, })) if aws => {
      let (length, own) = number(l)
      let (pitch, apart) = number(pitch_mm)
      invalid(
        apart > own,
        "formatted pitch must exceed the formatted element length",
      )
      "\{length}-\{pitch}"
    }
    (Some(_), Some(_)) if aws =>
      refuse(
        "welding symbol: counted AWS intermittent fillet callouts are not supported; use the semantic text",
      )
    (Some(l), Some({ count, pitch_mm, })) => {
      let times = match count {
        Some(n) => "\{n}×"
        None => ""
      }
      "\{times}\{number(l).0} (\{number(pitch_mm - l).0})"
    }
  }
  (size, length)
}

///|
/// Draws the symbol with lettering `height` high and lines `width` wide, in millimetres of paper.
/// `written` gives a dimension's text and the value it says; `measure` how wide a text of a
/// height is in the font it is drawn with.
pub fn Symbol::draw(
  self : Symbol,
  convention : Convention,
  written : (Double) -> (String, Double),
  measure : (String, Double) -> Double,
  height~ : Double = 3.5,
  width~ : Double = 0.35,
) -> SymbolDrawing raise Refused {
  self.check()
  let (h, d) = (height, width)
  invalid(h >= 1.0 && h <= 20.0, "paper height must be 1 to 20 mm")
  invalid(
    d >= 0.01 && d <= h / 4.0,
    "line width must be 0.01 mm to one quarter of height",
  )
  let aws = convention is Aws
  let g = if aws { h * (10.0 / 7.0) } else { h }
  let sides : Array[(Bool, SymbolSide)] = []
  if self.arrow_side is Some(side) {
    sides.push((false, side))
  }
  if self.other_side is Some(side) {
    sides.push((true, side))
  }
  let dual = convention is IsoA(_) &&
    !(self.arrow_side is Some(_) && self.arrow_side == self.other_side) &&
    sides.any(s => !s.1.kind.is_centred())
  let measured = (text : String, high : Double) => {
    let width = measure(text, high)
    invalid(
      width > 0.0 && width <= 1000.0,
      "text metric must be finite, positive and at most 1000 mm",
    )
    width
  }
  let callouts : Array[(Bool, Role, String, Double)] = []
  let mut left = 0.0
  let mut right = 0.0
  let mut across = g
  for entry in sides {
    let (other, side) = entry
    let (size, length) = side.callout(aws, written)
    if size != "" {
      let width = measured(size, h)
      left = left.max(width)
      callouts.push((other, SizeText, size, width))
    }
    if length != "" {
      let width = measured(length, h)
      right = right.max(width)
      callouts.push((other, LengthText, length, width))
    }
  }
  for entry in sides {
    across = across.max(entry.1.kind.extent(aws, g).0)
  }
  let x = 3.0 * h + left
  let end = x + across + right + 3.0 * h
  let marks = []
  let stroke = (path : Array[Seg2], closed : Bool) => {
    marks.push(Stroke(path, closed~, width=d, dashes=None))
  }
  let round = if !self.all_round {
    0.0
  } else if aws {
    0.45 * g
  } else {
    0.3 * g
  }
  stroke([line(round, 0.0, end, 0.0)], false)
  let dashed = if convention is IsoA(above=false) {
    -DASHED_AT * h
  } else {
    DASHED_AT * h
  }
  if dual {
    let (dash, gap) = (12.0 * d, 3.0 * d)
    // The first dash and the last are as long as each other.
    let rest = (dash - (end - round)) % (dash + gap)
    let rest = if rest < 0.0 { rest + (dash + gap) } else { rest }
    marks.push(
      Stroke(
        [line(round, dashed, end, dashed)],
        closed=false,
        width=d,
        dashes=Some((dash, gap, rest / 2.0)),
      ),
    )
  }
  // Which line a side's sign stands on, and which way.
  let position = (other : Bool) => {
    if dual {
      let sign = sign_of(dashed)
      if other {
        (dashed, sign)
      } else {
        (0.0, -sign)
      }
    } else {
      (0.0, if other { 1.0 } else { -1.0 })
    }
  }
  let letters = []
  for entry in callouts {
    let (other, role, text, width) = entry
    let (y, sign) = position(other)
    letters.push({
      role,
      other,
      text,
      baseline: vec2(
        if role is SizeText {
          x - h - width
        } else {
          x + across + h
        },
        y + (if sign > 0.0 { 0.25 * h } else { -1.25 * h }),
      ),
      height: h,
      width,
    })
  }
  for entry in sides {
    let (other, side) = entry
    let (y, sign) = position(other)
    let (w, height) = side.kind.extent(aws, g)
    let y = if side.kind.is_centred() { y - sign * height / 2.0 } else { y }
    for path in side.kind.strokes(aws, x, y, w, sign * height) {
      stroke(path.0, path.1)
    }
    if side.contour is Some(contour) {
      let (face, tangent, outward) = if side.kind is Fillet {
        (
          vec2(x + g / 2.0, y + sign * g / 2.0),
          vec2(1.0, -sign),
          vec2(1.0, sign),
        )
      } else {
        (vec2(x + w / 2.0, y + sign * height), vec2(1.0, 0.0), vec2(0.0, sign))
      }
      for path in contour.strokes(aws, face, tangent, outward, g) {
        stroke(path, false)
      }
    }
    // The gap is written once, the angle on every side.
    if side.gap_mm is Some(gap) &&
      (!other || !(self.arrow_side is Some({ gap_mm: Some(_), .. }))) {
      let at = if side.kind
        is (SingleBevelButt | BevelBroadRootButt | FlareBevelButt) {
        0.35
      } else {
        0.5
      }
      let (text, high) = (written(gap).0, GAP_HEIGHT * h)
      let width = measured(text, high)
      letters.push({
        role: GapText,
        other,
        text,
        baseline: vec2(
          x + w * at - width / 2.0,
          y + sign * (0.8 * height) - 0.35 * high,
        ),
        height: high,
        width,
      })
    }
    if side.angle_deg is Some(angle) {
      let room = match side.contour {
        Some(ToesBlended) if !aws => 1.2
        Some(_) => 0.7
        None => 0.0
      }
      let (text, high) = ("\{written(angle).0}°", ANGLE_HEIGHT * h)
      let width = measured(text, high)
      let out = height + g * room + (0.5 * ANGLE_HEIGHT + 0.2) * h
      letters.push({
        role: AngleText,
        other,
        text,
        baseline: vec2(x + w / 2.0 - width / 2.0, y + sign * out - 0.35 * high),
        height: high,
        width,
      })
    }
  }
  if self.all_round {
    stroke(
      [Arc(center=vec2(0.0, 0.0), radius=round, start=0.0, sweep=2.0 * PI)],
      true,
    )
  }
  if self.field {
    stroke([line(0.0, round, 0.0, 1.2 * g)], false)
    marks.push(
      Fill([
        line(0.0, 1.2 * g, 0.0, 0.6 * g),
        line(0.0, 0.6 * g, g, 0.9 * g),
        line(g, 0.9 * g, 0.0, 1.2 * g),
      ]),
    )
  }
  if self.tail is Some(text) {
    let width = measure(text, h)
    invalid(
      width > 0.0 && width <= 1000.0,
      "tail metric must be finite, positive and at most 1000 mm",
    )
    stroke([line(end + g, -g, end, 0.0), line(end, 0.0, end + g, g)], false)
    letters.push({
      role: TailText,
      other: false,
      text,
      baseline: vec2(end + 1.5 * g, -h / 2.0),
      height: h,
      width,
    })
  }
  { marks, letters, length: end, }
}

///|
/// A seam's sign as a stake weld's, its width at the sheets in place of its own size.
pub fn Symbol::as_stake(self : Symbol, d : Double?) -> Symbol {
  let stake = (side : SymbolSide?) => {
    match side {
      Some(side) if side.kind is (Seam | ResistanceSeam | Stake) =>
        Some({ ..side, kind: Stake, size: d.map(v => Size::Nominal(v)), })
      side => side
    }
  }
  {
    ..self,
    arrow_side: stake(self.arrow_side),
    other_side: stake(self.other_side),
  }
}
