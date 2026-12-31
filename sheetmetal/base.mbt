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
  /// The place of each wall a cut left among those of its name, from 1, by where they start along
  /// what was drawn.
  places : Array[Int32?]
  /// What each face is.
  faces : Array[SheetFace]
  /// What folds made of a panel's face that they parted: `F30:fold:1`, `F30:fold:stay`; empty for
  /// any other face.
  folds : Array[Array[String]]
  /// What the app says about a result it builds with a reservation.
  notes : Array[String]
  /// Recognized: what is sunk into the panels, which `body` is without.
  sunk : Array[Recess]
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
  /// A bead's face, by its role: `crown.top`, `left.flank.bottom`.
  Formed(bead~ : Int32, role~ : String)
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
  let drawn = []
  let turned_over = (l : @values.Loop2, names : Array[String]?) => {
    let segs = l.segs.mapi((i, s) => {
      let m = if flip { s } else { turned_over_seg(s) }
      if names is Some(n) && n.get(i) is Some(k) {
        drawn.push((m, "side:" + k))
      }
      m
    })
    ({ segs, } : @values.Loop2)
  }
  // The kernel sews no wall whose edge closes on itself.
  let closed = (l : @values.Loop2) => {
    runs_of(l.segs) is [run] && !(run.segs is [Arc(..), ..])
  }
  if closed(region.outer) || region.holes.any(closed) {
    if region.loops().fold(init=2, (n, l) => n + runs_of(l.segs).length()) < 4 {
      raise Refused("invalid input: a solid needs 4…200000 faces")
    }
    raise Refused("invalid input: sew: a degenerate edge")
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
        placed: true,
        wound: None,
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
    laid_by_size: false,
    flat_place: None,
    roots: [],
    beads: [],
    perforations: [],
    unfolded: false,
    crossed: false,
    known: [],
  }
  sheet.built(feature, [])
}

///|
/// `built`, with a note where the new bends part the sheet.
fn Sheet::built_whole(
  self : Sheet,
  feature : String,
  notes : Array[String],
) -> Made raise SheetError {
  let made = self.built(feature, notes)
  let whole = 1 + self.roots.length() + self.loose.length()
  let pieces = made.body.shells.length()
  if pieces <= whole {
    return made
  }
  { ..made, notes: [..made.notes, "\{COMES_APART} \{pieces} pieces"], }
}

///|
/// Where `flat` has no bend relief past a bend's end that a panel runs on past, the relief having no
/// width: a note for each, at the end on that panel's tangent line.
fn Sheet::unrelieved(
  self : Sheet,
  flat : Flat,
) -> Array[String] raise SheetError {
  let notes = []
  if flat.unrelieved.is_empty() {
    return notes
  }
  let places = self.places()
  for x in flat.unrelieved {
    let (j, panel, u) = x
    guard self.bend(j) is Some((joint, bend)) else { continue }
    // The first panel's material lies left of its anchor, the second's right.
    let (an, side) = if joint.a.panel == panel {
      (joint.a, 1.0)
    } else {
      (joint.b, -1.0)
    }
    let c = an.origin +
      an.dir.scale(u) +
      an.dir.left().scale(side * bend.setback(self.rule))
    let place = spot(at(places, panel).point(lifted(c, 0.0)))
    let note = "no bend relief at \{place}: the relief width \{decimals(self.rule.relief_width, 4)} mm leaves nothing to cut"
    if !notes.contains(note) {
      notes.push(note)
    }
  }
  notes
}

///|
/// Said, as SolidCraft doesn't, of a bend or a relief that parts the sheet it is made on.
pub const COMES_APART : String = "the sheet comes apart into"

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
  if !sheet.unfolded {
    for b in sheet.beads {
      sheet.check_bead(b, flat, pieces, [], None, [])
    }
  }
  more.append(sheet.unrelieved(flat))
  let bores = sheet.bores(flat, pieces)
  pieces.append(sheet.loose_pieces(flat))
  let crossed = sheet.crosses(flat, pieces)
  let (body, roles) = sheet.solid(flat, pieces, bores)
  if crossed {
    refuse_shared_edges(body, sheet.rule.thickness * 1.0e-4)
    if !self.crossed {
      more.push(if sheet.unfolded { LAPPED } else { CROSSED })
    }
  }
  let faces = roles.map(r => {
    match r {
      (OfPanel(panel), Side(surface~)) => Cap(panel~, surface~)
      (OfPanel(panel), Wall(_) | Bore(_)) => Rim(panel~)
      (OfPanel(_), OnForm(bead, role)) => Formed(bead~, role~)
      (OfZone(z), role) => {
        let bend = at(flat.zones, z).joint
        guard sheet.bend(bend) is Some((_, b)) else {
          raise Broken("a zone of no bend")
        }
        match role {
          Side(surface~) => Bend(bend~, outer=surface == b.toward)
          Wall(_) => BendEnd(bend~)
          OnForm(_, _) => raise Broken("a bead on a bend")
          Bore(_) => raise Broken("a perforation on a bend")
        }
      }
      (TabOf(zone~, ..), role) => {
        let bend = at(flat.zones, zone).joint
        match role {
          Side(surface~) => Tab(bend~, surface~)
          Wall(_) => TabWall(bend~)
          OnForm(_, _) => raise Broken("a bead on a bend")
          Bore(_) => raise Broken("a perforation on a bend")
        }
      }
    }
  })
  let (names, places, known) = sheet.names(feature, flat, pieces, roles)
  let sheet = { ..sheet, known, crossed, }
  let folds = sheet.faces_by_fold(faces)
  { sheet, body, names, places, faces, folds, notes: notes + more, sunk: [], }
}
