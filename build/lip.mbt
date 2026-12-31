// Lips and grooves round the rim of a shelled body, and rests. Ported from `plastic_eval` of
// `crates/doc/src/eval_more.rs`, `crates/feature-plastic/src/lip.rs` and `offset_profile` of
// `crates/feature-sheet-metal/src/flat/contour.rs`. The original builds a lip on the body's own
// record; here it is the union with the prism over the band, which has the same faces.

///|
fn band_refused(why : String) -> Failure {
  Invalid("the operation failed: raising a band: \{why}")
}

///|
/// A piece of the rim, and the edge of the body it runs along.
priv struct RimPiece {
  seg : @values.Seg2
  edge : Int32
}

///|
fn rim_loop(pieces : Array[RimPiece]) -> @values.Loop2 {
  { segs: pieces.map(p => p.seg), }
}

///|
/// The pieces run the other way round.
fn rim_reversed(pieces : Array[RimPiece]) -> Array[RimPiece] {
  let out = []
  for k = pieces.length() - 1; k >= 0; k = k - 1 {
    let seg : @values.Seg2 = match pieces[k].seg {
      Line(a~, b~) => Line(a=b, b=a)
      Arc(center~, radius~, start~, sweep~) =>
        Arc(center~, radius~, start=start + sweep, sweep=-sweep)
      Cubic(p0~, p1~, p2~, p3~) => Cubic(p0=p3, p1=p2, p2=p1, p3=p0)
      Conic(a~, apex~, b~, w~) => Conic(a=b, apex~, b=a, w~)
      Bezier(points) => Bezier(points.rev())
    }
    out.push({ ..pieces[k], seg, })
  }
  out
}

///|
fn Run::lip_step(self : Run, f : Feature) -> Unit raise Failure {
  let groove = is_on(f.fields, "groove")
  let outside = is_on(f.fields, "outside")
  let at = vector_in(f.fields, "face")
  if !at.is_finite() {
    raise Invalid("the position is out of range")
  }
  let owner = match field(f.fields, "body") {
    Some(String(body)) => Some(body)
    _ => None
  }
  let gone = "the plastic feature's placement is no longer on its body face"
  let unnamed = f.names("face_names").get(0).unwrap_or("") == ""
  let picked = self.picked_faces(f, "Lip", owner, [at], f.names("face_names")) catch {
    Invalid(why) if unnamed && why.has_prefix("Lip: no face of ") =>
      raise Invalid(gone)
    e => raise e
  }
  let i = picked.body
  let target = self.bodies[i].name
  guard self.bodies[i].shape.brep is Some(brep) else {
    raise NotCovered("`\{target}`, which this step works on,")
  }
  if self.world(self.bodies[i]) !=
    self.document.component_transform(f.component) {
    raise NotCovered("a lip on a body of another component")
  }
  // A named face is found wherever it is now; a mere point has to be on the body.
  if unnamed {
    let near = fmax(exact_size(brep) * 1.0e-5, 1.0e-4)
    if !face_distances(brep, at).any(d => d <= near) {
      raise Invalid(gone)
    }
  }
  let face = picked.faces[0]
  guard flat_side(brep.faces[face].surface) is Some((point, _)) &&
    BoneBody::of(brep).outward[face] is Some(normal) else {
    raise Invalid("pick the planar rim face")
  }
  let what = if groove { "groove" } else { "lip" }
  let w = plastic_size(what, "width", self.length_of(f, "width"))
  let h = plastic_size(what, "height", self.length_of(f, "height"))
  let gap = if field(f.fields, "gap") is Some(_) {
    self.length_of(f, "gap")
  } else if groove {
    self.document.plastic_values(target).map_or(0.0, r => r.clearance)
  } else {
    0.0
  }
  if !(gap >= 0.0) {
    raise Invalid("the groove's gap must not be negative")
  }
  let at = at - normal.scale((at - point).dot(normal))
  guard @geom.plane_from_normal(at, normal) is Some(plane) else {
    raise Invalid("rim plane")
  }
  let size = exact_size(brep)
  let loops = rim_pieces(brep, face, plane)
  check_rim(brep, plane, loops, fmax(4.0e-3 * size, 1.0e-3))
  if !groove && brep.shells.length() != 1 {
    raise band_refused("a body in one piece")
  }
  guard loops is [outer, inner] else {
    raise band_refused("the face must have an outer and one inner loop (a rim)")
  }
  // The face lies on the left of its edges.
  let outer = if rim_loop(outer).is_ccw() { outer } else { rim_reversed(outer) }
  let inner = if rim_loop(inner).is_ccw() { rim_reversed(inner) } else { inner }
  let (along, other) = if outside { (outer, inner) } else { (inner, outer) }
  let width = if groove { w + gap } else { w }
  let within = if groove {
    fmax(size * 1.0e-5, 1.0e-7)
  } else {
    fmax(size * 1.0e-7, 1.0e-9) * 100.0
  }
  let far = moved_rim(along, width, within)
  let crosses = crosses_itself(rim_loop(far), within)
  if groove {
    if crosses {
      raise NotCovered("a groove whose far edge crosses itself")
    }
    let band = rim_band(along, far, outside)
    let tool = part_prism("groove", plane, band.0, -(h + gap), 0.0, 0.0)
    let shape = self.bodies[i].shape
    self.apply(
      f,
      "groove|\{f.id}|\{shape.revision}|\{face}|\{outside}|\{bits(width)}|\{bits(h + gap)}",
      [tool],
      "cut",
      [target],
    )
    return
  }
  if crosses {
    raise band_refused(
      "the band's far edge crosses itself where the face is narrower than twice the band",
    )
  }
  match loops_lie(rim_loop(far), rim_loop(other), within) {
    Same =>
      raise band_refused(
        "the band is as wide as the rim, so no face is left beside it",
      )
    Crossing =>
      raise band_refused(
        "the band's far edge crosses the rim's other edge in part, so the face left beside it has no single side",
      )
    Apart => ()
  }
  let shape = self.bodies[i].shape
  let shape = self.one(
    "lip|\{f.id}|\{shape.revision}|\{face}|\{outside}|\{bits(w)}|\{bits(h)}\{self.naming_key(target)}",
    () => {
      let (region, edges) = rim_band(along, far, outside)
      let tool = @extrude.extrude_region(plane, region, 0.0, h) catch {
        e => raise extrude_failure(e)
      }
      guard boolean_brep(brep, tool.brep, Join) is Some((made, origins)) else {
        raise Failure::Kernel("raising a band left nothing")
      }
      // Each wall is made along the rim's edge below it, the top from the rim. What is left
      // of the underside, where the band reaches past the rim, is the rim's too.
      let first = region.outer.segs.length()
      let origins = origins.map(from => {
        let out = []
        for o in from {
          if o.0 == 0 {
            out.push(o)
            continue
          }
          match tool.origins[o.1] {
            StartCap => out.push((0, face))
            EndCap => out.push((2, face))
            Side(loop_~, segments~) =>
              for s in segments {
                let at = if (loop_ == 0) == outside { 1 } else { 3 }
                out.push((at, edges[if loop_ == 0 { s } else { first + s }]))
              }
          }
        }
        out
      })
      let named = (name : String, verified : Bool) => {
        name,
        synonyms: [],
        aliases: [],
        verified,
        level: false,
      }
      // Two walls are made along each edge: each is told by the face it stands on, the wall
      // below the edge or the rim.
      let walls = edge_names(brep, shape.faces).mapi((e, name) => {
        let below = brep.edges[e].uses
          .iter()
          .find_first(u => u.face != face)
          .map_or("", u => shape.faces[u.face].name)
        named("F\{f.id}:blend(\{name})#[\{below}]", true)
      })
      let far_walls = edge_names(brep, shape.faces).map(name => {
        named("F\{f.id}:blend(\{name})#[\{shape.faces[face].name}]", true)
      })
      let inner = shape.faces.map(n => {
        named("F\{f.id}:inner(\{n.name})", n.verified)
      })
      let names = derived_names(
        origins,
        [shape.faces, walls, inner, far_walls],
        adjacent_faces(made),
        () => face_middles(made),
        self.document.format >= 29,
        f.id,
      )
      Shape::new(Some(made), self.names_in(target, names))
    },
  )
  self.change(i, shape)
}

///|
/// The loops of a flat face as pieces on a plane, the largest first.
fn rim_pieces(
  brep : @brep.Brep,
  face : Int32,
  plane : @values.Plane,
) -> Array[Array[RimPiece]] raise Failure {
  let loops = []
  for l in brep.faces[face].loops {
    guard l is Edges(edges=uses) else { continue }
    for u in uses {
      let kind = match brep.edges[u.edge].curve {
        Line(..) | Circle(..) => continue
        Ellipse(..) => "an ellipse"
        Polyline(..) => "a polyline"
        Spline(..) | RationalSpline(..) => "a spline"
        _ => "a curve where two surfaces meet"
      }
      raise band_refused(
        "not supported yet: a rim edge that is \{kind}; a lip follows only lines and arcs",
      )
    }
    guard FlatHole::of(brep, uses.map(u => u.edge)) is Some(ring) else {
      raise NotCovered("a rim with an edge like this")
    }
    let segs = ring.region_loop(brep, plane).segs
    guard segs.length() == ring.edges.length() else {
      raise NotCovered("a rim with an edge like this")
    }
    loops.push(
      segs.mapi((k, seg) => ({ seg, edge: ring.edges[k].0, } : RimPiece)),
    )
  }
  loops.sort_by((a, b) => {
    rim_loop(b).signed_area().abs().compare(rim_loop(a).signed_area().abs())
  })
  loops
}

///|
/// Refuses a face that is no rim round one opening.
fn check_rim(
  brep : @brep.Brep,
  plane : @values.Plane,
  loops : Array[Array[RimPiece]],
  eps : Double,
) -> Unit raise Failure {
  let openings = []
  for k, pieces in loops {
    let curves = pieces.map(p => {
      match p.seg {
        Line(a~, b~) =>
          @profile.BoundaryCurve::Line(plane.to_world(a), plane.to_world(b))
        Arc(center~, radius~, start~, sweep~) =>
          Circle(
            centre=plane.to_world(center),
            x=plane.x,
            y=plane.y,
            radius~,
            interval=(start, start + sweep),
          )
        _ => raise Failure::NotCovered("a rim with an edge like this")
      }
    })
    let (area, probes) = @profile.boundary_area_and_probes(curves, plane, eps)
    if k == 0 {
      continue
    }
    let inside = @boolean.contains(brep, probes) catch {
      e => raise NotCovered("telling what a rim's edges bound (\{e.message()})")
    }
    if inside.any(x => !x) {
      openings.push(area)
    }
  }
  let alike = openings is [a, b, ..] && b > 0.5 * a
  if !openings.is_empty() && !alike {
    return
  }
  raise Invalid(
    if loops.length() < 2 {
      "Lip needs the rim of a shelled body: Shell a face open first, then pick the rim around that opening (a face with an outer edge and an inner hole)"
    } else if openings.is_empty() {
      "Lip needs a rim around an opening: this face's inner edges are where other features stand on it, not a shell cavity. Shell a face open, then pick that rim"
    } else {
      "Lip needs one clear opening as the rim: this face has \{openings.length()} openings alike in size (for example a plate of holes). Shell one cavity, or pick a rim that rings a single opening"
    },
  )
}

///|
/// The band between a loop of the rim and that loop moved into the rim, with the edge of the
/// body under each of its segments, the outer loop's first.
fn rim_band(
  along : Array[RimPiece],
  far : Array[RimPiece],
  outside : Bool,
) -> (@values.Region2, Array[Int32]) {
  let (outer, inner) = if outside { (along, far) } else { (far, along) }
  let outer = if rim_loop(outer).is_ccw() { outer } else { rim_reversed(outer) }
  let inner = if rim_loop(inner).is_ccw() { rim_reversed(inner) } else { inner }
  (
    { outer: rim_loop(outer), holes: [rim_loop(inner)], },
    [..outer.map(p => p.edge), ..inner.map(p => p.edge)],
  )
}

///|
/// A closed loop moved `depth` to its left (`offset_closed_contour`): lines shifted, arcs with
/// another radius. Pieces that meet turning less than a hair meet on their common normal, two
/// lines on the bisector, others where the moved curves cross nearest the corner.
fn moved_rim(
  pieces : Array[RimPiece],
  depth : Double,
  within : Double,
) -> Array[RimPiece] raise Failure {
  let smooth = within / depth
  let n = pieces.length()
  let ways = (s : @values.Seg2) => {
    // The directions at the start and the end.
    match s {
      Line(a~, b~) =>
        match (b - a).normalized() {
          Some(d) => (d, d)
          None => raise band_refused("zero edge")
        }
      Arc(start~, sweep~, ..) => {
        let at = (t : Double) => {
          let d = @values.vec2(-@det.sin(t), @det.cos(t))
          if sweep < 0.0 {
            d.scale(-1.0)
          } else {
            d
          }
        }
        (at(start), at(start + sweep))
      }
      _ => raise Failure::NotCovered("a rim with an edge like this")
    }
  }
  let ends = (s : @values.Seg2) => {
    match s {
      Line(b~, ..) => b
      Arc(center~, radius~, start~, sweep~) =>
        center +
        @values.vec2(@det.cos(start + sweep), @det.sin(start + sweep)).scale(
          radius,
        )
      _ => @values.vec2(0.0, 0.0)
    }
  }
  let shifted = (s : @values.Seg2, way : @values.Vec2, corner : @values.Vec2) => {
    match s {
      Arc(center~, radius~, start~, sweep~) =>
        @values.Seg2::Arc(
          center~,
          radius=if sweep > 0.0 { radius - depth } else { radius + depth },
          start~,
          sweep~,
        )
      _ => {
        let p = corner + way.perp().scale(depth)
        Line(a=p, b=p + way)
      }
    }
  }
  // Where the moved pieces meet at the start of each, and whether an arc there ends anew.
  let joints = Array::makei(n, k => {
    let (a, b) = (pieces[(k + n - 1) % n].seg, pieces[k].seg)
    let da = ways(a).1
    let db = ways(b).0
    let corner = ends(a)
    if @det.atan2(da.cross(db).abs(), da.dot(db)) <= smooth {
      return (corner + da.perp().scale(depth), false)
    }
    if a is Line(..) && b is Line(..) {
      let meet = 1.0 + da.dot(db)
      if !(meet > 1.0e-9) {
        raise band_refused("parallel edges at a corner")
      }
      return (corner + (da.perp() + db.perp()).scale(depth / meet), false)
    }
    let mut best = None
    for p in carriers_meet(shifted(a, da, corner), shifted(b, db, corner)) {
      if !(best is Some(q) && corner.dist(q) <= corner.dist(p)) {
        best = Some(p)
      }
    }
    match best {
      Some(p) => (p, true)
      None =>
        raise band_refused(
          "an arc meeting another edge at a corner the band's edge can't go round",
        )
    }
  })
  pieces.mapi((k, piece) => {
    let (from, cut_from) = joints[k]
    let (to, cut_to) = joints[(k + 1) % n]
    let seg = match piece.seg {
      Line(a~, b~) => {
        if !((to - from).dot(b - a) / a.dist(b) > 1.0e-9) {
          raise band_refused("the offset swallows an edge")
        }
        @values.Seg2::Line(a=from, b=to)
      }
      Arc(center~, radius~, start~, sweep~) => {
        let radius = if sweep > 0.0 { radius - depth } else { radius + depth }
        if !(@values.is_finite(radius) && radius > within) {
          raise band_refused("the offset closes an arc")
        }
        let angle = (p : @values.Vec2) => {
          @det.atan2(p.y - center.y, p.x - center.x)
        }
        // How far each end moved along the circle, less than half a turn.
        let moved = (x : Double) => x - TAU * (x / TAU).round()
        let begin = if cut_from { moved(angle(from) - start) } else { 0.0 }
        let end = if cut_to { moved(angle(to) - (start + sweep)) } else { 0.0 }
        let left = sweep + end - begin
        if !((left > 0.0) == (sweep > 0.0) && left.abs() > 1.0e-9) {
          raise band_refused("the offset swallows an arc")
        }
        Arc(center~, radius~, start=start + begin, sweep=left)
      }
      _ => raise Failure::NotCovered("a rim with an edge like this")
    }
    { ..piece, seg, }
  })
}

///|
/// Points of a segment: its start, its middle and its end.
fn seg_marks(s : @values.Seg2) -> Array[@values.Vec2] {
  match s {
    Line(a~, b~) => [a, a.lerp(b, 0.5), b]
    Arc(center~, radius~, start~, sweep~) =>
      [0.0, 0.5, 1.0].map(t => {
        let a = start + sweep * t
        center + @values.vec2(@det.cos(a), @det.sin(a)).scale(radius)
      })
    _ => []
  }
}

///|
/// Whether two segments come within `within` of each other, at a point `apart` finds good.
fn segs_meet(
  s : @values.Seg2,
  t : @values.Seg2,
  within : Double,
  good : (@values.Vec2) -> Bool,
) -> Bool {
  let near = (a : @values.Seg2, p : @values.Vec2) => {
    place_on(a, p, within) is Some(_) ||
    seg_marks(a).any(q => q.dist(p) <= within)
  }
  carriers_meet(s, t).any(p => good(p) && near(s, p) && near(t, p)) ||
  seg_marks(s).any(p => good(p) && near(t, p)) ||
  seg_marks(t).any(p => good(p) && near(s, p))
}

///|
/// Whether a closed loop meets itself away from where its pieces join.
fn crosses_itself(l : @values.Loop2, within : Double) -> Bool {
  let n = l.segs.length()
  for i in 0..<n {
    for j in (i + 1)..<n {
      // Near where the two join they meet.
      let joins = []
      if j == i + 1 {
        joins.push(seg_marks(l.segs[i])[2])
      }
      if i == 0 && j == n - 1 {
        joins.push(seg_marks(l.segs[i])[0])
      }
      if segs_meet(l.segs[i], l.segs[j], within, p => {
          joins.all(q => q.dist(p) > 10.0 * within)
        }) {
        return true
      }
    }
  }
  false
}

///|
priv enum LoopsLie {
  Same
  Crossing
  Apart
}

///|
/// How two loops lie against one another, those within `within` meeting.
fn loops_lie(a : @values.Loop2, b : @values.Loop2, within : Double) -> LoopsLie {
  let on = (l : @values.Loop2, p : @values.Vec2) => {
    l.segs.any(s => {
      place_on(s, p, within) is Some(_) ||
      seg_marks(s).any(q => q.dist(p) <= within)
    })
  }
  if a.segs.all(s => seg_marks(s).all(p => on(b, p))) &&
    b.segs.all(s => seg_marks(s).all(p => on(a, p))) {
    return Same
  }
  if a.segs.any(s => b.segs.any(t => segs_meet(s, t, within, _ => true))) {
    return Crossing
  }
  Apart
}

///|
/// A rest: a post on a face, round or rectangular, solid or a wall round a hollow.
fn Run::rest_step(self : Run, f : Feature) -> Unit raise Failure {
  let (p, i) = self.plastic_seat(f)
  let target = self.bodies[i].name
  let size = (name : String) => {
    plastic_size("rest", name, self.length_of(f, name))
  }
  let given = (name : String) => {
    if field(f.fields, name) is Some(_) {
      Some(size(name))
    } else {
      None
    }
  }
  let w = size("width")
  let h = size("height")
  let l = given("length")
  let dr = if field(f.fields, "draft") is Some(_) {
    self.value_of(f.fields, "draft", Angle)
  } else {
    self.document.plastic_values(target).map_or(0.0, r => r.draft)
  }
  let t = given("thickness")
  let least = fmin(w, l.unwrap_or(w))
  if t is Some(t) && 2.0 * t >= least {
    raise Invalid("the rest's wall must be thinner than half its width")
  }
  if !(dr.abs() < 1.0) {
    raise Invalid("the rest's draft must be under 57°")
  }
  let shrink = h * @det.tan(dr)
  if 2.0 * shrink >= t.unwrap_or(least) {
    raise Invalid("the draft closes the rest before its top")
  }
  let direction = match f.fields.get("direction") {
    None => @values.vec3_z
    json => self.triple(json, Unitless)
  }
  let along = match field(f.fields, "along") {
    None => None
    json => Some(self.triple(json, Unitless))
  }
  let (x, y, _) = local_frame(direction, along)
  // As it is at the face.
  let outline = (grow : Double) => {
    match l {
      Some(l) => {
        let (u, v) = (l / 2.0 + grow, w / 2.0 + grow)
        @values.Loop2::polygon([
          @values.vec2(-u, -v),
          @values.vec2(u, -v),
          @values.vec2(u, v),
          @values.vec2(-u, v),
        ])
      }
      None => @values.Loop2::circle(@values.vec2(0.0, 0.0), w / 2.0 + grow)
    }
  }
  let holes = match t {
    Some(t) => [outline(-t).reversed()]
    None => []
  }
  let tool = part_prism(
    "rest",
    plastic_plane("rest", p, x, y),
    { outer: outline(0.0), holes, },
    0.0,
    h,
    if dr.abs() > 1.0e-12 {
      @det.tan(-dr)
    } else {
      0.0
    },
  )
  self.apply(f, "rest|\{f.id}|\{brep_key(tool.brep)}", [tool], "join", [target])
}
