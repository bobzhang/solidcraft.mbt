// Path flanges: `add_path_flange` and `far_edge` of `crates/doc/src/sheet_surface_features.rs`.

///|
/// The most lines a path flange's path may have (each one flange and its bend).
pub const MAX_PATH_LINES : Int32 = 64

///|
/// The far edge of the flange whose bend is joint `j`: its panel's straight edge farthest from the
/// bend, run with the panel's material on its left; where a further bend starts.
fn Sheet::far_edge(self : Sheet, j : Int32) -> FreeEdge raise SheetError {
  guard self.joints.get(j) is Some(joint) else {
    raise Refused("the flange has no bend")
  }
  let on = joint.b
  // How far into the flange's material from its bend: it lies right of its anchor.
  let into = (q : @values.Vec2) => (q - on.origin).cross2(on.dir)
  let mut best = None
  for s in at(self.panels, on.panel).region.outer.segs {
    if s is Line(a~, b~) {
      let depth = fmin(into(a), into(b))
      if !(best is Some((d, _)) && d > depth) {
        best = Some((depth, (a, b)))
      }
    }
  }
  guard best is Some((_, (a, b))) else {
    raise Refused("the flange has no far edge to bend again")
  }
  { panel: on.panel, a, b, far_face: false, }
}

///|
/// A chain of edge flanges on the free edge at `pick` following `path`, an open chain of points
/// drawn on a plane across the edge, from the end nearer the edge. Each line is one flange, its
/// length the flange's height to the outer face from the virtual sharp, and each corner one bend:
/// the first line's angle to the sheet makes the first bend, the turn between two lines the next,
/// which way it turns which way it bends. `curves` are the names of the path's lines, which the
/// panels past the first are named by.
pub fn Sheet::path_flange(
  self : Sheet,
  pick : @values.Vec3,
  path : Array[@values.Vec3],
  curves : Array[String],
  radius : Double,
  feature~ : String,
) -> Made raise SheetError {
  self.refuse_wound()
  guard !self.unfolded else {
    raise Refused("refold the sheet before adding flanges")
  }
  if path.length() < 2 || path.length() > MAX_PATH_LINES + 1 {
    raise Refused("a path flange's path must have 1…\{MAX_PATH_LINES} lines")
  }
  guard path.all(p => p.x.is_finite() && p.y.is_finite() && p.z.is_finite()) else {
    raise Refused("the path flange's path is not finite")
  }
  let sheet = self.copy()
  guard sheet.free_edge_at(pick) is Some(picked) else {
    raise Refused("pick an edge of the sheet's top or bottom face")
  }
  // The path says which way each bend turns, whichever face was picked.
  let edge = { ..picked, far_face: false, }
  let d = way2(edge.a, edge.b)
  let place = at(sheet.places(), edge.panel)
  // The edge's frame: along it, out of the sheet past it, and up from its top.
  let origin = placed(place, edge.a, 0.0)
  let along = placed_way(place, d)
  let out = placed_way(place, v2(d.y, -d.x))
  let up = -place.z
  let off = (p : @values.Vec3) => {
    let q = p - origin
    (q - along.scale(q.dot(along))).len()
  }
  let path = if off(path[path.length() - 1]) < off(path[0]) {
    path.rev()
  } else {
    path
  }
  // Each line's length and its heading in the plane across the edge.
  let lines : Array[(Double, Double)] = []
  for k in 1..<path.length() {
    let v = path[k] - path[k - 1]
    let len = v.len()
    if !(len > 1.0e-6) {
      raise Refused("line \{k} of the path flange's path has no length")
    }
    if v.dot(along).abs() > len * 1.0e-4 {
      raise Refused(
        "draw the path flange's path on a plane across the edge (square to it)",
      )
    }
    let heading = @det.atan2(v.dot(up), v.dot(out))
    // A line straight on from the one before lengthens it.
    if lines.last() is Some((l, h)) && (heading - h).abs() < 1.0e-9 {
      lines[lines.length() - 1] = (l + len, h)
    } else {
      lines.push((len, heading))
    }
  }
  // Each bend's turn: up from the surface is positive.
  let turns = []
  let mut last = 0.0
  for k, line in lines {
    let (len, heading) = line
    let mut turn = heading - last
    while turn > PI {
      turn -= 2.0 * PI
    }
    while turn <= -PI {
      turn += 2.0 * PI
    }
    if !(turn.abs() > 1.0e-6 && turn.abs() < PI - 1.0e-6) {
      let what = if k == 0 { "the sheet" } else { "the line before it" }
      raise Refused(
        "line \{k + 1} of the path flange's path runs straight on from \{what} or back over it: each line must turn",
      )
    }
    turns.push((len, turn))
    last = heading
  }
  let mut next = edge
  for k, line in turns {
    let (height, turn) = line
    let named = (e : SheetError) => {
      match e {
        Refused(m) => SheetError::Refused("line \{k + 1}: \{m}")
        e => e
      }
    }
    let want : Asked = {
      height,
      angle: turn.abs(),
      radius,
      position: Inside,
      from: Outer,
      flip: turn < 0.0,
      offset: 0.0,
      setback: (0.0, 0.0),
      extension: (0.0, 0.0),
    }
    let rim = if k == 0 {
      self.rim_name(edge)
    } else {
      curves.get(k).map_or("", id => ":" + id)
    }
    let (j, square) = sheet.flange_on(next, want, (feature + ":", rim)) catch {
      e => raise named(e)
    }
    ignore(sheet.close_corners(j)) catch {
      e => raise named(e)
    }
    if square is Some(s) {
      sheet.slant_open_sides(s) catch {
        e => raise named(e)
      }
    }
    if k + 1 < turns.length() {
      next = sheet.far_edge(j) catch { e => raise named(e) }
    }
  }
  sheet.built_whole(feature, [])
}
