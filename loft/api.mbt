// Ported from crates/kernel-solidcore/src/build.rs (`loft_regions_by`, `loft_reversed`,
// `smlib_loft_regions_by`): a loft through profiles.

///|
/// A lofted body.
#derive(Eq, @debug.Debug)
pub(all) struct Solid {
  brep : @brep.Brep
  /// What each face of `brep` comes from, by its number.
  origins : Array[FaceOrigin]
}

///|
/// One section of a loft: a profile on its plane.
pub(all) struct Profile {
  plane : @values.Plane
  region : @values.Region2
  /// For each loop (the outer one, then the holes) and each of its segments, whether it comes
  /// from the same drawn free-form curve (spline, ellipse, conic) as the segment before it, the
  /// first from that of the last. A loop without an entry has no such segments.
  joins : Array[Array[Bool]]
}

///|
/// The profile `region` on `plane`.
pub fn Profile::new(
  plane : @values.Plane,
  region : @values.Region2,
  joins~ : Array[Array[Bool]] = [],
) -> Profile {
  { plane, region, joins, }
}

///|
/// The most segments of a section.
const MAX_SEGS : Int32 = 20000

///|
fn region_ok(r : @values.Region2) -> Unit raise LoftError {
  let loops = [r.outer, ..r.holes]
  for l in loops {
    for s in l.segs {
      let ok = match s {
        Arc(center~, radius~, start~, sweep~) =>
          finite2(center) &&
          radius.is_finite() &&
          radius > 1.0e-9 &&
          start.is_finite() &&
          sweep.is_finite()
        Conic(w~, ..) =>
          controls(s).iter().all(finite2) && w.is_finite() && w > 1.0e-9
        Bezier(p) =>
          p.length() >= 5 &&
          p.length() <= MATCHED_MAX_DEGREE + 1 &&
          p.iter().all(finite2)
        _ => controls(s).iter().all(finite2)
      }
      if !ok {
        raise Invalid("non-finite profile")
      }
    }
  }
  let mut area = loop_area(r.outer.segs).abs()
  for h in r.holes {
    area = area - loop_area(h.segs).abs()
  }
  if area.abs() < 1.0e-9 {
    raise Invalid("profile has no area")
  }
}

///|
/// Whether the loft is built from the section given last: a canonical order, so that reversing
/// the sections changes nothing.
fn loft_reversed(sections : Array[Profile]) -> Bool raise LoftError {
  let centre = (p : Profile) => {
    p.plane.to_world(loop_centroid(p.region.outer.segs))
  }
  for i in 1..<sections.length() {
    let a = sections[i - 1]
    let b = sections[i]
    let n = a.plane.normal()
    let size = fmax(
      fmax(
        (centre(a) - a.plane.origin).len(),
        (centre(b) - b.plane.origin).len(),
      ),
      1.0,
    )
    if n.cross(b.plane.normal()).len() < 1.0e-9 &&
      (centre(b) - centre(a)).dot(n).abs() < 1.0e-9 * size {
      raise Invalid(
        "loft sections \{i} and \{i + 1} lie in the same plane (no volume between them)",
      )
    }
  }
  let step = centre(at(sections, sections.length() - 1)) -
    centre(at(sections, 0))
  let mut big = step.x
  for x in [step.y, step.z] {
    if total_cmp(x.abs(), big.abs()) >= 0 {
      big = x
    }
  }
  big < 0.0
}

///|
/// The holes of each section (in loft order) in the order of the first one's, by their places
/// in the outer loop, each hole's to its nearest.
fn paired_holes(
  sections : Array[Profile],
) -> Array[Array[Int32]] raise LoftError {
  let out : Array[Array[Int32]] = []
  let mut previous : Array[@values.Vec3] = []
  for s in sections {
    let outer = s.region.outer.segs
    let centre = loop_centroid(outer)
    let scale = fmax(loop_area(outer).abs().sqrt(), 1.0e-9)
    let positions = s.region.holes.map(h => {
      let d = loop_centroid(h.segs) - centre
      (s.plane.x.scale(d.x) + s.plane.y.scale(d.y)).scale(1.0 / scale)
    })
    let mut order = Array::makei(positions.length(), i => i)
    if !out.is_empty() {
      order = []
      for point in previous {
        let mut k = 0
        for j in 1..<positions.length() {
          if total_cmp(
              (positions[j] - point).len(),
              (positions[k] - point).len(),
            ) <
            0 {
            k = j
          }
        }
        let distance = (positions[k] - point).len()
        let mut tie = false
        for j, p in positions {
          tie = tie ||
            (j != k && ((p - point).len() - distance).abs() <= 1.0e-9)
        }
        if order.contains(k) || !distance.is_finite() || tie {
          raise Invalid(
            "loft hole correspondence is ambiguous; each hole needs a unique nearest match",
          )
        }
        order.push(k)
      }
    }
    previous = order.map(k => positions[k])
    out.push(order)
  }
  out
}

///|
/// The solid lofted through closed `sections`, in order, on different planes: ruled between two
/// of them, smooth through more, and capped. The sections have the same number of holes, which
/// are paired by their places in the outer loops. `measured` spaces the sections by points on
/// their curves, as lofts made since `measured_spacing` do. `continuity` says how smoothly the
/// loft meets the straight extrusions of its first and last sections, `leave` at what angle and
/// how strongly it leaves them; not both. The original's loft features take neighbouring curves
/// that run on smoothly as such; `by_segment` takes every segment as it is, whatever the
/// profiles' `joins` say, as the original's `kernel::loft` without drawn curves does. The loft
/// follows up to 16 guide `rails`, polylines (`rail_through`) from the first section to the
/// last through every section's outline, its stations sized by `fit`.
pub fn loft(
  sections : Array[Profile],
  measured~ : Bool = false,
  continuity~ : (Continuity, Continuity) = (G0, G0),
  leave~ : (Leave, Leave) = (Leave::default(), Leave::default()),
  by_segment~ : Bool = false,
  rails~ : Array[Array[@values.Vec3]] = [],
  fit~ : RailFit = Scale,
) -> Solid raise LoftError {
  if !rails.is_empty() {
    if rails.length() > 16 {
      raise Invalid("a loft takes 1…16 guide rails")
    }
    if !(leave.0.is_default() && leave.1.is_default()) {
      raise Invalid(
        "a loft that follows guide rails takes no end angle or strength: remove the rails, or set both ends back to angle 0 and strength 1",
      )
    }
    if sections.iter().any(s => !s.region.holes.is_empty()) {
      raise Invalid(
        "not supported yet: guide rails on a loft whose sections have holes",
      )
    }
    if rails.length() > 2 && !(continuity is (G0, G0)) {
      raise Invalid(
        "not supported yet: three or more guide rails on a loft whose ends are above g0",
      )
    }
  }
  let (planes, matched, reversed) = matched_loops(sections, by_segment~, rails~)
  if !rails.is_empty() {
    let solid = if rails.length() > 2 {
      many_rail_skin(planes, at(matched, 0), rails, fit, measured)
    } else {
      rail_skin(
        planes,
        at(matched, 0),
        rails,
        fit,
        measured,
        Ends::of(continuity, leave, reversed),
      )
    }
    return if reversed { solid.given_backwards() } else { solid }
  }
  let through : Array[Section] = []
  let made : Array[Array[Array[Run]]] = []
  for l in matched {
    made.push(section_runs(planes, l, smoothed=!by_segment))
  }
  for s, plane in planes {
    through.push({
      origin: plane.to_world(loop_centroid(at(at(matched, 0), s).segs)),
      normal: winding_normal(plane, at(at(matched, 0), s).segs),
      loops: made.map(l => l[s]),
    })
  }
  let solid = skinned(
    through,
    loft_degree(sections.length()),
    measured,
    Ends::of(continuity, leave, reversed),
  )
  if reversed {
    solid.given_backwards()
  } else {
    solid
  }
}

///|
/// The plane's normal on the side the loop runs counter-clockwise round.
fn winding_normal(
  plane : @values.Plane,
  segs : Array[@values.Seg2],
) -> @values.Vec3 {
  let n = plane.normal()
  if loop_area(segs) >= 0.0 {
    n
  } else {
    n.scale(-1.0)
  }
}

///|
/// The sections' planes in the order the loft is built, for each loop its matched sections (a
/// hole's turned against the outer loop, its segments numbered as given), and whether that order
/// is the given one's reverse.
fn matched_loops(
  sections : Array[Profile],
  by_segment~ : Bool = false,
  rails~ : Array[Array[@values.Vec3]] = [],
) -> (Array[@values.Plane], Array[Array[MatchedSection]], Bool) raise LoftError {
  if sections.length() < 2 || sections.length() > 50 {
    raise Invalid("a loft needs 2…50 sections")
  }
  let holes = sections[0].region.holes.length()
  if !sections.iter().all(s => s.region.holes.length() == holes) {
    raise Invalid("every loft section must have the same number of holes")
  }
  for s in sections {
    let mut count = s.region.outer.segs.length()
    if count == 0 {
      raise Invalid("empty section")
    }
    for h in s.region.holes {
      count = count + h.segs.length()
      if h.segs.is_empty() {
        raise Invalid("empty section")
      }
    }
    if holes > 128 || count > MAX_SEGS {
      raise Invalid("too many loops or segments in a loft section")
    }
    region_ok(s.region)
  }
  let reversed = loft_reversed(sections)
  let ordered = if reversed { sections.rev() } else { sections }
  let order = paired_holes(ordered)
  let out : Array[Array[MatchedSection]] = []
  for l in 0..<=holes {
    let given : Array[LoftSection] = []
    let joins : Array[Array[Bool]] = []
    for s, p in ordered {
      let k = if l == 0 { 0 } else { order[s][l - 1] + 1 }
      let segs = if k == 0 {
        p.region.outer.segs
      } else {
        p.region.holes[k - 1].segs
      }
      given.push({ origin: p.plane.origin, x: p.plane.x, y: p.plane.y, segs, })
      let flags = p.joins.get(k).unwrap_or([])
      joins.push(
        Array::makei(segs.length(), i => flags.get(i).unwrap_or(false)),
      )
    }
    let joins = if by_segment { [] } else { joins }
    // three or more rails do not turn the pairing
    let guided = if l > 0 ||
      rails.is_empty() ||
      rails.length() > 2 ||
      by_segment {
      None
    } else if reversed {
      rail_guides(given.rev(), rails).map(g => g.map(row => row.rev()))
    } else {
      rail_guides(given, rails)
    }
    // Rails only turn the pairing: where the match they turn fails, the sections are matched
    // without them.
    let matched = match guided {
      Some(guides) =>
        match_runs(given, joins, MAX_SEGS, guides~) catch {
          Unsupported(_) as e => raise e
          _ => match_runs(given, joins, MAX_SEGS)
        }
      None => match_runs(given, joins, MAX_SEGS)
    }
    out.push(
      if l == 0 {
        matched
      } else {
        matched.map(m => {
          let n = m.segs.length()
          {
            segs: m.segs.rev().map(seg_reversed),
            from: m.from.rev(),
            // segment i of the turned loop follows on segment i - 1 as n - i followed on
            // n - i - 1
            joins: Array::makei(n, i => m.joins[(n - i) % n]),
          }
        })
      },
    )
  }
  (ordered.map(s => s.plane), out, reversed)
}

///|
/// The solid of sections given in the other order: its first is their last.
fn Solid::given_backwards(self : Solid) -> Solid {
  {
    ..self,
    origins: self.origins.map(o => {
      match o {
        StartCap => EndCap
        EndCap => StartCap
        Side(loop_~, segments~) => Side(loop_~, segments=segments.rev())
      }
    }),
  }
}
