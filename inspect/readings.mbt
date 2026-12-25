// Bodies read once for all their places.

///|
/// What was read of bodies, by the number of their own shape, and where it stood.
priv struct Readings {
  known : Map[Int32, (Part, @build.Placement)]
}

///|
fn Readings::new() -> Readings {
  { known: Map([]), }
}

///|
/// The way from one place to another; None where the first is not only turned and shifted.
fn way(
  from : @build.Placement,
  to : @build.Placement,
) -> ((@values.Vec3) -> @values.Vec3)? {
  let axes = (p : @build.Placement) => {
    (
      p.vector(@values.vec3(1.0, 0.0, 0.0)),
      p.vector(@values.vec3(0.0, 1.0, 0.0)),
      p.vector(@values.vec3(0.0, 0.0, 1.0)),
    )
  }
  let rigid = (p : @build.Placement) => {
    let (x, y, z) = axes(p)
    (x.len() - 1.0).abs() < 1.0e-9 &&
    (y.len() - 1.0).abs() < 1.0e-9 &&
    (x.cross(y) - z).len() < 1.0e-9
  }
  guard rigid(from) && rigid(to) else { return None }
  let (x, y, z) = axes(from)
  let origin = from.point(@values.vec3_zero)
  Some(p => {
    let off = p - origin
    to.point(@values.vec3(off.dot(x), off.dot(y), off.dot(z)))
  })
}

///|
/// A body where it stands, `brep` its record there.
fn Readings::part(
  self : Readings,
  b : @build.Shown,
  brep : @brep.Brep,
) -> Part raise @between.MeasureError {
  let perforated = b.holes is Some(_)
  if self.known.get(b.own_revision) is Some((read, place)) &&
    way(place, b.place) is Some(to) {
    let solid = read.solid.moved(brep, to)
    let (lo, hi) = solid.box()
    let grown = solid.slack(solid)
    let by = @values.vec3(grown, grown, grown)
    return {
      ..read,
      title: b.title,
      path: b.path,
      brep,
      solid,
      lo: lo - by,
      hi: hi + by,
      sheet: b.sheet,
      perforated,
      kits: Map([]),
    }
  }
  let part = Part::of(b.title, b.path, brep, sheet=b.sheet, perforated~)
  self.known[b.own_revision] = (part, b.place)
  part
}
