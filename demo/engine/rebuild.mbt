// A solid from an STL file: the first `length` bytes of the memory are the file, `unit` is how many
// millimetres its unit is, and `tolerance`, in millimetres, how far the solid's faces may be from
// its corners. The answer has the solid as a STEP file, to be opened like any other, and the
// sentence to show with it; an answer that isn't JSON says why there is none. `mend` is
// SolidCraft's "Repair mesh first".

///|
#export_name("rebuild")
pub fn rebuild(
  length : Int32,
  unit : Double,
  tolerance : Double,
  mend : Bool,
) -> String {
  try {
    let points = []
    let triangles = []
    for t in @meshio.read_stl(received(length)) {
      let n = points.length()
      for p in [t.0, t.1, t.2] {
        points.push(
          @values.vec3(
            p.0.to_double() * unit,
            p.1.to_double() * unit,
            p.2.to_double() * unit,
          ),
        )
      }
      triangles.push((n, n + 1, n + 2))
    }
    let mended = if mend {
      Some(@meshfix.repair(points, triangles))
    } else {
      None
    }
    let made = match mended {
      Some(mesh) =>
        @untessellate.reconstruct(mesh.points, mesh.triangles, tolerance)
      None => @untessellate.reconstruct(points, triangles, tolerance)
    }
    let answer : Json = {
      "step": made.step,
      "said": match mended {
        Some(mesh) if mesh.said() is Some(what) => "\{what} \{made.said()}"
        _ => made.said()
      },
      "faces": made.body.faces.length().to_double(),
      "merged": @counts.merged(made.body).faces.to_double(),
      "facets": made.facets.to_double(),
      "tolerance": made.tolerance,
      "farthest": made.farthest,
      "bulge": made.bulge,
      "volume": made.volume,
      "mesh_volume": made.mesh_volume,
    }
    answer.stringify()
  } catch {
    @untessellate.Refused(why) => sentence(why)
    @meshfix.Refused(why) => sentence(why)
    e => reason(e)
  }
}
