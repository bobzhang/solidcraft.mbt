// A weld's picks found again on its parts. Ported from `crates/doc/src/weld_follow.rs`.

///|
/// Where a weld stands with its parts as they are now.
pub(all) enum Status {
  Built
  /// The largest value of one of its sizes that fits, in mm.
  NoLongerFits(why~ : String, size~ : String, fits~ : Double)
  /// A part, face or edge it was picked on is gone.
  Lost(String)
  /// A face it was picked on is in pieces.
  Ambiguous(why~ : String, part~ : String, faces~ : Array[Int32])
  /// It doesn't build there.
  Failed(String)
  /// What it was picked on is left out of the design now, or the weld itself is.
  Suppressed(String)
  /// Its beads are bodies now.
  Converted(String)
  /// This port can't tell.
  Unknown(String)
}

///|
priv suberror Stands {
  Stands(Status, @weld.Pick)
}

///|
/// The status as the original calls it, and why.
pub fn Status::told(self : Status) -> (String, String?) {
  match self {
    Built => ("built", None)
    NoLongerFits(why~, ..) => ("no_longer_fits", Some(why))
    Lost(why) => ("lost", Some(why))
    Ambiguous(why~, ..) => ("ambiguous", Some(why))
    Failed(why) => ("failed", Some(why))
    Suppressed(why) => ("suppressed", Some(why))
    Converted(why) => ("converted", Some(why))
    Unknown(why) => ("unknown", Some(why))
  }
}

///|
/// The parts a weld is built among: the design's bodies, by the names the app lists them under.
priv struct World {
  model : @build.Model
  shown : Array[@build.Shown]
  parts : Array[@beads.Part]
}

///|
fn World::of(model : @build.Model) -> World raise @timeline.Refused {
  let shown = model.bodies()
  let parts = []
  for body in shown {
    guard body.brep is Some(brep) else {
      refuse(
        "This port can't do that yet: a weld in a design with a body it can't rebuild (`\{body.title}`)",
      )
    }
    parts.push(@beads.Part::new(body.title, brep))
  }
  { model, shown, parts, }
}

///|
fn World::find(self : World, name : String) -> Int32? {
  self.shown.search_by(b => b.title == name)
}

///|
/// Whether a pick's point lies on the face or edge `index` of its part.
fn World::is_on(
  self : World,
  part : Int32,
  pick : @weld.Pick,
  index : Int32,
) -> Bool raise @beads.Refusal {
  match (pick.edge, pick.face) {
    (Some(at), _) => self.parts[part].on_edge(index, at)
    (None, Some(at)) => self.parts[part].on_face(index, at)
    (None, None) => false
  }
}

///|
/// Whether a group's face picks are places, a spot's or a seam's corner, not only the face.
fn holds_places(settings : @weld.Settings, group : String) -> Bool {
  group == "point" || (settings.weld_type == "seam" && group == "line")
}

///|
/// The pick moved to where its name is now, and named where it has no name yet. A place is kept by
/// two edges of its face.
fn World::follow_pick(
  self : World,
  pick : @weld.Pick,
  place : Bool,
) -> @weld.Pick raise {
  guard pick is { point: None, body: Some(part_name), index: Some(index), .. } else {
    return pick
  }
  let lost = why => Stands(Lost(why), pick)
  let unknown = why => {
    Stands(Unknown("This port can't do that yet: \{why}"), pick)
  }
  guard self.find(part_name) is Some(part) else {
    raise lost("part `\{part_name}` is gone")
  }
  let body = self.shown[part]
  let index = index.to_int()
  let what = if pick.edge is Some(_) { "edge" } else { "face" }
  let name = match pick.name {
    Some(name) => name
    None => {
      let names = if pick.edge is Some(_) {
        body.edge_names()
      } else {
        body.faces.map(f => f.name)
      }
      guard names.get(index) is Some(name) else {
        raise lost("\{what} \{index} of part `\{part_name}` is gone")
      }
      if !self.is_on(part, pick, index) {
        raise lost(
          "\{what} \{index} of part `\{part_name}` is not where it was picked",
        )
      }
      if name.is_empty() {
        return pick
      }
      name
    }
  }
  let pick = { ..pick, name: Some(name), }
  if pick.edge is Some(at) {
    return match body.locate_edge(name, at) {
      (At(edge, ..), point) =>
        { ..pick, index: Some(edge.to_uint64()), edge: Some(point), }
      (Several(edges), _) =>
        raise lost(
          "edge `\{name}` of part `\{part_name}` is gone: edge `\{name}` was split into \{edges.length()} edges",
        )
      (Gone, _) =>
        raise lost(
          "edge `\{name}` of part `\{part_name}` is gone: edge `\{name}` no longer exists",
        )
      (Unsure, _) =>
        raise unknown("finding the edge `\{name}` of `\{part_name}` again")
    }
  }
  let near = pick.face.unwrap_or(@values.vec3(0.0, 0.0, 0.0))
  let face = match self.model.locate_face(body, name, near) {
    At(face, ..) => face
    Several(faces) if faces.length() > 1 =>
      raise Stands(
        Ambiguous(
          why="face `\{name}` of part `\{part_name}` is split into \{faces.length()} pieces",
          part=part_name,
          faces~,
        ),
        pick,
      )
    Several(_) | Gone =>
      raise lost("face `\{name}` of part `\{part_name}` is gone")
    Unsure =>
      raise unknown("finding the face `\{name}` of `\{part_name}` again")
  }
  let pick = { ..pick, index: Some(face.to_uint64()), }
  guard pick.face is Some(at) else { return pick }
  let body = self.parts[part]
  if !place {
    return if body.on_face(face, at) {
      pick
    } else {
      { ..pick, face: Some(body.middle(face)), }
    }
  }
  if pick.from_edges is Some(from) &&
    self.placed_from(part, face, from, at) is Some(p) {
    return if same_place(p, at) { pick } else { { ..pick, face: Some(p), } }
  }
  let now = if body.on_face(face, at) {
    at
  } else {
    body.nearest_on(face, at).unwrap_or(at)
  }
  { ..pick, face: Some(now), from_edges: self.from_edges_at(part, face, now), }
}

///|
/// The settings with every pick found again. A lost one of a fillet's edges is left out where
/// another is found: why each was lost, too.
fn World::follow(
  self : World,
  settings : @weld.Settings,
) -> (@weld.Settings, Array[String]) raise {
  let gone = []
  let picks : Map[String, Array[@weld.Pick]] = Map([])
  for group, all in settings.picks {
    let alone = settings.weld_type == "fillet" &&
      group == "line" &&
      all.length() > 1 &&
      all.all(p => p.edge is Some(_))
    let kept = []
    let mut first : Error? = None
    for pick in all {
      kept.push(self.follow_pick(pick, holds_places(settings, group))) catch {
        Stands(Lost(why), _) as e if alone => {
          gone.push(why)
          if first is None {
            first = Some(e)
          }
        }
        e => raise e
      }
    }
    if kept.is_empty() && first is Some(e) {
      raise e
    }
    picks[group] = kept
  }
  ({ ..settings, picks, }, gone)
}

///|
/// The settings with the picks that have no name named, where one can be.
fn World::name_new_picks(
  self : World,
  settings : @weld.Settings,
) -> @weld.Settings {
  let picks : Map[String, Array[@weld.Pick]] = Map([])
  for group, all in settings.picks {
    picks[group] = all.map(pick => {
      if pick.name is Some(_) {
        pick
      } else {
        self.follow_pick(pick, holds_places(settings, group)) catch {
          _ => pick
        }
      }
    })
  }
  { ..settings, picks, }
}
