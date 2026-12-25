// Ported from crates/engine/src/cmd/sketch_import.rs: a sketch as a DXF or an SVG file, and such
// a file as curves of a sketch.

///|
extend @values.Vec2 with @geom.Vec2Geom::{angle, dist}

///|
extend @values.Seg2 with @profile.Seg2Geom::{
  bounds,
  closest_param,
  end,
  point_at,
  polyline,
  start,
  uncovered_by,
}

///|
extend @values.Loop2 with @profile.Loop2Geom::{signed_area}

///|
using @values {type Vec2, type Seg2, type Loop2, vec2}

///|
using @sketch {type Sketch}

///|
using @regions {type Profile}

///|
using @dxf {type Geom}

///|
const PI : Double = 3.141592653589793

///|
const TAU : Double = 6.283185307179586

///|
/// Why a sketch can't be written or a file not read, as the original says it.
#derive(Eq, @debug.Debug)
pub(all) suberror Refused {
  Refused(String)
}

///|
/// The words of the refusal.
pub fn Refused::message(self : Refused) -> String {
  let Refused(why) = self
  why
}

///|
pub impl Show for Refused with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
/// A file, how many curves are in it, and what it leaves out.
pub struct Exported {
  text : String
  curves : Int32
  warning : String?
}

///|
/// The curves on their layers: outlines on OUTLINE and holes on CUT, or all on one.
#derive(Eq, @debug.Debug)
pub(all) enum Layers {
  Single
  Roles
}

///|
fn sorted(ids : Array[String]) -> String {
  let ids = ids.copy()
  ids.sort()
  ids.join("\u{0}")
}

///|
/// How many curves stand in space, which a flat drawing leaves out.
fn space_curves(sk : Sketch) -> Int32 {
  sk.wires
  .iter()
  .filter(w => (w.shown_points().length() > 1) catch { _ => false })
  .count()
}

///|
fn leaves_out(n : Int32) -> String {
  let curves = if n == 1 { "1 3D curve" } else { "\{n} 3D curves" }
  "the export is a flat drawing of the sketch plane, so it leaves out the sketch's \{curves}"
}

///|
/// The profiles that are drawn, and whether each stands in a hole. A profile that fills
/// another's hole is that hole's inside, which the hole draws; one in a hole of that is a part
/// again.
fn drawn_profiles(profiles : Array[Profile]) -> Array[(Profile, Bool)] {
  let holes : Map[String, Array[(Double, Int32)]] = Map([])
  for i, p in profiles {
    for k in 0..<p.hole_curves.length().min(p.region.holes.length()) {
      let key = sorted(p.hole_curves[k])
      let hole = (p.region.holes[k].signed_area().abs(), i)
      match holes.get(key) {
        Some(list) => list.push(hole)
        None => holes[key] = [hole]
      }
    }
  }
  let parents = profiles.map(p => {
    let area = p.region.outer.signed_area().abs()
    guard holes.get(sorted(p.outer_curves)) is Some(list) else { return None }
    let near = 1.0e-6 * (if area > 1.0 { area } else { 1.0 })
    list.iter().find_first(h => (h.0 - area).abs() <= near).map(h => h.1)
  })
  let drawn = []
  for i, p in profiles {
    let mut depth = 0
    let mut at = parents[i]
    while at is Some(up) && depth < profiles.length() {
      depth += 1
      at = parents[up]
    }
    if depth % 2 == 0 {
      drawn.push((p, depth > 0))
    }
  }
  drawn
}

///|
/// The parts of the profiles' open curves that run on past the outlines they help to close.
fn past_outlines(
  sk : Sketch,
  drawn : Array[(Profile, Bool)],
  in_profile : Set[String],
) -> Array[Seg2] {
  let tol = 1.0e-3
  let outlines = []
  for d in drawn {
    for l in [d.0.region.outer, ..d.0.region.holes] {
      for seg in l.segs {
        outlines.push((seg.bounds().inflated(tol), seg))
      }
    }
  }
  let past = []
  for i, c in sk.curves {
    let open = match c.kind {
      Line(..) | Arc(..) | Conic(..) => true
      Spline(periodic~, ..) => !periodic
      _ => false
    }
    if c.construction || !open || !in_profile.contains(c.id) {
      continue
    }
    let pieces = sk.exact_pieces(i)
    // One that ends where it starts is an outline itself.
    if !pieces.is_empty() &&
      pieces[0].start().dist(pieces[pieces.length() - 1].end()) <= tol {
      continue
    }
    for seg in pieces {
      let bounds = seg.bounds()
      let near = outlines
        .iter()
        .filter(o => o.0.overlaps(bounds))
        .map(o => o.1)
        .collect()
      past.append(seg.uncovered_by(near, tol))
    }
  }
  past
}

///|
/// The curves the profiles are made of.
fn profile_curves(profiles : Array[Profile]) -> (Set[String], Set[String]) {
  let outline = Set([])
  let cut = Set([])
  for p in profiles {
    for id in p.outer_curves {
      outline.insert(id)
    }
    for hole in p.hole_curves {
      for id in hole {
        cut.insert(id)
      }
    }
  }
  (outline, cut)
}

///|
fn at_point(sk : Sketch, i : Int32) -> Vec2 {
  match sk.points.get(i) {
    Some(p) => p.pos
    None => vec2(0.0, 0.0)
  }
}

///|
/// The sketch as an SVG drawing in `unit` (mm, cm or in). A profile is one closed path with its
/// holes; construction curves are left out.
pub fn export_svg(sk : Sketch, unit~ : String = "mm") -> Exported raise Refused {
  guard @svg.unit(unit) is Some((suffix, per_mm)) else {
    raise Refused("unsupported unit `\{unit}` (use \"mm\", \"cm\" or \"in\")")
  }
  let profiles = @regions.find_profiles(sk)
  let (outline, cut) = profile_curves(profiles)
  let in_profile = outline.union(cut)
  let drawn = drawn_profiles(profiles)
  let shapes : Array[@svg.Shape] = drawn.map(d => {
    Region(outer=d.0.region.outer, holes=d.0.region.holes)
  })
  for seg in past_outlines(sk, drawn, in_profile) {
    shapes.push(Curve([seg]))
  }
  for i, c in sk.curves {
    if c.construction || in_profile.contains(c.id) {
      continue
    }
    shapes.push(
      match c.kind {
        Line(a~, b~) => Line(at_point(sk, a), at_point(sk, b))
        Circle(c~, r~) => Circle(at_point(sk, c), r)
        Arc(c~, a~, b~) =>
          Arc(c=at_point(sk, c), a=at_point(sk, a), b=at_point(sk, b))
        _ => Curve(sk.exact_pieces(i))
      },
    )
  }
  let left_out = space_curves(sk)
  if shapes.is_empty() && left_out > 0 {
    raise Refused("\{leaves_out(left_out)}, and there is nothing else to write")
  }
  let text = @svg.write(shapes, suffix, per_mm) catch {
    Invalid(why) => raise Refused(why)
  }
  {
    text,
    curves: shapes.length(),
    warning: if left_out > 0 {
      Some(leaves_out(left_out))
    } else {
      None
    },
  }
}
