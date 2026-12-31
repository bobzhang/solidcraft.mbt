// Edit Face: `crates/doc/src/eval_edit_face.rs`, with the moves of `surface.edit_face`
// (crates/engine/src/cmd/edit_face.rs) and the reading of a face's net for them
// (`model.control_net` with `edit`). Left to the caller: finding the picked face among the bodies
// of the world, the numbers of the features, undo.

///|
/// How far apart two knots on `[0, 1]` can be by rounding alone.
const SAME_KNOT : Double = 1.0e-12

///|
/// An edit's field as the design keeps it, and the net it was made on.
priv struct FieldKept {
  field : @network.OffsetField
  degree : (Int64, Int64)
  count : (Int64, Int64)
  same_sense : Bool?
}

///|
fn net_change_counts(c : (Int64, Int64)) -> String {
  "\{c.0} x \{c.1}"
}

///|
/// The member of a step's field that is an object with two parts.
fn edit_pair(
  fields : Map[String, Json],
  key : String,
) -> (Json, Json) raise Failure {
  guard fields.get(key) is Some(Object({ "u": u, "v": v, .. })) else {
    raise Invalid("damaged design: an edit's `\{key}`")
  }
  (u, v)
}

///|
fn edit_counts(
  fields : Map[String, Json],
  key : String,
) -> (Int64, Int64) raise Failure {
  let whole = (json : Json) => {
    guard json is Number(n, ..) &&
      n >= 0.0 &&
      n <= 4294967295.0 &&
      n == n.floor() else {
      raise Failure::Invalid("damaged design: an edit's `\{key}`")
    }
    n.to_int64()
  }
  let (u, v) = edit_pair(fields, key)
  (whole(u), whole(v))
}

///|
/// The step's field, refused where it is not one a face can take: `field_problem`.
fn field_kept(f : Feature) -> FieldKept raise Failure {
  guard f.fields.get("field") is Some(Object(field)) &&
    f.fields.get("made_on") is Some(Object(made_on)) else {
    raise Invalid("damaged design: an edit without its field")
  }
  let problem = (why : String) => Failure::Invalid("Edit Face: \{why}")
  let degree = edit_counts(field, "degree")
  let count = edit_counts(field, "count")
  let numbers = (json : Json) => {
    guard json is Array(items) else {
      raise Failure::Invalid("damaged design: an edit's field")
    }
    items.map(x => {
      match x {
        Number(n, ..) => n
        // how a number that is not finite is written
        Null => @double.not_a_number
        _ => raise Failure::Invalid("damaged design: an edit's field")
      }
    })
  }
  let (ku, kv) = edit_pair(field, "knots")
  let knots = (numbers(ku), numbers(kv))
  guard field.get("vectors") is Some(Array(rows)) else {
    raise Invalid("damaged design: an edit's field")
  }
  let vectors = rows.map(row => {
    guard numbers(row) is [x, y, z] else {
      raise Failure::Invalid("damaged design: an edit's field")
    }
    @values.vec3(x, y, z)
  })
  let good = (d : Int64) => d >= 1L && d <= MAX_REBUILD_DEGREE
  if !good(degree.0) || !good(degree.1) {
    raise problem("each degree must be 1 to 16")
  }
  let enough = (n : Int64, d : Int64) => n > d && n <= MAX_REBUILD_POINTS
  if !enough(count.0, degree.0) || !enough(count.1, degree.1) {
    raise problem("each count must be more than its degree and at most 4096")
  }
  let rising = (k : Array[Double], n : Int64, d : Int64) => {
    k.length().to_int64() == n + d + 1L &&
    k.all(x => x.is_finite()) &&
    Array::makei(k.length() - 1, i => i).all(i => k[i] <= k[i + 1]) &&
    k[0] == 0.0 &&
    k[k.length() - 1] == 1.0
  }
  if !rising(knots.0, count.0, degree.0) || !rising(knots.1, count.1, degree.1) {
    raise problem(
      "the knots must rise from 0 to 1, count plus degree plus 1 of them each way",
    )
  }
  if vectors.length().to_int64() != count.0 * count.1 ||
    !vectors.all(v => v.x.is_finite() && v.y.is_finite() && v.z.is_finite()) {
    raise problem("the field needs count.u * count.v finite displacements")
  }
  let cols = count.1.to_int()
  let same_sense = match made_on.get("same_sense") {
    None | Some(Null) => None
    Some(True) => Some(true)
    Some(False) => Some(false)
    _ => raise Invalid("damaged design: an edit's `same_sense`")
  }
  {
    field: {
      degree: (degree.0.to_int(), degree.1.to_int()),
      knots,
      vectors: Array::makei(count.0.to_int(), i => {
        vectors[i * cols:(i + 1) * cols].to_owned()
      }),
    },
    degree: edit_counts(made_on, "degree"),
    count: edit_counts(made_on, "count"),
    same_sense,
  }
}

///|
/// What changed between the net an edit was made on and the face's net now, after "its control net":
/// its counts, else its degrees, else the directions its knots moved in.
fn net_change(
  kept : FieldKept,
  now : @network.TensorNet,
  still : @network.OffsetField?,
) -> String {
  let long = (c : (Int32, Int32)) => (c.0.to_int64(), c.1.to_int64())
  let (count, degree) = (long(now.count()), long(now.degree))
  let points = net_change_counts(count)
  if count != kept.count {
    return "changed from \{net_change_counts(kept.count)} to \{points} points"
  }
  if degree != kept.degree {
    return "still has \{points} points, but its degrees changed from \{net_change_counts(kept.degree)} to \{net_change_counts(degree)}"
  }
  let moved = (then : Array[Double], now : Array[Double]) => {
    then.length() != now.length() ||
    Array::makei(then.length(), i => i).any(i => {
      (then[i] - now[i]).abs() > SAME_KNOT
    })
  }
  let along = match still {
    Some(s) =>
      match
        (
          moved(kept.field.knots.0, s.knots.0),
          moved(kept.field.knots.1, s.knots.1),
        ) {
        (true, true) => "u and v"
        (true, false) => "u"
        (false, true) => "v"
        (false, false) => ""
      }
    None => ""
  }
  if along == "" {
    "still has \{points} points, but is no longer the net the edit was made on"
  } else {
    "still has \{points} points, but its knots along \{along} moved"
  }
}

///|
/// A net with u and v exchanged.
fn exchanged_net(net : @network.TensorNet) -> @network.TensorNet {
  {
    ..net,
    degree: (net.degree.1, net.degree.0),
    knots: (net.knots.1, net.knots.0),
    points: Array::makei(net.count().1, j => net.points.map(r => r[j])),
  }
}

///|
fn exchanged_field(field : @network.OffsetField) -> @network.OffsetField {
  {
    degree: (field.degree.1, field.degree.0),
    knots: (field.knots.1, field.knots.0),
    vectors: Array::makei(field.count().1, j => field.vectors.map(r => r[j])),
  }
}

///|
/// One face of a body displaced in place by the field the step keeps, its body with the names it had.
fn Run::edit_face_step(self : Run, f : Feature) -> Unit raise Failure {
  let doing = "Edit Face"
  f.only(doing, [
    "body", "face", "field", "made_on", "freeform", "face_names", "plain_face_names",
  ])
  let kept = field_kept(f)
  let freeform = match field(f.fields, "freeform") {
    None | Some(False) => false
    Some(True) => true
    _ => raise Invalid("damaged design: an edit's `freeform`")
  }
  let name = f.text("body", "")
  guard self.find(name) is Some(i) else { raise Unknown("body `\{name}`") }
  let body = self.bodies[i]
  let finder = FaceFinder::new(self, f)
  let brep = finder.table(i).brep
  guard field(f.fields, "face") is Some(at) else {
    raise Invalid("damaged design: an edit without its face")
  }
  guard number_triple(at) is Some(p) else {
    raise Invalid("damaged design: an edit's `face`")
  }
  let lost = (why : String) => {
    Failure::Invalid("Edit Face can't follow its face: \{why}")
  }
  let face = match self.named_picks(f, i, [p], f.names("face_names")) {
    [Some(face)] => face
    _ =>
      match finder.faces_held(i, p) {
        Ok(face) => face
        Err(0) =>
          raise lost("it is gone from `\{name}` (no face where it was picked)")
        Err(n) =>
          raise lost(
            "it was split or merged, \{n} faces of `\{name}` now meet where it was picked; edit the face again",
          )
      }
  }
  if finder.halves(i, face).length() > 1 {
    raise NotCovered("editing a wall all round held in halves")
  }
  self.no_offsets()
  let net = match self.net_read(brep, face, freeform, self.at) {
    Ok(net) => net
    Err(NotSpline(kind)) =>
      if freeform {
        raise lost(
          "it is now a \{kind} surface, which has no control net to edit (not_spline)",
        )
      } else {
        raise lost(
          "it is now a \{kind} surface; edit it again with Convert to freeform (not_spline)",
        )
      }
    Err(Trimmed) =>
      raise lost(
        "it is now trimmed: an upstream change cut or split it inside its surface (trimmed)",
      )
  }
  let turned = self.faces_exchanged(brep, name, self.at, true).contains(face)
  let (now, sense, field) = if turned {
    (
      exchanged_net(net.net),
      net.same_sense.map(s => !s),
      exchanged_field(kept.field),
    )
  } else {
    (net.net, net.same_sense, kept.field)
  }
  if kept.same_sense is Some(then) && sense is Some(s) && then != s {
    raise lost(
      "it was reversed since the edit was made (its surface now runs the other way); edit the face again",
    )
  }
  let key = "edit_face|\{f.id}|\{body.shape.revision}|\{face}|\{freeform}|\{at.stringify()}|\{f.fields.get("field").map(j => j.stringify()).unwrap_or("")}" +
    self.naming_key(name)
  let shape = self.one(key, () => {
    let made = @surfaces.field_face(brep, face, field, freeform) catch {
      Refused(why) if why.has_suffix("(net_changed)") => {
        let still = Some(
          @network.OffsetField::from_moves(now, [], @network.Locks::none()),
        ) catch {
          _ => None
        }
        let because = if now.rational {
          "a rational surface takes an edit only on the net it was made on"
        } else {
          "the edit moves its edges"
        }
        raise lost(
          "its control net \{net_change(kept, now, still)}, and \{because}; edit the face again (net_changed)",
        )
      }
      Refused(why) => raise Invalid("\{doing}: \{why}")
      e => raise sheet_failure(e, "editing a face")
    }
    self.remade(f, name, made, [body.shape])
  })
  let counted = (c : (Int32, Int32)) => (c.0.to_int64(), c.1.to_int64())
  if counted(now.count()) != kept.count || counted(now.degree) != kept.degree {
    self.notes.push(
      "Edit Face followed a changed face: its control net \{net_change(kept, now, None)}; the edit's shape is kept over the new net",
    )
  }
  self.change(i, shape)
}

///|
fn edit_net_of(
  brep : @brep.Brep,
  face : Int32,
  freeform : Bool,
) -> Result[@surfaces.EditNet, @surfaces.NoNet] raise Failure {
  @surfaces.edit_net(brep, face, freeform) catch {
    e => raise sheet_failure(e, "reading a face's control net")
  }
}

///|
/// `edit_net_of` for a body as it is before feature `before`: a wall that a sweep's mitre cut has no net to
/// edit in the original, whose stretch of wall runs on past it.
fn Run::net_read(
  self : Run,
  brep : @brep.Brep,
  face : Int32,
  freeform : Bool,
  before : Int32,
) -> Result[@surfaces.EditNet, @surfaces.NoNet] raise Failure {
  let own = edit_net_of(brep, face, freeform)
  if own is Ok(_) && self.cut_at_mitre(brep, face, before) {
    match edit_net_of(brep, face, false) {
      Ok(_) => Err(Trimmed)
      analytic => analytic
    }
  } else {
    own
  }
}

///|
/// Whether a sweep before feature `before` cut the wall `face` at a mitre: its straight lines run side by
/// side and end apart. A net drawn like that is one too, and where the design has both that is said.
fn Run::cut_at_mitre(
  self : Run,
  brep : @brep.Brep,
  face : Int32,
  before : Int32,
) -> Bool raise Failure {
  guard brep.faces.get(face) is Some(f) && mitred_net(f) else { return false }
  let mut swept = false
  let mut drawn = false
  for i in 0..<before {
    guard self.document.features.get(i) is Some(g) && !g.suppressed else {
      continue
    }
    match g.kind {
      "surface_sweep" => swept = true
      "sweep"
      | "pipe"
      | "loft"
      | "surface_loft"
      | "surface_ruled"
      | "surface_network"
      | "surface_from_net"
      | "import"
      | "edit_face"
      | "patch"
      | "surface_boundary"
      | "surface_blend"
      | "surface_extend"
      | "surface_match"
      | "surface_rebuild"
      | "surface_fair" => drawn = true
      _ => ()
    }
  }
  if swept && drawn {
    raise NotCovered("telling a wall cut at a sweep's mitre from one drawn so")
  }
  swept
}

///|
/// Whether a face's net is of straight lines side by side that end apart.
fn mitred_net(f : @brep.Face) -> Bool {
  if f.surface is (Plane(..) | PlaneThrough(..)) {
    return false
  }
  let rows = match f.nurbs.unwrap_or(f.surface) {
    Spline(points~, ..) => points
    RationalSpline(homogeneous~, ..) =>
      homogeneous.map(r => {
        r.map(p => @values.vec3(p.x / p.w, p.y / p.w, p.z / p.w))
      })
    _ => return false
  }
  let apart = (lines : Array[@values.Vec3]) => {
    guard lines is [d, ..] else { return false }
    let size = lines.fold(init=0.0, (a, v) => {
      if v.len() > a {
        v.len()
      } else {
        a
      }
    })
    size > 0.0 &&
    lines.iter().all(v => v.cross(d).len() <= 1.0e-7 * size * size) &&
    lines.iter().any(v => (v - d).len() > 1.0e-6 * (1.0 + size))
  }
  (rows.iter().all(r => r.length() == 2) && apart(rows.map(r => r[1] - r[0]))) ||
  (rows is [a, b] && apart(Array::makei(a.length(), i => b[i] - a[i])))
}

///|
/// The control net of a face as an edit of it reads it.
pub(all) struct FaceNet {
  /// The body's name and the face's place in it.
  body : String
  face : Int32
  degree : (Int32, Int32)
  /// On the surface's own box.
  knots : (Array[Double], Array[Double])
  /// By u's index, then v's.
  points : Array[Array[@values.Vec3]]
  /// As `points`; nothing for a surface that is not rational.
  weights : Array[Array[Double]]?
  /// The points that are one point: a closed face's seam, a pole.
  ties : Array[Array[(Int32, Int32)]]
  same_sense : Bool?
}

///|
/// A face of a body at the marker at `at` (in the body's own frame), with its net as the original reads
/// it.
fn Model::net_at(
  self : Model,
  body : String,
  at : @values.Vec3,
  freeform : Bool,
) -> (Int32, @surfaces.EditNet, Bool) raise Failure {
  guard self.own_bodies().iter().find_first(b => b.name == body) is Some(b) else {
    raise Unknown("body `\{body}`")
  }
  guard b.shape.brep is Some(brep) else {
    raise NotCovered("a face of a body not rebuilt")
  }
  let step : Feature = {
    id: 0xffffffffffffffffUL,
    name: "",
    kind: "edit_face",
    component: 0UL,
    suppressed: false,
    body_names: [],
    fields: Map([]),
  }
  let run = { ..self.run, bodies: [b], }
  let finder = FaceFinder::new(run, step)
  let face = finder.one_face_at(0, at, "Edit Face")
  if finder.halves(0, face).length() > 1 {
    raise NotCovered("editing a wall all round held in halves")
  }
  match run.net_read(brep, face, freeform, self.marker) {
    Ok(net) => {
      let turned = run
        .faces_exchanged(brep, body, self.marker, true)
        .contains(face)
      (face, net, turned)
    }
    Err(NotSpline(kind)) =>
      raise Invalid(
        if freeform {
          "the face is a \{kind} surface, not a B-spline surface, so it has no control net (not_spline)"
        } else {
          "the face is a \{kind}, not a spline: pick Convert to freeform (freeform: true) to edit it on its exact NURBS form (not_spline)"
        },
      )
    Err(Trimmed) =>
      raise Invalid("the face is trimmed on its surface (trimmed)")
  }
}

///|
/// The control net that Edit Face moves the points of: the one of the face of `body` at `at`, a point in
/// the body's own frame. An analytic face has one only where `freeform`.
pub fn Model::face_net(
  self : Model,
  body : String,
  at : @values.Vec3,
  freeform~ : Bool = false,
) -> FaceNet raise Failure {
  let (face, found, turned) = self.net_at(body, at, freeform)
  let net = if turned { exchanged_net(found.net) } else { found.net }
  {
    body,
    face,
    degree: net.degree,
    knots: net.knots,
    points: net.points.map(r => {
      r.map(p => @values.vec3(p.x / p.w, p.y / p.w, p.z / p.w))
    }),
    weights: if net.rational {
      Some(net.points.map(r => r.map(p => p.w)))
    } else {
      None
    },
    ties: if turned {
      found.ties.map(g => g.map(p => (p.1, p.0)))
    } else {
      found.ties
    },
    same_sense: if turned {
      found.same_sense.map(s => !s)
    } else {
      found.same_sense
    },
  }
}

///|
/// The fields of an Edit Face that moves control points of the face of `body` at `at` (`moves`: a point of
/// `Model::face_net`'s, and how far it goes in the body's own frame), the rows `locks` holds left
/// where they are. Refused where a move is past the net or of a held point, and where nothing
/// moves.
pub fn Model::edit_face_start(
  self : Model,
  body : String,
  at : @values.Vec3,
  moves : ArrayView[((Int32, Int32), @values.Vec3)],
  locks~ : @network.Locks = @network.Locks::none(),
  freeform~ : Bool = false,
) -> Map[String, Json] raise Failure {
  let (_, found, turned) = self.net_at(body, at, freeform)
  let net = if turned { exchanged_net(found.net) } else { found.net }
  let field = @network.OffsetField::from_moves(net, moves, locks) catch {
    FieldInvalid(why) | FieldUncovered(why) =>
      raise Invalid("Edit Face: \{why}")
  }
  if field.is_zero() {
    raise Invalid("the moves move nothing")
  }
  let pair = (n : (Int32, Int32)) => {
    Json::object({
      "u": Json::number(n.0.to_double()),
      "v": Json::number(n.1.to_double()),
    })
  }
  let row = (r : Array[Double]) => Json::array(r.map(x => Json::number(x)))
  let point = (p : @values.Vec3) => row([p.x, p.y, p.z])
  let vectors = []
  for r in field.vectors {
    for v in r {
      vectors.push(point(v))
    }
  }
  let made_on = Map([("degree", pair(net.degree)), ("count", pair(net.count()))])
  let sense = if turned {
    found.same_sense.map(s => !s)
  } else {
    found.same_sense
  }
  if sense is Some(s) {
    made_on["same_sense"] = Json::boolean(s)
  }
  let out : Map[String, Json] = {
    "body": Json::string(body),
    "face": point(at),
    "field": Json::object({
      "degree": pair(field.degree),
      "count": pair(field.count()),
      "knots": Json::object({ "u": row(field.knots.0), "v": row(field.knots.1) }),
      "vectors": Json::array(vectors),
    }),
    "made_on": Json::object(made_on),
  }
  if freeform {
    out["freeform"] = Json::boolean(true)
  }
  out
}
