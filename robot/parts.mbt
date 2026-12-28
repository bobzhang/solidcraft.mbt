// The meshes and weights of the components, ported from `parts` of crates/io/src/urdf.rs.

///|
/// More triangles than this in a collision mesh are warned of: they slow a simulator down.
const MANY_TRIANGLES : Int32 = 50000

///|
/// The most triangles all meshes together may have.
const MOST_TRIANGLES : Int32 = 5000000

///|
/// The least size of a box, cylinder or sphere to collide as (mm).
const LEAST_SHAPE : Double = 1.0e-3

///|
/// A component's own bodies, in its coordinates.
priv struct Part {
  mut visual : String?
  collision : Array[Collision]
  mut color : (Double, Double, Double, Double)?
  weights : Array[Weight]
  mut said : Override?
}

///|
/// Triangles of several bodies.
priv struct Facets {
  positions : Array[Vec3]
  triangles : Array[(UInt32, UInt32, UInt32)]
}

///|
fn Facets::new() -> Facets {
  { positions: [], triangles: [], }
}

///|
fn Facets::add(self : Facets, m : @meshio.Welded) -> Unit {
  let base = self.positions.length().reinterpret_as_uint()
  self.positions.append(m.positions)
  for t in m.triangles {
    self.triangles.push((t.0 + base, t.1 + base, t.2 + base))
  }
}

///|
fn Facets::stl(self : Facets, name : String) -> Bytes {
  @meshio.stl_binary(
    [@mesh.Mesh::new(positions=self.positions, triangles=self.triangles)],
    name,
  )
}

///|
/// The same frame as `m`.
fn mat_of(m : @build.Placement) -> Mat {
  Mat::from_columns(m.columns).unwrap_or(Mat::identity())
}

///|
/// What a body collides as by the design: "mesh", "box", "cylinder", "sphere" or "none".
fn collision_word(root : Map[String, Json], body : String) -> String {
  match root.get("collision_shapes") {
    Some(Object(all)) =>
      match all.get(body) {
        Some(String("box" | "cylinder" | "sphere" | "none" as word)) => word
        _ => "mesh"
      }
    _ => "mesh"
  }
}

///|
/// A box, cylinder or sphere round the box from `lo` to `hi`: the box itself; the cylinder along
/// the side that gives the smallest one; the sphere as wide as the longest side.
fn bounded(word : String, lo : Vec3, hi : Vec3) -> Collision? {
  let size = hi - lo
  guard size.is_finite() && size.x >= 0.0 && size.y >= 0.0 && size.z >= 0.0 else {
    return None
  }
  let c = (lo + hi).scale(0.5)
  let least = (x : Double) => Double::max(x, LEAST_SHAPE)
  let at = (x : Vec3, y : Vec3, z : Vec3) => {
    Mat::from_columns([
      [x.x, x.y, x.z, 0.0],
      [y.x, y.y, y.z, 0.0],
      [z.x, z.y, z.z, 0.0],
      [c.x, c.y, c.z, 1.0],
    ]).unwrap_or(Mat::identity())
  }
  let upright = at(vec3_x, vec3_y, vec3_z)
  match word {
    "box" =>
      Some(AsBox(upright, vec3(least(size.x), least(size.y), least(size.z))))
    "cylinder" => {
      // Along z, x or y; between equal ones the first, so that of a cube stands upright.
      let mut best = (Double::max(size.x, size.y), size.z, upright)
      for
        other in [
          (Double::max(size.y, size.z), size.x, at(vec3_y, vec3_z, vec3_x)),
          (Double::max(size.z, size.x), size.y, at(vec3_z, vec3_x, vec3_y)),
        ] {
        if other.0 * other.0 * other.1 < best.0 * best.0 * best.1 {
          best = other
        }
      }
      Some(AsCylinder(best.2, least(best.0 / 2.0), least(best.1)))
    }
    _ => {
      let wide = Double::max(Double::max(size.x, size.y), size.z)
      Some(AsSphere(upright, least(wide / 2.0)))
    }
  }
}

///|
/// The mass override of a component, and whether it has one whose numbers can't be used.
fn override_of(
  model : @build.Model,
  component : UInt64,
) -> (Override?, Bool) raise Refused {
  let given = @components.physical_override(model, component) catch {
    @timeline.Refused(why) => raise Refused(why)
  }
  guard given is Some(given) else { return (None, false) }
  // None for what isn't `count` numbers.
  let numbers = (key : String, count : Int32) => {
    match given.get(key) {
      None | Some(Null) => Some(None)
      Some(Array(list)) if list.length() == count => {
        let out : Array[Double] = []
        for x in list {
          guard x is Number(x, ..) && @values.is_finite(x) else { return None }
          out.push(x)
        }
        Some(Some(out))
      }
      _ => None
    }
  }
  guard given.get("mass") is Some(Number(mass, ..)) &&
    mass > 0.0 &&
    mass <= 1.0e9 &&
    numbers("com", 3) is Some(centre) &&
    numbers("inertia", 6) is Some(inertia) &&
    inertia.map_or(true, i => i[0] > 0.0 && i[1] > 0.0 && i[2] > 0.0) else {
    return (None, true)
  }
  let centre = centre.map(c => vec3(c[0], c[1], c[2]))
  (Some({ mass, centre, inertia, }), false)
}

///|
/// What the meshes are made with.
priv struct Making {
  model : @build.Model
  /// The start of the files' names.
  stem : String
  spec : @tess.Spec
  look : (@build.Shown) -> (Double, Double, Double, Double)?
  names : Names
  meshes : Array[(String, Bytes)]
  notes : Array[Note]
}

///|
/// The parts of the components that are placed, and of the design itself (0).
fn Making::parts(
  self : Making,
  placed : Array[UInt64],
) -> Map[UInt64, Part] raise Refused {
  let model = self.model
  let warn = (text : String) => self.notes.push(Text(text))
  let root = model.design.root() catch { e => raise Refused("\{e}") }
  let labels : Map[UInt64, String] = Map([])
  for c in model.components() {
    labels[c.id] = c.name
  }
  let own : Map[String, @build.Body] = Map([])
  for b in model.own_bodies() {
    own[b.name] = b
  }
  let masses = @inspect.assembly_masses(model) catch {
    @inspect.Refused(why) => raise Refused(why)
  }
  let shown = model.bodies()
  // Every body once, at the first place of its component.
  let first : Map[UInt64, @inspect.PartMass] = Map([])
  for part in masses.parts {
    if !first.contains(part.component) {
      first[part.component] = part
    }
  }
  let out : Map[UInt64, Part] = Map([])
  let wanted = [0UL, ..placed.filter(c => c != 0)]
  wanted.sort()
  let mut triangles = 0
  for c in wanted {
    let label = if c == 0 { "base" } else { labels.get(c).unwrap_or("part") }
    let part : Part = {
      visual: None,
      collision: [],
      color: None,
      weights: [],
      said: None,
    }
    out[c] = part
    guard first.get(c) is Some(place) &&
      mat_of(place.frame).inverse() is Some(back) else {
      continue
    }
    let drawn = Facets::new()
    let solid = Facets::new()
    let fitted : Array[Collision] = []
    // Every body collides as it is drawn.
    let mut shared = true
    for i, b in shown {
      guard b.component == c && b.path == place.path else { continue }
      if b.not_final is Some(why) {
        warn("the body `\{b.title}` isn't built as the design says: \{why}")
      }
      guard own.get(b.name) is Some({ shape, .. }) &&
        (shape.brep is Some(_) || shape.mesh is Some(_)) else {
        raise Refused("the body \"\{b.title}\" could not be built")
      }
      // A body of triangles may be open, as a sheet is.
      let open = b.sheet || (shape.mesh is Some(mesh) && !mesh.body().closed)
      let to = if b.place.columns == place.frame.columns {
        Mat::identity()
      } else {
        back.times(mat_of(b.place))
      }
      let (positions, facets) = match (shape.mesh, shape.brep) {
        (Some(mesh), _) => {
          let body = mesh.body()
          (body.points, body.triangles)
        }
        (None, Some(brep)) => {
          let mesh = @tess.tessellate(brep, self.spec) catch {
            e =>
              raise Refused(
                "the body \"\{b.title}\" could not be meshed: \{e.message()}",
              )
          }
          (mesh.positions, mesh.triangles)
        }
        (None, None) => ([], [])
      }
      triangles += facets.length()
      if triangles > MOST_TRIANGLES {
        raise Refused(
          "that makes more than \{MOST_TRIANGLES} triangles: export coarser meshes",
        )
      }
      if part.color is None {
        part.color = (self.look)(b)
      }
      if b.holes is Some(_) {
        warn("the holes of the perforation of `\{b.title}` are not in its mesh")
      }
      let corner = (i : Int32) => i.reinterpret_as_uint()
      let written = @meshio.weld_closed(
          positions.map(p => to.point(p).scale(1.0e-3)),
          facets.map(t => (corner(t.0), corner(t.1), corner(t.2))),
          0.0,
          require_closed=!open,
          as_f32=true,
        ).mesh
      let any = @meshio.has_surviving_facets(
        written.positions,
        written.triangles,
        as_f32=true,
      )
      let closed = !open &&
        any &&
        @meshio.mesh_topology_note(
          written.positions,
          written.triangles,
          as_f32=true,
          require_closed=true,
        )
        is None
      let mut massive = false
      match place.mass.bind(m => m.bodies.iter().find_first(w => w.body == i)) {
        Some({ inertia: Some(inertia), mass, centre, .. }) if mass > 0.0 => {
          // Out of g and g·mm² in the world.
          part.weights.push({
            mass: mass / 1000.0,
            centre: back.point(centre),
            inertia: turned(inertia, back).map(row => row.map(x => x / 1000.0)),
          })
          massive = true
        }
        Some(_) =>
          warn(
            "body `\{b.title}`: its inertia isn't known here, so it adds no mass",
          )
        None =>
          if !open &&
            masses.skipped.iter().find_first(s => s.0 == b.title)
            is Some((_, why)) {
            warn("body `\{b.title}` adds no mass: \{why}")
          }
      }
      let word = collision_word(root, b.name)
      if any {
        drawn.add(written)
      }
      shared = shared && (!any || (word == "mesh" && closed))
      if !any {
        warn(
          "body `\{b.title}` has no triangles at 32-bit float precision: left out of the meshes",
        )
      } else if open {
        let adds = if word == "mesh" {
          "no mass or collision"
        } else {
          "no mass"
        }
        warn(
          "body `\{b.title}` is not a closed solid: it is drawn but adds \{adds}",
        )
      } else if !closed && word == "mesh" {
        let adds = if massive { "no collision" } else { "no mass or collision" }
        warn(
          "body `\{b.title}` has no closed mesh: it is drawn but adds \{adds}",
        )
      }
      match word {
        "mesh" => if closed { solid.add(written) }
        "none" => ()
        _ => {
          // In the box of its mesh, which its flat and round faces reach but for the chord.
          let mut lo = to.point(positions.get(0).unwrap_or(vec3_zero))
          let mut hi = lo
          for p in positions {
            let p = to.point(p)
            lo = vec3(
              Double::min(lo.x, p.x),
              Double::min(lo.y, p.y),
              Double::min(lo.z, p.z),
            )
            hi = vec3(
              Double::max(hi.x, p.x),
              Double::max(hi.y, p.y),
              Double::max(hi.z, p.z),
            )
          }
          match bounded(word, lo, hi) {
            Some(shape) => fitted.push(shape)
            None =>
              warn(
                "body `\{b.title}` has no \{word} to collide with: it has no collision",
              )
          }
        }
      }
    }
    if c != 0 {
      let (said, bad) = override_of(model, c)
      if bad {
        warn(
          "the physical override of `\{label}` is not usable numbers: ignored",
        )
      }
      if said is Some({ inertia: None, .. }) && part.weights.is_empty() {
        warn(
          "the physical override of `\{label}` has no inertia and no closed body to work one out from: ignored",
        )
      }
      part.said = said
    }
    let slow = (count : Int32) => {
      if count > MANY_TRIANGLES {
        warn(
          "the collision mesh of `\{label}` has \{count} triangles, which slows a simulator",
        )
      }
    }
    if !drawn.triangles.is_empty() {
      let file = self.names.file("\{self.stem}-\{label}")
      self.meshes.push((file, drawn.stl(label)))
      part.visual = Some(file)
      if shared {
        slow(drawn.triangles.length())
        part.collision.push(AsMesh(file, Mat::identity()))
      }
    }
    if !shared && !solid.triangles.is_empty() {
      let file = self.names.file("\{self.stem}-\{label}-collision")
      self.meshes.push((file, solid.stl(label)))
      slow(solid.triangles.length())
      part.collision.push(AsMesh(file, Mat::identity()))
    }
    part.collision.append(fitted)
  }
  out
}
