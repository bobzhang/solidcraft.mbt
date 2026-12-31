// New in this port, not ported. Where several steps lie flush with one round rim, SolidCraft leaves a
// vertex on the rim at one of the places where their outlines cross it. The boolean here leaves one
// too, but not in every case is it known to be the same one (`@boolean.CrossedRim`). A later step that
// works along a piece of such a rim says so: a ruled surface, a plane or a point part of the way
// along, a path along edges, a sketch that takes the edge over.

///|
/// Which circles a crossing may still lie on.
priv enum RimReach {
  /// The rim itself.
  OnRim
  /// Any about its axis: a blend or another change of the faces has moved it since.
  OnAxis
  /// Any of its size: the body was moved since.
  OfSize
  /// Any at all.
  Anywhere
}

///|
/// A rim whose one vertex may be at another place in SolidCraft.
priv struct RimCrossing {
  center : @values.Vec3
  axis : @values.Vec3
  radius : Double
  reach : RimReach
}

///|
/// How near two places are one.
const ON_RIM : Double = 1.0e-5

///|
/// Keeps `rims`, what step `f` crossed, for the steps after it, and what those before it did as far as the
/// step leaves it where it was.
fn Run::keep_crossings(
  self : Run,
  f : Feature,
  rims : Array[@boolean.CrossedRim],
) -> Unit {
  let widened = (reach : RimReach) => {
    match f.kind {
      "sketch"
      | "construction_plane"
      | "construction_axis"
      | "construction_point"
      | "box"
      | "cylinder"
      | "cone"
      | "sphere"
      | "torus"
      | "extrude"
      | "revolve"
      | "sweep"
      | "loft"
      | "pipe"
      | "coil"
      | "combine"
      | "hole"
      | "split" => reach
      "scale" => Anywhere
      "move" | "align" | "mirror" | "pattern" | "component_mirror" =>
        match reach {
          OnRim | OfSize => OfSize
          OnAxis | Anywhere => Anywhere
        }
      _ =>
        match reach {
          OnRim | OnAxis => OnAxis
          OfSize | Anywhere => Anywhere
        }
    }
  }
  for i, one in self.crossed {
    self.crossed[i] = { ..one, reach: widened(one.reach), }
  }
  // One the step has moved after is where it left it.
  for rim in rims {
    self.crossed.push({
      center: rim.center,
      axis: rim.axis,
      radius: rim.radius,
      reach: widened(OnRim),
    })
  }
}

///|
/// Whether `edge` of a body, in the body's own place, is a piece of such a rim.
fn Run::ends_in_doubt(self : Run, edge : @brep.Edge) -> Bool {
  guard !self.crossed.is_empty() && edge.curve is Circle(frame~, radius~) else {
    return false
  }
  let axis = frame.x_axis.cross(frame.y_axis)
  self.crossed.any(one => {
    let off = one.center - frame.origin
    let same_size = (one.radius - radius).abs() <= ON_RIM
    match one.reach {
      Anywhere => true
      OfSize => same_size
      OnRim => same_size && off.len() <= ON_RIM
      OnAxis =>
        axis.cross(one.axis).len() <= 1.0e-9 &&
        (off - axis.scale(off.dot(axis))).len() <= ON_RIM
    }
  })
}

///|
const OTHER_POINT : String = "SolidCraft may end this edge at another point; check it"

///|
/// Says of a step that works along `edge` that SolidCraft may end it at another point.
fn Run::say_of_ends(self : Run, edge : @brep.Edge) -> Unit {
  if self.ends_in_doubt(edge) && !said_of_picks.val.contains(OTHER_POINT) {
    said_of_picks.val.push(OTHER_POINT)
  }
}

///|
/// The same for the edges nearest to `picks`.
fn Run::say_of_ends_at(
  self : Run,
  brep : @brep.Brep,
  picks : Array[@values.Vec3],
) -> Unit {
  if self.crossed.is_empty() {
    return
  }
  for p in picks {
    let mut best : (Double, @brep.Edge)? = None
    for edge in brep.edges {
      let d = edge_distance(edge, p)
      if best is None || (best is Some((least, _)) && d < least) {
        best = Some((d, edge))
      }
    }
    if best is Some((_, edge)) {
      self.say_of_ends(edge)
    }
  }
}
