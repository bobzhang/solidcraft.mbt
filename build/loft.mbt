// Lofts. Ported from the Loft arm of `feature_tools_with_constructor` and
// `loft_sections_to_point` of `crates/doc/src/eval.rs`, `section_joins` of
// `crates/doc/src/eval_surface.rs`, and `SectionRoles` of `crates/doc/src/lineage.rs`; the
// lofting itself is `loft`'s, and `rail_steps.mbt` has what guides it.
//
// Connectors are `NotCovered`.

///|
/// The fields of a loft and of a pipe this package reads; any other makes a different body.
let loft_fields : Array[String] = [
  "id", "name", "type", "suppressed", "component", "body_names", "requested_body_names",
  "param_names", "name_kept_by", "sections", "operation", "targets", "target_features",
  "participants", "least_face_piece_order", "leave", "continuity", "rails_leaning",
  "rail_fit", "measured_spacing", "rails", "centerline",
]

///|
/// What `loft` refuses, as this package says it.
fn loft_failure(e : @loft.LoftError, doing : String) -> Failure {
  match e {
    Invalid(why) =>
      // Those the original words before its kernel is asked.
      if why.has_prefix("not supported yet") ||
        why.has_prefix("pipe diameter") ||
        why.has_prefix("the wall must") ||
        why.has_prefix("the path ") {
        Invalid(why)
      } else {
        Kernel(why)
      }
    Failed(why) | Unsupported(why) => NotCovered("\{doing} \{why}")
  }
}

///|
/// The loops of a region: the outline, then the holes.
fn loops_of(region : @values.Region2) -> Array[@values.Loop2] {
  [region.outer, ..region.holes]
}

///|
/// Which pieces of a loop come from the same drawn free-form curve as the piece before them.
fn section_joins(ss : Solved, segs : Array[@values.Seg2]) -> Array[Bool] {
  let ids = segs.map(s => ss.curves.find_free_form(s))
  let n = ids.length()
  Array::makei(n, i => {
    n > 1 && ids[(i + n - 1) % n] is Some(a) && ids[i] is Some(b) && a == b
  })
}

///|
/// The one profile a section of a loft is, in the loft's own frame.
fn Run::loft_section(
  self : Run,
  f : Feature,
  section : Map[String, Json],
) -> (Solved, @values.Region2) raise Failure {
  let ss = self.sketch_for(
    f,
    whole(section.get("sketch")).unwrap_or(0),
    live=true,
  )
  let picked = match field(section, "profiles") {
    Some(json) => json
    None => { "type": "all" }
  }
  let notes = []
  let regions = @regions.merge_regions(
    select_profiles(ss, Pick::read(Some(picked), 0), notes),
  )
  self.notes.append(notes)
  match regions {
    [region] => (ss, region)
    _ => raise Invalid("each loft section must be one profile")
  }
}

///|
fn loft_profile(ss : Solved, region : @values.Region2) -> @loft.Profile {
  @loft.Profile::new(
    ss.plane,
    region,
    joins=loops_of(region).map(l => section_joins(ss, l.segs)),
  )
}

///|
/// The names of a loft's faces: each side after the curves of the sections it runs between,
/// first those of the section with the most segments.
fn section_roles(
  sections : Array[(Solved, @values.Region2)],
  origins : Array[@loft.FaceOrigin],
) -> Array[Array[String]] {
  let mut lead = 0
  let mut most = -1
  for k, section in sections {
    let count = loops_of(section.1).fold(init=0, (n, l) => n + l.segs.length())
    if count > most {
      most = count
      lead = k
    }
  }
  origins.map(origin => {
    match origin {
      StartCap => ["start"]
      EndCap => ["end"]
      Side(loop_~, segments~) => {
        let roles : Array[(Int32, String)] = []
        for k, own in segments {
          for s in own {
            // One unknown curve leaves the face unknown.
            guard sections.get(k) is Some((ss, region)) &&
              loops_of(region).get(loop_) is Some(l) &&
              l.segs.get(s) is Some(seg) &&
              ss.curves.find_along(seg) is Some(id) else {
              return []
            }
            roles.push(
              (k, if k == 0 { "side:\{id}" } else { "side:s\{k}.\{id}" }),
            )
          }
        }
        roles.sort_by((a, b) => {
          let rank = (k : Int32) => if k == lead { -1 } else { k }
          if a.0 != b.0 {
            rank(a.0) - rank(b.0)
          } else {
            str_cmp(a.1, b.1)
          }
        })
        let out = []
        for role in roles {
          if !out.contains(role.1) {
            out.push(role.1)
          }
        }
        out
      }
    }
  })
}

///|
/// How the ends of a loft leave their sections; `None` when both leave plainly.
fn leaves_of(f : Feature) -> (@loft.Leave, @loft.Leave)? raise Failure {
  let plain = @loft.Leave::default()
  let one = (json : Json) => {
    match json {
      Null => plain
      Object(
        { "angle": Number(angle, ..), "strength": Number(strength, ..), .. },
      ) => ({ angle, strength, } : @loft.Leave)
      _ => raise Failure::Invalid("damaged design: `leave` is not whole")
    }
  }
  match field(f.fields, "leave") {
    None => None
    Some(Array([a, b])) => {
      let leaves = (one(a), one(b))
      if leaves == (plain, plain) {
        None
      } else {
        Some(leaves)
      }
    }
    Some(_) => raise Invalid("damaged design: `leave` is not whole")
  }
}

///|
/// How smoothly a loft meets the extrusions of its end sections.
fn continuity_of(
  f : Feature,
) -> (@loft.Continuity, @loft.Continuity) raise Failure {
  let one = (json : Json) => {
    match json {
      String("g0") => @loft.Continuity::G0
      String("g1") => G1
      String("g2") => G2
      String("g3") => G3
      _ => raise Failure::Invalid("damaged design: `continuity` is not whole")
    }
  }
  match field(f.fields, "continuity") {
    None => (G0, G0)
    Some(Array([a, b])) => (one(a), one(b))
    Some(_) => raise Invalid("damaged design: `continuity` is not whole")
  }
}

///|
fn Run::loft_step(self : Run, f : Feature) -> Unit raise Failure {
  let operation = f.text("operation", "new_body")
  let targets = self.tool_targets(f, operation)
  let sections = []
  for json in list_in(f.fields, "sections") {
    guard json is Object(section) else {
      raise Invalid("damaged design: `sections` is not a list of sections")
    }
    sections.push(section)
  }
  for name, value in f.fields {
    if !loft_fields.contains(name) &&
      !is_format_mark(name) &&
      !(value is (Null | False | Array([]))) {
      raise NotCovered("a loft with `\{name}`")
    }
  }
  let continuity = continuity_of(f)
  let leaves = leaves_of(f)
  if sections.any(s => field(s, "point") is Some(_)) {
    if continuity != (G0, G0) {
      raise Invalid(
        "not supported yet: a loft to a point whose ends are above g0",
      )
    }
    if leaves is Some(_) {
      raise Invalid(
        "a loft to a point takes no connectors, end angle or strength: remove them, or end the loft on a profile",
      )
    }
    return self.loft_to_point(f, sections, operation, targets)
  }
  let drawn = sections.map(s => self.loft_section(f, s))
  for end in [(continuity.0, sections.get(0)), (continuity.1, sections.last())] {
    // On a face the loft would follow the walls beside it.
    if end.0 != G0 &&
      end.1 is Some(section) &&
      whole(section.get("sketch")) is Some(id) &&
      self.document.feature(id) is Some(from) &&
      from.fields.get("plane") is Some(Object({ "type": String("face"), .. })) {
      raise NotCovered("a loft that runs on from the walls beside a face")
    }
  }
  let measured = is_on(f.fields, "measured_spacing")
  let profiles = drawn.map(d => loft_profile(d.0, d.1))
  let guides = self.guides_of(
    f,
    profiles,
    shaped=leaves is Some(_),
    flat=continuity == (G0, G0),
  )
  let key = [
    "loft",
    f.id.to_string(),
    measured.to_string(),
    f.fields.get("continuity").unwrap_or(Json::null()).stringify(),
    f.fields.get("leave").unwrap_or(Json::null()).stringify(),
    guides.key,
    ..drawn.mapi((i, d) => section_key(sections[i], d.0)),
  ].join("|")
  guard self.keep(key, () => {
      let made = guides.loft(
        profiles,
        measured,
        continuity,
        leaves.unwrap_or((@loft.Leave::default(), @loft.Leave::default())),
      )
      Tools([
        {
          brep: made.brep,
          roles: section_roles(drawn, made.origins),
          prism: None,
        },
      ])
    })
    is Tools(tools) else {
    return
  }
  guard drawn.get(0) is Some((first, _)) else { return }
  let operands = tools.mapi((k, t) => {
    let known = nearest_roles(t.brep, t.roles, first)
    {
      brep: t.brep,
      names: made_names(known.map(n => n.0), f.id).mapi((i, n) => {
        ..n,
        verified: n.verified && known[i].1,
      }),
      key: "\{key}|\{k}",
      trace: None,
    }
  })
  self.apply_ready(f, operands, operation, targets, tools.map(t => t.prism))
}

///|
/// Tells a section from any other.
fn section_key(section : Map[String, Json], ss : Solved) -> String {
  "\{ss.revision}|\{plane_key(ss.plane)}|\{Json::object(section).stringify()}"
}

///|
/// A loft whose last (or first) section is a point of a sketch.
fn Run::loft_to_point(
  self : Run,
  f : Feature,
  sections : Array[Map[String, Json]],
  operation : String,
  targets : Array[String],
) -> Unit raise Failure {
  let is_point = (s : Map[String, Json]?) => {
    s is Some(s) && field(s, "point") is Some(_)
  }
  if sections.length() < 2 {
    raise Invalid("a loft to a point needs a profile and the point")
  }
  if sections.filter(s => is_point(Some(s))).length() != 1 ||
    !(is_point(sections.get(0)) || is_point(sections.last())) {
    raise Invalid(
      "a loft's point section must be its first or last section, and only one",
    )
  }
  // From the profile farthest from the point on.
  let ordered = if is_point(sections.get(0)) {
    sections.rev()
  } else {
    sections
  }
  let point = ordered[ordered.length() - 1]
  let drawn = ordered[:ordered.length() - 1]
    .to_owned()
    .map(s => self.loft_section(f, s))
  let ps = self.sketch_for(
    f,
    whole(point.get("sketch")).unwrap_or(0),
    live=true,
  )
  let id = match point.get("point") {
    Some(String(id)) => id
    _ => ""
  }
  guard ps.sketch.resolve_point(id) is Some(k) &&
    ps.sketch.points.get(k) is Some(at) else {
    raise Unknown("point `\{id}` in \{ps.name}")
  }
  let apex = ps.plane.to_world(at.pos)
  let tangent = point.get("tip") is Some(String("tangent"))
  let key = [
    "loft to",
    f.id.to_string(),
    vec_key(apex),
    tangent.to_string(),
    ..drawn.mapi((i, d) => section_key(ordered[i], d.0)),
  ].join("|")
  guard self.keep(key, () => {
      let made = @loft.loft_to_point(
        drawn.map(d => loft_profile(d.0, d.1)),
        apex,
        tangent~,
      ) catch {
        e => raise loft_failure(e, "lofting:")
      }
      // The base names the walls.
      let (ss, region) = drawn[0]
      let roles = made.origins.map(origin => {
        match origin {
          StartCap => ["start"]
          EndCap => ["end"]
          Side(loop_~, segments=[own, ..]) =>
            side_roles(ss, loops_of(region), loop_, own)
          _ => []
        }
      })
      Tools([{ brep: made.brep, roles, prism: None, }])
    })
    is Tools(tools) else {
    return
  }
  self.apply(f, key, tools, operation, targets)
}
