// Ported from crates/engine/src/cmd/sketch_inspect.rs (`inspect.center_of_mass`) and
// crates/engine/src/cmd/component_properties.rs (`measure_together`): what bodies weigh, where
// their middle is and how they turn.

///|
/// Why nothing can be said, in a plain sentence.
pub(all) suberror Refused {
  Refused(String)
}

///|
pub impl Show for Refused with fn output(self, logger) {
  let Refused(why) = self
  logger.write_string(why)
}

///|
/// One body. Lengths are in mm, masses in g, inertias in g·mm².
pub struct BodyMass {
  /// Its place in `Model::bodies`.
  body : Int32
  title : String
  material : String
  /// g/cm³.
  density : Double
  volume : Double
  area : Double
  mass : Double
  centre : @values.Vec3
  /// About its centre, along the world's axes; none where it isn't known.
  inertia : Tensor?
}

///|
/// Bodies together.
pub struct Masses {
  volume : Double
  mass : Double
  /// The middle of the mass.
  centre : @values.Vec3
  /// About `centre`, along the world's axes; none when a body's isn't known.
  inertia : Tensor?
  /// The principal moments, the least first, and their axes.
  principal : (Array[Double], Array[@values.Vec3])?
  bodies : Array[BodyMass]
  /// The bodies left out, by title, and why.
  skipped : Array[(String, String)]
  /// The bodies whose inertia isn't known, by title, and why.
  no_inertia : Array[(String, String)]
}

///|
/// The bodies meant by `names`, their titles in the browser; every body for no names.
fn chosen(
  bodies : Array[@build.Shown],
  names : Array[String],
) -> Array[Int32] raise Refused {
  for name in names {
    if !bodies.iter().any(b => b.title == name) {
      raise Refused("There is no body named \"\{name}\".")
    }
  }
  let out = []
  for i, b in bodies {
    if names.is_empty() || names.contains(b.title) {
      out.push(i)
    }
  }
  out
}

///|
/// The bodies with these titles, or of all, that lack a step of the design, and why: what is
/// measured of them is the body as it is without it.
pub fn unfinished(
  model : @build.Model,
  names : Array[String],
) -> Array[(String, String)] {
  model
  .bodies()
  .filter(b => names.is_empty() || names.contains(b.title))
  .filter_map(b => b.not_final.map(why => (b.title, why)))
}

///|
/// The steps of the design that are not built, by name, and why: the bodies they make or change
/// are not there or not final.
pub fn unbuilt(model : @build.Model) -> Array[(String, String)] {
  let out = []
  for f in model.features() {
    if f.outcome is NotCovered(_) {
      out.push((f.name, f.reason().unwrap_or("")))
    }
  }
  out
}

///|
/// The turn and scale of a placement, row by row.
fn linear(place : @build.Placement) -> Tensor {
  tensor((r, c) => place.columns[c][r])
}

///|
fn column(t : Tensor, c : Int32) -> @values.Vec3 {
  @values.vec3(t[0][c], t[1][c], t[2][c])
}

///|
/// The inverse, for a map that doesn't flatten.
fn inverse(t : Tensor) -> Tensor? {
  let (x, y, z) = (column(t, 0), column(t, 1), column(t, 2))
  let det = x.dot(y.cross(z))
  guard det.abs() > 1.0e-14 else { return None }
  let rows = [y.cross(z), z.cross(x), x.cross(y)].map(row => {
    row.scale(1.0 / det)
  })
  Some(rows.map(row => [row.x, row.y, row.z]))
}

///|
/// What a body measures: its volume, its centre and how it lies about that.
priv struct Measured {
  volume : Double
  area : Double
  centre : @values.Vec3
  gyration : Tensor
  place : @build.Placement
}

///|
fn Measured::at(self : Measured, place : @build.Placement) -> Measured? {
  if self.place == place {
    return Some(self)
  }
  guard inverse(linear(self.place)) is Some(back) else { return None }
  let l = times(linear(place), back)
  let from = self.place.columns[3]
  let to = place.columns[3]
  let c = self.centre - @values.vec3(from[0], from[1], from[2])
  let moved = column(l, 0).scale(c.x) +
    column(l, 1).scale(c.y) +
    column(l, 2).scale(c.z)
  let det = column(l, 0).dot(column(l, 1).cross(column(l, 2))).abs()
  Some({
    volume: self.volume * det,
    area: self.area,
    centre: moved + @values.vec3(to[0], to[1], to[2]),
    gyration: times(times(l, self.gyration), transposed(l)),
    place,
  })
}

///|
/// The mass, the centre of mass and the inertia of the bodies with these titles, or of all, each
/// at its material's density (`inspect.center_of_mass`, and what Properties adds to it).
pub fn masses(
  model : @build.Model,
  names~ : Array[String] = [],
) -> Masses raise Refused {
  let shown = model.bodies()
  let found = weigh(model, shown, chosen(shown, names))
  if found.bodies.is_empty() {
    raise Refused(
      // An open surface is the least of the reasons.
      match
        [..found.skipped.filter(s => s.1 != OPEN_SURFACE), ..found.skipped] {
        [(title, why), ..] => "There is no body to weigh: \"\{title}\": \{why}."
        [] => "There are no bodies."
      },
    )
  }
  found
}

///|
/// Why there is nothing exact to look at of a body.
fn no_shape(b : @build.Shown) -> String {
  if b.mesh is Some(_) {
    "it is a mesh: use Convert Mesh to make it a solid first"
  } else {
    "its shape isn't known here"
  }
}

///|
/// The same as a sentence.
fn without_shape(b : @build.Shown) -> String {
  if b.mesh is Some(_) {
    "\{b.title} is a mesh: use Convert Mesh to make it a solid first."
  } else {
    "The shape of \{b.title} isn't known here."
  }
}

///|
const OPEN_SURFACE : String = "it encloses no volume"

///|
/// Whether a closed body with this skin can have this volume: a flat plate a millionth as thick as
/// it is wide still can.
fn fair(volume : Double, area : Double) -> Bool {
  volume.is_finite() && volume > 1.0e-12 * area * area.sqrt()
}

///|
/// What the bodies at these places of `shown` weigh; `all`: also those the user leaves out of
/// the mass.
fn weigh(
  model : @build.Model,
  shown : Array[@build.Shown],
  which : Array[Int32],
  all~ : Bool = false,
) -> Masses raise Refused {
  let materials = Materials::of(model)
  let bodies : Array[BodyMass] = []
  let skipped : Array[(String, String)] = []
  let no_inertia : Array[(String, String)] = []
  // A body placed several times is measured once.
  let known : Map[Int32, Measured] = Map([])
  for i in which {
    let b = shown[i]
    let skip = (why : String) => skipped.push((b.title, why))
    if b.brep is None && b.mesh is None {
      skip(no_shape(b))
      continue
    }
    if b.sheet || (b.mesh is Some(mesh) && !mesh.body().closed) {
      skip(OPEN_SURFACE)
      continue
    }
    if !all && !materials.adds_mass(b.name) {
      skip("it is left out of the mass")
      continue
    }
    let again = match (b.mesh, known.get(b.own_revision)) {
      (Some(mesh), _) =>
        match mesh.body().moments() {
          Some((volume, centre, gyration)) =>
            Some({
              volume,
              area: mesh.body().area(),
              centre,
              gyration,
              place: b.place,
            })
          None => None
        }
      (None, Some(m)) => m.at(b.place)
      (None, None) => None
    }
    let m = match again {
      Some(m) => m
      None => {
        guard b.brep is Some(brep) else {
          skip("its volume can't be worked out")
          continue
        }
        let (found, inertia) = @tess.measure_inertia(brep) catch {
          e => {
            skip(e.message())
            continue
          }
        }
        {
          volume: found.volume,
          area: found.area,
          centre: found.centre,
          gyration: gyration(inertia, found.volume),
          place: b.place,
        }
      }
    }
    if again is None {
      known[b.own_revision] = m
    }
    if !fair(m.volume, m.area) {
      skip("its volume can't be worked out; its shape is probably faulty")
      continue
    }
    let (material, density) = materials.body(b.name)
    // g/cm³ times mm³ is mg.
    let mass = (volume : Double) => volume * density / 1000.0
    let part = match b.holes {
      None =>
        {
          body: i,
          title: b.title,
          material,
          density,
          volume: m.volume,
          area: m.area,
          mass: mass(m.volume),
          centre: m.centre,
          inertia: Some(from_gyration(m.gyration, mass(m.volume))),
        }
      Some({ unknown: Some(why), .. }) => {
        skip(why)
        continue
      }
      Some(holes) => {
        // The record of a perforated sheet lacks its holes.
        let volume = m.volume - holes.volume
        no_inertia.push(
          (b.title, "how its perforations change its inertia isn't known here"),
        )
        {
          body: i,
          title: b.title,
          material,
          density,
          volume,
          area: m.area + holes.area,
          mass: mass(volume),
          centre: m.centre +
          (m.centre - holes.centre).scale(holes.volume / volume),
          inertia: None,
        }
      }
    }
    if !part.volume.is_finite() ||
      !(part.centre.x + part.centre.y + part.centre.z).is_finite() {
      skip("its measure is not finite")
      continue
    }
    bodies.push(part)
  }
  together(bodies, skipped, no_inertia)
}

///|
fn together(
  bodies : Array[BodyMass],
  skipped : Array[(String, String)],
  no_inertia : Array[(String, String)],
) -> Masses {
  let mut top = 0.0
  for b in bodies {
    top = top.fmax(b.density)
  }
  let mut volume = 0.0
  let mut mass = 0.0
  // By the largest density, so that tiny ones don't vanish.
  let mut weight = 0.0
  let mut moment = @values.vec3_zero
  for b in bodies {
    volume += b.volume
    mass += b.mass
    let own = b.volume * (b.density / top)
    weight += own
    moment = moment + b.centre.scale(own)
  }
  let centre = if weight.abs() > 1.0e-300 {
    moment.scale(1.0 / weight)
  } else {
    @values.vec3_zero
  }
  let mut inertia : Tensor? = Some(tensor((_, _) => 0.0))
  for b in bodies {
    inertia = match (inertia, b.inertia) {
      (Some(sum), Some(own)) => {
        let own = shifted(own, b.mass, b.centre - centre)
        Some(tensor((r, c) => sum[r][c] + own[r][c]))
      }
      _ => None
    }
  }
  if inertia is Some(sum) && !finite(sum) {
    inertia = None
  }
  {
    volume,
    mass,
    centre,
    inertia,
    principal: match inertia {
      Some(t) => principal(t)
      None => None
    },
    bodies,
    skipped,
    no_inertia,
  }
}
