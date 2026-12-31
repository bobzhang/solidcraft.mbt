// Make, list, change and delete a design's cable routes. Ported from
// `crates/engine/src/cmd/routes.rs`. Anchors are counted from 1 in what is said about them.

///|
/// An anchor as it is given: its point and directions are the world's, where the part is now.
pub(all) struct NewAnchor {
  on : Where
  point : @values.Vec3
  radius : Double?
  round : Bool
  direction : @values.Vec3?
  slides : Bool
  normal : @values.Vec3?
}

///|
/// The lengths of a new cable: from each anchor to the next, or of the whole cable, which is shared
/// out over them.
pub(all) enum CableLength {
  Spans(Array[Double])
  Cut(Double)
}

///|
/// A length above 0, within what a design holds.
fn size(v : Double, what : String) -> Double raise @timeline.Refused {
  if !(v > 0.0 && v < 1.0e7) {
    refuse("\{what} must be above 0, in mm (smaller than 1e7)")
  }
  v
}

///|
/// The bend radius each anchor allows, and the corners that the cable goes round.
priv struct Bends {
  radii : Array[Double?]
  corners : Array[(Int32, Double)]
}

///|
/// `anchors` are their radii and whether they are rounded. `radius` is for those without one: a
/// saved route's corners need their own, so that a check and the view agree.
fn Bends::of(
  anchors : Array[(Double?, Bool)],
  route? : String,
  radius? : Double,
) -> Bends raise @timeline.Refused {
  let count = anchors.length()
  let prefix = route.map_or("", name => "route `\{name}` ")
  if count < 2 || count > @cables.MAX_ANCHORS {
    refuse(
      if route is Some(name) {
        "route `\{name}` lists 2…\{@cables.MAX_ANCHORS} anchors along it"
      } else {
        "a route has 2…\{@cables.MAX_ANCHORS} anchors along it"
      },
    )
  }
  let radii = []
  let corners = []
  for i, anchor in anchors {
    let own = match anchor.0 {
      Some(r) => Some(size(r, "\{prefix}anchor \{i + 1}'s radius"))
      None => None
    }
    let either = if own is None { radius } else { own }
    if anchor.1 {
      if i == 0 || i + 1 == count {
        refuse(
          "\{prefix}anchor \{i + 1} is an end of the route: only a corner between two spans can be rounded",
        )
      }
      guard (if route is Some(_) { own } else { either }) is Some(r) else {
        refuse(
          "\{prefix}anchor \{i + 1} is to be rounded without a bend radius: give the anchor one",
        )
      }
      corners.push((i, r))
    }
    radii.push(either)
  }
  { radii, corners, }
}

///|
fn Bends::saved(
  route : @cables.CableRoute,
  radius? : Double,
) -> Bends raise @timeline.Refused {
  Bends::of(
    route.anchors.map(a => (a.radius, a.round)),
    route=route.name,
    radius?,
  )
}

///|
/// What the anchors and the lengths must be together: only a corner slides, and a cable with
/// lengths goes through every anchor.
fn check_shape(
  anchors : Array[(Bool, Bool)],
  has_lengths : Bool,
) -> Unit raise @timeline.Refused {
  let last = anchors.length() - 1
  for i, a in anchors {
    if a.1 && (i == 0 || i == last) {
      refuse(
        "anchor \{i + 1} is an end of the route: the cable slides only through a corner",
      )
    }
  }
  for i, a in anchors {
    if has_lengths && a.0 {
      refuse(
        "anchor \{i + 1} is rounded: a route with lengths passes through every anchor, so leave the rounding or the lengths out",
      )
    }
  }
}

///|
fn round_and_slides(
  anchors : Array[@cables.RouteAnchor],
) -> Array[(Bool, Bool)] {
  anchors.map(a => (a.round, a.slides))
}

///|
fn @cables.Ribbon::check(self : @cables.Ribbon) -> Unit raise @timeline.Refused {
  let ok = (v : Double) => v > 0.0 && v < 1.0e6
  if !(ok(self.width) && ok(self.thickness)) {
    refuse("a flat cable's width and thickness must be above 0, in mm")
  }
  if self.width < self.thickness {
    refuse("a flat cable's width is across its face: at least its thickness")
  }
}

///|
/// A flat cable has its own size and no lengths yet, and only it has a face for a normal to hold.
fn check_section(
  ribbon : @cables.Ribbon?,
  od : Double?,
  has_lengths : Bool,
  normals : Bool,
) -> Unit raise @timeline.Refused {
  if ribbon is None {
    if normals {
      refuse(
        "an anchor's normal holds a flat cable's face: give the route a width and a thickness",
      )
    }
    return
  }
  if od is Some(_) {
    refuse(
      "a flat cable's size is its width and thickness: leave the diameter out",
    )
  }
  if has_lengths {
    refuse(
      "a flat cable of set lengths is not solved yet: it is laid along its anchors, so leave the lengths out",
    )
  }
}

///|
/// The anchor as the design keeps it.
fn Places::anchor(
  self : Places,
  given : NewAnchor,
) -> @cables.RouteAnchor raise @timeline.Refused {
  if !given.point.is_finite() {
    refuse("an anchor's point must be three numbers")
  }
  let path = self.path(given.on)
  guard self.along(path) is Some((component, world)) else {
    refuse("that placement is gone")
  }
  guard world.inverse() is Some(inverse) &&
    inverse.point(given.point) is point &&
    point.is_finite() else {
    refuse("the point can't be given in the part's own coordinates")
  }
  let turned = (d : @values.Vec3?, what : String) => {
    match d {
      None => None
      Some(d) =>
        match @cables.unit_way(inverse.vector(d)) {
          None =>
            refuse("an anchor's \{what} must be three numbers of some length")
          unit => unit
        }
    }
  }
  let sources = self.links.sources(path)
  if sources.iter().find_first(s => !s.is_known()) is Some(s) {
    refuse(
      "cannot verify the anchor's linked source and exact imported bodies (component \{s.link}): attach it to a local part, or update the link first",
    )
  }
  {
    path,
    component,
    point,
    radius: given.radius,
    round: given.round,
    direction: turned(given.direction, "direction"),
    slides: given.slides,
    normal: turned(given.normal, "normal"),
    sources,
  }
}

///|
/// Every tied run of spans must reach: length moves through anchors that slide.
fn check_reach(
  anchors : Array[@cables.RouteAnchor],
  lengths : Array[Double],
  points : Array[@values.Vec3],
) -> Unit raise @timeline.Refused {
  let mut first = 0
  let mut held = 0.0
  let mut apart = 0.0
  for last in 0..<lengths.length() {
    held += lengths[last]
    apart += (points[last + 1] - points[last]).len()
    if last + 1 < lengths.length() && anchors[last + 1].slides {
      continue
    }
    if held + 1.0e-9 * most(apart, 1.0) < apart {
      refuse(
        if first == last {
          "span \{first + 1} holds \{held} mm, shorter than its anchors are apart as shown (\{apart} mm)"
        } else {
          "spans \{first + 1} to \{last + 1} hold \{held} mm, shorter than their anchors are apart as shown (\{apart} mm)"
        },
      )
    }
    first = last + 1
    held = 0.0
    apart = 0.0
  }
}

///|
/// The lengths to keep of those given.
fn Places::lengths(
  self : Places,
  anchors : Array[@cables.RouteAnchor],
  given : CableLength,
) -> Array[Double] raise @timeline.Refused {
  match given {
    Spans(lengths) => {
      if lengths.length() + 1 != anchors.length() {
        refuse(
          "there must be one length for each span: \{anchors.length() - 1} for \{anchors.length()} anchors",
        )
      }
      for i, l in lengths {
        if !(l >= 0.0 && l < 1.0e7) {
          refuse(
            "span \{i + 1}'s length must be a number of mm, 0 or more (smaller than 1e7)",
          )
        }
      }
      check_reach(anchors, lengths, self.points(anchors))
      lengths
    }
    Cut(cut) => {
      let cut = size(cut, "the cable's length")
      let points = self.points(anchors)
      guard @cables.lengths_for_cut(points, cut) is Some(lengths) else {
        let mut reach = 0.0
        for i in 1..<points.length() {
          reach += (points[i] - points[i - 1]).len()
        }
        refuse(
          "a cable of \{cut} mm is shorter than the anchors are apart as shown (\{reach} mm)",
        )
      }
      lengths
    }
  }
}

///|
fn free_name(routes : Array[@cables.CableRoute]) -> String {
  let mut n = 1
  while routes.any(r => r.name == "Route\{n}") {
    n += 1
  }
  "Route\{n}"
}

///|
/// Save a cable route through 2 to 64 anchors. `od` is a round cable's diameter; a flat one is a
/// `ribbon` instead, held at the anchors that have a normal and at each rounded corner.
pub fn create(
  model : @build.Model,
  anchors : Array[NewAnchor],
  name? : String,
  od? : Double,
  length? : CableLength,
  ribbon? : @cables.Ribbon,
) -> @cables.CableRoute raise @timeline.Refused {
  let design = model.design
  let routes = cable_routes(design)
  let _ = Bends::of(anchors.map(a => (a.radius, a.round)))
  if od is Some(od) {
    let _ = size(od, "the cable's diameter")
  }
  let places = Places::of(model)
  let normals = anchors.any(a => a.normal is Some(_))
  let anchors = anchors.map(a => places.anchor(a))
  if ribbon is Some(r) {
    r.check()
  }
  check_section(ribbon, od, length is Some(_), normals)
  let lengths = match length {
    Some(given) => Some(places.lengths(anchors, given))
    None => None
  }
  check_shape(round_and_slides(anchors), lengths is Some(_))
  let route = @cables.CableRoute::{
    id: 0,
    name: match name {
      Some(name) if !name.trim().is_empty() => name
      _ => free_name(routes)
    },
    anchors,
    od,
    lengths,
    ribbon,
    accepted: None,
  }
  let id = design.add_cable_route(route.json()) catch {
    e => refuse(@timeline.said(e))
  }
  { ..route, id, }
}

///|
/// The id of the route that an id or a name means.
pub fn find(
  design : @design.Design,
  key : String,
) -> UInt64 raise @timeline.Refused {
  let ids = cable_routes(design).filter_map(r => {
    if r.id.to_string() == key || r.name == key {
      Some(r.id)
    } else {
      None
    }
  })
  match only("route", key, ids) {
    Some(id) => id
    None => refuse("no route `\{key}`")
  }
}

///|
/// A route and where it is in the design's list.
fn route_at(
  design : @design.Design,
  id : UInt64,
) -> (Int32, @cables.CableRoute) raise @timeline.Refused {
  for i, json in stored(design) {
    if json is Object(fields) && whole(fields.get("id")) == Some(id) {
      return (i, read(() => @cables.CableRoute::of(json)))
    }
  }
  refuse("no route `\{id}`")
}

///|
/// Put a route in place of what the design has there.
fn put(
  model : @build.Model,
  at : Int32,
  route : @cables.CableRoute,
) -> Unit raise @timeline.Refused {
  let list = stored(model.design).copy()
  let old = if list[at] is Object(old) { old } else { Map([]) }
  list[at] = Json::object(route.json(old~))
  write(model, list)
}

///|
/// Write the routes. The bodies that follow one are made again.
fn write(
  model : @build.Model,
  list : Array[Json],
) -> Unit raise @timeline.Refused {
  read(() => {
    model.design.set_cable_routes(list)
    if model.features().any(f => f.kind == "cable_body") {
      model.update()
    }
  })
}

///|
/// Change a route; what isn't given stays. `None` takes the diameter, the lengths or the flat
/// cable's size off. New anchors or lengths end what was accepted.
pub fn edit(
  model : @build.Model,
  id : UInt64,
  anchors? : Array[NewAnchor],
  name? : String,
  od? : Double?,
  length? : CableLength?,
  ribbon? : @cables.Ribbon?,
) -> @cables.CableRoute raise @timeline.Refused {
  let design = model.design
  let (at, old) = route_at(design, id)
  if od is Some(Some(od)) {
    let _ = size(od, "the cable's diameter")
  }
  if ribbon is Some(Some(r)) {
    r.check()
  }
  if anchors is Some(given) {
    let _ = Bends::of(given.map(a => (a.radius, a.round)))
  }
  let normals = anchors is Some(given) && given.any(a => a.normal is Some(_))
  let again = anchors is Some(_) || length is Some(_)
  let places = if again { Some(Places::of(model)) } else { None }
  let now = match (anchors, places) {
    (Some(given), Some(places)) => given.map(a => places.anchor(a))
    _ => old.anchors
  }
  let lengths = match (length, old.lengths, places) {
    (Some(None), _, _) => None
    (Some(Some(given)), _, Some(places)) => Some(places.lengths(now, given))
    (None, Some(kept), _) if kept.length() + 1 != now.length() =>
      refuse(
        "the route holds one length for each span: give lengths for the new anchors, or take them off",
      )
    (None, Some(kept), Some(places)) => {
      check_reach(now, kept, places.points(now))
      Some(kept)
    }
    // A name or a diameter may change while a motion has taken the cable past its reach.
    (_, kept, _) => kept
  }
  check_shape(round_and_slides(now), lengths is Some(_))
  let route = @cables.CableRoute::{
    id,
    name: match name {
      Some(name) if !name.trim().is_empty() => name
      _ => old.name
    },
    anchors: now,
    od: od.unwrap_or(old.od),
    lengths,
    ribbon: ribbon.unwrap_or(old.ribbon),
    accepted: if again {
      None
    } else {
      old.accepted
    },
  }
  check_section(route.ribbon, route.od, lengths is Some(_), normals)
  // One that changes nothing leaves no step to undo.
  if route != old {
    put(model, at, route)
  }
  route
}

///|
/// Delete a route. A body that follows it stays in the timeline and says that its route is gone.
pub fn delete(
  model : @build.Model,
  id : UInt64,
) -> Unit raise @timeline.Refused {
  let (at, _) = route_at(model.design, id)
  let list = stored(model.design).copy()
  let _ = list.remove(at)
  write(model, list)
}

///|
/// An anchor where its part is now, in the world.
pub struct Seen {
  /// The name of the occurrence it is on, `root` for the design.
  on : String
  at : @values.Vec3
  direction : @values.Vec3?
  /// Only a flat cable's: a round one that was flat keeps them unseen.
  normal : @values.Vec3?
}

///|
/// The routes, each with where its anchors are now or why they are broken.
pub fn listed(
  model : @build.Model,
) -> Array[(@cables.CableRoute, Array[Result[Seen, Broken]])] raise @timeline.Refused {
  let routes = cable_routes(model.design)
  if routes.is_empty() {
    return []
  }
  let places = Places::of(model)
  routes.map(route => {
    let _ = Bends::of(route.anchors.map(_ => (None, false)), route=route.name)
    let seen = route.anchors.map(anchor => {
      places
      .point(anchor)
      .map(at => {
        let turned = (d : @values.Vec3?) => {
          match (d, places.along(anchor.path)) {
            (Some(d), Some((_, world))) => Some(world.vector(d))
            _ => None
          }
        }
        Seen::{
          on: match anchor.path.last() {
            None => "root"
            Some(id) => places.part(id).map_or("", p => p.name)
          },
          at,
          direction: turned(anchor.direction),
          normal: if route.ribbon is Some(_) {
            turned(anchor.normal)
          } else {
            None
          },
        }
      })
    })
    (route, seen)
  })
}

///|
/// The routes to draw: the id and name of each with its line where the parts are now, round at the
/// corners it goes round. One with a broken anchor is left out.
pub fn drawn(
  model : @build.Model,
) -> Array[(UInt64, String, Array[@values.Vec3])] raise @timeline.Refused {
  let routes = cable_routes(model.design)
  if routes.is_empty() {
    return []
  }
  let places = Places::of(model)
  let out = []
  for route in routes {
    let bends = Bends::saved(route) catch { _ => continue }
    let points = places.points(route.anchors) catch { _ => continue }
    let line = if bends.corners.is_empty() {
      points
    } else {
      @cables.centreline(points, bends.corners, 16).unwrap_or(points)
    }
    out.push((route.id, route.name, line))
  }
  out
}

///|
/// An anchor's point and direction in the world.
fn Places::held(
  self : Places,
  route : @cables.CableRoute,
) -> Array[@cables.Held] raise @timeline.Refused {
  route.anchors.mapi((i, anchor) => {
    match self.frame(anchor) {
      Ok(world) =>
        {
          point: world.point(anchor.point),
          direction: anchor.direction.map(d => world.vector(d)),
          normal: anchor.normal.map(d => world.vector(d)),
        }
      Err(Source) =>
        refuse(
          "anchor \{i + 1} of cable route `\{route.name}` is on a linked source that changed or could not be verified: update the link or attach it again",
        )
      Err(_) =>
        refuse(
          "anchor \{i + 1} of cable route `\{route.name}` is not on its part any more; attach it again",
        )
    }
  })
}

///|
/// Keep the shape that the cable takes where the parts are now as the way it is installed: a cable
/// that could lie to either side stays on this one.
pub fn accept(
  model : @build.Model,
  id : UInt64,
) -> @cables.CableRoute raise @timeline.Refused {
  let (at, route) = route_at(model.design, id)
  guard route.lengths is Some(lengths) else {
    refuse(
      "cable route `\{route.name}` holds no lengths: there is no cable shape to accept",
    )
  }
  let placed = Places::of(model).held(route)
  let solved = read(() => route.solved(placed, lengths))
  let accepted = @cables.Accepted::{
    spans: solved.spans.map(s => (s.length, s.points)),
    anchors: placed.map(p => p.point),
    directions: placed.map(p => p.direction),
  }
  let out = { ..route, accepted: Some(accepted), }
  if out != route {
    put(model, at, out)
  }
  out
}
