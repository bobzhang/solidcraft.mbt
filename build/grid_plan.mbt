// The cells of a cell grid over a sketch's profiles. Ported from `plan`, `lattice_loops` and the
// checks of `crates/feature-cell-grid/src/lib.rs`.

///|
/// Largest coordinate (mm) of the field or the anchor.
const MAX_GRID_COORD : Double = 1.0e9

///|
/// Smallest cell size and web (mm).
const MIN_CELL_SIZE : Double = 1.0e-3

///|
/// Most lattice lines a snapped field edge may be moved in.
const MAX_SNAP_INSET : Int32 = 1000

///|
/// A loop whose ends are farther apart than this (mm) is not closed.
const GRID_OPEN_TOL : Double = 1.0e-4

///|
/// How closely a curve that is neither a line nor an arc is followed (mm).
const GRID_FLATTEN_TOL : Double = 1.0e-4

///|
/// What happens to a cell the field's edge crosses.
#derive(Eq)
priv enum CellClip {
  Whole
  Snap
  Free
}

///|
/// The grid's parameters, in mm and radians.
priv struct CellGridSpec {
  shape : CellShape
  sides : Int32
  /// Centres of circles and polygons on a square grid.
  square : Bool
  size : Double
  web : Double
  angle : Double
  anchor : @values.Vec2
  clip : CellClip
  keepout_clip : CellClip?
  snap_inset : Int32
  seed : UInt64
  irregularity : Double
  corner_radius : Double
  margin : Double
}

///|
/// One cell's opening: its loops, outer ones counter-clockwise and holes clockwise.
priv struct GridCell {
  i : Int64
  j : Int64
  whole : Bool
  loops : Array[@values.Loop2]
  area : Double
}

///|
priv struct CellGridPlan {
  cells : Array[GridCell]
  warnings : Array[String]
}

///|
fn grid_refused(why : String) -> Failure {
  Invalid("cell grid: \{why}")
}

///|
fn in_range(x : Double, lo : Double, hi : Double) -> Bool {
  @values.is_finite(x) && x >= lo && x <= hi
}

///|
/// The checks that do not depend on the cell (`validate_placement`).
fn CellGridSpec::check_placement(self : CellGridSpec) -> Unit raise Failure {
  if self.snap_inset < 0 || self.snap_inset > MAX_SNAP_INSET {
    raise grid_refused(
      "the snap inset must be from 0 to \{MAX_SNAP_INSET} lattice lines, not \{self.snap_inset}",
    )
  }
  if self.snap_inset > 0 && self.clip != Snap {
    raise grid_refused(
      "a snap inset needs `clip: snap`: it moves the lines the field's edges snap to",
    )
  }
  if !in_range(self.irregularity, 0.0, 1.0) {
    raise grid_refused(
      "the irregularity must be from 0 to 1, not \{shown(self.irregularity)}",
    )
  }
  if !in_range(self.corner_radius, 0.0, MAX_GRID_COORD) {
    raise grid_refused(
      "the corner radius must be from 0 to \{shown(MAX_GRID_COORD)} mm, not \{shown(self.corner_radius)}",
    )
  }
  if !in_range(self.margin, 0.0, MAX_GRID_COORD) {
    raise grid_refused(
      "the margin must be from 0 to \{shown(MAX_GRID_COORD)} mm, not \{shown(self.margin)}",
    )
  }
  if self.margin > 0.0 &&
    (self.clip != Whole || self.keepout_clip is Some(Snap | Free)) {
    raise grid_refused(
      "a margin needs `clip: whole`: snapped and trimmed cells meet the edge by design",
    )
  }
  if !in_range(self.angle, -1.0e6, 1.0e6) {
    raise grid_refused(
      "the angle must be finite and within a million radians, not \{shown(self.angle)}",
    )
  }
  if !(self.anchor.is_finite() &&
    self.anchor.x.abs() <= MAX_GRID_COORD &&
    self.anchor.y.abs() <= MAX_GRID_COORD) {
    raise grid_refused(
      "the anchor must be a finite point within a billion mm of the origin",
    )
  }
}

///|
fn CellGridSpec::lattice(self : CellGridSpec) -> Lattice raise Failure {
  for number in [("the cell size", self.size), ("the web", self.web)] {
    let (what, v) = number
    if !@values.is_finite(v) {
      raise grid_refused("\{what} must be a finite number, not \{shown(v)}")
    }
  }
  for number in [("the cell size", self.size), ("the web", self.web)] {
    let (what, v) = number
    if v < MIN_CELL_SIZE || v > MAX_GRID_COORD {
      raise grid_refused(
        "\{what} must be from \{shown(MIN_CELL_SIZE)} to \{shown(MAX_GRID_COORD)} mm, not \{shown(v)}",
      )
    }
  }
  self.check_placement()
  Lattice::new(self.shape, self.size, self.web, self.square, self.sides)
}

///|
/// The field's loops in the lattice frame, the boundary's own curves there, and whether any
/// curve was cut into straight pieces (`lattice_loops`).
fn CellGridSpec::lattice_loops(
  self : CellGridSpec,
  field : Array[@values.Loop2],
  warnings : Array[String],
) -> (Array[GridLoop], Array[GridEdge], Bool) raise Failure {
  if field.length() > MAX_GRID_LOOPS {
    raise grid_refused(
      "the field: \{field.length()} loops, more than the \{MAX_GRID_LOOPS} allowed",
    )
  }
  let turn = -self.angle
  let shift = turned2(-self.anchor, turn)
  let turned = @profile.ArcMap::turn(turn, false)
  let place = (p : @values.Vec2) => turned2(p, turn) + shift
  let mut total = 0
  let mut flattened = false
  let loops = []
  let edges = []
  for n, ring in field {
    let wrong = (what : String) => grid_refused("the field: loop \{n}: \{what}")
    if ring.segs.is_empty() {
      raise wrong("has no segments")
    }
    let pieces = []
    let mut bent = false
    for seg in ring.segs {
      @profile.Seg2Geom::check(seg, MAX_GRID_COORD) catch {
        SegmentRefused(why) => raise wrong(why)
      }
      guard GridEdge::of(@profile.Seg2Geom::mapped(seg, place, turned))
        is Some(edge) else {
        raise wrong("has a curve too complex to measure to within 0.001 mm")
      }
      edges.push(edge)
      match seg {
        Line(a~, b~) => pieces.push(GridPiece::line(a, b))
        Arc(center~, radius~, start~, sweep~) =>
          pieces.push(GridPiece::arc(center, radius, start, sweep))
        _ => {
          bent = true
          guard flatten_curve(seg, GRID_FLATTEN_TOL) is Some(pts) else {
            raise wrong("has a curve too complex to follow")
          }
          for i in 0..<(pts.length() - 1) {
            pieces.push(GridPiece::line(pts[i], pts[i + 1]))
          }
        }
      }
      if total + pieces.length() > MAX_GRID_PIECES {
        raise grid_refused(
          "the field: more than \{MAX_GRID_PIECES} boundary pieces",
        )
      }
    }
    total += pieces.length()
    flattened = flattened || bent
    if !@profile.Loop2Geom::is_closed(ring, GRID_OPEN_TOL) {
      raise wrong("is not closed")
    }
    guard GridLoop::new(pieces.map(p => p.moved(turn, shift)), bent)
      is Some(moved) else {
      raise wrong("has a coordinate that is not finite")
    }
    loops.push(moved)
  }
  if flattened {
    warnings.push(
      "curves other than lines and arcs: cells are kept or dropped by their exact distance to them, a trimmed piece is followed to within 0.0001 mm, and their loop never snaps",
    )
  }
  (loops, edges, flattened)
}

///|
/// Adds a cell to the plan, its loops carried from the lattice frame to the sketch plane.
fn CellGridPlan::push(
  self : CellGridPlan,
  spec : CellGridSpec,
  at : (Int64, Int64),
  whole : Bool,
  loops : Array[Array[GridPiece]],
  area : Double,
) -> Unit {
  self.cells.push({
    i: at.0,
    j: at.1,
    whole,
    loops: loops
    .filter(l => !l.is_empty())
    .map(l => {
      (
        {
          segs: l.map(p => {
            match p.moved(spec.angle, spec.anchor) {
              Line(a~, b~, ..) => @values.Seg2::Line(a~, b~)
              Arc(c~, r~, a0~, sweep~, ..) =>
                Arc(center=c, radius=r, start=a0, sweep~)
            }
          }),
        } : @values.Loop2)
    }),
    area,
  })
}

///|
/// How a cell that meets the pieces `hits` is clipped: by the mode of the loops it meets, the
/// stricter where it meets both kinds.
fn GridRegion::clip_at(
  self : GridRegion,
  hits : Array[Int32],
  field : CellClip,
  keepout : CellClip,
  both : (CellClip, CellClip) -> CellClip,
) -> CellClip {
  let on_keepout = (h : Int32) => self.keepout.get(h).unwrap_or(false)
  match (hits.any(h => !on_keepout(h)), hits.any(on_keepout)) {
    (false, true) => keepout
    (_, false) => field
    (true, true) =>
      if field == Whole || keepout == Whole {
        Whole
      } else {
        both(field, keepout)
      }
  }
}

///|
fn sum_areas(pieces : Array[(Array[GridPiece], Double)]) -> Double {
  let mut area = 0.0
  for p in pieces {
    area += p.1
  }
  area
}

///|
/// The cells of a grid over a field given as closed loops (`plan`).
fn CellGridSpec::plan(
  self : CellGridSpec,
  field : Array[@values.Loop2],
) -> CellGridPlan raise Failure {
  if self.shape == Voronoi {
    return self.plan_voronoi(field)
  }
  let lat = self.lattice()
  let warnings : Array[String] = []
  let out : CellGridPlan = { cells: [], warnings, }
  let (loops, edges, flattened) = self.lattice_loops(field, warnings)
  // Without lattice lines there is nothing to snap to.
  let usable = (c : CellClip) => {
    if c == Snap && !lat.snappable() {
      CellClip::Whole
    } else {
      c
    }
  }
  let field_clip = usable(self.clip)
  let keepout_clip = usable(self.keepout_clip.unwrap_or(self.clip))
  let any_snap = field_clip == Snap || keepout_clip == Snap
  let drawn = GridRegion::from_loops(loops, lat.p)
  let region = if any_snap {
    drawn.snapped(
      lat,
      field_clip == Snap,
      keepout_clip == Snap,
      self.snap_inset,
      warnings,
    )
  } else {
    drawn
  }
  // Curves other than lines and arcs, round cells and a margin are decided on the exact edges.
  let exact = if flattened || lat.round || self.margin > 0.0 {
    Some(ExactField::new(edges, lat.p))
  } else {
    None
  }
  guard region.bounds() is Some(bounds) else { return out }
  for at in lat.cells_in(bounds) {
    let (i, j) = at
    let c = lat.center(i, j)
    let key = lat.keys[lat.key(i, j)]
    guard GridConvex::new(key.outline.map(q => q + c)) is Some(convex) else {
      continue
    }
    let mut hits = region.hits(convex)
    if exact is Some(exact) {
      // The boundary's own curves and the cell's own outline decide; an index past the pieces
      // stands for an edge the chords missed.
      let outline : CellOutline = if lat.round {
        Circle(c, lat.s / 2.0)
      } else {
        Polygon(convex)
      }
      if !exact.meets(outline, self.margin) {
        // Snapping moves the loops off the exact edges, so the hits on them stay.
        if !any_snap {
          hits = []
        }
      } else if hits.is_empty() {
        hits.push(region.pieces.length())
      }
    }
    let whole = () => {
      let around = if lat.round {
        [GridPiece::arc(c, lat.s / 2.0, 0.0, @values.TAU)]
      } else {
        ring_pieces(convex.pts)
      }
      out.push(self, at, true, [around], lat.cell_area)
    }
    if hits.is_empty() {
      if region.contains(c) {
        whole()
      }
      continue
    }
    let clip = region.clip_at(hits, field_clip, keepout_clip, (f, k) => {
      if f == Free || k == Free {
        Free
      } else {
        Snap
      }
    })
    match clip {
      Whole => ()
      Free => {
        let cell : FreeCell = if lat.round {
          Circle(c, lat.s / 2.0)
        } else {
          Polygon(convex)
        }
        match region.clip_cell(cell) {
          Some(pieces) => {
            let area = sum_areas(pieces)
            if area > 1.0e-9 {
              out.push(self, at, false, pieces.map(p => p.0), area)
            }
          }
          None =>
            warnings.push(
              "cell (\{i}, \{j}) could not be trimmed to the field and was left solid",
            )
        }
      }
      Snap => {
        if hits.all(h => region.pieces.get(h) is Some(Line(lattice=true, ..))) {
          let inside = key.tiles
            .map(t => t.map(q => q + c))
            .filter(t => region.contains(poly_centroid(t)))
          if inside.is_empty() {
            continue
          }
          let mut area = 0.0
          for t in inside {
            area += poly_area(t)
          }
          if area >= lat.cell_area * (1.0 - 1.0e-9) {
            whole()
          } else {
            out.push(
              self,
              at,
              false,
              union_tiles(inside).map(ring_pieces),
              area,
            )
          }
          continue
        }
        if region.holds(convex.pts) {
          whole()
          continue
        }
        for part in key.parts {
          let q = part.map(p => p + c)
          if region.holds(q) {
            out.push(self, at, false, [ring_pieces(q)], poly_area(q))
            break
          }
        }
      }
    }
  }
  out
}

///|
/// The opening as regions: each counter-clockwise loop an outer loop, each clockwise loop a hole
/// of the innermost one that holds it (`GridCell::regions`).
fn GridCell::regions(self : GridCell) -> Array[@values.Region2] raise Failure {
  let refused = (why : String) => grid_refused("the field: \{why}")
  let outers : Array[(@values.Loop2, Double, Array[@values.Loop2])] = []
  let holes = []
  for ring in self.loops {
    let area = @profile.Loop2Geom::signed_area(ring)
    if area > 0.0 {
      outers.push((ring, area, []))
    } else if area < 0.0 {
      holes.push(ring)
    } else {
      raise refused("a cell's loop has no decided orientation")
    }
  }
  for hole in holes {
    guard hole.segs.get(0) is Some(first) else {
      raise refused("a cell's hole is empty")
    }
    let probe = @profile.Seg2Geom::point_at(first, 0.5)
    let mut owner : (Double, Array[@values.Loop2])? = None
    for r in outers {
      if @profile.Loop2Geom::contains(r.0, probe) &&
        !(owner is Some((best, _)) && r.1 >= best) {
        owner = Some((r.1, r.2))
      }
    }
    guard owner is Some((_, list)) else {
      raise refused("a cell's hole lies in no loop")
    }
    list.push(hole)
  }
  outers.map(r => ({ outer: r.0, holes: r.2, } : @values.Region2))
}
