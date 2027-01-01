// Not in the original: what a chamfer says of bodies swept along a straight line drawn as a spline.

///|
/// SolidCraft keeps the walls of such a sweep as free-form surfaces; here the flat ones are planes. Its chamfer
/// of an edge between a plane and a round face is then another, where one of the two is such a wall and the
/// round one is a ball or a cylinder that lies along the plane: beside a flat wall it takes off a sixth to a
/// half less, beside a round one a sixth to a quarter more. All such designs that both build differ. Where a
/// hole or a pin crosses the wall, between flat faces and at the sweep's ends both agree.
const STRAIGHT_SPLINE : String = "chamfering an edge between a flat and a round face, one of them swept along a straight line drawn as a spline (draw the path as a line instead),"

///|
/// Whether the path is one straight line with a spline in it, by the test `@dress.sweep` goes by.
fn Route::is_straight_spline(self : Route) -> Bool {
  let spans = self.spans()
  guard spans.get(0) is Some(first) && spans.last() is Some(last) else {
    return false
  }
  let start = first.start()
  guard (last.end() - start).normalized() is Some(u) else { return false }
  let mut free = false
  for span in spans {
    let points = match span {
      Line(a~, b~) => [a, b]
      Arc(..) => return false
      _ => {
        guard span.space_bezier() is Some(curve) &&
          curve.weighted_points() is Some(controls) else {
          return false
        }
        free = true
        controls.map(c => c.0)
      }
    }
    for p in points {
      let r = p - start
      if (r - u.scale(r.dot(u))).len() > 1.0e-7 {
        return false
      }
    }
  }
  free
}

///|
/// Remembers the sweep `f` if its path is such a line.
fn Run::mark_straight_spline(self : Run, f : Feature, route : Route) -> Unit {
  if route.is_straight_spline() {
    self.straight_splines.insert(f.id)
  }
}

///|
/// Whether the face is a wall of one of `sweeps` (`F3:`), and not an end of it, or was made from one: a wall
/// moved in (`F5:inner(F3:side:c1)`) or a chamfer of its edge (`F5:blend(F3:side:c1|F3:side:c2)`). The names go
/// with the body through joins, cuts, moves and copies (`F3:side:c1@F11.1`).
fn FaceName::is_swept_wall(self : FaceName, sweeps : Array[String]) -> Bool {
  [self.name, ..self.synonyms, ..self.aliases]
  .iter()
  .any(name => {
    // (after `#` are the faces beside it)
    let own = name.split("#").next().unwrap_or("")
    sweeps.any(sweep => {
      own
      .split(sweep)
      .drop(1)
      .any(rest => !rest.has_prefix("start") && !rest.has_prefix("end"))
    })
  })
}

///|
/// How far the axis of a cylinder or cone that crosses a wall leans out of it, at least: the sine of the angle.
/// By 0.447 both make the same, by 0.243 not.
const CROSSES : Double = 0.44

///|
/// Whether a chamfer between the flat face `flat` and `other` is another in SolidCraft where one of them is a
/// free-form surface there.
fn chamfered_otherwise(flat : @brep.Face, other : @brep.Face) -> Bool {
  let across = match flat.surface {
    Plane(u_axis~, v_axis~, ..) => u_axis.cross(v_axis)
    PlaneThrough(origin~, u_point~, v_point~) =>
      (u_point - origin).cross(v_point - origin)
    _ => return false
  }
  guard across.normalized() is Some(normal) else { return false }
  match other.surface {
    Plane(..) | PlaneThrough(..) => false
    Cylinder(frame~, ..) | Cone(frame~, ..) =>
      frame.x_axis.cross(frame.y_axis).dot(normal).abs() < CROSSES
    _ => true
  }
}

///|
/// Follows the bodies made with such a sweep once the step `f` is done: those whose faces are named after it,
/// and all that a step makes which names one of them, as Combine, Thicken or a mirror do.
fn Run::follow_straight_splines(self : Run, f : Feature) -> Unit {
  guard !self.straight_splines.is_empty() && !self.touched.is_empty() else {
    return
  }
  let sweeps = self.straight_splines.to_array().map(id => "F\{id}:")
  let names_one = self.spline_bodies
    .iter()
    .any(body => {
      let body = Json::string(body).stringify()
      f.fields.values().any(value => value.stringify().contains(body))
    })
  for name in self.touched {
    if names_one ||
      (
        self.find(name) is Some(i) &&
        self.bodies[i].shape.faces.any(face => {
          sweeps.any(sweep => face.name.contains(sweep))
        })
      ) {
      self.spline_bodies.insert(name)
    }
  }
}

///|
/// Whether the name of a face is a step's and a number, which says nothing of where it is from. A step that
/// reads a file has no such sweep.
fn Run::says_nothing(self : Run, name : String) -> Bool {
  guard name.split_once(":face:") is Some((step, place)) &&
    place.iter().next() is Some('0'..<='9') else {
    return false
  }
  !self.document.features.any(f => f.kind == "import" && step == "F\{f.id}")
}

///|
/// Refuses the chamfer `made` of `target`, whose solid is `source`, where an edge of it lies so
/// (`STRAIGHT_SPLINE`). A face with only a number counts as such a wall in a body made with such a sweep.
fn Run::refuse_straight_splines(
  self : Run,
  target : Body,
  source : @brep.Brep,
  made : @dress.Dressed,
) -> Unit raise Failure {
  guard !self.straight_splines.is_empty() else { return }
  let sweeps = self.straight_splines.to_array().map(id => "F\{id}:")
  let names = target.shape.faces
  let followed = self.spline_bodies.contains(target.name)
  for from in made.faces {
    guard from is Blend(edge~, ..) && source.edges.get(edge) is Some(edge) else {
      continue
    }
    if !edge.uses.any(side => {
        names.get(side.face) is Some(name) &&
        (
          name.is_swept_wall(sweeps) ||
          (followed && self.says_nothing(name.name))
        )
      }) {
      continue
    }
    for one in edge.uses {
      for two in edge.uses {
        if one.face != two.face &&
          source.faces.get(one.face) is Some(flat) &&
          source.faces.get(two.face) is Some(other) &&
          chamfered_otherwise(flat, other) {
          raise NotCovered(STRAIGHT_SPLINE)
        }
      }
    }
  }
}
