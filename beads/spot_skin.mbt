// A spot on curved sheets, or on a face that leans: its marks are what lies between the outer face
// and the same face moved out, its pin and its ball end at the outer faces. Ported from
// `crates/feature-weld/src/weld_spot.rs`.

///|
/// The surface of a sheet's outer face, `out` of the material at the spot.
priv struct Skin {
  form : SkinForm
  out : Vec3
}

///|
priv enum SkinForm {
  Level(Vec3)
  /// Round an axis; `full` where the material is on the axis's side.
  Bent(origin~ : Vec3, axis~ : Vec3, radius~ : Double, full~ : Bool)
  Ball(centre~ : Vec3, radius~ : Double, full~ : Bool)
}

///|
fn Skin::of(part : Part, face : Int32, at : Vec3) -> Skin raise Refusal {
  let out = part.normal(face, at)
  if part.flat(face) {
    return { form: Level(at), out, }
  }
  let form = match part.brep.faces[face].surface {
    Cylinder(frame~, radius~) => {
      let axis = cross(frame.x_axis, frame.y_axis)
      let v = at - frame.origin
      Bent(
        origin=frame.origin,
        axis~,
        radius~,
        full=dot(v - axis.scale(dot(v, axis)), out) > 0.0,
      )
    }
    Sphere(frame~, radius~) =>
      Ball(centre=frame.origin, radius~, full=dot(at - frame.origin, out) > 0.0)
    BallPatch(center~, radius~) =>
      Ball(centre=center, radius~, full=dot(at - center, out) > 0.0)
    _ => uncovered("a spot weld on this curved face")
  }
  { form, out, }
}

///|
/// Whether every line along `n` within `r` of the one through `at` meets the surface there once.
fn Skin::once_within(self : Skin, at : Vec3, n : Vec3, r : Double) -> Bool {
  match self.form {
    Level(_) => dot(self.out, n).abs() > 1.0e-9
    Bent(origin~, axis~, radius~, ..) =>
      match unit(cross(axis, n)) {
        Some(side) => dot(at - origin, side).abs() + r < radius
        None => false
      }
    Ball(centre~, radius~, ..) => {
      let v = at - centre
      length(v - n.scale(dot(v, n))) + r < radius
    }
  }
}

///|
/// How far along `n` from `q` the surface is, the crossing nearest `q`.
fn Skin::height(self : Skin, q : Vec3, n : Vec3) -> Double raise Refusal {
  let nearest = (v : Vec3, d : Vec3, radius : Double) => {
    // |v + t d| = radius
    let (a, b) = (dot(d, d), dot(v, d))
    let c = dot(v, v) - radius * radius
    let under = b * b - a * c
    if !(a > 1.0e-18 && under >= 0.0) {
      uncovered("a spot weld on this curved face")
    }
    let (s, t) = ((-b - under.sqrt()) / a, (-b + under.sqrt()) / a)
    if s.abs() < t.abs() {
      s
    } else {
      t
    }
  }
  match self.form {
    Level(p) => dot(p - q, self.out) / dot(n, self.out)
    Bent(origin~, axis~, radius~, ..) => {
      let flat = (v : Vec3) => v - axis.scale(dot(v, axis))
      nearest(flat(q - origin), flat(n), radius)
    }
    Ball(centre~, radius~, ..) => nearest(q - centre, n, radius)
  }
}

///|
/// How far along `n` from `at` the surface goes within `r` of the line, both ways.
fn Skin::span(
  self : Skin,
  at : Vec3,
  n : Vec3,
  r : Double,
) -> (Double, Double) raise Refusal {
  let u = beside_line(n)
  let w = cross(n, u)
  let mut lo = 0.0
  let mut hi = 0.0
  for k in 0..<32 {
    let angle = 2.0 * PI * k.to_double() / 32.0
    let off = u.scale(r * @det.cos(angle)) + w.scale(r * @det.sin(angle))
    let h = self.height(at + off, n)
    lo = lo.min(h)
    hi = hi.max(h)
  }
  (lo, hi)
}

///|
/// The part of `body` on the material's side of the surface moved `by` out, or on the other side.
fn Skin::keep(
  self : Skin,
  body : Part,
  at : Vec3,
  by : Double,
  inner~ : Bool,
) -> Part? raise Refusal {
  let (lo, hi) = body.bounds()
  let reach = 2.0 * length(hi - lo) + length(at - lo) + by.abs()
  let (tool, holds) = match self.form {
    Level(p) =>
      (column(p + self.out.scale(by), -self.out, reach, 0.0, reach), true)
    Bent(origin~, axis~, radius~, full~) => {
      let r = if full { radius + by } else { radius - by }
      let foot = origin + axis.scale(dot(at - origin, axis))
      // its seam on the side away from the spot
      let away = across(foot - at, axis).unwrap_or(beside_line(axis))
      let segs : Array[Seg2] = [
        Line(a={ x: -reach, y: 0.0, }, b={ x: reach, y: 0.0, }),
        Line(a={ x: reach, y: 0.0, }, b={ x: reach, y: r, }),
        Line(a={ x: reach, y: r, }, b={ x: -reach, y: r, }),
        Line(a={ x: -reach, y: r, }, b={ x: -reach, y: 0.0, }),
      ]
      let bar = made(() => {
        @primitives.revolve_region(
          { origin: foot, x: axis, y: away, },
          { outer: { segs, }, holes: [], },
          { x: 0.0, y: 0.0, },
          { x: 1.0, y: 0.0, },
          2.0 * PI,
        ).brep
      })
      (Part::new("", bar), full)
    }
    Ball(centre~, radius~, full~) =>
      (sphere(centre, if full { radius + by } else { radius - by }), full)
  }
  combined(body, tool, if holds == inner { Intersection } else { Difference })
}

///|
/// The dish of marks on a curved face: a sphere's cap `middle` off the face on the line, through a
/// rim `rim` high at `radius` off it.
priv struct SkinDish {
  radius : Double
  middle : Double
  round : Double
}

///|
fn SkinDish::centre(self : SkinDish) -> Double {
  self.middle + self.round
}

///|
/// Whether the face stays `gap` under the dish within its rim.
fn SkinDish::clear(
  self : SkinDish,
  skin : Skin,
  at : Vec3,
  out : Vec3,
  gap : Double,
) -> Bool raise Refusal {
  let u = beside_line(out)
  let w = cross(out, u)
  let centre = at + out.scale(self.centre())
  for ring in 0..<=8 {
    let r = self.radius * ring.to_double() / 8.0
    for k in 0..<32 {
      let angle = 2.0 * PI * k.to_double() / 32.0
      let q = at + u.scale(r * @det.cos(angle)) + w.scale(r * @det.sin(angle))
      let q = q + out.scale(skin.height(q, out))
      if length(q - centre) < self.round + gap {
        return false
      }
    }
  }
  true
}

///|
const NO_SPOT_PIECE = "a spot mark zone that came out empty"

///|
/// The bodies of a spot on a site whose faces aren't all flat and square to its line.
fn curved_pieces(
  sheets : Array[Part],
  site : SpotSite,
  diameter : Double,
  style : SpotStyle,
) -> Result[Array[Part], SpotWhy] raise Refusal {
  let { at, normal: n, } = site.frame
  let layout = SpotLayout::of(
    at,
    site.sheets.map(s => s.thickness()),
    [],
    diameter,
    style,
  )
  let first = site.sheets[0]
  let last = site.sheets[site.sheets.length() - 1]
  let low = Skin::of(sheets[first.sheet], first.near.face, first.near.point)
  let high = Skin::of(sheets[last.sheet], last.far.face, last.far.point)
  let (p_low, p_high) = (first.near.point, last.far.point)
  let between = (body : Part) => {
    guard high.keep(body, p_high, 0.0, inner=true) is Some(body) &&
      low.keep(body, p_low, 0.0, inner=true) is Some(body) else {
      refuse("a spot pin whose piece between the outer faces was not found")
    }
    body
  }
  let out = []
  if layout.ball is Some(r) {
    let ball = sphere(at, r)
    let reaches = (skin : Skin, p : Vec3) => {
      // past the point it is nearest, or round its rim
      let (lo, hi) = skin.span(p, n, r.min(diameter / 2.0))
      let off = dot(p - at, n)
      (off + lo).abs().min((off + hi).abs()).min(off.abs()) < r
    }
    out.push(
      if reaches(high, p_high) || reaches(low, p_low) {
        between(ball)
      } else {
        ball
      },
    )
  }
  if layout.pin is Some((r, top, bottom)) {
    let (l0, h0) = low.span(p_low, n, r)
    let (l1, h1) = high.span(p_high, n, r)
    let (a, b) = (dot(p_low - at, n), dot(p_high - at, n))
    let from = (a + l0).min(a + h0) - 0.1 * r
    let to = (b + l1).max(b + h1) + 0.1 * r
    let mut pin = between(column(at, n, r, from, to))
    for end in [(top, p_high, n), (bottom, p_low, -n)] {
      if end is (Some(c), p, out) {
        let round = dish_radius(r, c)
        match
          combined(pin, sphere(p + out.scale(round - c), round), Difference) {
          Some(cut) => pin = cut
          None => refuse("a spot pin that its dished ends took away")
        }
      }
    }
    out.push(pin)
  }
  for
    side in [
      (
        layout.marked.0,
        layout.top.0,
        high,
        p_high,
        n,
        last.sheet,
        last.far.face,
      ),
      (
        layout.marked.1,
        layout.top.1,
        low,
        p_low,
        -n,
        first.sheet,
        first.near.face,
      ),
    ] {
    let (drawn, shape, skin, p, way, sheet, face) = side
    if !drawn {
      continue
    }
    let rim = layout.rings[3]
    let (lo, hi) = skin.span(p, way, rim)
    let (top, ceiling) = match shape {
      Level(h) => {
        let deep = match skin.form {
          Bent(radius~, full=false, ..) | Ball(radius~, full=false, ..) =>
            radius
          _ => @double.infinity
        }
        if h >= deep {
          uncovered("a spot weld on a face this tightly curved")
        }
        // the face moved out goes past the line's own height where it leans
        (None, hi + 2.0 * h + 0.05 * rim)
      }
      Dish(rim=up, middle~) => {
        let round = dish_radius(rim, up - middle)
        let dish : SkinDish = { radius: rim, middle, round, }
        if !dish.clear(skin, p, way, ZONE) {
          let fits = made(() => {
            largest_that(diameter, d => {
              let k = d / diameter
              let small : SkinDish = {
                radius: k * dish.radius,
                middle: k * dish.middle,
                round: k * dish.round,
              }
              small.clear(skin, p, way, (0.5 * k * middle).max(ZONE))
            })
          })
          let fits = match fits {
            Some(f) => "; at most \{shown(f)} fits"
            None => ""
          }
          return Err(
            Other(
              "the dished marks of a spot of diameter \{shown(diameter)} on face \{face} of sheet \{sheet} would dip under the face\{fits}",
            ),
          )
        }
        (Some(dish), dish.centre())
      }
    }
    for i in 0..<3 {
      let (a, b) = (layout.rings[i], layout.rings[i + 1])
      if b <= a {
        continue
      }
      let from = lo - 0.05 * rim
      let mut ring = column(p, way, b, from, ceiling)
      if a > 0.0 {
        guard combined(
            ring,
            column(p, way, a, from - 0.05 * rim, ceiling + 0.05 * rim),
            Difference,
          )
          is Some(cut) else {
          refuse(NO_SPOT_PIECE)
        }
        ring = cut
      }
      guard skin.keep(ring, p, 0.0, inner=false) is Some(above) else {
        refuse(NO_SPOT_PIECE)
      }
      let under = match (top, shape) {
        (Some(dish), _) =>
          combined(
            above,
            sphere(p + way.scale(dish.centre()), dish.round),
            Difference,
          )
        (None, Level(h)) => skin.keep(above, p, h, inner=true)
        _ => None
      }
      guard under is Some(mark) else { refuse(NO_SPOT_PIECE) }
      out.push(mark)
    }
  }
  Ok(out)
}
