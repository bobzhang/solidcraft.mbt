// Timing-belt pulleys: GT2 (2 mm pitch), HTD 3M and HTD 5M, by the number of grooves and the width
// of the belt. The outside lies the profile's pitch line differential inside the belt's pitch line;
// each groove is one arc of the profile's depth and radius, a close fit for printing and machining
// and not the belt makers' own shape. The axis is z and the pulley stands on z = 0. Ported from
// `crates/engine/src/cmd/pulleys.rs`.

///|
/// A belt profile; lengths in mm.
#derive(Eq, Debug)
pub struct Belt {
  id : String
  pitch : Double
  /// How far the outside lies inside the pitch line.
  pld : Double
  depth : Double
  groove_radius : Double
  /// The thickness of a flange.
  flange : Double
  /// The width of a belt when none is given.
  width : Double
}

///|
pub let belts : ReadOnlyArray[Belt] = [
  {
    id: "gt2",
    pitch: 2.0,
    pld: 0.254,
    depth: 0.75,
    groove_radius: 0.555,
    flange: 1.0,
    width: 6.0,
  },
  {
    id: "htd3m",
    pitch: 3.0,
    pld: 0.381,
    depth: 1.14,
    groove_radius: 0.86,
    flange: 1.0,
    width: 9.0,
  },
  {
    id: "htd5m",
    pitch: 5.0,
    pld: 0.5715,
    depth: 2.06,
    groove_radius: 1.49,
    flange: 1.5,
    width: 15.0,
  },
]

///|
/// How much wider the toothed part is than the belt (mm).
const BELT_CLEARANCE = 1.0

///|
const LEAST_GROOVES = 10

///|
const MOST_GROOVES = 200

///|
/// The widest belt (mm).
const MOST_BELT = 100.0

///|
/// The least wall between the axle hole and the bottoms of the grooves (mm).
const LEAST_WALL = 0.5

///|
#derive(Eq, Debug)
pub struct Pulley {
  belt : Belt
  grooves : Int32
  belt_width : Double
  flanges : Bool
  /// The axle hole: its diameter, and how far its middle is from the axis along +x.
  bore : (Double, Double)?
}

///|
pub fn Pulley::pitch_diameter(self : Pulley) -> Double {
  self.grooves.to_double() * self.belt.pitch / PI
}

///|
pub fn Pulley::outside_radius(self : Pulley) -> Double {
  self.pitch_diameter() / 2.0 - self.belt.pld
}

///|
/// The radius at the bottoms of the grooves.
fn Pulley::root_radius(self : Pulley) -> Double {
  self.outside_radius() - self.belt.depth
}

///|
fn Pulley::toothed_width(self : Pulley) -> Double {
  self.belt_width + BELT_CLEARANCE
}

///|
fn Pulley::flange_thickness(self : Pulley) -> Double {
  if self.flanges {
    self.belt.flange
  } else {
    0.0
  }
}

///|
/// Enough above the grooves to keep the belt on.
pub fn Pulley::flange_diameter(self : Pulley) -> Double {
  2.0 * (self.outside_radius() + 1.5 * self.belt.depth + 0.5)
}

///|
/// The whole width along z, with the flanges.
pub fn Pulley::width(self : Pulley) -> Double {
  self.toothed_width() + 2.0 * self.flange_thickness()
}

///|
/// `GT2 Pulley 20T 6mm`.
fn Pulley::name(self : Pulley) -> String {
  let belt = match self.belt.id {
    "gt2" => "GT2"
    "htd3m" => "HTD 3M"
    _ => "HTD 5M"
  }
  "\{belt} Pulley \{self.grooves}T \{shown(self.belt_width)}mm"
}

///|
/// The pulley a request describes.
pub fn Pulley::of(asked : Map[String, Json]) -> Pulley raise @timeline.Refused {
  let id = match asked.get("profile") {
    Some(String(id)) => id
    _ => refuse("`profile` is required: gt2, htd3m or htd5m")
  }
  let wanted = id.trim().to_owned().to_lower()
  guard belts.iter().find_first(b => b.id == wanted) is Some(belt) else {
    refuse("unknown `profile` `\{id}`: gt2, htd3m or htd5m")
  }
  guard whole(asked.get("teeth")) is Some(grooves) &&
    grooves >= LEAST_GROOVES &&
    grooves <= MOST_GROOVES else {
    refuse("`teeth` must be a whole number \{LEAST_GROOVES}..\{MOST_GROOVES}")
  }
  let belt_width = match asked.get("belt_width") {
    None | Some(Null) => belt.width
    given =>
      match number(given) {
        Some(w) if w >= 1.0 && w <= MOST_BELT => w
        _ => refuse("`belt_width` must be 1..\{shown(MOST_BELT)} mm")
      }
  }
  let flanges = match asked.get("flanges") {
    None | Some(Null | True) => true
    Some(False) => false
    _ => refuse("`flanges` must be true or false")
  }
  let bare = { belt, grooves, belt_width, flanges, bore: None, }
  let offset = match asked.get("bore_offset") {
    None | Some(Null) => 0.0
    given =>
      match number(given) {
        Some(x) => x
        None => refuse("`bore_offset` must be a number (mm)")
      }
  }
  let bore = match asked.get("bore_diameter") {
    None | Some(Null) => None
    given => {
      guard number(given) is Some(d) && d > 0.0 else {
        refuse("`bore_diameter` must be more than 0 mm")
      }
      // The hole stays inside the bottoms of the grooves with a wall left round it.
      let room = bare.root_radius() - LEAST_WALL
      if offset.abs() + d / 2.0 > room {
        let off = if offset != 0.0 { " so far off the axis" } else { "" }
        refuse(
          "the \{shown(d)} mm hole\{off} reaches the grooves: it must stay within \{hundredths(room)} mm of the axis",
        )
      }
      Some((d, offset))
    }
  }
  bare.outline() |> ignore
  { ..bare, bore, }
}

///|
/// One piece of the outline: an arc about `c` from `a` to `b`, counter-clockwise.
priv struct Arc {
  c : @values.Vec2
  a : @values.Vec2
  b : @values.Vec2
}

///|
fn polar(r : Double, angle : Double) -> @values.Vec2 {
  @values.vec2(r * @det.cos(angle), r * @det.sin(angle))
}

///|
/// The outside circle with a round groove in the middle of each gap, groove k at the angle 2πk/z,
/// as a closed row of arcs: groove, land, groove, ….
fn Pulley::outline(self : Pulley) -> Array[Arc] raise @timeline.Refused {
  let radius = self.belt.groove_radius
  let outside = self.outside_radius()
  let middle = outside - self.belt.depth + radius
  let few = () => "\{self.grooves} grooves are too few for this profile"
  if self.root_radius() <= LEAST_WALL {
    refuse(few())
  }
  // Where the groove's circle crosses the outside one, seen from the axis.
  let cos = (outside * outside + middle * middle - radius * radius) /
    (2.0 * outside * middle)
  if !(cos > -1.0 && cos < 1.0) {
    refuse("the groove does not cut the outside diameter")
  }
  let beta = @det.acos(cos)
  let step = 2.0 * PI / self.grooves.to_double()
  if 2.0 * beta >= step {
    refuse(few())
  }
  let edges = Array::makei(self.grooves, k => {
    let t = step * k.to_double()
    (polar(outside, t - beta), polar(outside, t + beta))
  })
  let out = []
  for k, edge in edges {
    let (a, b) = edge
    // The part of the groove's circle inside the outside one: from b back to a about its middle.
    out.push({ c: polar(middle, step * k.to_double()), a: b, b: a, })
    out.push({
      c: @values.vec2(0.0, 0.0),
      a: b,
      b: edges[(k + 1) % edges.length()].0,
    })
  }
  out
}
