// Ported from crates/engine/src/cmd/inspect.rs (`classify_points`, `distance_to_body`): where
// points lie by a body. How they are placed is new in this port; the original asks its kernel.

///|
/// The most points placed in one go.
pub const MOST_POINTS : Int32 = 256

///|
/// What is this near a face lies on it, in mm: the tolerances of the point and of the face.
const TOUCHING : Double = 2.0e-5

///|
/// Which side of a body's skin a point is on.
#derive(Eq, @debug.Debug)
pub(all) enum Class {
  Inside
  Outside
  On
}

///|
/// Where a point lies by a body.
pub struct Placed {
  class : Class
  /// How far from the skin, whichever side it is on, and the nearest point of the skin.
  distance : Double
  nearest : @values.Vec3
  /// The face that point is on, the first of several, or the one asked for, and which way is
  /// out there; none at a tip.
  face : Int32
  normal : @values.Vec3?
}

///|
/// A body's faces, to look from.
priv struct Skin {
  brep : @brep.Brep
  /// Its mesh.
  tree : Tree
  /// How far at most the mesh is off the faces.
  off : Double
  size : Double
  kits : Map[Int32, FaceKit?]
  outward : Array[Double]
}

///|
fn Skin::of(brep : @brep.Brep) -> Skin raise Refused {
  let spec : @tess.Spec = Display(Fine)
  let mesh = @tess.tessellate(brep, spec) catch {
    _ => raise Refused("The body has no mesh to look from.")
  }
  Skin::on(brep, mesh, spec)
}

///|
/// The body's faces by a mesh of it made to `spec`.
fn Skin::on(
  brep : @brep.Brep,
  mesh : @tess.BodyMesh,
  spec : @tess.Spec,
) -> Skin {
  let size = @tess.body_size(brep)
  let outward = Array::make(brep.faces.length(), 1.0)
  for shell in brep.shells {
    if shell is Faces(faces~, ..) {
      for f in faces {
        if f.face < outward.length() {
          outward[f.face] = if f.forward { 1.0 } else { -1.0 }
        }
      }
    }
  }
  {
    brep,
    tree: Tree::of(mesh),
    off: 2.0 * spec.tolerance(size).chord,
    size,
    kits: Map([]),
    outward,
  }
}

///|
/// The nearest point of face `f` to `p`, and whether it is the foot of a line square to the
/// face, seen from the point `from` of its mesh; none where that can't be told.
fn Skin::foot(
  self : Skin,
  f : Int32,
  p : @values.Vec3,
  from : @values.Vec3,
) -> (Double, @values.Vec3, Bool)? {
  guard self.kit(f) is Some(kit) else { return None }
  let about = (from - p).len()
  let mut best : (Double, @values.Vec3, Bool)? = None
  let take = (d : Double, q : @values.Vec3, square : Bool) => {
    if (d - about).abs() <= self.off && !(best is Some(old) && old.0 <= d) {
      best = Some((d, q, square))
    }
  }
  let mut past = None
  for place in kit.places(from, self.off) {
    match settle_free(Fixed(p), place, self.size) {
      Some((d, _, q, true)) => take(d, q, place is OnFace(_, _, _))
      Some((d, _, _, false)) if place is OnFace(surf, _, uv) &&
        place.holds([uv.0, uv.1]) &&
        surf.partials(uv.0, uv.1, 0) is Some(e) => past = Some((d, e[0][0]))
      _ => ()
    }
  }
  if best is None && past is Some((least, start)) {
    // From near the middle of a round face all of it is about as near, and the nearest place
    // can be on an edge far from the start.
    let most = (start - p).len()
    for edge in kit.edges {
      let mut near = edge.seeds[0]
      for s in edge.seeds {
        if (s.1 - p).len() < (near.1 - p).len() {
          near = s
        }
      }
      if settle(Fixed(p), OnEdge(edge.curve, edge.interval, near.0), self.size)
        is Some((d, _, q)) &&
        d <= most {
        take(d, q, false)
      }
    }
    if best is None && most - least <= 0.1 * TOUCHING {
      take(most, start, true)
    }
  }
  best
}

///|
/// Which way is out of the body at the point `q` of face `f`.
fn Skin::normal(self : Skin, f : Int32, q : @values.Vec3) -> @values.Vec3? {
  guard self.kits.get(f) is Some(Some(kit)) else { return None }
  let mut start = kit.seeds[0]
  for s in kit.seeds {
    if (s.1 - q).len() < (start.1 - q).len() {
      start = s
    }
  }
  guard kit.surf.nearest(q, start.0) is Some(uv) &&
    kit.surf.partials(uv.0, uv.1, 1) is Some(d) &&
    d[1][0].cross(d[0][1]).scale(self.outward[f]).normalized() is Some(n) else {
    return None
  }
  // Without the minus of a nought.
  Some(@values.vec3(n.x + 0.0, n.y + 0.0, n.z + 0.0))
}

///|
/// What is nearest to a point: how far, where, on which face and whether square to it, and the
/// other faces that the point lies on.
type Nearest = (Double, @values.Vec3, Int32, Bool, Array[(Int32, @values.Vec3)])

///|
/// What is nearest to `p`: how far, where, on which face and whether square to it, and the
/// other faces `p` lies on. None where it can't be told.
fn Skin::nearest(self : Skin, p : @values.Vec3) -> Nearest? {
  let far = self.tree.near(p, 2.0 * self.off)
  let mut best = None
  let mut unknown = 1.0 / 0.0
  let on = []
  for item in far {
    let (f, d, from) = item
    match self.foot(f, p, from) {
      None => unknown = unknown.fmin(d - self.off)
      Some((d, q, square)) => {
        if d <= TOUCHING {
          on.push((f, q))
        }
        if !(best is Some((old, _, _, _)) && old <= d) {
          best = Some((d, q, f, square))
        }
      }
    }
  }
  match best {
    Some((d, q, f, square)) if unknown > d => Some((d, q, f, square, on))
    _ => None
  }
}

///|
/// Whether `p`, not on the skin, is inside. The ball round it up to the skin is on one side, so
/// where the nearest point is on an edge the look is from further off in that ball. `nearest`: what
/// is nearest to `p`, when that is known.
fn Skin::has(self : Skin, p : @values.Vec3, nearest? : Nearest) -> Bool? {
  let box = self.tree.branches[0].box
  let mut at = p
  let mut known = nearest
  for _ in 0..<60 {
    // Clear of all of it.
    if box.away(at).sqrt() > self.off {
      return Some(false)
    }
    let here = known
    known = None
    guard (if here is None { self.nearest(at) } else { here })
      is Some((d, q, f, square, _)) &&
      d > 0.0 else {
      return None
    }
    let away = (at - q).scale(1.0 / d)
    if square && self.normal(f, q) is Some(n) {
      let along = away.dot(n)
      if along.abs() > 0.999 {
        return Some(along < 0.0)
      }
    }
    at = at + away.scale(0.9 * d)
  }
  None
}

///|
/// Where each of the points lies by the body, which must be closed. `face`: the face whose
/// normal is wanted where one is on several.
pub fn place_points(
  brep : @brep.Brep,
  points : Array[@values.Vec3],
  face? : Int32,
) -> Array[Placed] raise Refused {
  if points.is_empty() || points.length() > MOST_POINTS {
    raise Refused("Give 1 to \{MOST_POINTS} points.")
  }
  if points
    .iter()
    .any(p => {
      !p.is_finite() || p.x.abs().fmax(p.y.abs()).fmax(p.z.abs()) > 1.0e9
    }) {
    raise Refused("A point's coordinates must be numbers up to 1e9 mm.")
  }
  if brep.edges.iter().any(e => e.uses.length() == 1) {
    raise Refused("Points have a side only by a closed body.")
  }
  if face is Some(f) && (f < 0 || f >= brep.faces.length()) {
    raise Refused("The body has no face \{f}.")
  }
  let skin = Skin::of(brep)
  points.map(p => {
    guard skin.nearest(p) is Some(near) else {
      raise Refused(
        "The nearest point of the body to \{p.x}, \{p.y}, \{p.z} can't be told.",
      )
    }
    let (distance, nearest, f, _, on) = near
    if distance > TOUCHING {
      guard skin.has(p, nearest=near) is Some(inside) else {
        raise Refused(
          "Whether \{p.x}, \{p.y}, \{p.z} is inside the body can't be told.",
        )
      }
      let class : Class = if inside { Inside } else { Outside }
      return {
        class,
        distance,
        nearest,
        face: f,
        normal: skin.normal(f, nearest),
      }
    }
    let mut chosen = on[0]
    if face is Some(want) {
      guard on.iter().find_first(o => o.0 == want) is Some(o) else {
        raise Refused(
          "The point \{p.x}, \{p.y}, \{p.z} is on the body, but not on face \{want}.",
        )
      }
      chosen = o
    }
    {
      class: On,
      distance,
      nearest: chosen.1,
      face: chosen.0,
      normal: skin.normal(chosen.0, chosen.1),
    }
  })
}
