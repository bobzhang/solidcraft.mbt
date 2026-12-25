// Ported from the check of the start face in `measure`, and `first_face`, of
// crates/doc/src/drawing/hole_callout.rs: whether the face a hole starts on still starts it.

///|
/// How many places round the rim are looked at. The original looks at two, one on either side.
const RIM_SPOTS : Int32 = 16

///|
/// How the face a hole starts on is after the later features.
priv enum StartFace {
  Kept
  /// Part of it round the hole is cut away or covered.
  KeptInPart
  Gone(String)
}

///|
/// The caster of a body, none for one without a record.
fn body_caster(body : @build.Body) -> @boolean.Caster? raise DrawingError {
  guard body.shape.brep is Some(brep) else { return None }
  Some(@boolean.Caster::new(brep)) catch {
    e => raise NotYet("a callout beside a face that can't be read (\{e})")
  }
}

///|
/// The names of the faces with `at` on them.
fn faces_at(
  bodies : Array[@build.Body],
  at : Vec3,
) -> Set[String] raise DrawingError {
  let names = Set([])
  for body in bodies {
    guard body_caster(body) is Some(caster) else { continue }
    for i, face in body.shape.faces {
      let on = caster.on_face(i, at, 1.0e-5) catch { _ => false }
      if on {
        names.insert(face.name)
      }
    }
  }
  names
}

///|
/// The bodies with a face of the hole's bore, or of a copy of it.
fn with_bore(
  bodies : Array[@build.Body],
  prefix : String,
) -> Array[(@boolean.Caster, @build.Body)] raise DrawingError {
  let out = []
  for body in bodies {
    if body.shape.faces.any(f => f.name.has_prefix(prefix)) &&
      body_caster(body) is Some(caster) {
      out.push((caster, body))
    }
  }
  out
}

///|
/// The first face met from `from` along `dir`: how far, and its name.
fn first_met(
  bodies : Array[(@boolean.Caster, @build.Body)],
  from : Vec3,
  dir : Vec3,
) -> (Double, String)? {
  let mut best : (Double, String)? = None
  for one in bodies {
    let hits = one.0.hits(from, dir) catch { _ => continue }
    for hit in hits {
      if hit.distance >= 0.0 &&
        !(best is Some((least, _)) && hit.distance >= least) &&
        one.1.shape.faces.get(hit.face) is Some(face) {
        best = Some((hit.distance, face.name))
      }
    }
  }
  best
}

///|
/// Where a hole's wall is after a move of its body, as its frame tells.
fn carried(from : @brep.Frame, to : @brep.Frame, p : Vec3) -> Vec3? {
  let at = (f : @brep.Frame) => {
    guard f.x_axis.normalized() is Some(x) &&
      f.x_axis.cross(f.y_axis).normalized() is Some(z) else {
      return None
    }
    Some((x, z.cross(x), z))
  }
  guard at(from) is Some((x, y, z)) && at(to) is Some((u, v, w)) else {
    return None
  }
  let off = p - from.origin
  Some(
    to.origin + u.scale(off.dot(x)) + v.scale(off.dot(y)) + w.scale(off.dot(z)),
  )
}

///|
/// Where a hole starts on the face it enters and the way it goes, just after it was drilled and now.
priv struct HoleStart {
  at : Vec3
  dir : Vec3
  now : Vec3
  way : Vec3
  /// Its body wasn't moved.
  still : Bool
}

///|
/// Where the hole whose faces' names have `role` starts.
fn CalledHole::hole_start(
  self : CalledHole,
  role : String,
) -> HoleStart raise DrawingError {
  guard self.model.hole_starts(self.step.id) is Some((starts, dir)) &&
    starts.iter().find_first(s => s.1 == role) is Some((at, _)) else {
    raise NotYet("the callout of a hole whose start isn't known")
  }
  let (then, here) = (self.mine[0], self.now[0])
  let radius = then.walls[0].radius
  guard dir.normalized() is Some(dir) &&
    coaxial(at, dir, then.on, then.dir, radius) else {
    raise NotYet("the callout of a hole that isn't where its feature drills")
  }
  let still = coaxial(at, dir, here.on, here.dir, radius)
  if still {
    return { at, dir, now: at, way: dir, still, }
  }
  guard carried(then.frame, here.frame, at) is Some(now) &&
    carried(then.frame, here.frame, at + dir) is Some(next) &&
    coaxial(now, next - now, here.on, here.dir, radius) else {
    raise NotYet("the callout of a hole whose body was moved")
  }
  { at, dir, now, way: next - now, still, }
}

///|
/// Whether the face the hole starts on, just outside its widest rim (`rim` is its radius), is where
/// it was just after the hole: a later cut or boss there leaves the hole's own faces at the old
/// depth.
fn CalledHole::start_face(
  self : CalledHole,
  role : String,
  rim : Double,
) -> StartFace raise DrawingError {
  let feature = self.step.id
  let start = self.hole_start(role)
  let { at, dir, way, still, .. } = start
  let steps = self.model.features()
  let before = if self.step.index > 0 {
    steps[self.step.index - 1].after
  } else {
    []
  }
  let names = faces_at(before, at)
  let prefix = "F\{feature}:\{role}bore:"
  let own = with_bore(self.step.after, prefix)
  let now = with_bore(self.bodies, prefix)
  let to_now = (p : Vec3) => {
    if still {
      Some(p)
    } else {
      carried(self.mine[0].frame, self.now[0].frame, p)
    }
  }
  guard dir
    .cross(
      if dir.x.abs() < 0.9 {
        vec3(1.0, 0.0, 0.0)
      } else {
        vec3(0.0, 1.0, 0.0)
      },
    )
    .normalized()
    is Some(u) else {
    raise NotYet("the callout of a hole whose start isn't known")
  }
  let v = dir.cross(u)
  let rim = rim + 1.0e-3 * (1.0 + rim)
  let mut looked = 0
  let mut kept = 0
  for i in 0..<RIM_SPOTS {
    let turn = TAU * i.to_double() / RIM_SPOTS.to_double()
    let out = u.scale(@det.cos(turn)) + v.scale(@det.sin(turn))
    let from = at + out.scale(rim) - dir.scale(2.0 * rim)
    guard first_met(own, from, dir) is Some((far, name)) && names.contains(name) else {
      continue
    }
    looked += 1
    guard to_now(from) is Some(from) else { continue }
    if first_met(now, from, way) is Some((met, called)) &&
      called == name &&
      (met - far).abs() <= 1.0e-4 * (1.0 + far) {
      kept += 1
    }
  }
  if looked == 0 {
    Gone(
      "could not check the face the hole starts on: it is not just outside the hole's rim",
    )
  } else if kept == 0 {
    Gone("a later feature moved or covered the face the hole starts on")
  } else if kept < looked {
    KeptInPart
  } else {
    Kept
  }
}
