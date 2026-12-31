// A finished Form: the body that its patches make, new or combined with others. Ported from the
// `Form` part of `evaluate` of `crates/doc/src/eval.rs`, and `form_tool`.

///|
fn form_failure(e : @forms.FormError) -> Failure {
  let @forms.FormError(why) = e
  if why.contains("isn't built here yet") {
    NotCovered(why)
  } else {
    Failure::Invalid(why)
  }
}

///|
fn Run::form_step(self : Run, f : Feature) -> Unit raise Failure {
  guard f.fields.get("definition") is Some(saved) else {
    raise Failure::Invalid("damaged design: a Form without `definition`")
  }
  let tolerance = self.length_of(f, "tolerance")
  let (definition, _) = @forms.Definition::of_json(saved).opened() catch {
    e => raise form_failure(e)
  }
  let (definition, curves) = self.followed_form(f, definition)
  let key = "form|\{f.id}|\{bits(tolerance)}|\{saved.stringify()}|\{curves}"
  guard self.keep(key, () => {
      let made = try {
        @formsteps.check_result(definition)
        @formsteps.convert(definition, tolerance)
      } catch {
        e => raise form_failure(e)
      }
      if @formsteps.crossing_note(made.body) is Some(note) {
        say_again([note])
      }
      Tools([
        {
          brep: made.body,
          roles: made.roots.mapi((i, root) => {
            ["FormPatch\{root + 1}", "FormPiece\{i + 1}"]
          }),
          prism: None,
        },
      ])
    })
    is Tools(tools) else {
    return
  }
  let operation = f.text("operation", "new_body")
  let separate = () => self.apply(f, key, tools, "new_body", [])
  if operation == "new_body" {
    separate()
    return
  }
  if tools.any(t => t.brep.regions.length() < 2) {
    self.notes.push(
      "Open Form kept separately; match a face or thicken it before combining",
    )
    separate()
    return
  }
  let before = self.bodies.copy()
  let counter = self.counter
  let touched = self.touched.copy()
  let notes = self.notes.copy()
  try {
    let named = self.tool_targets(f, operation)
    let near = []
    for i in self.targets(f, named) {
      if self.bodies[i].shape.brep is Some(brep) {
        let around = exact_box(brep)
        near.push((around.lo, around.hi))
      }
    }
    for tool in tools {
      if @formsteps.crossing(tool.brep, near~) is Some((a, b, at)) {
        raise Failure::Invalid(
          "the Form crosses itself: its faces \{a} and \{b} cross at (\{fixed3(at.x)}, \{fixed3(at.y)}, \{fixed3(at.z)})",
        )
      }
    }
    self.apply(f, key, tools, operation, named)
    self.check_combined(before, operation)
  } catch {
    NotCovered(what) => raise NotCovered(what)
    e => {
      self.bodies = before
      self.counter = counter
      self.touched = touched
      self.notes = notes
      self.notes.push("Form kept separately: \{e.message()}")
      separate()
    }
  }
}

///|
/// Refuse what a Form made of the bodies unless each that it changed is one solid.
fn Run::check_combined(
  self : Run,
  before : Array[Body],
  operation : String,
) -> Unit raise Failure {
  let changed = self.bodies.filter(b => {
    match before.iter().find_first(old => old.name == b.name) {
      Some(old) => !physical_equal(old.shape, b.shape)
      None => true
    }
  })
  if changed.is_empty() {
    let removed = before.any(old => self.find(old.name) is None)
    if !removed {
      raise Failure::Invalid("the Form does not change its target")
    }
    if operation != "cut" {
      raise Failure::Invalid("combining the Form did not produce one solid")
    }
  }
  for body in changed {
    let whole = match body.shape.brep {
      Some(brep) if !body.is_surface() => {
        let lumps = @boolean.lumps(brep) catch { _ => [] }
        lumps.length() == 1
      }
      _ => false
    }
    if !whole {
      raise Failure::Invalid(
        "combining the Form must produce a single solid per changed body",
      )
    }
  }
}
