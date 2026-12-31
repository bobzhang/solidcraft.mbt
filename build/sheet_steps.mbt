// Sheet metal in the timeline: the steps that make, bend, unfold and perforate a sheet, and what
// other steps do to a body that is one. Ported from `sheet_eval`, `convert_to_sheet`,
// `surface_sheet_at`, `surface_edge_pick`, `named_free_edge`, `no_free_edge` and
// `contour_profile` of `crates/doc/src/eval_more.rs`, `absorb_sheet_cuts`, `takes_material`,
// `track_altered_sheets` and `chain_order` of `crates/doc/src/eval.rs`, and `sheet_rule` and
// `rule_values_at` of `crates/doc/src/sheet.rs`. The sheets themselves are `sheetmetal`'s.
//
// A cut is done as on any body, then read onto the sheet, and the body is built again from it.
// A pocket or a countersunk hole in one flat panel is kept as its tool and cut again from every body
// the sheet builds; one that reaches a bend, and a drill's point, are `NotCovered`.
// Where the original has a body this package can't be sure of, the step is `NotCovered`: a
// mirrored sheet takes no more sheet metal features here.
//
// As in the original, a body moved in place leaves its sheet where that was made: the next sheet
// metal feature or cut builds the body there. A copy's sheet goes with it.

///|
/// The sheet a body is, kept beside its shape.
priv struct Metal {
  sheet : @sheetmetal.Sheet
  /// The name of its rule.
  rule : String
  /// Sheets are found from the newest: the step that made it, and which of its sheets it is.
  born : (Int32, Int32)
  /// Why no later sheet metal feature or cut can be worked out on it.
  lost : String?
  /// The step whose change of the body the sheet hasn't (`altered_by`).
  altered : String?
  /// What its perforations take from the body's measure.
  holes : Holes?
  /// What is cut into its panels and not through them.
  pockets : Array[Pocket]
  /// The letters text cut into it, in its flat as a drawing shows it.
  labels : Array[@values.Region2]
  /// Its body was moved in place, and the sheet stayed.
  moved : Bool
  /// What a reader of the design should know of it, though SolidCraft makes it so too.
  remark : String?
  /// The press-in hardware its mounting holes were cut for, in the order they were.
  pressed : Array[PressedIn]
  /// Why that can't be told.
  unpressed : String?
  /// The numbers of its faces that no role names are known to be the original's as far as all its
  /// steps so far can tell (`counts_alike`), and of which steps' faces that was compared.
  counted : Bool
  counted_steps : Array[String]
  /// What the last step has cut from it so far, where that comes in several cuts.
  cuts : StepCuts?
}

///|
/// The cuts of a step that copies several holes: the original reads them onto the sheet at once
/// when the step is done (`absorb_sheet_cuts`), and orders them all by place.
priv struct StepCuts {
  step : UInt64
  /// The body before the step.
  was : Shape
  tools : Array[Operand]
}

///|
/// Whether the name is of a box's face, or of a copy's.
fn Run::of_box(self : Run, name : String) -> Bool {
  guard made_by(name) is Some(maker) else { return false }
  self.document.features.any(f => f.kind == "box" && f.id.to_string() == maker)
}

///|
/// When a pocket is cut out of a sheet's body, on which the order of its faces hangs: the
/// recess of a hole or a box first, then what another step sank, a countersink, a bore last.
#derive(Eq)
priv enum PocketTurn {
  Flat
  Drawn
  Cone
  /// A bore lying in the panel.
  Along
}

///|
fn PocketTurn::of(x : @sheetmetal.Recess) -> PocketTurn {
  if x.shape is Countersink(..) {
    Cone
  } else {
    Flat
  }
}

///|
/// A pocket or a countersunk hole in a panel (`Recess` and `Countersink` of
/// `crates/doc/src/sheet_surface_cuts.rs`): kept as the tool that cut it, in the panel's chart, and
/// cut again from every body built from the sheet.
priv struct Pocket {
  panel : Int32
  tool : Operand
  /// What it takes.
  volume : Double
  turn : PocketTurn
}

///|
/// What perforations take from the measure of a body, which hasn't their holes itself.
pub struct Holes {
  count : Int32
  /// Less than the body's volume.
  volume : Double
  /// More than the body's area.
  area : Double
  /// The centre of what is taken.
  centre : @values.Vec3
  /// Why it can't be told.
  unknown : String?
}

///|
/// The same where `by` puts the body.
pub fn Holes::at(self : Holes, by : Placement) -> Holes {
  { ..self, centre: by.point(self.centre), }
}

///|
fn metal_failure(e : @sheetmetal.SheetError) -> Failure {
  match e {
    Refused(why) => Invalid(why)
    NotCovered(why) => NotCovered(why)
    Broken(why) => NotCovered("sheet metal with \{why}")
  }
}

///|
/// `make`'s, its refusal as a step's.
fn[T] parsed(make : () -> T raise @sheetmetal.SheetError) -> T raise Failure {
  make() catch {
    e => raise metal_failure(e)
  }
}

///|
fn Metal::of(
  sheet : @sheetmetal.Sheet,
  rule : String,
  born : (Int32, Int32),
) -> Metal {
  let holes = try sheet.perforated() catch {
    e =>
      Some({
        count: 0,
        volume: 0.0,
        area: 0.0,
        centre: @values.vec3_zero,
        unknown: Some("\{metal_failure(e).message()} can't be measured yet"),
      })
  } noraise {
    p if p.count == 0 => None
    p =>
      Some({
        count: p.count,
        volume: p.volume,
        area: p.area,
        centre: p.centre,
        unknown: None,
      })
  }
  {
    sheet,
    rule,
    born,
    lost: None,
    altered: None,
    holes,
    pockets: [],
    labels: [],
    moved: false,
    remark: None,
    pressed: [],
    unpressed: None,
    counted: true,
    counted_steps: [],
    cuts: None,
  }
}

///|
/// This sheet's mark on another that a step made of it: what `Metal::of` can't tell.
fn Metal::next(self : Metal, sheet : @sheetmetal.Sheet) -> Metal {
  {
    ..Metal::of(sheet, self.rule, self.born),
    pockets: self.pockets,
    labels: self.labels,
    remark: self.remark,
    pressed: self.pressed,
    unpressed: self.unpressed,
    counted: self.counted,
    counted_steps: self.counted_steps,
  }
}

///|
fn weight(brep : @brep.Brep) -> Double raise Failure {
  guard volume_of(brep) is Some(v) else {
    raise NotCovered("measuring a sheet's body")
  }
  v
}

///|
/// The placement that puts a panel's chart where it is.
fn Metal::chart(self : Metal, panel : Int32) -> Placement raise Failure {
  let p = parsed(() => self.sheet.chart(panel))
  let out = Placement::identity()
  for c, v in [p.x, p.y, p.z, p.shift] {
    out.columns[c][0] = v.x
    out.columns[c][1] = v.y
    out.columns[c][2] = v.z
  }
  out
}

///|
/// The body of the sheet `made` with those of `tools` that go through it cut from its flat and the
/// others kept as pockets of its panels; `None` where one is no such pocket. `now` is the body the
/// tools left.
fn Run::pocketed(
  self : Run,
  metal : Metal,
  tools : Array[Operand],
  now : @brep.Brep,
  f : Feature,
  body : String,
) -> Shape? {
  if tools.is_empty() ||
    metal.altered is Some(_) ||
    metal.moved ||
    metal.holes is Some(_) {
    return None
  }
  let feature = "F\{f.id}"
  let drawn = self.cut_drawn(f)
  try {
    let own = parsed(() => metal.sheet.body(feature~))
    let through = []
    let others = []
    for t in tools {
      match metal.cut_by([t], now, f, own=true, drawn?) {
        Some(_) => through.push(t)
        None => others.push(t)
      }
    }
    let made = if through.is_empty() {
      own
    } else {
      guard metal.cut_by(through, now, f, own=true, drawn?) is Some(made) else {
        return None
      }
      made
    }
    let metal = metal.next(made.sheet)
    let mut left = self.with_pockets(f, metal, made.body, [], false).0
    let pockets = metal.pockets.copy()
    for t in others {
      guard boolean_brep(left, t.brep, Intersect) is Some((chip, _)) else {
        continue
      }
      if f.kind == "hole" &&
        metal.bored_along(t, pockets.length()) is Some((panel, tool)) {
        guard boolean_brep(left, tool.at(metal.chart(panel)).brep, Cut)
          is Some((rest, _)) else {
          return None
        }
        pockets.push({
          panel,
          tool,
          volume: weight(left) - weight(rest),
          turn: Along,
        })
        left = rest
        continue
      }
      let panel = parsed(() => metal.sheet.pocket_in(chip))
      guard metal.chart(panel).inverse() is Some(back) else { return None }
      let tool = t.at(back)
      if t.names.all(n => f.kind == "hole" || cut_wall(f, n.name) == "") &&
        boolean_brep(left, t.brep, Cut) is Some((rest, _)) &&
        sunk_round(moved_brep(chip, back), panel, metal.sheet.rule().thickness)
        is Some(recess) {
        let tool = sunk_tool(pockets.length(), recess, left.tolerance)
        let turn = PocketTurn::of(recess)
        pockets.push({ panel, tool, volume: weight(chip), turn, })
        left = rest
        continue
      }
      let names = tool.names.map(n => {
        match cut_wall(f, n.name) {
          "" => {
            // numbered later on; it had a name up to version 21
            let was = strip_piece(n.name)
            {
              ..FaceName::unverified(""),
              aliases: if was == "" {
                []
              } else {
                [FORMER + was]
              },
            }
          }
          _ if f.kind != "box" => n
          // up to version 21 it was called as on the box, like the wall across from it now
          name =>
            { ..n, name, aliases: [..n.aliases, FORMER + strip_piece(n.name)], }
        }
      })
      pockets.push({
        panel,
        tool: { ..tool, names, },
        volume: weight(chip),
        turn: if t.names.any(n => self.of_box(n.name)) {
          Flat
        } else {
          Drawn
        },
      })
      guard boolean_brep(left, t.brep, Cut) is Some((rest, _)) else {
        return None
      }
      left = rest
    }
    if (weight(left) - weight(now)).abs() > 1.0e-9 * weight(now) {
      return None
    }
    Some(self.sheet_shape(f, body, made, { ..metal, pockets, }))
  } catch {
    _ => None
  }
}

///|
/// The panel a drill bores along, and the tool that bores it there, in the panel's chart; `None`
/// where `t` is no plain drill or runs along no one panel.
fn Metal::bored_along(
  self : Metal,
  t : Operand,
  k : Int32,
) -> (Int32, Operand)? raise Failure {
  let mut wall : (@values.Vec3, @values.Vec3, Double)? = None
  let mut name = ""
  for i, face in t.brep.faces {
    match face.surface {
      Plane(..) | PlaneThrough(..) => ()
      Cylinder(frame~, radius~) => {
        wall = Some((frame.origin, frame.x_axis.cross(frame.y_axis), radius))
        if t.names.get(i) is Some(n) && n.name.contains(":point:") {
          name = n.name
        }
      }
      _ => return None
    }
  }
  guard wall is Some((origin, axis, radius)) else { return None }
  // Its two ends, square to its axis.
  let mut lo = @double.infinity
  let mut hi = @double.neg_infinity
  let at = t.brep.vertices.map(v => (v.point - origin).dot(axis))
  for i, s in at {
    let v = t.brep.vertices[i].point
    if ((v - origin - axis.scale(s)).len() - radius).abs() > 1.0e-7 {
      return None
    }
    lo = fmin(lo, s)
    hi = fmax(hi, s)
  }
  guard hi - lo > 1.0e-6 &&
    at.all(s => s - lo <= 1.0e-7 || hi - s <= 1.0e-7) &&
    parsed(() => {
      self.sheet.bore_along(origin + axis.scale(lo), axis, radius, hi - lo)
    })
    is Some(b) else {
    return None
  }
  let brep = (@primitives.make_cylinder(b.base, b.axis, b.radius, b.height) catch {
      e => raise Kernel("\{e}")
    }).brep
  let names = brep.faces.map(f => {
    FaceName::unverified(if f.surface is Cylinder(..) { name } else { "" })
  })
  let key = [
    b.base.x,
    b.base.y,
    b.base.z,
    b.axis.x,
    b.axis.y,
    b.radius,
    b.height,
  ].map(bits)
  Some(
    (b.panel, { brep, names, key: "bore|\{k}|\{key.join("|")}", trace: None, }),
  )
}

///|
/// `brep`, the body of a sheet, with its pockets cut, its faces' names, and the pockets. Each must
/// take what it did, but where `anew`: there one takes what is left of it, or is gone.
fn Run::with_pockets(
  self : Run,
  f : Feature,
  metal : Metal,
  brep : @brep.Brep,
  names : Array[FaceName],
  anew : Bool,
) -> (@brep.Brep, Array[FaceName], Array[Pocket]) raise Failure {
  let mut brep = brep
  let mut names = names
  let all = metal.pockets
  let kept : Array[Pocket?] = all.map(_ => None)
  let of = (turn : PocketTurn) => {
    Array::makei(all.length(), i => i).filter(i => all[i].turn == turn)
  }
  for i in of(Flat) + of(Drawn) + of(Cone).rev() + of(Along) {
    let p = all[i]
    let tool = p.tool.at(metal.chart(p.panel))
    guard boolean_brep(brep, tool.brep, Cut) is Some((left, origins)) else {
      raise NotCovered("a pocket that takes a whole sheet")
    }
    let whole = weight(brep)
    let volume = whole - weight(left)
    if !anew && (volume - p.volume).abs() > 1.0e-9 * whole {
      raise NotCovered("a pocket in a sheet that a later step reaches")
    }
    if anew && volume <= 1.0e-12 * whole {
      continue
    }
    kept[i] = Some(if anew { { ..p, volume, } } else { p })
    let (left, origins) = if p.turn is Cone {
      half_last(left, origins)
    } else {
      (left, origins)
    }
    names = derived_names(
      origins,
      [names, tool.names],
      adjacent_faces(left),
      () => face_middles(left),
      self.document.format >= 29,
      f.id,
    )
    brep = left
  }
  (brep, names, kept.filter_map(p => p))
}

///|
/// `brep` with its faces in this order.
fn refaced(brep : @brep.Brep, order : Array[Int32]) -> @brep.Brep raise Failure {
  let at = order.map(_ => 0)
  for i, was in order {
    at[was] = i
  }
  canonical({
    ..brep,
    faces: order.map(i => brep.faces[i]),
    shells: brep.shells.map(shell => {
      match shell {
        Faces(faces~, wires~) => {
          let faces = faces.map(x => { ..x, face: at[x.face], })
          faces.sort_by_key(x => x.face)
          Faces(faces~, wires~)
        }
        other => other
      }
    }),
    edges: brep.edges.map(e => {
      ..e,
      uses: e.uses.map(u => { ..u, face: at[u.face], }),
    }),
  })
}

///|
/// `brep`, a sheet a countersink was cut from, with the half of the round wall below it that the
/// cone's seam doesn't reach moved behind the other faces of the sheet, where the original's kernel
/// puts it.
fn half_last(
  brep : @brep.Brep,
  origins : Array[Array[(Int32, Int32)]],
) -> (@brep.Brep, Array[Array[(Int32, Int32)]]) raise Failure {
  let n = brep.faces.length()
  let tool = origins.search_by(from => from.any(o => o.0 == 1)).unwrap_or(n)
  let cones = Array::makei(n, i => i).filter(i => {
    i >= tool && brep.faces[i].surface is Cone(..)
  })
  guard cones is [cone] &&
    brep.edges
    .iter()
    .find_first(e => e.uses.length() == 2 && e.uses.all(u => u.face == cone))
    is Some(seam) else {
    return (brep, origins)
  }
  // The walls below the cone, and those of them the seam ends on.
  let walls : Array[Int32] = []
  let met : Array[Int32] = []
  for e in brep.edges {
    guard e.uses.any(u => u.face == cone) else { continue }
    let ends = [e.vertices.0, e.vertices.1].any(v => {
      v == seam.vertices.0 || v == seam.vertices.1
    })
    for u in e.uses {
      if brep.faces[u.face].surface is Cylinder(..) {
        if !walls.contains(u.face) {
          walls.push(u.face)
        }
        if ends && !met.contains(u.face) {
          met.push(u.face)
        }
      }
    }
  }
  guard walls.length() == 2 &&
    walls.filter(w => w < tool && !met.contains(w)) is [half] else {
    return (brep, origins)
  }
  let order = Array::makei(n, i => {
    if i < half || i >= tool {
      i
    } else if i == tool - 1 {
      half
    } else {
      i + 1
    }
  })
  (refaced(brep, order), order.map(i => origins[i]))
}

///|
/// The pockets of a recognized sheet, as the tools that cut them in their panels' charts
/// (`recessed` and `countersunk_named` of `crates/doc/src/sheet_surface_convert.rs`).
fn sunk_pockets(made : @sheetmetal.Made) -> Array[Pocket] raise Failure {
  made.sunk.mapi((k, x) => {
    panel: x.panel,
    tool: sunk_tool(k, x, made.body.tolerance),
    volume: 0.0,
    turn: PocketTurn::of(x),
  })
}

///|
/// The tool that cuts `x` from a body of this tolerance, in the panel's chart.
fn sunk_tool(
  k : Int32,
  x : @sheetmetal.Recess,
  tolerance : Double,
) -> Operand raise Failure {
  let t = x.thickness
  let margin = t * 1.0e-3 + 2.0 * tolerance
  let at = if x.far { t } else { 0.0 }
  // out of the face it opens from
  let up = if x.far { 1.0 } else { -1.0 }
  let brep = match x.shape {
    Flat(region) => {
      let (lo, hi) = if x.far {
        (t - x.depth, t + margin)
      } else {
        (-margin, x.depth)
      }
      let plane : @values.Plane = {
        origin: @values.vec3_zero,
        x: @values.vec3(1.0, 0.0, 0.0),
        y: @values.vec3(0.0, 1.0, 0.0),
      }
      let tool = @extrude.extrude_region(plane, region, lo, hi) catch {
        Invalid(m) | Failed(m) => raise Failure::Kernel(m)
      }
      // the floor before the walls
      let order = Array::makei(tool.brep.faces.length(), i => i)
      let flat = i => {
        tool.brep.faces[i].surface is Plane(u_axis~, v_axis~, ..) &&
        u_axis.z.abs() < 1.0e-9 &&
        v_axis.z.abs() < 1.0e-9
      }
      refaced(tool.brep, order.filter(flat) + order.filter(i => !flat(i)))
    }
    Countersink(centre~, radius~, end~) => {
      let slope = (radius - end) / x.depth
      let full = x.depth >= t - 1.0e-4
      // A little past its end, into the bore below it or out of the other face.
      let extra = if end <= 1.0e-6 {
        0.0
      } else if full {
        fmin(margin, 0.5 * end / slope)
      } else {
        fmin(end * 0.1 / slope, (t - x.depth) * 0.5)
      }
      let long = x.depth + extra
      let tip = fmax(radius - long * slope, 0.0)
      let (sin, cos) = @det.sin_cos(0.613)
      let points = [@values.vec2(radius, 0.0)]
      if tip > 1.0e-9 {
        points.push(@values.vec2(tip, -long))
      }
      points.push(@values.vec2(0.0, -long))
      points.push(@values.vec2(0.0, margin))
      points.push(@values.vec2(radius, margin))
      let tool = @primitives.revolve_region(
        {
          origin: @values.vec3(centre.x, centre.y, at),
          x: @values.vec3(cos, sin, 0.0),
          y: @values.vec3(0.0, 0.0, up),
        },
        { outer: @values.Loop2::polygon(points), holes: [], },
        @values.vec2_zero,
        @values.vec2(0.0, 1.0),
        6.283185307179586,
      ) catch {
        e => raise Failure::Kernel(e.message())
      }
      tool.brep
    }
  }
  {
    brep,
    names: brep.faces.map(_ => FaceName::unverified("")),
    key: "sunk|\{k}|\{brep.vertices.map(v => vec_key(v.point)).join(";")}",
    trace: None,
  }
}

///|
/// The recess a round tool sank into `panel`, whose chart has the `chip` it took: a ring or a
/// disc down to a floor, or a cone down to the hole. None for any other.
fn sunk_round(
  chip : @brep.Brep,
  panel : Int32,
  thickness : Double,
) -> @sheetmetal.Recess? {
  let near = 1.0e-7
  let mut centre : @values.Vec2? = None
  for face in chip.faces {
    match face.surface {
      Plane(_) => ()
      Cylinder(frame~, ..) | Cone(frame~, ..) => {
        let c = @values.vec2(frame.origin.x, frame.origin.y)
        if frame.x_axis.z.abs() > 1.0e-9 ||
          frame.y_axis.z.abs() > 1.0e-9 ||
          (centre is Some(known) && (known - c).len() > near) {
          return None
        }
        centre = Some(c)
      }
      _ => return None
    }
  }
  guard centre is Some(centre) else { return None }
  // Each rim: its height and its radius.
  let rims : Array[(Double, Double)] = []
  for v in chip.vertices {
    let rim = (v.point.z, (@values.vec2(v.point.x, v.point.y) - centre).len())
    if !rims.any(r => (r.0 - rim.0).abs() <= near && (r.1 - rim.1).abs() <= near) {
      rims.push(rim)
    }
  }
  stable_sort(rims, (a, b) => a.compare(b))
  let recess = (far, shape, depth) => {
    Some(({ panel, far, shape, depth, thickness, } : @sheetmetal.Recess))
  }
  let low = rims.iter().fold(init=@double.infinity, (m, r) => fmin(m, r.0))
  let high = rims.iter().fold(init=-@double.infinity, (m, r) => fmax(m, r.0))
  let far = (high - thickness).abs() <= near
  if far == (low.abs() <= near) || !(high - low > near) {
    return None
  }
  let (opening, floor) = if far { (high, low) } else { (low, high) }
  let at = (z : Double) => {
    rims.filter(r => (r.0 - z).abs() <= near).map(r => r.1)
  }
  let widest = (z : Double) => at(z).iter().fold(init=0.0, (m, r) => fmax(m, r))
  let narrowest = (z : Double) => {
    at(z).iter().fold(init=@double.infinity, (m, r) => fmin(m, r))
  }
  guard rims.all(r => (r.0 - low).abs() <= near || (r.0 - high).abs() <= near) else {
    return None
  }
  let (radius, end) = (widest(opening), widest(floor))
  if (radius - end).abs() <= near {
    recess(
      far,
      Flat({
        outer: @values.Loop2::circle(centre, radius),
        holes: if narrowest(floor) < radius - near && narrowest(floor) > near {
          [
            {
              segs: [
                Arc(
                  center=centre,
                  radius=narrowest(floor),
                  start=0.0,
                  sweep=-@values.TAU,
                ),
              ],
            },
          ]
        } else {
          []
        },
      }),
      high - low,
    )
  } else if radius > end && (narrowest(opening) - end).abs() <= near {
    recess(far, Countersink(centre~, radius~, end~), high - low)
  } else {
    None
  }
}

///|
/// The names of the faces of `brep` a step made of body `before`, those that nothing says what made
/// after the face each lies on there, and by their place in `brep` where they lie on none.
fn Run::names_by_place(
  self : Run,
  f : Feature,
  before : String,
  brep : @brep.Brep,
  names : Array[FaceName],
) -> Array[FaceName] {
  let unnamed = []
  for i, n in names {
    if n.unnamed(f.id) {
      unnamed.push(i)
    }
  }
  if unnamed.is_empty() {
    return names
  }
  let own = names.copy()
  for i in unnamed {
    own[i] = { ..names[i], name: "F\{f.id}:face:\{i}", verified: false, }
  }
  if self.bodies.iter().find_first(b => b.name == before) is Some(was) &&
    was.shape.brep is Some(old) {
    for k, n in names_lain_on(brep, unnamed, old, was.shape.faces) {
      if n is Some(n) {
        // what it lies on may have had another name up to version 21
        let was = [
          ..names[unnamed[k]].aliases,
          ..was.shape.faces
          .iter()
          .find_first(face => face.name == n)
          .map_or([], face => face.aliases),
        ].filter(a => a.has_prefix(FORMER))
        own[unnamed[k]] = {
          ..FaceName::unverified(n),
          aliases: was[:1].to_owned(),
        }
      }
    }
  }
  derived_names(
    own.mapi((i, _) => [(0, i)]),
    [own],
    adjacent_faces(brep),
    () => face_middles(brep),
    self.document.format >= 29,
    f.id,
  )
}

///|
/// The steps whose walls are numbered in `brep` as the original numbers them, as names write them:
/// holes, and patterns of nothing but holes. Where one copies several, only plain ones: the
/// original orders the recesses of such copies otherwise, and the walls of copied slots and
/// pockets too.
fn Run::hole_steps(
  self : Run,
  brep : @brep.Brep,
  names : Array[FaceName],
) -> Array[String] {
  let out = []
  for f in self.document.features {
    let own = "F\{f.id}"
    if f.kind == "hole" ||
      (
        self.copies_only_holes(f) &&
        (
          !self.copies_holes(f) ||
          names
          .mapi((i, n) => {
            !n.name.has_prefix("\{own}:") ||
            brep.faces[i].surface is Cylinder(..)
          })
          .all(x => x)
        )
      ) {
      out.push(own)
    }
  }
  out
}

///|
fn Run::copies_only_holes(self : Run, f : Feature) -> Bool {
  guard f.kind == "pattern" else { return false }
  let sources = self.document.seeds(f) catch { _ => return false }
  !sources.is_empty() &&
  sources.all(id => self.document.feature(id) is Some(g) && g.kind == "hole")
}

///|
/// Whether the faces of a sheet's body are numbered as in the original as far as is known: it was
/// converted from a body, only holes, boxes, extrudes and patterns of holes cut it, no cut or copy
/// touches another or the sheet's border, and only edge flanges were added. Where one cut meets
/// another the original's kernel moves some of the walls behind the others.
fn Run::counts_alike(
  self : Run,
  brep : @brep.Brep,
  names : Array[FaceName],
) -> Bool {
  let steps = self.document.features
  let of = (i : Int32) => {
    guard names[i].name.strip_prefix("F") is Some(rest) else { return None }
    let id = rest.iter().take_while(c => c is ('0'..<='9')).collect()
    steps.search_by(f => f.id.to_string() == String::from_array(id))
  }
  guard steps.search_by(f => f.kind.has_prefix("sheet_")) is Some(first) else {
    return false
  }
  let makers = Array::makei(names.length(), of)
  guard steps[first].kind is "sheet_convert" &&
    makers.all(maker => {
      guard maker is Some(i) else { return false }
      i <= first ||
      steps[i].kind
      is ("hole" | "box" | "extrude" | "sheet_flange" | "sheet_unfold") ||
      self.copies_only_holes(steps[i])
    }) else {
    return false
  }
  let cut : Array[Int32?] = makers.map(maker => {
    match maker {
      Some(i) if i > first && !steps[i].kind.has_prefix("sheet_") => Some(i)
      _ => None
    }
  })
  // The faces of one hole hang together and turn about one axis.
  let near = Array::makei(names.length(), _ => [])
  for pair in adjacent_faces(brep) {
    let (a, b) = pair
    match (cut[a], cut[b]) {
      (Some(x), Some(y)) => {
        guard x == y else { return false }
        near[a].push(b)
        near[b].push(a)
      }
      (Some(_), None) => if names[b].name.contains(":side") { return false }
      (None, Some(_)) => if names[a].name.contains(":side") { return false }
      _ => ()
    }
  }
  let axis = (i : Int32) => {
    match brep.faces[i].surface {
      Cylinder(frame~, ..) | Cone(frame~, ..) =>
        Some((frame.origin, frame.x_axis.cross(frame.y_axis)))
      _ => None
    }
  }
  let seen = Array::make(names.length(), false)
  for start in 0..<names.length() {
    guard cut[start] is Some(step) &&
      !(steps[step].kind is ("box" | "extrude")) &&
      !seen[start] else {
      continue
    }
    seen[start] = true
    let todo = [start]
    let mut about = None
    while todo.pop() is Some(i) {
      if axis(i) is Some((at, way)) {
        match about {
          None => about = Some((at, way))
          Some((o, d)) =>
            if d.cross(way).len() > 1.0e-9 || (at - o).cross(d).len() > 1.0e-6 {
              return false
            }
        }
      }
      for k in near[i] {
        if !seen[k] {
          seen[k] = true
          todo.push(k)
        }
      }
    }
  }
  true
}

///|
/// The shape of a sheet just built, its faces named and its pockets cut.
fn Run::sheet_shape(
  self : Run,
  f : Feature,
  body : String,
  made : @sheetmetal.Made,
  metal : Metal,
  anew~ : Bool = false,
  before? : String,
) -> Shape raise Failure {
  let own = made.names.map(n => {
    match n {
      Some(name) =>
        { name, synonyms: [], aliases: [], verified: true, level: false, }
      None => FaceName::unverified("")
    }
  })
  let names = derived_names(
    own.mapi((i, _) => [(0, i)]),
    [own],
    adjacent_faces(made.body),
    () => face_middles(made.body),
    self.document.format >= 29,
    f.id,
    places=made.places,
  )
  let names = fold_names(names, own, made.folds)
  let (brep, names, pockets) = self.with_pockets(
    f,
    metal,
    made.body,
    names,
    anew,
  )
  let names = self.names_by_place(f, before.unwrap_or(body), brep, names)
  let counted = metal.counted &&
    metal.holes is None &&
    self.counts_alike(brep, names)
  Shape::new(Some(brep), self.names_in(body, names), metal={
    ..metal,
    pockets,
    counted,
    counted_steps: if counted {
      self.hole_steps(brep, names)
    } else {
      []
    },
  })
}

///|
/// `sheet_shape` of what `make` builds, kept for the next time it is made from the same. What it
/// says is said each time.
fn Run::sheet_kept(
  self : Run,
  f : Feature,
  key : String,
  body : String,
  metal : (@sheetmetal.Sheet) -> Metal,
  make : () -> @sheetmetal.Made raise @sheetmetal.SheetError,
  finish~ : (@sheetmetal.Made) -> @sheetmetal.Made raise Failure = m => m,
  anew~ : Bool = false,
  before? : String,
) -> Shape raise Failure {
  let shape = self.one("sheet|\{f.id}|\{key}\{self.naming_key(body)}", () => {
    let made = finish(make() catch { e => raise metal_failure(e) })
    let metal = metal(made.sheet)
    let metal = if made.sunk.is_empty() {
      metal
    } else {
      { ..metal, pockets: sunk_pockets(made), }
    }
    let anew = anew || !made.sunk.is_empty()
    let shape = self.sheet_shape(f, body, made, metal, anew~, before?)
    // How a bend's ends came out is said where the bends are made.
    let tells = f.kind
      is ("sheet_flange"
      | "sheet_convert"
      | "sheet_surface_convert"
      | "sheet_recognize")
    let notes = made.notes.filter(n => {
      tells ||
      !(n.has_prefix("no corner relief at ") ||
      n.has_prefix("no bend relief at ") ||
      n.has_prefix("the corner at "))
    })
    { ..shape, said: notes.join("; "), }
  })
  if shape.said != "" {
    self.notes.push(shape.said)
  }
  shape
}

///|
/// What a rule comes to, by what its sheet is made from.
fn rule_key(rule : @sheetmetal.Rule) -> String {
  [
    rule.thickness,
    rule.k_factor,
    rule.bend_radius,
    rule.gap,
    rule.corner_relief_size,
    rule.relief_width,
    rule.relief_depth,
    rule.hem_gap,
  ]
  .map(bits)
  .join(",") +
  (match rule.corner_relief {
    Notch => "n"
    Tear => "t"
    Round => "r"
    Rectangular => "s"
  }) +
  (match rule.bend_relief {
    Rectangular => "s"
    Obround => "o"
    Tear => "t"
  })
}

///|
/// The fields of the built-in rule, which are those a rule leaves out too.
let steel : Map[String, String] = {
  "name": "Steel (mm)",
  "thickness": "2.5 mm",
  "k_factor": "0.44",
  "bend_radius": "Thickness",
  "relief_width": "Thickness",
  "relief_depth": "Thickness * 0.5",
  "corner_relief": "Thickness * 4.0",
  "corner_relief_shape": "notch",
  "bend_relief_shape": "rectangular",
  "hem_gap": "0.01 mm",
  "gap": "Thickness",
  "angle_display": "bend",
  "unfold_method": "k_factor",
}

///|
/// The rule `name`, the active one, or the built-in one (`sheet_rule`).
fn Document::sheet_rule(self : Document, name : String?) -> Map[String, Json] {
  let sheet = match self.root.get("sheet") {
    Some(Object(sheet)) => sheet
    _ => Map([])
  }
  let rules = list_in(sheet, "rules").filter_map(r => {
    match r {
      Object(rule) => Some(rule)
      _ => None
    }
  })
  let want = match (name, sheet.get("active")) {
    (Some(name), _) => Some(name)
    (None, Some(String(active))) => Some(active)
    _ => None
  }
  let built_in = () => {
    let out : Map[String, Json] = Map([])
    for name, value in steel {
      out[name] = Json::string(value)
    }
    out
  }
  if want is Some(want) {
    for rule in rules {
      if rule.get("name") is Some(String(own)) && own == want {
        return rule
      }
    }
    if want == "Steel (mm)" {
      return built_in()
    }
  }
  rules.get(0).unwrap_or(built_in())
}

///|
fn rule_text(rule : Map[String, Json], name : String) -> String {
  match rule.get(name) {
    Some(String(e)) => e
    _ => steel.get(name).unwrap_or("")
  }
}

///|
/// A choice a rule writes: spaces, dashes and capitals don't matter.
fn choice(text : String) -> String {
  text
  .trim()
  .to_owned()
  .to_lower()
  .replace_all(old=" ", new="_")
  .replace_all(old="-", new="_")
}

///|
/// What an expression of a rule comes to: a bare number beside a parameter is in the rule's own
/// unit, and `Thickness` is the sheet's (`rule_expr`).
fn Document::rule_value(
  self : Document,
  units : String,
  e : String,
  kind : @expr.Kind,
  thickness : Double?,
) -> Double raise Failure {
  let scale = match @expr.unit_info(units.trim().to_owned()) {
    Some((Length, scale)) => scale
    _ => 1.0
  }
  let defaults = if kind is Length && scale != 1.0 && !@expr.is_literal(e) {
    { ..@expr.Defaults::default(), len: scale, }
  } else {
    @expr.Defaults::default()
  }
  let value = @expr.eval_with(
    e,
    name => {
      match (name, thickness) {
        ("Thickness", Some(t)) => @expr.Value::length(t)
        _ =>
          match self.values.get(name) {
            Some(v) => v
            None => raise @expr.ExprError("unknown parameter `\{name}`")
          }
      }
    },
    defaults~,
  ) catch {
    why => raise Expression(why.message())
  }
  value.to_kind(kind, defaults~) catch {
    why => raise Expression(why.message())
  }
}

///|
/// `mm` in the design's unit to four places (`format_length`).
fn Document::length_shown(self : Document, mm : Double) -> String {
  let units = match self.root.get("units") {
    Some(String(units)) => units.trim().to_owned()
    _ => "mm"
  }
  match @expr.unit_info(units) {
    Some((Length, scale)) => "\{places(mm / scale, 4)} \{units}"
    _ => "\{places(mm, 4)} mm"
  }
}

///|
/// `x` with `n` decimals.
fn places(x : Double, n : Int32) -> String {
  if x.is_nan() || x.is_inf() {
    return shown(x)
  }
  let mut unit = 1.0
  for _ in 0..<n {
    unit *= 10.0
  }
  let all = (x.abs() * unit).round()
  if all >= 9.0e15 {
    return shown(x)
  }
  let all = all.to_int64()
  let one = unit.to_int64()
  let rest = (all % one).to_string()
  let sign = if x < 0.0 || (x == 0.0 && 1.0 / x < 0.0) { "-" } else { "" }
  if n == 0 {
    return "\{sign}\{all}"
  }
  "\{sign}\{all / one}.\{"0".repeat(n - rest.length())}\{rest}"
}

///|
/// A point as the original's messages have it.
fn mm_spot(p : @values.Vec3) -> String {
  "(\{places(p.x, 3)}, \{places(p.y, 3)}, \{places(p.z, 3)})"
}

///|
fn corner_shape(name : String) -> @sheetmetal.CornerRelief raise Failure {
  match choice(name) {
    "notch" => Notch
    "round" => Round
    "rectangular" => Rectangular
    "tear" => Tear
    _ =>
      raise Invalid(
        "unknown corner relief shape `\{name}` (notch, round, rectangular or tear)",
      )
  }
}

///|
fn relief_shape(name : String) -> @sheetmetal.BendRelief raise Failure {
  match choice(name) {
    "rectangular" => Rectangular
    "obround" => Obround
    "tear" => Tear
    _ =>
      raise Invalid(
        "unknown bend relief shape `\{name}` (rectangular, obround or tear)",
      )
  }
}

///|
/// What a rule comes to for a sheet `thickness` thick, or as thick as the rule says
/// (`rule_values_at`).
fn Document::rule_values(
  self : Document,
  rule : Map[String, Json],
  thickness : Double?,
) -> @sheetmetal.Rule raise Failure {
  let units = match rule.get("units") {
    Some(String(units)) => units
    _ => ""
  }
  let t = match thickness {
    Some(t) => t
    None => self.rule_value(units, rule_text(rule, "thickness"), Length, None)
  }
  if !(t > 0.0 && t < 1.0e4) {
    raise Invalid(
      "the sheet thickness must be more than 0 and less than 10000 mm",
    )
  }
  let with_t = (name : String, kind : @expr.Kind) => {
    self.rule_value(units, rule_text(rule, name), kind, Some(t))
  }
  let method_ = rule_text(rule, "unfold_method")
  let deduction = match choice(method_) {
    "k_factor" | "kfactor" => None
    "deduction" | "bend_deduction" => Some(true)
    "allowance" | "bend_allowance" => Some(false)
    _ =>
      raise Invalid(
        "unknown unfold method `\{method_}` (k_factor, deduction or allowance)",
      )
  }
  let bend_radius = with_t("bend_radius", Length)
  if !(bend_radius >= 0.0) {
    raise Invalid("the bend radius must not be negative")
  }
  let k_factor = match deduction {
    None => with_t("k_factor", Unitless)
    Some(deduction) => {
      let what = if deduction { "deduction" } else { "allowance" }
      if rule_text(rule, "unfold_value").trim().is_empty() {
        raise Invalid(
          "a rule that unfolds by bend \{what} needs its 90° bend \{what} (`unfold_value`)",
        )
      }
      let value = with_t("unfold_value", Length)
      let k = if deduction {
        @sheetmetal.k_of_deduction(
          deduction=value,
          radius=bend_radius,
          thickness=t,
        )
      } else {
        @sheetmetal.k_of_allowance(
          allowance=value,
          radius=bend_radius,
          thickness=t,
        )
      }
      if !(k >= 0.0 && k <= 1.0) {
        let quarter = @values.TAU / 4.0
        let (lo, hi) = if deduction {
          (
            2.0 * (bend_radius + t) - quarter * (bend_radius + t),
            2.0 * (bend_radius + t) - quarter * bend_radius,
          )
        } else {
          (quarter * bend_radius, quarter * (bend_radius + t))
        }
        let len = (mm : Double) => self.length_shown(mm)
        raise Invalid(
          "the 90° bend \{what} \{len(value)} gives a K-factor of \{places(k, 4)}, outside 0 to 1: for \{len(t)} thick at bend radius \{len(bend_radius)} it must be from \{len(lo)} to \{len(hi)}",
        )
      }
      k
    }
  }
  let relief_width = with_t("relief_width", Length)
  let relief_depth = with_t("relief_depth", Length)
  let corner_relief_size = with_t("corner_relief", Length)
  let corner_relief = corner_shape(rule_text(rule, "corner_relief_shape"))
  let bend_relief = relief_shape(rule_text(rule, "bend_relief_shape"))
  let hem_gap = with_t("hem_gap", Length)
  let gap = with_t("gap", Length)
  let display = rule_text(rule, "angle_display")
  if !(choice(display) is ("bend" | "included")) {
    raise Invalid("unknown bend angle display `\{display}` (bend or included)")
  }
  let made : @sheetmetal.Rule = {
    thickness: t,
    k_factor,
    bend_radius,
    gap,
    corner_relief,
    corner_relief_size,
    bend_relief,
    relief_width,
    relief_depth,
    hem_gap,
  }
  made.check() catch {
    e => raise metal_failure(e)
  }
  made
}

///|
/// The name of a rule, and what it comes to for the step.
fn Run::rule_of(
  self : Run,
  f : Feature,
) -> (String, @sheetmetal.Rule) raise Failure {
  let named = match field(f.fields, "rule") {
    Some(String(name)) => Some(name)
    _ => None
  }
  let rule = self.document.sheet_rule(named)
  (rule_text(rule, "name"), self.document.rule_values(rule, None))
}

///|
fn Run::length_if(
  self : Run,
  f : Feature,
  name : String,
) -> Double? raise Failure {
  if field(f.fields, name) is Some(_) {
    Some(self.length_of(f, name))
  } else {
    None
  }
}

///|
/// Refuses a step with a field that isn't read here.
fn Feature::only(
  self : Feature,
  what : String,
  names : Array[String],
) -> Unit raise Failure {
  for name, value in self.fields {
    if !(names.contains(name) || common_fields.contains(name)) &&
      !is_format_mark(name) &&
      !(value is (Null | False | Array([]))) {
      raise NotCovered("\{what} with `\{name}`")
    }
  }
}

///|
/// The fields any feature may have that change nothing here.
let common_fields : Array[String] = [
  "id", "type", "name", "suppressed", "component", "body_names", "param_names", "requested_body_names",
  "name_kept_by",
]

///|
/// The body of a step that starts a sheet, the `k`th it makes.
fn Run::add_sheet(
  self : Run,
  f : Feature,
  k : Int32,
  key : String,
  rule : String,
  make : () -> @sheetmetal.Made raise @sheetmetal.SheetError,
) -> Unit raise Failure {
  let name = self.new_name(f, k)
  let born = (self.at, k)
  let shape = self.sheet_kept(
    f,
    "\{born.0}|\{k}|\{rule}|\{key}",
    name,
    s => Metal::of(s, rule, born),
    make,
  )
  self.add(f, name, shape)
}

///|
fn Run::sheet_base_step(self : Run, f : Feature) -> Unit raise Failure {
  f.only("a base flange", ["sketch", "profiles", "rule", "flip"])
  let ss = self.profile_sketch(f)
  let picked = match field(f.fields, "profiles") {
    Some(json) => json
    None => { "type": "all" }
  }
  let regions = @regions.merge_regions(
    select_profiles(ss, Pick::read(Some(picked), 0), self.notes),
  )
  let (name, rule) = self.rule_of(f)
  let flip = is_on(f.fields, "flip")
  for k, region in regions {
    // The rims are named by the sketch's curves they lie along.
    let keys = region
      .loops()
      .map(l => {
        l.segs.map(s => ss.curves.find_all_along(s).get(0).unwrap_or(""))
      })
    let key = [
      ss.revision.to_string(),
      plane_key(ss.plane),
      picked.stringify(),
      rule_key(rule),
      flip.to_string(),
    ].join("|")
    self.add_sheet(f, k, key, name, () => {
      @sheetmetal.base(rule, ss.plane, region, flip~, feature="F\{f.id}", keys~)
    })
  }
}

///|
/// The curves `ids` in order along the open chain they make (`chain_order`).
fn chain_order(ss : Solved, ids : Array[String]) -> Array[String] raise Failure {
  let loop_ = "the curves close into a loop: an open chain is needed"
  if ids.is_empty() {
    raise Invalid(loop_)
  }
  let tol = 1.0e-5
  let ends = ids.map(id => {
    guard ss.sketch.curve_index(id) is Some(i) else {
      raise Failure::Unknown("curve `\{id}`")
    }
    let pieces = drawn_pieces(ss.sketch, i)
    guard (pieces.get(0), pieces.last()) is (Some(first), Some(last)) else {
      raise Failure::Invalid("curve `\{id}` has no length")
    }
    (first.start(), last.end())
  })
  let near = (p : @values.Vec2, q : @values.Vec2) => p.dist(q) < tol
  let joined = (p : @values.Vec2, skip : Int32) => {
    let mut found = false
    for k, e in ends {
      found = found || (k != skip && (near(e.0, p) || near(e.1, p)))
    }
    found
  }
  let mut start = None
  for k, e in ends {
    if !joined(e.0, k) {
      start = Some((k, e.1))
      break
    } else if !joined(e.1, k) {
      start = Some((k, e.0))
      break
    }
  }
  guard start is Some((first, at)) else { raise Invalid(loop_) }
  let mut at = at
  let order = [first]
  while order.length() < ends.length() {
    let mut next = None
    for k, e in ends {
      if !order.contains(k) && (near(e.0, at) || near(e.1, at)) {
        next = Some((k, e))
        break
      }
    }
    guard next is Some((k, e)) else {
      raise Invalid("the curves are not joined end to end into one chain")
    }
    at = if near(e.0, at) { e.1 } else { e.0 }
    order.push(k)
  }
  order.map(k => ids[k])
}

///|
/// A contour flange's profile end to end, and the key of each of its pieces (`contour_profile`).
fn contour_profile(
  ss : Solved,
  ids : Array[String],
) -> (Array[@values.Seg2], Array[String]) raise Failure {
  let curves = ids.map(id => {
    guard ss.sketch.curve_index(id) is Some(i) else {
      raise Failure::Unknown("curve `\{id}`")
    }
    let pieces = drawn_pieces(ss.sketch, i)
    if pieces.is_empty() {
      raise Failure::Invalid(
        "the curve `\{id}` in a contour flange has no length",
      )
    }
    if pieces.any(s => !(s is (Line(..) | Arc(..)))) {
      raise Failure::Invalid(
        "not supported yet: a contour flange along `\{id}`, neither a line nor a circular arc: a free-form panel's flat has no closed form (#15743)",
      )
    }
    (id, pieces)
  })
  let segs : Array[@values.Seg2] = []
  let keys = []
  for k, curve in curves {
    let (id, pieces) = curve
    guard (pieces.get(0), pieces.last()) is (Some(first), Some(last)) else {
      continue
    }
    let (start, end) = (first.start(), last.end())
    let at = segs.last().map(s => s.end())
    let back = match at {
      Some(at) => end.dist(at) < start.dist(at)
      None =>
        match curves.get(k + 1) {
          Some((_, next)) =>
            [next[0].start(), next[next.length() - 1].end()].any(q => {
              start.dist(q) < 1.0e-6
            })
          None => false
        }
    }
    let n = pieces.length()
    let run = pieces.mapi((i, s) => {
      (s, if n == 1 { id } else { "\{id}.\{i + 1}" })
    })
    let run = if back { run.rev().map(p => (p.0.reversed(), p.1)) } else { run }
    if at is Some(at) && run[0].0.start().dist(at) > 1.0e-5 {
      raise Invalid("the contour flange's curves are not connected end to end")
    }
    for p in run {
      segs.push(p.0)
      keys.push(p.1)
    }
  }
  (segs, keys)
}

///|
fn Run::sheet_contour_step(self : Run, f : Feature) -> Unit raise Failure {
  f.only("a contour flange", [
    "sketch", "curves", "distance", "radius", "rule", "orientation", "symmetric",
    "flip", "reverse",
  ])
  let ss = self.profile_sketch(f)
  let ids = f.names("curves")
  let (segs, keys) = contour_profile(ss, chain_order(ss, ids))
  let distance = self.length_of(f, "distance")
  if !(distance > 0.0) {
    raise Invalid("the contour flange distance must be positive")
  }
  let (name, rule) = self.rule_of(f)
  let radius = self.length_if(f, "radius")
  let orientation = @sheetmetal.Orientation::parse(
    match field(f.fields, "orientation") {
      Some(String(s)) => Some(s)
      _ => None
    },
  ) catch {
    e => raise metal_failure(e)
  }
  let symmetric = is_on(f.fields, "symmetric")
  let flip = is_on(f.fields, "flip")
  let reverse = is_on(f.fields, "reverse")
  let key = [
    ss.revision.to_string(),
    plane_key(ss.plane),
    ids.join(","),
    bits(distance),
    radius.map_or("", bits),
    rule_key(rule),
    f.text("orientation", ""),
    "\{symmetric}\{flip}\{reverse}",
  ].join("|")
  self.add_sheet(f, 0, key, name, () => {
    @sheetmetal.contour(
      rule,
      ss.plane,
      segs,
      distance~,
      radius?,
      orientation~,
      symmetric~,
      flip~,
      reverse~,
      feature="F\{f.id}",
      keys~,
    )
  })
}

///|
/// Why a step found no sheet to work on (`no_sheet`).
fn no_sheet(body : String?) -> Failure {
  match body {
    Some(name) =>
      Invalid(
        "`\{name}` is not a sheet metal body; a solid of even thickness becomes one with Recognize Sheet Metal (sheet.recognize)",
      )
    None => Invalid("there is no sheet metal body")
  }
}

///|
/// The bodies that are sheets, the oldest sheet first.
fn Run::sheets(self : Run) -> Array[(Int32, Metal)] {
  let out = []
  for i, b in self.bodies {
    if b.shape.metal is Some(m) {
      out.push((i, m))
    }
  }
  stable_sort(out, (a, b) => {
    let by = a.1.born.0.compare(b.1.born.0)
    if by != 0 {
      by
    } else {
      a.1.born.1.compare(b.1.born.1)
    }
  })
  out
}

///|
fn body_field(f : Feature) -> String? {
  match field(f.fields, "body") {
    Some(String(name)) => Some(name)
    _ => None
  }
}

///|
/// The sheet of body `i`, where a step can work on it.
fn Run::workable(self : Run, i : Int32) -> Metal raise Failure {
  let body = self.bodies[i]
  guard body.shape.metal is Some(metal) else { raise no_sheet(Some(body.name)) }
  if metal.lost is Some(why) {
    raise NotCovered("sheet metal work on `\{body.name}` after \{why}")
  }
  metal
}

///|
/// Says what a body built again from its sheet doesn't keep (`track_altered_sheets`).
fn Run::note_dropped(self : Run, body : String, metal : Metal) -> Unit {
  if metal.altered is Some(what) {
    self.notes.push(
      "`\{body}` is rebuilt from its sheet metal features: what \{what} changed is not kept (not supported yet)",
    )
  }
}

///|
/// The named body's sheet, or the last one `fits` (`surface_sheet_for`).
fn Run::sheet_for(self : Run, body : String?, fits : (Metal) -> Bool) -> Int32? {
  match body {
    Some(name) =>
      match self.find(name) {
        Some(i) if self.bodies[i].shape.metal is Some(_) => Some(i)
        _ => None
      }
    None => self.sheets().filter(s => fits(s.1)).last().map(s => s.0)
  }
}

///|
/// Of the pieces a fold left of a named edge, the one whose faces only round walls tell apart:
/// SolidCraft 0.70.0 has no name for a round wall a fold turned, so there the piece beside it
/// keeps the whole edge's name. It finds none of the others again, wherever the pick lies.
fn EdgeTable::turned_piece(self : EdgeTable, name : String) -> Int32? {
  let ways = ways_to_split(name)
  let cands = []
  for i, sides in self.sides {
    if sides is [a, b] &&
      self.between(ways, a, b) is Some(level) &&
      level.exactly() {
      cands.push(i)
    }
  }
  if cands.length() < 2 {
    return None
  }
  let round = (wall : String) => {
    self.faces.search_by(f => f.name == wall) is Some(i) &&
    self.brep.faces.get(i) is Some({ surface: Cylinder(..), .. })
  }
  let told = cands.filter(i => {
    self.sides[i].all(f => {
      let (_, around, _) = split_piece(self.faces[f].name)
      !around.is_empty() && around.all(round)
    })
  })
  if told is [i] {
    Some(i)
  } else {
    None
  }
}

///|
/// Where the edge `name` of a sheet's body lies now, for a pick at `near`: the points to look for
/// a free edge at, first its middle (`named_edge_at`). `None` where the name finds none.
fn named_edge(
  shape : Shape,
  name : String,
  near : @values.Vec3,
) -> Array[@values.Vec3]? raise Failure {
  guard EdgeTable::of(shape) is Some(table) else { return None }
  match table.locate(name, near) {
    One(hit) =>
      Some(
        if table.distance(hit.edge, hit.point) <= table.reach() {
          [table.middle(hit.edge), hit.point]
        } else {
          [hit.point]
        },
      )
    Gone => table.turned_piece(name).map(e => [table.middle(e)])
    Pieces(_) | Unsure =>
      match table.turned_piece(name) {
        Some(e) => Some([table.middle(e)])
        None => raise NotCovered("finding the edge `\{elided(name)}` again")
      }
  }
}

///|
fn picked_on(
  sheet : @sheetmetal.Sheet,
  p : @values.Vec3,
) -> @sheetmetal.Pick raise Failure {
  sheet.pick(p) catch {
    e => raise metal_failure(e)
  }
}

///|
/// Of the points a name gives, the one with a free edge of the sheet. `cuts`: or one that a cut
/// left inside a panel.
fn free_at(
  sheet : @sheetmetal.Sheet,
  points : Array[@values.Vec3]?,
  cuts : Bool,
) -> @values.Vec3? raise Failure {
  for p in points.unwrap_or([]) {
    match picked_on(sheet, p) {
      Free => return Some(p)
      LeftByCut if cuts => return Some(p)
      _ => ()
    }
  }
  None
}

///|
/// The body whose sheet a step on edges works on, and where each edge is now
/// (`surface_sheet_at`, `surface_edge_pick`). `cuts`: an edge a cut left inside a panel counts;
/// `flat`: what is said of a sheet laid flat.
fn Run::sheet_edges(
  self : Run,
  f : Feature,
  picks : Array[@values.Vec3],
  cuts~ : Bool,
  flat~ : String,
) -> (Int32, Metal, Array[@values.Vec3]) raise Failure {
  let body = body_field(f)
  let names = f.names("edge_names")
  let none = () => {
    if body is Some(_) || self.sheets().is_empty() {
      return no_sheet(body)
    }
    match picks.get(0) {
      Some(p) =>
        Failure::Invalid(
          "no free edge of the sheet lies at \{mm_spot(p)}: pick one on the sheet",
        )
      None => Failure::Invalid("pick a free edge of the sheet")
    }
  }
  let i = match body {
    Some(_) =>
      match self.sheet_for(body, _ => true) {
        Some(i) => i
        None => raise none()
      }
    None => {
      guard picks.get(0) is Some(p) else { raise none() }
      let all = self.sheets()
      if all.any(s => self.bodies[s.0].component != f.component) {
        raise NotCovered("finding a sheet among several components'")
      }
      if all.any(s => s.1.lost is Some(_)) {
        // Which one it is can't be told.
        if all is [(i, _)] {
          ignore(self.workable(i))
        }
        raise NotCovered("finding a sheet beside one that was changed")
      }
      let mut found = None
      if names.get(0) is Some(name) && name != "" {
        for s in all {
          if found is None &&
            free_at(
              s.1.sheet,
              named_edge(self.bodies[s.0].shape, name, p),
              false,
            )
            is Some(_) {
            found = Some(s.0)
          }
        }
      }
      for left in [false, true] {
        if left && !cuts {
          break
        }
        for s in all {
          if found is None &&
            (match picked_on(s.1.sheet, p) {
              Nothing => false
              LeftByCut => left
              _ => true
            }) {
            found = Some(s.0)
          }
        }
      }
      match found {
        Some(i) => i
        None => raise none()
      }
    }
  }
  let metal = self.workable(i)
  if self.bodies[i].component != f.component {
    raise NotCovered("sheet metal work on a body of another component")
  }
  if metal.sheet.is_unfolded() {
    raise Invalid(flat)
  }
  let at = picks.mapi((k, p) => {
    match names.get(k) {
      None | Some("") => p
      Some(name) =>
        match
          free_at(metal.sheet, named_edge(self.bodies[i].shape, name, p), cuts) {
          Some(p) => p
          None => raise reselect(f, name)
        }
    }
  })
  (i, metal, at)
}

///|
/// Body `i` with its sheet as a step left it.
fn Run::change_sheet(
  self : Run,
  f : Feature,
  i : Int32,
  metal : Metal,
  key : String,
  make : () -> @sheetmetal.Made raise @sheetmetal.SheetError,
  finish~ : (@sheetmetal.Made) -> @sheetmetal.Made raise Failure = m => m,
  anew~ : Bool = false,
) -> Unit raise Failure {
  let body = self.bodies[i]
  let shape = self.sheet_kept(
    f,
    "\{body.shape.revision}|\{key}",
    body.name,
    s => metal.next(s),
    make,
    finish~,
    anew~,
  )
  self.change(i, shape)
  self.note_dropped(body.name, metal)
}

///|
/// A list of points, each a triple or an object with a `point`.
fn edge_picks(
  f : Feature,
) -> Array[(@values.Vec3, Map[String, Json])] raise Failure {
  list_in(f.fields, "edges").map(json => {
    let (at, own) = match json {
      Object(own) => (own.get("point"), own)
      at => (Some(at), Map([]))
    }
    guard at is Some(at) && points_in(Some([at])) is Some([p]) else {
      raise Failure::Invalid("damaged design: `edges` is not a list of points")
    }
    (p, own)
  })
}

///|
fn points_key(points : Array[@values.Vec3]) -> String {
  points.map(vec_key).join(";")
}

///|
/// The rule of a sheet as a later step reads it, at the sheet's own thickness.
fn Run::rule_at(self : Run, metal : Metal) -> @sheetmetal.Rule raise Failure {
  self.document.rule_values(
    self.document.sheet_rule(Some(metal.rule)),
    Some(metal.sheet.rule().thickness),
  )
}

///|
fn Run::sheet_flange_step(self : Run, f : Feature) -> Unit raise Failure {
  let edges = edge_picks(f)
  let (i, metal, at) = self.sheet_edges(
    f,
    edges.map(e => e.0),
    cuts=true,
    flat="refold the sheet before adding flanges",
  )
  f.only("an edge flange", [
    "edges", "edge_names", "height", "angle", "radius", "position", "flip", "body",
    "height_from", "corner_relief_shape", "corner_relief", "bend_relief_shape", "offset",
    "start_setback", "end_setback", "start_extension", "end_extension", "k_factor",
    "bend_allowance", "corners",
  ])
  let corners = []
  for json in list_in(f.fields, "corners") {
    guard json is Object(own) else {
      raise Invalid("damaged design: a corner is not whole")
    }
    corners.push(self.corner_choice(own))
  }
  if corners.length() > 2000 {
    raise Invalid("at most 2000 flange corner choices are supported")
  }
  let height = self.length_of(f, "height")
  let angle = self.value_of(f.fields, "angle", Angle)
  let rule = self.rule_at(metal)
  let radius = self.length_if(f, "radius").unwrap_or(rule.bend_radius)
  let height_from = match field(f.fields, "height_from") {
    Some(String(name)) => parsed(() => @sheetmetal.HeightFrom::parse(name))
    _ => Outer
  }
  let zero = (name : String) => self.length_if(f, name).unwrap_or(0.0)
  let offset = zero("offset")
  let setback = (zero("start_setback"), zero("end_setback"))
  let extension = (zero("start_extension"), zero("end_extension"))
  let flanges = edges.mapi((k, e) => {
    let own = e.1
    if own.get("segments") is Some(Array([_, ..])) {
      raise Failure::NotCovered("a flange in segments along its edge")
    }
    let value = (name : String, kind : @expr.Kind) => {
      if field(own, name) is Some(_) {
        Some(self.value_of(own, name, kind))
      } else {
        None
      }
    }
    let one : @sheetmetal.FlangeEdge = {
      at: at[k],
      height: value("height", Length),
      angle: value("angle", Angle),
    }
    one
  })
  let corner_relief = match
    (field(f.fields, "corner_relief_shape"), self.length_if(f, "corner_relief")) {
    (None, None) => None
    (shape, size) =>
      Some(
        (
          match shape {
            Some(String(name)) => corner_shape(name)
            _ => metal.sheet.rule().corner_relief
          },
          size.unwrap_or(metal.sheet.rule().corner_relief_size),
        ),
      )
  }
  let bend_relief = match field(f.fields, "bend_relief_shape") {
    Some(String(name)) => Some(relief_shape(name))
    _ => None
  }
  let k_factor = if field(f.fields, "k_factor") is Some(_) {
    Some(self.value_of(f.fields, "k_factor", Unitless))
  } else {
    None
  }
  let allowance = self.length_if(f, "bend_allowance")
  let position = parsed(() => {
    @sheetmetal.Position::parse(f.text("position", "inside"))
  })
  let flip = is_on(f.fields, "flip")
  let key = [
    ..flanges.map(e => {
      "\{vec_key(e.at)},\{e.height.map_or("", bits)},\{e.angle.map_or("", bits)}"
    }),
    ..[
      height,
      angle,
      radius,
      offset,
      setback.0,
      setback.1,
      extension.0,
      extension.1,
    ].map(bits),
    f.text("position", ""),
    f.text("height_from", ""),
    f.text("corner_relief_shape", ""),
    corner_relief.map_or("", r => bits(r.1)),
    f.text("bend_relief_shape", ""),
    k_factor.map_or("", bits),
    allowance.map_or("", bits),
    flip.to_string(),
    ..corners.map(c => c.key()),
  ].join("|")
  self.change_sheet(
    f,
    i,
    metal,
    key,
    () => {
      metal.sheet.flange(
        flanges,
        height~,
        angle~,
        radius~,
        position~,
        height_from~,
        flip~,
        offset~,
        setback~,
        extension~,
        corner_relief?,
        bend_relief?,
        k_factor?,
        allowance?,
        feature="F\{f.id}",
      )
    },
    finish=made => {
      if corners.is_empty() {
        made
      } else {
        self.flange_corners(f, self.bodies[i].name, metal, made, corners)
      }
    },
  )
}

///|
fn Run::sheet_hem_step(self : Run, f : Feature) -> Unit raise Failure {
  let edges = edge_picks(f)
  let (i, metal, at) = self.sheet_edges(
    f,
    edges.map(e => e.0),
    cuts=false,
    flat="refold the sheet before adding hems",
  )
  f.only("a hem", ["edges", "edge_names", "length", "gap", "flip", "body"])
  let length = self.length_of(f, "length")
  let gap = match self.length_if(f, "gap") {
    Some(gap) => gap
    None => self.rule_at(metal).hem_gap
  }
  let flip = is_on(f.fields, "flip")
  // It speaks of the picks, not of where their edges are now.
  let said = edges.mapi((k, e) => (mm_spot(at[k]), mm_spot(e.0)))
  let before = self.notes.length()
  self.change_sheet(
    f,
    i,
    metal,
    "\{points_key(at)}|\{bits(length)}|\{bits(gap)}|\{flip}",
    () => metal.sheet.hem(at, length~, gap~, flip~, feature="F\{f.id}"),
  )
  for k in before..<self.notes.length() {
    let mut note = self.notes[k]
    for s in said {
      note = note.replace(
        old="the hem on the edge at \{s.0} ",
        new="the hem on the edge at \{s.1} ",
      )
    }
    self.notes[k] = note
  }
}

///|
fn Run::sheet_unfold_step(self : Run, f : Feature) -> Unit raise Failure {
  f.only("an unfold", ["body", "refold", "fixed"])
  let refold = is_on(f.fields, "refold")
  let body = body_field(f)
  guard self.sheet_for(body, m => m.sheet.is_unfolded() == refold) is Some(i) else {
    raise match body {
      Some(_) => no_sheet(body)
      None =>
        Invalid(
          if refold {
            "Refold folds back a sheet that Unfold laid flat, and this design has none: to bend an edge, start a sheet with Flange, then add an edge flange"
          } else {
            "no sheet metal body to unfold"
          },
        )
    }
  }
  let metal = self.workable(i)
  // Named, it may lie as asked already: it is built again as it is.
  if metal.sheet.is_unfolded() != refold {
    raise NotCovered(
      if refold {
        "refolding a sheet that isn't unfolded"
      } else {
        "unfolding an unfolded sheet"
      },
    )
  }
  let fixed = match field(f.fields, "fixed") {
    Some(json) if !refold => {
      guard points_in(Some([json])) is Some([p]) else {
        raise Invalid("damaged design: `fixed` is not a point")
      }
      Some(p)
    }
    _ => None
  }
  self.change_sheet(f, i, metal, "\{refold}|\{fixed.map_or("", vec_key)}", () => {
    if refold {
      metal.sheet.refold(feature="F\{f.id}")
    } else {
      metal.sheet.unfold(fixed?, feature="F\{f.id}")
    }
  })
}

///|
/// Perforates a sheet: its body gets the holes with `cut: model`, else it stays as it is and
/// measures otherwise.
fn Run::sheet_perforate_step(self : Run, f : Feature) -> Unit raise Failure {
  let body = body_field(f)
  guard self.sheet_for(body, _ => true) is Some(i) else { raise no_sheet(body) }
  let metal = self.workable(i)
  if metal.altered is Some(what) {
    raise NotCovered("a perforation after \{what} changed the body")
  }
  let diameter = self.length_of(f, "diameter")
  let pitch = self.length_of(f, "pitch")
  let margin = self.length_if(f, "margin").unwrap_or(diameter)
  let square = match field(f.fields, "pattern") {
    None | Some(String("staggered")) => false
    Some(String("square")) => true
    Some(other) =>
      raise Invalid(
        "perforation pattern \{other.stringify()}: use \"staggered\" or \"square\"",
      )
  }
  if !(diameter > 0.0 && pitch > diameter && margin >= 0.0) {
    raise Invalid(
      "perforation needs diameter > 0, pitch > diameter and margin >= 0 (diameter \{shown(diameter)}, pitch \{shown(pitch)}, margin \{shown(margin)})",
    )
  }
  let model = match field(f.fields, "cut") {
    None | Some(String("annotate")) => false
    Some(String("model")) => true
    Some(other) =>
      raise Invalid(
        "perforation cut \{other.stringify()}: use \"annotate\" or \"model\"",
      )
  }
  f.only("a perforation", [
    "body", "diameter", "pitch", "margin", "pattern", "cut", "sketch", "profiles",
  ])
  if !model && !metal.pockets.is_empty() {
    raise NotCovered("a perforation of a sheet with pockets")
  }
  let feature = "F\{f.id}"
  let mut key = "\{bits(diameter)}|\{bits(pitch)}|\{bits(margin)}|\{square}"
  let outline = match field(f.fields, "sketch") {
    None | Some(Null) => None
    Some(_) => {
      let ss = self.profile_sketch(f)
      let picked = match field(f.fields, "profiles") {
        Some(json) => json
        None => { "type": "all" }
      }
      let regions = select_profiles(ss, Pick::read(Some(picked), 0), self.notes)
      key = "\{key}|\{ss.revision}|\{plane_key(ss.plane)}|\{picked.stringify()}"
      let within = parsed(() => {
        metal.sheet.perforation_outline(ss.plane, regions)
      })
      if within.is_empty() {
        self.notes.push(
          "the perforation's outline does not overlap the sheet, so it holds no holes",
        )
      }
      Some(within)
    }
  }
  if model {
    // The body is built again with the holes.
    return self.change_sheet(f, i, metal, key, anew=true, () => {
      metal.sheet
      .perforate(
        diameter~,
        pitch~,
        margin~,
        square~,
        outline?,
        model~,
        feature~,
      )
      .body(feature~)
    })
  }
  let was = self.bodies[i].shape
  // Another revision: the same record measures otherwise.
  let shape = self.one("perforate|\{f.id}|\{was.revision}|\{key}", () => {
    let sheet = metal.sheet.perforate(
      diameter~,
      pitch~,
      margin~,
      square~,
      outline?,
      feature~,
    ) catch {
      e => raise metal_failure(e)
    }
    Shape::new(
      was.brep,
      was.faces,
      metal=Metal::of(sheet, metal.rule, metal.born),
    )
  })
  self.change(i, shape)
}

///|
/// Convert and Recognize (`convert_to_sheet`): a body, read as a sheet of the rule's thickness.
fn Run::sheet_convert_step(self : Run, f : Feature) -> Unit raise Failure {
  let recognize = f.kind == "sheet_recognize"
  let name = f.text("body", "")
  guard self.find(name) is Some(i) else { raise Unknown("body `\{name}`") }
  let (rule_name, rule) = self.rule_of(f)
  let what = if recognize { "recognising a sheet" } else { "a conversion" }
  let shared = ["body", "rule", "bends", "edge_names", "face_names"]
  f.only(
    what,
    shared +
    (match f.kind {
      "sheet_recognize" => ["face", "skip"]
      "sheet_convert" => ["face", "faces", "direction", "keep_body"]
      _ => ["skip", "direction", "keep_body"]
    }),
  )
  let was = self.bodies[i]
  guard was.shape.brep is Some(brep) else {
    raise NotCovered("`\{name}`, which this step works on,")
  }
  let points = (name : String) => {
    list_in(f.fields, name).map(json => {
      let at = match json {
        Object(own) => own.get("point")
        at => Some(at)
      }
      guard at is Some(at) && points_in(Some([at])) is Some([p]) else {
        raise Failure::Invalid(
          "damaged design: `\{name}` is not a list of points",
        )
      }
      p
    })
  }
  let face = match field(f.fields, "face") {
    Some(json) => {
      guard points_in(Some([json])) is Some([p]) else {
        raise Invalid("damaged design: `face` is not a point")
      }
      Some(p)
    }
    None => None
  }
  let edges = f.names("edge_names")
  let table = EdgeTable::of(was.shape)
  let bends = points("bends").mapi((k, p) => {
    match (edges.get(k), table) {
      (None | Some(""), _) | (_, None) => p
      (Some(name), Some(table)) =>
        match table.locate(name, p) {
          One(hit) => hit.point
          Gone => raise reselect(f, name)
          _ =>
            raise Failure::NotCovered(
              "finding the edge `\{elided(name)}` again",
            )
        }
    }
  })
  let faces : @sheetmetal.Faces = match f.kind {
    "sheet_recognize" => OneSide(face~, skip=points("skip"))
    "sheet_convert" => {
      guard face is Some(face) else {
        raise Invalid("damaged design: a conversion of no face")
      }
      Picked([face] + points("faces"))
    }
    _ => AllBut(points("skip"))
  }
  // Each pick in the order of its name.
  let on_faces = match faces {
    OneSide(face~, skip~) => [..face.map_or([], p => [p]), ..skip]
    Picked(of) => of
    AllBut(skip) => skip
  }
  let known : Array[(@values.Vec3, Int32)] = []
  for k, hit in self.named_picks(f, i, on_faces, f.names("face_names")) {
    if hit is Some(face) {
      known.push((on_faces[k], face))
    }
  }
  let outward = !recognize && f.text("direction", "") == "outside"
  let names = was.shape.faces.map(n => n.name)
  let own = if recognize {
    was.name
  } else {
    let asked = f.body_names.get(0).unwrap_or("").trim().to_owned()
    if asked == "" || asked == was.name {
      was.name
    } else {
      self.unique_name(asked)
    }
  }
  let list = (of : Array[@values.Vec3]) => of.map(vec_key).join(";")
  let picked = match faces {
    AllBut(skip) => "but \{list(skip)}"
    Picked(of) => "of \{list(of)}"
    OneSide(face~, skip~) => "side \{face.map_or("", vec_key)} \{list(skip)}"
  }
  let key = "\{was.shape.revision}|\{rule_name}|\{rule_key(rule)}|\{picked}|\{list(bends)}|\{outward}|\{known.map(x => x.1.to_string()).join(",")}"
  let born = (self.at, 0)
  let shape = self.sheet_kept(
    f,
    key,
    own,
    s => Metal::of(s, rule_name, born),
    () => {
      @sheetmetal.from_faces(
        rule,
        brep,
        names,
        faces,
        bends~,
        outward~,
        known~,
        feature="F\{f.id}",
      )
    },
    before=was.name,
  )
  self.change(i, shape)
  // (what was a surface is metal now)
  self.bodies[i] = { ..self.bodies[i], sheet: false, }
  if recognize {
    return
  }
  self.bodies[i] = { ..self.bodies[i], name: own, feature: f.id, }
  self.touch(own)
  if own != was.name {
    self.touched = self.touched.filter(n => n != was.name)
  }
  if is_on(f.fields, "keep_body") {
    let asked = f.body_names.get(1).unwrap_or("").trim().to_owned()
    let kept = self.unique_name(if asked == "" { was.name } else { asked })
    self.add_copy(f, was, kept, Placement::identity(), 1, was.component)
  }
}

///|
/// Whether a step takes material away (`takes_material`).
fn Run::takes_material(self : Run, f : Feature, depth : Int32) -> Bool {
  match f.kind {
    "hole" | "chamfer" | "vertex_chamfer" | "fillet" => true
    "extrude"
    | "revolve"
    | "box"
    | "cylinder"
    | "sphere"
    | "torus"
    | "cone"
    | "wedge"
    | "loft"
    | "sweep"
    | "pipe"
    | "solid_sweep"
    | "coil"
    | "boundary_fill"
    | "thicken"
    | "surface_network"
    | "combine" => f.text("operation", "") is ("cut" | "intersect")
    "pattern" | "mirror" =>
      if !list_in(f.fields, "faces").is_empty() {
        true
      } else {
        list_in(f.fields, "bodies").is_empty() &&
        depth < MAX_NESTING &&
        (self.document.seeds(f) catch { _ => [] }).any(id => {
          self.document.feature(id) is Some(g) &&
          !g.suppressed &&
          self.takes_material(g, depth + 1)
        })
      }
    _ => false
  }
}

///|
/// Whether `now` is `was` still. `same` tells only of the last of a step's tools.
fn left_alone(was : Shape, now : Shape) -> Bool {
  now.same &&
  was.brep is Some(a) &&
  now.brep is Some(b) &&
  a.faces.length() == b.faces.length() &&
  volume_of(a) is Some(x) &&
  volume_of(b) is Some(y) &&
  (x - y).abs() <= 1.0e-12 * x
}

///|
/// Body `i`, where it is a sheet that a step cut to `shape`: the cut read onto the sheet, and the
/// body built again from it, however many pieces it is in. False for any other body.
fn Run::cut_sheet(
  self : Run,
  f : Feature,
  i : Int32,
  shape : Shape,
) -> Bool raise Failure {
  let tools = self.cutters
  self.cutters = []
  let body = self.bodies[i]
  guard body.shape.metal is Some(metal) && self.takes_material(f, 0) else {
    return false
  }
  if left_alone(body.shape, shape) {
    self.change(i, { ..shape, metal: Some(metal), })
    return true
  }
  if metal.lost is Some(why) {
    raise NotCovered("a cut in the sheet metal `\{body.name}` after \{why}")
  }
  if metal.sheet.is_crossed() {
    raise NotCovered(
      "a cut in the sheet metal `\{body.name}`, which runs into itself",
    )
  }
  let rolls_on = metal.sheet.rolls_on() catch { _ => false }
  if rolls_on {
    raise NotCovered(
      "a cut in the sheet metal `\{body.name}`, whose rolls go on into each other",
    )
  }
  guard shape.brep is Some(now) else { return false }
  let cut_from = (body : Body, metal : Metal, tools : Array[Operand]) => {
    self.one(
      "sheet cut|\{f.id}|\{body.shape.revision}|\{shape.revision}\{self.naming_key(body.name)}",
      () => {
        if metal.sheet.has_bores() {
          return self.cut_bored(f, body, metal, tools, now)
        }
        self.sheet_cut_shape(f, body.name, shape, now, metal, tools)
      },
    )
  }
  let cut = if self.copies_holes(f) {
    let whole = match metal.cuts {
      Some(cuts) if cuts.step == f.id =>
        { ..cuts, tools: [..cuts.tools, ..tools], }
      _ => { step: f.id, was: body.shape, tools, }
    }
    let cut = if whole.was.revision == body.shape.revision {
      cut_from(body, metal, tools)
    } else {
      guard whole.was.metal is Some(old) else { return false }
      // Its faces are named after those of the body the step found.
      self.bodies[i] = { ..body, shape: whole.was, }
      let cut = cut_from(self.bodies[i], old, whole.tools) catch {
        _ => {
          self.bodies[i] = body
          cut_from(body, { ..metal, counted: false, }, tools)
        }
      }
      self.bodies[i] = body
      cut
    }
    { ..cut, metal: cut.metal.map(m => { ..m, cuts: Some(whole), }), }
  } else {
    cut_from(body, metal, tools)
  }
  if cut.said != "" {
    self.notes.push(cut.said)
  }
  self.change(i, cut)
  self.note_dropped(body.name, metal)
  true
}

///|
/// Whether the step copies several holes and nothing else.
fn Run::copies_holes(self : Run, f : Feature) -> Bool {
  guard f.kind is ("pattern" | "mirror") else { return false }
  let sources = self.document.seeds(f) catch { _ => return false }
  sources.length() > 1 &&
  sources.all(id => self.document.feature(id) is Some(g) && g.kind == "hole")
}

///|
/// The sheet `metal`, which `tools` cut to `shape` (its record `now`), built again without what they
/// took.
fn Run::sheet_cut_shape(
  self : Run,
  f : Feature,
  body : String,
  shape : Shape,
  now : @brep.Brep,
  metal : Metal,
  tools : Array[Operand],
) -> Shape raise Failure {
  let made = match metal.cut_by(tools, now, f, drawn?=self.cut_drawn(f)) {
    Some(made) => made
    None => {
      if self.pocketed(metal, tools, now, f, body) is Some(shape) {
        return shape
      }
      metal.read(f, body, shape)
    }
  }
  let remark = made_remark(f, body, made)
  let next = metal.next(made.sheet)
  let cut = self.sheet_shape(
    f,
    body,
    made,
    if remark is Some(_) {
      { ..next, remark, }
    } else {
      next
    },
    anew=true,
  )
  let cut = if remark is Some(said) { { ..cut, said, } } else { cut }
  // The sheet was checked without its pockets.
  if !metal.pockets.is_empty() &&
    metal.altered is None &&
    !metal.moved &&
    cut.brep is Some(left) &&
    (weight(left) - weight(now)).abs() > 1.0e-9 * weight(now) {
    raise NotCovered("a cut that reaches a pocket in a sheet")
  }
  cut
}

///|
fn made_remark(f : Feature, body : String, made : @sheetmetal.Made) -> String? {
  if made.notes.contains(@sheetmetal.NO_FLOOR) {
    Some("`\{body}`: \{f.name} \{@sheetmetal.NO_FLOOR}")
  } else {
    None
  }
}

///|
/// A sheet with perforations in its body, which `tools` cut to `now`: they cut the sheet without
/// those, and the fields are laid out again over what is left. Another change is refused.
fn Run::cut_bored(
  self : Run,
  f : Feature,
  body : Body,
  metal : Metal,
  tools : Array[Operand],
  now : @brep.Brep,
) -> Shape raise Failure {
  let refused = () => {
    Failure::NotCovered(
      "a cut in the sheet metal `\{body.name}` with a perforation cut into the solid",
    )
  }
  guard !tools.is_empty() &&
    metal.altered is None &&
    !metal.moved &&
    body.shape.brep is Some(was) else {
    raise refused()
  }
  let feature = "F\{f.id}"
  let sheet = metal.sheet.without_bores()
  let whole = { ..metal, sheet, }
  let first = self.sheet_shape(
    f,
    body.name,
    parsed(() => sheet.body(feature~)),
    whole,
    anew=true,
  )
  guard first.brep is Some(plain) else { raise refused() }
  // The same tools on both: they must be all that cut the body.
  let mut left = was
  let mut without = plain
  let mut names = first.faces
  for t in tools {
    guard boolean_brep(left, t.brep, Cut) is Some((rest, _)) &&
      boolean_brep(without, t.brep, Cut) is Some((other, origins)) else {
      raise refused()
    }
    left = rest
    names = derived_names(
      origins,
      [names, t.names],
      adjacent_faces(other),
      () => face_middles(other),
      self.document.format >= 29,
      f.id,
    )
    without = other
  }
  if (weight(left) - weight(now)).abs() > 1.0e-9 * weight(now) {
    raise refused()
  }
  let cut = self.sheet_cut_shape(
    f,
    body.name,
    Shape::new(Some(without), names),
    without,
    whole,
    tools,
  )
  guard cut.metal is Some(m) else { raise refused() }
  let made = parsed(() => m.sheet.with_bores().body(feature~))
  let shape = self.sheet_shape(
    f,
    body.name,
    made,
    {
      ..m.next(made.sheet),
      altered: m.altered,
      moved: m.moved,
      remark: m.remark,
    },
    anew=true,
  )
  if leaves_discs(f, whole, m, tools, without) &&
    weight(plain) - weight(without) - (weight(was) - weight(left)) >
    1.0e-9 * weight(was) {
    { ..shape, said: DISCS_LEFT, }
  } else {
    shape
  }
}

///|
/// Whether SolidCraft reads what `tools` left (`now`) of `whole`, now `cut`, back off the body, and
/// so keeps the discs of a perforation's holes in it: any cut through the sheet but an extrusion's
/// or a hole's straight one.
fn leaves_discs(
  f : Feature,
  whole : Metal,
  cut : Metal,
  tools : Array[Operand],
  now : @brep.Brep,
) -> Bool raise Failure {
  if f.kind is ("extrude" | "hole") && whole.cut_by(tools, now, f) is Some(_) {
    return false
  }
  if cut.pockets.length() == whole.pockets.length() {
    return true
  }
  // What is left without the pockets: as much as before if nothing went through.
  let left = (m : Metal) => {
    weight(parsed(() => m.sheet.body(feature="F\{f.id}")).body)
  }
  let before = left(whole)
  before - left(cut) > 1.0e-9 * before
}

///|
/// Where this differs from SolidCraft: its cut fills the holes of the body it cuts first.
const DISCS_LEFT : String = "The cut takes the perforation's holes in its way with it: SolidCraft leaves the discs of the holes standing in the opening."

///|
/// The sheet cut by `tools`, which left the body `now` (`own`: whatever else it lacks); `None` where they are no prisms, or cut
/// what only the body shows.
fn Metal::cut_by(
  self : Metal,
  tools : Array[Operand],
  now : @brep.Brep,
  f : Feature,
  own~ : Bool = false,
  drawn? : (@values.Plane, Array[@values.Region2]),
) -> @sheetmetal.Made? {
  let feature = "F\{f.id}"
  try {
    let prisms = []
    for t in tools {
      prisms.append(
        @sheetmetal.prisms_of(
          t.brep,
          t.names.map(n => {
            if f.kind == "hole" && own {
              ""
            } else {
              cut_wall(f, n.name)
            }
          }),
        ),
      )
    }
    if prisms.is_empty() {
      return None
    }
    let mut now = now
    if own || self.altered is Some(_) || !self.pockets.is_empty() {
      // What the sheet hasn't goes: the tools cut the body it builds.
      now = self.sheet.body(feature~).body
      let whole = volume_of(now)
      for t in tools {
        guard boolean_brep(now, t.brep, Cut) is Some((left, _)) else {
          return None
        }
        now = left
      }
      if volume_of(now) == whole {
        return None
      }
    }
    let drilled = f.kind == "hole" && !own
    Some(self.sheet.cut(prisms, now, feature~, drawn?, drilled~))
  } catch {
    _ => None
  }
}

///|
/// The plane and the outlines an extruded cut was drawn with.
fn Run::cut_drawn(
  self : Run,
  f : Feature,
) -> (@values.Plane, Array[@values.Region2])? {
  guard f.kind == "extrude" else { return None }
  let ss = self.profile_sketch(f) catch { _ => return None }
  let picked = field(f.fields, "profiles").unwrap_or({ "type": "all" })
  let regions = @regions.merge_regions(
    select_profiles(ss, Pick::read(Some(picked), 0), []),
  ) catch {
    _ => return None
  }
  Some((ss.plane, regions))
}

///|
/// The sheet with what `f` took from its body, read off the body it left.
fn Metal::read(
  self : Metal,
  f : Feature,
  body : String,
  shape : Shape,
) -> @sheetmetal.Made raise Failure {
  let why = "a cut in the sheet metal `\{body}`"
  guard shape.brep is Some(now) &&
    self.altered is None &&
    self.pockets.is_empty() &&
    !(self.sheet.has_bores() && !self.sheet.holds_bores()) else {
    raise NotCovered(why)
  }
  self.sheet.read_back(
    now,
    shape.faces.map(n => cut_wall(f, n.name)),
    feature="F\{f.id}",
  ) catch {
    NotCovered(what) => raise Failure::NotCovered("\{why} (\{what})")
    Refused(what) if [
        "reaches the edge of ", "leaves a recess ", "leaves walls that ", "a fold of a wall ",
        "a wall of the cut ", "the cut's outline ", "its walls on ",
      ].any(start => what.has_prefix(start)) =>
      raise Failure::Invalid("`\{body}`: what \{f.name} cut \{what}")
    e => raise metal_failure(e)
  }
}

///|
/// The name a cut's wall has on a sheet, `""` where the original gives it none. A box's are named
/// by the way they face on the body there; a copied feature's have no name of their own.
fn cut_wall(f : Feature, name : String) -> String {
  let name = strip_piece(name)
  if name.contains("@") {
    return ""
  }
  // A drill's wall is named by its sketch point alone.
  if f.kind == "hole" && !name.has_prefix("F\{f.id}:point") {
    return ""
  }
  if f.kind == "box" {
    for ways in [("+x", "-x"), ("+y", "-y"), ("+z", "-z")] {
      if name == "F\{f.id}:\{ways.0}" {
        return "F\{f.id}:\{ways.1}"
      }
      if name == "F\{f.id}:\{ways.1}" {
        return "F\{f.id}:\{ways.0}"
      }
    }
  }
  name
}

///|
/// The sheet of a shape moved by `by`, for the shape there: a copy's goes with it, another stays
/// where it was made. What its perforations take goes with the body.
fn Run::moved_metal(
  self : Run,
  f : Feature,
  shape : Shape,
  by : Placement,
  names : Array[FaceName],
) -> Metal? {
  guard shape.metal is Some(metal) else { return None }
  let copied = !(f.kind
    is ("move" | "body_transfer" | "align" | "rest" | "scale")) ||
    is_on(f.fields, "copy")
  let holes = metal.holes.map(h => h.at(by))
  match by.map_kind() {
    Some(Rigid) if copied => {
      let renamed = Map([])
      for i, was in shape.faces {
        if names.get(i) is Some(now) {
          renamed[strip_piece(was.name)] = strip_piece(now.name)
        }
      }
      let sheet = metal.sheet
        .moved({
          x: by.axis(0),
          y: by.axis(1),
          z: by.axis(2),
          shift: by.point(@values.vec3_zero),
        })
        .renamed(n => renamed.get(n).unwrap_or(n))
      Some({ ..metal, holes, born: (self.at, self.bodies.length()), sheet, })
    }
    Some(Rigid) => Some({ ..metal, holes, moved: true, })
    Some(Reflection) =>
      Some({
        ..metal,
        holes,
        lost: if metal.lost is None {
          Some("it was mirrored")
        } else {
          metal.lost
        },
      })
    _ => {
      let k = by.axis(0).len()
      let even = [1, 2].all(c => (by.axis(c).len() - k).abs() <= 1.0e-12 * k)
      let holes = match holes {
        Some(h) if even =>
          Some({ ..h, volume: h.volume * k * k * k, area: h.area * k * k, })
        Some(h) =>
          Some({
            ..h,
            unknown: Some(
              "not supported yet: perforation physical properties under a scale whose factors differ",
            ),
          })
        None => None
      }
      Some({
        ..metal,
        holes,
        altered: if metal.altered is None {
          Some(f.name)
        } else {
          metal.altered
        },
      })
    }
  }
}

///|
/// What a step that is no cut did to the sheets there were `before` it: read onto the sheet where
/// that shows it, else the body keeps the change and the sheet is lost to later features, which
/// the original says (`absorb_sheet_cuts`).
fn Run::follow_sheets(
  self : Run,
  f : Feature,
  before : Array[Body],
) -> Unit raise Failure {
  let tools = self.cutters
  self.cutters = []
  let letters = if before.any(b => b.shape.metal is Some(_)) {
    self.cut_letters(f)
  } else {
    None
  }
  let lettered = (shape : Shape) => {
    match (letters, shape.metal) {
      (Some((plane, regions)), Some({ altered: None, .. } as m)) => {
        let flat = parsed(() => m.sheet.flat_of(plane, regions)).unwrap_or([])
        { ..shape, metal: Some({ ..m, labels: [..m.labels, ..flat], }), }
      }
      _ => shape
    }
  }
  for was in before {
    guard was.shape.metal is Some(metal) else { continue }
    let crossed = () => {
      Failure::NotCovered(
        "a change of the sheet metal `\{was.name}`, which runs into itself",
      )
    }
    guard self.find(was.name) is Some(i) else {
      if metal.sheet.is_crossed() && f.kind != "remove" {
        raise crossed()
      }
      continue
    }
    let now = self.bodies[i]
    if now.shape.revision == was.shape.revision {
      continue
    }
    if now.shape.metal is Some(m) {
      if f.kind == "scale" && metal.altered is None && m.altered is Some(_) {
        self.notes.push(altered_note(now.name))
      }
      self.bodies[i] = { ..now, shape: lettered(now.shape), }
      continue
    }
    guard now.shape.brep is Some(_) else { continue }
    if left_alone(was.shape, now.shape) {
      self.bodies[i] = { ..now, shape: { ..now.shape, metal: Some(metal), }, }
      continue
    }
    if metal.sheet.is_crossed() {
      raise crossed()
    }
    let cuts = self.takes_material(f, 0)
    if cuts && metal.lost is Some(why) {
      raise NotCovered("a cut in the sheet metal `\{now.name}` after \{why}")
    }
    let said = metal.lost is None && metal.altered is None
    let key = "sheet change|\{f.id}|\{was.shape.revision}|\{now.shape.revision}"
    let shape = self.one(key, () => {
      if cuts && metal.sheet.has_bores() && now.shape.brep is Some(left) {
        return self.cut_bored(f, was, metal, tools, left)
      }
      let made = if cuts {
        Some(metal.read(f, now.name, now.shape))
      } else if said {
        Some(metal.read(f, now.name, now.shape)) catch {
          _ => None
        }
      } else {
        None
      }
      match made {
        Some(made) => {
          let next = metal.next(made.sheet)
          match made_remark(f, now.name, made) {
            Some(said) =>
              {
                ..self.sheet_shape(f, now.name, made, {
                  ..next,
                  remark: Some(said),
                }),
                said,
              }
            None => self.sheet_shape(f, now.name, made, next)
          }
        }
        None =>
          Shape::new(now.shape.brep, now.shape.faces, metal={
            ..metal,
            altered: Some(metal.altered.unwrap_or(f.name)),
          })
      }
    })
    if shape.said == DISCS_LEFT || shape.said.has_suffix(@sheetmetal.NO_FLOOR) {
      self.notes.push(shape.said)
    }
    let shape = lettered(shape)
    if said && shape.metal is Some({ altered: Some(_), .. }) {
      self.notes.push(altered_note(now.name))
    }
    self.bodies[i] = { ..now, shape, }
  }
}

///|
fn altered_note(body : String) -> String {
  "`\{body}` is sheet metal: its flat pattern, DXF and bend table can't include this change yet and are refused; a later sheet metal feature rebuilds the body without it"
}
