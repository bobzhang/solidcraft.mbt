// What a sheet is: flat panels, and the bends and rips that join and part them. The model of
// crates/feature-sheet-metal/src/data.rs (its planar part) and `SurfaceSheet` of
// crates/doc/src/sheet_surface_convert.rs.

///|
/// A straight stretch of a panel: a point and a unit direction in the panel's chart.
priv struct Anchor {
  panel : Int32
  origin : @values.Vec2
  dir : @values.Vec2
}

///|
fn Anchor::point(self : Anchor, s : Double) -> @values.Vec2 {
  self.origin + self.dir.scale(s)
}

///|
/// What a bend ends with.
#derive(Eq)
priv enum Relief {
  /// Nothing cut.
  Bare
  /// The bend stops short of a corner, both panels let go.
  Notched
  /// The end carries on both panels' sides.
  Outlined
  /// The end keeps off a plane: its normal along the joint, toward the material and toward the
  /// second panel, and its offset from the first anchor's origin.
  Torn(@values.Vec3, Double)
  Slot(width~ : Double, depth~ : Double, round~ : Bool)
}

///|
/// Which lines of its two panels a bend's anchors mark.
priv enum Datum {
  /// Where the panels' surfaces would meet.
  Sharp
  /// Where the bend starts and ends (a hem, which has no sharp).
  AtTangents
}

///|
priv struct Bend {
  angle : Double
  radius : Double
  /// Whether the sheet turns toward its material, its surface outside the bend.
  toward : Bool
  datum : Datum
  length : Double
  /// Where its zone starts and ends along the anchors: on the first panel's tangent line, and
  /// on the second's.
  near : (Double, Double)
  far : (Double, Double)
  relief : (Relief, Relief)
  k_factor : Double?
  /// Where a panel (0 the first, 1 the second) keeps what runs on in the bend's band past an end
  /// (0 or 1) though nothing of it lies beyond the band there: a cut took that later.
  keeps : Array[(Int32, Int32)]
}

///|
/// Two panels parted along an edge both have, each cut back from it.
priv struct Rip {
  a : (@values.Vec2, @values.Vec2)
  b : (@values.Vec2, @values.Vec2)
  turn : Double
  lap : Lap
}

///|
priv enum Kind {
  Bent(Bend)
  Ripped(Rip)
}

///|
/// The first panel's material lies on the left of its anchor, the second's on the right.
priv struct Joint {
  a : Anchor
  b : Anchor
  kind : Kind
}

///|
/// What made a panel's edges, for the names of its walls.
priv enum Source {
  /// From a sketch or a face: each edge of the outline and the role of the wall along it
  /// (`side:l1`).
  Drawn(Array[(@values.Seg2, String)])
  /// By a bend.
  ByBend
  /// From an open profile's line, with others by bends.
  Lined
  /// By a fold, from another panel: which, the fold, and its place among the fold's pieces.
  Parted(Int32, String, Int32)
}

///|
priv struct Panel {
  /// The panel's name without its face's role: a prefix, and what follows the role.
  name : (String, String)
  /// In the panel's chart: the sheet's surface, its material `thickness` deep along z.
  region : @values.Region2
  made : Source
  /// It has a place of its own: its maker put it there, and no fold turned it since.
  placed : Bool
}

///|
/// What a cut left in a panel or across the flat: its edges in panel `panel`'s chart, with the
/// names of the walls along them.
priv struct Hole {
  panel : Int32
  segs : Array[(@values.Seg2, String)]
  /// It was made in the folded sheet: its walls keep their names on a bend.
  folded : Bool
}

///|
/// What a face was made for. The panel of a bend's is the one the bend makes.
#derive(Eq)
priv enum Part {
  Face(Int32, Bool)
  Edge(Int32, String)
  Curve(Int32, Bool)
  End(Int32, Bool)
  TabFace(Int32, Bool)
  Relief(Int32, Int32)
  /// A bead's, and which of its faces.
  OnBead(Int32, String)
}

///|
/// A material taken out of the flat across bends, in the chart of `panel`.
priv struct Cut {
  panel : Int32
  region : @values.Region2
}

///|
/// Two bends that meet at a corner of a panel, and the relief cut there.
priv struct Corner {
  joints : (Int32, Int32)
  relief : CornerRelief
  size : Double
}

///|
/// A sheet metal body's own description, which every later sheet metal feature starts from.
/// It is a value: a feature gives a new one and leaves this as it was.
struct Sheet {
  rule : Rule
  /// Where panel 0's chart lies.
  place : @geom.Rigid3
  panels : Array[Panel]
  joints : Array[Joint]
  corners : Array[Corner]
  cuts : Array[Cut]
  holes : Array[Hole]
  /// Bend ends (by joint, and whether at the anchors' far end) that no corner may move.
  kept_ends : Array[(Int32, Bool)]
  /// Corner reliefs a feature asked for in place of the rule's, by joint, the latest last.
  corner_reliefs : Array[(Int32, CornerRelief, Double)]
  bend_reliefs : Array[(Int32, BendRelief)]
  /// Pieces a cut parted from a panel, in its chart.
  loose : Array[(Int32, @values.Region2)]
  /// The panel the flat is laid out from: unfolded, it stays where it is folded.
  laid : Int32
  /// Where that panel's chart lies in the flat, once a fold has turned the panel itself.
  flat_place : @geom.Rigid3?
  beads : Array[Bead]
  perforations : Array[Perforation]
  unfolded : Bool
  /// Its last build ran into itself.
  crossed : Bool
  /// The names of the faces it had when it was last built.
  known : Array[(Part, String)]
}

///|
fn Sheet::copy(self : Sheet) -> Sheet {
  {
    ..self,
    panels: self.panels.copy(),
    joints: self.joints.copy(),
    corners: self.corners.copy(),
    cuts: self.cuts.copy(),
    holes: self.holes.copy(),
    kept_ends: self.kept_ends.copy(),
    corner_reliefs: self.corner_reliefs.copy(),
    bend_reliefs: self.bend_reliefs.copy(),
    loose: self.loose.copy(),
    beads: self.beads.copy(),
    perforations: self.perforations.copy(),
  }
}

///|
/// Whether the sheet lies unfolded.
pub fn Sheet::is_unfolded(self : Sheet) -> Bool {
  self.unfolded
}

///|
/// Whether the sheet as last built runs into itself.
pub fn Sheet::is_crossed(self : Sheet) -> Bool {
  self.crossed
}

///|
pub fn Sheet::rule(self : Sheet) -> Rule {
  self.rule
}

///|
/// The sheet of a body that was moved, turned but not mirrored or scaled, by `by`.
pub fn Sheet::moved(self : Sheet, by : @geom.Rigid3) -> Sheet {
  {
    ..self,
    place: self.place.then(by),
    flat_place: self.flat_place.map(p => p.then(by)),
  }
}

///|
/// The sheet of a copied body, whose faces have other names: `as_named` gives each its own.
pub fn Sheet::renamed(self : Sheet, as_named : (String) -> String) -> Sheet {
  { ..self, known: self.known.map(k => (k.0, as_named(k.1))), }
}

///|
fn Bend::k(self : Bend, rule : Rule) -> Double {
  self.k_factor.unwrap_or(rule.k_factor)
}

///|
fn Bend::neutral(self : Bend, rule : Rule) -> Double {
  neutral_radius(
    radius=self.radius,
    thickness=rule.thickness,
    k_factor=self.k(rule),
  )
}

///|
fn Bend::allowance(self : Bend, rule : Rule) -> Double {
  self.angle * self.neutral(rule)
}

///|
/// The radius of the bend's face on the side of the sheet's surface.
fn Bend::surface_radius(self : Bend, rule : Rule) -> Double {
  if self.toward {
    self.radius + rule.thickness
  } else {
    self.radius
  }
}

///|
/// How far each anchor lies past its panel's tangent line.
fn Bend::setback(self : Bend, rule : Rule) -> Double {
  match self.datum {
    AtTangents => 0.0
    Sharp => self.surface_radius(rule) * @det.tan(self.angle / 2.0)
  }
}

///|
/// The point of the folded bend `phi` round from the first panel's tangent line, `depth` into
/// the sheet: along the first anchor's side, x toward the material and y toward the second panel.
/// `Wrap::at` of flat/fold.rs.
fn Bend::wrap(
  self : Bend,
  rule : Rule,
  phi : Double,
  depth : Double,
) -> @values.Vec2 {
  let sign = if self.toward { 1.0 } else { -1.0 }
  let sheet = self.surface_radius(rule)
  let rho = sheet - sign * depth
  let (sin, cos) = @det.sin_cos(phi)
  v2(sign * (sheet - rho * cos), rho * sin - self.setback(rule))
}

///|
fn lifted(p : @values.Vec2, z : Double) -> @values.Vec3 {
  p.with_z(z)
}

///|
/// Where each panel's chart lies in space, folded. None is left out: every panel hangs from
/// panel 0 by its bends.
fn Sheet::places(self : Sheet) -> Array[@geom.Rigid3] raise SheetError {
  self.spread(self.place, (from, j, forward) => {
    guard j.kind is Bent(bend) else {
      raise Broken("a panel hanging from a rip")
    }
    let b_in_a = step_across(j, bend, self.rule)
    let step = if forward { b_in_a } else { b_in_a.inverse() }
    step.then(from)
  })
}

///|
/// Where the chart of the panel the flat is laid out from lies in it.
fn Sheet::laid_place(self : Sheet) -> @geom.Rigid3 raise SheetError {
  match self.flat_place {
    Some(p) => p
    None => at(self.places(), self.laid)
  }
}

///|
fn v3(x : Double, y : Double, z : Double) -> @values.Vec3 {
  @values.vec3(x, y, z)
}

///|
/// Where each panel's chart lies in the flat, panel 0's where it is.
fn Sheet::flat_places(self : Sheet) -> Array[@geom.Rigid2] raise SheetError {
  self.spread(@geom.rigid2_identity, (from, j, forward) => {
    guard j.kind is Bent(bend) else {
      raise Broken("a panel hanging from a rip")
    }
    let off = bend.allowance(self.rule) - 2.0 * bend.setback(self.rule)
    let to = j.a.origin - j.a.dir.left().scale(off)
    // turn the second anchor's direction onto the first's
    let dir = v2(j.b.dir.dot2(j.a.dir), j.b.dir.cross2(j.a.dir))
    let turn = @geom.Rigid2::along_unit(dir, v2(0.0, 0.0))
    let b_in_a = turn.then_shift(to - turn.vector(j.b.origin))
    let step = if forward { b_in_a } else { b_in_a.inverse() }
    step.then(from)
  })
}

///|
fn[P] Sheet::spread(
  self : Sheet,
  first : P,
  next : (P, Joint, Bool) -> P raise SheetError,
) -> Array[P] raise SheetError {
  let found : Array[P?] = self.panels.map(_ => None)
  guard !found.is_empty() else { raise Broken("a sheet of no panels") }
  found[0] = Some(first)
  let queue = [0]
  let mut head = 0
  while head < queue.length() {
    let i = at(queue, head)
    head += 1
    guard at(found, i) is Some(from) else { continue }
    for j in self.joints {
      guard j.kind is Bent(_) else { continue }
      let (other, forward) = if j.a.panel == i {
        (j.b.panel, true)
      } else if j.b.panel == i {
        (j.a.panel, false)
      } else {
        continue
      }
      if at(found, other) is None {
        put(found, other, Some(next(from, j, forward)))
        queue.push(other)
      }
    }
  }
  found.map(p => {
    match p {
      Some(p) => p
      None => raise Broken("a panel joined to none")
    }
  })
}

///|
/// `p` of a chart, `depth` into the sheet, in space.
fn placed(
  place : @geom.Rigid3,
  p : @values.Vec2,
  depth : Double,
) -> @values.Vec3 {
  place.point(lifted(p, depth))
}

///|
/// The way `d` of a chart, in space.
fn placed_way(place : @geom.Rigid3, d : @values.Vec2) -> @values.Vec3 {
  place.vector(lifted(d, 0.0))
}

///|
fn Sheet::bend(self : Sheet, j : Int32) -> (Joint, Bend)? {
  match self.joints.get(j) {
    Some({ kind: Bent(b), .. } as joint) => Some((joint, b))
    _ => None
  }
}

///|
fn Sheet::set_region(
  self : Sheet,
  i : Int32,
  region : @values.Region2,
) -> Unit raise SheetError {
  put(self.panels, i, { ..at(self.panels, i), region, })
}
