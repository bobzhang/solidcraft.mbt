// An STL file's mesh with fewer triangles, as Reduce Mesh makes it. The first `length` bytes of the
// memory are the file and `unit` is how many millimetres its unit is. `wanted` is the number of
// triangles, or with `percent` how many of a hundred. The new STL file, in the same unit, lies in
// the memory like an export, `exported()` bytes long; the answer has the sentence to show with it.
// An answer that isn't JSON says why there is none.

///|
#export_name("reduce_mesh")
pub fn reduce_mesh(
  length : Int32,
  unit : Double,
  wanted : Double,
  percent : Bool,
) -> String {
  exported_size.val = 0
  export_lacks.val = ""
  try {
    let read = @meshio.read_stl(received(length))
    let count = read.length()
    let (points, triangles) = @reduce.weld(count, i => {
      let t = read[i / 3]
      let p = match i % 3 {
        0 => t.0
        1 => t.1
        _ => t.2
      }
      @values.vec3(p.0.to_double(), p.1.to_double(), p.2.to_double())
    })
    let target = if percent {
      guard wanted > 0.0 && wanted < 100.0 else {
        return "Give a percentage between 0 and 100."
      }
      1.0.max((count.to_double() * wanted / 100.0).floor())
    } else {
      guard wanted >= 1.0 else { return "Give at least one triangle." }
      wanted.floor()
    }
    guard target < count.to_double() else {
      return "\{target} is not less than the \{count} triangles there are."
    }
    let made = @reduce.reduce(points, triangles, target.to_int()).outward()
    let left = made.triangles.length()
    guard left < count else {
      return "No triangle could go: the border, the sharp edges and the shape would not stay."
    }
    let off = made.off(points, triangles) * unit
    let flat = @values.vec3(0.0, 0.0, 0.0)
    put(
      @meshio.stl_binary(
        [
          @mesh.Mesh::new(
            positions=made.points,
            normals=Array::make(made.points.length(), flat),
            triangles=made.triangles.map(t => {
              (
                t.0.reinterpret_as_uint(),
                t.1.reinterpret_as_uint(),
                t.2.reinterpret_as_uint(),
              )
            }),
            tri_face=Array::make(left, 0U),
          ),
        ],
        "Reduced",
      ),
    )
    let said = [
      "\{left} of \{count} triangles are left. No point of either mesh is farther than \{rounded_up(off)} mm from the other.",
    ]
    if made.stopped {
      said.push(
        "More could go, but the search was stopped because it takes too long: corners with very many triangles about them are slow.",
      )
    } else if left.to_double() > target {
      said.push(
        "\{target} were asked for: the border, the sharp edges and the shape would not stay with fewer.",
      )
    }
    if made.flat > 0 {
      said.push("\{made.flat} of those that went had no area.")
    }
    if made.twice > 0 {
      said.push("\{made.twice} of those that went were there twice.")
    }
    let answer : Json = {
      "triangles": left.to_double(),
      "given": count.to_double(),
      "off": off,
      "closed": Json::boolean(made.closed),
      "stopped": Json::boolean(made.stopped),
      "said": said.join(" "),
    }
    answer.stringify()
  } catch {
    @reduce.Refused(why) => sentence(why)
    e => reason(e)
  }
}

///|
/// Two digits of a length, not less than it.
fn rounded_up(x : Double) -> String {
  guard x > 0.0 else { return "0" }
  let mut step = 1.0
  while x < 10.0 * step && step > 1.0e-6 {
    step = step / 10.0
  }
  while x >= 100.0 * step {
    step = step * 10.0
  }
  if step >= 1.0 {
    ((x / step).ceil() * step).to_string()
  } else {
    let parts = (1.0 / step).round()
    ((x * parts).ceil() / parts).to_string()
  }
}

///|
/// What is in an STL file, the first `length` bytes of the memory: `{triangles, low, high}`, the
/// corners of its box in the file's own unit; an answer that isn't JSON says why it can't be read.
#export_name("mesh_about")
pub fn mesh_about(length : Int32) -> String {
  try {
    let read = @meshio.read_stl(received(length))
    guard read is [first, ..] else {
      return "There is no triangle in this file."
    }
    let mut low = first.0
    let mut high = first.0
    for t in read {
      for p in [t.0, t.1, t.2] {
        low = (low.0.min(p.0), low.1.min(p.1), low.2.min(p.2))
        high = (high.0.max(p.0), high.1.max(p.1), high.2.max(p.2))
      }
    }
    let corner = (p : (Float, Float, Float)) => {
      point(@values.vec3(p.0.to_double(), p.1.to_double(), p.2.to_double()))
    }
    let answer : Json = {
      "triangles": read.length().to_double(),
      "low": corner(low),
      "high": corner(high),
    }
    answer.stringify()
  } catch {
    e => reason(e)
  }
}
