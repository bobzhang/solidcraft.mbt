// Where components stand. Ported from `crates/doc/src/assembly.rs`, and the frames
// profiles are read in: `constructor_profile_in_frame` of `crates/doc/src/eval.rs` and
// `profile_frame` of `crates/doc/src/body_transfer.rs`.

///|
/// A 4×4 matrix by its columns: the three axes, then the origin.
#derive(Eq, Debug)
pub struct Placement {
  columns : Array[Array[Double]]
}

///|
pub fn Placement::identity() -> Placement {
  {
    columns: Array::makei(4, c => {
      Array::makei(4, r => if c == r { 1.0 } else { 0.0 })
    }),
  }
}

///|
fn Placement::read(json : Json) -> Placement? {
  guard json is Array(columns) && columns.length() == 4 else { return None }
  let out = Placement::identity()
  for c, column in columns {
    guard column is Array(cells) && cells.length() == 4 else { return None }
    for r, cell in cells {
      guard cell is Number(x, ..) else { return None }
      out.columns[c][r] = x
    }
  }
  Some(out)
}

///|
/// `b`, then `self` (`mat_mul`).
pub fn Placement::times(self : Placement, b : Placement) -> Placement {
  let (a, b) = (self.columns, b.columns)
  {
    columns: Array::makei(4, c => {
      Array::makei(4, row => {
        // Rust's sum starts from -0.
        let mut sum = -0.0
        for k in 0..<4 {
          sum += a[k][row] * b[c][k]
        }
        sum
      })
    }),
  }
}

///|
pub fn Placement::point(self : Placement, p : @values.Vec3) -> @values.Vec3 {
  let m = self.columns
  @values.vec3(
    m[0][0] * p.x + m[1][0] * p.y + m[2][0] * p.z + m[3][0],
    m[0][1] * p.x + m[1][1] * p.y + m[2][1] * p.z + m[3][1],
    m[0][2] * p.x + m[1][2] * p.y + m[2][2] * p.z + m[3][2],
  )
}

///|
pub fn Placement::vector(self : Placement, v : @values.Vec3) -> @values.Vec3 {
  let m = self.columns
  @values.vec3(
    m[0][0] * v.x + m[1][0] * v.y + m[2][0] * v.z,
    m[0][1] * v.x + m[1][1] * v.y + m[2][1] * v.z,
    m[0][2] * v.x + m[1][2] * v.y + m[2][2] * v.z,
  )
}

///|
fn Placement::axis(self : Placement, c : Int32) -> @values.Vec3 {
  let column = self.columns[c]
  @values.vec3(column[0], column[1], column[2])
}

///|
/// `plane` carried along, `None` when it is flattened.
fn Placement::plane(self : Placement, plane : @values.Plane) -> @values.Plane? {
  @geom.plane_new(
    self.point(plane.origin),
    self.vector(plane.x),
    self.vector(plane.y),
  )
}

///|
/// The determinant of the three axes (`linear_determinant` of `cad_geom::affine`).
fn Placement::determinant(self : Placement) -> Double {
  self.axis(0).dot(self.axis(1).cross(self.axis(2)))
}

///|
/// The inverse of an affine transform (`mat_inverse`).
fn Placement::inverse(self : Placement) -> Placement? {
  let m = self.columns
  let a = (r : Int32, c : Int32) => m[c][r]
  let det = self.determinant()
  if det.abs() < 1.0e-14 || det.is_nan() || det.is_inf() {
    return None
  }
  let others = (i : Int32) => {
    match i {
      0 => (1, 2)
      1 => (0, 2)
      _ => (0, 1)
    }
  }
  let out = Placement::identity()
  for c in 0..<3 {
    for r in 0..<3 {
      // Cofactor of (c, r) / det.
      let (r0, r1) = others(c)
      let (c0, c1) = others(r)
      let minor = a(r0, c0) * a(r1, c1) - a(r0, c1) * a(r1, c0)
      let sign = if (r + c) % 2 == 0 { 1.0 } else { -1.0 }
      out.columns[c][r] = sign * minor / det
    }
  }
  let t = out.vector(self.axis(3))
  out.columns[3][0] = -t.x
  out.columns[3][1] = -t.y
  out.columns[3][2] = -t.z
  Some(out)
}

///|
/// Whether it moves nothing (`is_identity`).
fn Placement::is_identity(self : Placement) -> Bool {
  let same = Placement::identity()
  for c in 0..<4 {
    for r in 0..<4 {
      if !((self.columns[c][r] - same.columns[c][r]).abs() < 1.0e-12) {
        return false
      }
    }
  }
  true
}

///|
/// Whether it is a placement an occurrence may have: finite, a rotation that does not
/// mirror and a translation within 1e9 mm (`is_placement`).
fn Placement::is_placement(self : Placement) -> Bool {
  let m = self.columns
  m.all(column => column.all(@values.is_finite)) &&
  m[3][0].abs() <= 1.0e9 &&
  m[3][1].abs() <= 1.0e9 &&
  m[3][2].abs() <= 1.0e9 &&
  self.deviation() < 1.0e-5 &&
  self.axis(0).cross(self.axis(1)).dot(self.axis(2)) > 0.0 &&
  m[0][3].abs() < 1.0e-9 &&
  m[1][3].abs() < 1.0e-9 &&
  m[2][3].abs() < 1.0e-9 &&
  (m[3][3] - 1.0).abs() < 1.0e-9
}

///|
/// How far the three axes are from orthonormal (`rotation_deviation`).
fn Placement::deviation(self : Placement) -> Double {
  let axes = [self.axis(0), self.axis(1), self.axis(2)]
  let lengths = axes.map(a => a.dot(a).sqrt())
  if lengths.any(l => !@values.is_finite(l) || l <= 0.0) {
    return @double.infinity
  }
  let mut worst = 0.0
  for l in lengths {
    worst = fmax(worst, (l - 1.0).abs())
  }
  for pair in [(0, 1), (0, 2), (1, 2)] {
    let (i, j) = pair
    worst = fmax(
      worst,
      (axes[i].dot(axes[j]) / (lengths[i] * lengths[j])).abs(),
    )
  }
  worst
}

///|
/// Components in components, at most (`MAX_PLACEMENT_DEPTH`).
const MAX_PLACEMENT_DEPTH : Int32 = 64

///|
/// The first place a component was put in.
fn Document::occurrence_of(self : Document, component : UInt64) -> Occurrence? {
  for o in self.occurrences {
    if o.component == component {
      return Some(o)
    }
  }
  None
}

///|
/// Where a component's frame stands in the design (`component_transform`).
fn Document::component_transform(
  self : Document,
  component : UInt64,
) -> Placement {
  self.looked.insert(component)
  let mut m = Placement::identity()
  let mut c = component
  for _ in 0..<1000 {
    guard c != 0 && self.occurrence_of(c) is Some(o) else { break }
    m = o.transform.times(m)
    c = o.parent
  }
  m
}

///|
/// `component` relative to `ancestor` (`component_transform_in`).
fn Document::component_transform_in(
  self : Document,
  component : UInt64,
  ancestor : UInt64,
) -> Placement {
  self.looked.insert(component)
  self.looked.insert(ancestor)
  let mut m = Placement::identity()
  let mut c = component
  for _ in 0..<MAX_PLACEMENT_DEPTH {
    guard c != ancestor && self.occurrence_of(c) is Some(o) else { break }
    m = o.transform.times(m)
    c = o.parent
  }
  m
}

///|
/// The components it is in, itself first (`component_ancestors`).
fn Document::ancestors(self : Document, component : UInt64) -> Array[UInt64] {
  let chain = [component]
  let mut component = component
  for _ in 0..<MAX_PLACEMENT_DEPTH {
    guard self.occurrence_of(component) is Some(occurrence) &&
      !chain.contains(occurrence.parent) else {
      break
    }
    component = occurrence.parent
    chain.push(component)
  }
  chain
}

///|
/// The nearest component both are in (`common_ancestor`).
fn Document::common_ancestor(self : Document, a : UInt64, b : UInt64) -> UInt64 {
  if a == 0 || b == 0 {
    return 0
  }
  if a == b {
    return a
  }
  let above = self.ancestors(a)
  for c in self.ancestors(b) {
    if above.contains(c) {
      return c
    }
  }
  0
}

///|
/// How the profile's owner stands for a feature that makes bodies from it, `None` when
/// both see it alike (`constructor_profile_in_frame`).
fn Document::profile_placement(
  self : Document,
  feature : Feature,
  owner : UInt64,
) -> Placement? raise Failure {
  if field(feature.fields, "profile_frame") is Some(frame) {
    guard Placement::read(frame) is Some(frame) && frame.is_placement() else {
      raise Invalid("stored profile frame is invalid")
    }
    let ancestor = self.common_ancestor(feature.component, owner)
    let owner = self.component_transform_in(owner, ancestor)
    guard frame.inverse() is Some(inverse) else {
      raise Invalid("stored profile frame is singular")
    }
    return Some(inverse.times(owner))
  }
  if self.transferred_frame(feature, owner) is Some(frame) {
    return Some(frame)
  }
  self.live_placement(feature, owner)
}

///|
/// How the component `owner` stands in the feature's now (`sketch_in_feature_frame`).
fn Document::live_placement(
  self : Document,
  feature : Feature,
  owner : UInt64,
) -> Placement? raise Failure {
  if owner == feature.component || self.occurrences.is_empty() {
    return None
  }
  guard self.component_transform(feature.component).inverse() is Some(inverse) else {
    raise Invalid("profile consumer frame is invalid")
  }
  Some(inverse.times(self.component_transform(owner)))
}

///|
/// The frame of a feature whose new bodies all go to the profile's component later
/// (`profile_frame` of `body_transfer.rs`).
fn Document::transferred_frame(
  self : Document,
  feature : Feature,
  owner : UInt64,
) -> Placement? {
  if feature.body_names.is_empty() ||
    owner == feature.component ||
    !(field(feature.fields, "operation") is (None | Some(String("new_body")))) {
    return None
  }
  let frames : Map[String, (UInt64, Placement)] = Map([])
  for name in feature.body_names {
    frames[name] = (feature.component, Placement::identity())
  }
  guard self.index.get(feature.id) is Some(at) else { return None }
  for i in (at + 1)..<self.marker {
    guard self.features.get(i) is Some(step) &&
      !step.suppressed &&
      Transfer::read(step) is Some(transfer) else {
      continue
    }
    for name in transfer.bodies {
      if frames.get(name) is Some((component, frame)) {
        if component != transfer.from || !transfer.transform.is_placement() {
          return None
        }
        frames[name] = (transfer.to, transfer.transform.times(frame))
      }
    }
    if frames.values().all(f => f.0 == owner) {
      // Rust reads them in the order of the names.
      guard sorted(frames.keys().to_array()).get(0) is Some(first) &&
        frames.get(first) is Some((_, first)) else {
        return None
      }
      return if frames.values().all(f => f.1 == first) {
        first.inverse()
      } else {
        None
      }
    }
  }
  None
}

///|
/// A step that gives bodies to another component.
priv struct Transfer {
  bodies : Array[String]
  from : UInt64
  to : UInt64
  transform : Placement
}

///|
/// The body transfer `feature` is, when it is one.
fn Transfer::read(feature : Feature) -> Transfer? {
  let fields = feature.fields
  guard feature.kind == "body_transfer" &&
    fields.get("bodies") is Some(bodies) &&
    texts(bodies) is Some(bodies) &&
    whole(fields.get("from")) is Some(from) &&
    whole(fields.get("to")) is Some(to) &&
    fields.get("transform") is Some(transform) &&
    Placement::read(transform) is Some(transform) else {
    return None
  }
  Some({ bodies, from, to, transform, })
}

///|
fn Placement::translation(t : @values.Vec3) -> Placement {
  let m = Placement::identity()
  m.columns[3] = [t.x, t.y, t.z, 1.0]
  m
}

///|
/// A turn by `angle` about the line through `origin` along `axis`, then `translate`
/// (`rigid`).
fn Placement::rigid(
  translate : @values.Vec3,
  origin : @values.Vec3,
  axis : @values.Vec3,
  angle : Double,
) -> Placement {
  let k = axis.normalized().unwrap_or(@values.vec3_z)
  let (s, c) = @det.sin_cos(angle)
  let t = 1.0 - c
  let m : Placement = {
    columns: [
      [t * k.x * k.x + c, t * k.x * k.y + s * k.z, t * k.x * k.z - s * k.y, 0.0],
      [t * k.x * k.y - s * k.z, t * k.y * k.y + c, t * k.y * k.z + s * k.x, 0.0],
      [t * k.x * k.z + s * k.y, t * k.y * k.z - s * k.x, t * k.z * k.z + c, 0.0],
      [0.0, 0.0, 0.0, 1.0],
    ],
  }
  let tr = origin - m.vector(origin) + translate
  m.columns[3] = [tr.x, tr.y, tr.z, 1.0]
  m
}

///|
/// The reflection in a plane (`mirror_matrix`).
fn Placement::reflection(plane : @values.Plane) -> Placement {
  let n = plane.normal()
  let d = plane.origin.dot(n)
  let c = [n.x, n.y, n.z]
  let m = Placement::identity()
  for i in 0..<3 {
    for j in 0..<3 {
      m.columns[i][j] = (if i == j { 1.0 } else { 0.0 }) - 2.0 * c[i] * c[j]
    }
    m.columns[3][i] = 2.0 * d * c[i]
  }
  m
}

///|
/// Text that differs for different placements.
fn Placement::key(self : Placement) -> String {
  self.columns.map(column => column.map(bits).join(",")).join(";")
}

///|
/// Text that differs for different numbers.
fn bits(x : Double) -> String {
  x.reinterpret_as_uint64().to_string(radix=16)
}
