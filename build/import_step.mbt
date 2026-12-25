// The bodies of a STEP file kept in the design. Ported from the `Import` arm of
// `eval_feature_kind`, `import_body_names` and `import_warning` of `crates/doc/src/eval.rs`, and
// `numbered_tool` of `crates/doc/src/lineage.rs`; `finish` of
// `crates/kernel-solidcore/src/step_in/mod.rs` for what it says of a file without bodies.
//
// The file is read by the package `step`. The feature has no units, scale or placement of its
// own: the file's units and assembly say where its bodies are, in millimetres. Its `components`
// are the file's tree of parts, which the timeline doesn't use.

///|
/// The STEP text of an import, and a key that tells it from any other.
fn Run::step_text(self : Run, f : Feature) -> (Bytes, String) raise Failure {
  if field(f.fields, "records") is Some(_) ||
    field(f.fields, "records_blob") is Some(_) {
    raise Failure::NotCovered("an import that is no STEP file")
  }
  let file = f.text("file", "")
  let text = f.text("step", "")
  if !text.is_empty() {
    return (@utf8.encode(text), "text|\{text}")
  }
  let name = f.text("step_blob", "")
  if !name.is_empty() {
    let kept = self.design.blob(name) catch {
      e => raise Failure::Invalid(e.to_string())
    }
    if kept is Some(bytes) {
      return (bytes, name)
    }
  }
  raise Failure::Invalid(
    "the bodies of the linked file \{file} are not in this design: it was saved without them, and they have not been read from the file since; Update Links reads them",
  )
}

///|
/// The names of an import's bodies in the order of its file: those of `given` or their own,
/// made different from each other and `taken`. The names given past the file's last body are of
/// bodies that are not read, and no other body takes them.
fn import_names(
  taken : Set[String],
  given : Array[String],
  own : Array[String],
  skip : Set[UInt64],
) -> Array[String?] {
  for i in own.length()..<given.length() {
    let kept = given[i].trim().to_owned()
    if !kept.is_empty() {
      taken.insert(kept)
    }
  }
  // Where the search for a free number goes on, for thousands of bodies of one name.
  let next : Map[String, Int32] = Map([])
  own.mapi((k, name) => {
    if skip.contains(k.to_uint64()) {
      return None
    }
    let base = match given.get(k) {
      Some(n) if !n.trim().is_empty() => n
      _ => name
    }
    let base = if base.trim().is_empty() {
      "Body"
    } else {
      base.trim().to_owned()
    }
    let mut name = base
    let mut i = next.get(base).unwrap_or(2)
    while taken.contains(name) {
      name = "\{base} (\{i})"
      i += 1
    }
    next[base] = i
    taken.insert(name)
    Some(name)
  })
}

///|
/// What a step says of a file: every body that is not in the design, and three things more.
fn import_warning(notes : Array[String]) -> String? {
  let refused = (note : String) => note.contains(": not imported:")
  let shown = notes.filter(refused)
  let others = notes.filter(n => !refused(n))
  for i, n in others {
    if i < 3 {
      shown.push(n)
    }
  }
  if shown.is_empty() {
    return None
  }
  let more = if others.length() > 3 {
    " (+\{others.length() - 3} more)"
  } else {
    ""
  }
  Some(shown.join("; ") + more)
}

///|
fn Run::import_step(self : Run, f : Feature) -> Unit raise Failure {
  if field(f.fields, "records") is Some(Object(records)) {
    return self.import_records(f, records)
  }
  // The names faces have in the design they were linked from.
  if list_in(f.fields, "link_faces")
    .iter()
    .any(faces => faces is Array([_, ..])) {
    raise Failure::NotCovered("the bodies of a linked design")
  }
  let closed = is_on(f.fields, "closed_surface_models")
  let (bytes, source) = self.step_text(f)
  let key = "import|\{closed}|\{source}"
  guard self.keep(key, () => {
      let read = @step.read(bytes, closed_surfaces=closed) catch {
        Refused(why) => raise Failure::Kernel(why)
        NotCovered(why) => raise Failure::NotCovered(why)
      }
      Read(read)
    })
    is Read(read) else {
    return
  }
  // Every body of the file in its order: what was read, or why it wasn't.
  let every : Array[(String, Result[@step.Part, @step.StepError])] = []
  // The places of those with a face that could not be read.
  let lacking : Set[Int32] = Set([])
  let mut next = 0
  for i, part in read.parts {
    while read.left_out.get(next) is Some(l) && l.at == every.length() {
      every.push((l.name, Err(l.why)))
      next += 1
    }
    if read.lacking.contains(i) {
      lacking.insert(every.length())
    }
    every.push((part.name, Ok(part)))
  }
  for i in next..<read.left_out.length() {
    every.push((read.left_out[i].name, Err(read.left_out[i].why)))
  }
  if every.is_empty() {
    raise Failure::Invalid(
      "the operation failed: STEP import: no bodies (\{read.notes.join("; ")})",
    )
  }
  let all = match field(f.fields, "body_index") {
    // SolidCraft has no place in its lists for a body it couldn't read. That is known by how
    // many names it kept; else one that is damaged is taken for one.
    None => {
      let names = f.body_names.length()
      every
      .mapi((k, b) => (k, b))
      .filter(b => {
        match b.1.1 {
          Ok(_) => true
          Err(why) =>
            names != read.parts.length() &&
            (names == every.length() || why is NotCovered(_))
        }
      })
    }
    // One body of the file, by its place in it.
    index =>
      match whole(index) {
        Some(i) if i < every.length().to_uint64() =>
          [(i.to_int(), every[i.to_int()])]
        Some(i) =>
          raise Failure::Kernel(
            "STEP body_index \{i} is out of range: the file has \{every.length()} body slots",
          )
        None =>
          raise Failure::Invalid("damaged design: `body_index` is no number")
      }
  }
  if all.iter().all(b => b.1.1 is Err(_)) {
    let why = read.notes.join("; ")
    if every.iter().any(b => b.1 is Err(NotCovered(_))) {
      raise Failure::NotCovered(
        "a STEP file whose bodies can't be read (\{why})",
      )
    }
    raise Failure::Invalid(
      match field(f.fields, "body_index") {
        None => "the operation failed: STEP import: no bodies (\{why})"
        Some(_) =>
          "the operation failed: STEP body_index \{all[0].0} could not be imported (\{why})"
      },
    )
  }
  let skip : Set[UInt64] = Set([])
  for i in list_in(f.fields, "skip") {
    guard whole(Some(i)) is Some(i) else {
      raise Failure::Invalid("damaged design: `skip` is not a list of numbers")
    }
    skip.insert(i)
  }
  let names = import_names(
    self.names(),
    f.body_names,
    all.map(b => b.1.0),
    skip,
  )
  let components = object_in(self.document.root.get("body_components"))
  let offsets = object_in(self.document.root.get("body_offsets"))
  for k, name in names {
    guard name is Some(name) else { continue }
    let component = whole(components.get(name)).unwrap_or(f.component)
    let (place, (_, body)) = all[k]
    match body {
      Ok(part) => {
        let not_final = []
        if offsets.contains(name) {
          not_final.push("It is moved on its own, which can't be rebuilt yet.")
        }
        if lacking.contains(place) {
          not_final.push("Some of its faces can't be read from the file.")
        }
        let shape = self.one(
          "\{key}|\{f.id}|\{place}\{self.naming_key(name)}",
          () => {
            // A file names no faces: they are known by their places in it.
            let roles = Array::makei(part.body.faces.length(), i => {
              ["face:\{i}"]
            })
            let own = self.names_in(name, made_names(roles, f.id))
            Shape::new(Some(part.body), own)
          },
        )
        self.add(
          f,
          name,
          shape,
          component~,
          not_final~,
          file_look=FileLook::of(part, shape.faces),
        )
      }
      Err(why) =>
        self.add(f, name, nothing, component~, not_final=[
          "It is not there: \{why.message()}.",
        ])
    }
  }
  if import_warning(read.notes) is Some(warning) {
    self.notes.push(warning)
  }
}
