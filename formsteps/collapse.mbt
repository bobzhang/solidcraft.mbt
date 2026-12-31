// Bodies of refined Forms with a collapsed side, and of the two that one is taken apart into. Ported from
// `crates/doc/src/forms/collapse.rs` and `unweld.rs`.

///|
/// The sheets sewn with the triangle in the place of the face with the collapsed side, and the owner of
/// each face. The rest stays connected as it was.
fn collapsed(
  patch : @nurbs.NurbsSurface,
  site : @forms.Collapse,
  sheets : Array[@brep.Brep],
  owners : Array[Array[Int32]],
) -> (@brep.Brep, Array[Int32]) raise @forms.FormError {
  guard plane_of(patch) is Some(plane) else {
    no("refined Collapse currently requires an exact planar leaf")
  }
  if !each_once(owners.flatten()) {
    no("refined Collapse requires one fitted sheet per logical face")
  }
  guard owners.search(([site.face] : Array[Int32])) is Some(at) else {
    no("missing exact Collapse sheet owner")
  }
  let (before, old) = stitched(sheets, owners)
  let sheets = sheets.copy()
  sheets[at] = on_plane(region_sheet(patch, [site.parameters]), plane)
  let (body, roots) = stitched(sheets, owners)
  if before.regions.length() > 1 ||
    body.regions.length() > 1 ||
    before.shells.length() != 1 ||
    body.shells.length() != 1 {
    no("refined Collapse did not retain one valid open native skin")
  }
  if !each_once(roots) || roots.length() != old.length() {
    no("refined Collapse changed native face ownership")
  }
  let joints = connections(body, roots)
  if joints != connections(before, old) {
    no("refined Collapse changed an existing connection between native faces")
  }
  let beside = []
  for joint in joints {
    if joint.0 == site.face || joint.1 == site.face {
      beside.push(joint)
    }
  }
  if beside != [@cmp.minmax(site.face, site.neighbor)] {
    no("refined Collapse did not retain the original opposite seam")
  }
  (body, roots)
}

///|
fn each_once(ids : Array[Int32]) -> Bool {
  let sorted = ids.copy()
  sorted.sort()
  sorted.dedup()
  sorted.length() == ids.length()
}

///|
/// The owners on both sides of each edge between two faces, in order.
fn connections(
  body : @brep.Brep,
  owners : Array[Int32],
) -> Array[(Int32, Int32)] {
  let out = []
  for edge in body.edges {
    if edge.uses is [a, b] {
      out.push(@cmp.minmax(owners[a.face], owners[b.face]))
    }
  }
  out.sort()
  out
}

///|
/// Refuses two Forms whose bodies aren't the parts of the whole one's: open, on its patches, and with
/// all its faces and edges when they are sewn together again.
fn check_halves(
  whole : @forms.Definition,
  halves : (@forms.Definition, @forms.Definition),
  tolerance : Double,
) -> Unit raise @forms.FormError {
  let original = convert(whole, tolerance)
  if !original.trimmed_roots ||
    original.body.regions.length() != 2 ||
    original.body.shells.length() != 1 {
    no(
      "refined Unweld requires one closed native solid with fitted leaf charts",
    )
  }
  if !each_once(original.roots) {
    no("refined Unweld requires one original native face per logical owner")
  }
  let bodies = []
  let owners = []
  for half in [halves.0, halves.1] {
    let made = convert(half, tolerance)
    if !made.trimmed_roots ||
      made.body.regions.length() != 1 ||
      !each_once(made.roots) {
      no(
        "refined Unweld changed a retained surface or did not produce a valid open skin",
      )
    }
    bodies.push(made.body)
    owners.push(made.roots)
  }
  let (body, roots) = stitched(bodies, owners)
  let sorted = (ids : Array[Int32]) => {
    let out = ids.copy()
    out.sort()
    out
  }
  if body.regions.length() != 2 ||
    body.edges.length() != original.body.edges.length() ||
    sorted(roots) != sorted(original.roots) ||
    connections(body, roots) != connections(original.body, original.roots) {
    no("refined Unweld changed native face or seam coverage")
  }
}
