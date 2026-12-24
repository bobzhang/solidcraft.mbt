// Copies of a Stitch: each sews copies of its other bodies into the copy of its first body, or
// into its result where that wasn't copied. Ported from `replay_features` (its Stitch part) and
// `stitch_result` of crates/doc/src/eval.rs.

///|
/// A Stitch as it was done, for copies of it.
priv struct Sewn {
  /// The body the others were sewn into, and those, seen from it.
  first : String
  others : Array[Shape]
  tolerance : Double
  /// Whether its result is a body of its own, and that one's name.
  named : Bool
  into : String
  missing : Array[String]
}

///|
fn Run::copy_stitch(
  self : Run,
  f : Feature,
  source : Feature,
  sewn : Sewn,
  copies : Array[Copy],
  copying : Copying,
) -> Unit raise Failure {
  for why in sewn.missing {
    if !self.doubts.contains(why) {
      self.doubts.push(why)
    }
  }
  // The result, found by what made it.
  let result = self.bodies
    .iter()
    .find_first(b => {
      if sewn.named {
        b.feature == source.id
      } else {
        b.name == sewn.into
      }
    })
  let own = (name : String) => {
    copying.made.get(name).unwrap_or([]).filter(c => self.find(c.1) is Some(_))
  }
  let of_result = match result {
    Some(b) => own(b.name)
    None => []
  }
  let of_first = result is None || (sewn.named && of_result.is_empty())
  let made = if of_first { own(sewn.first) } else { of_result }
  if result is None && made.is_empty() {
    raise Unknown("the body \{source.name} sewed `\{sewn.first}` into")
  }
  let touched = []
  for copy in copies {
    let name = match
      (made.iter().find_first(c => c.0 == copy.instance), result) {
      (Some((_, name)), _) => name
      (None, Some(b)) => b.name
      (None, None) =>
        raise Unknown("the body \{source.name} sewed `\{sewn.first}` into")
    }
    guard self.find(name) is Some(at) else { raise Unknown("body `\{name}`") }
    let body = self.bodies[at]
    if body.component != f.component {
      raise NotCovered("copies of a feature of another component")
    }
    if body.shape.brep is None {
      raise NotCovered("`\{name}`, which this step works on,")
    }
    let parts = [
      body.shape,
      ..sewn.others.map(other => {
        self.moved(
          f,
          other,
          copy.place,
          "\{copy.instance}",
          copied_names(other.faces, f.id, copy.instance),
        )
      }),
    ]
    let key = "stitch copy|\{f.id}|\{keyed(parts.map(s => s.revision))}|\{bits(sewn.tolerance)}\{self.naming_key(name)}"
    let shape = self.one(key, () => {
      let made = @surfaces.stitch(parts.filter_map(s => s.brep), sewn.tolerance) catch {
        e => raise sheet_failure(e, "stitching")
      }
      let shape = self.remade(f, name, made, parts)
      let open = @surfaces.boundary_edges(made.body)
      { ..shape, said: if open > 0 { "open:\{open}" } else { "" }, }
    })
    self.change(at, shape)
    // Sewn closed, a surface is a solid.
    self.bodies[at] = { ..self.bodies[at], sheet: false, }
    if of_first && sewn.named && result is Some(b) && b.name != name {
      copying.made.get_or_init(b.name, () => []).push((copy.instance, name))
    }
    if !touched.contains(name) {
      touched.push(name)
    }
  }
  if !is_on(source.fields, "allow_open") {
    for name in touched {
      if self.find(name) is Some(i) &&
        self.bodies[i].shape.said.strip_prefix("open:") is Some(open) {
        self.notes.push(
          "Stitch result `\{name}` remains open (boundary edges: \{open}).",
        )
      }
    }
  }
}
