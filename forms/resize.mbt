// Other parameters for the primitive a Form began as. Ported from `set_parameters` of
// `crates/engine/src/forms_prototype.rs`.

///|
/// Give the primitive other parameters, as one step. Once the cage has been sculpted only its
/// dimensions can change: `measure` gives the lowest and the highest corner of the finished body,
/// and the cage is stretched until that body has them within `tolerance`.
pub fn Form::set_parameters(
  self : Form,
  parameters : Parameters,
  tolerance : Double,
  measure : (Definition) -> (@values.Vec3, @values.Vec3) raise FormError,
) -> Unit raise FormError {
  let definition = self.definition
  if definition.pipe is Some(pipe) {
    deny(
      if pipe.extrude is Some(_) {
        "use Extrude settings to regenerate from its source profile"
      } else {
        "use Pipe settings to regenerate its source path"
      },
    )
  }
  if definition.hierarchy is Some(_) {
    deny(
      "primitive parameter changes on hierarchical Forms are not supported yet",
    )
  }
  let before = definition.parameters
  let built = parameters.build()
  let sculpted = before.build() != definition.cage
  let cage = if parameters.kind != before.kind ||
    parameters.segments != before.segments ||
    parameters.radii != before.radii ||
    parameters.path != before.path {
    if sculpted {
      deny(
        "changing primitive topology after sculpting requires shape-preserving resampling, which is not implemented yet",
      )
    }
    built
  } else if sculpted {
    stretched(definition, parameters, tolerance, measure)
  } else {
    built
  }
  if cage == definition.cage && parameters != before {
    self.checkpoint()
    self.redo.clear()
    self.revision += 1
  }
  self.replace_cage(cage, None)
  self.definition = { ..self.definition, parameters, }
}

///|
fn size_along(
  box : (@values.Vec3, @values.Vec3),
) -> Array[Double] raise FormError {
  let (low, high) = box
  let size = high - low
  if !low.is_finite() ||
    !high.is_finite() ||
    size.x < 0.0 ||
    size.y < 0.0 ||
    size.z < 0.0 {
    deny("Form CAD bounds must be finite and nonempty")
  }
  [size.x, size.y, size.z]
}

///|
/// The cage stretched along its axes about the middle of the body until this has the dimensions.
fn stretched(
  definition : Definition,
  parameters : Parameters,
  tolerance : Double,
  measure : (Definition) -> (@values.Vec3, @values.Vec3) raise FormError,
) -> Cage raise FormError {
  let old = definition.parameters.dimensions
  let new = parameters.dimensions
  let wanted = [new.0, new.1, new.2]
  let changed = [new.0 != old.0, new.1 != old.1, new.2 != old.2]
  if !changed.contains(true) {
    return definition.cage
  }
  let first = measure(definition)
  let mut last = size_along(first)
  let center = (first.0 + first.1).scale(0.5)
  let mut before = [1.0, 1.0, 1.0]
  let factors = [1.0, 1.0, 1.0]
  for i in 0..<3 {
    if changed[i] {
      if last[i] <= 1.0e-8 {
        deny("a Form dimension cannot scale an axis with no CAD extent")
      }
      factors[i] = wanted[i] / last[i]
    }
  }
  for _ in 0..<6 {
    let cage = {
      ..definition.cage,
      points: definition.cage.points.map(p => {
        let q = p - center
        center +
        @values.vec3(q.x * factors[0], q.y * factors[1], q.z * factors[2])
      }),
    }
    cage.validate()
    let sizes = size_along(measure({ ..definition, cage, parameters, }))
    let missed = [0, 1, 2].filter(i => {
      changed[i] && !((sizes[i] - wanted[i]).abs() <= tolerance)
    })
    if missed.is_empty() {
      return cage
    }
    let used = factors.copy()
    for i in missed {
      let response = sizes[i] - last[i]
      let step = factors[i] - before[i]
      if response.abs() <= 1.0e-10 || step.abs() <= 1.0e-12 {
        deny("the fixed Form support prevents the requested CAD dimension")
      }
      let next = factors[i] + (wanted[i] - sizes[i]) * step / response
      if !next.is_finite() || next <= 1.0e-8 {
        deny(
          "the requested Form CAD dimension is incompatible with its support",
        )
      }
      factors[i] = next
    }
    last = sizes
    before = used
  }
  deny("Form CAD dimensions did not converge within the fitting tolerance")
}
