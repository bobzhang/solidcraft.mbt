// Profiles raised from a body or sunk into it (`FeatureKind::Emboss` of
// `crates/doc/src/eval_more.rs`, `crates/feature-plastic/src/emboss.rs`): straight from their
// sketch, onto a picked face, or wrapped round a wall the sketch touches. What is wrapped is
// built exactly, so only lines along the wall and round it are; the original fits the others.

///|
extend @values.Region2 with @profile.Region2Geom::{bounds}

///|
fn Run::emboss_step(self : Run, f : Feature) -> Unit raise Failure {
  let ss = self.profile_sketch(f)
  let pick = Pick::read(
    Some(field(f.fields, "profiles").unwrap_or({ "type": "all" })),
    0,
  )
  let given = (name : String, kind : _) => {
    if field(f.fields, name) is None {
      0.0
    } else {
      self.value_of(f.fields, name, kind)
    }
  }
  let shift = @values.vec2(given("offset_x", Length), given("offset_y", Length))
  let turn = given("angle", Angle)
  let regions = placed_profiles(
    @regions.merge_regions(select_profiles(ss, pick, self.notes)),
    shift,
    turn,
  )
  let depth = self.length_of(f, "depth")
  if !(depth > 0.0) {
    raise Invalid("the emboss depth must be positive")
  }
  let sunk = is_on(f.fields, "deboss")
  let named = self.inputs(f, "targets", "target_features")
  let operation = if sunk { "cut" } else { "join" }
  let key = "emboss|\{f.id}|\{ss.revision}|\{plane_key(ss.plane)}|\{bits(shift.x)}|\{bits(shift.y)}|\{bits(turn)}|\{bits(depth)}|\{sunk}|\{field(f.fields, "profiles").map_or("", p => p.stringify())}"
  match field(f.fields, "face") {
    None => {
      if self.bodies.is_empty() {
        raise Invalid("there is no body to emboss")
      }
      let (lo, hi) = if sunk { (-depth, 0.0) } else { (0.0, depth) }
      let before = self.bodies.map(b => b.shape.revision)
      let said = self.notes.length()
      guard self.keep(key, () => {
          Tools(
            regions.map(region => {
              let tool = extruded(ss, region, {
                lo,
                hi,
                caps: ("", ""),
                cap_synonyms: ([], []),
                lean: None,
                beside: None,
              })
              // The original names none of its faces.
              { ..tool, roles: tool.roles.map(_ => []), }
            }),
          )
        })
        is Tools(tools) else {
        return
      }
      self.apply(f, key, tools, operation, named)
      if self.bodies.map(b => b.shape.revision) == before {
        let what = if sunk { "deboss" } else { "emboss" }
        self.notes.truncate(said)
        self.notes.push(
          "the \{what} changed nothing; check where its profile lies, which side of the face the sketch is on, and the depth",
        )
      }
    }
    Some(Object(face)) => {
      let on = text_in(face, "body").unwrap_or("")
      if !named.is_empty() && named != [on] {
        raise Invalid("cylinder emboss must keep its selected target body")
      }
      guard self.find(on) is Some(i) else {
        raise Unknown("emboss body `\{on}`")
      }
      let at = vector_in(face, "at")
      if f.names("face_names").get(0).unwrap_or("") == "" {
        raise Invalid("selected emboss face has no persistent identity")
      }
      let picked = self.picked_faces(
        f,
        "Emboss",
        Some(on),
        [at],
        f.names("face_names"),
      )
      let name = f.names("face_names")[0]
      // One piece of a wall is not the wall: SolidCraft looks this name up strictly.
      guard EdgeTable::of(self.bodies[i].shape) is Some(table) &&
        table.level(picked.faces[0], face_written_now(name)) is Some(level) else {
        raise NotCovered("finding the face `\{elided(name)}` again")
      }
      // Before a copy could split a wall, its name meant the piece the pick lies on.
      if !(level is Exact || name.contains("#")) &&
        !(
          self.plain_names(f) &&
          FaceFinder::new(self, f).on(i, picked.faces, at, saved_reach) is [_, ..]
        ) {
        raise reselect(f, name)
      }
      let by = self.seen_from(f, self.bodies[i])
      guard by.inverse() is Some(back) && back.plane(ss.plane) is Some(plane) else {
        raise Invalid("invalid cylinder sketch frame")
      }
      let shape = self.bodies[i].shape
      guard shape.brep is Some(brep) else {
        raise NotCovered("`\{on}`, which this step works on,")
      }
      let key = "\{key}|\{shape.revision}|\{picked.faces[0]}|\{plane_key(plane)}|\{vec_key(at)}"
      guard self.keep(key, () => {
          let pieces = embossed_pieces(
            brep,
            picked.faces,
            back.point(at),
            plane,
            regions,
            depth,
            sunk,
          )
          Tools(
            pieces.map(brep => {
              brep,
              roles: brep.faces.map(_ => []),
              prism: None,
            }),
          )
        })
        is Tools(tools) else {
        return
      }
      // The seam of a body that is the same however it is turned goes to the far side.
      let mut shape = match seam_aside(brep, picked.faces, plane, regions) {
        Some(turn) => shape.at(turn)
        None => shape
      }
      for k, tool in tools {
        shape = self.after_boolean(
          f,
          on,
          shape,
          {
            brep: tool.brep,
            names: made_names(tool.roles, f.id),
            key: "\{key}|\{k}",
            trace: None,
          },
          if sunk {
            Cut
          } else {
            Join
          },
        )
        if shape.brep is None {
          raise Kernel("emboss: a profile would leave nothing of the body")
        }
      }
      self.change(i, shape)
    }
    Some(_) => raise Invalid("damaged design: `face` is no picked face")
  }
}

///|
/// The profiles turned about the middle of their box and then shifted, as the original moves
/// them (`emboss_placement`). The profiles and not their plane: on a round wall only the
/// middle of the plane counts, and its sides are set square with the wall.
fn placed_profiles(
  regions : Array[@values.Region2],
  shift : @values.Vec2,
  turn : Double,
) -> Array[@values.Region2] raise Failure {
  if shift.x == 0.0 && shift.y == 0.0 && turn == 0.0 {
    return regions
  }
  if !(shift.x.abs() < 1.0e9 && shift.y.abs() < 1.0e9 && @values.is_finite(turn)) {
    raise Invalid("the emboss offsets or angle are out of range")
  }
  let turn = turn - (turn / @values.TAU).trunc() * @values.TAU
  let mut placed = @geom.Rigid2::turn(turn)
  let mut to = shift
  if turn != 0.0 {
    let (lo, hi) = profiles_box(regions)
    let middle = (lo + hi).scale(0.5)
    to = to + middle - placed.vector(middle)
  }
  placed = placed.then_shift(to)
  regions.map(region => placed.region(region))
}

///|
fn profiles_box(
  regions : Array[@values.Region2],
) -> (@values.Vec2, @values.Vec2) {
  let mut lo = @values.vec2(@double.infinity, @double.infinity)
  let mut hi = -lo
  for region in regions {
    let box = region.bounds()
    lo = @values.vec2(fmin(lo.x, box.min.x), fmin(lo.y, box.min.y))
    hi = @values.vec2(fmax(hi.x, box.max.x), fmax(hi.y, box.max.y))
  }
  (lo, hi)
}

///|
const OFF_THE_FACE : String = "emboss: the sketch is not fitting the selected target face. Either scale the face up or the sketch down"

///|
/// The solids that are joined to the body, or cut from it, for profiles on its picked face.
fn embossed_pieces(
  brep : @brep.Brep,
  picked : Array[Int32],
  at : @values.Vec3,
  plane : @values.Plane,
  regions : Array[@values.Region2],
  depth : Double,
  sunk : Bool,
) -> Array[@brep.Brep] raise Failure {
  let overlap = fmin(fmax(depth * 0.2, 0.1), 2.0)
  let (lo, hi) = if sunk { (-depth, overlap) } else { (-overlap, depth) }
  match analytic_of(brep.faces[picked[0]].surface) {
    Some(Flat(origin, n)) => {
      let out = way_out(brep, picked[0], n)
      guard plane_from_normal(origin, out) is Some(on) else {
        raise NotCovered("an emboss onto this face")
      }
      if out.dot(plane.normal()).abs() < 1.0e-9 {
        raise Kernel(OFF_THE_FACE)
      }
      let slab = straight_prism(on, flat_region(brep, picked[0], on), lo, hi)
      regions.map(region => {
        let prism = prism_past(plane, region, slab, depth)
        guard boolean_brep(prism, slab, Intersect) is Some((piece, _)) &&
          boolean_brep(prism, slab, Cut) is Some((rest, _)) &&
          @boolean.material_regions(rest).length() == 2 else {
          raise Failure::Kernel(OFF_THE_FACE)
        }
        piece
      })
    }
    Some(Round(o, a, r)) => {
      let wall = Wall::of(brep, picked[0], o, a, r)
      match wall.wrapping(brep, plane, regions) {
        Some(frame) => {
          let picked = if wall.whole {
            picked
          } else {
            let laid = regions.map(region => {
              laid_region(region, frame.flat(wall, plane))
            })
            guard piece_under(brep, picked, wall, frame, at, laid) is Some(i) else {
              return laid_pieces(brep, wall, at, plane, regions, lo, hi)
            }
            [i]
          }
          wrapped_pieces(brep, picked, wall, frame, plane, regions, depth, sunk)
        }
        None => laid_pieces(brep, wall, at, plane, regions, lo, hi)
      }
    }
    Some(surface) => {
      let p = @faces.point_inside(brep, picked[0]) catch {
        e => raise NotCovered("an emboss onto this face (\{e.to_string()})")
      }
      let layers = Layers::of(brep, picked, surface, p, plane.normal())
      let slab = layers.between(lo, hi)
      let thin = 0.1 * overlap
      let under = layers.between(-thin, 0.0)
      let over = layers.between(0.0, thin)
      regions.map(region => {
        let prism = prism_past(plane, region, slab, depth)
        guard boolean_brep(prism, slab, Intersect) is Some((piece, _)) &&
          boolean_brep(prism, slab, Cut) is Some((rest, _)) &&
          boolean_brep(prism, under, Intersect) is Some((under, _)) &&
          boolean_brep(prism, over, Intersect) is Some((over, _)) else {
          raise Failure::Kernel(OFF_THE_FACE)
        }
        let (piece, under, over) = if @boolean.material_regions(rest).length() ==
          2 {
          (piece, under, over)
        } else {
          // The profile meets the face twice: where it is nearest the pick.
          let piece = nearest_lump(piece, at)
          guard boolean_brep(prism, piece, Cut) is Some((rest, _)) &&
            @boolean.material_regions(rest).length() == 2 else {
            raise Failure::Kernel(OFF_THE_FACE)
          }
          (piece, nearest_lump(under, at), nearest_lump(over, at))
        }
        if !layers.whole && !lies_on(brep, under, over) {
          // The face ends under the profile, or is cut in a way the layers don't follow.
          raise Failure::NotCovered("an emboss across the edge of this face")
        }
        piece
      })
    }
    _ => raise NotCovered("an emboss onto a face like this")
  }
}

///|
/// Whether `under` is all in the body and `over` all out of it: the two then stand on its face.
fn lies_on(
  brep : @brep.Brep,
  under : @brep.Brep,
  over : @brep.Brep,
) -> Bool raise Failure {
  boolean_brep(under, brep, Cut) is None &&
  boolean_brep(over, brep, Intersect) is None
}

///|
/// The part of a solid that is nearest a point.
fn nearest_lump(
  brep : @brep.Brep,
  at : @values.Vec3,
) -> @brep.Brep raise Failure {
  let lumps = @boolean.lumps(brep) catch {
    e => raise NotCovered("an emboss onto this face (\{e.message()})")
  }
  let far = lumps.map(lump => {
    face_distances(lump.brep, at).fold(init=@double.infinity, fmin)
  })
  let mut best = 0
  for k, d in far {
    if d < far[best] {
      best = k
    }
  }
  for k, d in far {
    if k != best && d - far[best] <= 1.0e-6 {
      raise Kernel(OFF_THE_FACE)
    }
  }
  lumps[best].brep
}

///|
/// The solid between two heights out of a round face, as `emboss_slab` thickens it.
priv struct Layers {
  between : (Double, Double) -> @brep.Brep raise Failure
  /// Whether they end where the face does.
  whole : Bool
}

///|
fn Layers::between(
  self : Layers,
  lo : Double,
  hi : Double,
) -> @brep.Brep raise Failure {
  (self.between)(lo, hi)
}

///|
/// The layers of a ball, a ring or a cone beside its face, `p` a point on it. `n` is the way
/// the profiles go.
fn Layers::of(
  brep : @brep.Brep,
  picked : Array[Int32],
  surface : Analytic,
  p : @values.Vec3,
  n : @values.Vec3,
) -> Layers raise Failure {
  let face = picked[0]
  // The way out of the material, against `d`, away from the inside of the shape.
  let sign = (d : @values.Vec3) => {
    guard d.normalized() is Some(d) else {
      raise Failure::NotCovered("an emboss onto a face like this")
    }
    if way_out(brep, face, d).dot(d) > 0.0 {
      1.0
    } else {
      -1.0
    }
  }
  let hollow = (large : @brep.Brep, small : @brep.Brep) => {
    guard boolean_brep(large, small, Cut) is Some((made, _)) else {
      raise Failure::NotCovered("an emboss onto a face like this")
    }
    made
  }
  match surface {
    Ball(c, r) => {
      let out = sign(p - c)
      let rim = ball_rim(brep, picked, c, p)
      {
        whole: !(rim is Other),
        between: (lo, hi) => {
          let (a, b) = (r + out * lo, r + out * hi)
          if fmin(a, b) <= 1.0e-6 {
            raise Failure::NotCovered("an emboss deeper than its face is round")
          }
          let (small, large) = (fmin(a, b), fmax(a, b))
          if rim is Ring(axis, level) && level.abs() <= 1.0e-9 * r {
            return half_shell(c, axis, small, large)
          }
          let shell = hollow(ball_across(c, large, n), ball_across(c, small, n))
          guard rim is Ring(axis, level) else { return shell }
          // The layers end square to the ball, on the cone from its middle through the rim.
          let (cone, kept) = ball_sector(c, axis, level / r, large)
          guard boolean_brep(shell, cone, if kept { Intersect } else { Cut })
            is Some((made, _)) else {
            raise Failure::NotCovered("an emboss onto a face like this")
          }
          made
        },
      }
    }
    Ring(c, axis, major, minor) => {
      let d = p - c
      let level = d - axis.scale(d.dot(axis))
      guard level.normalized() is Some(level) else {
        raise NotCovered("an emboss onto a face like this")
      }
      let out = sign(d - level.scale(major))
      let ring = (r : Double) => {
        if r <= 1.0e-6 || r >= major {
          raise Failure::NotCovered("an emboss deeper than its face is round")
        }
        turned_region(
          plastic_plane("emboss", c, level, axis),
          {
            outer: @values.Loop2::circle(@values.vec2(major, 0.0), r),
            holes: [],
          },
          @values.TAU,
        )
      }
      {
        whole: false,
        between: (lo, hi) => {
          let (a, b) = (minor + out * lo, minor + out * hi)
          hollow(ring(fmax(a, b)), ring(fmin(a, b)))
        },
      }
    }
    Pointed(apex, axis, half) => {
      let mut low = @double.infinity
      let mut high = -@double.infinity
      for l in brep.faces[face].loops {
        guard l is Edges(edges~) else { continue }
        for u in edges {
          let (start, end) = brep.edges[u.edge].vertices
          for v in [start, end] {
            let h = (brep.vertices[v].point - apex).dot(axis)
            low = fmin(low, h)
            high = fmax(high, h)
          }
        }
      }
      if !(high > low) {
        raise NotCovered("an emboss onto a face like this")
      }
      let (cos, sin) = (@det.cos(half), @det.sin(half))
      let d = p - apex
      guard (d - axis.scale(d.dot(axis))).normalized() is Some(level) else {
        raise NotCovered("an emboss onto a face like this")
      }
      let out = sign(level.scale(cos) - axis.scale(sin))
      let plane = plastic_plane("emboss", apex, level, axis)
      {
        whole: false,
        between: (lo, hi) => {
          let at = (h : Double, off : Double) => {
            @values.vec2(h * sin / cos + out * off * cos, h - out * off * sin)
          }
          let points = [at(low, lo), at(low, hi), at(high, hi), at(high, lo)]
          if points.any(p => p.x <= 1.0e-6) {
            raise Failure::NotCovered("an emboss onto the tip of a cone")
          }
          let ring = @values.Loop2::polygon(points)
          turned_region(
            plane,
            {
              outer: if ring.is_ccw() {
                ring
              } else {
                ring.reversed()
              },
              holes: [],
            },
            @values.TAU,
          )
        },
      }
    }
    _ => raise NotCovered("an emboss onto a face like this")
  }
}

///|
/// Where the part of a ball that a face covers ends.
priv enum BallRim {
  /// Nowhere: the face is the whole ball.
  NoRim
  /// On the circle at this height along the axis; the face is the part beyond it.
  Ring(@values.Vec3, Double)
  Other
}

///|
fn ball_rim(
  brep : @brep.Brep,
  picked : Array[Int32],
  center : @values.Vec3,
  p : @values.Vec3,
) -> BallRim {
  let mut found : (@values.Vec3, Double)? = None
  for e in brep.edges {
    let inside = e.uses.iter().filter(u => picked.contains(u.face)).count()
    if inside == 0 || inside == e.uses.length() {
      continue
    }
    guard e.curve is Circle(frame~, ..) &&
      frame.x_axis.cross(frame.y_axis).normalized() is Some(axis) else {
      return Other
    }
    match found {
      None => found = Some((axis, (frame.origin - center).dot(axis)))
      Some((first, level)) =>
        if axis.dot(first).abs() < 1.0 - 1.0e-12 ||
          ((frame.origin - center).dot(first) - level).abs() > 1.0e-7 {
          return Other
        }
    }
  }
  match found {
    None => NoRim
    Some((axis, level)) =>
      if (p - center).dot(axis) > level {
        Ring(axis, level)
      } else {
        Ring(-axis, -level)
      }
  }
}

///|
/// What is between two balls about one middle, on the side of it `axis` goes. Its poles are on
/// the rim.
fn half_shell(
  center : @values.Vec3,
  axis : @values.Vec3,
  small : Double,
  large : Double,
) -> @brep.Brep raise Failure {
  let up = @geom.Vec3Geom::any_perp(axis)
  let quarter = HALF_TURN / 2.0
  let arc = (radius : Double, from : Double) => {
    @values.Seg2::Arc(
      center=@values.vec2_zero,
      radius~,
      start=from,
      sweep=-2.0 * from,
    )
  }
  turned_region(
    plastic_plane("emboss", center, up.cross(axis), up),
    {
      outer: {
        segs: [
          arc(large, -quarter),
          Line(a=@values.vec2(0.0, large), b=@values.vec2(0.0, small)),
          arc(small, quarter),
          Line(a=@values.vec2(0.0, -small), b=@values.vec2(0.0, -large)),
        ],
      },
      holes: [],
    },
    HALF_TURN,
  )
}

///|
/// A cone from a ball's middle past `radius`, and whether what is beyond the circle at `slope`
/// radii along `axis` is inside it or outside.
fn ball_sector(
  center : @values.Vec3,
  axis : @values.Vec3,
  slope : Double,
  radius : Double,
) -> (@brep.Brep, Bool) raise Failure {
  let (axis, slope, kept) = if slope < 0.0 {
    (-axis, -slope, false)
  } else {
    (axis, slope, true)
  }
  let plane = plastic_plane(
    "emboss",
    center,
    @geom.Vec3Geom::any_perp(axis),
    axis,
  )
  let far = 2.0 * radius
  let wide = far * (1.0 - slope * slope).sqrt() / slope
  if !(wide > 1.0e-6 && wide < 1.0e3 * far) {
    raise NotCovered("an emboss onto a face like this")
  }
  let points = [
    @values.vec2_zero,
    @values.vec2(wide, far),
    @values.vec2(0.0, far),
  ]
  let made = turned_region(
    plane,
    { outer: @values.Loop2::polygon(points), holes: [], },
    @values.TAU,
  )
  (made, kept)
}

///|
/// A ball whose poles are to the side of `n`, out of the profiles' way.
fn ball_across(
  center : @values.Vec3,
  radius : Double,
  n : @values.Vec3,
) -> @brep.Brep raise Failure {
  let axis = @geom.Vec3Geom::any_perp(n)
  turned_region(
    plastic_plane("emboss", center, n, axis),
    {
      outer: {
        segs: [
          Line(a=@values.vec2(0.0, radius), b=@values.vec2(0.0, -radius)),
          Arc(
            center=@values.vec2_zero,
            radius~,
            start=-HALF_TURN / 2.0,
            sweep=HALF_TURN,
          ),
        ],
      },
      holes: [],
    },
    @values.TAU,
  )
}

///|
fn straight_prism(
  plane : @values.Plane,
  region : @values.Region2,
  lo : Double,
  hi : Double,
) -> @brep.Brep raise Failure {
  let (region, _) = whole_arcs(region)
  let made = @extrude.extrude_region(plane, region, lo, hi) catch {
    e => raise extrude_failure(e)
  }
  made.brep
}

///|
/// The profile's prism right through `slab`.
fn prism_past(
  plane : @values.Plane,
  region : @values.Region2,
  slab : @brep.Brep,
  depth : Double,
) -> @brep.Brep raise Failure {
  let box = finite_box(slab)
  let n = plane.normal()
  let mut lo = @double.infinity
  let mut hi = -@double.infinity
  for x in [box.lo.x, box.hi.x] {
    for y in [box.lo.y, box.hi.y] {
      for z in [box.lo.z, box.hi.z] {
        let h = (@values.vec3(x, y, z) - plane.origin).dot(n)
        lo = fmin(lo, h)
        hi = fmax(hi, h)
      }
    }
  }
  straight_prism(plane, region, lo - depth - 1.0, hi + depth + 1.0)
}

///|
/// Whether a round face is the outside of what it goes round: the material is within it.
fn faces_out(
  brep : @brep.Brep,
  face : Int32,
  origin : @values.Vec3,
  axis : @values.Vec3,
) -> Bool raise Failure {
  let p = @faces.point_inside(brep, face) catch {
    e => raise NotCovered("an emboss onto this face (\{e.to_string()})")
  }
  let from = p - origin
  let radial = from - axis.scale(from.dot(axis))
  guard radial.normalized() is Some(n) else { return false }
  way_out(brep, face, n).dot(n) > 0.0
}

///|
/// The round wall of the picked face: every face of the body on its cylinder.
priv struct Wall {
  origin : @values.Vec3
  axis : @values.Vec3
  radius : Double
  /// Its material is within it.
  outside : Bool
  lo : Double
  hi : Double
  /// The body looks the same however it is turned about the axis.
  whole : Bool
  /// For such a body, how far its material goes in from an outer wall or out from a bore.
  limit : Double
}

///|
fn Wall::of(
  brep : @brep.Brep,
  picked : Int32,
  origin : @values.Vec3,
  axis : @values.Vec3,
  radius : Double,
) -> Wall raise Failure {
  let p = @faces.point_inside(brep, picked) catch {
    e => raise NotCovered("an emboss onto this face (\{e.to_string()})")
  }
  let from = p - origin
  let radial = from - axis.scale(from.dot(axis))
  let outside = way_out(brep, picked, radial.scale(1.0 / radius)).dot(radial) >
    0.0
  let mut lo = @double.infinity
  let mut hi = -@double.infinity
  let mut whole = true
  let mut limit = if outside { 0.0 } else { @double.infinity }
  for i, face in brep.faces {
    match analytic_of(face.surface) {
      Some(Round(o, a, r)) if a.cross(axis).len() <= 1.0e-9 &&
        (o - origin).cross(axis).len() <= 1.0e-7 =>
        if (r - radius).abs() <= 1.0e-7 {
          for l in face.loops {
            guard l is Edges(edges~) else { continue }
            for u in edges {
              let (start, end) = brep.edges[u.edge].vertices
              for v in [start, end] {
                let h = (brep.vertices[v].point - origin).dot(axis)
                lo = fmin(lo, h)
                hi = fmax(hi, h)
              }
              // A wall of a body that looks the same all round has only rings and seams.
              match brep.edges[u.edge].curve {
                Circle(_) | Line(_) => ()
                _ => whole = false
              }
            }
          }
        } else if outside && r < radius && !faces_out(brep, i, o, a) {
          limit = fmax(limit, r)
        } else if !outside && r > radius && faces_out(brep, i, o, a) {
          limit = fmin(limit, r)
        } else {
          whole = false
        }
      Some(Flat(_, n)) if n.cross(axis).len() <= 1.0e-9 => ()
      _ => whole = false
    }
  }
  { origin, axis, radius, outside, lo, hi, whole, limit, }
}

///|
/// How a profile is wrapped: `radial` to where the sketch touches the wall, `tangent` the way
/// round from there, `up` along the axis so that the three turn as x, y and z do.
priv struct WrapFrame {
  radial : @values.Vec3
  tangent : @values.Vec3
  up : @values.Vec3
}

///|
/// The frame to wrap the profiles in, `None` where the sketch doesn't touch the wall.
fn Wall::wrapping(
  self : Wall,
  brep : @brep.Brep,
  plane : @values.Plane,
  regions : Array[@values.Region2],
) -> WrapFrame? raise Failure {
  let n = plane.normal()
  let within = 1.0e-7 * fmax(1.0, self.radius)
  let touches = (o : @values.Vec3, a : @values.Vec3, r : Double) => {
    let off = (plane.origin - o).dot(n)
    n.dot(a).abs() <= 1.0e-9 && (off.abs() - r).abs() <= within
  }
  if !touches(self.origin, self.axis, self.radius) {
    for face in brep.faces {
      if analytic_of(face.surface) is Some(Round(o, a, r)) && touches(o, a, r) {
        raise NotCovered("an emboss whose sketch touches another wall")
      }
    }
    return None
  }
  let off = (plane.origin - self.origin).dot(n)
  let radial = if off > 0.0 { n } else { -n }
  let up = self.axis
  let tangent = up.cross(radial)
  // Profiles that aren't over the wall at all are not wrapped.
  let (lo, hi) = profiles_box(regions)
  let corners = [lo, @values.vec2(hi.x, lo.y), hi, @values.vec2(lo.x, hi.y)].map(p => {
      plane.to_world(p) - self.origin
    },
  )
  let clear = (d : @values.Vec3, lo : Double, hi : Double) => {
    corners.all(p => p.dot(d) <= lo) || corners.all(p => p.dot(d) >= hi)
  }
  let half = HALF_TURN * self.radius
  if clear(up, self.lo, self.hi) || clear(tangent, -half, half) {
    return None
  }
  if self.outside && off < 0.0 {
    raise Kernel(
      "cylinder emboss: sketch normal must point outwards from the exterior wall",
    )
  }
  Some({ radial, tangent, up, })
}

///|
fn wrap_refused(why : String) -> Failure {
  Kernel("cylinder emboss: \{why}")
}

///|
fn wrapped_pieces(
  brep : @brep.Brep,
  picked : Array[Int32],
  wall : Wall,
  frame : WrapFrame,
  plane : @values.Plane,
  regions : Array[@values.Region2],
  depth : Double,
  sunk : Bool,
) -> Array[@brep.Brep] raise Failure {
  let r = wall.radius
  let far = if wall.outside == sunk { r - depth } else { r + depth }
  if wall.whole && wall.outside && far <= wall.limit + 1.0e-7 {
    raise wrap_refused("depth reaches the axis or inner wall")
  }
  if far <= 1.0e-7 {
    raise wrap_refused("depth reaches the axis")
  }
  if wall.whole && !wall.outside && far >= wall.limit - 1.0e-7 {
    raise wrap_refused("depth breaks through the outer wall")
  }
  let thin = 0.1 * fmin(depth, r)
  // Past the wall, on the side the piece isn't.
  let back = if far > r { r - thin } else { r + thin }
  let flat = frame.flat(wall, plane)
  let round = @values.TAU * r
  let out = []
  let mut first : (Double, Double)? = None
  let strip = if !wall.whole &&
    picked is [face] &&
    plain_wall(brep, wall, picked) {
    strip_of(brep, wall, frame, face)
  } else {
    None
  }
  let flats = if strip is Some(strip) && wall.outside {
    tangent_flats(brep, wall, frame, picked[0], strip)
  } else {
    []
  }
  for region in regions {
    let (tiles, lo, hi) = match upright_tiles(region, flat) {
      Some((tiles, lo, hi)) => (tiles, lo, hi)
      None => ([], @values.vec2_zero, @values.vec2_zero)
    }
    // Curved and slanted profiles are laid round the wall as they are.
    let laid = if tiles.is_empty() {
      Some(laid_region(region, flat))
    } else {
      None
    }
    let (lo, hi) = match laid {
      Some(laid) => profiles_box([laid])
      None => (lo, hi)
    }
    if hi.x - lo.x > round + 1.0e-6 {
      raise wrap_refused(
        "profile wraps past a full turn across the cylinder seam",
      )
    }
    let inside = lo.y > wall.lo + 1.0e-7 && hi.y < wall.hi - 1.0e-7
    if strip is Some((start, end)) && !flats.is_empty() {
      // The strip of the wall and the planes that go on from it.
      let mut from = start
      let mut to = end
      for f in flats {
        if f.side < 0.0 {
          from = fmin(from, f.x - f.width)
        } else {
          to = fmax(to, f.x + f.width)
        }
      }
      if !inside {
        raise wrap_refused("profile crosses a cylinder seam or endcap boundary")
      }
      if lo.x <= from + 1.0e-7 || hi.x >= to - 1.0e-7 {
        raise wrap_refused(past_side_edge(hi.x - lo.x, to - from, flats=true))
      }
      let touch = 1.0e-6 * finite_box(brep).size()
      let reached = flats.filter(f => {
        (if f.side > 0.0 { hi.x - f.x } else { f.x - lo.x }) > -touch
      })
      if !reached.is_empty() {
        let given = match laid {
          Some(laid) => laid
          None => laid_region(region, flat)
        }
        let solid = over_flats(brep, wall, frame, reached, given)
        let (own, over) = if sunk {
          (solid(-depth, 0.0), solid(-depth, thin))
        } else {
          (solid(0.0, depth), solid(-thin, depth))
        }
        fits_beside(brep, own, sunk)
        out.push(over)
        continue
      }
    }
    if !wall.whole && flats.is_empty() && hi.x - lo.x >= round - 1.0e-6 {
      raise wrap_refused("a wall of no area")
    }
    // Every profile, not only the first, lies on the face: none is past its seam.
    match first {
      None => first = Some((lo.x, hi.x))
      Some((a, b)) => {
        let between = if b < lo.x { (b, lo.x) } else { (hi.x, a) }
        if !wall.whole &&
          between.0 < between.1 &&
          seam_met(brep, wall, frame, picked, [between]) is Some(_) &&
          !same_turned(brep, wall) {
          raise wrap_refused(
            if !between_rings(brep, picked[0]) {
              "a profile does not lie on the cylindrical face it is tangent to (it is off the face, or in a cut or hole of it)"
            } else if sunk {
              "a sunk profile lies off the cylindrical face"
            } else {
              "profile crosses a cylinder seam or endcap boundary"
            },
          )
        }
      }
    }
    let ring = (
      tiles : Array[(@values.Vec2, @values.Vec2)],
      a : Double,
      b : Double,
    ) => {
      if laid is Some(laid) {
        return laid_ring(wall, frame, laid, fmin(a, b), fmax(a, b))
      }
      joined_solid(
        tiles.map(t => wall_tile(wall, frame, t, fmin(a, b), fmax(a, b), round)),
      )
    }
    if wall.whole {
      if !inside && !sunk {
        raise wrap_refused("profile crosses a cylinder seam or endcap boundary")
      }
      if lo.y >= wall.hi - 1.0e-7 || hi.y <= wall.lo + 1.0e-7 {
        raise wrap_refused("a sunk profile lies off the cylindrical face")
      }
      if laid is Some(_) && !inside {
        raise wrap_refused(LINES_PAST_THE_EDGE)
      }
    } else {
      // Only the wall between two rings is cut on past its seam, and only by straight lines.
      let over = if laid is Some(_) {
        [(lo.x, hi.x)]
      } else {
        tiles.map(t => (t.0.x, t.1.x))
      }
      if seam_met(brep, wall, frame, picked, over) is Some(_) &&
        !same_turned(brep, wall) {
        let plain = between_rings(brep, picked[0])
        if !sunk || !plain || laid is Some(_) {
          raise wrap_refused(
            if !plain {
              "profile crosses an edge of the cylindrical face (a cut's, a seam's or an endcap's)"
            } else if sunk {
              LINES_PAST_THE_EDGE
            } else {
              "profile crosses a cylinder seam or endcap boundary"
            },
          )
        }
      }
      let given = match laid {
        Some(laid) => laid
        None => laid_region(region, flat)
      }
      let nears = nears_an_edge(brep, wall, frame, picked, given)
      let on_it = picked_holds(brep, wall, frame, picked, given)
      if !inside ||
        nears ||
        !on_it ||
        !lies_on(
          brep,
          ring(tiles, r, if wall.outside { r - thin } else { r + thin }),
          ring(tiles, r, if wall.outside { r + thin } else { r - thin }),
        ) {
        // What runs over the ends or the sides of a plain wall is cut from the body.
        if sunk && plain_wall(brep, wall, picked) {
          if laid is Some(_) {
            raise wrap_refused(LINES_PAST_THE_EDGE)
          }
          let piece = ring(tiles, back, far)
          if (!nears && !on_it) || boolean_brep(piece, brep, Intersect) is None {
            raise wrap_refused("a sunk profile lies off the cylindrical face")
          }
          out.push(piece)
          continue
        }
        raise wrap_refused(
          if inside &&
            picked is [face] &&
            plain_wall(brep, wall, picked) &&
            wall_width(brep, wall, frame, face) is Some(wide) {
            past_side_edge(hi.x - lo.x, wide)
          } else if seam_of(brep, picked) is Some(_) ||
            plain_wall(brep, wall, picked) {
            "profile crosses a cylinder seam or endcap boundary"
          } else {
            "profile crosses an edge of the cylindrical face (a cut's, a seam's or an endcap's)"
          },
        )
      }
      let piece = ring(tiles, r, far)
      fits_beside(brep, piece, sunk)
    }
    out.push(ring(tiles, back, far))
  }
  out
}

///|
/// Refuses what is raised into another part of the body, or sunk through another face.
fn fits_beside(
  brep : @brep.Brep,
  piece : @brep.Brep,
  sunk : Bool,
) -> Unit raise Failure {
  if boolean_brep(piece, brep, if sunk { Cut } else { Intersect }) is Some(_) {
    raise wrap_refused(
      if sunk {
        "the sunk profile breaks through another face of the body"
      } else {
        "the raised profile runs into another part of the body"
      },
    )
  }
}

///|
/// Why a profile that runs past the side of a wall is refused (`past_side_edge`).
fn past_side_edge(
  width : Double,
  wall : Double,
  flats~ : Bool = false,
) -> String {
  let fix = if width >= wall - 2.0e-5 {
    "make the profile narrower"
  } else {
    "move the profile round onto the wall"
  }
  let on = if flats {
    "the wall with the planes tangent to it"
  } else {
    "the wall"
  }
  "profile runs past a side edge of the cylindrical wall: it is \{fixed(width, 2)} mm wide round the wall, and \{on} \{fixed(wall, 2)} mm; \{fix}"
}

///|
/// The lengths round the wall from the frame's middle between which a face with two straight
/// sides lies (`wall_angles`).
fn strip_of(
  brep : @brep.Brep,
  wall : Wall,
  frame : WrapFrame,
  face : Int32,
) -> (Double, Double)? {
  let angle = (p : @values.Vec3) => {
    let p = p - wall.origin
    @det.atan2(p.dot(frame.tangent), p.dot(frame.radial))
  }
  let inside = @faces.point_inside(brep, face) catch { _ => return None }
  let sides : Array[Double] = []
  for l in brep.faces[face].loops {
    guard l is Edges(edges~) else { continue }
    for u in edges {
      let e = brep.edges[u.edge]
      if e.curve is Line(_) {
        sides.push(angle(curve_point(e, e.interval.0)))
      }
    }
  }
  guard sides is [a, b] else { return None }
  let middle = angle(inside)
  let up = (to : Double) => {
    let d = to - middle
    if d < 0.0 {
      d + @values.TAU
    } else {
      d
    }
  }
  // The side met first going up from the inside, and the other going down.
  let (a, b) = (fmin(up(a), up(b)), fmax(up(a), up(b)))
  let (lo, hi) = (middle + b - @values.TAU, middle + a)
  // On the turn that has the frame's middle in it, where one does.
  let turn = if hi <= 0.0 {
    @values.TAU
  } else if lo >= 0.0 {
    -@values.TAU
  } else {
    0.0
  }
  Some((wall.radius * (lo + turn), wall.radius * (hi + turn)))
}

///|
/// How far round the wall a face with two straight sides goes.
fn wall_width(
  brep : @brep.Brep,
  wall : Wall,
  frame : WrapFrame,
  face : Int32,
) -> Double? {
  strip_of(brep, wall, frame, face).map(s => s.1 - s.0)
}

///|
/// A box a profile lies in, by whole circles and control points (`profile_interval_overlaps`).
fn reach_box(region : @values.Region2) -> (@values.Vec2, @values.Vec2) {
  let mut lo = @values.vec2(@double.infinity, @double.infinity)
  let mut hi = -lo
  let add = (p : @values.Vec2, r : Double) => {
    lo = @values.vec2(fmin(lo.x, p.x - r), fmin(lo.y, p.y - r))
    hi = @values.vec2(fmax(hi.x, p.x + r), fmax(hi.y, p.y + r))
  }
  for s in region.outer.segs {
    match s {
      Line(a~, b~) => {
        add(a, 0.0)
        add(b, 0.0)
      }
      Arc(center~, radius~, ..) => add(center, radius)
      Cubic(p0~, p1~, p2~, p3~) =>
        for p in [p0, p1, p2, p3] {
          add(p, 0.0)
        }
      Conic(a~, apex~, b~, ..) =>
        for p in [a, apex, b] {
          add(p, 0.0)
        }
      Bezier(p) =>
        for p in p {
          add(p, 0.0)
        }
    }
  }
  (lo, hi)
}

///|
/// The piece of a wall in pieces that profiles are wrapped onto: the one the sketch touches,
/// between its two straight sides, or one of another shape they start on. `None` where the
/// profiles lie off all of them: they are then laid on the wall from the sketch.
fn piece_under(
  brep : @brep.Brep,
  picked : Array[Int32],
  wall : Wall,
  frame : WrapFrame,
  at : @values.Vec3,
  laid : Array[@values.Region2],
) -> Int32? raise Failure {
  let tol = 1.0e-7
  let boxes = laid.map(reach_box)
  let over = (a : Double, b : Double, up : Bool) => {
    boxes.any(x => {
      if up {
        x.1.y > a && x.0.y < b
      } else {
        x.1.x > a && x.0.x < b
      }
    })
  }
  let mut other = false
  for i in picked {
    if plain_wall(brep, wall, [i]) &&
      strip_of(brep, wall, frame, i) is Some((a, b)) {
      if a < -tol &&
        b > tol &&
        over(a, b, false) &&
        over(wall.lo, wall.hi, true) {
        return Some(i)
      }
    } else {
      other = true
      if laid.get(0) is Some(first) &&
        picked_holds(brep, wall, frame, [i], first) {
        return Some(i)
      }
    }
  }
  if other {
    Some(piece_at(brep, picked, at))
  } else {
    None
  }
}

///|
/// The line a face of a whole turn is closed along.
fn seam_of(brep : @brep.Brep, picked : Array[Int32]) -> Int32? {
  guard picked is [face] && brep.faces.get(face) is Some(face) else {
    return None
  }
  let seen : Array[Int32] = []
  for l in face.loops {
    guard l is Edges(edges~) else { continue }
    for u in edges {
      if seen.contains(u.edge) &&
        brep.edges.get(u.edge) is Some(e) &&
        e.curve is Line(_) {
        return Some(u.edge)
      }
      seen.push(u.edge)
    }
  }
  None
}

///|
/// The piece of a face in pieces that a point lies on.
fn piece_at(
  brep : @brep.Brep,
  picked : Array[Int32],
  at : @values.Vec3,
) -> Int32 raise Failure {
  let far = face_distances(brep, at)
  let mut best = picked[0]
  for i in picked {
    if far.get(i) is Some(d) && far.get(best) is Some(least) && d < least {
      best = i
    }
  }
  best
}

///|
/// Whether the picked faces hold where a profile starts.
fn picked_holds(
  brep : @brep.Brep,
  wall : Wall,
  frame : WrapFrame,
  picked : Array[Int32],
  laid : @values.Region2,
) -> Bool raise Failure {
  guard laid.loops() is [outer, ..] && outer.segs is [first, ..] else {
    return false
  }
  let p = @geom.seg_start(first)
  let a = p.x / wall.radius
  let at = wall.origin +
    frame.up.scale(p.y) +
    (frame.radial.scale(@det.cos(a)) + frame.tangent.scale(@det.sin(a))).scale(
      wall.radius,
    )
  let far = face_distances(brep, at)
  picked.any(i => far.get(i) is Some(d) && d <= 1.0e-5)
}

///|
/// Whether a wall of a whole turn has nothing but its seam and two arcs round its axis.
fn between_rings(brep : @brep.Brep, face : Int32) -> Bool {
  let rings = []
  let lines : Array[Int32] = []
  for l in brep.faces[face].loops {
    guard l is Edges(edges~) else { continue }
    for u in edges {
      match brep.edges[u.edge].curve {
        Circle(_) => rings.push(u.edge)
        Line(_) => if !lines.contains(u.edge) { lines.push(u.edge) }
        _ => return false
      }
    }
  }
  rings.length() == 2 && lines.length() == 1
}

///|
/// Whether the body is the same however it is turned about the wall's axis, with each of its
/// cylinders one face.
fn same_turned(brep : @brep.Brep, wall : Wall) -> Bool raise Failure {
  let radii : Array[(Double, Bool)] = []
  for i, face in brep.faces {
    match analytic_of(face.surface) {
      Some(Round(o, a, r)) => {
        if a.cross(wall.axis).len() > 1.0e-9 ||
          (o - wall.origin).cross(wall.axis).len() > 1.0e-7 {
          return false
        }
        let p = @faces.point_inside(brep, i) catch {
          e =>
            raise Failure::NotCovered(
              "an emboss onto this face (\{e.to_string()})",
            )
        }
        let from = p - o
        let out = (from - a.scale(from.dot(a))).scale(1.0 / r)
        let convex = way_out(brep, i, out).dot(out) > 0.0
        if radii.any(x => (x.0 - r).abs() <= 1.0e-5 && x.1 == convex) {
          return false
        }
        radii.push((r, convex))
      }
      Some(Flat(_, n)) => if n.cross(wall.axis).len() > 1.0e-9 { return false }
      _ => return false
    }
  }
  true
}

///|
/// Where a wall of a whole turn is closed, in lengths round it from the frame's middle, when
/// that is under one of the ranges `under`.
fn seam_met(
  brep : @brep.Brep,
  wall : Wall,
  frame : WrapFrame,
  picked : Array[Int32],
  under : Array[(Double, Double)],
) -> Double? {
  guard seam_of(brep, picked) is Some(seam) && brep.edges.get(seam) is Some(e) else {
    return None
  }
  let round = @values.TAU * wall.radius
  let p = curve_point(e, e.interval.0) - wall.origin
  let s = wall.radius * @det.atan2(p.dot(frame.tangent), p.dot(frame.radial))
  let touch = 1.0e-5
  if under.any(x => {
      s + ((x.0 - touch - s) / round).ceil() * round <= x.1 + touch
    }) {
    Some(s)
  } else {
    None
  }
}

///|
/// The turn that takes the seam of a wall away from the profiles over it, for a body that is
/// the same however it is turned about the wall's axis (`turned_clear`).
fn seam_aside(
  brep : @brep.Brep,
  picked : Array[Int32],
  plane : @values.Plane,
  regions : Array[@values.Region2],
) -> Placement? raise Failure {
  guard analytic_of(brep.faces[picked[0]].surface) is Some(Round(o, a, r)) &&
    seam_of(brep, picked) is Some(_) else {
    return None
  }
  let wall = Wall::of(brep, picked[0], o, a, r)
  guard wall.wrapping(brep, plane, regions) is Some(frame) &&
    same_turned(brep, wall) else {
    return None
  }
  let (lo, hi) = profiles_box(
    regions.map(region => laid_region(region, frame.flat(wall, plane))),
  )
  guard hi.x - lo.x < @values.TAU * r - 2.0e-5 &&
    seam_met(brep, wall, frame, picked, [(lo.x, hi.x)]) is Some(s) else {
    return None
  }
  let turn = (0.5 * (lo.x + hi.x) - s) / r + HALF_TURN
  let (c, n) = (@det.cos(turn), @det.sin(turn))
  let turned = (v : @values.Vec3) => {
    v.scale(c) + a.cross(v).scale(n) + a.scale(a.dot(v) * (1.0 - c))
  }
  let column = (v : @values.Vec3, w : Double) => [v.x, v.y, v.z, w]
  Some({
    columns: [
      column(turned(@values.vec3(1.0, 0.0, 0.0)), 0.0),
      column(turned(@values.vec3(0.0, 1.0, 0.0)), 0.0),
      column(turned(@values.vec3(0.0, 0.0, 1.0)), 0.0),
      column(o - turned(o), 1.0),
    ],
  })
}

///|
/// Where a point of the sketch comes to lie on the unrolled wall.
fn WrapFrame::flat(
  self : WrapFrame,
  wall : Wall,
  plane : @values.Plane,
) -> (@values.Vec2) -> @values.Vec2 {
  p => {
    let p = plane.to_world(p) - wall.origin
    @values.vec2(p.dot(self.tangent), p.dot(self.up))
  }
}

///|
/// A plane face tangent to a wall along one of its straight sides: the wall and it unroll into
/// one strip (`Flat` of `emboss/flat.rs`).
priv struct TangentFlat {
  face : Int32
  /// Where the side is, in lengths round the wall; `side` is 1.0 where the plane goes on past
  /// the wall's last angle and -1.0 before its first.
  x : Double
  side : Double
  /// How far it goes on from there.
  width : Double
  /// The plane as the strip's: its origin where the strip's is unrolled to.
  plane : @values.Plane
  /// The face's edges on the strip, without the one it shares with the wall.
  edges : Array[(@values.Vec2, @values.Vec2)]
}

///|
/// The planes tangent to the outside wall `face`, between `strip`, across its straight sides
/// (`tangent_flats`): each one loop of straight edges between the same heights, wholly past the
/// side, its material on the wall's side.
fn tangent_flats(
  brep : @brep.Brep,
  wall : Wall,
  frame : WrapFrame,
  face : Int32,
  strip : (Double, Double),
) -> Array[TangentFlat] raise Failure {
  let out : Array[TangentFlat] = []
  let near = 1.0e-6
  guard brep.faces[face].loops is [Edges(edges~)] else { return out }
  for u in edges {
    let seam = brep.edges[u.edge]
    guard seam.curve is Line(_) && seam.uses is [a, b] else { continue }
    let other = if a.face == face { b.face } else { a.face }
    guard other != face &&
      analytic_of(brep.faces[other].surface) is Some(Flat(_, n)) &&
      brep.faces[other].loops is [Edges(edges=sides)] &&
      sides.length() >= 4 &&
      sides.all(s => brep.edges[s.edge].curve is Line(_)) else {
      continue
    }
    let p = curve_point(seam, seam.interval.0) - wall.origin
    let angle = @det.atan2(p.dot(frame.tangent), p.dot(frame.radial))
    let at = (x : Double) => {
      let turn = (angle - x / wall.radius) / @values.TAU
      (turn - turn.round()).abs() * @values.TAU * wall.radius <= near
    }
    let (x, side) = if at(strip.1) {
      (strip.1, 1.0)
    } else if at(strip.0) {
      (strip.0, -1.0)
    } else {
      continue
    }
    let a = x / wall.radius
    let normal = frame.radial.scale(@det.cos(a)) +
      frame.tangent.scale(@det.sin(a))
    let along = frame.tangent.scale(@det.cos(a)) -
      frame.radial.scale(@det.sin(a))
    if way_out(brep, other, n).dot(normal) < 1.0 - 1.0e-9 {
      continue
    }
    let foot = wall.origin + normal.scale(wall.radius)
    let origin = foot - along.scale(x)
    let flat = (p : @values.Vec3) => {
      @values.vec2((p - origin).dot(along), (p - origin).dot(frame.up))
    }
    let mut width = 0.0
    let mut past = true
    let mut lo = @double.infinity
    let mut hi = -@double.infinity
    let rims : Array[(@values.Vec2, @values.Vec2)] = []
    for s in sides {
      let e = brep.edges[s.edge]
      let (a, b) = (
        flat(brep.vertices[e.vertices.0].point),
        flat(brep.vertices[e.vertices.1].point),
      )
      for v in [a, b] {
        let far = side * (v.x - x)
        width = fmax(width, far)
        past = past && far >= -near
        lo = fmin(lo, v.y)
        hi = fmax(hi, v.y)
      }
      if s.edge != u.edge {
        rims.push((a, b))
      }
    }
    if !past ||
      width <= near ||
      (lo - wall.lo).abs() > near ||
      (hi - wall.hi).abs() > near {
      continue
    }
    guard @geom.plane_new(origin, along, frame.up) is Some(plane) else {
      continue
    }
    out.push({ face: other, x, side, width, plane, edges: rims, })
  }
  out
}

///|
/// A part of what goes over a wall and its planes, without the faces where it was cut off at
/// the lines between them.
fn without_seams(
  solid : @brep.Brep,
  wall : Wall,
  flats : Array[TangentFlat],
) -> @brep.Brep raise Failure {
  let on_seam = (face : Int32) => {
    analytic_of(solid.faces[face].surface) is Some(Flat(at, n)) &&
    flats.any(f => {
      n.cross(f.plane.x).len() <= 1.0e-6 &&
      (at - wall.origin).dot(f.plane.x).abs() <= 1.0e-6
    })
  }
  if !solid.faces.mapi((i, _) => on_seam(i)).contains(true) {
    return solid
  }
  let made = @surfaces.open_sheet(solid, k => {
    if on_seam(k) {
      None
    } else {
      Some({ origins: [Face(operand=0, face=k)], change: Kept, })
    }
  }) catch {
    e => raise sheet_failure(e, "wrapping over a tangent plane")
  }
  made.body
}

///|
/// The solid between two radii over a profile that goes on from a wall onto the planes tangent
/// to it: a part for each, joined where they meet. `low` and `high` are measured out from the
/// wall. Where the profile reaches a plane's other edges it is refused.
fn over_flats(
  brep : @brep.Brep,
  wall : Wall,
  frame : WrapFrame,
  flats : Array[TangentFlat],
  laid : @values.Region2,
) -> ((Double, Double) -> @brep.Brep raise Failure) raise Failure {
  let flats = flats.copy()
  flats.sort_by((a, b) => a.x.compare(b.x))
  let zones = cut_at_seams(
    laid,
    flats.map(f => f.x),
    1.0e-6 * finite_box(brep).size(),
  )
  // The zone of the wall comes after that of a plane before it.
  let first = if flats[0].side < 0.0 { 1 } else { 0 }
  let on : Array[(TangentFlat?, Array[@values.Region2])] = []
  for i, parts in zones {
    let flat = if i == first {
      None
    } else {
      Some(if i < first { flats[0] } else { flats[flats.length() - 1] })
    }
    if flat is Some(flat) {
      let off = wrap_refused(
        "profile crosses an edge of a plane tangent to the cylindrical face",
      )
      for part in parts {
        for l in part.loops() {
          for s in l.segs {
            let row = @geom.seg_polyline(s, 1.0e-4)
            let clear = if s is Line(..) { 1.0e-6 } else { 1.0e-3 }
            for k in 1..<row.length() {
              if flat.edges.any(e => {
                  // The cut along the side itself ends on none of these.
                  stretch_gap(row[k - 1], row[k], e.0, e.1) <= clear
                }) {
                raise off
              }
            }
          }
        }
        let at = flat.plane.to_world(
          @geom.seg_point_at(part.outer.segs[0], 0.5),
        )
        if !(face_distances(brep, at).get(flat.face) is Some(d) && d <= 1.0e-5) {
          raise off
        }
      }
    }
    on.push((flat, parts))
  }
  (low, high) => {
    let parts = []
    for zone in on {
      for part in zone.1 {
        let solid = match zone.0 {
          Some(flat) => straight_prism(flat.plane, part, low, high)
          None =>
            laid_ring(wall, frame, part, wall.radius + low, wall.radius + high)
        }
        parts.push(
          without_seams(
            solid,
            wall,
            match zone.0 {
              Some(flat) => [flat]
              None => flats
            },
          ),
        )
      }
    }
    if parts is [one] {
      return one
    }
    let made = @surfaces.stitch(parts, 2.0e-5) catch {
      e => raise sheet_failure(e, "wrapping over a tangent plane")
    }
    if @surfaces.boundary_edges(made.body) > 0 {
      raise NotCovered("a profile that goes on from a round wall onto a plane")
    }
    made.body
  }
}

///|
/// Whether the wall lies between arcs at its two ends and two lines from end to end.
fn plain_wall(brep : @brep.Brep, wall : Wall, picked : Array[Int32]) -> Bool {
  let once : Map[Int32, Unit] = Map([])
  for face in picked {
    guard brep.faces[face].loops is [Edges(edges~)] else { return false }
    for u in edges {
      // A seam between the wall's own faces is used twice.
      if once.contains(u.edge) {
        once.remove(u.edge)
      } else {
        once[u.edge] = ()
      }
    }
  }
  let mut lines = 0
  for e, _ in once {
    let (start, end) = brep.edges[e].vertices
    let height = (v : Int32) => {
      (brep.vertices[v].point - wall.origin).dot(wall.axis)
    }
    let (a, b) = (
      fmin(height(start), height(end)),
      fmax(height(start), height(end)),
    )
    let on = (h : Double, end : Double) => (h - end).abs() <= 1.0e-7
    match brep.edges[e].curve {
      Circle(_) if on(b, a) && (on(a, wall.lo) || on(a, wall.hi)) => ()
      Line(_) if on(a, wall.lo) && on(b, wall.hi) => lines += 1
      _ => return false
    }
  }
  lines == 2
}

///|
/// A profile of lines along the wall and round it as rectangles (`from`, `to`), and its box.
fn upright_tiles(
  region : @values.Region2,
  flat : (@values.Vec2) -> @values.Vec2,
) -> (Array[(@values.Vec2, @values.Vec2)], @values.Vec2, @values.Vec2)? raise Failure {
  let sides = []
  let levels : Array[Double] = []
  for l in region.loops() {
    for s in l.segs {
      guard s is Line(a~, b~) else { return None }
      let (a, b) = (flat(a), flat(b))
      if (a.x - b.x).abs() <= 1.0e-9 {
        sides.push((a.x, fmin(a.y, b.y), fmax(a.y, b.y)))
      } else if (a.y - b.y).abs() > 1.0e-9 {
        return None
      }
      for y in [a.y, b.y] {
        if !levels.any(l => (l - y).abs() <= 1.0e-9) {
          levels.push(y)
        }
      }
    }
  }
  levels.sort()
  sides.sort_by((a, b) => a.0.compare(b.0))
  let tiles : Array[(@values.Vec2, @values.Vec2)] = []
  for k in 1..<levels.length() {
    let (lo, hi) = (levels[k - 1], levels[k])
    let y = (lo + hi) / 2.0
    let xs = sides.filter(s => s.1 < y && s.2 > y).map(s => s.0)
    for i in 0..<(xs.length() / 2) {
      let (x0, x1) = (xs[2 * i], xs[2 * i + 1])
      // On from the one below where it is as wide.
      match
        tiles.search_by(t => {
          t.1.y == lo &&
          (t.0.x - x0).abs() <= 1.0e-9 &&
          (t.1.x - x1).abs() <= 1.0e-9
        }) {
        Some(at) => tiles[at] = (tiles[at].0, @values.vec2(tiles[at].1.x, hi))
        None => tiles.push((@values.vec2(x0, lo), @values.vec2(x1, hi)))
      }
    }
  }
  if tiles.is_empty() {
    raise wrap_refused("empty profile")
  }
  let mut lo = tiles[0].0
  let mut hi = tiles[0].1
  for t in tiles {
    lo = @values.vec2(fmin(lo.x, t.0.x), fmin(lo.y, t.0.y))
    hi = @values.vec2(fmax(hi.x, t.1.x), fmax(hi.y, t.1.y))
  }
  Some((tiles, lo, hi))
}

///|
const LINES_PAST_THE_EDGE = "a sunk profile running past the cylindrical face's edge takes only lines along the axis or round the wall"

///|
/// A profile in the wall's own lengths (`on_wall`): the way round it and the height.
fn laid_region(
  region : @values.Region2,
  flat : (@values.Vec2) -> @values.Vec2,
) -> @values.Region2 raise Failure {
  let o = flat(@values.vec2_zero)
  let cx = flat(@values.vec2(1.0, 0.0)) - o
  let cy = flat(@values.vec2(0.0, 1.0)) - o
  if (cx.len() - 1.0).abs() > 1.0e-9 ||
    (cy.len() - 1.0).abs() > 1.0e-9 ||
    cx.dot(cy).abs() > 1.0e-9 {
    raise wrap_refused("sketch plane must be tangent to the cylinder")
  }
  let turns = if cx.x * cy.y - cx.y * cy.x < 0.0 { -1.0 } else { 1.0 }
  let laid = (l : @values.Loop2) => {
    (
      {
        segs: l.segs.map(s => {
          match s {
            Line(a~, b~) => @values.Seg2::Line(a=flat(a), b=flat(b))
            Arc(center~, radius~, start~, sweep~) => {
              let d = flat(@values.vec2(@det.cos(start), @det.sin(start))) - o
              Arc(
                center=flat(center),
                radius~,
                start=@det.atan2(d.y, d.x),
                sweep=sweep * turns,
              )
            }
            Cubic(p0~, p1~, p2~, p3~) =>
              Cubic(p0=flat(p0), p1=flat(p1), p2=flat(p2), p3=flat(p3))
            Conic(a~, apex~, b~, w~) =>
              Conic(a=flat(a), apex=flat(apex), b=flat(b), w~)
            Bezier(p) => Bezier(p.map(flat))
          }
        }),
      } : @values.Loop2)
  }
  { outer: laid(region.outer), holes: region.holes.map(laid), }
}

///|
/// The solid over a laid profile between two radii.
fn laid_ring(
  wall : Wall,
  frame : WrapFrame,
  laid : @values.Region2,
  small : Double,
  large : Double,
) -> @brep.Brep raise Failure {
  let plane = plastic_plane(
    "cylinder emboss",
    wall.origin,
    frame.radial,
    frame.tangent,
  )
  let made = @primitives.wrapped_region(plane, laid, wall.radius, small, large) catch {
    Failed(why) => raise wrap_refused(why)
    e => raise primitive_failure(e)
  }
  made.brep
}

///|
/// How far apart two straight stretches are, 0.0 where they cross.
fn stretch_gap(
  a : @values.Vec2,
  b : @values.Vec2,
  c : @values.Vec2,
  d : @values.Vec2,
) -> Double {
  let to = (p : @values.Vec2, a : @values.Vec2, b : @values.Vec2) => {
    let d = b - a
    let t = if d.dot(d) > 0.0 {
      fmin(fmax((p - a).dot(d) / d.dot(d), 0.0), 1.0)
    } else {
      0.0
    }
    (a + d.scale(t)).dist(p)
  }
  let side = (a : @values.Vec2, b : @values.Vec2, p : @values.Vec2) => {
    (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
  }
  if side(a, b, c) * side(a, b, d) < 0.0 && side(c, d, a) * side(c, d, b) < 0.0 {
    return 0.0
  }
  fmin(fmin(to(a, c, d), to(b, c, d)), fmin(to(c, a, b), to(d, a, b)))
}

///|
/// Whether a profile laid on the wall meets an edge of the picked faces, or comes nearer to one
/// than can be told apart: straight ones are followed exactly, curves in short stretches.
fn nears_an_edge(
  brep : @brep.Brep,
  wall : Wall,
  frame : WrapFrame,
  picked : Array[Int32],
  laid : @values.Region2,
) -> Bool {
  let (straight, curved) = (1.0e-6, 1.0e-3 * fmin(1.0, wall.radius))
  let round = @values.TAU * wall.radius
  let outlines : Array[(Array[@values.Vec2], Bool)] = []
  for l in laid.loops() {
    for s in l.segs {
      outlines.push((@geom.seg_polyline(s, 0.1 * curved), s is Line(..)))
    }
  }
  let (lo, hi) = profiles_box([laid])
  let mid = (lo.x + hi.x) / 2.0
  let uses : Map[Int32, Int32] = Map([])
  for face in picked {
    guard brep.faces.get(face) is Some(face) else { continue }
    for l in face.loops {
      guard l is Edges(edges~) else { continue }
      for u in edges {
        uses[u.edge] = uses.get(u.edge).unwrap_or(0) + 1
      }
    }
  }
  for number, times in uses {
    // a seam between the wall's own faces is no end of it
    guard times == 1 && brep.edges.get(number) is Some(e) else { continue }
    let exact = e.curve is (Line(_) | Circle(_))
    let steps = if e.curve is Line(_) { 1 } else { 128 }
    let row : Array[@values.Vec2] = []
    for i in 0..<=steps {
      let (a, b) = e.interval
      let p = curve_point(e, a + (b - a) * i.to_double() / steps.to_double()) -
        wall.origin
      let s = wall.radius *
        @det.atan2(p.dot(frame.tangent), p.dot(frame.radial))
      let from = match row.last() {
        Some(q) => q.x
        None => mid
      }
      row.push(
        @values.vec2(s + round * ((from - s) / round).round(), p.dot(frame.up)),
      )
    }
    for turn in [-round, 0.0, round] {
      let by = @values.vec2(turn, 0.0)
      for i in 1..<row.length() {
        let (a, b) = (row[i - 1] + by, row[i] + by)
        if fmax(a.x, b.x) < lo.x - curved ||
          fmin(a.x, b.x) > hi.x + curved ||
          fmax(a.y, b.y) < lo.y - curved ||
          fmin(a.y, b.y) > hi.y + curved {
          continue
        }
        for outline in outlines {
          let (o, line) = outline
          let clear = if exact && line { straight } else { curved }
          for k in 1..<o.length() {
            if stretch_gap(a, b, o[k - 1], o[k]) <= clear {
              return true
            }
          }
        }
      }
    }
  }
  false
}

///|
/// The part of a ring between two radii over a rectangle of the unrolled wall.
fn wall_tile(
  wall : Wall,
  frame : WrapFrame,
  tile : (@values.Vec2, @values.Vec2),
  small : Double,
  large : Double,
  round : Double,
) -> @brep.Brep raise Failure {
  let (from, to) = tile
  let all = to.x - from.x >= round - 1.0e-6
  let angle = if all { @values.TAU } else { (to.x - from.x) / wall.radius }
  // `tangent` is against this plane's normal, the way a positive angle turns.
  let start = -to.x / wall.radius
  // Tiles that touch turn in one frame: the boolean joins the same arcs.
  let plane = plastic_plane(
    "cylinder emboss",
    wall.origin,
    frame.radial,
    frame.up,
  )
  let made = @primitives.revolve_region(
    plane,
    {
      outer: @values.Loop2::polygon([
        @values.vec2(small, from.y),
        @values.vec2(large, from.y),
        @values.vec2(large, to.y),
        @values.vec2(small, to.y),
      ]),
      holes: [],
    },
    @values.vec2_zero,
    @values.vec2(0.0, 1.0),
    angle,
    start~,
    join_arcs=true,
  ) catch {
    e => raise primitive_failure(e)
  }
  made.brep
}

///|
/// Profiles set square on the wall, each where its middle comes to lie when the sketch is laid
/// round it.
fn laid_pieces(
  brep : @brep.Brep,
  wall : Wall,
  at : @values.Vec3,
  plane : @values.Plane,
  regions : Array[@values.Region2],
  lo : Double,
  hi : Double,
) -> Array[@brep.Brep] raise Failure {
  let { origin: o, axis: a, radius: r, outside, .. } = wall
  let overlap = fmin(-lo, hi)
  if fmax(-lo, hi) + overlap >= r {
    raise Kernel("emboss: the depth must stay below the cylinder's radius")
  }
  let (small, large) = if outside { (r + lo, r + hi) } else { (r - hi, r - lo) }
  let from = at - o
  guard (from - a.scale(from.dot(a))).normalized() is Some(radial_at) else {
    raise Kernel("emboss: selected point is on the axis")
  }
  let (kx, ky) = (plane.x.dot(a), plane.y.dot(a))
  let along = kx.abs() > ky.abs()
  let reading = if along { plane.y } else { plane.x }
  let v = reading.cross(a).normalized().unwrap_or(radial_at)
  let radial0 = if v.dot(radial_at) >= 0.0 { v } else { -v }
  let t = a.cross(radial0)
  let tangent0 = if t.dot(reading) >= 0.0 { t } else { -t }
  let away = plane.origin - o
  let (u0, z0) = (away.dot(tangent0), away.dot(a))
  let (tx, ty) = (plane.x.dot(tangent0), plane.y.dot(tangent0))
  let ring = (small : Double, large : Double) => {
    let tile = (@values.vec2(0.0, wall.lo), @values.vec2(1.0, wall.hi))
    wall_tile(
      wall,
      { radial: radial0, tangent: a.cross(radial0), up: a, },
      tile,
      small,
      large,
      1.0,
    )
  }
  let slab = ring(small, large)
  let thin = 0.1 * overlap
  let inner = ring(r - thin, r)
  let outer = ring(r, r + thin)
  regions.map(region => {
    let (lo2, hi2) = profiles_box([region])
    let c = region.centroid()
    let theta = (u0 + c.x * tx + c.y * ty) / r
    let height = z0 + c.x * kx + c.y * ky
    let radial = radial0.scale(@det.cos(theta)) +
      tangent0.scale(@det.sin(theta))
    let tangent = tangent0.scale(@det.cos(theta)) -
      radial0.scale(@det.sin(theta))
    let mut wide = 0.0
    for p in [lo2, @values.vec2(hi2.x, lo2.y), hi2, @values.vec2(lo2.x, hi2.y)] {
      let s = p.x * tx + p.y * ty - (c.x * tx + c.y * ty)
      wide = fmax(wide, s.abs())
      let h = z0 + p.x * kx + p.y * ky
      if h < wall.lo - 1.0e-9 || h > wall.hi + 1.0e-9 {
        raise Failure::Kernel(OFF_THE_FACE)
      }
    }
    if wide > (if outside == (hi > -lo) { r } else { small }) {
      raise Failure::Kernel(OFF_THE_FACE)
    }
    let on = o + a.scale(height) + radial.scale(r)
    let (x, y) = if along {
      (a.scale(if kx < 0.0 { -1.0 } else { 1.0 }), tangent)
    } else {
      (tangent, a.scale(if ky < 0.0 { -1.0 } else { 1.0 }))
    }
    let set = plastic_plane("emboss", on - x.scale(c.x) - y.scale(c.y), x, y)
    if wide >= small * (1.0 - 1.0e-6) {
      raise Failure::NotCovered("a profile nearly as wide as the wall it is on")
    }
    // From the axis out, so through the ring on this side only.
    let out = set.normal().dot(radial)
    let (p0, p1) = if out > 0.0 {
      (-r, large - r + 1.0)
    } else {
      (r - large - 1.0, r)
    }
    let prism = straight_prism(set, region, p0, p1)
    let within = (ring : @brep.Brep) => {
      guard boolean_brep(prism, ring, Intersect) is Some((piece, _)) else {
        raise Failure::Kernel(OFF_THE_FACE)
      }
      piece
    }
    let (under, over) = if outside { (inner, outer) } else { (outer, inner) }
    if !lies_on(brep, within(under), within(over)) {
      raise Failure::Kernel(OFF_THE_FACE)
    }
    within(slab)
  })
}
