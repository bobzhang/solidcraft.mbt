// What a cable is checked against along a motion: how near a tube comes to bodies, and the volume a
// cable's body shares with them. Ported from `crates/engine/src/cmd/route_check.rs`.

///|
/// A body that something moving is checked against, where the design places it.
struct Obstacle {
  /// The occurrences that place it.
  path : Array[UInt64]
  name : String
  part : Part
  /// Its mesh is off by as much at most.
  chord : Double
  mut surface : @limits.Surface?
}

///|
/// The most bodies that one check takes.
const MAX_OBSTACLES : Int32 = 256

///|
/// The bodies that `takes` lets in by the occurrences that place them. One without a shape, or a
/// mesh, is refused: it must not pass as clear.
pub fn obstacles(
  model : @build.Model,
  takes : (Array[UInt64]) -> Bool,
) -> Array[Obstacle] raise Refused {
  let shown = model.bodies().filter(b => takes(b.path))
  if shown.is_empty() {
    raise Refused("the parts to check against have no bodies")
  }
  if shown.length() > MAX_OBSTACLES {
    raise Refused(
      "\{shown.length()} bodies are too many to check a cable against, at most \{MAX_OBSTACLES}: choose the parts near the cable, not the assemblies that hold them",
    )
  }
  let readings = Readings::new()
  shown.map(b => {
    guard b.brep is Some(brep) else {
      raise Refused("\{b.title} can't be checked: its shape isn't known here")
    }
    let part = readings.part(b, brep) catch {
      MeasureError(why) => raise Refused("\{b.title} can't be checked: \{why}")
    }
    if readings.full(0, shown.length()) is Some(why) {
      raise Refused(why)
    }
    {
      path: b.path,
      name: b.title,
      part,
      chord: if brep.faces.all(f => f.surface is (Plane(..) | PlaneThrough(..))) {
        0.0
      } else {
        off_most(part.size)
      },
      surface: None,
    }
  })
}

///|
/// The occurrences that place it.
pub fn Obstacle::path(self : Obstacle) -> Array[UInt64] {
  self.path
}

///|
pub fn Obstacle::name(self : Obstacle) -> String {
  self.name
}

///|
/// How far a mesh of a body of this size may be off.
fn off_most(size : Double) -> Double {
  (size * 1.0e-3).fmax(1.0e-3)
}

///|
/// Its mesh.
fn Obstacle::surface(self : Obstacle) -> @limits.Surface raise Refused {
  if self.surface is Some(surface) {
    return surface
  }
  let mesh = @tess.tessellate(
    self.part.brep,
    Tolerance(@mesh.MeshTolerance::chord(off_most(self.part.size))),
  ) catch {
    e => raise Refused("\{self.name} can't be checked: \{e.message()}")
  }
  let surface = @limits.Surface::of(mesh.positions, mesh.triangles)
  self.surface = Some(surface)
  surface
}

///|
/// How near a closed tube of triangles comes and where on the body, nearer than `limit`: 0 where
/// they cross or the tube is inside the body. It is no more than the true distance: what the
/// body's mesh and the tube, `off`, may be off is taken away. And how much work that was.
pub fn Obstacle::gap(
  self : Obstacle,
  tube : @limits.Surface,
  off : Double,
  limit : Double,
) -> ((Double, @values.Vec3)?, Int32) raise Refused {
  let off = off + self.chord
  let (found, looked) = self
    .surface()
    .nearest(tube, limit + off, closed=!self.part.sheet)
  (found.map(f => ((f.0 - off).fmax(0.0), f.1)), looked)
}

///|
/// What a cable's body and another share.
#derive(Eq, @debug.Debug)
pub(all) enum Shares {
  /// They are apart, or only touch.
  Clear
  /// A volume, in mm³.
  Volume(Double)
  /// Too little to count at their size, and not known to be apart.
  Slight(Double)
  Unknown(String)
}

///|
/// A cable's body, read once for all it is compared with.
struct Cable {
  part : Part
}

///|
pub fn Cable::of(brep : @brep.Brep) -> Cable raise Refused {
  {
    part: Part::of("the cable", [], brep, sheet=false, perforated=false) catch {
      MeasureError(why) => raise Refused(why)
    },
  }
}

///|
/// What the cable shares with the body, and whether that took a cut of the two.
pub fn Obstacle::shares(self : Obstacle, cable : Cable) -> (Shares, Bool) {
  let (a, b) = (cable.part, self.part)
  let apart = a.lo.x > b.hi.x ||
    b.lo.x > a.hi.x ||
    a.lo.y > b.hi.y ||
    b.lo.y > a.hi.y ||
    a.lo.z > b.hi.z ||
    b.lo.z > a.hi.z
  if apart || !may_overlap(a, b) {
    return (Clear, false)
  }
  if b.sheet {
    return (Unknown(OPEN), false)
  }
  let found = match shared(a, b) {
    Err(why) => Shares::Unknown(why)
    Ok(None) => Clear
    Ok(Some(overlap)) => {
      let size = a.size.fmax(b.size).fmax(1.0)
      if overlap.volume > 1.0e-9 * size * size * size {
        Volume(overlap.volume)
      } else if overlap.volume > 0.0 {
        Slight(overlap.volume)
      } else {
        Clear
      }
    }
  }
  (found, true)
}
