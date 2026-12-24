// What guides a loft between its sections: rails or a centreline. Ported from the Loft arm of
// `feature_tools_with_constructor`, `rail_polylines`, `centerline_segments` and
// `loft_rail_fit` of `crates/doc/src/eval.rs`.

///|
/// What a loft follows between its sections.
priv struct Guides {
  centre : Array[@geom.PathSpan]?
  rails : Array[Array[@values.Vec3]]
  fit : @loft.RailFit
  /// Tells it from any other.
  key : String
}

///|
/// A rail's or a centreline's sketch and curves.
fn guide_entries(
  json : Json,
  what : String,
) -> (UInt64, Array[(UInt64, String)]) raise Failure {
  guard json is Object(guide) && whole(guide.get("sketch")) is Some(sketch) else {
    raise Invalid("damaged design: `\{what}` is not made of sketch curves")
  }
  (sketch, list_in(guide, "curves").map(e => path_entry(e, Some(sketch))))
}

///|
/// A guide rail as the points a loft follows it through, from its end nearest `start`.
fn Run::rail_points(
  self : Run,
  f : Feature,
  rail : Json,
  start : @values.Vec3,
) -> Array[@values.Vec3] raise Failure {
  let (_, entries) = guide_entries(rail, "rails")
  if entries.is_empty() {
    raise Invalid("a guide rail needs its curves")
  }
  let curves = self.read_curves(f, entries, Live)
  match spatial_parts(curves, start) {
    Some(parts) => shown_points_of(parts)
    None =>
      @loft.rail_through(
        drawn_chain(curves, start, "a guide rail:").map(p => {
          @geom.PathSpan::of_sketch(p.plane, p.seg)
        }),
      )
  }
}

///|
/// A loft's centreline from its end nearest `start`; 3D curves as the lines between their
/// points.
fn Run::centre_path(
  self : Run,
  f : Feature,
  line : Json,
  start : @values.Vec3,
) -> Array[@geom.PathSpan] raise Failure {
  let (sketch, entries) = guide_entries(line, "centerline")
  if entries.is_empty() {
    raise Invalid("a loft's centerline needs its curves")
  }
  for entry in entries {
    if entry.0 != sketch {
      raise Invalid(
        "a loft's centerline is one sketch's curves, not sketch \{entry.0}'s",
      )
    }
  }
  let curves = self.read_curves(f, entries, Live)
  let path : Array[@geom.PathSpan] = match spatial_parts(curves, start) {
    Some(parts) => {
      let points = shown_points_of(parts)
      Array::makei(points.length() - 1, i => Line(a=points[i], b=points[i + 1]))
    }
    None =>
      drawn_chain(curves, start, "a centreline:").map(p => {
        @geom.PathSpan::of_sketch(p.plane, p.seg)
      })
  }
  if path.get(0) is Some(first) &&
    path.last() is Some(last) &&
    (last.end() - start).len() < (first.start() - start).len() {
    path.rev().map(s => s.reversed())
  } else {
    path
  }
}

///|
/// What the loft `f` through `profiles` follows. A single rail through the middle of every
/// section is its centreline.
fn Run::guides_of(
  self : Run,
  f : Feature,
  profiles : Array[@loft.Profile],
  shaped~ : Bool,
  flat~ : Bool,
) -> Guides raise Failure {
  let rails = list_in(f.fields, "rails")
  let line = field(f.fields, "centerline")
  // Designs before format 99 lean where they don't say (`format/v99/loft-rails-leaning.rs`).
  let leaning = match field(f.fields, "rails_leaning") {
    None => self.document.format < 99
    Some(said) => said is True
  }
  let fit : @loft.RailFit = match field(f.fields, "rail_fit") {
    _ if rails.length() > 2 && leaning => LeaningWarp
    None | Some(String("scale")) => Scale
    Some(String("stretch")) => Stretch
    _ => raise Invalid("damaged design: `rail_fit` is not whole")
  }
  let none : Guides = { centre: None, rails: [], fit, key: "", }
  if rails.is_empty() && line is None {
    return none
  }
  guard profiles.get(0) is Some(first) else { return none }
  let outline : @values.Region2 = { outer: first.region.outer, holes: [], }
  let middle = first.plane.to_world(outline.centroid())
  let holed = profiles.any(p => !p.region.holes.is_empty())
  let line = match (line, rails) {
    (None, [only]) if !shaped && flat && !holed =>
      if @loft.rail_through_middles(profiles, self.rail_points(f, only, middle)) {
        Some(only)
      } else {
        None
      }
    (Some(line), rails) => {
      if !rails.is_empty() {
        raise Invalid(
          "not supported yet: a loft with both a centerline and guide rails",
        )
      }
      if shaped {
        raise Invalid(
          "a loft along a centerline takes no connectors, end angle or strength: remove them, or the centerline",
        )
      }
      if !flat {
        raise Invalid(
          "not supported yet: a loft along a centerline whose ends are above g0",
        )
      }
      if holed {
        raise Invalid(
          "not supported yet: a centerline on a loft whose sections have holes",
        )
      }
      Some(line)
    }
    _ => None
  }
  if line is Some(line) {
    let path = self.centre_path(f, line, middle)
    return { ..none, centre: Some(path), key: Route::Spatial(path).key(), }
  }
  if shaped {
    raise Invalid(
      "a loft that follows guide rails takes no end angle or strength: remove the rails, or set both ends back to angle 0 and strength 1",
    )
  }
  if holed {
    raise Invalid(
      "not supported yet: guide rails on a loft whose sections have holes",
    )
  }
  if rails.length() > 16 {
    raise Invalid("a loft takes 1…16 guide rails (a sweep one or two)")
  }
  let start = match first.region.outer.segs {
    [seg, ..] => first.plane.to_world(@geom.seg_start(seg))
    [] => @values.vec3_zero
  }
  let rails = rails.map(rail => self.rail_points(f, rail, start))
  {
    ..none,
    rails,
    key: "\{fit_key(fit)}|\{rails.map(r => r.map(vec_key).join(";")).join("|")}",
  }
}

///|
fn fit_key(fit : @loft.RailFit) -> String {
  match fit {
    Scale => "scale"
    Stretch => "stretch"
    LeaningWarp => "leaning"
  }
}

///|
/// The loft that follows them.
fn Guides::loft(
  self : Guides,
  profiles : Array[@loft.Profile],
  measured : Bool,
  continuity : (@loft.Continuity, @loft.Continuity),
  leave : (@loft.Leave, @loft.Leave),
) -> @loft.Solid raise Failure {
  try {
    match self.centre {
      Some(path) => @loft.loft_along_centerline(profiles, path, measured~)
      None =>
        @loft.loft(
          profiles,
          measured~,
          continuity~,
          leave~,
          rails=self.rails,
          fit=self.fit,
        )
    }
  } catch {
    e => raise loft_failure(e, "lofting:")
  }
}
