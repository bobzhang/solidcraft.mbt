// A design's cloud of scanned points: a reference to model from, drawn as points and never a body.
// Ported from `crates/doc/src/point_cloud.rs`, `point_cloud_complex.rs` and the reading of clouds in
// `crates/io/src/design.rs`.

///|
/// The smallest and largest size of a point on screen, in pixels.
pub const MIN_SIZE : Double = 0.5

///|
pub const MAX_SIZE : Double = 16.0

///|
/// The most filters of a cloud.
pub const MAX_FILTERS : Int32 = 8

///|
/// The most named values of a property.
const MAX_NAMES : Int32 = 256

///|
/// The most segments, or triangles.
const MAX_CELLS : UInt64 = 20000000

///|
/// The properties that every cloud has: the coordinates in the design.
let coordinates : ReadOnlyArray[String] = ["x", "y", "z"]

///|
/// The length units that a file may be in, and the mm of each.
pub let units : ReadOnlyArray[(String, Double)] = [
  ("mm", 1.0),
  ("cm", 10.0),
  ("m", 1000.0),
  ("in", 25.4),
  ("ft", 304.8),
]

///|
/// The unit that a file is taken to be in: an E57 file is always in metres, the others don't say.
pub fn usual_unit(file : String) -> String {
  if ending(file) == "e57" {
    "m"
  } else {
    "mm"
  }
}

///|
/// The axis that a file has up. Many scanning apps write Y.
#derive(Eq, @debug.Debug)
pub(all) enum Up {
  Z
  Y
}

///|
/// A point of a file with this axis up as it stands with Z up.
fn Up::stand(
  self : Up,
  x : Double,
  y : Double,
  z : Double,
) -> (Double, Double, Double) {
  match self {
    Z => (x, y, z)
    Y => (x, -z, y)
  }
}

///|
/// The other way round.
fn Up::lay(
  self : Up,
  x : Double,
  y : Double,
  z : Double,
) -> (Double, Double, Double) {
  match self {
    Z => (x, y, z)
    Y => (x, z, -y)
  }
}

///|
/// How a cloud's points are coloured: with the file's colours, one colour, by height from blue to
/// red, or by a property.
#derive(Eq, @debug.Debug)
pub(all) enum ColorBy {
  File
  Single
  Height
  Property
}

///|
pub fn ColorBy::key(self : ColorBy) -> String {
  match self {
    File => "file"
    Single => "single"
    Height => "height"
    Property => "property"
  }
}

///|
/// What a filter shows: values in a range, its ends included, or whole numbers that have names.
#derive(Eq, @debug.Debug)
pub(all) enum Keep {
  Range(Double, Double)
  Values(Array[Int32])
}

///|
#derive(Eq, @debug.Debug)
pub(all) struct Filter {
  property : String
  keep : Keep
}

///|
/// A colour, each part from 0 to 1.
#derive(Eq, @debug.Debug)
pub(all) struct Color {
  r : Float
  g : Float
  b : Float
}

///|
/// The names of the design's files that hold a cloud's numbers.
#derive(Eq)
priv struct Files {
  points : String
  complex : String?
}

///|
/// The files that a cloud's record names.
fn Files::of(record : Map[String, Json]) -> Files? {
  guard record.get("points_blob") is Some(String(points)) else { return None }
  let complex = match record.get("complex_blob") {
    Some(String(name)) => Some(name)
    _ => None
  }
  Some({ points, complex, })
}

///|
pub struct PointCloud {
  id : UInt64
  name : String
  /// The file it was read from.
  file : String
  /// Where the points are measured from, in the cloud's own placement.
  origin : @values.Vec3
  /// x, y and z of each point from there, in mm.
  points : Array[Float]
  /// Red, green and blue of each, or none.
  colors : Bytes
  /// How many points the file had.
  source_points : UInt64
  /// The file's unit, one of `units`.
  units : String
  up : Up
  /// Where the cloud is in the design.
  transform : @joints.Mat
  /// The size of a point on screen, in pixels.
  point_size : Double
  color_by : ColorBy
  /// The one colour of `Single`.
  color : Color?
  /// What the ramp of colours runs between; by itself when `None`.
  height_range : (Double, Double)?
  visible : Bool
  /// Segments and triangles between the points, and the file's other numbers.
  complex : @meshio.Complex
  /// The property of `Property`.
  color_property : String?
  /// Only what all of them keep is shown.
  filters : Array[Filter]
  /// The file, to read it again; its name alone when it came from a page.
  source : String
  /// The most points it was read with.
  max_points : UInt64?
  priv record : Map[String, Json]
  priv files : Files?
}

///|
/// How many points it has.
pub fn PointCloud::length(self : PointCloud) -> Int32 {
  self.points.length() / 3
}

///|
fn unit_scale(unit : String) -> Double? {
  for u in units {
    if u.0.equal_ignore_ascii_case(unit) {
      return Some(u.1)
    }
  }
  None
}

///|
/// Point `i` in the cloud's own placement.
fn PointCloud::inside(self : PointCloud, i : Int32) -> @values.Vec3 {
  let p = self.points
  @values.vec3(
    self.origin.x + p[i * 3].to_double(),
    self.origin.y + p[i * 3 + 1].to_double(),
    self.origin.z + p[i * 3 + 2].to_double(),
  )
}

///|
/// Point `i` in the design, in mm.
pub fn PointCloud::point(self : PointCloud, i : Int32) -> @values.Vec3 {
  self.transform.point(self.inside(i))
}

///|
/// The points turned from the axis that was up to another. The turns are quarters, so nothing is
/// rounded; the placement stays.
fn PointCloud::turned_up(self : PointCloud, up : Up) -> PointCloud {
  if up == self.up {
    return self
  }
  let turn = (x : Double, y : Double, z : Double) => {
    let (x, y, z) = self.up.lay(x, y, z)
    up.stand(x, y, z)
  }
  let o = turn(self.origin.x, self.origin.y, self.origin.z)
  let points = Array(capacity=self.points.length())
  for i in 0..<self.length() {
    let p = turn(
      self.points[i * 3].to_double(),
      self.points[i * 3 + 1].to_double(),
      self.points[i * 3 + 2].to_double(),
    )
    points.push(Float::from_double(p.0))
    points.push(Float::from_double(p.1))
    points.push(Float::from_double(p.2))
  }
  { ..self, origin: @values.vec3(o.0, o.1, o.2), points, up, files: None, }
}

///|
/// The box around the points in the cloud's own placement.
fn PointCloud::local_bounds(self : PointCloud) -> (@values.Vec3, @values.Vec3)? {
  if self.points.is_empty() {
    return None
  }
  let lo = [@float.infinity, @float.infinity, @float.infinity]
  let hi = lo.map(v => -v)
  for i, v in self.points {
    let k = i % 3
    if v < lo[k] {
      lo[k] = v
    }
    if v > hi[k] {
      hi[k] = v
    }
  }
  let at = (p : Array[Float]) => {
    @values.vec3(
      self.origin.x + p[0].to_double(),
      self.origin.y + p[1].to_double(),
      self.origin.z + p[2].to_double(),
    )
  }
  Some((at(lo), at(hi)))
}

///|
/// A box in the design around the corners of the box around the points.
pub fn PointCloud::bounds(self : PointCloud) -> (@values.Vec3, @values.Vec3)? {
  guard self.local_bounds() is Some((lo, hi)) else { return None }
  let mut a = @values.vec3(@double.infinity, @double.infinity, @double.infinity)
  let mut b = -a
  for i in 0..<8 {
    let p = self.transform.point(
      @values.vec3(
        if (i & 1) == 0 {
          lo.x
        } else {
          hi.x
        },
        if (i & 2) == 0 {
          lo.y
        } else {
          hi.y
        },
        if (i & 4) == 0 {
          lo.z
        } else {
          hi.z
        },
      ),
    )
    a = @values.vec3(least(a.x, p.x), least(a.y, p.y), least(a.z, p.z))
    b = @values.vec3(most(b.x, p.x), most(b.y, p.y), most(b.z, p.z))
  }
  Some((a, b))
}

///|
fn least(a : Double, b : Double) -> Double {
  if b < a {
    b
  } else {
    a
  }
}

///|
fn most(a : Double, b : Double) -> Double {
  if b > a {
    b
  } else {
    a
  }
}

///|
/// The cloud's placement row by row, 12 numbers, as `matrix` takes it.
pub fn PointCloud::matrix(self : PointCloud) -> Array[Double] {
  let columns = self.transform.columns()
  Array::makei(12, i => columns[i % 4][i / 4])
}

///|
/// Whatever is wrong with a cloud that is made or read.
fn PointCloud::check(self : PointCloud) -> Unit raise Refused {
  let bad = (what : String) => refuse("point cloud `\{self.name}`: \{what}")
  let near = (v : Double) => v.abs() <= MAX_COORD
  if self.length() > MAX_POINTS {
    bad("too many points")
  }
  if !self.colors.is_empty() && self.colors.length() != self.points.length() {
    bad("its colours do not match its points")
  }
  if !(near(self.origin.x) && near(self.origin.y) && near(self.origin.z)) {
    bad("its origin is out of range")
  }
  for v in self.points {
    if !near(v.to_double()) {
      bad("a point is out of range")
    }
  }
  if unit_scale(self.units) is None {
    bad("its units are not mm, cm, m, in or ft")
  }
  if !(self.point_size >= MIN_SIZE && self.point_size <= MAX_SIZE) {
    bad("its point size is out of range")
  }
  if self.color is Some(c) && ![c.r, c.g, c.b].all(v => v >= 0.0 && v <= 1.0) {
    bad("its colour is out of range")
  }
  if self.height_range is Some((lo, hi)) && !(lo < hi && near(lo) && near(hi)) {
    bad("its height range is not two heights, lowest first")
  }
  if !self.transform.is_placement() {
    bad("its placement is not a rigid move")
  }
  self.complex.check(self.length()) catch {
    e => refuse(e.to_string())
  }
  if self.filters.length() > MAX_FILTERS || !self.filters.all(f => f.is_right()) {
    bad("its filters are not ranges, lowest first")
  }
  if self.color_by is Property && self.color_property is None {
    bad("it is coloured by a property without naming it")
  }
}

///|
fn Filter::is_right(self : Filter) -> Bool {
  match self.keep {
    Range(lo, hi) => @values.is_finite(lo) && @values.is_finite(hi) && lo <= hi
    Values(list) => list.length() <= MAX_NAMES
  }
}

///|
fn numbers_of(json : Json, n : Int32) -> Array[Double]? {
  guard json is Array(list) && list.length() == n else { return None }
  let out = []
  for v in list {
    guard v is Number(v, ..) else { return None }
    out.push(v)
  }
  Some(out)
}

///|
fn floats(b : BytesView) -> Array[Float] {
  Array::makei(b.length() / 4, i => Float::reinterpret_from_uint(word(b, i * 4)))
}

///|
fn indices(b : BytesView) -> Array[UInt32] {
  Array::makei(b.length() / 4, i => word(b, i * 4))
}

///|
fn[T] damaged(what : String) -> T raise Refused {
  refuse("damaged design: \{what}")
}

///|
/// The points and colours of a design's file.
fn points_in(b : BytesView) -> (Array[Float], Bytes) raise Refused {
  if !b.has_prefix(b"SCPNTS01") {
    damaged("unsupported point cloud blob version")
  }
  guard unsigned(b, 8, 8) is Some(n) && unsigned(b, 16, 8) is Some(colored) else {
    damaged("truncated point cloud blob")
  }
  if n > MAX_POINTS.to_uint64() {
    damaged("point cloud too large")
  }
  if colored > 1 {
    damaged("invalid point cloud blob")
  }
  let n = n.to_int()
  let middle = 24 + n * 12
  if b.length() != middle + n * 3 * colored.to_int() {
    damaged("invalid point cloud blob lengths")
  }
  (floats(b[24:middle]), b[middle:].to_owned())
}

///|
/// What joins a cloud's points, from a design's file; `columns` are those of its record.
fn complex_in(
  b : BytesView,
  record : @meshio.Complex,
) -> @meshio.Complex raise Refused {
  if !b.has_prefix(b"SCCPLX01") {
    damaged("unsupported point cloud complex blob version")
  }
  let mut at = 8
  let next = () => {
    guard unsigned(b, at, 8) is Some(v) else {
      damaged("truncated point cloud complex")
    }
    at += 8
    v
  }
  let segments = next()
  let triangles = next()
  let columns = next()
  if segments > 2 * MAX_CELLS ||
    triangles > 3 * MAX_CELLS ||
    columns != record.columns.length().to_uint64() {
    damaged("invalid point cloud complex")
  }
  let counts = [segments, triangles]
  for _ in 0UL..<columns {
    counts.push(next())
  }
  let mut left = (b.length() - at).to_uint64()
  for n in counts {
    if n > left / 4 {
      damaged("invalid point cloud complex lengths")
    }
    left -= n * 4
  }
  if left != 0 {
    damaged("invalid point cloud complex lengths")
  }
  let take = (n : UInt64) => {
    let from = at
    at += n.to_int() * 4
    b[from:at]
  }
  let segments = indices(take(segments))
  let triangles = indices(take(triangles))
  {
    segments,
    triangles,
    columns: record.columns.mapi((i, c) => {
      ..c,
      values: floats(take(counts[i + 2])),
    }),
    names: record.names,
  }
}

///|
/// The part of a cloud's record that names its properties.
fn complex_record(json : Json?) -> @meshio.Complex raise Refused {
  let none : @meshio.Complex = {
    segments: [],
    triangles: [],
    columns: [],
    names: [],
  }
  let bad = "the properties of a point cloud"
  let fields = match json {
    None | Some(Null) => return none
    Some(Object(fields)) => fields
    Some(_) => damaged(bad)
  }
  let list = (key : String) => {
    match fields.get(key) {
      None | Some(Null) => []
      Some(Array(list)) if list.length() <= MAX_COLUMNS => list
      Some(_) => damaged(bad)
    }
  }
  let columns : Array[@meshio.Column] = list("columns").map(c => {
    guard c is Object(c) && c.get("name") is Some(String(name)) else {
      damaged(bad)
    }
    let on : @meshio.On = match c.get("on") {
      None | Some(String("point")) => Point
      Some(String("segment")) => Segment
      Some(String("triangle")) => Triangle
      _ => damaged(bad)
    }
    { name, on, integer: c.get("integer") is Some(True), values: [], }
  })
  let names : Array[@meshio.Names] = list("names").map(n => {
    guard n is Object(n) &&
      n.get("property") is Some(String(property)) &&
      n.get("values") is Some(Array(values)) &&
      values.length() <= MAX_NAMES else {
      damaged(bad)
    }
    {
      property,
      values: values.map(v => {
        guard v is [Number(value, ..), String(name)] &&
          value.trunc() == value &&
          value.abs() <= 2147483648.0 else {
          damaged(bad)
        }
        (value.to_int(), name)
      }),
    }
  })
  { ..none, columns, names, }
}

///|
/// Read a design's cloud. One of `known` with the same numbers lends them.
fn PointCloud::of(
  design : @design.Design,
  json : Json,
  known : ArrayView[PointCloud],
) -> PointCloud raise Refused {
  guard json is Object(record) else { damaged("a point cloud") }
  let text = (key : String) => {
    match record.get(key) {
      None | Some(Null) => ""
      Some(String(s)) => s
      Some(_) => damaged("`\{key}` of a point cloud")
    }
  }
  let count = (key : String) => {
    match record.get(key) {
      None | Some(Null) => None
      Some(Number(v, ..)) if v >= 0.0 &&
        v <= 9007199254740992.0 &&
        v.trunc() == v => Some(v.to_uint64())
      Some(_) => damaged("`\{key}` of a point cloud")
    }
  }
  guard count("id") is Some(id) else { damaged("a point cloud has no id") }
  let origin = match record.get("origin") {
    Some([Number(x, ..), Number(y, ..), Number(z, ..)]) => @values.vec3(x, y, z)
    _ => damaged("`origin` of a point cloud")
  }
  let transform = match record.get("transform") {
    None | Some(Null) => @joints.Mat::identity()
    Some(Array(columns)) => {
      let columns = columns.filter_map(c => numbers_of(c, 4))
      guard @joints.Mat::from_columns(columns) is Some(m) else {
        damaged("`transform` of a point cloud")
      }
      m
    }
    Some(_) => damaged("`transform` of a point cloud")
  }
  let filters = match record.get("filters") {
    None | Some(Null) => []
    Some(Array(list)) if list.length() <= MAX_FILTERS =>
      list.map(f => {
        match f {
          { "property": String(property), "range": range, .. } if numbers_of(
              range, 2,
            )
            is Some([lo, hi]) => { property, keep: Range(lo, hi), }
          { "property": String(property), "values": Array(values), .. } =>
            {
              property,
              keep: Values(
                values.map(v => {
                  guard v is Number(v, ..) && v.trunc() == v else {
                    damaged("a filter of a point cloud")
                  }
                  v.to_int()
                }),
              ),
            }
          _ => damaged("a filter of a point cloud")
        }
      })
    Some(_) => damaged("`filters` of a point cloud")
  }
  // The numbers of a design from before packages are in its text.
  let own : Map[String, Bytes] = Map([])
  let packed = @design.cloud_packed(json, own) catch {
    e => refuse(@timeline.said(e))
  }
  guard packed is Object(packed) && Files::of(packed) is Some(files) else {
    damaged("a point cloud has no points")
  }
  let bytes = (name : String) => {
    if own.get(name) is Some(b) {
      return b
    }
    let b = design.blob(name) catch { e => refuse(@timeline.said(e)) }
    match b {
      Some(b) => b
      None => damaged("the numbers of a point cloud are missing")
    }
  }
  let lent = known.iter().find_first(c => c.files == Some(files))
  let (points, colors) = match lent {
    Some(c) => (c.points, c.colors)
    None => points_in(bytes(files.points))
  }
  let complex = complex_record(record.get("complex"))
  let complex = match (lent, files.complex) {
    (Some(c), _) if c.complex.columns.length() == complex.columns.length() =>
      {
        ..c.complex,
        columns: complex.columns.mapi((i, own) => {
          ..own,
          values: c.complex.columns[i].values,
        }),
        names: complex.names,
      }
    (_, Some(name)) => complex_in(bytes(name), complex)
    (_, None) => complex
  }
  let cloud = {
    id,
    name: text("name"),
    file: text("file"),
    origin,
    points,
    colors,
    source_points: count("source_points").unwrap_or(0),
    units: if record.get("units") is Some(String(u)) {
      u
    } else {
      "mm"
    },
    up: match record.get("up") {
      None | Some(String("z")) => Z
      Some(String("y")) => Y
      _ => damaged("`up` of a point cloud")
    },
    transform,
    point_size: match record.get("point_size") {
      None => 2.0
      Some(Number(v, ..)) => v
      Some(_) => damaged("`point_size` of a point cloud")
    },
    color_by: match record.get("color_by") {
      None | Some(String("file")) => File
      Some(String("single")) => Single
      Some(String("height")) => Height
      Some(String("property")) => Property
      _ => damaged("`color_by` of a point cloud")
    },
    color: match record.get("color") {
      None | Some(Null) => None
      Some(c) =>
        match numbers_of(c, 3) {
          Some([r, g, b]) =>
            Some({
              r: Float::from_double(r),
              g: Float::from_double(g),
              b: Float::from_double(b),
            })
          _ => damaged("`color` of a point cloud")
        }
    },
    height_range: match record.get("height_range") {
      None | Some(Null) => None
      Some(r) =>
        match numbers_of(r, 2) {
          Some([lo, hi]) => Some((lo, hi))
          _ => damaged("`height_range` of a point cloud")
        }
    },
    visible: !(record.get("visible") is Some(False)),
    complex,
    color_property: match record.get("color_property") {
      Some(String(name)) => Some(name)
      _ => None
    },
    filters,
    source: text("source"),
    max_points: count("max_points"),
    record,
    files: Some(files),
  }
  cloud.check()
  cloud
}

///|
/// The design's point clouds. `known` are clouds read before: those whose numbers are the same are
/// not read again.
pub fn point_clouds(
  design : @design.Design,
  known~ : ArrayView[PointCloud] = [],
) -> Array[PointCloud] raise Refused {
  stored(design).map(json => PointCloud::of(design, json, known))
}

///|
fn stored(design : @design.Design) -> Array[Json] raise Refused {
  design.point_clouds() catch {
    e => refuse(@timeline.said(e))
  }
}

///|
/// The bytes of four-byte words.
fn[T] words_of(list : Array[T], bits : (T) -> UInt32) -> Bytes {
  let out = FixedArray::make(list.length() * 4, b'\x00')
  for i, v in list {
    let v = bits(v)
    out[i * 4] = v.to_byte()
    out[i * 4 + 1] = (v >> 8).to_byte()
    out[i * 4 + 2] = (v >> 16).to_byte()
    out[i * 4 + 3] = (v >> 24).to_byte()
  }
  Bytes::from_array(out)
}

///|
/// A colour's part as it is written: the shortest number in single precision.
fn single(v : Float) -> Json {
  let text = v.to_string()
  Json::number(v.to_double(), repr=text)
}

///|
/// The cloud as the design keeps it: what isn't known here stays as it was. Files that are new go
/// into `files`.
fn PointCloud::record(
  self : PointCloud,
  files : Array[(String, Bytes)],
) -> Map[String, Json] {
  let out = self.record.copy()
  let set = (key : String, value : Json?) => {
    match value {
      Some(v) => out[key] = v
      None => out.remove(key)
    }
  }
  let list = (v : Array[Double]) => Json::array(v.map(v => Json::number(v)))
  let keep = (bytes : Bytes, extension : String) => {
    let name = @design.part_file(bytes, extension)
    files.push((name, bytes))
    name
  }
  let complex = self.complex
  let named = match self.files {
    Some(files) => files
    None => {
      let float = (v : Float) => v.reinterpret_as_uint()
      let points = keep(
        @design.cloud_points(words_of(self.points, float), self.colors),
        "points",
      )
      let numbers = complex.columns.map(c => words_of(c.values, float))
      {
        points,
        complex: @design.cloud_complex(
          words_of(complex.segments, v => v),
          words_of(complex.triangles, v => v),
          numbers.map(n => n[:]),
        ).map(b => keep(b, "complex")),
      }
    }
  }
  out["name"] = Json::string(self.name)
  out["file"] = Json::string(self.file)
  out["origin"] = list([self.origin.x, self.origin.y, self.origin.z])
  out["points"] = ""
  set("colors", if self.colors.is_empty() { None } else { Some("") })
  out["points_blob"] = Json::string(named.points)
  set("complex_blob", named.complex.map(n => Json::string(n)))
  out["source_points"] = Json::number(self.source_points.to_double())
  out["units"] = Json::string(self.units)
  set("up", if self.up is Y { Some("y") } else { None })
  let columns = self.transform.columns()
  set(
    "transform",
    if columns == @joints.Mat::identity().columns() {
      None
    } else {
      Some(Json::array(columns.map(list)))
    },
  )
  out["point_size"] = Json::number(self.point_size)
  set(
    "color_by",
    if self.color_by is File {
      None
    } else {
      Some(Json::string(self.color_by.key()))
    },
  )
  set(
    "color",
    self.color.map(c => Json::array([single(c.r), single(c.g), single(c.b)])),
  )
  set("height_range", self.height_range.map(r => list([r.0, r.1])))
  out["visible"] = Json::boolean(self.visible)
  let shape : Map[String, Json] = Map([])
  if !complex.segments.is_empty() {
    shape["segments"] = ""
  }
  if !complex.triangles.is_empty() {
    shape["triangles"] = ""
  }
  if !complex.columns.is_empty() {
    shape["columns"] = Json::array(
      complex.columns.map(c => {
        let column : Map[String, Json] = Map([("name", Json::string(c.name))])
        match c.on {
          Point => ()
          Segment => column["on"] = "segment"
          Triangle => column["on"] = "triangle"
        }
        column["integer"] = Json::boolean(c.integer)
        column["values"] = ""
        Json::object(column)
      }),
    )
  }
  if !complex.names.is_empty() {
    shape["names"] = Json::array(
      complex.names.map(n => {
        "property": n.property,
        "values": Json::array(
          n.values.map(v => {
            Json::array([Json::number(v.0.to_double()), Json::string(v.1)])
          }),
        ),
      }),
    )
  }
  set(
    "complex",
    if shape.is_empty() {
      None
    } else {
      Some(Json::object(shape))
    },
  )
  set("color_property", self.color_property.map(n => Json::string(n)))
  set(
    "filters",
    if self.filters.is_empty() {
      None
    } else {
      Some(
        Json::array(
          self.filters.map(f => {
            match f.keep {
              Range(lo, hi) =>
                { "property": f.property, "range": list([lo, hi]) }
              Values(v) =>
                {
                  "property": f.property,
                  "values": list(v.map(v => v.to_double())),
                }
            }
          }),
        ),
      )
    },
  )
  set(
    "source",
    if self.source == "" {
      None
    } else {
      Some(Json::string(self.source))
    },
  )
  set("max_points", self.max_points.map(n => Json::number(n.to_double())))
  out
}
