// Version one of a body's metadata: solidcore/crates/solidcore-record/src/brep/envelope.rs.
// Its planes, segments and regions are those of `values`; the file's own names for their
// fields are here only.

///|
/// The metadata's version, written and read.
pub const METADATA_VERSION : UInt32 = 1

///|
/// What a body carries beside its record.
#derive(Eq, @debug.Debug)
pub(all) struct Metadata {
  version : UInt32
  color : (Float, Float, Float)?
  paint : Paint?
  boundaries : Array[Array[@values.Vec3]]?
  /// Where each face came from, one entry a face.
  face_sources : Array[FaceSource?]?
  history : History?
  preserve_boundaries : Bool
}

///|
/// Where a face came from.
#derive(Eq, @debug.Debug)
pub(all) enum FaceSource {
  ExtrusionSide(
    segment~ : @values.Seg2,
    plane~ : @values.Plane?,
    coalesced~ : Bool,
  )
  CertifiedExtrusionSide(
    producer~ : UInt64,
    sketch~ : UInt64,
    curve~ : String,
    plane~ : @values.Plane?,
  )
  ExtrusionCap(high~ : Bool, region~ : @values.Region2, plane~ : @values.Plane)
  CertifiedExtrusionCap(
    producer~ : UInt64,
    sketch~ : UInt64,
    high~ : Bool,
    outer~ : Array[String],
    holes~ : Array[Array[String]],
    plane~ : @values.Plane,
  )
  CylinderCap(producer~ : UInt64, high~ : Bool, plane~ : @values.Plane)
  BoxFace(
    producer~ : UInt64?,
    axis~ : Byte,
    high~ : Bool,
    plane~ : @values.Plane,
  )
  PlanarShell(
    producer~ : UInt64?,
    source~ : FaceSource,
    inner~ : Bool,
    plane~ : @values.Plane,
  )
  Imported(
    item~ : UInt64,
    face~ : UInt64,
    payload_sha256~ : String?,
    producer~ : UInt64?,
  )
}

///|
#derive(Eq, @debug.Debug)
pub(all) struct Paint {
  opacity : Float
  faces : Array[FacePaint]
}

///|
#derive(Eq, @debug.Debug)
pub(all) struct FacePaint {
  face : Int32
  color : (Float, Float, Float)
  opacity : Float
}

///|
/// Which faces and edges of an operation's operands each face and edge came from.
#derive(Eq, @debug.Debug)
pub(all) struct History {
  /// How many operands the operation had.
  operands : Int32
  /// One a face.
  faces : Array[FaceHistory]
  /// One an edge.
  edges : Array[EdgeHistory]
}

///|
#derive(Eq, @debug.Debug)
pub(all) struct FaceHistory {
  origins : Array[FaceOrigin]
  change : Change
}

///|
#derive(Eq, @debug.Debug)
pub(all) struct EdgeHistory {
  /// The faces the edge bounds.
  faces : Array[Int32]
  origins : Array[EdgeOrigin]
}

///|
#derive(Eq, @debug.Debug)
pub(all) enum FaceOrigin {
  Face(operand~ : Int32, face~ : Int32)
  Profile(segment~ : Int32)
  Cap(end~ : Bool)
  Edge(operand~ : Int32, edge~ : Int32)
  Offset(operand~ : Int32, face~ : Int32)
}

///|
#derive(Eq, @debug.Debug)
pub(all) enum EdgeOrigin {
  Edge(operand~ : Int32, edge~ : Int32)
  Meeting(sides~ : (Array[FaceOrigin], Array[FaceOrigin]))
}

///|
#derive(Eq, @debug.Debug)
pub(all) enum Change {
  Kept
  Modified
  Split
  Merged
  Generated
}

///|
/// A body that carries nothing.
pub fn Metadata::new() -> Metadata {
  {
    version: METADATA_VERSION,
    color: None,
    paint: None,
    boundaries: None,
    face_sources: None,
    history: None,
    preserve_boundaries: false,
  }
}

// As serde writes and reads them.

///|
/// A `f32`, written as the double it is.
fn single(x : Float) -> Value {
  real(x.to_double())
}

///|
fn colour(c : (Float, Float, Float)) -> Value {
  Array([single(c.0), single(c.1), single(c.2)])
}

///|
fn read_colour(value : Value) -> (Float, Float, Float) raise DecodeError {
  let items = value.fixed(3)
  (items[0].single(), items[1].single(), items[2].single())
}

///|
fn plane(p : @values.Plane) -> Value {
  Object({ "origin": vec3(p.origin), "x_axis": vec3(p.x), "y_axis": vec3(p.y) })
}

///|
fn read_plane(value : Value) -> @values.Plane raise DecodeError {
  let f = value.fields("struct Plane", ["origin", "x_axis", "y_axis"])
  {
    origin: f.must("origin").vec3(),
    x: f.must("x_axis").vec3(),
    y: f.must("y_axis").vec3(),
  }
}

///|
fn segment(s : @values.Seg2) -> Value {
  match s {
    Line(a~, b~) => tagged("line", { "start": vec2(a), "end": vec2(b) })
    Arc(center~, radius~, start~, sweep~) =>
      tagged("arc", {
        "center": vec2(center),
        "radius": real(radius),
        "start": real(start),
        "sweep": real(sweep),
      })
    Cubic(p0~, p1~, p2~, p3~) =>
      tagged("cubic", { "points": list([p0, p1, p2, p3], vec2) })
    Conic(a~, apex~, b~, w~) =>
      tagged("conic", {
        "points": list([a, apex, b], vec2),
        "middle_weight": real(w),
      })
    Bezier(points) => tagged("bezier", { "points": list(points, vec2) })
  }
}

///|
fn read_segment(value : Value) -> @values.Seg2 raise DecodeError {
  let (kind, f) = value.tagged("Segment", [
    ("line", ["start", "end"]),
    ("arc", ["center", "radius", "start", "sweep"]),
    ("cubic", ["points"]),
    ("conic", ["points", "middle_weight"]),
    ("bezier", ["points"]),
  ])
  match kind {
    "line" => Line(a=f.must("start").vec2(), b=f.must("end").vec2())
    "arc" =>
      Arc(
        center=f.must("center").vec2(),
        radius=f.must("radius").real(),
        start=f.must("start").real(),
        sweep=f.must("sweep").real(),
      )
    "cubic" => {
      let p = f.must("points").fixed(4).map(Value::vec2)
      Cubic(p0=p[0], p1=p[1], p2=p[2], p3=p[3])
    }
    "conic" => {
      let p = f.must("points").fixed(3).map(Value::vec2)
      Conic(a=p[0], apex=p[1], b=p[2], w=f.must("middle_weight").real())
    }
    _ => Bezier(f.must("points").list(Value::vec2))
  }
}

///|
fn source_value(source : FaceSource) -> Value {
  match source {
    ExtrusionSide(segment=s, plane=p, coalesced~) =>
      tagged("extrusion_side", {
        "segment": segment(s),
        "plane": maybe(p, plane),
        "coalesced": Bool(coalesced),
      })
    CertifiedExtrusionSide(producer~, sketch~, curve~, plane=p) =>
      tagged("certified_extrusion_side", {
        "producer": UInt(producer),
        "sketch": UInt(sketch),
        "curve": String(curve),
        "plane": maybe(p, plane),
      })
    ExtrusionCap(high~, region~, plane=p) =>
      tagged("extrusion_cap", {
        "high": Bool(high),
        "region": Object({
          "outer": list(region.outer.segs, segment),
          "holes": list(region.holes, h => list(h.segs, segment)),
        }),
        "plane": plane(p),
      })
    CertifiedExtrusionCap(producer~, sketch~, high~, outer~, holes~, plane=p) =>
      tagged("certified_extrusion_cap", {
        "producer": UInt(producer),
        "sketch": UInt(sketch),
        "high": Bool(high),
        "outer": list(outer, s => String(s)),
        "holes": list(holes, h => list(h, s => String(s))),
        "plane": plane(p),
      })
    CylinderCap(producer~, high~, plane=p) =>
      tagged("cylinder_cap", {
        "producer": UInt(producer),
        "high": Bool(high),
        "plane": plane(p),
      })
    BoxFace(producer~, axis~, high~, plane=p) =>
      tagged("box_face", {
        "producer": maybe(producer, n => UInt(n)),
        "axis": UInt(axis.to_uint64()),
        "high": Bool(high),
        "plane": plane(p),
      })
    PlanarShell(producer~, source~, inner~, plane=p) =>
      tagged("planar_shell", {
        "producer": maybe(producer, n => UInt(n)),
        "source": source_value(source),
        "inner": Bool(inner),
        "plane": plane(p),
      })
    Imported(item~, face~, payload_sha256~, producer~) =>
      tagged("imported", {
        "item": UInt(item),
        "face": UInt(face),
        "payload_sha256": maybe(payload_sha256, s => String(s)),
        "producer": maybe(producer, n => UInt(n)),
      })
  }
}

///|
fn read_source(value : Value) -> FaceSource raise DecodeError {
  let (kind, f) = value.tagged("FaceSource", [
    ("extrusion_side", ["segment", "plane", "coalesced"]),
    ("certified_extrusion_side", ["producer", "sketch", "curve", "plane"]),
    ("extrusion_cap", ["high", "region", "plane"]),
    (
      "certified_extrusion_cap",
      ["producer", "sketch", "high", "outer", "holes", "plane"],
    ),
    ("cylinder_cap", ["producer", "high", "plane"]),
    ("box_face", ["producer", "axis", "high", "plane"]),
    ("planar_shell", ["producer", "source", "inner", "plane"]),
    ("imported", ["item", "face", "payload_sha256", "producer"]),
  ])
  match kind {
    "extrusion_side" =>
      ExtrusionSide(
        segment=read_segment(f.must("segment")),
        plane=f.maybe("plane", read_plane),
        coalesced=f.must("coalesced").flag(),
      )
    "certified_extrusion_side" =>
      CertifiedExtrusionSide(
        producer=f.must("producer").u64(),
        sketch=f.must("sketch").u64(),
        curve=f.must("curve").text(),
        plane=f.maybe("plane", read_plane),
      )
    "extrusion_cap" => {
      let high = f.must("high").flag()
      let r = f.must("region").fields("struct Region", ["outer", "holes"])
      ExtrusionCap(
        high~,
        region={
          outer: { segs: r.must("outer").list(read_segment), },
          holes: r.must("holes").list(h => { segs: h.list(read_segment), }),
        },
        plane=read_plane(f.must("plane")),
      )
    }
    "certified_extrusion_cap" =>
      CertifiedExtrusionCap(
        producer=f.must("producer").u64(),
        sketch=f.must("sketch").u64(),
        high=f.must("high").flag(),
        outer=f.must("outer").list(Value::text),
        holes=f.must("holes").list(h => h.list(Value::text)),
        plane=read_plane(f.must("plane")),
      )
    "cylinder_cap" =>
      CylinderCap(
        producer=f.must("producer").u64(),
        high=f.must("high").flag(),
        plane=read_plane(f.must("plane")),
      )
    "box_face" =>
      BoxFace(
        producer=f.maybe("producer", Value::u64),
        axis=f.must("axis").unsigned(255UL, "u8").to_byte(),
        high=f.must("high").flag(),
        plane=read_plane(f.must("plane")),
      )
    "planar_shell" =>
      PlanarShell(
        producer=f.maybe("producer", Value::u64),
        source=read_source(f.must("source")),
        inner=f.must("inner").flag(),
        plane=read_plane(f.must("plane")),
      )
    // `tagged` lets no other kind through.
    _ =>
      Imported(
        item=f.must("item").u64(),
        face=f.must("face").u64(),
        payload_sha256=f.maybe("payload_sha256", Value::text),
        producer=f.maybe("producer", Value::u64),
      )
  }
}

///|
fn face_origin(origin : FaceOrigin) -> Value {
  match origin {
    Face(operand~, face~) =>
      tagged("face", { "operand": index(operand), "face": index(face) })
    Profile(segment~) => tagged("profile", { "segment": index(segment) })
    Cap(end~) => tagged("cap", { "end": Bool(end) })
    Edge(operand~, edge~) =>
      tagged("edge", { "operand": index(operand), "edge": index(edge) })
    Offset(operand~, face~) =>
      tagged("offset", { "operand": index(operand), "face": index(face) })
  }
}

///|
fn read_face_origin(value : Value) -> FaceOrigin raise DecodeError {
  let (kind, f) = value.tagged("FaceOrigin", [
    ("face", ["operand", "face"]),
    ("profile", ["segment"]),
    ("cap", ["end"]),
    ("edge", ["operand", "edge"]),
    ("offset", ["operand", "face"]),
  ])
  match kind {
    "face" =>
      Face(operand=f.must("operand").index(), face=f.must("face").index())
    "profile" => Profile(segment=f.must("segment").index())
    "cap" => Cap(end=f.must("end").flag())
    "edge" =>
      Edge(operand=f.must("operand").index(), edge=f.must("edge").index())
    _ => Offset(operand=f.must("operand").index(), face=f.must("face").index())
  }
}

///|
fn edge_origin(origin : EdgeOrigin) -> Value {
  match origin {
    Edge(operand~, edge~) =>
      tagged("edge", { "operand": index(operand), "edge": index(edge) })
    Meeting(sides~) =>
      tagged("meeting", {
        "sides": Array([list(sides.0, face_origin), list(sides.1, face_origin)]),
      })
  }
}

///|
fn read_edge_origin(value : Value) -> EdgeOrigin raise DecodeError {
  let (kind, f) = value.tagged("EdgeOrigin", [
    ("edge", ["operand", "edge"]),
    ("meeting", ["sides"]),
  ])
  if kind == "edge" {
    Edge(operand=f.must("operand").index(), edge=f.must("edge").index())
  } else {
    Meeting(sides=f.must("sides").pair(side => side.list(read_face_origin)))
  }
}

///|
fn change(c : Change) -> Value {
  String(
    match c {
      Kept => "kept"
      Modified => "modified"
      Split => "split"
      Merged => "merged"
      Generated => "generated"
    },
  )
}

///|
fn read_change(value : Value) -> Change raise DecodeError {
  match
    unit(value.variant(["kept", "modified", "split", "merged", "generated"])) {
    "kept" => Kept
    "modified" => Modified
    "split" => Split
    "merged" => Merged
    _ => Generated
  }
}

///|
fn history(h : History) -> Value {
  Object({
    "operands": index(h.operands),
    "faces": list(h.faces, f => {
      Object({
        "origins": list(f.origins, face_origin),
        "change": change(f.change),
      })
    }),
    "edges": list(h.edges, e => {
      Object({
        "faces": list(e.faces, index),
        "origins": list(e.origins, edge_origin),
      })
    }),
  })
}

///|
fn read_history(value : Value) -> History raise DecodeError {
  let f = value.fields("struct History", ["operands", "faces", "edges"])
  {
    operands: f.must("operands").index(),
    faces: f
    .must("faces")
    .list(value => {
      let f = value.fields("struct FaceHistory", ["origins", "change"])
      {
        origins: f.must("origins").list(read_face_origin),
        change: read_change(f.must("change")),
      }
    }),
    edges: f
    .must("edges")
    .list(value => {
      let f = value.fields("struct EdgeHistory", ["faces", "origins"])
      {
        faces: f.must("faces").list(Value::index),
        origins: f.must("origins").list(read_edge_origin),
      }
    }),
  }
}

///|
fn Metadata::value(self : Metadata) -> Value {
  Object({
    "version": UInt(self.version.to_uint64()),
    "color": maybe(self.color, colour),
    "paint": maybe(self.paint, p => {
      Object({
        "opacity": single(p.opacity),
        "faces": list(p.faces, f => {
          Object({
            "face": index(f.face),
            "color": colour(f.color),
            "opacity": single(f.opacity),
          })
        }),
      })
    }),
    "boundaries": maybe(self.boundaries, b => list(b, ps => list(ps, vec3))),
    "face_sources": maybe(self.face_sources, s => {
      list(s, s => maybe(s, source_value))
    }),
    "history": maybe(self.history, history),
    "preserve_boundaries": Bool(self.preserve_boundaries),
  })
}

///|
fn Metadata::read(value : Value) -> Metadata raise DecodeError {
  let f = value.fields("struct Metadata", [
    "version", "color", "paint", "boundaries", "face_sources", "history", "preserve_boundaries",
  ])
  {
    version: f.must("version").u32(),
    color: f.maybe("color", read_colour),
    paint: f.maybe("paint", value => {
      let f = value.fields("struct Paint", ["opacity", "faces"])
      {
        opacity: f.must("opacity").single(),
        faces: f
        .must("faces")
        .list(value => {
          let f = value.fields("struct FacePaint", ["face", "color", "opacity"])
          {
            face: f.must("face").index(),
            color: read_colour(f.must("color")),
            opacity: f.must("opacity").single(),
          }
        }),
      }
    }),
    boundaries: f.maybe("boundaries", b => b.list(ps => ps.list(Value::vec3))),
    face_sources: f.maybe("face_sources", s => {
      s.list(s => {
        match s {
          Null => None
          s => Some(read_source(s))
        }
      })
    }),
    history: f.maybe("history", read_history),
    preserve_boundaries: f.must("preserve_boundaries").flag(),
  }
}
