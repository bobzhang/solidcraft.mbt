// How far each of many points, a scan, is from a body's faces. Ported from
// `crates/engine/src/cmd/point_cloud_deviation.rs`; how near a point is comes from `Skin`.

///|
/// How far a point may be off unless told otherwise, in mm.
pub const SCAN_TOLERANCE : Double = 0.1

///|
/// How many points are measured unless told otherwise, and the most.
pub const SCAN_SAMPLES : Int32 = 100_000

///|
pub const MOST_SCAN_SAMPLES : Int32 = 2_000_000

///|
/// The most failures that are listed.
const MOST_FAILURES : Int32 = 100

///|
/// A point and the nearest of the body's.
pub struct Deviated {
  /// Which of the points.
  index : Int32
  point : @values.Vec3
  closest : @values.Vec3
  /// In mm; of a signed one, below 0 inside.
  distance : Double
}

///|
/// How far points are from a body. The averages are `None` when no point was measured, and what
/// tells inside from outside when it wasn't asked.
pub struct ScanDeviation {
  signed : Bool
  tolerance : Double
  /// Every how many of the points was measured, and how many these are.
  step : Int32
  sampled : Int32
  measured : Int32
  failed : Int32
  mean_abs : Double?
  mean_signed : Double?
  rms : Double?
  max_abs : Double?
  /// How many are within the tolerance.
  within : Int32
  outside : Int32?
  inside : Int32?
  on_boundary : Int32?
  /// The farthest, farthest first.
  worst : Array[Deviated]
  /// Which couldn't be measured and why, the first hundred.
  failures : Array[(Int32, String)]
  /// The distance of each sampled point.
  distances : Array[Double?]
  said : Array[String]
}

///|
/// Measure `count` points, `at` giving the place of each, against a body or some of its faces.
/// `signed`: above 0 outside the body and below 0 inside, unless given for a closed body measured on
/// all its faces. More points than `samples` are measured every so many.
pub fn scan_deviation(
  brep : @brep.Brep,
  count : Int32,
  at : (Int32) -> @values.Vec3,
  faces? : ArrayView[Int32],
  tolerance~ : Double = SCAN_TOLERANCE,
  samples~ : Int32 = SCAN_SAMPLES,
  signed? : Bool,
  worst~ : Int32 = 10,
) -> ScanDeviation raise Refused {
  let refuse = why => raise Refused(why)
  if !(tolerance >= 0.0001 && tolerance <= 1000.0) {
    refuse("The tolerance must be a number from 0.0001 to 1000.")
  }
  if samples < 1 || samples > MOST_SCAN_SAMPLES {
    refuse("The most points measured must be 1 to \{MOST_SCAN_SAMPLES}.")
  }
  if worst < 0 || worst > 1000 {
    refuse("The farthest points listed must be 0 to 1000.")
  }
  if brep.faces.is_empty() {
    refuse("The body has no faces.")
  }
  if faces is Some(faces) {
    if faces.is_empty() {
      refuse("Choose at least one face.")
    }
    for f in faces {
      if f < 0 || f >= brep.faces.length() {
        refuse("The body has no face \{f}.")
      }
    }
  }
  let open = brep.edges.iter().any(e => e.uses.length() == 1)
  if signed is Some(true) {
    if faces is Some(_) {
      refuse(
        "Inside and outside need every face of the body: a set of faces has no inside.",
      )
    }
    if open {
      refuse(
        "Inside and outside need a body that encloses a volume, and this one does not.",
      )
    }
  }
  let signed = signed.unwrap_or(!open && faces is None)
  let step = if count > samples { (count - 1) / samples + 1 } else { 1 }
  let said = []
  if count == 0 {
    said.push("The cloud has no points, so nothing was measured.")
  }
  let skin = match faces {
    None => Skin::of(brep)
    Some(faces) => Skin::of_faces(brep, faces)
  }
  let distances = []
  let failures = []
  let list : Array[Deviated] = []
  let mut failed = 0
  let mut within = 0
  let mut outside = 0
  let mut inside = 0
  let mut on_boundary = 0
  let mut sum_abs = 0.0
  let mut sum_signed = 0.0
  let mut sum_square = 0.0
  let mut max_abs = 0.0
  for i = 0; i < count; i = i + step {
    let p = at(i)
    let fail = why => {
      failed += 1
      distances.push(None)
      if failures.length() < MOST_FAILURES {
        failures.push((i, why))
      }
    }
    if !p.is_finite() {
      fail("The point's coordinates are not finite.")
      continue
    }
    guard skin.nearest(p) is Some(near) else {
      fail("The nearest point of the body can't be told.")
      continue
    }
    let (far, nearest, _, _, _) = near
    let distance = if !signed {
      far
    } else if far <= TOUCHING {
      on_boundary += 1
      0.0
    } else {
      match skin.has(p, nearest=near) {
        Some(true) => {
          inside += 1
          -far
        }
        Some(false) => {
          outside += 1
          far
        }
        None => {
          fail("Whether the point is inside the body can't be told.")
          continue
        }
      }
    }
    let size = distance.abs()
    sum_abs += size
    sum_signed += distance
    sum_square += size * size
    max_abs = max_abs.fmax(size)
    if size <= tolerance {
      within += 1
    }
    distances.push(Some(distance))
    list.push({ index: i, point: p, closest: nearest, distance, })
  }
  let sampled = distances.length()
  let measured = sampled - failed
  if step > 1 {
    said.push(
      "The cloud has \{count} points, more than the \{samples} to be measured: one point in every \{step} was measured, \{sampled} in all.",
    )
  }
  if failed > 0 {
    said.push(
      "\{failed} of \{sampled} points could not be measured and are left out of the numbers.",
    )
  }
  if on_boundary > 0 {
    said.push(
      "\{on_boundary} points lie on the body's boundary: their distance counts as 0.",
    )
  }
  // The farthest first, the same far ones by their number.
  list.sort_by((a, b) => {
    match b.distance.abs().compare(a.distance.abs()) {
      0 => a.index.compare(b.index)
      c => c
    }
  })
  let mean = (sum : Double) => {
    if measured > 0 {
      Some(sum / measured.to_double())
    } else {
      None
    }
  }
  let told = (n : Int32) => if signed { Some(n) } else { None }
  {
    signed,
    tolerance,
    step,
    sampled,
    measured,
    failed,
    mean_abs: mean(sum_abs),
    mean_signed: if signed {
      mean(sum_signed)
    } else {
      None
    },
    rms: mean(sum_square).map(v => v.sqrt()),
    max_abs: if measured > 0 {
      Some(max_abs)
    } else {
      None
    },
    within,
    outside: told(outside),
    inside: told(inside),
    on_boundary: told(on_boundary),
    worst: list[:if worst < list.length() { worst } else { list.length() }].to_owned(),
    failures,
    distances,
    said,
  }
}

///|
/// The same with its points put elsewhere, as by where the body is.
pub fn ScanDeviation::placed(
  self : ScanDeviation,
  to : (@values.Vec3) -> @values.Vec3,
) -> ScanDeviation {
  let worst = self.worst.map(w => {
    ..w,
    point: to(w.point),
    closest: to(w.closest),
  })
  { ..self, worst, }
}

///|
/// Some of a body's faces, to look from.
fn Skin::of_faces(
  brep : @brep.Brep,
  faces : ArrayView[Int32],
) -> Skin raise Refused {
  let spec : @tess.Spec = Display(Fine)
  let mesh = @tess.tessellate(brep, spec) catch {
    _ => raise Refused("The body has no mesh to look from.")
  }
  let wanted = Array::make(brep.faces.length(), false)
  for f in faces {
    wanted[f] = true
  }
  let triangles = []
  let face_of_triangle = []
  for i, f in mesh.face_of_triangle {
    if wanted[f] {
      triangles.push(mesh.triangles[i])
      face_of_triangle.push(f)
    }
  }
  if triangles.is_empty() {
    raise Refused("The faces have no mesh to look from.")
  }
  Skin::on(brep, { ..mesh, triangles, face_of_triangle, }, spec)
}
