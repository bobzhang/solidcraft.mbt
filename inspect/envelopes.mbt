// Component envelopes in the checks, ported from crates/engine/src/cmd/envelopes.rs. The box a
// Bounding Solid makes around all of a component is left out unless a call names it, and never
// compared with a body it is around; or it stands in for the bodies inside it.

///|
priv struct Envelopes {
  /// The envelopes by their titles, with the path of each, and the paths of all bodies.
  paths : Map[String, Array[UInt64]]
  body_paths : Map[String, Array[UInt64]]
  /// Which envelope stands in for a body: the outermost around it.
  holder : Map[String, String]
}

///|
fn Envelopes::of(
  _model : @build.Model,
  shown : Array[@build.Shown],
) -> Envelopes {
  // None yet: build/ does not make them.
  let made : Array[String] = []
  let out : Envelopes = {
    paths: Map([]),
    body_paths: Map([]),
    holder: Map([]),
  }
  if made.is_empty() {
    return out
  }
  // Each with its box in its own frame, and the way there.
  let around = []
  for b in shown {
    out.body_paths[b.title] = b.path
    guard made.contains(b.name) else { continue }
    out.paths[b.title] = b.path
    guard b.brep is Some(brep) &&
      way(b.place, @build.Placement::identity()) is Some(into) else {
      continue
    }
    let inf = 1.0e300
    let mut lo = @values.vec3(inf, inf, inf)
    let mut hi = -lo
    for v in brep.vertices {
      let p = into(v.point)
      lo = @values.vec3(
        -(-lo.x).fmax(-p.x),
        -(-lo.y).fmax(-p.y),
        -(-lo.z).fmax(-p.z),
      )
      hi = @values.vec3(hi.x.fmax(p.x), hi.y.fmax(p.y), hi.z.fmax(p.z))
    }
    around.push((b.path.length(), b.title, b.path, lo, hi, into))
  }
  around.sort_by_key(e => e.0)
  for b in shown {
    let is_envelope = out.paths.contains(b.title)
    let mut box = None
    for e in around {
      let (depth, title, path, lo, hi, into) = e
      if title == b.title ||
        !b.path.has_prefix(path) ||
        (is_envelope && depth >= b.path.length()) {
        continue
      }
      if box is None {
        box = b.bounds()
      }
      guard box is Some((from, to)) else { break }
      let near = match b.brep {
        Some(brep) => brep.tolerance.fmax(1.0e-6)
        None => 1.0e-6
      }
      let within = (x : Double, lo : Double, hi : Double) => {
        x >= lo - near && x <= hi + near
      }
      let corners = [from, to]
      let inside = (0)
        .until(8)
        .all(k => {
          let p = into(
            @values.vec3(
              corners[k & 1].x,
              corners[(k >> 1) & 1].y,
              corners[(k >> 2) & 1].z,
            ),
          )
          within(p.x, lo.x, hi.x) &&
          within(p.y, lo.y, hi.y) &&
          within(p.z, lo.z, hi.z)
        })
      if inside {
        out.holder[b.title] = title
        break
      }
    }
  }
  out
}

///|
/// Whether a body takes part where no bodies are named: with `standing` those inside no
/// envelope, else those that are none.
fn Envelopes::usual(self : Envelopes, title : String, standing : Bool) -> Bool {
  if standing {
    !self.holder.contains(title)
  } else {
    !self.paths.contains(title)
  }
}

///|
/// The bodies named, each inside an envelope as that.
fn Envelopes::standing_in(
  self : Envelopes,
  titles : Array[String],
) -> Array[String] {
  titles.map(t => self.holder.get(t).unwrap_or(t))
}

///|
/// Whether one of the two is an envelope around the other.
fn Envelopes::encloses(self : Envelopes, a : String, b : String) -> Bool {
  let around = (envelope : String, body : String) => {
    self.paths.get(envelope) is Some(at) &&
    self.body_paths.get(body) is Some(path) &&
    path.has_prefix(at)
  }
  a != b && (around(a, b) || around(b, a))
}
