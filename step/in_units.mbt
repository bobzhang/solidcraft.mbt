// Ported from solidcore/crates/solidcore-step/src/units.rs: the units and the accuracy of a
// representation context.

///|
/// What a context says about its numbers.
priv struct Units {
  /// Millimetres to a unit of length.
  length : Double
  /// Radians to a unit of angle.
  angle : Double
  /// The stated distance uncertainty, mm.
  uncertainty : Double?
}

///|
/// What a unit measures.
priv enum Measured {
  Length
  Angle
  Other
}

///|
fn si_prefix(v : Val) -> Double {
  match v {
    Enum("EXA") => 1.0e18
    Enum("PETA") => 1.0e15
    Enum("TERA") => 1.0e12
    Enum("GIGA") => 1.0e9
    Enum("MEGA") => 1.0e6
    Enum("KILO") => 1.0e3
    Enum("HECTO") => 1.0e2
    Enum("DECA") => 1.0e1
    Enum("DECI") => 1.0e-1
    Enum("CENTI") => 1.0e-2
    Enum("MILLI") => 1.0e-3
    Enum("MICRO") => 1.0e-6
    Enum("NANO") => 1.0e-9
    Enum("PICO") => 1.0e-12
    Enum("FEMTO") => 1.0e-15
    Enum("ATTO") => 1.0e-18
    _ => 1.0
  }
}

///|
/// A unit's kind and size, `None` for one that can't be read. A chain of conversions is
/// followed four links.
fn Exchange::unit(
  self : Exchange,
  id : Int64,
  depth : Int32,
) -> (Measured, Double)? {
  if depth > 4 {
    return None
  }
  guard self.get(id) is Some(e) else { return None }
  let kind : Measured = if e.has("LENGTH_UNIT") {
    Length
  } else if e.has("PLANE_ANGLE_UNIT") {
    Angle
  } else {
    Other
  }
  if e.record("SI_UNIT") is Some(si) {
    let base = match si.get(1) {
      Some(Enum("METRE")) => 1000.0
      Some(Enum("RADIAN")) => 1.0
      _ => return Some((kind, 1.0))
    }
    return Some((kind, si_prefix(si[0]) * base))
  }
  if e.record("CONVERSION_BASED_UNIT") is Some(c) {
    guard c.get(1) is Some(Ref(m)) &&
      self.get(m) is Some(m) &&
      m.at(0).number() is Some(v) &&
      m.ref_at(1) is Some(of) &&
      self.unit(of, depth + 1) is Some((_, f)) &&
      v * f > 0.0 &&
      (v * f).is_finite() else {
      return None
    }
    return Some((kind, v * f))
  }
  Some((kind, 1.0))
}

///|
/// The entities a record's first parameter lists.
fn listed(e : Entity, record : String) -> Array[Int64] {
  match e.record(record) {
    Some([List(items), ..]) =>
      items.filter_map(v => if v is Ref(r) { Some(r) } else { None })
    _ => []
  }
}

///|
/// The units of context `id`: millimetres and radians where it says nothing readable. The
/// second value says so, for the notes.
fn Exchange::units(self : Exchange, id : Int64?) -> (Units, String?) {
  let mut length = 1.0
  let mut angle = 1.0
  let mut uncertainty = None
  let mut named = false
  guard id is Some(id) && self.get(id) is Some(e) else {
    return (
      { length, angle, uncertainty, },
      Some("The file names no unit of length: read as millimetres"),
    )
  }
  for u in listed(e, "GLOBAL_UNIT_ASSIGNED_CONTEXT") {
    match self.unit(u, 0) {
      Some((Length, f)) =>
        if f > 0.0 {
          length = f
          named = true
        }
      Some((Angle, f)) => if f > 0.0 { angle = f }
      _ => ()
    }
  }
  for u in listed(e, "GLOBAL_UNCERTAINTY_ASSIGNED_CONTEXT") {
    guard self.get(u) is Some(m) && m.at(0).number() is Some(v) else {
      continue
    }
    let f = match m.ref_at(1) {
      Some(of) =>
        match self.unit(of, 0) {
          Some((Length, f)) => f
          // (an angle's says nothing of distances)
          Some(_) => continue
          None => length
        }
      None => length
    }
    let t = v * f
    uncertainty = if t > 0.0 && t.is_finite() { Some(t) } else { None }
  }
  (
    { length, angle, uncertainty, },
    if named {
      None
    } else {
      Some("The file names no unit of length: read as millimetres")
    },
  )
}
