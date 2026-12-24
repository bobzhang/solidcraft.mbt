// `affine.rs`: affine maps as the row-vector 4×4 matrix `m[row][col]`. A point `p`
// maps to `[p.x p.y p.z 1] · m`. Rows 0..3 are the images of the X, Y and Z axes;
// row 3 is the translation. The functions of a map are `Matrix`'s methods
// (`affine::concat(&a, &b)` is `a.concat(b)`); the rest keep their names.

///|
/// One row of four numbers, `row[0]`…`row[3]` or `row.x`…`row.w`.
#derive(Eq, Debug)
pub(all) struct Row4 {
  x : Double
  y : Double
  z : Double
  w : Double
}

///|
pub fn row4(x : Double, y : Double, z : Double, w : Double) -> Row4 {
  { x, y, z, w, }
}

///|
/// The number in column `col`, 0 to 3; any other aborts, as an array would.
#alias("_[_]")
pub fn Row4::at(self : Row4, col : Int32) -> Double {
  match col {
    0 => self.x
    1 => self.y
    2 => self.z
    3 => self.w
    _ => abort("column \{col} of a row of 4")
  }
}

///|
/// The first three numbers.
pub fn Row4::xyz(self : Row4) -> @values.Vec3 {
  { x: self.x, y: self.y, z: self.z, }
}

///|
fn Row4::is_finite(self : Row4) -> Bool {
  self.x.is_finite() &&
  self.y.is_finite() &&
  self.z.is_finite() &&
  self.w.is_finite()
}

///|
pub impl ToJson for Row4 with fn to_json(self) {
  [self.x, self.y, self.z, self.w]
}

///|
pub impl @json.FromJson for Row4 with fn from_json(json, path) {
  match json {
    [Number(x, ..), Number(y, ..), Number(z, ..), Number(w, ..)] =>
      { x, y, z, w, }
    _ => raise @json.JsonDecodeError((path, "expected four numbers"))
  }
}

///|
/// An affine map, `m[row][col]`, in the row-vector convention above: a value, its
/// rows the images of the axes and the translation. Saved as an array of rows.
#derive(Eq, Debug)
pub(all) struct Matrix {
  /// The image of the X axis (row 0).
  x : Row4
  /// The image of the Y axis (row 1).
  y : Row4
  /// The image of the Z axis (row 2).
  z : Row4
  /// The translation (row 3).
  t : Row4
}

///|
/// Row `row`, 0 to 3; any other aborts, as an array would.
#alias("_[_]")
pub fn Matrix::at(self : Matrix, row : Int32) -> Row4 {
  match row {
    0 => self.x
    1 => self.y
    2 => self.z
    3 => self.t
    _ => abort("row \{row} of a matrix of 4")
  }
}

///|
pub impl ToJson for Matrix with fn to_json(self) {
  [self.x, self.y, self.z, self.t]
}

///|
pub impl @json.FromJson for Matrix with fn from_json(json, path) {
  match json {
    [x, y, z, t] =>
      {
        x: @json.FromJson::from_json(x, path.add_index(0)),
        y: @json.FromJson::from_json(y, path.add_index(1)),
        z: @json.FromJson::from_json(z, path.add_index(2)),
        t: @json.FromJson::from_json(t, path.add_index(3)),
      }
    _ => raise @json.JsonDecodeError((path, "expected four rows"))
  }
}

///|
/// The map with the given images of the axes and translation, its last column
/// `0, 0, 0, 1`.
pub fn Matrix::of_axes(
  x : @values.Vec3,
  y : @values.Vec3,
  z : @values.Vec3,
  t : @values.Vec3,
) -> Matrix {
  {
    x: row4(x.x, x.y, x.z, 0.0),
    y: row4(y.x, y.y, y.z, 0.0),
    z: row4(z.x, z.y, z.z, 0.0),
    t: row4(t.x, t.y, t.z, 1.0),
  }
}

///|
/// The identity map.
pub let matrix_identity : Matrix = {
  x: { x: 1.0, y: 0.0, z: 0.0, w: 0.0, },
  y: { x: 0.0, y: 1.0, z: 0.0, w: 0.0, },
  z: { x: 0.0, y: 0.0, z: 1.0, w: 0.0, },
  t: { x: 0.0, y: 0.0, z: 0.0, w: 1.0, },
}

///|
fn Matrix::is_finite(self : Matrix) -> Bool {
  self.x.is_finite() &&
  self.y.is_finite() &&
  self.z.is_finite() &&
  self.t.is_finite()
}

///|
/// Signed volume scale of the linear part (translation ignored); a reflection
/// reverses its sign.
pub fn Matrix::linear_determinant(self : Matrix) -> Double {
  triple_product(self.x.xyz(), self.y.xyz(), self.z.xyz())
}

///|
/// A pure translation by `d`, whatever its numbers.
pub fn Matrix::translation_of(d : @values.Vec3) -> Matrix {
  { ..matrix_identity, t: row4(d.x, d.y, d.z, 1.0), }
}

///|
/// The translation by `by`; refused for a displacement that is not finite.
pub fn Matrix::translation(by : @values.Vec3) -> Matrix raise Refused {
  if !by.is_finite() {
    raise Refused
  }
  Matrix::translation_of(by)
}

///|
/// The translation that brings `from` to `to`; refused for a displacement
/// (`to - from`) that is not finite.
pub fn Matrix::translation_between(
  from : @values.Vec3,
  to : @values.Vec3,
) -> Matrix raise Refused {
  Matrix::translation(to - from)
}

///|
/// `point` carried by the displacement `by` in the same frame.
pub fn translated_point(
  point : @values.Vec3,
  by : @values.Vec3,
) -> @values.Vec3 {
  point + by
}

///|
/// `a · b`: apply `a`, then `b`. Each entry sums
/// `0.0 + a[i][0] b[0][j] + … + a[i][3] b[3][j]` in that order.
pub fn Matrix::concat(self : Matrix, b : Matrix) -> Matrix {
  let row = (r : Row4) => {
    row4(
      0.0 + r.x * b.x.x + r.y * b.y.x + r.z * b.z.x + r.w * b.t.x,
      0.0 + r.x * b.x.y + r.y * b.y.y + r.z * b.z.y + r.w * b.t.y,
      0.0 + r.x * b.x.z + r.y * b.y.z + r.z * b.z.z + r.w * b.t.z,
      0.0 + r.x * b.x.w + r.y * b.y.w + r.z * b.z.w + r.w * b.t.w,
    )
  }
  { x: row(self.x), y: row(self.y), z: row(self.z), t: row(self.t), }
}

///|
/// Apply this map, then `second`, as one map; refused when either map, or the map
/// they make, has a number that is not finite.
pub fn Matrix::then(self : Matrix, second : Matrix) -> Matrix raise Refused {
  if !self.is_finite() || !second.is_finite() {
    raise Refused
  }
  let both = self.concat(second)
  if !both.is_finite() {
    raise Refused
  }
  both
}

///|
/// Place both frames relative to the first translation and bound the distance
/// lost to rounding the second translation. Refused when either frame is
/// non-affine or the result has no finite bound.
pub fn Matrix::recenter_pair(
  a : Matrix,
  b : Matrix,
) -> ((Matrix, Matrix), Double) raise Refused {
  let affine_column = (m : Matrix) => {
    m.x.w == 0.0 && m.y.w == 0.0 && m.z.w == 0.0 && m.t.w == 1.0
  }
  if !affine_column(a) || !affine_column(b) {
    raise Refused
  }
  let from = a.t.xyz()
  let recentred = Matrix::translation_between(from, @values.vec3_zero)
  let a_local = a.then(recentred)
  let b_local = b.then(recentred)
  let coordinate_error = (first : Double, second : Double, rounded : Double) => {
    if first == second || first == 0.0 || second == 0.0 {
      0.0
    } else {
      let exact = Interval::point(second).sub(Interval::point(first))
      round_up((rounded - exact.lo).fmax(exact.hi - rounded))
    }
  }
  let error = norm3_upper({
    x: coordinate_error(from.x, b.t.x, b_local.t.x),
    y: coordinate_error(from.y, b.t.y, b_local.t.y),
    z: coordinate_error(from.z, b.t.z, b_local.t.z),
  })
  if !error.is_finite() {
    raise Refused
  }
  ((a_local, b_local), error)
}

///|
/// `p` under this map: `t + x a + y b + z c` per coordinate, summed in that order
/// (`a`, `b`, `c` the axes' images, `t` the translation).
pub fn Matrix::apply_point(self : Matrix, p : @values.Vec3) -> @values.Vec3 {
  let { x, y, z, t, } = self
  {
    x: t.x + p.x * x.x + p.y * y.x + p.z * z.x,
    y: t.y + p.x * x.y + p.y * y.y + p.z * z.y,
    z: t.z + p.x * x.z + p.y * y.z + p.z * z.z,
  }
}

///|
/// How far `point` lies along `direction` from `origin`: `vector_distance_along`
/// with its arguments in another order.
pub fn affine_distance_along(
  origin : @values.Vec3,
  direction : @values.Vec3,
  point : @values.Vec3,
) -> Double {
  vector_distance_along(point, origin, direction)
}

///|
/// A chord of the line through `on` along `axis` that spans the projection of the
/// box onto that line, with its midpoint nearest the box's centre:
/// `(start, middle, end)`.
pub fn line_covering_box(
  on : @values.Vec3,
  axis : @values.Vec3,
  low : @values.Vec3,
  high : @values.Vec3,
) -> (@values.Vec3, @values.Vec3, @values.Vec3)? {
  guard directed_unit(axis) is Some(axis) else { return None }
  let size = high - low
  let reach = vector_length(size)
  let center = low + size.scale(0.5)
  let middle = on + axis.scale(affine_distance_along(on, axis, center))
  let offset = axis.scale(reach)
  let start = middle - offset
  let end = middle + offset
  if reach > 0.0 && start.is_finite() && end.is_finite() && start != end {
    Some((start, middle, end))
  } else {
    None
  }
}

///|
/// Whether `to` places a body as this map does but for a turn about the line
/// through `on` along `dir` (any length), both in the body's own frame: two points
/// of that line `reach` apart stay within `tol` of where this map put them, and a
/// point `reach` off it stays as far from each of them, within `tol`. A body that
/// is a whole solid of revolution about that line fills the same space under both.
/// `false` for a `dir` of no length or a number that is not finite.
pub fn Matrix::turned_about_axis(
  self : Matrix,
  to : Matrix,
  on : @values.Vec3,
  dir : @values.Vec3,
  reach : Double,
  tol : Double,
) -> Bool {
  let (along, side, _) = unit_ortho_vectors(dir, None) catch {
    _ => return false
  }
  let apart = (a : @values.Vec3, b : @values.Vec3) => vector_length(a - b)
  let p = on
  let q = on + along.scale(reach)
  let off = on + side.scale(reach)
  let pf = self.apply_point(p)
  let qf = self.apply_point(q)
  let off_from = self.apply_point(off)
  let off_to = to.apply_point(off)
  apart(pf, to.apply_point(p)) <= tol &&
  apart(qf, to.apply_point(q)) <= tol &&
  (apart(off_from, pf) - apart(off_to, pf)).abs() <= tol &&
  (apart(off_from, qf) - apart(off_to, qf)).abs() <= tol
}

///|
/// The unit direction of `axis`, with its sense, however long or short it is;
/// `None` for a zero or non-finite axis.
pub fn directed_unit(axis : @values.Vec3) -> @values.Vec3? {
  match vector_length_and_unit(axis) {
    Some((_, u)) => Some(u)
    None => None
  }
}

///|
/// The cosine of the angle between directions `a` and `b`
/// (`vector_direction_cosine`), each longer than 1e-9.
pub fn direction_cosine(a : @values.Vec3, b : @values.Vec3) -> Double? {
  vector_direction_cosine(a, b, 1.0e-9)
}

///|
/// Lines within this angle (radians) of each other, either way along, are one
/// direction: a hundredth of a degree. An app comparing edges that run parallel
/// passes it to `directions_parallel`.
pub let parallel_angle : Double = 0.01 * PI / 180.0

///|
/// Whether the directions `a` and `b` run parallel, either way along, within
/// `angle` radians. A direction of no length, or one with numbers that are not
/// finite, is parallel to nothing.
pub fn directions_parallel(
  a : @values.Vec3,
  b : @values.Vec3,
  angle : Double,
) -> Bool {
  direction_cosine(a, b) is Some(c) && c.abs() >= @det.cos(angle)
}

///|
/// The map with axes' images `x`, `y`, `z` that keeps `fixed` where it is.
pub fn Matrix::about(
  fixed : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
  z : @values.Vec3,
) -> Matrix {
  let image = x.scale(fixed.x) + y.scale(fixed.y) + z.scale(fixed.z)
  Matrix::of_axes(x, y, z, fixed - image)
}

///|
/// Why `Matrix::rotation` refuses a turn.
#derive(Eq, Debug)
pub(all) suberror TurnRefused {
  /// The point, the axis or the angle has a number that is not finite.
  NotFinite
  /// The axis's squared length is below `EFF_ZERO_SQ`.
  NoAxis
}

///|
/// The turn by `angle` radians, right-handed about `axis` (any length, made unit
/// here), about the line through `point` along it: Rodrigues' formula,
/// `R = c I + s [k]x + (1 - c) k kᵀ` with `k` the unit axis, transposed for the
/// row-vector convention.
pub fn Matrix::rotation(
  point : @values.Vec3,
  axis : @values.Vec3,
  angle : Double,
) -> Matrix raise TurnRefused {
  if !(point.is_finite() && axis.is_finite() && angle.is_finite()) {
    raise NotFinite
  }
  guard vector_unit(axis) is Some({ x, y, z, }) else { raise NoAxis }
  let (s, c) = @det.sin_cos(angle)
  let v = 1.0 - c
  Matrix::about(
    point,
    { x: c + x * x * v, y: x * y * v + z * s, z: x * z * v - y * s, },
    { x: x * y * v - z * s, y: c + y * y * v, z: y * z * v + x * s, },
    { x: x * z * v + y * s, y: y * z * v - x * s, z: c + z * z * v, },
  )
}

///|
/// What `frame_axes` refuses: taking the unit `v`'s part along the unit `d` out
/// leaves a remainder of length `sin` of the angle between them, but for rounding;
/// a remainder this short is `v` along `d`. (`16 * f64::EPSILON`.)
pub const FRAME_LEAN : Double = 3.552713678800501e-15

///|
/// The plane's x and y axes for the direction `d` square to it and `v` in it: `y`
/// is `v` made square to `d`, `x = y × d`, then `d × x`, all unit. `None` for
/// numbers that are not finite, a direction of no length, or `v` along `d`.
pub fn frame_axes(
  d : @values.Vec3,
  v : @values.Vec3,
) -> (@values.Vec3, @values.Vec3)? {
  // `directed_unit` refuses numbers that are not finite.
  guard directed_unit(d) is Some(d) && directed_unit(v) is Some(v) else {
    return None
  }
  guard vector_length_and_unit(v - d.scale(vector_dot(v, d)))
    is Some((square, y)) else {
    return None
  }
  if square <= FRAME_LEAN {
    return None
  }
  guard directed_unit(vector_cross(y, d)) is Some(x) else { return None }
  Some((x, vector_cross(d, x)))
}

///|
/// The corners of a parallelogram on a plane (a picture pinned to points of a
/// sketch): its bottom edge from `bl` to `br`; its top-left corner `top_left` when
/// it may stretch, else `aspect` (height over width) times the bottom edge's length
/// from `bl`, square to the edge and on its left looking down the unit `normal`.
/// Bottom-left, bottom-right, top-right, top-left; `None` when they give no area
/// (an edge not finite or under a nanometre, or the edges within a microradian of
/// one line).
pub fn rect_of_aspect(
  bl : @values.Vec3,
  br : @values.Vec3,
  top_left : @values.Vec3?,
  normal : @values.Vec3,
  aspect : Double,
) -> (@values.Vec3, @values.Vec3, @values.Vec3, @values.Vec3)? {
  let along = br - bl
  let up = match top_left {
    Some(tl) => tl - bl
    None => vector_cross(normal, along).scale(aspect)
  }
  let width = vector_length(along)
  let height = vector_length(up)
  if width > 1.0e-9 &&
    height > 1.0e-9 &&
    width.is_finite() &&
    height.is_finite() &&
    vector_length(vector_cross(along, up)) > 1.0e-6 * width * height {
    Some((bl, br, br + up, bl + up))
  } else {
    None
  }
}

///|
/// How a rectangle `aspect` times as high as wide fits a frame pinned at `bl`,
/// `br` and `tl`: its width, and whether `tl` lies off the rectangle's own top-left
/// corner by more than a millionth of (1 + its larger side). `None` when the frame
/// gives no area (`rect_of_aspect`).
pub fn fit_aspect(
  bl : @values.Vec3,
  br : @values.Vec3,
  tl : @values.Vec3,
  aspect : Double,
) -> (Double, Bool)? {
  let along = br - bl
  let up = tl - bl
  guard vector_unit(vector_cross(along, up)) is Some(normal) &&
    rect_of_aspect(bl, br, Some(tl), normal, aspect) is Some(_) else {
    return None
  }
  let width = vector_length(along)
  let height = width * aspect
  let own = bl + vector_cross(normal, along).scale(aspect)
  let stretched = vector_length(tl - own) > 1.0e-6 * (1.0 + width.fmax(height))
  Some((width, stretched))
}

///|
/// A quad lifted off its own plane on both sides (a decal drawn just off its
/// face), as `offset_quad` gives it. (A tuple in the original.)
#derive(Eq, Debug)
pub(all) struct OffsetQuad {
  /// The quad's unit normal.
  normal : @values.Vec3
  /// Its corners moved along the normal.
  above : (@values.Vec3, @values.Vec3, @values.Vec3, @values.Vec3)
  /// Its corners moved against the normal.
  below : (@values.Vec3, @values.Vec3, @values.Vec3, @values.Vec3)
}

///|
/// The quad `corners` (bottom-left, bottom-right, top-right, top-left) lifted
/// `lift` off its plane on both sides, its unit normal the bottom edge × the left
/// edge; `None` for numbers that are not finite or edges that give no normal.
pub fn offset_quad(
  corners : (@values.Vec3, @values.Vec3, @values.Vec3, @values.Vec3),
  lift : Double,
) -> OffsetQuad? {
  let (bl, br, tr, tl) = corners
  if !(bl.is_finite() &&
    br.is_finite() &&
    tr.is_finite() &&
    tl.is_finite() &&
    lift.is_finite()) {
    return None
  }
  guard vector_unit(vector_cross(br - bl, tl - bl)) is Some(normal) else {
    return None
  }
  let off = normal.scale(lift)
  Some({
    normal,
    above: (bl + off, br + off, tr + off, tl + off),
    below: (bl - off, br - off, tr - off, tl - off),
  })
}

///|
/// `corner + s u + t v`: a point of the parallelogram on `u` and `v` at texture
/// coordinates.
pub fn parallelogram_point(
  corner : @values.Vec3,
  u : @values.Vec3,
  v : @values.Vec3,
  s : Double,
  t : Double,
) -> @values.Vec3 {
  corner + u.scale(s) + v.scale(t)
}

///|
/// The sine of the angle to a plane's normal below which `plane_onto_line` takes a
/// line as square to the plane.
pub const PLANE_ONTO_LINE_SQUARE_SIN : Double = 1.0e-6

///|
/// The plane through `origin` with unit square axes `x`, `y`, brought onto the line
/// through `at` along the unit `dir`: tilted by the least turn that makes it
/// parallel to the line, then moved along its normal to hold it. The new origin and
/// axes; `None` for numbers that are not finite or a line within
/// `PLANE_ONTO_LINE_SQUARE_SIN` of the normal.
pub fn plane_onto_line(
  origin : @values.Vec3,
  x : @values.Vec3,
  y : @values.Vec3,
  at : @values.Vec3,
  dir : @values.Vec3,
) -> (@values.Vec3, @values.Vec3, @values.Vec3)? {
  if !(origin.is_finite() &&
    x.is_finite() &&
    y.is_finite() &&
    at.is_finite() &&
    dir.is_finite()) {
    return None
  }
  let n = vector_cross(x, y)
  let along = n - dir.scale(vector_dot(dir, n))
  if vector_length(along) <= PLANE_ONTO_LINE_SQUARE_SIN {
    return None
  }
  guard vector_unit(along) is Some(to) else { return None }
  let k = vector_cross(n, to)
  let sin = vector_length(k)
  let cos = vector_dot(n, to)
  let (x, y) = match vector_unit(k) {
    Some(k) if sin > 1.0e-12 => {
      let tilt = (v : @values.Vec3) => {
        v.scale(cos) +
        vector_cross(k, v).scale(sin) +
        k.scale(vector_dot(k, v) * (1.0 - cos))
      }
      (tilt(x), tilt(y))
    }
    _ => (x, y)
  }
  Some((origin - to.scale(vector_dot(to, origin - at)), x, y))
}

///|
/// `direction` with the sense that makes its largest coordinate (the first within a
/// billionth of the largest) positive: one sign for an axis however it was drawn.
pub fn canonical_axis_direction(direction : @values.Vec3) -> @values.Vec3 {
  let { x, y, z, } = direction
  let largest = 0.0.fmax(x.abs()).fmax(y.abs()).fmax(z.abs())
  let least = largest * (1.0 - 1.0e-9)
  let leading = if x.abs() >= least {
    x
  } else if y.abs() >= least {
    y
  } else if z.abs() >= least {
    z
  } else {
    0.0
  }
  if leading < 0.0 {
    -direction
  } else {
    direction
  }
}

///|
/// `direction` made unit and given its canonical sense
/// (`canonical_axis_direction`); `None` for a length not above `min_length` or not
/// finite.
pub fn unit_axis_direction(
  direction : @values.Vec3,
  min_length : Double,
) -> @values.Vec3? {
  let length = vector_length(direction)
  if length > min_length && length.is_finite() {
    Some(canonical_axis_direction(direction.over(length)))
  } else {
    None
  }
}

///|
/// A plane's axes `x` and `y` with the coordinates smaller than `noise` dropped,
/// each unit again: a flat face's plane tilted only by rounding made exactly square
/// to the world axes it lies along. `None` for axes not finite, of no length or
/// parallel once cleaned, or a bad `noise`.
pub fn axis_squared_axes(
  x : @values.Vec3,
  y : @values.Vec3,
  noise : Double,
) -> (@values.Vec3, @values.Vec3)? {
  if !(x.is_finite() && y.is_finite() && noise.is_finite() && noise >= 0.0) {
    return None
  }
  let clean = (v : @values.Vec3) => {
    let c = (a : Double) => if a.abs() < noise { 0.0 } else { a }
    vector_unit({ x: c(v.x), y: c(v.y), z: c(v.z), })
  }
  guard clean(x) is Some(x) &&
    clean(y) is Some(y) &&
    vector_unit(vector_cross(x, y)) is Some(_) else {
    return None
  }
  Some((x, y))
}

///|
/// The point the plane similarity
/// `q -> (c·q.x - s·q.y, s·q.x + c·q.y) + shift` takes to `p`: moved back, turned
/// back and scaled back. `c` and `s` are the cosine and sine of its turn, each times
/// its scale, so `c² + s²` is the scale squared. Not finite when that is 0 or a
/// number is not finite.
pub fn similarity_preimage(
  c : Double,
  s : Double,
  shift : @values.Vec2,
  p : @values.Vec2,
) -> @values.Vec2 {
  let x = p.x - shift.x
  let y = p.y - shift.y
  let inverse_scale2 = 1.0 / (c * c + s * s)
  { x: (c * x + s * y) * inverse_scale2, y: (c * y - s * x) * inverse_scale2, }
}

///|
/// A quaternion `[w, x, y, z]`.
priv struct Quat {
  w : Double
  x : Double
  y : Double
  z : Double
}

///|
/// A unit quaternion of the turn whose matrix has the first three rows (the images
/// of the axes) as an orthonormal right-handed basis.
fn turn_of(m : Matrix) -> Quat {
  let { x: c0, y: c1, z: c2, .. } = m
  let tr = c0.x + c1.y + c2.z
  let q : Quat = if tr > 0.0 {
    let s = @det.sqrt(tr + 1.0) * 2.0
    {
      w: 0.25 * s,
      x: (c1.z - c2.y) / s,
      y: (c2.x - c0.z) / s,
      z: (c0.y - c1.x) / s,
    }
  } else if c0.x > c1.y && c0.x > c2.z {
    let s = @det.sqrt(1.0 + c0.x - c1.y - c2.z) * 2.0
    {
      w: (c1.z - c2.y) / s,
      x: 0.25 * s,
      y: (c1.x + c0.y) / s,
      z: (c2.x + c0.z) / s,
    }
  } else if c1.y > c2.z {
    let s = @det.sqrt(1.0 + c1.y - c0.x - c2.z) * 2.0
    {
      w: (c2.x - c0.z) / s,
      x: (c1.x + c0.y) / s,
      y: 0.25 * s,
      z: (c2.y + c1.z) / s,
    }
  } else {
    let s = @det.sqrt(1.0 + c2.z - c0.x - c1.y) * 2.0
    {
      w: (c0.y - c1.x) / s,
      x: (c2.x + c0.z) / s,
      y: (c2.y + c1.z) / s,
      z: 0.25 * s,
    }
  }
  q.unit()
}

///|
fn Quat::unit(self : Quat) -> Quat {
  let l = @det.sqrt(self.dot(self))
  if l > 0.0 {
    { w: self.w / l, x: self.x / l, y: self.y / l, z: self.z / l, }
  } else {
    { w: 1.0, x: 0.0, y: 0.0, z: 0.0, }
  }
}

///|
fn Quat::dot(self : Quat, b : Quat) -> Double {
  self.w * b.w + self.x * b.x + self.y * b.y + self.z * b.z
}

///|
/// Shortest-arc spherical interpolation of unit quaternions.
fn Quat::slerp(self : Quat, b : Quat, t : Double) -> Quat {
  let d = self.dot(b)
  let (d, b) : (Double, Quat) = if d < 0.0 {
    (-d, { w: -b.w, x: -b.x, y: -b.y, z: -b.z, })
  } else {
    (d, b)
  }
  fn mix(ka : Double, kb : Double) -> Quat {
    {
      w: self.w * ka + b.w * kb,
      x: self.x * ka + b.x * kb,
      y: self.y * ka + b.y * kb,
      z: self.z * ka + b.z * kb,
    }
  }

  if d > 0.9995 {
    return mix(1.0 - t, t).unit()
  }
  let th = @det.acos(d.clamp(min=-1.0, max=1.0))
  let s = @det.sin(th)
  mix(@det.sin((1.0 - t) * th) / s, @det.sin(t * th) / s).unit()
}

///|
/// The images of the X, Y and Z axes under the turn of a unit quaternion.
fn Quat::axes(self : Quat) -> (@values.Vec3, @values.Vec3, @values.Vec3) {
  let { w, x, y, z, } = self
  (
    {
      x: 1.0 - 2.0 * (y * y + z * z),
      y: 2.0 * (x * y + w * z),
      z: 2.0 * (x * z - w * y),
    },
    {
      x: 2.0 * (x * y - w * z),
      y: 1.0 - 2.0 * (x * x + z * z),
      z: 2.0 * (y * z + w * x),
    },
    {
      x: 2.0 * (x * z + w * y),
      y: 2.0 * (y * z - w * x),
      z: 1.0 - 2.0 * (x * x + y * y),
    },
  )
}

///|
/// The part of the way from this rigid map to the rigid map `to` that an eased move
/// shows at `t` (0 to 1 of its time), eased out (`1 - (1 - t)^3`): the turn by the
/// shortest arc, and `centre` (the moved bodies' middle) along a straight line. At
/// `t >= 1`, `to` itself; before 0, this map.
pub fn Matrix::eased_pose(
  self : Matrix,
  to : Matrix,
  centre : @values.Vec3,
  t : Double,
) -> Matrix {
  if t >= 1.0 {
    return to
  }
  let u = 1.0 - t.fmax(0.0)
  let e = 1.0 - u * u * u
  let (c0, c1, c2) = turn_of(self).slerp(turn_of(to), e).axes()
  let a = self.apply_point(centre)
  let b = to.apply_point(centre)
  let at = a + (b - a).scale(e)
  let turned = c0.scale(centre.x) + c1.scale(centre.y) + c2.scale(centre.z)
  Matrix::of_axes(c0, c1, c2, at - turned)
}

///|
/// Whether the axis-aligned bounding box `min..=max` straddles or touches the plane
/// through `origin` with normal `normal` (within `tol` along `normal`).
pub fn aabb_straddles_plane(
  min : @values.Vec3,
  max : @values.Vec3,
  origin : @values.Vec3,
  normal : @values.Vec3,
  tol : Double,
) -> Bool {
  let mut lo_d = @double.infinity
  let mut hi_d = @double.neg_infinity
  for x in [min.x, max.x] {
    for y in [min.y, max.y] {
      for z in [min.z, max.z] {
        let d = vector_dot({ x, y, z, } - origin, normal)
        lo_d = lo_d.fmin(d)
        hi_d = hi_d.fmax(d)
      }
    }
  }
  lo_d <= tol && hi_d >= -tol
}

///|
/// Proper rigid-body 3×4 transform (its three rows, `[R | t]` for `solid.move`) that
/// translates the center of `min..=max` to `[0, 0, 0]` and permutes and signs axes so
/// extents satisfy `Lx >= Ly >= Lz` with `det(R) = +1` (never a reflection). When
/// `flip_z`, an additional 180° rotation about the new X axis (`Y -> -Y`, `Z -> -Z`).
pub fn canonical_pose_matrix(
  min : @values.Vec3,
  max : @values.Vec3,
  flip_z : Bool,
) -> (Row4, Row4, Row4) {
  let ext = max - min
  let center = (min + max).scale(0.5)
  let axes = [
    (0, ext.x, @values.vec3_x),
    (1, ext.y, @values.vec3_y),
    (2, ext.z, @values.vec3_z),
  ]
  axes.sort_by((a, b) => {
    let by_extent = total_cmp(b.1, a.1)
    if by_extent == 0 {
      a.0.compare(b.0)
    } else {
      by_extent
    }
  })
  let r0 = axes[0].2
  let mut r1 = axes[1].2
  let mut r2 = axes[2].2
  if triple_product(r0, r1, r2) < 0.0 {
    r2 = r2.scale(-1.0)
  }
  if flip_z {
    r1 = r1.scale(-1.0)
    r2 = r2.scale(-1.0)
  }
  let row = (r : @values.Vec3) => row4(r.x, r.y, r.z, -vector_dot(r, center))
  (row(r0), row(r1), row(r2))
}
