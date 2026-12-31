// Transform Face and Draft. The original: crates/kernel-solidcore/src/offset_backend.rs
// (transform_face, draft) over solidcore's solidcore-kernel/src/offset/draft/definition.rs,
// whose rules for the drafted surfaces (plane_draft, cone_draft) are ported here.

///|
/// A flat face takes only the part of a shift along its own normal, and what divides it from
/// the rest of its plane stays where it is.
fn Mover::flat_motion(f : MFace, m : Motion) -> Mover {
  match f.sup {
    Plane(o, n) => {
      let turned = m.turn(n)
      let to = m.point(o)
      // the same plane, reached by the turn about the pivot and a shift along the new normal
      let about = { ..m, shift: v3(0.0, 0.0, 0.0), }
      let along = (to - about.point(o)).dot(turned)
      let m = { ..m, shift: turned.scale(along), }
      { ..Mover::motion(f, m), carry: (g, _) => g, }
    }
    _ => Mover::motion(f, m)
  }
}

///|
/// Which way the moved faces go: `Some(true)` where none goes into the material,
/// `Some(false)` where none goes out of it, `None` where both happen.
fn Model::sense(
  self : Model,
  rim : Rim,
  movers : Map[Int32, Mover],
) -> Bool? raise FacesError {
  let eps = 1.0e-7 * fmax(self.size, 1.0)
  let mut out = false
  let mut into = false
  for i, m in movers {
    let f = self.face(i)
    guard (m.sup)(1.0) is Some(sup) else { return None }
    let side = f.outward()
    let see = (d : Double) => {
      if d > eps {
        out = true
      } else if d < -eps {
        into = true
      }
    }
    for l in f.loops {
      for u in l {
        for k in 0..<=8 {
          let t = k.to_double() / 8.0
          see(-sup.dist(self.edge(u.edge).path.at(t).0) * side)
          if rim.paths.get(u.edge) is Some(path) {
            see(f.sup.dist(path.at(t).0) * side)
          }
        }
      }
    }
  }
  match (out, into) {
    (true, true) => None
    (_, into) => Some(!into)
  }
}

///|
/// Moves one face: turned by `angle` about `axis` through `origin`, then shifted by
/// `translate`, the faces round it trimmed again. A face left on its own surface (a flat one
/// slid along itself) leaves the body as it was.
pub fn transform_face(
  body : @brep.Brep,
  face : Int32,
  translate : @values.Vec3,
  origin : @values.Vec3,
  axis : @values.Vec3,
  angle : Double,
  apart~ : Array[Int32] = [],
) -> Edited raise FacesError {
  let picked = check_faces(body, [face])
  let far = translate.len()
  if !(far <= FARTHEST && angle.abs() <= 1.0e6 && origin.len() <= 1.0e9) {
    raise Refused(
      "the motion of the face must be finite, and at most 1000000 mm",
    )
  }
  let axis = if angle == 0.0 {
    v3(0.0, 0.0, 1.0)
  } else {
    let l = axis.len()
    if !(l > 1.0e-12 && l < 1.0e300) {
      raise Refused("the axis to turn the face about has no direction")
    }
    axis.scale(1.0 / l)
  }
  let m : Motion = { pivot: origin, axis, angle, shift: translate, }
  let model = Model::of(body)
  let faces = model.with_same_surface(picked, apart)
  let f = model.face(face)
  if f.sup is Other(s) {
    raise Unsupported("moving \{s}")
  }
  let mut stays = true
  for l in f.loops {
    for u in l {
      let p = model.edge(u.edge).path.at(0.5).0
      if !f.sup.same(f.sup.moved(m), p, model.size, 1.0e-9) {
        stays = false
      }
    }
  }
  if stays && !f.loops.is_empty() {
    return {
      body,
      faces: Array::makei(body.faces.length(), i => [i]),
      added: [],
    }
  }
  // the farthest any point of the body's box goes
  let turn = fmin(angle.abs(), 2.0) *
    (
      (model.edge(at(at(f.loops, 0), 0).edge).path.at(0.0).0 - origin).len() +
      model.size
    )
  move_faces(
    body,
    faces,
    f => Mover::flat_motion(f, m),
    None,
    far + turn,
    ledges=true,
  ) catch {
    Unsupported(_) as e if angle == 0.0 =>
      match model.hole_moved(body, faces, translate) {
        Some(made) => made.whole()
        None => raise e
      }
    Unsupported(_) as e if faces is [i] =>
      match model.tilted(body, i, m) {
        Some(made) => made.whole()
        None => raise e
      }
    e => raise e
  }
}

///|
/// A flat face's drafted plane, as the turn that gives it.
fn plane_draft(
  o : @values.Vec3,
  n : @values.Vec3,
  neutral : (@values.Vec3, @values.Vec3),
  pull : @values.Vec3,
  angle : Double,
) -> Motion raise FacesError {
  let normal = neutral.1
  if n.dot(pull).abs() > 1.0e-6 {
    raise Refused(
      "a flat face to be drafted must be parallel to the pull direction",
    )
  }
  let axis = n.cross(normal)
  let l = axis.len()
  if l < 1.0e-9 {
    raise Refused("a face parallel to the neutral plane can't be drafted")
  }
  let axis = axis.scale(1.0 / l)
  let lean = axis.cross(n).dot(pull)
  let axis = if lean < 0.0 { -axis } else { axis }
  let along = normal - n.scale(n.dot(normal))
  let hinge = o + along.scale((neutral.0 - o).dot(normal) / along.dot(normal))
  let ratio = @det.sin(angle) / lean.abs()
  if !(ratio.abs() <= 1.0) {
    raise Refused(
      "the draft angle is steeper than the face's line on the neutral plane allows",
    )
  }
  { pivot: hinge, axis, angle: @det.asin(ratio), shift: v3(0.0, 0.0, 0.0), }
}

///|
/// A cylinder or cone about the pull, turned to a cone about its circle on the neutral plane.
fn cone_draft(
  f : MFace,
  neutral : (@values.Vec3, @values.Vec3),
  pull : @values.Vec3,
  angle : Double,
) -> Mover raise FacesError {
  guard f.sup.axis() is Some((o, z)) else {
    raise Unsupported("a draft of \{f.sup.name()}")
  }
  if (z.dot(pull).abs() - 1.0).abs() > 1.0e-9 {
    raise Refused(
      "a round face to be drafted must have its axis along the pull direction",
    )
  }
  let along = if z.dot(pull) < 0.0 { -z } else { z }
  let centre = o + z.scale((neutral.0 - o).dot(neutral.1) / z.dot(neutral.1))
  let (r0, slope) = match f.sup {
    Cyl(_, _, r) => (r, 0.0)
    Cone(apex, z, k) => ((centre - apex).dot(z) * k, k * z.dot(along))
    _ => raise Unsupported("a draft of \{f.sup.name()}")
  }
  if !(r0 > 0.0) {
    raise Refused("the neutral plane lies at or past the cone's tip")
  }
  let side = f.outward()
  let to = (s : Double) => {
    let t = @det.tan(@det.atan(slope) - side * angle * s)
    if t.abs() < 1.0e-12 {
      Sup::Cyl(centre, along, r0)
    } else if t > 0.0 {
      Cone(centre - along.scale(r0 / t), along, t)
    } else {
      Cone(centre - along.scale(r0 / t), -along, -t)
    }
  }
  {
    sup: s => Some(to(s)),
    carry: (g, _) => g,
    surface: old => {
      let t = @det.tan(@det.atan(slope) - side * angle)
      let x = match old {
        Cylinder(frame~, ..) | Cone(frame~, ..) => frame.x_axis
        _ => square_to(along)
      }
      let frame : @brep.Frame = {
        origin: centre,
        x_axis: x,
        y_axis: along.cross(x),
      }
      if t.abs() < 1.0e-12 {
        Cylinder(frame~, radius=r0)
      } else {
        Cone(frame~, radius_at_origin=r0, half_angle=@det.atan(t))
      }
    },
    rigid: None,
    slides: None,
  }
}

///|
/// Tilts `faces` by `angle` so that they lean in going along `pull` (out where it is
/// negative), each about its line or circle on the neutral plane (a point of it and its
/// normal). Flat faces must run along the pull, round ones have it for their axis. The other
/// pieces of a face divided by no more than a seam go with it, but for those `apart`.
pub fn draft_faces(
  body : @brep.Brep,
  faces : Array[Int32],
  neutral_origin : @values.Vec3,
  neutral_normal : @values.Vec3,
  pull : @values.Vec3,
  angle : Double,
  apart~ : Array[Int32] = [],
) -> Edited raise FacesError {
  // the original's limits (offset_backend.rs, draft)
  if !(angle != 0.0 && angle.abs() < PI / 2.0 - 1.0e-3) {
    raise Refused("draft angle must be between −90° and 90°, and not 0°")
  }
  let unit = (v : @values.Vec3, name : String) => {
    let l = v.len()
    if !(l > 1.0e-12 && l < 1.0e300) {
      raise Refused(name)
    }
    v.scale(1.0 / l)
  }
  let pull = unit(pull, "pull direction")
  let normal = unit(neutral_normal, "neutral plane")
  if !(neutral_origin.len() <= 1.0e9) {
    raise Refused("neutral plane")
  }
  if normal.dot(pull).abs() < 1.0e-9 {
    raise Refused("the neutral plane is parallel to the pull direction")
  }
  let neutral = (neutral_origin, normal)
  let model = Model::of(body)
  let picked = model.with_same_surface(check_faces(body, faces), apart)
  let mut far = 0.0
  for i in picked {
    for l in model.face(i).loops {
      for u in l {
        let h = (model.edge(u.edge).path.at(0.0).0 - neutral_origin).dot(pull)
        far = fmax(far, h.abs() * @det.tan(angle).abs())
      }
    }
  }
  move_faces(
    body,
    picked,
    f => {
      match f.sup {
        Plane(o, n) =>
          Mover::motion(
            f,
            plane_draft(o, n.scale(f.outward()), neutral, pull, angle),
          )
        Cyl(_, _, _) | Cone(_, _, _) => cone_draft(f, neutral, pull, angle)
        s => raise Unsupported("a draft of \{s.name()}")
      }
    },
    None,
    fmin(far, 10.0 * model.size),
    passes=false,
    leans=true,
  )
}
