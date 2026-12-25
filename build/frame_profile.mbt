// A library profile outside a frame: its section's figures, and the profile drawn into a sketch. Ported from
// `properties`, `section`, `insert` and `add_loop` of `crates/engine/src/cmd/frame.rs`
// (`frame.profile.properties` and `frame.profile.insert`); the sizes there are to choose from are `frame`'s
// `standard_sizes`. A profile is given as a Frame Member keeps it, so a number typed in the design's units is
// the caller's to turn into an expression with its unit, as is putting the drawn curves into the design.

///|
pub(all) suberror ProfileError {
  ProfileError(String)
}

///|
pub fn ProfileError::message(self : ProfileError) -> String {
  let ProfileError(why) = self
  why
}

///|
/// The section of the library profile `profile` (`{"size": …}` or a kind and its dimensions), with those left out
/// filled in, and what it is called.
pub fn Model::profile_section(
  self : Model,
  profile : Json,
) -> (@frame.Section, @frame.Profile, String) raise ProfileError {
  try {
    let (p, name) = self.run.chosen_profile(profile)
    let region = p.region() catch { e => raise frame_failure(e) }
    (@frame.section(region), p.filled(), name)
  } catch {
    e => raise ProfileError(e.message())
  }
}

///|
/// Kilograms in a metre of a section of `area` mm², `density` in kg/m³.
pub fn mass_per_metre(
  area : Double,
  density : Double,
) -> Double raise ProfileError {
  if !(density > 0.0 && density <= 1.0e6) {
    raise ProfileError(
      "`density` must be a positive number of kg/m³ (at most 1e6)",
    )
  }
  area * 1.0e-6 * density
}

///|
/// Draws a library profile into `sketch` with its `anchor` at `at` (mm), turned `angle` radians about it, and tells
/// the places of the new curves; `fixed` ones are locked. A refusal may leave some of it drawn: draw in a copy.
pub fn Model::draw_profile(
  self : Model,
  sketch : @sketch.Sketch,
  profile : Json,
  at~ : @values.Vec2 = @values.vec2(0.0, 0.0),
  anchor~ : @frame.Anchor = Origin,
  angle~ : Double = 0.0,
  fixed~ : Bool = true,
) -> Array[Int32] raise ProfileError {
  // the reach of a command's point (`vec2`) and number
  if !(at.x.abs() < 1.0e9 && at.y.abs() < 1.0e9) {
    raise ProfileError("`at` must be [x, y] in sketch millimetres")
  }
  if !(angle.abs() <= 1.0e6) {
    raise ProfileError("`angle` must be a number of radians")
  }
  let region = try {
    let (p, _) = self.run.chosen_profile(profile)
    p.region() catch {
      e => raise frame_failure(e)
    }
  } catch {
    e => raise ProfileError(e.message())
  }
  let placed = @frame.placed(
    region,
    @frame.anchor_point([region], anchor),
    at,
    angle,
  )
  let made = []
  for ring in [placed.outer, ..placed.holes] {
    draw_ring(sketch, ring, made) catch {
      Invalid(why) => raise ProfileError(why)
      _ =>
        raise ProfileError(
          "sketch is too large; simplify the drawing or split it across sketches",
        )
    }
  }
  if fixed {
    for c in made {
      sketch.curves[c].fixed = true
    }
  }
  made
}

///|
/// Draws a closed loop of lines and arcs, each sharing its end points with its neighbours; one of two half arcs of
/// one circle becomes a circle (`add_loop`).
fn draw_ring(
  sketch : @sketch.Sketch,
  ring : @values.Loop2,
  made : Array[Int32],
) -> Unit raise @sketch.SketchError {
  if ring.segs
    is [
      Arc(center=c0, radius=r0, sweep=s0, ..),
      Arc(center=c1, radius=r1, sweep=s1, ..),
    ] &&
    (c0 - c1).with_z(0.0).len() <= 1.0e-9 &&
    (r0 - r1).abs() <= 1.0e-9 &&
    ((s0 + s1).abs() - @values.TAU).abs() <= 1.0e-9 {
    made.push(sketch.add_circle(c0, r0))
    return
  }
  let points = []
  for s in ring.segs {
    points.push(sketch.add_point(@profile.Seg2Geom::start(s)))
  }
  for i, s in ring.segs {
    let (a, b) = (points[i], points[(i + 1) % points.length()])
    let (from, to) = (@profile.Seg2Geom::start(s), @profile.Seg2Geom::end(s))
    made.push(
      match s {
        Line(..) => sketch.add_line_pts(a, b)
        // The sketch's arcs run counter-clockwise: a clockwise one is drawn from its end.
        Arc(center~, sweep~, ..) =>
          if sweep >= 0.0 {
            sketch.add_arc(center, from, to, a~, b~)
          } else {
            sketch.add_arc(center, to, from, a=b, b=a)
          }
        _ =>
          raise @sketch.SketchError::Invalid(
            "not supported yet: profiles with free-form edges",
          )
      },
    )
  }
}

///|
/// The profile of `json` as it is given anew: a saved frame may keep a size and its dimensions, a choice names one
/// or the other (`profile_spec`).
fn Run::chosen_profile(
  self : Run,
  json : Json,
) -> (@frame.Profile, String) raise Failure {
  if json is Object({ "size": _, .. } as spec) &&
    spec.keys().any(k => !(k is ("size" | "kind"))) {
    raise Invalid(
      "`profile`: a `size` brings its own dimensions: give `size` alone (with `kind` at most)",
    )
  }
  self.library_profile(Some(json))
}
