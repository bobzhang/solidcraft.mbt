// What a route's cable goes through where the parts are now or along a motion: its lengths, turns and
// bends, and the shape that a cable of set lengths takes. Ported from
// `crates/engine/src/cmd/route_check.rs`. The design is not changed.

///|
/// What to check.
pub(all) enum Checking {
  /// A saved route.
  Saved(UInt64)
  /// Anchors that aren't saved, with the lengths of the cable if it has any.
  Unsaved(Array[NewAnchor], lengths~ : Array[Double]?)
}

///|
/// A wall that the cable may lean on, on a part and turning with it: a plane through `point`, or
/// with a `radius` a cylinder about an axis through it. `normal` points to the cable's side, or is
/// the cylinder's axis.
pub(all) struct NewWall {
  on : Where
  point : @values.Vec3
  normal : @values.Vec3
  radius : Double?
}

///|
/// What became of the cable at a pose.
pub enum Pose {
  /// It has a shape; `touch` is where it leans on the wall, with the radius of its bend there.
  Solved(@cables.Shape, touch~ : (@values.Vec3, Double?)?)
  /// It has none.
  Failed(@cables.ShapeError)
}

///|
/// A bend or a contact at a pose.
pub struct Found {
  sample : Int32
  span : Int32
  /// The bend's radius, or how near two parts of the cable come.
  mm : Double
  at : @values.Vec3
}

///|
/// The cable of set lengths along the motion.
pub struct CableCheck {
  poses : Array[Pose]
  tightest : Found?
  /// At how many poses it bends tighter than the radius asked for.
  below_radius : Int32?
  /// Where the cable comes nearest to itself, if nearer than it is thick.
  self_contact : Found?
  /// Whether the shape started from the installation that was accepted; none was if `None`.
  followed_accepted : Bool?
}

///|
/// A flat cable's bend at a rounded corner, at the pose where it is most out of a flat one.
pub struct RibbonBend {
  anchor : Int32
  radius : Double
  /// How far the face leans from a flat bend: 0 over its face, 90 in its own plane.
  degrees : Double
  /// More than the cable takes by flexing.
  edgewise : Bool
  /// Tighter than half the cable's thickness.
  folds : Bool
  at_sample : Int32
}

///|
/// A flat cable's twist from one anchor that holds its face to the next, where it is steepest.
pub struct RibbonTwist {
  from : Int32
  to : Int32
  degrees : Double
  length : Double
  per_mm : Double
  at_sample : Int32
}

///|
pub struct RibbonCheck {
  ribbon : @cables.Ribbon
  bends : Array[RibbonBend]
  twists : Array[RibbonTwist]
  /// The steepest twist, `None` if the cable could be laid nowhere.
  steepest : Double?
  /// The poses where it can't be laid, with why.
  unlaid : Array[(Int32, String)]
}

///|
/// What was found along the motion. Anchors, spans and samples count from 0 here.
pub struct Checked {
  /// The anchors in the world at each pose.
  points : Array[Array[@values.Vec3]]
  measured : @cables.Measured
  /// The anchors that the cable can't turn at without folding: tighter than half its diameter.
  folding : Array[Int32]
  /// The cable's length at each pose along the way it is laid; `None` where it can't be.
  routed : Array[Double?]
  corners : Array[Int32]
  /// What the rounded corners come to at each pose.
  rounded : Array[@cables.Rounded]?
  cable : CableCheck?
  ribbon : RibbonCheck?
  /// How near the tube comes to the parts it was to be checked against.
  clearance : Clearance?
  /// Whether the cable's body goes into the parts it was to be checked against.
  overlaps : Overlaps?
  /// Where the motion couldn't go on; `None` for the pose now.
  stopped : @motion.Stopped?
}

///|
/// The shortest and longest that the cable is with its corners rounded, if they fit at every pose
/// and none folds.
pub fn Checked::rounded_lengths(self : Checked) -> (Double, Double)? {
  guard self.rounded is Some(poses) &&
    !self.corners.any(c => self.folding.contains(c)) else {
    return None
  }
  let mut range = None
  for pose in poses {
    guard pose is Fits(l) else { return None }
    range = Some(
      match range {
        Some((a, b)) => (least(a, l), most(b, l))
        None => (l, l)
      },
    )
  }
  range
}

///|
/// Degrees in a radian.
const DEGREES : Double = 57.29577951308232

///|
/// An arc shorter than this is straight: anchors in line turn by rounding alone.
const STRAIGHT_ARC : Double = 1.0e-6

///|
/// A flat cable's face may lean this far from a flat bend, in degrees.
const EDGEWISE : Double = 1.0

///|
/// The wall in its part's own coordinates, half the cable's thickness off already.
priv struct KeptWall {
  path : Array[UInt64]
  point : @values.Vec3
  way : @values.Vec3
  radius : Double?
}

///|
fn Places::wall(
  self : Places,
  given : NewWall,
  od : Double,
) -> KeptWall raise @timeline.Refused {
  let path = self.path(given.on)
  guard given.point.is_finite() &&
    self.along(path) is Some((_, world)) &&
    world.inverse() is Some(inverse) &&
    @cables.unit_way(given.normal) is Some(way) &&
    @cables.unit_way(inverse.vector(way)) is Some(way) else {
    refuse("the wall needs a point and a direction on a part that is placed")
  }
  let point = inverse.point(given.point)
  match given.radius {
    None => { path, point: point + way.scale(od / 2.0), way, radius: None, }
    Some(r) => {
      if !(r >= 0.0 && r <= 1.0e6) {
        refuse("a rounded wall's radius must be 0 mm or more, at most 1000000")
      }
      { path, point, way, radius: Some(r + od / 2.0), }
    }
  }
}

///|
fn Places::wall_now(
  self : Places,
  wall : KeptWall,
) -> @cables.Wall raise @timeline.Refused {
  guard self.along(wall.path) is Some((_, world)) else {
    refuse("the wall's part is not placed any more")
  }
  let point = world.point(wall.point)
  let way = world.vector(wall.way)
  match wall.radius {
    None => Plane(point~, normal=way)
    Some(radius) => Cylinder(origin=point, axis=way, radius~)
  }
}

///|
/// Check a route's cable. `radius` is for anchors without one of their own, `od` is the cable's
/// diameter (a saved route has its own), `cut_length` how long the cable is cut,
/// `against` parts to check it against. `motion` is what
/// `@motion.along` takes; without it only the pose now is checked.
pub fn check(
  model : @build.Model,
  what : Checking,
  radius? : Double,
  od? : Double,
  cut_length? : Double,
  wall? : NewWall,
  against? : Against,
  motion? : Map[String, Json],
) -> Checked raise @timeline.Refused {
  for
    given in [
      (radius, "the bend radius"),
      (od, "the cable's diameter"),
      (cut_length, "the cable's length"),
    ] {
    if given.0 is Some(v) {
      let _ = size(v, given.1)
    }
  }
  let places = Places::of(model)
  let route = match what {
    Saved(id) => route_at(model.design, id).1
    Unsaved(anchors, lengths~) => {
      if anchors.any(a => a.normal is Some(_)) {
        refuse(
          "an anchor's normal holds a flat cable's face: check a saved route of a flat cable",
        )
      }
      let _ = Bends::of(anchors.map(a => (a.radius, a.round)), radius?)
      {
        id: 0,
        name: "",
        anchors: anchors.map(a => places.anchor(a)),
        od: None,
        lengths,
        ribbon: None,
        accepted: None,
      }
    }
  }
  let bends = if what is Saved(_) {
    Bends::saved(route, radius?)
  } else {
    Bends::of(route.anchors.map(a => (a.radius, a.round)), radius?)
  }
  check_shape(round_and_slides(route.anchors), route.lengths is Some(_))
  if route.lengths is Some(lengths) &&
    !(lengths.length() + 1 == route.anchors.length() &&
    lengths.all(l => l >= 0.0 && l < 1.0e7)) {
    refuse(
      "there must be one length for each span, 0 or more mm (smaller than 1e7)",
    )
  }
  let od = if od is None { route.od } else { od }
  let wall = match wall {
    None => None
    Some(given) => {
      if route.lengths is None {
        refuse(
          "only a cable of set lengths leans on a wall: give the route lengths",
        )
      }
      guard od is Some(od) else {
        refuse("the cable's surface rests on the wall: give its diameter")
      }
      Some(places.wall(given, od))
    }
  }
  let beside = against.map(what => places.beside(model, what, route, od))
  // Every anchor must be on its part before anything moves.
  let _ = places.points(route.anchors)
  let points = []
  let directions = []
  let normals = []
  let walls = []
  let read = (places : Places) => {
    points.push(places.points(route.anchors))
    let turned = (d : @values.Vec3?, anchor : @cables.RouteAnchor) => {
      match (d, places.along(anchor.path)) {
        (Some(d), Some((_, world))) => Some(world.vector(d))
        _ => None
      }
    }
    directions.push(route.anchors.map(a => turned(a.direction, a)))
    normals.push(route.anchors.map(a => turned(a.normal, a)))
    if wall is Some(wall) {
      walls.push(places.wall_now(wall))
    }
    if beside is Some(beside) {
      beside.keep(places)
    }
  }
  let stopped = match motion {
    None => {
      read(places)
      None
    }
    Some(asked) => {
      let done = @motion.along(model, asked, copy => {
        // What links have read stays the same along a motion.
        let now = Places::of(copy, links=places.links) catch {
          Refused(why) => raise @joints.JointError::Invalid(why)
        }
        read(now) catch {
          Refused(why) => raise @joints.JointError::Invalid(why)
        }
      }) catch {
        e => refuse(@timeline.said(e))
      }
      Some(done)
    }
  }
  guard @cables.measure(points, bends.radii, cut_length?) is Some(measured) else {
    refuse("the motion took no samples")
  }
  let folding = measured.turns.filter_map(t => {
    if t.arc is Some(arc) &&
      arc > STRAIGHT_ARC &&
      t.radius is Some(r) &&
      od is Some(od) &&
      r < od / 2.0 {
      Some(t.anchor)
    } else {
      None
    }
  })
  let cable = match route.lengths {
    None => None
    Some(lengths) =>
      Some(solve_poses(route, lengths, points, directions, walls, radius, od))
  }
  let corners = bends.corners
  let found = if corners.is_empty() {
    None
  } else {
    @cables.rounded(points, corners)
  }
  let routed = match (cable, found) {
    (Some(cable), _) =>
      cable.poses.map(pose => {
        if pose is Solved(shape, ..) {
          Some(shape.length())
        } else {
          None
        }
      })
    (None, Some(found)) =>
      found.map(r => if r is Fits(l) { Some(l) } else { None })
    (None, None) => measured.lengths.map(l => Some(l))
  }
  let clearance = match beside {
    Some({ what: Tube(_), .. } as beside) => Some(beside.clearance(points))
    _ => None
  }
  let overlaps = match (beside, cable) {
    (Some({ what: Cable(_), .. } as beside), Some(cable)) =>
      Some(beside.overlaps(cable.poses))
    _ => None
  }
  {
    points,
    measured,
    folding,
    routed,
    corners: corners.map(c => c.0),
    rounded: found,
    cable,
    ribbon: route.ribbon.map(r => ribbon_poses(r, points, normals, corners)),
    clearance,
    overlaps,
    stopped,
  }
}

///|
/// The cable's shape at every pose, each solved from the one before: it stays on its side.
fn solve_poses(
  route : @cables.CableRoute,
  lengths : Array[Double],
  points : Array[Array[@values.Vec3]],
  directions : Array[Array[@values.Vec3?]],
  walls : Array[@cables.Wall],
  radius : Double?,
  od : Double?,
) -> CableCheck raise @timeline.Refused {
  let mut seed = match route.accepted {
    Some(accepted) => accepted.seed()
    None => None
  }
  let followed_accepted = route.accepted.map(_ => seed is Some(_))
  let poses = []
  let mut tightest : Found? = None
  let mut below = 0
  let mut contact : Found? = None
  for sample, at in points {
    let anchors : Array[@cables.Anchor] = route.anchors.mapi((i, a) => {
      point: at[i],
      slides: a.slides,
      direction: directions[sample][i],
    })
    let solved = Ok(
      match walls.get(sample) {
        Some(wall) => @cables.shape_on_wall(anchors, lengths, wall, seed?)
        None => (@cables.shape(anchors, lengths, seed?), None)
      },
    ) catch {
      Invalid(why) => refuse(why)
      e => Err(e)
    }
    match solved {
      Err(e) => poses.push(Failed(e))
      Ok((shape, touch)) => {
        if shape.tightest() is Some(bend) {
          if radius is Some(r) && bend.radius < r {
            below += 1
          }
          if !(tightest is Some(t) && bend.radius >= t.mm) {
            tightest = Some({
              sample,
              span: bend.span,
              mm: bend.radius,
              at: bend.at,
            })
          }
        }
        if od is Some(od) &&
          shape.closest_contact(od) is Some(c) &&
          !(contact is Some(best) && c.distance >= best.mm) {
          contact = Some({ sample, span: c.first.0, mm: c.distance, at: c.at, })
        }
        poses.push(
          Solved(
            shape,
            touch=touch.map(t => {
              let bend = shape
                .bends()
                .iter()
                .find_first(b => b.span == t.span && b.node == t.node)
              (t.at, bend.map(b => b.radius))
            }),
          ),
        )
        seed = Some(shape)
      }
    }
  }
  {
    poses,
    tightest,
    below_radius: radius.map(_ => below),
    self_contact: contact,
    followed_accepted,
  }
}

///|
/// How a flat cable lies at every pose: each bend where it is most edgewise, each twist where it is
/// steepest.
fn ribbon_poses(
  ribbon : @cables.Ribbon,
  points : Array[Array[@values.Vec3]],
  normals : Array[Array[@values.Vec3?]],
  corners : Array[(Int32, Double)],
) -> RibbonCheck {
  let bends : Array[RibbonBend] = []
  let twists : Array[RibbonTwist] = []
  let unlaid = []
  for sample, pose in points {
    let laid = @cables.laid_ribbon(pose, corners, normals[sample]) catch {
      e => {
        unlaid.push((sample, e.said()))
        continue
      }
    }
    for bend in laid.lay.bends {
      guard laid.arcs.iter().find_first(a => a.0 == bend.span)
        is Some((_, anchor)) else {
        continue
      }
      let degrees = bend.edgewise * DEGREES
      let now = RibbonBend::{
        anchor,
        radius: bend.radius,
        degrees,
        edgewise: degrees > EDGEWISE,
        folds: bend.radius < ribbon.thickness / 2.0,
        at_sample: sample,
      }
      match bends.search_by(b => b.anchor == anchor) {
        Some(i) => if bends[i].degrees < degrees { bends[i] = now }
        None => bends.push(now)
      }
    }
    for twist in laid.lay.twists {
      let (from, to) = (laid.holds[twist.from], laid.holds[twist.to])
      let degrees = twist.angle * DEGREES
      let per_mm = if twist.length > 0.0 {
        degrees.abs() / twist.length
      } else {
        0.0
      }
      let now = RibbonTwist::{
        from,
        to,
        degrees,
        length: twist.length,
        per_mm,
        at_sample: sample,
      }
      match twists.search_by(t => t.from == from && t.to == to) {
        Some(i) => if twists[i].per_mm < per_mm { twists[i] = now }
        None => twists.push(now)
      }
    }
  }
  bends.sort_by_key(b => b.anchor)
  {
    ribbon,
    bends,
    twists,
    steepest: if unlaid.length() < points.length() {
      Some(twists.fold(init=0.0, (m, t) => most(m, t.per_mm)))
    } else {
      None
    },
    unlaid,
  }
}
