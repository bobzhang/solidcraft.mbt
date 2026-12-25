// New in this port, not ported: the planes that the flat faces of boxes and cylinders were made on.
// The original extrudes both (`box_solid`, `cylinder`; crates/kernel-solidcore/src/build.rs), a
// box upwards; the faces keep their planes when a later step takes part of them away.

///|
/// Per face of a body, the pieces of planes of the box or the cylinder that made it by its name;
/// none for any other face.
fn Run::canvases(
  self : Run,
  names : Array[FaceName],
) -> Array[Array[@faces.Canvas]] raise Failure {
  let made : Map[String, Array[@faces.Canvas]] = Map([])
  let out = []
  for face in names {
    guard face.verified &&
      face.aliases.is_empty() &&
      strip_piece(face.name) is name &&
      !name.contains("@") &&
      name.strip_prefix("F") is Some(rest) &&
      rest.split_once(":") is Some((id, _)) else {
      out.push([])
      continue
    }
    let all = match made.get(id.to_owned()) {
      Some(all) => all
      None => {
        let maker = self.document.features.filter(f => {
          f.id.to_string() == id.to_owned()
        })
        let all = if maker is [f] { self.canvases_of(f) } else { [] }
        made[id.to_owned()] = all
        all
      }
    }
    out.push(all)
  }
  out
}

///|
fn Run::canvases_of(
  self : Run,
  f : Feature,
) -> Array[@faces.Canvas] raise Failure {
  match f.kind {
    "box" if !(field(f.fields, "turn") is Some(_)) => {
      let s = @values.vec3(
        self.length_of(f, "length"),
        self.length_of(f, "width"),
        self.length_of(f, "height"),
      )
      let at = self.point(f.fields.get("corner"))
      let corner = if is_on(f.fields, "centred") {
        at - s.scale(0.5)
      } else {
        at
      }
      let up = @values.vec3(0.0, 0.0, 1.0)
      let (x, y, z) = (s.x, s.y, s.z)
      let vec = @values.vec3
      let out = []
      for t in [0.0, z] {
        out.push(
          @faces.Canvas::cap(
            corner + vec(0.0, 0.0, t),
            corner + vec(x, y, t),
            up,
          ),
        )
      }
      let half = (
        vec(0.5 * x, 0.0, 0.0),
        vec(0.0, 0.5 * y, 0.0),
        vec(0.0, 0.0, 0.5 * z),
      )
      let middle = corner + s.scale(0.5)
      for t in [-1.0, 1.0] {
        out.push({ centre: middle + half.0.scale(t), half: (half.1, half.2), })
        out.push({ centre: middle + half.1.scale(t), half: (half.0, half.2), })
      }
      out
    }
    "cylinder" if list_in(f.fields, "references").is_empty() => {
      guard @geom.plane_from_normal(
          self.point(f.fields.get("base")),
          self.axis(f),
        )
        is Some(plane) else {
        return []
      }
      let r = self.length_of(f, "radius")
      let n = plane.x.cross(plane.y)
      [0.0, self.length_of(f, "height")].map(t => {
        let c = plane.origin + n.scale(t)
        // the box round the control points of the circle's four arcs, from its seam on
        let mut lo = c
        let mut hi = c
        for k in 0..<8 {
          let turn = @primitives.SEAM_ANGLE +
            k.to_double() * 0.25 * 3.141592653589793
          let out = if k % 2 == 0 { r } else { r * 2.0.sqrt() }
          let p = c +
            plane.x.scale(out * @det.cos(turn)) +
            plane.y.scale(out * @det.sin(turn))
          lo = @values.vec3(fmin(lo.x, p.x), fmin(lo.y, p.y), fmin(lo.z, p.z))
          hi = @values.vec3(fmax(hi.x, p.x), fmax(hi.y, p.y), fmax(hi.z, p.z))
        }
        @faces.Canvas::cap(lo, hi, n)
      })
    }
    _ => []
  }
}
