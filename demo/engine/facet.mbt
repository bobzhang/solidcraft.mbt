// An STL file's mesh as a solid, as Convert Mesh's Standard makes it: with cylinders where the mesh
// is made of outlines carried straight, else with the mesh's flat facets. The first `length` bytes
// of the memory are the file, `unit` is how many millimetres its unit is, and `tolerance` is in
// millimetres. The answer has the solid as a STEP file, to be opened like any other, and the
// sentence to show with it; an answer that isn't JSON says why there is none. `mend` is
// SolidCraft's "Repair mesh first".

///|
/// The most faces of a solid from a mesh: its STEP file is over 1 KB for each.
const MOST_FACETS : Int32 = 100_000

///|
#export_name("facet")
pub fn facet(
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
      Some(mesh) => @facets.solid(mesh.points, mesh.triangles, tolerance)
      None =>
        @facets.solid(points, triangles, tolerance) catch {
          @facets.Refused(why) => {
            // The option is named where it would help.
            let mesh = @meshfix.repair(points, triangles) catch {
              _ => return sentence(why)
            }
            @facets.solid(mesh.points, mesh.triangles, tolerance) |> ignore
            return "\{sentence(why)}. Repair mesh first would close it."
          }
        }
    }
    let faces = made.body.faces.length()
    if faces > MOST_FACETS {
      return "The solid would have \{faces} flat faces, more than the \{MOST_FACETS} that one can have here. Make the mesh coarser first."
    }
    let answer : Json = {
      "step": @step.write([@step.Part::new("Mesh", made.body)], brief=true),
      "said": match mended {
        Some(mesh) if mesh.said() is Some(what) => "\{what} \{made.said()}"
        _ => made.said()
      },
      "faces": faces.to_double(),
      "pieces": made.pieces.to_double(),
      "hollows": made.hollows.to_double(),
      "volume": made.volume,
      "mesh_volume": made.mesh_volume,
    }
    answer.stringify()
  } catch {
    @facets.Refused(why) => sentence(why)
    @meshfix.Refused(why) => sentence(why)
    e => reason(e)
  }
}
