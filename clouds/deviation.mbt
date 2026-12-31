// How far a cloud's points are from a body. Ported from
// `crates/engine/src/cmd/point_cloud_deviation.rs`.

///|
/// How far a cloud's points are from a body, or from some of its faces, both as they are placed now.
/// Nothing changes. `samples`: how many points are measured at most, every so many of a larger cloud.
pub fn PointCloud::deviation(
  self : PointCloud,
  model : @build.Model,
  body : String,
  faces? : ArrayView[Int32],
  tolerance~ : Double = @inspect.SCAN_TOLERANCE,
  samples~ : Int32 = @inspect.SCAN_SAMPLES,
  signed? : Bool,
  worst~ : Int32 = 10,
) -> @inspect.ScanDeviation raise Refused {
  let found = model.bodies().iter().find_first(b => b.name == body)
  guard found is Some(found) else { refuse("no body `\{body}`") }
  if found.mesh is Some(_) {
    refuse(
      "`\{body}` is a mesh body: its triangles are not exact faces to measure against",
    )
  }
  guard found.brep is Some(brep) else {
    refuse("this port could not build `\{body}`")
  }
  // The body is measured where it was made, the points moved as it was moved back.
  guard @joints.Mat::from_columns(found.place.columns) is Some(place) &&
    place.inverse() is Some(back) else {
    refuse("where `\{body}` is can't be told")
  }
  let still = found.place.columns == @build.Placement::identity().columns
  let r = @inspect.scan_deviation(
    brep,
    self.length(),
    i => if still { self.point(i) } else { back.point(self.point(i)) },
    faces?,
    tolerance~,
    samples~,
    signed?,
    worst~,
  ) catch {
    @inspect.Refused(why) => refuse(why)
  }
  if still {
    r
  } else {
    r.placed(p => place.point(p))
  }
}

///|
/// How exactly a cloud's points are kept, in mm: in single precision from its origin.
pub fn PointCloud::precision(self : PointCloud) -> Double {
  let mut far = 0.0
  for v in self.points {
    far = most(far, v.to_double().abs())
  }
  3.0.sqrt() * far / 16777216.0
}
