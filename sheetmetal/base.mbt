// The base flange, ported from `SurfaceSheet::base` of crates/doc/src/sheet_surface_convert.rs
// and `SheetBase` of crates/doc/src/eval_more.rs; and what every feature gives.

///|
/// What a sheet metal feature gives.
pub(all) struct Made {
  /// The sheet's description, to keep beside the body: later sheet metal features start from it.
  sheet : Sheet
  body : @brep.Brep
  /// Each face's name in the app, `None` where it gives it none: `F2:top`, `F3:far:F2:side:l1`.
  names : Array[String?]
  /// What each face is.
  faces : Array[SheetFace]
  /// What the app says about a result it builds with a reservation.
  notes : Array[String]
}

///|
/// What a face of a folded sheet is, by its panel or bend: panels as they were made, 0 the first,
/// bends likewise.
#derive(Eq, @debug.Debug)
pub(all) enum SheetFace {
  /// A panel's face: the sheet's surface (`top`) or the one a thickness under it (`bottom`).
  Cap(panel~ : Int32, surface~ : Bool)
  /// A wall along a panel's edge.
  Rim(panel~ : Int32)
  /// A bend's outside or inside.
  Bend(bend~ : Int32, outer~ : Bool)
  /// A wall across a bend's end.
  BendEnd(bend~ : Int32)
  /// A face of what a cut left of a bend, flat with a panel.
  Tab(bend~ : Int32, surface~ : Bool)
  TabWall(bend~ : Int32)
}

///|
/// A flat sheet on a sketch's plane, its material on the side the plane faces, or `flip` on the
/// other. `region` is one closed profile (each profile is a body of its own), `keys` the names of
/// its curves, the outline's first and then each hole's, `feature` the feature's own (`F2`).
pub fn base(
  rule : Rule,
  plane : @values.Plane,
  region : @values.Region2,
  flip~ : Bool = false,
  feature~ : String,
  keys~ : Array[Array[String]] = [],
) -> Made raise SheetError {
  rule.check()
  guard plane.origin.is_finite() else { raise Broken("a plane nowhere") }
  // the chart lies on the sheet's surface, x along the plane's and u x v into the material
  let up = plane.normal()
  let t = rule.thickness
  let place : @geom.Rigid3 = if flip {
    { x: plane.x, y: plane.y, z: up, shift: plane.origin - up.scale(t), }
  } else {
    { x: plane.x, y: -plane.y, z: -up, shift: plane.origin + up.scale(t), }
  }
  let mirror = (p : @values.Vec2) => if flip { p } else { v2(p.x, -p.y) }
  let drawn = []
  let turned_over = (l : @values.Loop2, names : Array[String]?) => {
    let segs = l.segs.mapi((i, s) => {
      let m : @values.Seg2 = match s {
        Line(a~, b~) => Line(a=mirror(a), b=mirror(b))
        Arc(center~, radius~, start~, sweep~) =>
          if flip {
            s
          } else {
            Arc(center=mirror(center), radius~, start=-start, sweep=-sweep)
          }
        s => s
      }
      if names is Some(n) && n.get(i) is Some(k) {
        drawn.push((m, "side:" + k))
      }
      m
    })
    ({ segs, } : @values.Loop2)
  }
  for l in region.loops() {
    for s in l.segs {
      known_seg(s)
    }
  }
  let outer = turned_over(region.outer, keys.get(0)).ccw()
  let holes = region.holes.mapi((i, h) => {
    turned_over(h, keys.get(i + 1)).ccw().run_back()
  })
  let sheet : Sheet = {
    rule,
    place,
    panels: [
      {
        name: (feature + ":", ""),
        region: { outer, holes, },
        made: Drawn(drawn),
      },
    ],
    joints: [],
    corners: [],
    cuts: [],
    holes: [],
    kept_ends: [],
    corner_reliefs: [],
    bend_reliefs: [],
    loose: [],
    laid: 0,
    perforations: [],
    unfolded: false,
    known: [],
  }
  sheet.built(feature, [])
}

///|
/// `built`, for a bend that must not leave a loose chip of the panel it stands on.
fn Sheet::built_whole(
  self : Sheet,
  feature : String,
  notes : Array[String],
) -> Made raise SheetError {
  let made = self.built(feature, notes)
  guard made.body.shells.length() <= 1 + self.loose.length() else {
    raise NotCovered("a bend that leaves a loose piece of the panel beside it")
  }
  made
}

///|
/// The sheet's body as it stands, its bends' ends settled.
fn Sheet::built(
  self : Sheet,
  feature : String,
  notes : Array[String],
) -> Made raise SheetError {
  let (sheet, more) = self.settle()
  let flat = sheet.flat()
  let pieces = flat.pieces()
  for l in sheet.loose {
    pieces.push((OfPanel(l.0), carried(at(flat.places, l.0), l.1)))
  }
  sheet.refuse_clashes(flat, pieces)
  let (body, roles) = sheet.solid(flat, pieces)
  let faces = roles.map(r => {
    match r {
      (OfPanel(panel), Side(surface~)) => Cap(panel~, surface~)
      (OfPanel(panel), Wall(_)) => Rim(panel~)
      (OfZone(z), role) => {
        let bend = at(flat.zones, z).joint
        guard sheet.bend(bend) is Some((_, b)) else {
          raise Broken("a zone of no bend")
        }
        match role {
          Side(surface~) => Bend(bend~, outer=surface == b.toward)
          Wall(_) => BendEnd(bend~)
        }
      }
      (TabOf(zone~, ..), role) => {
        let bend = at(flat.zones, zone).joint
        match role {
          Side(surface~) => Tab(bend~, surface~)
          Wall(_) => TabWall(bend~)
        }
      }
    }
  })
  let (names, known) = sheet.names(feature, flat, pieces, roles)
  let sheet = { ..sheet, known, }
  { sheet, body, names, faces, notes: notes + more, }
}
