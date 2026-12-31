// A cable's body along a saved cable route, where the design places the parts that the route's anchors
// are on (`route.body`). Ported from `crates/doc/src/eval_cable_body.rs`.

///|
/// The most that a flat cable's face turns from one section of its body to the next, 10°.
const RIBBON_TURN : Double = 0.17453292519943295

///|
/// The most sections that a loft along a line takes.
const RIBBON_SECTIONS : Int32 = 50

///|
/// How often a bend is looked at along its length.
const RIBBON_LOOKS : Int32 = 8

///|
fn Run::cable_body_step(self : Run, f : Feature) -> Unit raise Failure {
  if f.component != 0 {
    raise Failure::Invalid(
      "a cable's body is made in the design itself, where its route's anchors are placed",
    )
  }
  let id = whole(f.fields.get("route"))
  let stored = list_in(self.document.root, "cable_routes")
    .iter()
    .find_first(r => r is Object(r) && id is Some(_) && whole(r.get("id")) == id)
  guard stored is Some(stored) else {
    raise Failure::Invalid("the cable route of this body was deleted")
  }
  let corner_radius = match field(f.fields, "corner_radius") {
    Some(Number(r, ..)) => Some(r)
    Some(_) => raise Failure::Invalid("damaged design: `corner_radius`")
    None => None
  }
  let route = @cables.CableRoute::of(stored) catch { e => raise unread(e) }
  let held = self.held_anchors(route)
  let way = () => route.way(held, corner_radius?) catch { e => raise unread(e) }
  // The shape of a cable of set lengths takes a while to find, and has no note.
  let ready = if route.lengths is None { Some(way()) } else { None }
  let places = held.map(h => {
    [Some(h.point), h.direction, h.normal]
    .map(v => v.map_or("", vec_key))
    .join(",")
  })
  let key = "cable|\{f.id}|\{stored.stringify()}|\{corner_radius.map_or("", bits)}|\{places.join("|")}"
  self.tool_step(f, key, () => {
    let way = match ready {
      Some(way) => way.0
      None => way().0
    }
    let solid = match way {
      Round(path~, diameter~) =>
        @loft.pipe_along(path, diameter) catch {
          e => raise loft_failure(e, "a cable:")
        }
      Flat(path~, lay~, ribbon~) => flat_cable(path, lay, ribbon)
    }
    let roles = solid.origins.map(origin => {
      match origin {
        StartCap => ["start"]
        EndCap => ["end"]
        Side(..) => ["side"]
      }
    })
    { brep: solid.brep, roles, prism: None, }
  })
  if ready is Some((_, Some(note))) {
    self.notes.push(note)
  }
}

///|
fn unread(e : @design.DesignError) -> Failure {
  match e {
    Invalid(why) => Failure::Invalid(why)
  }
}

///|
/// Where a route's anchors are now.
fn Run::held_anchors(
  self : Run,
  route : @cables.CableRoute,
) -> Array[@cables.Held] raise Failure {
  let document = self.document
  let unplaced = self.inactive_at(document.features.length())
  let links = @cables.Links::of(document.root)
  route.anchors.mapi((i, anchor) => {
    let broken = (why : String) => {
      Failure::Invalid("anchor \{i + 1} of cable route `\{route.name}` \{why}")
    }
    let mut world = Placement::identity()
    let mut component = 0UL
    for id in anchor.path {
      guard document.occurrences.iter().find_first(o => o.id == id) is Some(o) &&
        o.parent == component &&
        !unplaced.contains(id) else {
        raise broken("is not on its part any more; attach it again")
      }
      world = world.times(o.transform)
      component = o.component
    }
    if component != anchor.component {
      raise broken("is not on its part any more; attach it again")
    }
    let sources = links.sources(anchor.path)
    if sources.any(s => !s.is_known()) || sources != anchor.sources {
      raise broken(
        "is on a linked source that changed or could not be verified: update the link or attach it again",
      )
    }
    {
      point: world.point(anchor.point),
      direction: anchor.direction.map(d => world.vector(d)),
      normal: anchor.normal.map(d => world.vector(d)),
    }
  })
}

///|
/// The body of a flat cable: its rectangle along the path with its face as it lies. Where it
/// twists it is lofted through sections along the whole path, evenly spaced: a straight stretch
/// with few of them would bend towards the twist beside it.
fn flat_cable(
  path : Array[@geom.PathSpan],
  lay : @cables.Lay,
  ribbon : @cables.Ribbon,
) -> @loft.Solid raise Failure {
  let (w, t) = (ribbon.width / 2.0, ribbon.thickness / 2.0)
  let region = @values.Region2::{
    outer: @values.Loop2::polygon(
      [(-w, -t), (w, -t), (w, t), (-w, t)].map(c => @values.vec2(c.0, c.1)),
    ),
    holes: [],
  }
  let plane = (s : @cables.Station) => @values.Plane::{
    origin: s.point,
    x: s.width,
    y: s.normal,
  }
  if !lay.twisted() {
    guard lay.station(0, 0.0) is Some(first) else {
      raise Failure::Invalid("the cable has no length")
    }
    return @loft.sweep_along(plane(first), region, path) catch {
      e => raise loft_failure(e, "a cable:")
    }
  }
  // The loft asks no such thing of its sections.
  for i, span in path {
    guard span is Arc(center~, ..) else { continue }
    for k in 0..<=RIBBON_LOOKS {
      guard lay.station(i, k.to_double() / RIBBON_LOOKS.to_double()) is Some(s) else {
        raise Failure::Invalid("the flat cable's sections can't be placed")
      }
      let inward = center - s.point
      let reach = w * s.width.dot(inward).abs() + t * s.normal.dot(inward).abs()
      if !(reach < inward.dot(inward)) {
        raise Failure::Invalid(
          "the flat cable reaches past the centre of a bend: make that bend wider, or hold the cable flat on it",
        )
      }
    }
  }
  let length = lay.length()
  let mut spacing = length / (RIBBON_SECTIONS - 10).to_double()
  let mut stations : Array[@cables.Station] = []
  while true {
    guard lay.stations(RIBBON_TURN, spacing) is Some(found) else {
      raise Failure::Invalid("the flat cable's sections can't be placed")
    }
    stations = found
    if stations.length() <= RIBBON_SECTIONS || spacing >= length {
      break
    }
    spacing *= 1.25
  }
  if stations.length() > RIBBON_SECTIONS {
    raise Failure::Invalid(
      "the flat cable twists through more than \{RIBBON_SECTIONS} sections (\{stations.length()}): hold its face at fewer anchors, or with less twist between them",
    )
  }
  @loft.loft_along_centerline(
    stations.map(s => @loft.Profile::new(plane(s), region)),
    path,
  ) catch {
    e => raise loft_failure(e, "a cable:")
  }
}
