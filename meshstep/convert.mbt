// An STL file as a STEP file, without a design: `stl_to_step` of `crates/engine/src/cmd/file.rs`.

///|
/// Why there is no STEP file.
#derive(@debug.Debug)
pub(all) suberror Refused {
  Refused(String)
}

///|
/// The most faces of the solid: its STEP file has over 1 KB for each.
pub const MAX_FACES : Int32 = 100_000

///|
/// The tolerance, in millimetres, when nothing else is said.
pub const DEFAULT_TOLERANCE : Double = 0.05

///|
/// A STEP file made from a mesh.
pub struct Converted {
  step : String
  /// The solid's name, which is the file's without its extension.
  name : String
  triangles : Int32
  faces : Int32
  volume : Double
  /// How the solid was made.
  said : String
}

///|
/// The solid of an STL file as STEP. `unit` is one of `@trimesh.units`, `tolerance` is in
/// millimetres. With `repair` holes are filled and crossings mended first; without it a mesh that
/// isn't closed is refused.
pub fn stl_to_step(
  bytes : BytesView,
  input : String,
  tolerance~ : Double = DEFAULT_TOLERANCE,
  unit? : String,
  repair~ : Bool = false,
) -> Converted raise Refused {
  if !input.to_lower().has_suffix(".stl") {
    raise Refused("`input` must be an STL (.stl) file")
  }
  let read = @trimesh.read(bytes, input, unit?) catch {
    Refused(why) => raise Refused(why)
  }
  let mesh = read.meshes[0].body() catch { Refused(why) => raise Refused(why) }
  let mended = if repair {
    let mended = @meshfix.repair(mesh.points, mesh.triangles) catch {
      Refused(why) => raise Refused(why)
    }
    Some(mended)
  } else {
    None
  }
  let (points, triangles) = match mended {
    Some(m) => (m.points, m.triangles)
    None => (mesh.points, mesh.triangles)
  }
  let made = @facets.solid(points, triangles, tolerance) catch {
    Refused(why) => raise Refused(why)
  }
  let faces = made.body.faces.length()
  if faces > MAX_FACES {
    raise Refused(
      "the solid would have \{faces} flat faces, more than the \{MAX_FACES} that a STEP file can have here: make the mesh coarser first",
    )
  }
  let said = match mended {
    Some(m) if m.said() is Some(what) => "\{what} \{made.said()}"
    _ => made.said()
  }
  let step = @step.write([@step.Part::new(read.name, made.body)], brief=true) catch {
    e => raise Refused(e.message())
  }
  {
    step,
    name: read.name,
    triangles: triangles.length(),
    faces,
    volume: made.volume,
    said,
  }
}
