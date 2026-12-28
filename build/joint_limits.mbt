// How far a joint can move before its parts meet: what `limits/` asks of the model.

///|
/// How far each value of a joint can go either way from where it is, with the parts of the whole
/// design in the way. The design is only read.
pub fn Model::joint_limits(
  self : Model,
  ask : @limits.Ask,
) -> @limits.Limits raise @joints.JointError {
  let scene = self.limits_scene() catch { e => raise e.for_joint() }
  scene.find_limits(ask)
}

///|
/// Moves one value of a joint from `from` toward `to` until parts meet (`joint.sweep`), and says
/// how far it got. With `apply` the design is left there; otherwise it is only read.
pub fn Model::sweep_joint(
  self : Model,
  ask : @limits.Ask,
  from : String,
  to : String,
  gaps~ : Bool = false,
  apply~ : Bool = false,
) -> @limits.Sweep raise @joints.JointError {
  let scene = self.limits_scene() catch { e => raise e.for_joint() }
  let swept = scene.sweep(ask, from, to, gaps~)
  if apply && swept.end is Some(written) {
    self.change_joints((setting, assembly, _) => {
      let written = {
        ..written,
        assembly: {
          ..assembly.posed(written.poses),
          joints: written.assembly.joints,
        },
      }
      let solution = setting.moved(written).solve(written.assembly, count=false)
      (swept, { written, solution, }, false, [])
    })
  } else {
    swept
  }
}

///|
/// Bodies read for the limits of joints last, each a record and whether it is a surface.
let read_for_limits : Array[((@brep.Brep, Bool), @limits.Solid)] = []

///|
/// Bodies made ready to measure from last.
let ready_to_measure : Array[((@brep.Brep, Bool), @between.Solid)] = []

///|
/// Most bodies remembered.
const MOST_REMEMBERED = 32

///|
/// What `make` gives for a body; the same record (not one like it) isn't made again while it is
/// among the last ones.
fn[T, E : Error] remembered(
  known : Array[((@brep.Brep, Bool), T)],
  body : (@brep.Brep, Bool),
  make : ((@brep.Brep, Bool)) -> T raise E,
) -> T raise E {
  for i, one in known {
    if physical_equal(one.0.0, body.0) && one.0.1 == body.1 {
      if i + 1 < known.length() {
        known.push(known.remove(i))
      }
      return one.1
    }
  }
  let made = make(body)
  if known.length() >= MOST_REMEMBERED {
    ignore(known.remove(0))
  }
  known.push((body, made))
  made
}

///|
fn Model::limits_scene(self : Model) -> @limits.Scene raise Failure {
  let setting = self.joint_setting() catch { e => raise from_joint(e) }
  let assembly = self.joints() catch { e => raise from_joint(e) }
  let solids : Array[@limits.Solid] = []
  let breps : Array[(@brep.Brep, Bool)] = []
  for body in self.own_bodies() {
    guard body.shape.brep is Some(brep) else {
      raise NotCovered("the limits of a joint with \{body.name} not made")
    }
    breps.push((brep, body.is_surface()))
    solids.push({
      ..remembered(read_for_limits, (brep, body.is_surface()), _ => {
        body.for_limits(brep)
      }),
      name: body.name,
      component: body.component,
    })
  }
  let shared = (a : Int32, at : @joints.Mat, b : Int32, bt : @joints.Mat) => {
    shared_volume(breps[a], at, breps[b], bt) catch {
      e => raise e.for_joint()
    }
  }
  let names = WorldNames::new(self.run.document, self.own_bodies())
  let called = (solid : Int32, path : Array[UInt64]) => {
    names.name(solids[solid].name, solids[solid].component, path)
  }
  let measured : Map[Int32, @between.Solid] = Map([])
  let measure = (i : Int32) => {
    match measured.get(i) {
      Some(solid) => solid
      None => {
        let solid = remembered(ready_to_measure, breps[i], one => {
          @between.Solid::of(one.0) catch {
            MeasureError(why) => raise @joints.JointError::NotCovered(why)
          }
        })
        measured[i] = solid
        solid
      }
    }
  }
  let read : Map[Int32, Array[@flats.Outline]] = Map([])
  {
    setting,
    assembly,
    solids,
    shared,
    apart: (a, at, b, bt) => {
      bodies_apart(measure(a), breps[a].0, at, measure(b), breps[b].0, bt)
    },
    deep: (a, at, b, bt, tolerance, over) => {
      let second = seen_from(at, measure(b), breps[b].0, bt)
      measure(a).depth(second, tolerance, over~)
    },
    outlines: i => {
      match read.get(i) {
        Some(found) => found
        None => {
          let (brep, surface) = breps[i]
          let found = if surface {
            []
          } else {
            flat_outlines(brep, solids[i].size, solids[i].box)
          }
          read[i] = found
          found
        }
      }
    },
    called,
  }
}

///|
/// Which parts to check against which wherever the joints put them, as `find_joint_limits` checks
/// them: 0 stands for the bodies of the root, without `among` every part.
pub fn Model::clash_checks(
  self : Model,
  among? : Array[UInt64],
  against? : Array[UInt64],
  contact_sets~ : Bool = false,
  exclude~ : Array[(@limits.Excluded, @limits.Excluded)] = [],
) -> @limits.Checks raise @joints.JointError {
  let scene = self.limits_scene() catch { e => raise e.for_joint() }
  scene.checks(among, against, contact_sets~, exclude~)
}

///|
/// A body as it stands to the one that the frame `at` places.
fn seen_from(
  at : @joints.Mat,
  body : @between.Solid,
  brep : @brep.Brep,
  bt : @joints.Mat,
) -> @between.Solid raise @joints.JointError {
  guard at.inverse() is Some(back) else {
    raise Invalid("occurrence transform")
  }
  let to = back.times(bt)
  let moved = moved_brep(brep, { columns: to.columns(), }) catch {
    e => raise e.for_joint()
  }
  body.moved(moved, p => to.point(p))
}

///|
/// How far apart two bodies are where the frames put them, and how far off that may be: the second
/// is measured where it stands to the first.
fn bodies_apart(
  a : @between.Solid,
  first : @brep.Brep,
  at : @joints.Mat,
  b : @between.Solid,
  second : @brep.Brep,
  bt : @joints.Mat,
) -> (Double, Double) raise @joints.JointError {
  let b = seen_from(at, b, second, bt)
  guard a.nearest(b, @double.infinity) is Some((mm, _, _, exact)) else {
    raise NotCovered("the distance of two bodies")
  }
  let chord = (brep : @brep.Brep) => {
    fmax(@tess.body_size(brep) * 1.0e-3, 1.0e-3)
  }
  (mm, if exact { 0.0 } else { chord(first) + chord(second) })
}

///|
/// The ways a body is a flat part (`@flats.outlines`).
fn flat_outlines(
  brep : @brep.Brep,
  size : Double,
  box : @geom.Aabb3,
) -> Array[@flats.Outline] {
  @flats.outlines(brep, size, box, flat_side, (edge, part) => {
    let (from, to) = edge.interval
    Some(curve_point(edge, from * (1.0 - part) + to * part))
  })
}

///|
/// The volume two bodies share where the frames put them (`intersection_volume`).
fn shared_volume(
  a : (@brep.Brep, Bool),
  at : @joints.Mat,
  b : (@brep.Brep, Bool),
  bt : @joints.Mat,
) -> Double raise Failure {
  if a.1 || b.1 {
    raise NotCovered("the volume a surface shares with another part")
  }
  let a = moved_brep(a.0, { columns: at.columns(), })
  let b = moved_brep(b.0, { columns: bt.columns(), })
  let made = @boolean.boolean(a, b, Intersection) catch {
    e => raise NotCovered(e.message())
  }
  match made.body {
    None => 0.0
    Some(brep) =>
      @boolean.measure(brep).0 catch {
        _ =>
          @tess.measure(brep).volume catch {
            e => raise NotCovered(e.message())
          }
      }
  }
}

///|
/// Most faces a body is looked through for being flat all over, and for its axis.
const LIMITS_FLAT_FACES = 1024

///|
const LIMITS_AXIS_FACES = 4096

///|
fn Body::for_limits(
  self : Body,
  brep : @brep.Brep,
) -> @limits.Solid raise Failure {
  let size = @tess.body_size(brep)
  let tolerance = fmax(size * 1.0e-3, 1.0e-3)
  let mesh = @tess.tessellate(
    brep,
    Tolerance(@mesh.MeshTolerance::chord(tolerance)),
  ) catch {
    e => raise NotCovered(e.message())
  }
  let flat = brep.faces.length() <= LIMITS_FLAT_FACES &&
    brep.faces.all(f => flat_side(f.surface) is Some(_))
  // Where the box can't be had as tight as it is, one a little larger does as well.
  let box = exact_box(brep) catch {
    _ => {
      let around = @geom.Aabb3::from_iter(mesh.positions.iter()).inflated(
        tolerance,
      )
      Box::{ lo: around.min, hi: around.max, }
    }
  }
  {
    name: self.name,
    component: self.component,
    offset: @joints.Mat::identity(),
    points: mesh.positions,
    triangles: mesh.triangles,
    chord: if flat {
      0.0
    } else {
      tolerance
    },
    size,
    tolerance: brep.tolerance,
    box: { min: box.lo, max: box.hi, },
    axis: if self.is_surface() || brep.faces.length() > LIMITS_AXIS_FACES {
      None
    } else {
      revolved_about(brep, size)
    },
  }
}

///|
/// The axis a closed body is a whole solid of revolution about (`whole_revolution`).
fn revolved_about(
  brep : @brep.Brep,
  size : Double,
) -> (@values.Vec3, @values.Vec3)? {
  let mut axis : (@values.Vec3, @values.Vec3)? = None
  let mut centre : @values.Vec3? = None
  let mut normal : @values.Vec3? = None
  for f in brep.faces {
    match f.surface {
      Cylinder(frame~, ..) | Cone(frame~, ..) | Torus(frame~, ..) =>
        axis = Some((frame.origin, frame.x_axis.cross(frame.y_axis)))
      Sphere(frame~, ..) => centre = Some(frame.origin)
      surface => if flat_side(surface) is Some((_, n)) { normal = Some(n) }
    }
  }
  if axis is None && centre is Some(c) && normal is Some(n) {
    axis = Some((c, n))
  }
  guard axis is Some((on, along)) && along.normalized() is Some(along) else {
    return None
  }
  let tolerance = 1.0e-6
  let whole = brep.faces.all(f => {
    match flat_side(f.surface) {
      Some((_, n)) => n.cross(along).len() * size <= tolerance
      None => turns_about(f.surface, on, along, tolerance, size)
    }
  })
  if whole {
    Some((on, along))
  } else {
    None
  }
}
