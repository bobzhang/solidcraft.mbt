// The point a scale grows its bodies about. Ported from `bodies_centre` of
// `crates/doc/src/eval.rs` and `scale_point` of `crates/doc/src/construct.rs`.

///|
/// Where the scale's `about` is now, `None` where it says nothing.
fn Run::scale_about(
  self : Run,
  f : Feature,
  bodies : Array[String],
) -> @values.Vec3? raise Failure {
  guard field(f.fields, "about") is Some(about) else { return None }
  match reference(Some(about)) {
    ("centre", _) => {
      let mut all : Box? = None
      for name in bodies {
        guard self.find(name) is Some(i) else {
          raise Failure::Unknown("body `\{name}`")
        }
        guard self.bodies[i].shape.brep is Some(brep) else {
          raise NotCovered("`\{name}`, which this step works on,")
        }
        let own = exact_box(brep)
        all = match all {
          None => Some(own)
          Some(box) =>
            Some({
              lo: @values.vec3(
                fmin(box.lo.x, own.lo.x),
                fmin(box.lo.y, own.lo.y),
                fmin(box.lo.z, own.lo.z),
              ),
              hi: @values.vec3(
                fmax(box.hi.x, own.hi.x),
                fmax(box.hi.y, own.hi.y),
                fmax(box.hi.z, own.hi.z),
              ),
            })
        }
      }
      guard all is Some(box) && (box.lo + box.hi).is_finite() else {
        raise Invalid("the bodies have no centre to scale about")
      }
      Some((box.lo + box.hi).scale(0.5))
    }
    ("pick", fields) => Some(self.scale_point(f, fields.get("at")))
    _ => raise Invalid("damaged design: `about` is not a scale's point")
  }
}

///|
/// A flat face's middle, the end of a round face nearest the pick, else the point the
/// reference is.
fn Run::scale_point(
  self : Run,
  f : Feature,
  at : Json?,
) -> @values.Vec3 raise Failure {
  let (kind, fields) = reference(at)
  if kind != "face" {
    return self.spot(f, at)
  }
  let hit = self.found_face(f, fields)
  guard self.find(hit.body.name) is Some(body) &&
    hit.brep.faces.search_by(g => physical_equal(g, hit.face)) is Some(i) else {
    raise NotCovered("finding a picked face again")
  }
  let faces = FaceFinder::new(self, f).halves(body, i)
  match analytic_of(hit.face.surface) {
    Some(Round(origin, axis, _)) => {
      let mut lo = @double.infinity
      let mut hi = -lo
      for k in faces {
        for l in hit.brep.faces[k].loops {
          guard l is Edges(edges~) else { continue }
          for u in edges {
            guard hit.brep.edges.get(u.edge) is Some(edge) else { continue }
            turning_points(edge, axis, p => {
              let s = (p - origin).dot(axis)
              lo = fmin(lo, s)
              hi = fmax(hi, s)
            })
          }
        }
      }
      if !(lo < hi && hi < @double.infinity) {
        raise NotCovered("the ends of a round face without edges")
      }
      let s = (hit.at - origin).dot(axis)
      let end = if (s - lo).abs() <= (hi - s).abs() { lo } else { hi }
      hit.by.point(origin + axis.scale(end))
    }
    Some(Flat(_, _)) => hit.by.point(flat_middle(hit.brep, faces))
    Some(_) =>
      raise Invalid(
        "this face has no centre to scale about: pick a flat or round face, a vertex or a point",
      )
    None => raise NotCovered("a scale about a face like this")
  }
}
