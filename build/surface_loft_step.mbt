// Surface lofts. Ported from the SurfaceLoft arm of `crates/doc/src/eval_surface.rs`,
// `planar_loft_section` and `in_loft_section` there, and `SectionRoles` of
// `crates/doc/src/lineage.rs`; the skinning is `loft`'s.
//
// Centrelines, connectors and one tangent end through sampled points between two closed sections
// are `NotCovered`. Sections of a body's edges, and those the original blends through sampled
// points, are blended_loft.mbt's.

///|
/// The fields of a surface loft this package reads; any other makes a different surface.
let surface_loft_fields : Array[String] = [
  "id", "name", "type", "suppressed", "component", "body_names", "requested_body_names",
  "param_names", "name_kept_by", "sections", "continuity", "crown", "leave", "faced",
  "stays_surface", "rail_fit", "rails_leaning", "measured_spacing", "sampled_ends",
  "sampled_sections", "rails", "rails_leaning", "rail_fit",
]

///|
/// A section of a surface loft: its sketch, and its one chain on the sketch's plane or in
/// space.
priv enum SheetChain {
  Flat(Array[@values.Seg2])
  Space(Array[@geom.PathSpan], Array[Bool])
}

///|
/// The one chain a section of a surface loft is.
fn Run::sheet_section(
  self : Run,
  f : Feature,
  k : Int32,
  section : Map[String, Json],
) -> (Solved, SheetChain) raise Failure {
  let ss = self.sketch_for(
    f,
    whole(section.get("sketch")).unwrap_or(0),
    live=true,
  )
  let curves : Array[String] = []
  for json in list_in(section, "curves") {
    guard json is String(id) else {
      raise Failure::Invalid("damaged design: `curves` is not a list of names")
    }
    curves.push(id)
  }
  let wrong = (why : String) => {
    Failure::Invalid("loft section \{k + 1} (sketch `\{ss.name}`): \{why}")
  }
  let one_chain = "its curves do not form one chain: pick one profile, or curves that meet end to end"
  if curves.any(id => ss.sketch.wires.any(w => w.id == id)) {
    if field(section, "profiles") is Some(_) {
      raise wrong(one_chain)
    }
    let nan = @double.not_a_number
    let (spans, joins) = space_chain(
      self
      .read_curves(
        f,
        curves.map(id => (whole(section.get("sketch")).unwrap_or(0), id)),
        Live,
      )
      .map(c => c.spans()),
      @values.vec3(nan, nan, nan),
    )
    return (ss, Space(spans, joins))
  }
  let chains : Array[Array[@values.Seg2]] = []
  let picked = match field(section, "profiles") {
    Some(json) => Some(json)
    None => if curves.is_empty() { Some({ "type": "all" }) } else { None }
  }
  let mut regions = 0
  if picked is Some(json) {
    let notes = []
    let picks = select_profiles(ss, Pick::read(Some(json), 0), notes)
    self.notes.append(notes)
    for region in @regions.merge_regions(picks) {
      regions = regions + 1
      for l in loops_of(region) {
        chains.push(l.segs)
      }
    }
  }
  chains.append(
    curve_chains(ss, curves) catch {
      Failure::Invalid(why) => raise wrong(why)
      e => raise e
    },
  )
  match chains {
    [chain] => (ss, Flat(chain))
    [] => raise wrong("pick the profiles or curves")
    _ =>
      raise wrong(
        if curves.is_empty() && regions == 1 {
          "its profile has a hole: pick a profile without a hole, or use Loft, which makes a solid and takes profiles with holes"
        } else {
          one_chain
        },
      )
  }
}

///|
/// The curves of a path put end to end from the one nearest `start`, and for each piece whether
/// it is of the same drawn curve as the one before it.
fn space_chain(
  curves : Array[Array[@geom.PathSpan]],
  start : @values.Vec3,
) -> (Array[@geom.PathSpan], Array[Bool]) raise Failure {
  let chain = @loft.chain_along(curves, start) catch {
    e => raise loft_failure(e, "a surface loft:")
  }
  // the curve each piece of the chain is of: the one with a piece of the same ends
  let of = chain.map(s => {
    curves.search_by(c => {
      c.any(x => {
        let near = (a : @values.Vec3, b : @values.Vec3) => {
          (a - b).len() <= 1.0e-9
        }
        (near(x.start(), s.start()) && near(x.end(), s.end())) ||
        (near(x.start(), s.end()) && near(x.end(), s.start()))
      })
    })
  })
  let joins = Array::makei(chain.length(), i => {
    i > 0 && of[i] is Some(a) && of[i - 1] is Some(b) && a == b
  })
  (chain, joins)
}

///|
/// The guide rails of a loft, each the chain of its curves from the end nearest `start`.
fn Run::loft_rails(
  self : Run,
  f : Feature,
  start : @values.Vec3,
) -> (Array[Array[@values.Vec3]], String) raise Failure {
  let out = list_in(f.fields, "rails").map(rail => {
    self.rail_points(f, rail, start)
  })
  (out, out.map(rail => rail.map(vec_key).join(";")).join("|"))
}

///|
/// The two numbers of a surface loft's `crown`.
fn crown_of(f : Feature) -> (Double, Double) raise Failure {
  match field(f.fields, "crown") {
    None => (0.0, 0.0)
    Some(Array([Number(a, ..), Number(b, ..)])) => (a, b)
    Some(_) => raise Failure::Invalid("damaged design: `crown` is not whole")
  }
}

///|
fn Run::surface_loft_step(self : Run, f : Feature) -> Unit raise Failure {
  let sections = []
  for json in list_in(f.fields, "sections") {
    guard json is Object(section) else {
      raise Failure::Invalid(
        "damaged design: `sections` is not a list of sections",
      )
    }
    sections.push(section)
  }
  if sections.any(s => field(s, "body") is Some(_)) {
    self.loft_from_edges(f, sections)
    return
  }
  let continuity = continuity_of(f)
  let flat = continuity == (@loft.Continuity::G0, @loft.Continuity::G0)
  let leaves = leaves_of(f)
  let crown = crown_of(f)
  let rails = !list_in(f.fields, "rails").is_empty()
  let connectors = !list_in(f.fields, "connectors").is_empty()
  if leaves is Some(_) && !flat {
    let which = if continuity.0 != G0 { "first" } else { "last" }
    raise Failure::Invalid(
      "an end angle or strength needs both ends of the surface loft at g0, and the \{which} end is above it: set it to g0, or set both ends back to angle 0 and strength 1",
    )
  }
  if connectors && !flat {
    raise Failure::Invalid(
      "not supported yet: loft connectors on a surface loft whose ends are above g0",
    )
  }
  if leaves is Some(_) && rails {
    raise Failure::Invalid(
      "a loft that follows guide rails takes no end angle or strength: remove the rails, or set both ends back to angle 0 and strength 1",
    )
  }
  for name, value in f.fields {
    if !surface_loft_fields.contains(name) &&
      !(value is (Null | False | Array([]))) {
      raise Failure::NotCovered("a surface loft with `\{name}`")
    }
  }
  let drawn = sections.mapi((k, s) => self.sheet_section(f, k, s))
  let in_space = !drawn.iter().all(d => d.1 is Flat(_))
  if in_space && leaves is Some(_) {
    raise Failure::Invalid(LOFT_ENDS_IN_SPACE)
  }
  let order = (g : @loft.Continuity) => {
    match g {
      G0 => 0
      G1 => 1
      G2 => 2
      G3 => 3
    }
  }
  let orders = (order(continuity.0), order(continuity.1))
  if !flat {
    if rails {
      raise Failure::Invalid(
        "not supported yet: guide rails on a loft with edge sections or end continuity",
      )
    }
    let spans = drawn
      .iter()
      .all(d => d.1 is Flat(segs) && @loft.chain_spans_plane(segs))
    // The step to format 81 keeps the ends older designs were made with.
    if self.document.format < 81 || is_on(f.fields, "sampled_ends") || !spans {
      if !in_space &&
        drawn.length() == 2 &&
        orders is ((0, 1) | (1, 0)) &&
        drawn.iter().all(d => d.1.closes()) {
        raise Failure::NotCovered(
          "a surface loft between closed sections with one tangent end, as older designs keep it",
        )
      }
      self.blended_loft(f, sections, orders, crown)
      return
    }
  }
  // The step to format 95 keeps the lofts between open 3D curves through sampled points.
  if flat &&
    !rails &&
    in_space &&
    (match f.fields.get("sampled_sections") {
      Some(Null) | None => self.document.format < 95
      Some(x) => x is True
    }) &&
    !drawn.iter().any(d => d.1.closes()) {
    self.blended_loft(f, sections, orders, crown)
    return
  }
  // The step to format 99 keeps saved lofts along three or more rails leaning off them.
  let leaning = match f.fields.get("rails_leaning") {
    Some(Null) | None => self.document.format < 99
    Some(x) => x is True
  }
  let start = match drawn.get(0) {
    Some((ss, Flat([first, ..]))) => ss.plane.to_world(first.start())
    Some((_, Space([first, ..], _))) => first.start()
    _ => @values.vec3_zero
  }
  let (guides, guides_key) = self.loft_rails(f, start)
  let measured = is_on(f.fields, "measured_spacing")
  let faced = is_on(f.fields, "faced")
  let key = [
    "surface loft",
    f.id.to_string(),
    "\{measured}|\{faced}|\{bits(crown.0)}|\{bits(crown.1)}",
    f.fields.get("continuity").unwrap_or(Json::null()).stringify(),
    f.fields.get("leave").unwrap_or(Json::null()).stringify(),
    guides_key,
    leaning.to_string(),
    ..drawn.mapi((i, d) => section_key(sections[i], d.0)),
  ].join("|")
  guard self.keep(key, () => {
      let made = @loft.loft_sheet(
        drawn.map(d => {
          match d.1 {
            Flat(segs) =>
              @loft.SheetSection::Planar(
                plane=d.0.plane,
                segs~,
                joins=section_joins(d.0, segs),
              )
            Space(spans, joins) => InSpace(spans~, joins~)
          }
        }),
        measured~,
        continuity~,
        crown~,
        leave=leaves.unwrap_or((@loft.Leave::default(), @loft.Leave::default())),
        faced~,
        rails=guides,
        leaning~,
      ) catch {
        e => raise loft_failure(e, "a surface loft:")
      }
      // The faces between 3D curves and along guide rails have no names of their own.
      let named : Array[(Solved, @values.Region2)] = []
      for d in drawn {
        if d.1 is Flat(segs) {
          named.push((d.0, { outer: { segs, }, holes: [], }))
        }
      }
      let roles = if guides.is_empty() && named.length() == drawn.length() {
        section_roles(
          named,
          made.segments.map(segments => Side(loop_=0, segments~)),
        )
      } else {
        made.segments.map(_ => [])
      }
      Tools([{ brep: made.brep, roles, prism: None, }])
    })
    is Tools(tools) else {
    return
  }
  self.add_sheets(f, key, tools)
}

///|
const LOFT_ENDS_IN_SPACE : String = "not supported yet: connectors, end angles or strengths on a surface loft through 3D sketch curves or a body's edges"

///|
/// A surface loft with a section picked on a body.
fn Run::loft_from_edges(
  self : Run,
  f : Feature,
  sections : Array[Map[String, Json]],
) -> Unit raise Failure {
  if !list_in(f.fields, "connectors").is_empty() || leaves_of(f) is Some(_) {
    raise Failure::Invalid(LOFT_ENDS_IN_SPACE)
  }
  for name, value in f.fields {
    if !surface_loft_fields.contains(name) &&
      name != "connectors" &&
      !(value is (Null | False | Array([]))) {
      raise Failure::NotCovered("a surface loft with `\{name}`")
    }
  }
  if !list_in(f.fields, "rails").is_empty() {
    raise Failure::Invalid(
      "not supported yet: guide rails on a loft with edge sections or end continuity",
    )
  }
  let orders = match field(f.fields, "continuity") {
    None => (0, 0)
    Some(Array([a, b])) =>
      (continuity_order(Some(a)), continuity_order(Some(b)))
    Some(_) =>
      raise Failure::Invalid("damaged design: `continuity` is not whole")
  }
  self.blended_loft(f, sections, orders, crown_of(f))
}
