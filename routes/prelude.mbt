// What several files here use.

///|
extend @values.Vec3 with @geom.Vec3Geom::{len}

///|
fn[T] refuse(why : String) -> T raise @timeline.Refused {
  raise @timeline.Refused(why)
}

///|
/// A whole number that a file holds exactly.
fn whole(json : Json?) -> UInt64? {
  if json is Some(Number(v, ..)) &&
    v >= 0.0 &&
    v <= 9007199254740991.0 &&
    v.trunc() == v {
    Some(v.to_uint64())
  } else {
    None
  }
}

///|
fn most(a : Double, b : Double) -> Double {
  if b > a {
    b
  } else {
    a
  }
}

///|
fn least(a : Double, b : Double) -> Double {
  if b < a {
    b
  } else {
    a
  }
}

///|
/// What reading the design comes to, refused as commands refuse.
fn[T] read(f : () -> T raise @design.DesignError) -> T raise @timeline.Refused {
  f() catch {
    e => refuse(@timeline.said(e))
  }
}

///|
fn stored(design : @design.Design) -> Array[Json] raise @timeline.Refused {
  read(() => design.cable_routes())
}

///|
/// The design's cable routes.
pub fn cable_routes(
  design : @design.Design,
) -> Array[@cables.CableRoute] raise @timeline.Refused {
  read(() => @cables.cable_routes(design))
}
