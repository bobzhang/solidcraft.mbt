// Cell Grid: cells over a sketch's profiles, cut from bodies or raised on them. Ported from
// `crates/doc/src/eval_cell_grid.rs`.

///|
/// The most cells one grid cuts.
const MAX_CUT_CELLS : Int32 = 1000

///|
/// The whole number a field gives, `None` where it gives none; `refused` says what is wrong with
/// any other number.
fn Run::whole_in(
  self : Run,
  f : Feature,
  name : String,
  lo : Double,
  hi : Double,
  refused : (String) -> String,
) -> Double? raise Failure {
  if set_in(f.fields, name) is None {
    return None
  }
  let n = self.value_of(f.fields, name, Unitless)
  if !(in_range(n, lo, hi) && n == n.floor()) {
    raise Invalid(refused(shown(n)))
  }
  Some(n)
}

///|
/// The number a field gives, or `other` where it gives none.
fn Run::value_or(
  self : Run,
  f : Feature,
  name : String,
  kind : @expr.Kind,
  other : Double,
) -> Double raise Failure {
  match set_in(f.fields, name) {
    Some(_) => self.value_of(f.fields, name, kind)
    None => other
  }
}

///|
fn CellClip::read(name : String) -> CellClip raise Failure {
  match name {
    "whole" => Whole
    "snap" => Snap
    "free" => Free
    _ => raise Invalid("damaged design: `\{name}` is no way to clip cells")
  }
}

///|
/// The grid's parameters as the feature gives them.
fn Run::cell_grid_spec(
  self : Run,
  f : Feature,
  plane : @values.Plane,
) -> CellGridSpec raise Failure {
  let sides = self
    .whole_in(f, "sides", 3.0, MAX_CELL_SIDES.to_double(), n => {
      "the sides of a cell are a whole number from 3 to \{MAX_CELL_SIDES}, not \{n}"
    })
    .unwrap_or(8.0)
  let anchor = match set_in(f.fields, "anchor") {
    Some(json) => @geom.PlaneGeom::to_local(plane, self.point(Some(json)))
    None => @values.vec2(0.0, 0.0)
  }
  let size = if set_in(f.fields, "size") is Some(_) {
    self.length_of(f, "size")
  } else if set_in(f.fields, "cell_sketch") is Some(_) {
    // A sketched cell has its outline and its pitch, not a size.
    5.0
  } else {
    raise Invalid("a cell grid needs a cell `size` (or a `cell_sketch`)")
  }
  let web = self.length_of(f, "web")
  let angle = self.value_or(f, "angle", Angle, 0.0)
  let snap_inset = self
    .whole_in(f, "snap_inset", 0.0, MAX_SNAP_INSET.to_double(), n => {
      "the snap inset is a whole number of lattice lines from 0 to \{MAX_SNAP_INSET}, not \{n}"
    })
    .unwrap_or(0.0)
  let seed = self
    .whole_in(f, "seed", 0.0, 4294967295.0, n => {
      "the seed is a whole number from 0 to 4294967295, not \{n}"
    })
    .unwrap_or(0.0)
  let irregularity = self.value_or(f, "irregularity", Unitless, 0.7)
  let corner_radius = self.value_or(f, "corner_radius", Length, 0.0)
  let margin = self.value_or(f, "margin", Length, 0.0)
  {
    shape: match f.text("shape", "hexagon") {
      "hexagon" => Hexagon
      "square" => Square
      "triangle" => Triangle
      "circle" => Circle
      "polygon" => Polygon
      "voronoi" => Voronoi
      name => raise Invalid("damaged design: `\{name}` is no shape of cells")
    },
    sides: sides.to_int(),
    square: match f.text("dot_grid", "hexagonal") {
      "hexagonal" => false
      "square" => true
      name => raise Invalid("damaged design: `\{name}` is no grid of cells")
    },
    size,
    web,
    angle,
    anchor,
    clip: CellClip::read(f.text("clip", "snap")),
    keepout_clip: match set_in(f.fields, "keepout_clip") {
      Some(String(name)) => Some(CellClip::read(name))
      Some(_) => raise Invalid("damaged design: `keepout_clip` is no text")
      None => None
    },
    snap_inset: snap_inset.to_int(),
    seed: seed.to_uint64(),
    irregularity,
    corner_radius,
    margin,
  }
}

///|
/// The cell of a sketched grid: the one closed profile of the sketch, in its own coordinates.
fn cell_profile(ss : Solved) -> @values.Loop2 raise Failure {
  let chosen = select_profiles(ss, All, []) catch {
    NotCovered(why) => raise Failure::NotCovered(why)
    e =>
      raise Failure::Invalid(
        "the cell sketch `\{ss.name}` holds no closed profile: \{e.message()}",
      )
  }
  for p in every_profile(ss) {
    let bounding = p.outer_curves.copy()
    for hole in p.hole_curves {
      bounding.append(hole)
    }
    for id in bounding {
      guard ss.sketch.curves.iter().find_first(c => c.id == id) is Some(curve) else {
        continue
      }
      let kind = match curve.kind {
        Ellipse(..) => "an ellipse"
        Spline(..) => "a spline"
        Conic(..) => "a conic"
        _ => continue
      }
      raise Invalid(
        "the cell sketch `\{ss.name}` is bounded by \{kind} (`\{id}`): a cell is made of lines and arcs, not free-form curves",
      )
    }
  }
  match @regions.merge_regions(chosen) {
    [one] if one.holes.is_empty() => one.outer
    [one] =>
      raise Invalid(
        "the cell sketch `\{ss.name}` holds a profile with \{one.holes.length()} holes: a cell is one closed profile without holes",
      )
    many =>
      raise Invalid(
        "the cell sketch `\{ss.name}` holds \{many.length()} closed profiles: a cell is exactly one closed profile",
      )
  }
}

///|
fn Run::sketched_cell(
  self : Run,
  f : Feature,
  id : UInt64,
) -> SketchCell raise Failure {
  let origin = match
    (set_in(f.fields, "cell_origin_x"), set_in(f.fields, "cell_origin_y")) {
    (Some(_), Some(_)) => {
      let x = self.length_of(f, "cell_origin_x")
      Some(@values.vec2(x, self.length_of(f, "cell_origin_y")))
    }
    (None, None) => None
    _ => raise Invalid("a cell origin needs both its x and its y")
  }
  if self.document.feature(id) is None {
    raise Unknown("cell sketch \{id} (it must come earlier in the timeline)")
  }
  let profile = cell_profile(self.sketch_for(f, id, own=true))
  let need = fn(what : String) -> Double raise Failure {
    if set_in(f.fields, what) is None {
      raise Invalid("a sketched cell needs `\{what}`")
    }
    self.length_of(f, what)
  }
  let pitch_x = need("pitch_x")
  let pitch_y = need("pitch_y")
  {
    profile,
    origin,
    pitch_x,
    pitch_y,
    stagger: self.value_or(f, "stagger", Unitless, 0.0),
    cell_angle: self.value_or(f, "cell_angle", Angle, 0.0),
    flip: is_on(f.fields, "flip"),
  }
}

///|
/// Whether a raised cell meets a body: they touch or share material.
fn cell_meets(body : @brep.Brep, cell : @brep.Brep) -> Bool raise Failure {
  meets(body, cell) ||
  (
    !outer_box(body).apart(outer_box(cell)) &&
    boolean_brep(body, cell, Intersect) is Some(_)
  )
}

///|
/// The cells in groups that meet the same bodies, each in the order of the cells
/// (`group_by_targets`).
fn Run::cells_by_targets(
  self : Run,
  f : Feature,
  cells : Array[Tool],
  scope : Array[Int32],
) -> Array[Array[Tool]] raise Failure {
  if scope.length() < 2 || cells.length() < 2 {
    return [cells]
  }
  let here = self.document.component_transform(f.component)
  let met : Array[Array[Int32]] = cells.map(_ => [])
  for t, i in scope {
    let body = self.bodies[i]
    let world = self.world(body)
    let shape = if world == here {
      body.shape
    } else {
      guard here.inverse() is Some(back) else {
        raise Invalid("the component has a singular placement")
      }
      body.shape.at(back.times(world))
    }
    guard shape.brep is Some(brep) else {
      raise NotCovered("`\{body.name}`, which this step works on,")
    }
    for k, cell in cells {
      if cell_meets(brep, cell.brep) {
        met[k].push(t)
      }
    }
  }
  let groups : Array[(Array[Int32], Array[Tool])] = []
  for k, cell in cells {
    match groups.iter().find_first(g => g.0 == met[k]) {
      Some(group) => group.1.push(cell)
      None => groups.push((met[k], [cell]))
    }
  }
  stable_sort(groups, (a, b) => {
    for k, x in a.0 {
      guard b.0.get(k) is Some(y) else { return 1 }
      if x != y {
        return x - y
      }
    }
    a.0.length() - b.0.length()
  })
  groups.map(g => g.1)
}

///|
/// Cells that lie apart as one tool.
fn packed_cells(cells : Array[Tool]) -> Tool raise Failure {
  if cells is [one] {
    return one
  }
  let whole = @boolean.compound(cells.map(t => t.brep)) catch {
    e => raise NotCovered("the cells of a grid (\{e.message()})")
  }
  let roles = []
  for cell in cells {
    roles.append(cell.roles)
  }
  {
    brep: whole.brep,
    roles: whole.faces.map(i => roles.get(i).unwrap_or([])),
    prism: None,
  }
}

///|
/// A step's targets, and the bodies they are now (`boolean_scope`).
fn Run::field_scope(
  self : Run,
  f : Feature,
  operation : String,
) -> (Array[String], Array[Int32]) raise Failure {
  let targets = self.tool_targets(f, operation)
  let named = f.names("targets")
  let named = if named.is_empty() { f.names("participants") } else { named }
  let scope = self
    .targets(f, named.filter(n => n == "*" || self.find(n) is Some(_)))
    .filter(i => {
      // A body the feature names that is gone leaves the others.
      named.is_empty() || named is ["*"] || named.contains(self.bodies[i].name)
    })
  (targets, scope)
}

///|
/// The loops of the profiles a step picks.
fn Run::field_loops(
  self : Run,
  f : Feature,
  ss : Solved,
) -> Array[@values.Loop2] raise Failure {
  let picked = field(f.fields, "profiles").unwrap_or({ "type": "all" })
  let loops = []
  for
    r in @regions.merge_regions(
      select_profiles(ss, Pick::read(Some(picked), 0), self.notes),
    ) {
    loops.push(r.outer)
    loops.append(r.holes)
  }
  loops
}

///|
/// A prism whose caps are named by their heights.
fn field_prism(
  plane : @values.Plane,
  region : @values.Region2,
  lo : Double,
  hi : Double,
) -> Tool raise Failure {
  let interval = Interval::new(lo, hi, ByHeight)
  let made = @extrude.extrude_region(plane, region, lo, hi) catch {
    e => raise extrude_failure(e)
  }
  {
    brep: made.brep,
    roles: made.origins.map(origin => {
      match origin {
        StartCap => [interval.caps.0, ..interval.cap_synonyms.0]
        EndCap => [interval.caps.1, ..interval.cap_synonyms.1]
        _ => []
      }
    }),
    prism: None,
  }
}

///|
fn Run::cell_grid_step(self : Run, f : Feature) -> Unit raise Failure {
  let raised = match f.text("mode", "cut") {
    "cut" => false
    "raised" => true
    mode => raise Invalid("damaged design: `\{mode}` is no way to use cells")
  }
  let operation = if raised { "join" } else { "cut" }
  let (targets, scope) = self.field_scope(f, operation)
  if scope.any(i => self.bodies[i].shape.metal is Some(_)) {
    raise Invalid(
      if raised {
        "not supported yet: a cell grid cannot add cells to sheet metal"
      } else {
        "not supported yet: a cell grid cannot cut sheet metal; use sheet.perforate"
      },
    )
  }
  let through = is_on(f.fields, "through_all")
  if raised && through {
    raise Invalid(
      "a raised cell grid stands `depth` high: give `depth`, not `through_all`",
    )
  }
  let ss = self.profile_sketch(f)
  let loops = self.field_loops(f, ss)
  let spec = self.cell_grid_spec(f, ss.plane)
  let plan = match set_in(f.fields, "cell_sketch") {
    None => spec.plan(loops)
    Some(id) => {
      guard whole(Some(id)) is Some(id) else {
        raise Invalid("damaged design: `cell_sketch` is no sketch")
      }
      spec.plan_sketched(loops, self.sketched_cell(f, id))
    }
  }
  if plan.cells.is_empty() {
    raise Invalid(
      "no cell fits inside the profiles: use smaller cells, a thinner web or `clip: free`",
    )
  }
  if plan.cells.length() > MAX_CUT_CELLS {
    raise Invalid(
      "the grid has \{plan.cells.length()} cells, more than the \{MAX_CUT_CELLS} a cell grid cuts: use larger cells or a smaller field",
    )
  }
  self.notes.append(plan.warnings)
  let names = scope.map(i => self.bodies[i].name)
  let reach = if through {
    if names.is_empty() {
      raise Invalid("through all needs a body to cut")
    }
    self.through_all(f, ss.plane, 0.0, names)
  } else if set_in(f.fields, "depth") is Some(_) {
    self.length_of(f, "depth")
  } else {
    raise Invalid("a cell grid needs a `depth` or `through_all`")
  }
  if !(@values.is_finite(reach) && reach > 0.0) {
    raise Invalid(
      "the depth of a cell grid must be more than 0, not \{shown(reach)}",
    )
  }
  // A through-all reach is to be covered on each side of the plane; an entered depth is the total.
  let (lo, hi) = match f.text("direction", "positive") {
    "positive" => (0.0, reach)
    "negative" => (-reach, 0.0)
    "symmetric" =>
      if through {
        (-reach, reach)
      } else {
        (-reach / 2.0, reach / 2.0)
      }
    way => raise Invalid("damaged design: `\{way}` is no direction")
  }
  within_reach([lo, hi])
  let key = [
    "cell_grid",
    f.id.to_string(),
    ss.revision.to_string(),
    plane_key(ss.plane),
    bits(lo),
    bits(hi),
    ..plan.cells.map(c => {
      let start = match c.loops {
        [ring, ..] if ring.segs is [seg, ..] => {
          let p = @profile.Seg2Geom::point_at(seg, 0.0)
          "\{bits(p.x)},\{bits(p.y)}"
        }
        _ => ""
      }
      "\{c.i},\{c.j},\{c.whole},\{bits(c.area)},\{start}"
    }),
    ..[
      spec.size,
      spec.web,
      spec.angle,
      spec.anchor.x,
      spec.anchor.y,
      spec.irregularity,
      spec.corner_radius,
      spec.margin,
    ].map(bits),
    Json::object(f.fields).stringify(),
    ..names.map(n => {
      match self.find(n) {
        Some(i) if raised => self.bodies[i].shape.revision.to_string()
        _ => ""
      }
    }),
  ].join("|")
  guard self.keep(key, () => {
      let tools = []
      for cell in plan.cells {
        for region in cell.regions() {
          tools.push(field_prism(ss.plane, region, lo, hi))
        }
      }
      let groups = if raised {
        self.cells_by_targets(f, tools, scope)
      } else {
        [tools]
      }
      Tools(groups.map(packed_cells))
    })
    is Tools(tools) else {
    return
  }
  self.apply(f, key, tools, operation, targets)
}
