// Frame members along arcs, and continuous members: one length of stock along a chain of lines and
// arcs. Ported from `crates/doc/src/frame_paths.rs`; the geometry is `frame`'s and `loft`'s. The
// original numbers such a body's faces in its kernel's order, which nothing here knows, so they have
// no names. A stored 3D arc whose radius or end disagrees with its other data isn't refused.

///|
/// The curves of one member, each with its id.
priv struct StockPath {
  ids : Array[String]
  pieces : Array[@frame.StockPiece]
}

///|
/// The id of the one member of a continuous frame.
const WHOLE_PATH : String = "$path"

///|
/// Whether a frame's members follow paths: one is continuous, or a line picked is an arc (`uses`).
fn Run::follows_paths(self : Run, f : Feature) -> Bool raise Failure {
  if is_on(f.fields, "continuous") {
    return true
  }
  let ids = f.names("lines")
  guard !ids.is_empty() && whole(field(f.fields, "path_sketch")) is Some(sketch) else {
    return false
  }
  let sk = self.sketch_for(f, sketch).sketch
  for id in ids {
    match sk.wires.search_by(w => w.id == id) {
      Some(i) => {
        let path = sk.wires[i].path() catch { e => raise wire_failure(e) }
        if path is Arc(..) {
          return true
        }
      }
      None =>
        if sk.curve_index(id) is Some(i) && sk.curves[i].kind is Arc(..) {
          return true
        }
    }
  }
  false
}

///|
/// Refuses the finishing options that paths don't have (`check_options`).
fn check_path_options(f : Feature) -> Unit raise Failure {
  let up = field(f.fields, "up")
  if !(up is (None | Some(String("Z")))) {
    raise Invalid(
      "not supported yet: curved or continuous members take world Z as up; use separate Frame Members for straight lines with another up axis",
    )
  }
  if !list_in(f.fields, "groups").is_empty() {
    raise Invalid(
      "not supported yet: curved or continuous members cannot be combined with groups; use separate Frame Members",
    )
  }
  if !corner_named(field(f.fields, "corner")).is_none() ||
    !list_in(f.fields, "corners").is_empty() ||
    is_on(f.fields, "fit_ends") ||
    is_on(f.fields, "coped") ||
    is_on(f.fields, "flip") ||
    field(f.fields, "gap") is Some(_) {
    raise Invalid(
      "not supported yet: curved or continuous frame members require corner None, no overrides, Fit Ends, Coped, Flip or gap",
    )
  }
  if is_on(f.fields, "continuous") && !list_in(f.fields, "pairs").is_empty() {
    raise Invalid(
      "not supported yet: a continuous member cannot include point pairs; select its sketch lines and arcs in path order",
    )
  }
}

///|
/// A refusal of a path with the curve it is about named.
fn StockPath::refused(self : StockPath, e : @frame.PathRefusal) -> Failure {
  let id = (i : Int32) => self.ids.get(i).unwrap_or("?")
  Invalid(
    match e {
      Connection(i) =>
        "continuous member: `\{id(i)}` is not connected end to end in path order; pick the curves in order along the path"
      Tangency(i) =>
        "continuous member: `\{id(i)}` is not tangent to the previous curve; draw a bend arc"
      Bend(i) =>
        "arc `\{id(i)}`: the bend radius is too small for the anchored profile"
      e => e.words()
    },
  )
}

///|
/// The exact line or arc of the sketch's curve `id`, as `f` sees it (`curve_piece`).
fn Run::stock_piece(
  self : Run,
  f : Feature,
  sketch : UInt64,
  ss : Solved,
  id : String,
) -> @frame.StockPiece raise Failure {
  let sk = ss.sketch
  if sk.wires.any(w => w.id == id) {
    guard self.read_curves(f, [(sketch, id)], Live) is [curve] else {
      raise Unknown("path curve `\{id}` in \{ss.name}")
    }
    let part = curve.part()
    if part.spans is [Arc(a~, center~, axis~, angle~) as span] {
      return @frame.StockPiece::arc(a, span.end(), center, axis, angle) catch {
        e => raise Invalid("arc `\{id}`: \{e.words()}")
      }
    }
    if space_line(curve) is Some((a, b)) {
      return @frame.StockPiece::line(a, b) catch {
        _ =>
          raise Invalid(
            "not supported yet: `\{id}` must be a straight line or an exact circular arc",
          )
      }
    }
    raise Invalid(
      "not supported yet: `\{id}` must be a straight line or an exact circular arc",
    )
  }
  guard sk.curve_index(id) is Some(i) else {
    raise Unknown("path curve `\{id}` in \{ss.name}")
  }
  guard @sketch.line_or_arc_seg(sk, i) is Some(segment) else {
    raise Invalid(
      "not supported yet: `\{id}` must be a straight line or an open circular arc",
    )
  }
  @frame.StockPiece::planar(ss.plane, segment) catch {
    e => raise Invalid("curve `\{id}`: \{e.words()}")
  }
}

///|
/// The paths of a frame's picked curves: one of each, or one along them all (`member_paths`).
fn Run::picked_paths(self : Run, f : Feature) -> Array[StockPath] raise Failure {
  guard whole(field(f.fields, "path_sketch")) is Some(sketch) else {
    raise Invalid("curved or continuous members need a path sketch")
  }
  let ss = self.sketch_for(f, sketch)
  let ids = f.names("lines")
  if ids.is_empty() {
    // only a continuous frame comes here without lines
    raise Invalid("a continuous member needs explicit `lines` in path order")
  }
  if ids.length() > @frame.MAX_MEMBERS {
    raise Invalid("at most \{@frame.MAX_MEMBERS} curves in one member feature")
  }
  let seen : Set[String] = Set([])
  let pieces = []
  for id in ids {
    if !insert_new(seen, id) {
      raise Invalid("curve `\{id}` is listed twice")
    }
    pieces.push(self.stock_piece(f, sketch, ss, id))
  }
  if !is_on(f.fields, "continuous") {
    return ids.mapi((k, id) => { ids: [id], pieces: [pieces[k]], })
  }
  let path : StockPath = { ids, pieces, }
  let pieces = @frame.orient_stock(pieces) catch { e => raise path.refused(e) }
  [{ ids, pieces, }]
}

///|
/// Every member's path, its pairs' too, and their ids.
fn Run::stock_paths(
  self : Run,
  f : Feature,
) -> (Array[StockPath], Array[String]) raise Failure {
  check_path_options(f)
  let paths = self.picked_paths(f)
  for pair in self.pair_members(f) {
    let piece = @frame.StockPiece::line(pair.a, pair.b) catch {
      e => raise Invalid("pair `\{pair.id}`: \{e.words()}")
    }
    paths.push({ ids: [pair.id], pieces: [piece], })
  }
  let ids = if is_on(f.fields, "continuous") {
    [WHOLE_PATH]
  } else {
    paths.map(p => p.ids[0])
  }
  distinct_members(ids)
  (paths, ids)
}

///|
fn distinct_members(ids : Array[String]) -> Unit raise Failure {
  let seen : Set[String] = Set([])
  if ids.length() > @frame.MAX_MEMBERS || !ids.all(id => insert_new(seen, id)) {
    raise Invalid(
      "at most \{@frame.MAX_MEMBERS} distinct members in one feature",
    )
  }
}

///|
/// The ids of a frame's members along paths, whether or not they can be built (`member_parts`).
fn Run::lines_of_paths(self : Run, f : Feature) -> Array[String] raise Failure {
  check_path_options(f)
  let paths = self.picked_paths(f)
  let ids = if is_on(f.fields, "continuous") {
    [WHOLE_PATH]
  } else {
    paths.map(p => p.ids[0])
  }
  for pair in list_in(f.fields, "pairs") {
    if pair is { "id": String(id), .. } {
      ids.push(id)
    }
  }
  distinct_members(ids)
  ids
}

///|
fn StockPath::is_straight(self : StockPath) -> Bool {
  self.pieces is [piece] && piece.line_length() is Some(_)
}

///|
/// Refuses a Rotate step of a member that isn't straight (`member_pivot`).
fn Run::straight_path(
  self : Run,
  f : Feature,
  line : String,
) -> Unit raise Failure {
  let (paths, ids) = self.stock_paths(f)
  self.frame_section(f, [self.member_group(f.fields)], Plain) |> ignore
  guard ids.search_by(id => id == line) is Some(k) else {
    raise Unknown("line `\{line}` of the member feature")
  }
  if !paths[k].is_straight() {
    raise Invalid("not supported yet: rotation on curved frame members")
  }
}

///|
/// A straight member's section plane at its start, turned by its own turn about the profile's centre
/// (`member_plane`).
fn straight_plane(
  a : @values.Vec3,
  b : @values.Vec3,
  section : PlacedSection,
  own : Double?,
) -> @values.Plane? {
  let (at, turn) = section.place
  guard @frame.UpAxis::named("Z") is Some(up) &&
    @frame.member_axes(b - a, turn, up) is Some((x, y)) else {
    return None
  }
  let origin = a - x.scale(at.x) - y.scale(at.y)
  guard own is Some(own) else { return @geom.plane_new(origin, x, y) }
  let centre = section.centre
  let pivot = origin + x.scale(centre.x) + y.scale(centre.y)
  let around = 2.0 * FRAME_TURN
  let rest = own % around
  let own = if rest < 0.0 { rest + around } else { rest }
  guard @frame.member_axes(b - a, turn + own, up) is Some((x, y)) else {
    return None
  }
  @geom.plane_new(pivot - x.scale(centre.x) - y.scale(centre.y), x, y)
}

///|
/// A member that follows a path, as built.
priv struct PathMember {
  feature : UInt64
  line : String
  body : String
  /// A straight one's section plane and length.
  straight : (@values.Plane, Double)?
  region : @values.Region2
  built : @brep.Brep
  pieces : Array[@frame.StockPiece]
  place : (@values.Vec2, Double)
}

///|
/// Half a turn.
const FRAME_TURN : Double = 3.141592653589793

///|
/// The bodies of a frame whose members follow paths (`evaluate`).
fn Run::frame_paths_built(self : Run, f : Feature) -> Unit raise Failure {
  let (paths, ids) = self.stock_paths(f)
  let group = self.member_group(f.fields)
  let section = self.frame_section(f, [group], Plain)
  self.frames[f.id] = ids
  if field(f.fields, "turns") is Some(Object(own)) {
    for k, id in ids {
      if own.contains(id) && !paths[k].is_straight() {
        raise Invalid(
          "not supported yet: rotation on curved frame members (`\{id}`)",
        )
      }
    }
  }
  guard section.regions is [region, ..] else {
    raise Invalid("the member profile has no area")
  }
  let (at, turn) = section.place
  let made = []
  let straight : Array[(@values.Plane, Double)?] = []
  for k, path in paths {
    let mut laid : (@values.Plane, Double)? = None
    let brep = if path.pieces is [piece] && piece.line_length() is Some(length) {
      let own = section.turns.get(ids[k])
      guard straight_plane(piece.a, piece.b, section, own) is Some(plane) else {
        raise Invalid("line `\{ids[k]}`: no plane square to it")
      }
      laid = Some((plane, length))
      prism_of(plane, whole_arcs(region).0, 0.0, length).brep
    } else {
      let plane = try {
        let plane = @frame.stock_section_plane(path.pieces[0], at, turn)
        @frame.check_bend_clearance(path.pieces, region, at, turn)
        plane
      } catch {
        e => raise path.refused(e)
      }
      let key = [
        "stock",
        f.id.to_string(),
        plane_key(plane),
        ..[region.outer, ..region.holes].map(l => l.segs.map(seg_key).join(",")),
        ..path.pieces.map(p => span_key(p.span)),
      ].join("|")
      guard self.keep(key, () => {
          let made = @loft.sweep_along(
            plane,
            region,
            path.pieces.map(p => p.span),
          ) catch {
            e => raise loft_failure(e, "a curved frame member:")
          }
          One(stock_shape(made.brep, no_names(made.brep)))
        })
        is One(shape) else {
        raise Invalid("two results under one key")
      }
      brep_of(shape)
    }
    straight.push(laid)
    made.push(stock_shape(brep, no_names(brep)))
  }
  let add = (k : Int32, body : String) => {
    self.add(f, body, made[k])
    self.frame_paths.push({
      feature: f.id,
      line: ids[k],
      body,
      straight: straight[k],
      region,
      built: brep_of(made[k]),
      pieces: paths[k].pieces,
      place: (at, turn),
    })
  }
  if !f.body_names.is_empty() {
    // A copy names its members by position.
    for k in 0..<made.length() {
      add(k, self.new_name(f, k))
    }
    return
  }
  let pinned : Map[String, String] = Map([])
  if field(f.fields, "names") is Some(Object(names)) {
    for line, name in names {
      if name is String(name) {
        pinned[line] = name
      }
    }
  }
  if is_on(f.fields, "continuous") &&
    paths[0].pieces.all(p => p.line_length() is Some(_)) {
    // A later frame lays such a member out as a plain one, and fits its ends to it.
    let laid = Some(self.frame_layout(f, [group], Plain)) catch { _ => None }
    if laid is Some(laid) {
      let built = Some(self.build_frame(f, laid, Plain, false, [], [])) catch {
        _ => None
      }
      if built is Some(built) {
        self.frame_builds[f.id] = [built]
      }
    }
  }
  let base = trimmed(group.body_name).unwrap_or(section.description)
  let names = self.member_names(ids, [], pinned, ids.map(_ => base))
  self.frame_names[f.id] = Map::from_array(ids.mapi((k, id) => (id, names[k])))
  for k in 0..<made.length() {
    add(k, names[k])
  }
}
