// The gears a design saves: for each component made as a gear, what to rebuild its teeth from
// (`SpurGear` of `crates/doc/src/document.rs`).

///|
/// Note the gear `component` is. What says nothing is left out.
fn record(
  root : Map[String, Json],
  component : UInt64,
  teeth : Teeth,
  extent : Extent,
) -> Unit {
  let gears = match root.get("gears") {
    Some(Object(gears)) => gears
    _ => {
      let gears : Map[String, Json] = Map([])
      root["gears"] = Json::object(gears)
      gears
    }
  }
  let whole = (n : Int32) => Json::number(n.to_double(), repr=n.to_string())
  let out : Map[String, Json] = {
    "module": real(teeth.modul),
    "teeth": whole(teeth.count),
    "pressure_angle": real(degrees(teeth.pressure_angle)),
    "face_width": real(extent.width),
  }
  let some = (name : String, x : Double, nothing : Double) => {
    if x != nothing {
      out[name] = real(x)
    }
  }
  let yes = (name : String, on : Bool) => if on { out[name] = true }
  some("profile_shift", teeth.shift, 0.0)
  some("backlash", teeth.backlash, 0.0)
  out["flank_points"] = whole(teeth.flank_points)
  some("clearance", teeth.clearance, 0.25)
  yes("backlash_thicker", teeth.thicker)
  yes("internal", teeth.internal)
  some("rim_thickness", extent.rim, 0.0)
  some("bore_diameter", extent.bore, 0.0)
  some("bore_offset", extent.bore_offset, 0.0)
  some("helix_angle", extent.helix, 0.0)
  yes("double_helical", extent.double)
  gears[component.to_string()] = Json::object(out)
}
