// A screw-swept wall by its definition, the `definition` of `Surface::Sweep`:
// solidcore/crates/cad-values/src/brep/sweep.rs. The record holds it as JSON; this reads it to
// check it and to write it back in its one form. Nothing here evaluates geometry.

///|
/// The most stations of one wall: 12,000 spans, and one more.
const MAX_STATIONS : Int32 = 12_001

///|
/// The most `(angle, offset)` pairs of a radial law.
const MAX_LAW : Int32 = 1024

///|
/// The widest half angle of a span.
const MAX_HALF_ANGLE : Double = 0.39269908169872414

///|
priv struct SweepDefinition {
  /// The profile `P(w)`: a spline or a rational spline.
  profile : Curve
  motion : ScrewMotion
  /// The stations across the turns, radians, strictly ascending, at least two.
  stations : Array[Double]
  /// Each span's half angle.
  half_angles : Array[Double]
  /// From the face's (u, v) to the definition's (w, t).
  map : ParameterMap
  /// The net's distance from the definition as the kernel held it, mm.
  bound : Double
  /// The exact affine source, when `profile` is a fit of its normal offset.
  normal_offset : NormalOffset?
}

///|
/// The only motion there is: `kind` is `screw`.
priv struct ScrewMotion {
  origin : @values.Vec3
  axis : @values.Vec3
  pitch : Double
  law : RadialLaw?
}

///|
priv struct RadialLaw {
  direction : @values.Vec3
  angles : Array[Double]
  offsets : Array[Double]
}

///|
priv struct NormalOffset {
  points : (@values.Vec3, @values.Vec3)
  parameters : (Double, Double)
  distance : Double
}

///|
/// `(s, t) = (a.0 + b.0 p, a.1 + b.1 q)`, `(p, q)` the net's (u, v), or (v, u) when swapped.
priv struct ParameterMap {
  a : (Double, Double)
  b : (Double, Double)
  swapped : Bool
}

///|
fn ParameterMap::read(
  value : Value,
  name : String,
  strict~ : Bool,
) -> ParameterMap raise DecodeError {
  let f = value.fields(name, ["a", "b", "swapped"], strict~)
  {
    a: f.must("a").pair(Value::real),
    b: f.must("b").pair(Value::real),
    swapped: f.must("swapped").flag(),
  }
}

///|
fn ParameterMap::value(self : ParameterMap) -> Value {
  Object({
    "a": real_pair(self.a),
    "b": real_pair(self.b),
    "swapped": Bool(self.swapped),
  })
}

///|
fn SweepDefinition::of_json(json : Json) -> SweepDefinition raise DecodeError {
  SweepDefinition::read(Value::of_json(json))
}

///|
fn SweepDefinition::read(value : Value) -> SweepDefinition raise DecodeError {
  let f = value.fields("struct SweepDefinition", [
    "profile", "motion", "stations", "half_angles", "map", "bound", "normal_offset",
  ])
  {
    profile: Curve::read(f.must("profile")),
    motion: ScrewMotion::read(f.must("motion")),
    stations: f.must("stations").reals(),
    half_angles: f.must("half_angles").reals(),
    map: ParameterMap::read(f.must("map"), "struct SweepMap", strict=true),
    bound: f.must("bound").real(),
    normal_offset: f.maybe("normal_offset", value => {
      let f = value.fields("struct NormalOffset", [
        "points", "parameters", "distance",
      ])
      {
        points: f.must("points").pair(Value::vec3),
        parameters: f.must("parameters").pair(Value::real),
        distance: f.must("distance").real(),
      }
    }),
  }
}

///|
fn ScrewMotion::read(value : Value) -> ScrewMotion raise DecodeError {
  let (_, f) = value.tagged("SweepMotion", [
    ("screw", ["origin", "axis", "pitch", "law"]),
  ])
  {
    origin: f.must("origin").vec3(),
    axis: f.must("axis").vec3(),
    pitch: f.must("pitch").real(),
    law: f.maybe("law", value => {
      let f = value.fields("struct RadialLaw", [
        "direction", "angles", "offsets",
      ])
      {
        direction: f.must("direction").vec3(),
        angles: f.must("angles").reals(),
        offsets: f.must("offsets").reals(),
      }
    }),
  }
}

///|
fn SweepDefinition::value(self : SweepDefinition) -> Value {
  let motion : Map[String, Value] = {
    "origin": vec3(self.motion.origin),
    "axis": vec3(self.motion.axis),
    "pitch": real(self.motion.pitch),
  }
  if self.motion.law is Some(l) {
    motion["law"] = Object({
      "direction": vec3(l.direction),
      "angles": reals(l.angles),
      "offsets": reals(l.offsets),
    })
  }
  let fields : Map[String, Value] = {
    "profile": self.profile.value(),
    "motion": tagged("screw", motion),
    "stations": reals(self.stations),
    "half_angles": reals(self.half_angles),
    "map": self.map.value(),
    "bound": real(self.bound),
  }
  if self.normal_offset is Some(n) {
    fields["normal_offset"] = Object({
      "points": Array([vec3(n.points.0), vec3(n.points.1)]),
      "parameters": real_pair(n.parameters),
      "distance": real(n.distance),
    })
  }
  Object(fields)
}

///|
fn dot(a : @values.Vec3, b : @values.Vec3) -> Double {
  a.x * b.x + a.y * b.y + a.z * b.z
}

///|
/// Of length 1 within 1e-9 (its squared length within 2e-9 of 1).
fn is_unit(v : @values.Vec3) -> Bool {
  (dot(v, v) - 1.0).abs() <= 2.0e-9
}

///|
fn ascend(values : Array[Double]) -> Bool {
  for i in 1..<values.length() {
    if !(values[i - 1] < values[i]) {
      return false
    }
  }
  true
}

///|
/// The definition's structure, counted against `budget`.
fn SweepDefinition::check(
  self : SweepDefinition,
  budget : Budget,
) -> Unit raise Invalid {
  budget.count(1)
  match self.profile {
    Spline(knots=k, points=p) => {
      knots(k, p.length(), budget)
      points(p, budget)
    }
    RationalSpline(knots=k, homogeneous=p) => {
      knots(k, p.length(), budget)
      hpoints(p, budget)
      weights(p)
    }
    _ => raise Invalid("a sweep's profile is a spline")
  }
  let { origin, axis, pitch, law, } = self.motion
  points([origin, axis], budget)
  numbers([pitch])
  require(is_unit(axis), "a sweep's axis is a unit vector")
  require(pitch != 0.0, "a screw's pitch is not zero")
  if self.normal_offset is Some(normal) {
    budget.count(1)
    points([normal.points.0, normal.points.1], budget)
    let (lo, hi) = normal.parameters
    numbers([lo, hi, normal.distance])
    require(lo < hi, "a normal screw source has increasing parameters")
    require(law is None, "a normal screw source has no radial law")
  }
  if law is Some(l) {
    require(
      !l.angles.is_empty() &&
      l.angles.length() <= MAX_LAW &&
      l.angles.length() == l.offsets.length(),
      "a radial law has an offset at each of its angles",
    )
    budget.count(l.angles.length() + l.offsets.length())
    points([l.direction], budget)
    numbers(l.angles)
    numbers(l.offsets)
    require(ascend(l.angles), "a radial law's angles ascend strictly")
    require(
      is_unit(l.direction) && dot(l.direction, axis).abs() <= 1.0e-9,
      "a radial law's direction is a unit vector square to the axis",
    )
  }
  let n = self.stations.length()
  require(
    n >= 2 && n <= MAX_STATIONS,
    "a sweep has two to MAX_STATIONS stations",
  )
  require(
    self.half_angles.length() + 1 == n,
    "a sweep has one half angle per span",
  )
  budget.count(n + self.half_angles.length())
  numbers(self.stations)
  require(ascend(self.stations), "a sweep's stations ascend strictly")
  require(
    self.half_angles.all(h => h > 0.0 && h <= MAX_HALF_ANGLE),
    "a sweep's spans turn more than nothing and at most an eighth of a turn",
  )
  require(self.bound >= 0.0 && self.bound <= 1.0e3, "a sweep's bound")
  let { a, b, .. } = self.map
  numbers([a.0, a.1, b.0, b.1])
  require(b.0 != 0.0 && b.1 != 0.0, "a sweep's map has non-zero scales")
}
