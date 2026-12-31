// A route's cable against the parts beside it along a motion: how near the tube round the straight
// route comes to them, or whether the body of a cable of set lengths goes into them. Ported from
// `crates/engine/src/cmd/route_check.rs`.

///|
/// What is checked against parts, everything placed under them counted. `Named` means every
/// placement of an occurrence.
pub(all) enum Against {
  /// The tube along the straight lines from anchor to anchor.
  Tube(Array[Where])
  /// The body of the cable in the shape that its lengths give it.
  Cable(Array[Where])
}

///|
/// How near the tube comes to the parts.
pub struct Clearance {
  /// The nearest: the sample, the body, the distance in mm (0 where they meet) and the place on
  /// the body.
  nearest : (Int32, String, Double, @values.Vec3)?
  /// The sample before which the check ended: it was more than one call looks at.
  stopped_at : Int32?
}

///|
/// The cable's body against one part's at a sample.
pub enum Verdict {
  Apart
  /// They share a volume, in mm³.
  Overlaps(Double)
  /// Whether they share anything can't be told.
  Unsure(String)
  /// Not looked at.
  Unchecked(String)
}

///|
/// The cable's body against the parts at each sample, in the order of `bodies`.
pub struct Overlaps {
  bodies : Array[String]
  samples : Array[Array[Verdict]]
}

///|
/// The sides of the tube's section.
const TUBE_SIDES : Int32 = 16

///|
/// Points placed in one clearance check over the whole motion.
const MOST_PLACED : Int32 = 100_000_000

///|
/// The most pairs of bodies that one check cuts with each other.
const MOST_CUTS : Int32 = 512

///|
/// Parts to check against, and where they are at each sample.
priv struct Beside {
  what : Against
  od : Double
  bodies : Array[@inspect.Obstacle]
  /// The places the bodies were read at, by body.
  read_at : Array[@joints.Mat]
  /// At each sample, what takes the world to where the bodies were read, by body.
  back : Array[Array[@joints.Mat]]
}

///|
fn Places::beside(
  self : Places,
  model : @build.Model,
  what : Against,
  route : @cables.CableRoute,
  od : Double?,
) -> Beside raise @timeline.Refused {
  if route.ribbon is Some(_) {
    refuse("only a round cable is checked against parts, not a flat one yet")
  }
  guard od is Some(od) else {
    refuse("the check against parts needs the cable's diameter")
  }
  let list = match what {
    Tube(list) => list
    Cable(list) => {
      if route.lengths is None {
        refuse(
          "only a cable of set lengths has a body to check: give the route lengths",
        )
      }
      list
    }
  }
  let ids = []
  let paths = []
  for place in list {
    match place {
      Along([]) => refuse("the design itself is no part to check against")
      Along(path) => {
        guard self.along(path) is Some(_) else {
          refuse("that placement is gone")
        }
        paths.push(path)
      }
      Named(key) =>
        // An occurrence that is placed several times is checked everywhere; a component must be
        // placed once.
        if self.occurrence(key) is Some(part) {
          ids.push(part.id)
        } else {
          let path = self.path(place)
          if path.is_empty() {
            refuse("the design itself is no part to check against")
          }
          paths.push(path)
        }
    }
  }
  let bodies = @inspect.obstacles(model, path => {
    ids.any(id => path.contains(id)) || paths.any(p => path.has_prefix(p))
  }) catch {
    Refused(why) => refuse(why)
  }
  let read_at = bodies.map(b => self.placed(b))
  { what, od, bodies, read_at, back: [], }
}

///|
fn Places::placed(
  self : Places,
  body : @inspect.Obstacle,
) -> @joints.Mat raise @timeline.Refused {
  guard self.along(body.path()) is Some((_, world)) else {
    refuse("\{body.name()} is not placed any more")
  }
  world
}

///|
/// Keeps where the bodies are at a sample.
fn Beside::keep(self : Beside, places : Places) -> Unit raise @timeline.Refused {
  self.back.push(
    self.bodies.mapi((i, b) => {
      guard places.placed(b).inverse() is Some(inverse) else {
        refuse("\{b.name()} can't be put back where it was")
      }
      self.read_at[i].times(inverse)
    }),
  )
}

///|
fn Beside::clearance(
  self : Beside,
  points : Array[Array[@values.Vec3]],
) -> Clearance raise @timeline.Refused {
  let radius = self.od / 2.0
  let off = @cables.tube_chord_error(radius, TUBE_SIDES)
  let mut nearest : (Int32, String, Double, @values.Vec3)? = None
  let mut work = 0
  for sample, pose in points {
    guard @cables.tube(pose, radius, TUBE_SIDES) is Some((tube, triangles)) else {
      refuse("the cable's diameter")
    }
    for i, body in self.bodies {
      let back = self.back[sample][i]
      let here = @limits.Surface::of(tube.map(p => back.point(p)), triangles)
      let limit = if nearest is Some(n) { n.2 } else { @double.infinity }
      let (found, looked) = body.gap(here, off, limit) catch {
        Refused(why) => refuse(why)
      }
      work += looked
      if found is Some((mm, at)) &&
        !(nearest is Some(n) && n.2 <= mm) &&
        back.inverse() is Some(there) {
        nearest = Some((sample, body.name(), mm, there.point(at)))
      }
    }
    if work > MOST_PLACED && sample + 1 < points.length() {
      return { nearest, stopped_at: Some(sample + 1), }
    }
  }
  { nearest, stopped_at: None, }
}

///|
/// The cable's shape against the bodies at every sample. Only two bodies whose cut was made, or
/// that are nowhere near each other, are apart.
fn Beside::overlaps(self : Beside, poses : Array[Pose]) -> Overlaps {
  let mut cuts = 0
  let samples = poses.mapi((sample, pose) => {
    let all = (verdict : Verdict) => self.bodies.map(_ => verdict)
    let arcs = match pose {
      Solved(shape, ..) => shape.arcs(@cables.SWEEP_ARC_TURN)
      Failed(why) => return all(Unchecked(why.said()))
    }
    guard arcs is Some(arcs) else {
      return all(
        Unchecked("the cable turns too sharply at this pose to have a body"),
      )
    }
    self.bodies.mapi((i, body) => {
      if cuts >= MOST_CUTS {
        return Unchecked(
          "the check ended before this part: it was too much work",
        )
      }
      let back = self.back[sample][i]
      let there = arcs.filter_map(arc => {
        arc.mapped(p => back.point(p), v => back.vector(v))
      })
      if there.length() < arcs.length() {
        return Unchecked("the part could not be placed at this pose")
      }
      let no_body = (why : String) => {
        Unchecked("the cable's body could not be made at this pose: \{why}")
      }
      let solid = @loft.pipe_along(there, self.od) catch {
        e => return no_body(e.message())
      }
      let cable = @inspect.Cable::of(solid.brep) catch {
        Refused(why) => return no_body(why)
      }
      let (shares, cut) = body.shares(cable)
      if cut {
        cuts += 1
      }
      match shares {
        Clear => Apart
        Volume(v) => Overlaps(v)
        Slight(v) =>
          Unsure(
            "they share \{v} mm³, too little at their size to tell from a contact",
          )
        Unknown(why) => Unsure(why)
      }
    })
  })
  { bodies: self.bodies.map(b => b.name()), samples, }
}
