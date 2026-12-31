// A weld laid again elsewhere, moved or mirrored (`weld.copy`, `crates/doc/src/weld_copy.rs`).

///|
/// Where a copy of a weld goes.
pub(all) enum Placing {
  Offset(@values.Vec3)
  Mirror(point~ : @values.Vec3, normal~ : @values.Vec3)
}

///|
fn finite(v : @values.Vec3) -> Bool {
  [v.x, v.y, v.z].all(x => !(x.is_nan() || x.is_inf()))
}

///|
fn dot(a : @values.Vec3, b : @values.Vec3) -> Double {
  a.x * b.x + a.y * b.y + a.z * b.z
}

///|
/// Points as the copy has them.
fn Placing::map(
  self : Placing,
) -> ((@values.Vec3) -> @values.Vec3) raise @timeline.Refused {
  match self {
    Offset(d) => {
      if !finite(d) {
        refuse("the offset is not three finite numbers")
      }
      p => p + d
    }
    Mirror(point~, normal~) => {
      if !finite(point) || !finite(normal) {
        refuse("the mirror plane is not given in finite numbers")
      }
      let length = dot(normal, normal).sqrt()
      if !(length > 0.0) {
        refuse("the mirror plane's normal has no length")
      }
      let n = normal.scale(1.0 / length)
      p => p - n.scale(2.0 * dot(p - point, n))
    }
  }
}

///|
const TWICE = "a copy in place on its own parts welds the joint twice: give an offset, a mirror plane or other parts"

///|
/// The weld's settings where the copy lies, its parts renamed by `onto`: every pick is found
/// again on its part where its point lands.
fn World::copied(
  self : World,
  settings : @weld.Settings,
  onto : Map[String, String],
  placing : Placing,
) -> @weld.Settings raise @timeline.Refused {
  let place = placing.map()
  let followed : Map[String, Array[@weld.Pick]] = Map([])
  for group, picks in settings.picks {
    followed[group] = picks.map(pick => {
      self.follow_pick(pick, holds_places(settings, group)) catch {
        Stands(status, _) =>
          refuse(
            "the weld is not where its picks were made: \{status.told().1.unwrap_or("it does not build")}",
          )
        e => refuse(@timeline.said(e))
      }
    })
  }
  let renamed = followed
    .values()
    .any(picks => {
      picks.any(p => {
        p.body is Some(name) && onto.get(name) is Some(to) && to != name
      })
    })
  if placing is Offset({ x: 0.0, y: 0.0, z: 0.0, }) && !renamed {
    refuse(TWICE)
  }
  let picks : Map[String, Array[@weld.Pick]] = Map([])
  for group, all in followed {
    picks[group] = all.map(pick => {
      let pick = {
        ..pick,
        name: None,
        from_edges: None,
        source: None,
        point: pick.point.map(place),
      }
      guard pick.body is Some(old) else { return pick }
      let name = onto.get(old).unwrap_or(old)
      guard self.find(name) is Some(part) else {
        refuse("the part \{name} is not in the design")
      }
      let part = self.parts[part]
      let (edge, face, index) = match (pick.edge, pick.face) {
        (Some(q), _) => {
          let q = place(q)
          let at = part.edge_at(q) catch { e => refuse(e.message()) }
          guard at is Some(at) else {
            refuse("a `\{group}` pick lands on no edge of \{name}")
          }
          (Some(q), pick.face, at)
        }
        (None, Some(q)) => {
          let q = place(q)
          let at = part.face_at(q) catch { e => refuse(e.message()) }
          guard at is Some(at) else {
            refuse("a `\{group}` pick lands on no face of \{name}")
          }
          (None, Some(q), at)
        }
        (None, None) =>
          refuse(
            "a `\{group}` pick has no point to find it again by on \{name}",
          )
      }
      { ..pick, edge, face, body: Some(name), index: Some(index.to_uint64()), }
    })
  }
  { ..settings, picks, }
}

///|
/// Lays a weld again elsewhere: moved or mirrored, onto its own parts or onto others (`onto`: the
/// new part's name for the old one's). The settings and the symbol are the weld's.
pub fn copy_weld(
  model : @build.Model,
  id : UInt64,
  onto~ : Map[String, String] = Map([]),
  offset? : @values.Vec3,
  mirror? : (@values.Vec3, @values.Vec3),
) -> Laid raise @timeline.Refused {
  let root = root_of(model)
  let welds = records_in(root)
  guard welds.iter().find_first(w => w.id == id) is Some(weld) else {
    refuse("weld graphic does not exist")
  }
  let placing = match (offset, mirror) {
    (Some(d), None) => Offset(d)
    (None, Some((point, normal))) => Mirror(point~, normal~)
    (None, None) if !onto.is_empty() => Offset(@values.vec3(0.0, 0.0, 0.0))
    (None, None) =>
      refuse(
        "give an offset, a mirror plane or other parts: a copy in place on its own parts welds the joint twice",
      )
    (Some(_), Some(_)) => refuse("give an offset or a mirror plane, not both")
  }
  let world = World::of(model)
  let settings = world.copied(weld.settings, onto, placing)
  let (settings, built) = placed(world, settings)
  let notes = notes(model, built)
  let (id, number) = add(world, root, welds, settings, weld.symbol)
  take(model, root)
  { id, number, notes, beads: built.beads, notices: built.notices, }
}
