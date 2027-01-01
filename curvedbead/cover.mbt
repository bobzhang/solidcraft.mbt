// Another part at a joint, as what cuts a bead off: its outer skin over its real extent, that is
// the part with its hollow closed. Ported from `Cover` in `crates/weld-curved/src/lib.rs`.

///|
/// How deep (mm) a point lies under another part's skin for the bead to be cut there.
const UNDER = 0.01

///|
/// How much (mm) is added round the points read along a part's edges for where the part is.
const HULL_MARGIN = 0.5

///|
/// A point read along a part's edges that stands no further than this (mm) off one of the part's
/// faces lies under that face.
const ON_BOUND = 1.0e-4

///|
/// How near (mm) a face a point is on it, not in the part nor outside.
const ON_SKIN = 1.0e-6

///|
/// Where a part is, for telling by formula that a point is not in it: the box of its edges and,
/// about the axis of its largest outside cylinder (a tube's own direction), how far its edges
/// reach from the axis and along it.
priv struct Hull {
  lo : Vec3
  hi : Vec3
  round : (Vec3, Vec3, Double, Double, Double)?
}

///|
/// Whether `p` may lie in the part.
fn Hull::holds(self : Hull, p : Vec3) -> Bool {
  let { lo, hi, round, } = self
  if !(p.x > lo.x &&
    p.x < hi.x &&
    p.y > lo.y &&
    p.y < hi.y &&
    p.z > lo.z &&
    p.z < hi.z) {
    return false
  }
  match round {
    None => true
    Some((origin, along, radius, from, to)) => {
      let v = p - origin
      let h = v.dot(along)
      h > from && h < to && (v - along.scale(h)).len() < radius
    }
  }
}

///|
/// The closing of a part's hollow is made the first time a bead comes near, and kept: make one
/// `Cover` to a part and use it for every root.
pub struct Cover {
  body : Body
  priv hull : Hull?
  /// The faces that the whole part lies under.
  priv bounds : Array[Surf]
  priv surfs : Array[Surf?]
  priv mut skin : Body?
  priv mut left : Bool
}

///|
pub fn Cover::new(body : Body) -> Cover {
  let n = body.brep.faces.length()
  let surfs = Array::makei(n, f => body.shape(f).surf)
  let points = []
  for f in 0..<n {
    for rim in body.shape(f).rims {
      points.append(rim.ps)
    }
  }
  // told from 25 points an edge, so a face that a round edge bows over by less than its sag
  // between two points passes too
  let bounds = surfs
    .filter_map(s => s)
    .filter(s => {
      !(s is Cylinder(out~, ..) && out < 0.0) &&
      points.all(p => s.off(p) <= ON_BOUND)
    })
  {
    body,
    hull: hull_of(surfs, points),
    bounds,
    surfs,
    skin: None,
    left: false,
  }
}

///|
/// Whether `p` may lie in the part deeper than `UNDER`: by where the part is, and under every
/// face the whole part lies under.
fn Cover::may_hold(self : Cover, p : Vec3) -> Bool {
  self.hull is Some(hull) &&
  hull.holds(p) &&
  self.bounds.all(s => s.off(p) < -UNDER)
}

///|
/// Whether `p` may lie in the part or on its skin, by formula.
fn Cover::near(self : Cover, p : Vec3) -> Bool {
  self.hull is Some(hull) &&
  hull.holds(p) &&
  self.bounds.all(s => s.off(p) <= ON_BOUND)
}

///|
/// How deep (mm) `p` lies under the nearest of the faces the whole part lies under.
fn Cover::depth(self : Cover, p : Vec3) -> Double {
  self.bounds.fold(init=@double.infinity, (d, s) => d.min(-s.off(p)))
}

///|
/// Whether `p` lies in the part or on its skin, its hollow counted as the part.
fn Cover::holds(self : Cover, p : Vec3) -> Bool {
  if !self.near(p) {
    return false
  }
  let skin = self.closed()
  skin.on_skin(p, ON_SKIN) || skin.inside([p])[0]
}

///|
/// Whether the part's hollow was to be closed for a bead near it and could not be: what of the
/// bead lies in the hollow is then left there.
pub fn Cover::left_open(self : Cover) -> Bool {
  self.left
}

///|
/// The part with its hollow closed; the part as it is where that can't be made.
fn Cover::closed(self : Cover) -> Body {
  if self.skin is Some(skin) {
    return skin
  }
  let skin = closed(self.body, self.surfs) catch {
    _ => {
      self.left = true
      self.body
    }
  }
  self.skin = Some(skin)
  skin
}

///|
/// The start of a bead's notice where a part's hollow could not be closed: what of the bead lies
/// in that hollow is left there.
pub const HOLLOW_LEFT : String = "not cut away in the hollow"

///|
/// Where a part is: from the points read along its edges, with `HULL_MARGIN` to spare (a round
/// edge bows out between its points).
fn hull_of(surfs : Array[Surf?], points : Array[Vec3]) -> Hull? {
  guard points is [first, ..] else { return None }
  let mut lo = first
  let mut hi = first
  for p in points {
    lo = lowest(lo, p)
    hi = highest(hi, p)
  }
  let spare = vec3(HULL_MARGIN, HULL_MARGIN, HULL_MARGIN)
  let round = own_axis(surfs).map(a => {
    let (_, along, origin) = a
    let mut far = 0.0
    let mut from = @double.infinity
    let mut to = -@double.infinity
    for p in points {
      let v = p - origin
      let h = v.dot(along)
      far = far.max((v - along.scale(h)).len())
      from = from.min(h)
      to = to.max(h)
    }
    (origin, along, far + HULL_MARGIN, from - HULL_MARGIN, to + HULL_MARGIN)
  })
  Some({ lo: lo - spare, hi: hi + spare, round, })
}

///|
/// The axis of a part's largest outside cylinder (a round tube's skin, a rectangular tube's
/// corners): its radius, its direction and a point of it. The last of the largest.
fn own_axis(surfs : Array[Surf?]) -> (Double, Vec3, Vec3)? {
  let mut best : (Double, Vec3, Vec3)? = None
  for s in surfs {
    if s is Some(Cylinder(origin~, axis~, radius~, out~)) &&
      out > 0.0 &&
      !(best is Some((r, _, _)) && r > radius) {
      best = Some((radius, axis, origin))
    }
  }
  best
}

///|
/// `body` with its hollow closed: a tube's bore faces deleted and the gap healed by the faces
/// round them (its ends, or the faces it is coped with), so the solid is the tube's outer skin
/// over its real extent. The tube's own direction is the axis of its largest outside cylinder;
/// its bore is every cylinder hollowed along that direction, with the faces that carry on
/// smoothly from them (a rectangular bore's flats). A part with no such face is solid already.
fn closed(body : Body, surfs : Array[Surf?]) -> Body raise {
  guard own_axis(surfs) is Some((radius, along, origin)) else { return body }
  let bore : Array[Int32] = []
  for f, s in surfs {
    if s is Some(Cylinder(axis~, out~, ..)) &&
      out < 0.0 &&
      axis.cross(along).len() < 1.0e-6 {
      bore.push(f)
    }
  }
  if bore.is_empty() {
    return body
  }
  let mut next = 0
  while next < bore.length() {
    let f = bore[next]
    next += 1
    guard surfs[f] is Some(surf) else { continue }
    for rim in body.shape(f).rims {
      guard rim.other is Some(g) && surfs[g] is Some(beyond) else { continue }
      let p = rim.middle()
      if (surf.normal(p), beyond.normal(p)) is (Some(a), Some(b)) &&
        a.dot(b) >= SMOOTH &&
        !bore.contains(g) {
        bore.push(g)
      }
    }
  }
  let healed : Result[@brep.Brep, Error] = try
    @faces.delete_faces(body.brep, bore)
  catch {
    e => Err(e)
  } noraise {
    edited => Ok(edited.body)
  }
  let brep = match healed {
    Ok(brep) => brep
    Err(why) => {
      // A round tube whose bore will not heal over: the bar of its outer skin, as long as the
      // skin's faces reach along the axis. (It runs on past a coped end, into the parts the
      // tube is coped to: no bead is laid there.)
      let on_axis = (o : Vec3, axis : Vec3) => {
        axis.cross(along).len() < 1.0e-6 &&
        (o - origin).cross(along).len() < 1.0e-6
      }
      let round = bore.all(f => {
        surfs[f] is Some(Cylinder(origin=o, axis~, ..)) && on_axis(o, axis)
      })
      let mut from = @double.infinity
      let mut to = -@double.infinity
      for f, s in surfs {
        if s is Some(Cylinder(origin=o, axis~, radius=r, out~)) &&
          out > 0.0 &&
          (r - radius).abs() < 1.0e-6 &&
          on_axis(o, axis) {
          for rim in body.shape(f).rims {
            for p in rim.ps {
              let h = (p - origin).dot(along)
              from = from.min(h)
              to = to.max(h)
            }
          }
        }
      }
      if !(round && to > from) {
        raise why
      }
      @primitives.make_cylinder(
        origin + along.scale(from),
        along,
        radius,
        to - from,
      ).brep
    }
  }
  Body::new(brep)
}
