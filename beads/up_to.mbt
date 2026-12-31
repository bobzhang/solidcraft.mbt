// A fillet's size measured up to something picked instead of typed. Ported from `size_up_to` in
// `crates/feature-weld/src/weld_build.rs` and `up_to.rs`.

///|
/// The sine of an angle under which two directions run along each other.
const ALONG = 1.0e-6

///|
/// Whether `p` lies on the plane, and a line through it along the unit `along` too.
fn FacePlane::holds(self : FacePlane, p : Vec3, along : Vec3?) -> Bool {
  self.height(p).abs() <= TOUCH &&
  (
    along is None ||
    (along is Some(along) && dot(self.normal, along).abs() <= ALONG)
  )
}

///|
/// The direction within `from` that crosses `to`, square to the line where they meet.
fn across_to(from : FacePlane, to : FacePlane) -> Vec3? {
  let d = cross(from.normal, cross(from.normal, to.normal))
  if length(d) > ALONG {
    unit(d)
  } else {
    None
  }
}

///|
/// Where the line through `p` along the unit `d` meets a plane.
fn meets(p : Vec3, d : Vec3, plane : FacePlane) -> Vec3? {
  let k = dot(plane.normal, d)
  if k.abs() <= ALONG {
    None
  } else {
    Some(p - d.scale(plane.height(p) / k))
  }
}

///|
const NO_CORNER = "the joint's faces meet at no corner"

///|
/// The value of the size `key` (z, a, z1 or z2) with which a fillet's leg reaches a straight edge,
/// a point or a flat face picked, on any part.
pub fn size_up_to(
  settings : @weld.Settings,
  parts : Array[Part],
  key : String,
  target : @weld.Pick,
) -> Double raise Refusal {
  if settings.weld_type != "fillet" {
    refuse(
      "not built yet: a size taken up to a pick on a weld other than a fillet",
    )
  }
  if !["z", "a", "z1", "z2"].contains(key) {
    picks_refused("a fillet's size up to a pick is z, a, z1 or z2")
  }
  let line = picked(settings, "line", parts)
  let on_face = (p : Picked) => !p.edge && p.at is Some(_)
  let (first, second, pairs) = match line {
    [a, b] if on_face(a) && on_face(b) =>
      ((a.part, a.index), (b.part, b.index), true)
    [e] if !on_face(e) => {
      guard parts[e.part].edges().get(e.index) is Some((faces, _)) else {
        picks_refused("the joint's edge is not on its part")
      }
      guard faces is [f, g] else {
        picks_refused("the joint's edge does not lie between two faces")
      }
      ((e.part, f), (e.part, g), false)
    }
    _ =>
      picks_refused(
        "a size up to a pick is for one joint: one edge or two faces in `line`",
      )
  }
  let planes = []
  for on in [first, second] {
    guard parts[on.0].plane(on.1) is Some(plane) else {
      picks_refused(
        "the joint's faces are not flat: no one size reaches the pick",
      )
    }
    planes.push(plane)
  }
  let one = (on : Array[Bool], why : String) => {
    match on {
      [true, false] => 0
      [false, true] => 1
      _ => picks_refused(why)
    }
  }
  // the face the leg lies on, and how far the target lies in front of the other
  let (lying, offset) = match target.point {
    Some(q) => {
      let lying = one(
        planes.map(p => p.holds(q, None)),
        "the point the size goes up to is not on one of the joint's faces",
      )
      (lying, planes[1 - lying].height(q))
    }
    None => {
      guard target.body is Some(name) else {
        picks_refused("the pick the size goes up to names no part")
      }
      guard parts.iter().find_first(p => p.name == name) is Some(part) else {
        refuse("the weld names a part that is not there: \{name}")
      }
      guard target.index is Some(index) else {
        picks_refused("the pick the size goes up to has no index")
      }
      let index = index.to_int()
      match target.face {
        Some(q) => {
          guard index >= 0 &&
            index < part.brep.faces.length() &&
            part.plane(index) is Some(face) else {
            picks_refused("the face the size goes up to is not flat")
          }
          let rising = one(
            planes.map(p => {
              length(cross(p.normal, face.normal)) <= ALONG &&
              p.height(face.point) > 0.0
            }),
            "the face the size goes up to is not parallel to, and in front of, one of the joint's faces",
          )
          let lying = 1 - rising
          // it reaches the leg's plane straight from where it is picked, or straight across from
          // the joint
          let q = part.nearest(index, q, TOUCH).unwrap_or(q)
          let from_target = across_to(face, planes[lying]) is Some(d) &&
            meets(q, d, planes[lying]) is Some(q) &&
            part.on_face(index, q)
          let at = if pairs { line[lying].at } else { line[0].at }
          let from_joint = at is Some(q) &&
            across_to(planes[lying], face) is Some(d) &&
            meets(q, d, face) is Some(q) &&
            part.distances(q)[index] <= ON_FACE
          if !from_target && !from_joint {
            picks_refused(
              "the face the size goes up to does not reach the face the leg lies on where it is picked: pick it where it touches",
            )
          }
          (lying, planes[rising].height(face.point))
        }
        None => {
          guard part.edges().get(index) is Some((_, points)) else {
            picks_refused("the edge the size goes up to is not on its part")
          }
          guard part.brep.edges[index].curve is Line(..) &&
            points is [from, .., to] &&
            unit(to - from) is Some(along) else {
            picks_refused("the edge the size goes up to is not straight")
          }
          let lying = one(
            planes.map(p => p.holds(from, Some(along))),
            "the edge the size goes up to does not lie on one of the joint's faces",
          )
          let rising = planes[1 - lying]
          (
            lying,
            if dot(rising.normal, along).abs() > ALONG {
              0.0
            } else {
              rising.height(from)
            },
          )
        }
      }
    }
  }
  if !(offset > 0.0) {
    picks_refused(
      "the pick does not run along the joint in front of the face the weld rises against",
    )
  }
  let (n, m) = (planes[0].normal, planes[1].normal)
  let angle = @det.atan2(length(cross(n, m)), dot(n, m))
  let sine = @det.sin(angle)
  if sine <= ALONG {
    picks_refused(NO_CORNER)
  }
  let leg = offset / sine
  match key {
    "z" => leg
    "a" => leg * @det.sin(angle / 2.0)
    _ if !pairs =>
      picks_refused("z1 and z2 up to a pick need the joint picked as two faces")
    "z1" if lying == 0 => leg
    "z2" if lying == 1 => leg
    _ => picks_refused("the pick lies on the other leg's face")
  }
}
