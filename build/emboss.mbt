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
        table.level(picked.faces[0], face_written_now(name)) is Some(level) &&
        (level is Exact || (level is Piece && name.contains("#"))) else {
        raise NotCovered("finding the face `\{elided(name)}` again")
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
      let mut shape = shape
      for k, tool in tools {
        shape = self.after_boolean(
          f,
          on,
          shape,
          {
            brep: tool.brep,
            names: made_names(tool.roles, f.id),
            key: "\{key}|\{k}",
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
        Some(frame) =>
          wrapped_pieces(brep, picked, wall, frame, plane, regions, depth, sunk)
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
  let box = outer_box(slab)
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
  for face in brep.faces {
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
        } else if outside && r < radius {
          limit = fmax(limit, r)
        } else if !outside && r > radius {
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
  let flat = (p : @values.Vec2) => {
    let p = plane.to_world(p) - wall.origin
    @values.vec2(p.dot(frame.tangent), p.dot(frame.up))
  }
  let round = @values.TAU * r
  let out = []
  for region in regions {
    let (tiles, lo, hi) = upright_tiles(region, flat)
    if hi.x - lo.x > round + 1.0e-6 {
      raise wrap_refused(
        "profile wraps past a full turn across the cylinder seam",
      )
    }
    let inside = lo.y > wall.lo + 1.0e-7 && hi.y < wall.hi - 1.0e-7
    let ring = (
      tiles : Array[(@values.Vec2, @values.Vec2)],
      a : Double,
      b : Double,
    ) => {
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
    } else {
      // It keeps clear of every edge of the wall.
      let clear = 1.0e-3 * fmin(1.0, r)
      let around = tiles.map(t => {
        let d = @values.vec2(clear, clear)
        (t.0 - d, t.1 + d)
      })
      if !inside ||
        !lies_on(
          brep,
          ring(around, r, if wall.outside { r - thin } else { r + thin }),
          ring(around, r, if wall.outside { r + thin } else { r - thin }),
        ) {
        // What runs over the ends or the sides of a plain wall is cut from the body.
        if runs_flat(brep, wall) {
          raise NotCovered(
            "a profile that runs off a round wall onto a flat one",
          )
        }
        if sunk && plain_wall(brep, wall, picked) {
          let piece = ring(tiles, back, far)
          if boolean_brep(piece, brep, Intersect) is None {
            raise wrap_refused("a sunk profile lies off the cylindrical face")
          }
          out.push(piece)
          continue
        }
        raise wrap_refused("profile crosses an edge of the cylindrical face")
      }
      let piece = ring(tiles, r, far)
      if boolean_brep(piece, brep, if sunk { Cut } else { Intersect })
        is Some(_) {
        raise wrap_refused(
          if sunk {
            "the sunk profile breaks through another face of the body"
          } else {
            "the raised profile runs into another part of the body"
          },
        )
      }
    }
    out.push(ring(tiles, back, far))
  }
  out
}

///|
/// Whether a flat face goes on from the wall, tangent to it: the original wraps over those too.
fn runs_flat(brep : @brep.Brep, wall : Wall) -> Bool {
  brep.faces.any(face => {
    analytic_of(face.surface) is Some(Flat(at, n)) &&
    n.dot(wall.axis).abs() <= 1.0e-9 &&
    ((at - wall.origin).dot(n).abs() - wall.radius).abs() <= 1.0e-6
  })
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
) -> (Array[(@values.Vec2, @values.Vec2)], @values.Vec2, @values.Vec2) raise Failure {
  let sides = []
  let levels : Array[Double] = []
  for l in region.loops() {
    for s in l.segs {
      guard s is Line(a~, b~) else {
        raise NotCovered("wrapping curved profiles round a wall")
      }
      let (a, b) = (flat(a), flat(b))
      if (a.x - b.x).abs() <= 1.0e-9 {
        sides.push((a.x, fmin(a.y, b.y), fmax(a.y, b.y)))
      } else if (a.y - b.y).abs() > 1.0e-9 {
        raise NotCovered("wrapping slanted profiles round a wall")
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
  (tiles, lo, hi)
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
