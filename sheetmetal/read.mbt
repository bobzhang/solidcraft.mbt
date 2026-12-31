// What a cut took from a sheet, read off its tools or off the body it left: the idea of `absorb`
// and `take_cuts` of crates/doc/src/sheet_surface_cuts.rs, for cuts square through flat panels, or
// square across or along a bend; and the panel a pocket is in.

///|
/// `region` as another chart has it: `onto` takes its points there, turning by `turn`, mirrored
/// where `over`.
fn charted(
  region : @values.Region2,
  onto : (@values.Vec2) -> @values.Vec2,
  turn : Double,
  over : Bool,
) -> @values.Region2 {
  let seg = (s : @values.Seg2) => charted_seg(s, onto, turn, over)
  let outer : @values.Loop2 = { segs: region.outer.segs.map(seg), }
  {
    outer: outer.ccw(),
    holes: region.holes.map(h => {
      ({ segs: h.segs.map(seg), } : @values.Loop2).ccw().run_back()
    }),
  }
}

///|
fn charted_seg(
  s : @values.Seg2,
  onto : (@values.Vec2) -> @values.Vec2,
  turn : Double,
  over : Bool,
) -> @values.Seg2 {
  match s {
    Line(a~, b~) => Line(a=onto(a), b=onto(b))
    Arc(center~, radius~, start~, sweep~) =>
      if over {
        Arc(center=onto(center), radius~, start=turn - start, sweep=-sweep)
      } else {
        Arc(center=onto(center), radius~, start=turn + start, sweep~)
      }
    Cubic(p0~, p1~, p2~, p3~) =>
      Cubic(p0=onto(p0), p1=onto(p1), p2=onto(p2), p3=onto(p3))
    Conic(a~, apex~, b~, w~) => Conic(a=onto(a), apex=onto(apex), b=onto(b), w~)
    Bezier(ps) => Bezier(ps.map(onto))
  }
}

///|
/// The body's planar faces; none for a face that is no plane bounded by lines and circles.
fn flanks_of(b : @brep.Brep) -> Array[Flank?] raise SheetError {
  let ways = facings(b)
  Array::makei(b.faces.length(), i => {
    flank(b, i, at(ways, i)) catch {
      NotCovered(_) => None
      e => raise e
    }
  })
}

///|
/// The loop `l` of a flat face of `b`, a circle in halves made one that starts where the first of
/// its corners in the body is: where a drawn circle does.
fn whole_circle(
  b : @brep.Brep,
  place : @geom.Rigid3,
  l : @values.Loop2,
) -> @values.Loop2 {
  guard l.segs is [Arc(center~, radius~, sweep~, ..), _, ..] else { return l }
  let mut turned = 0.0
  for s in l.segs {
    guard s is Arc(center=c, radius=r, sweep=by, ..) &&
      c.dist2(center) <= 1.0e-9 * (1.0 + radius) &&
      (r - radius).abs() <= 1.0e-9 * (1.0 + radius) &&
      by * sweep > 0.0 else {
      return l
    }
    turned += by
  }
  if (turned.abs() - TAU).abs() > 1.0e-6 {
    return l
  }
  let mut first = (b.vertices.length(), 0.0)
  for s in l.segs {
    guard s is Arc(start~, ..) else { continue }
    let p = place.point(lifted(s.start(), 0.0))
    for i, v in b.vertices {
      if i < first.0 && (v.point - p).len() <= 1.0e-7 {
        first = (i, start)
      }
    }
  }
  {
    segs: [
      Arc(
        center~,
        radius~,
        start=first.1,
        sweep=if sweep > 0.0 { TAU } else { -TAU },
      ),
    ],
  }
}

///|
/// The prisms a tool is: one for each pair of its flat faces that every other face stands square
/// between. A block is three, for panels that lie three ways; most tools are one or none. `names`:
/// the names of its faces.
pub fn prisms_of(
  tool : @brep.Brep,
  names : Array[String],
) -> Array[Prism] raise SheetError {
  let flanks = flanks_of(tool)
  let out = []
  for i, f in flanks {
    guard f is Some(f) else { continue }
    for k in (i + 1)..<flanks.length() {
      guard flanks[k] is Some(g) && f.place.z.dot(g.place.z) < -1.0 + 1.0e-12 else {
        continue
      }
      let depth = (g.place.shift - f.place.shift).dot(f.place.z)
      guard depth > 1.0e-9 else { continue }
      let mut square = true
      for j, face in tool.faces {
        if j == i || j == k {
          continue
        }
        let ok = match face.surface {
          Cylinder(frame~, ..) =>
            frame.x_axis.dot(f.place.z).abs() <= 1.0e-9 &&
            frame.y_axis.dot(f.place.z).abs() <= 1.0e-9
          _ => flanks[j] is Some(h) && h.place.z.dot(f.place.z).abs() <= 1.0e-12
        }
        square = square && ok
      }
      if !square {
        continue
      }
      let region : @values.Region2 = {
        outer: whole_circle(tool, f.place, f.region.outer),
        holes: f.region.holes.map(h => whole_circle(tool, f.place, h)),
      }
      let walls = []
      for l in region.loops() {
        for s in l.segs {
          // off the middle, where a whole circle has a corner
          let m = s.point_at(0.4)
          let mut name = ""
          let mut near = 1.0e-6
          for x in f.beyond {
            let d = off_seg(x.0, m)
            if d < near {
              near = d
              name = names.get(x.1).unwrap_or("")
            }
          }
          walls.push(name)
        }
      }
      // `Prism` runs along x cross y, which is into the tool here
      out.push({
        plane: { origin: f.place.shift, x: f.place.x, y: f.place.y, },
        regions: [region],
        from: 0.0,
        to: depth,
        walls: [walls],
      })
    }
  }
  out
}

///|
/// How sure two outlines are the same, in mm.
const AGREES : Double = 1.0e-6

///|
/// A bend's place, to read what lies in it.
priv struct BendChart {
  axis : Axis
  /// The way the bend runs.
  along : @values.Vec3
  /// A point of the bend in the flat, how far off the chart's round face it is, and whether the
  /// bend's angle holds it.
  flat : (@values.Vec3) -> (@values.Vec2, Double, Bool)
}

///|
fn Sheet::bend_chart(
  self : Sheet,
  zone : Zone,
  depth : Double,
) -> BendChart raise SheetError {
  let rule = self.rule
  guard self.bend(zone.joint) is Some((joint, bend)) else {
    raise Broken("a zone of no bend")
  }
  let place = at(self.places(), joint.a.panel)
  let axis = bend_axis(rule, joint, bend, place, 0.0, depth)
  let along = place_dir(place, joint.a.dir)
  let neutral = bend.neutral(rule)
  // a point of the bend in the flat, and how far off the bend it is
  let flat = (p : @values.Vec3) => {
    let q = p - axis.o
    let (x, y) = (q.dot(axis.x), q.dot(axis.y))
    let phi = @det.atan2(y, x)
    let phi = if phi < -(TAU - bend.angle) / 2.0 { phi + TAU } else { phi }
    let phi = if phi.abs() <= 1.0e-9 {
      0.0
    } else if (phi - bend.angle).abs() <= 1.0e-9 {
      bend.angle
    } else {
      phi
    }
    (
      zone.frame.at(q.dot(along), phi * neutral - bend.setback(rule)),
      ((x * x + y * y).sqrt() - axis.r).abs(),
      phi >= 0.0 && phi <= bend.angle,
    )
  }
  { axis, along, flat, }
}

///|
/// One side of a bend's zone as it is in the body `now`, laid flat, with the face beyond each edge.
/// None where an edge crosses it at a slant or in a curve.
fn Sheet::bend_side(
  self : Sheet,
  zone : Zone,
  now : @brep.Brep,
  depth : Double,
) -> (Array[@values.Region2], Array[(@values.Seg2, Int32)])? raise SheetError {
  let { axis, along, flat, } = self.bend_chart(zone, depth)
  let regions = []
  let edges = []
  for f, face in now.faces {
    guard face.surface is Cylinder(frame~, radius~) &&
      (radius - axis.r).abs() <= AGREES &&
      frame.x_axis.cross(frame.y_axis).dot(along).abs() > 1.0 - 1.0e-12 else {
      continue
    }
    let off = frame.origin - axis.o
    guard (off - along.scale(off.dot(along))).len() <= AGREES else { continue }
    let loops : Array[@values.Loop2] = []
    let beyond = []
    let mut inside = true
    for l in face.loops {
      guard l is Edges(edges=uses) else {
        inside = false
        break
      }
      let segs = []
      for u in uses {
        let e = at(now.edges, u.edge)
        let (p, q) = if u.forward {
          (e.vertices.0, e.vertices.1)
        } else {
          (e.vertices.1, e.vertices.0)
        }
        let (a, da, ia) = flat(at(now.vertices, p).point)
        let (b, db, ib) = flat(at(now.vertices, q).point)
        if !(fmax(da, db) <= AGREES && ia && ib) {
          inside = false
          break
        }
        // along the bend, or round it square across
        let straight = match e.curve {
          Line(..) => true
          Circle(frame=c, ..) =>
            c.x_axis.cross(c.y_axis).dot(along).abs() > 1.0 - 1.0e-12
          _ => false
        }
        guard straight else { return None }
        let seg : @values.Seg2 = Line(a~, b~)
        segs.push(seg)
        for other in e.uses {
          if other.face != f {
            beyond.push((seg, other.face))
          }
        }
      }
      loops.push({ segs, })
    }
    if !inside || loops.is_empty() {
      continue
    }
    let mut outer = 0
    for i, l in loops {
      if l.signed_area().abs() > at(loops, outer).signed_area().abs() {
        outer = i
      }
    }
    let holes = []
    for i, l in loops {
      if i != outer {
        holes.push(l.ccw().run_back())
      }
    }
    regions.push(({ outer: at(loops, outer).ccw(), holes, } : @values.Region2))
    edges.append(beyond)
  }
  Some((regions, edges))
}

///|
/// The names of the faces beyond the edges of `regions` that lie inside `was`: the walls of a cut,
/// `""` where it is none or has no name.
fn walls_of(
  regions : Array[@values.Region2],
  was : Array[@values.Region2],
  edges : Array[(@values.Seg2, String)],
) -> Array[Array[String]] {
  regions.map(r => {
    edges_in_order(r).map(s => {
      let m = s.point_at(0.5)
      let inside = was.any(w => {
        w.holds(m) && edges_of(w).all(e => off_seg(e, m) > AGREES)
      })
      let mut name = ""
      if inside {
        let mut near = AGREES
        for e in edges {
          let d = off_seg(e.0, m)
          if d < near {
            near = d
            name = e.1
          }
        }
      }
      name
    })
  })
}

///|
fn edges_in_order(r : @values.Region2) -> Array[@values.Seg2] {
  r.holes.fold(init=r.outer.segs.copy(), (all, h) => all + h.segs)
}

///|
/// Whether `body`, a sheet built again, weighs what `now` does, or less by at most `slack`, what
/// was cut besides as a wall's shadow.
fn weighs_like(
  body : @brep.Brep,
  now : @brep.Brep,
  slack : Double,
) -> Bool raise SheetError {
  let (volume, area) = measure_of(now)
  let got = measure_of(body)
  let near = 1.0e-6 * fmax(volume.abs(), 1.0)
  if slack > 0.0 {
    return got.0 <= volume + near && got.0 >= volume - slack - near
  }
  (got.0 - volume).abs() <= near &&
  (got.1 - area).abs() <= 1.0e-6 * fmax(area.abs(), 1.0)
}

///|
/// What the walls of `now` that lean in a piece of the sheet hide of it, in the piece's chart: where
/// fibers through the sheet's thickness `t` cross them. Only flat walls from face to face can be
/// told so. `name`: the piece's.
fn slanted_walls(
  name : String,
  now : @brep.Brep,
  t : Double,
  was : Array[@values.Region2],
  chart : (@values.Vec3) -> (@values.Vec2, Double, Bool),
  square : (Int32) -> Bool raise SheetError,
) -> (Array[@values.Region2], Array[Int32]) raise SheetError {
  let faces = []
  let inside = (p : @values.Vec2) => {
    was.any(w => w.holds(p) && edges_of(w).all(e => off_seg(e, p) > AGREES))
  }
  let shadows = []
  for i, face in now.faces {
    if square(i) {
      continue
    }
    let mut within = true
    let mut meets = false
    let mut through = true
    let mut under = false
    let depths = []
    let loops : Array[Array[@values.Vec2]] = []
    for l in face.loops {
      guard l is Edges(edges~) else {
        within = false
        continue
      }
      let points = []
      for u in edges {
        let e = at(now.edges, u.edge)
        let v = if u.forward { e.vertices.0 } else { e.vertices.1 }
        let (p, depth, held) = chart(at(now.vertices, v).point)
        if !(held && depth >= -AGREES && depth <= t + AGREES) {
          within = false
          continue
        }
        meets = meets || inside(p)
        if depth > AGREES && depth < t - AGREES {
          through = false
        }
        depths.push(depth)
        let (a, b) = e.vertices
        let (a, b) = (at(now.vertices, a).point, at(now.vertices, b).point)
        let (ends, middle) = (
          chart(a).1 + chart(b).1,
          chart((a + b).scale(0.5)).1,
        )
        // a chord of a bend that runs under its face and comes out of it again
        if (ends - 2.0 * middle).abs() > AGREES &&
          (chart(a).1 - chart(b).1).abs() <= AGREES {
          under = true
        }
        if !(e.curve is Line(..)) {
          through = false
        }
        points.push(p)
      }
      loops.push(points)
    }
    if !within && !meets {
      continue
    }
    if within &&
      through &&
      (
        depths.all(d => d.abs() <= AGREES) ||
        depths.all(d => (d - t).abs() <= AGREES)
      ) {
      raise Refused(
        "leaves a recess in \{name}: not supported yet at a slant, on a roll or in a bend",
      )
    }
    guard within &&
      through &&
      !under &&
      face.surface is (Plane(..) | PlaneThrough(..)) &&
      loops is [points] &&
      points.length() >= 3 else {
      raise NotCovered(NOT_SQUARE)
    }
    let outline = @values.Loop2::polygon(points)
    faces.push(i)
    if outline.signed_area().abs() > AGREES {
      shadows.push(({ outer: outline.ccw(), holes: [], } : @values.Region2))
    }
  }
  (shadows, faces)
}

///|
/// A panel's name as messages have it: "F2", "F3/F2/side.l2"; "F9/F2:side:l2" where it is a face
/// of another body.
fn shown_name(panel : Panel) -> String {
  let (before, after) = panel.name
  if panel.made is Taken(_) {
    return before.replace(old=":", new="") + after.replace(old=":", new="/")
  }
  let parts = "\{before}:\{after}"
    .split(":")
    .map(v => v.to_owned())
    .filter(v => v != "")
    .to_array()
  match parts {
    [a, b, .. rest] if !rest.is_empty() =>
      "\{a}/\{b}/\{rest.to_owned().join(".")}"
    _ => parts.join("/")
  }
}

///|
/// Refuses a cut whose walls lean, in the regions `leaning` of the flat, where it runs out of the
/// sheet's outline: in one panel, or across a bend unless each wall lies square to a flat panel or
/// along it (`aligned`).
fn Sheet::keep_leaning_inside(
  self : Sheet,
  pieces : Array[(Piece, @values.Region2)],
  gone : Array[@values.Region2],
  leaning : Array[@values.Region2],
  aligned : Bool,
) -> Unit raise SheetError {
  let outline = union_all(pieces.map(p => p.1))
  for g in gone {
    if !leaning.any(l => !common(g, l).is_empty()) {
      continue
    }
    let runs_out = edges_in_order(g).any(s => {
      let m = s.point_at(0.5)
      outline.any(r => edges_of(r).any(e => off_seg(e, m) <= AGREES))
    })
    if !runs_out {
      continue
    }
    let names = []
    let mut across = false
    for p in pieces {
      if common(p.1, g).is_empty() {
        continue
      }
      let name = match p.0 {
        OfPanel(i) | TabOf(panel=i, ..) => shown_name(at(self.panels, i))
        OfZone(z) => {
          across = true
          "bend \{z + 1}"
        }
      }
      if !names.contains(name) {
        names.push(name)
      }
    }
    if across && aligned {
      continue
    }
    let said = match names {
      [] => "the sheet"
      [one] => one
      [.. rest, last] => "\{rest.to_owned().join(", ")} and \{last}"
    }
    raise Refused(
      "reaches the edge of \{said}: not supported yet at a slant, on a roll or across a bend",
    )
  }
}

///|
/// The sheet with what is missing from `now`, its body after a change, taken from it, and the body
/// built again. Only what went square through flat panels (or, unfolded, through the flat) or, along
/// it or square across, through a bend can be told so; volume and area must agree with `now`.
/// `names`: the names of `now`'s faces.
pub fn Sheet::read_back(
  self : Sheet,
  now : @brep.Brep,
  names : Array[String],
  feature~ : String,
) -> Made raise SheetError {
  let rolled = self.panels.any(p => p.wound is Some(_))
  if rolled && !self.unfolded {
    let flat = self.settle().0.flat()
    return self.read_across(flat, flat.pieces(), now, names, feature)
  }
  self.read_panels(now, names, feature~) catch {
    NotCovered(NOT_SQUARE) as e => {
      if self.unfolded {
        raise e
      }
      let flat = self.settle().0.flat()
      self.read_across(flat, flat.pieces(), now, names, feature) catch {
        NotCovered(_) => raise e
        other => raise other
      }
    }
    e => raise e
  }
}

///|
const NOT_SQUARE : String = "a cut that isn't square through the sheet"

///|
/// `read_back` where every wall is square to the piece of the sheet it is in, or a flat one.
fn Sheet::read_panels(
  self : Sheet,
  now : @brep.Brep,
  names : Array[String],
  feature~ : String,
) -> Made raise SheetError {
  let t = self.rule.thickness
  let (settled, _) = self.settle()
  let flat = settled.flat()
  let pieces = flat.pieces()
  let places = self.places()
  let flanks = flanks_of(now)
  let tools : Array[Prism] = []
  // what went, in the flat, and what was there
  let all_gone : Array[@values.Region2] = []
  let all_edges : Array[(@values.Seg2, String)] = []
  let named = (edges : Array[(@values.Seg2, Int32)]) => {
    edges.map(e => (e.0, names.get(e.1).unwrap_or("")))
  }
  // the round faces of the sheet's own bends
  let rolls = if self.unfolded {
    []
  } else {
    flat.zones.map(zone => self.bend_chart(zone, 0.0))
  }
  let rolled = (frame : @brep.Frame, radius : Double) => {
    rolls.any(r => {
      let off = frame.origin - r.axis.o
      frame.x_axis.cross(frame.y_axis).dot(r.along).abs() > 1.0 - 1.0e-12 &&
      (off - r.along.scale(off.dot(r.along))).len() <= AGREES &&
      (radius - r.axis.r).abs() <= t + AGREES
    })
  }
  // how much may go besides what is gone already, and how the walls that lean face
  let mut slack = 0.0
  let ways = []
  let leaning = []
  // the walls of holes that go through at a slant, at the edges of their outlines
  let sag = () => fmax(size_of_body(self.body(feature~).body) * 1.0e-4, 1.0e-4)
  let mut slants : Array[(@values.Seg2, Int32)] = []
  let took = (
    name : String,
    was : Array[@values.Region2],
    top : Array[@values.Region2],
    bottom : Array[@values.Region2],
    chart : (@values.Vec3) -> (@values.Vec2, Double, Bool),
    square : (Int32) -> Bool raise SheetError,
    sides : (Array[(@values.Seg2, Int32)], Array[(@values.Seg2, Int32)]),
    vector : (@values.Vec3) -> @values.Vec3,
  ) => {
    slants = []
    let (holes, gone, under) = slanted_holes(
      now,
      t,
      sag,
      minus(was, top),
      minus(was, bottom),
      sides,
      chart,
      vector,
    )
    let (over, below) = (minus(gone, under), minus(under, gone))
    let through = holes.map(h => h.region)
    for i, h in through {
      guard area_of(minus([h], was)) <= AGREES &&
        gone.all(g => common(g, h).is_empty()) &&
        under.all(g => common(g, h).is_empty()) &&
        through[:i].all(g => common(g, h).is_empty()) else {
        raise NotCovered(NOT_SQUARE)
      }
      slack += holes[i].more * t
      slants.append(holes[i].edges)
    }
    if area_of(over) <= AGREES && area_of(below) <= AGREES {
      return [..gone, ..through]
    }
    // cut as the wall's shadow on the sheet
    let (walls, faces) = slanted_walls(name, now, t, was, chart, f => {
      holes.any(h => h.faces.contains(f)) || square(f)
    })
    let mut all = union_all([..gone, ..under])
    for w in walls {
      all = combine(all, minus([w], minus([w], was)), true)
    }
    slack += (area_of(minus(all, gone)) + area_of(minus(all, under))) * t
    for f in faces {
      if at(flanks, f) is Some(f) {
        ways.push(f.place.z)
      }
    }
    [..all, ..through]
  }
  let charts = if self.unfolded {
    [self.laid]
  } else {
    Array::makei(places.length(), i => i)
  }
  for i in charts {
    let place = at(places, i)
    let laid = at(flat.places, i)
    let back = laid.inverse()
    let mut was = []
    for p in pieces {
      if self.unfolded ||
        p.0 == OfPanel(i) ||
        (p.0 is TabOf(panel~, ..) && panel == i) {
        was.push(carried(back, p.1))
      }
    }
    // each side is open where a bead stands
    if !self.unfolded {
      for b in self.beads {
        if b.panel == i {
          let open : @values.Region2 = {
            outer: { segs: b.plan(t).footprint(b), },
            holes: [],
          }
          was = minus(was, [open])
        }
      }
    }
    let (top, edges) = side_of(flanks, place, t, true)
    let (bottom, edges_below) = side_of(flanks, place, t, false)
    let inverse = place.inverse()
    let before = slack
    let gone = took(
      shown_name(at(self.panels, i)),
      was,
      top,
      bottom,
      p => {
        let q = inverse.point(p)
        (v2(q.x, q.y), q.z, true)
      },
      face => {
        match (at(flanks, face), at(now.faces, face).surface) {
          (Some(f), _) => {
            let lean = f.place.z.dot(place.z).abs()
            let depth = inverse.point(f.place.shift).z
            lean < 1.0e-9 ||
            (lean > 1.0 - 1.0e-12 && (depth <= AGREES || depth >= t - AGREES))
          }
          (None, Cylinder(frame~, radius~)) =>
            frame.x_axis.cross(frame.y_axis).dot(place.z).abs() > 1.0 - 1.0e-12 ||
            rolled(frame, radius)
          _ => false
        }
      },
      (edges, edges_below),
      v => place.vector(v),
    )
    let edges = [..slants, ..edges, ..edges_below]
    if gone.is_empty() {
      continue
    }
    let regions = union_all(gone)
    let edges = named(edges)
    let there = regions.map(r => carried(laid, r))
    if slack > before {
      leaning.append(there)
    }
    all_gone.append(there)
    all_edges.append(edges.map(e => (carried_seg(laid, e.0), e.1)))
    tools.push({
      plane: { origin: place.shift, x: place.x, y: place.y, },
      regions,
      from: 0.0,
      to: t,
      walls: walls_of(regions, was, edges),
    })
  }
  let mut bent = false
  if !self.unfolded {
    for p in pieces {
      guard p.0 is OfZone(z) else { continue }
      let zone = at(flat.zones, z)
      guard self.bend_side(zone, now, 0.0) is Some((top, edges)) &&
        self.bend_side(zone, now, t) is Some((bottom, edges_below)) else {
        return self.read_across(flat, pieces, now, names, feature)
      }
      let edges = [..edges, ..edges_below]
      let { axis, along, flat: chart, } = self.bend_chart(zone, 0.0)
      let before = slack
      let gone = took(
        "bend \{z + 1}",
        [p.1],
        top,
        bottom,
        chart,
        face => {
          match (at(flanks, face), at(now.faces, face).surface) {
            (Some(f), _) => {
              let turned = f.place.z.dot(along).abs()
              turned > 1.0 - 1.0e-12 ||
              (
                turned < 1.0e-9 &&
                (axis.o - f.place.shift).dot(f.place.z).abs() <= AGREES
              )
            }
            (None, Cylinder(frame~, ..)) =>
              frame.x_axis.cross(frame.y_axis).dot(along).abs() > 1.0 - 1.0e-12
            _ => false
          }
        },
        ([], []),
        v => v,
      )
      if !gone.is_empty() {
        bent = true
        if slack > before {
          leaning.append(gone)
        }
        all_gone.append(gone)
        all_edges.append(named(edges))
      }
    }
  }
  if !leaning.is_empty() {
    let aligned = ways.all(w => {
      places.any(p => {
        let lean = w.dot(p.z).abs()
        lean < 1.0e-4 || lean > 1.0 - 5.0e-9
      })
    })
    self.keep_leaning_inside(pieces, union_all(all_gone), leaning, aligned)
  }
  if bent {
    return self.cut_flat(
      flat,
      pieces,
      union_all(all_gone),
      all_edges,
      now,
      feature,
      slack,
    )
  }
  if tools.is_empty() {
    raise NotCovered("a change the sheet's flat panels don't show")
  }
  self.cut(tools, now, feature~, slack~)
}

///|
/// One of the two sides of a flat panel at `place` as the flat faces of its body are now, in its
/// chart: the regions, and the walls behind their edges.
fn side_of(
  flanks : Array[Flank?],
  place : @geom.Rigid3,
  t : Double,
  surface : Bool,
) -> (Array[@values.Region2], Array[(@values.Seg2, Int32)]) {
  let regions = []
  let edges : Array[(@values.Seg2, Int32)] = []
  let inverse = place.inverse()
  let way = if surface { place.z } else { -place.z }
  let depth = if surface { 0.0 } else { t }
  for f in flanks {
    guard f is Some(f) && f.place.z.dot(way) > 1.0 - 1.0e-12 else { continue }
    let o = inverse.point(f.place.shift)
    guard (o.z - depth).abs() <= AGREES else { continue }
    let x = inverse.vector(f.place.x)
    let y = inverse.vector(f.place.y)
    let onto = (p : @values.Vec2) => {
      v2(o.x + x.x * p.x + y.x * p.y, o.y + x.y * p.x + y.y * p.y)
    }
    let turn = @det.atan2(x.y, x.x)
    regions.push(charted(f.region, onto, turn, !surface))
    for e in f.beyond {
      edges.push((charted_seg(e.0, onto, turn, !surface), e.1))
    }
  }
  (regions, edges)
}

///|
/// What went square through flat panel `i`, in the flat, and the walls behind its edges.
fn Sheet::gone_square(
  self : Sheet,
  i : Int32,
  flat : Flat,
  pieces : Array[(Piece, @values.Region2)],
  now : @brep.Brep,
) -> (Array[@values.Region2], Array[(@values.Seg2, Int32)]) raise SheetError {
  let t = self.rule.thickness
  let place = at(self.places(), i)
  let laid = at(flat.places, i)
  let flanks = flanks_of(now)
  let was = []
  for p in pieces {
    if p.0 == OfPanel(i) || (p.0 is TabOf(panel~, ..) && panel == i) {
      was.push(carried(laid.inverse(), p.1))
    }
  }
  let (top, edges) = side_of(flanks, place, t, true)
  let (bottom, edges_below) = side_of(flanks, place, t, false)
  let gone = union_all(minus(was, top))
  let under = minus(was, bottom)
  guard area_of(minus(gone, under)) <= AGREES &&
    area_of(minus(under, gone)) <= AGREES else {
    raise NotCovered(NOT_SQUARE)
  }
  (
    gone.map(r => carried(laid, r)),
    [..edges, ..edges_below].map(e => (carried_seg(laid, e.0), e.1)),
  )
}

///|
fn carried_seg(place : @geom.Rigid2, s : @values.Seg2) -> @values.Seg2 {
  let one : @values.Loop2 = { segs: [s], }
  carried(place, { outer: one, holes: [], }).outer.segs[0]
}

///|
/// The sheet less `gone`, regions of its flat some of which cross bends; see `cut`.
fn Sheet::cut_flat(
  self : Sheet,
  flat : Flat,
  pieces : Array[(Piece, @values.Region2)],
  gone : Array[@values.Region2],
  edges : Array[(@values.Seg2, String)],
  now : @brep.Brep,
  feature : String,
  slack : Double,
) -> Made raise SheetError {
  let sheet = self.copy()
  let names = walls_of(gone, pieces.map(p => p.1), edges)
  for k, g in gone {
    let panel = holder(pieces, g)
    let back = at(flat.places, panel).inverse()
    let mut across = false
    for p in pieces {
      let other = match p.0 {
        OfZone(_) => true
        // a panel it runs on into with no bend between them, as a roll's
        OfPanel(k) => k != panel
        TabOf(..) => false
      }
      if other && !common(p.1, g).is_empty() {
        across = true
      }
    }
    let region = carried(back, g)
    if across {
      sheet.cuts.push({ panel, region, })
    } else {
      sheet.take(panel, region)
    }
    let segs = []
    for i, s in edges_in_order(g) {
      if at(names, k).get(i) is Some(n) && n != "" {
        segs.push((carried_seg(back, s), n, None))
      }
    }
    sheet.holes.push({ panel, segs, folded: true, })
  }
  sheet.keep_overhangs(flat)
  let made = sheet.built(feature, [])
  guard weighs_like(made.body, now, slack) else {
    raise NotCovered("a cut across a bend the sheet's flat doesn't show")
  }
  // the original fails on it too
  guard made.body.shells.length() <= 1 ||
    made.body.shells.length() <= self.body(feature~).body.shells.length() else {
    raise NotCovered("a cut across a bend that parts the sheet")
  }
  made
}

///|
/// Where each panel's chart is now: folded, or unfolded in the flat. x and y run along the panel's
/// surface, z into the material.
pub fn Sheet::charts(self : Sheet) -> Array[@geom.Rigid3] raise SheetError {
  self.refuse_wound()
  self.all_charts()
}

///|
/// Where the chart of flat panel `i` is now: see `charts`.
pub fn Sheet::chart(self : Sheet, i : Int32) -> @geom.Rigid3 raise SheetError {
  if at(self.panels, i).wound is Some(_) {
    self.refuse_wound()
  }
  at(self.all_charts(), i)
}

///|
/// `charts`, a rolled panel's touching it where it starts.
fn Sheet::all_charts(self : Sheet) -> Array[@geom.Rigid3] raise SheetError {
  let places = self.places()
  if !self.unfolded {
    return places
  }
  let flats = self.flat_places()
  let laid = self.laid_place()
  let back = self.flat_frame(flats)
  let origin = v2(0.0, 0.0)
  flats.map(f => {
    let to = (p : @values.Vec2) => {
      laid.point(lifted(back.point(f.point(p)), 0.0))
    }
    let o = to(origin)
    { x: to(v2(1.0, 0.0)) - o, y: to(v2(0.0, 1.0)) - o, z: laid.z, shift: o, }
  })
}

///|
/// Whether a free-form surface is a curve drawn straight along `way`.
fn straight_along(s : @brep.Surface, way : @values.Vec3) -> Bool {
  let rows = match s {
    Spline(points~, ..) => points
    RationalSpline(homogeneous~, ..) => {
      let even = (a : @geom.HPoint, b : @geom.HPoint) => a.w == b.w
      let ruled = match homogeneous {
        [a, b] => a.length() == b.length() && a.zip(b).all(p => even(p.0, p.1))
        rows => rows.all(r => r is [a, b] && even(a, b))
      }
      if !ruled {
        return false
      }
      homogeneous.map(r => r.map(p => v3(p.x / p.w, p.y / p.w, p.z / p.w)))
    }
    _ => return false
  }
  let along = (a : @values.Vec3, b : @values.Vec3) => {
    (b - a).cross(way).len() <= AGREES
  }
  match rows {
    [a, b] => a.length() == b.length() && a.zip(b).all(p => along(p.0, p.1))
    rows => !rows.is_empty() && rows.all(r => r is [a, b] && along(a, b))
  }
}

///|
/// The flat panel that `chip`, what a tool took from the sheet's body, is a pocket of: its walls
/// square to the panel and its floors along it, or countersunk from a face, all of it in the panel's
/// flat material (`onto_panels`, whose recesses and countersinks these are).
pub fn Sheet::pocket_in(
  self : Sheet,
  chip : @brep.Brep,
) -> Int32 raise SheetError {
  let t = self.rule.thickness
  let flat = self.settle().0.flat()
  let pieces = flat.pieces()
  let flanks = flanks_of(chip)
  for i, place in self.all_charts() {
    if !self.unfolded && at(self.panels, i).wound is Some(_) {
      continue
    }
    let inverse = place.inverse()
    if !chip.vertices.all(v => {
        let z = inverse.point(v.point).z
        z >= -AGREES && z <= t + AGREES
      }) {
      continue
    }
    let reaches = (z : Double) => {
      chip.vertices.any(v => (inverse.point(v.point).z - z).abs() <= AGREES)
    }
    let back = at(flat.places, i).inverse()
    let mine = []
    for p in pieces {
      if p.0 == OfPanel(i) || (p.0 is TabOf(panel~, ..) && panel == i) {
        mine.push(carried(back, p.1))
      }
    }
    let along = (w : @values.Vec3) => w.dot(place.z).abs() > 1.0 - 1.0e-12
    let across = (w : @values.Vec3) => w.dot(place.z).abs() < 1.0e-9
    for f, face in chip.faces {
      match face.surface {
        Plane(..) | PlaneThrough(..) => {
          guard at(flanks, f) is Some(k) else {
            raise NotCovered("a pocket in a sheet with a wall like this")
          }
          if across(k.place.z) {
            continue
          }
          guard along(k.place.z) else {
            raise NotCovered("a pocket in a sheet with a slanted wall")
          }
          let o = inverse.point(k.place.shift)
          let x = inverse.vector(k.place.x)
          let y = inverse.vector(k.place.y)
          let onto = (p : @values.Vec2) => {
            v2(o.x + x.x * p.x + y.x * p.y, o.y + x.y * p.x + y.y * p.y)
          }
          let over = x.x * y.y - x.y * y.x < 0.0
          let r = charted(k.region, onto, @det.atan2(x.y, x.x), over)
          guard area_of(minus([r], mine)) <= AGREES else {
            raise NotCovered(
              "a pocket in a sheet that reaches a bend or a seam",
            )
          }
        }
        Cylinder(frame~, ..) => {
          guard along(frame.x_axis.cross(frame.y_axis)) else {
            raise NotCovered("a pocket in a sheet with a slanted wall")
          }
        }
        Cone(frame~, ..) => {
          guard along(frame.x_axis.cross(frame.y_axis)) else {
            raise NotCovered("a pocket in a sheet with a slanted wall")
          }
          // open at both ends: a drill's point isn't kept
          let radii : Array[(Double, Double)] = []
          for l in face.loops {
            guard l is Edges(edges~) else {
              raise NotCovered("a pocket in a sheet with a drill point")
            }
            for u in edges {
              if at(chip.edges, u.edge).curve is Circle(frame~, radius~) &&
                !radii.any(r => (r.0 - radius).abs() <= AGREES) {
                radii.push((radius, inverse.point(frame.origin).z))
              }
            }
          }
          guard radii is [a, b] else {
            raise NotCovered("a pocket in a sheet with a drill point")
          }
          // widest at a face, or where the pocket for a head ends
          let wide = if a.0 > b.0 { a } else { b }
          guard wide.1 <= AGREES ||
            wide.1 >= t - AGREES ||
            chip.faces.any(g => {
              g.surface is Cylinder(radius~, ..) &&
              (radius - wide.0).abs() <= AGREES
            }) else {
            raise NotCovered("a pocket in a sheet with a cone like this")
          }
        }
        surface =>
          // one that goes through is no pocket
          if !straight_along(surface, place.z) || (reaches(0.0) && reaches(t)) {
            raise NotCovered("a pocket in a sheet with a wall like this")
          }
      }
    }
    return i
  }
  raise NotCovered("a pocket in a sheet that is in no one panel")
}

///|
/// What a point on the sheet's edges picks.
#derive(Eq, @debug.Debug)
pub(all) enum Pick {
  /// A free edge, which a flange or a hem can stand on.
  Free
  /// An edge a cut across a bend left inside a panel: a flange can.
  LeftByCut
  /// The line a bend starts at, which none can.
  BendLine
  Nothing
}

///|
/// What `p` picks of the folded sheet.
pub fn Sheet::pick(self : Sheet, p : @values.Vec3) -> Pick raise SheetError {
  self.refuse_wound()
  let found = self.free_edge_at(p) catch {
    Refused(_) => return BendLine
    NotCovered(_) => return Free
    e => raise e
  }
  if found is Some(_) {
    Free
  } else if self.copy().take_cuts_at(p) is Some(_) {
    LeftByCut
  } else {
    Nothing
  }
}

///|
/// Where the flat pattern's own coordinates lie: those of the panel it is laid out from.
pub fn Sheet::flat_origin(self : Sheet) -> @geom.Rigid3 raise SheetError {
  self.laid_place()
}
