// Surface lofts blended through points sampled along their sections. Ported from `loft_blend` of
// `crates/doc/src/eval_surface.rs` and the branches of its SurfaceLoft arm that call it; the
// surface is `surfaces`'s `loft_blend`.
//
// The original also blends open sections of a 3D sketch where its exact loft has no answer,
// with a warning; that is left to the exact loft's own refusal.

///|
/// The face through `sections` of `f`, each a body's edges or the one chain of a sketch, leaving
/// its ends with the continuity `orders` (0 … 4 for G0 … G4).
fn Run::blended_loft(
  self : Run,
  f : Feature,
  sections : Array[Map[String, Json]],
  orders : (Int32, Int32),
  crown : (Double, Double),
) -> Unit raise Failure {
  let keys = [
    "blended loft",
    f.id.to_string(),
    "\{orders.0}|\{orders.1}|\{bits(crown.0)}|\{bits(crown.1)}",
  ]
  let mut in_space = false
  let read = []
  for k, section in sections {
    guard text_in(section, "body") is Some(name) else {
      let (ss, chain) = self.sheet_section(f, k, section)
      keys.push(section_key(section, ss))
      read.push(
        @surfaces.BlendSection::Points(
          match chain {
            Flat(segs) =>
              segs
              .map(s => @geom.seg_polyline(s, 1.0e-2))
              .flatten()
              .map(p => ss.plane.to_world(p))
            Space(_) => {
              in_space = true
              self.space_section_points(f, section)
            }
          },
        ),
      )
      continue
    }
    guard points_in(section.get("edges")) is Some(picks) else {
      raise Failure::Invalid("damaged design: `edges` is not a list of points")
    }
    if picks.is_empty() {
      raise Failure::Invalid(
        "a loft section picked from a body needs a chain of its edges",
      )
    }
    guard self.find(name) is Some(i) else {
      raise Failure::Unknown("body `\{name}`")
    }
    let body = self.bodies[i]
    if !body.not_final.is_empty() || body.name_note is Some(_) {
      raise Failure::NotCovered("`\{name}`, which this step works on,")
    }
    self.no_offsets()
    let shape = body.shape.at(self.seen_from(f, body))
    guard shape.brep is Some(brep) else {
      raise Failure::Kernel("a mesh body has no edges to blend from")
    }
    keys.push("\{shape.revision}|\{picks.map(vec_key).join(";")}")
    read.push(Edges(brep, picks))
  }
  let key = keys.join("|")
  guard self.keep(key, () => {
      let made = @surfaces.loft_blend(read, orders, crown, in_space~) catch {
        // what the original's kernel refuses under its own name
        Refused(why) if why.has_prefix("loft blend:") =>
          raise Failure::Invalid(why)
        e => raise sheet_failure(e, "a surface loft")
      }
      Tools([{ brep: made.body, roles: made.faces.map(_ => []), prism: None, }])
    })
    is Tools(tools) else {
    return
  }
  self.add_sheets(f, key, tools)
}

///|
/// The points of a section drawn in a 3D sketch.
fn Run::space_section_points(
  self : Run,
  f : Feature,
  section : Map[String, Json],
) -> Array[@values.Vec3] raise Failure {
  let sketch = whole(section.get("sketch")).unwrap_or(0)
  let entries = []
  for json in list_in(section, "curves") {
    if json is String(id) {
      entries.push((sketch, id))
    }
  }
  let nan = @double.not_a_number
  guard spatial_parts(
      self.read_curves(f, entries, Live),
      @values.vec3(nan, nan, nan),
    )
    is Some(parts) else {
    raise Failure::NotCovered("a surface loft through this 3D sketch section")
  }
  shown_points_of(parts)
}

///|
/// Whether a section's chain ends where it starts.
fn SheetChain::closes(self : SheetChain) -> Bool {
  match self {
    Flat(segs) => @loft.chain_closes(segs)
    Space(spans, _) =>
      spans is [first, ..] &&
      spans.last() is Some(last) &&
      (first.start() - last.end()).len() <= 1.0e-6
  }
}
