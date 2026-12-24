// New in this port, not ported: sheets of cylinder, cone, sphere and torus walls and flat faces
// that meet at sharp edges, offset and thickened by faces/sheets.mbt.

///|
fn sheet_error(e : @faces.FacesError) -> SurfacesError {
  match e {
    Refused(s) => Refused(s)
    Unsupported(s) => NotCovered(s)
    Broken(s) => Broken(s)
  }
}

///|
fn thicken_turned(
  body : @brep.Brep,
  thickness : Double,
  symmetric : Bool,
) -> Made raise SurfacesError {
  let (made, from) = @faces.thicken_sheet(body, thickness, symmetric) catch {
    Refused(s) => raise Refused("SMLib thicken: operation: \{s}")
    e => raise sheet_error(e)
  }
  {
    body: made,
    faces: from.map(s => {
      match s {
        Wall(edge) => { origins: [Edge(operand=0, edge~)], change: Generated, }
        Moved(face) =>
          { origins: [Offset(operand=0, face~)], change: Generated, }
        Kept(i) => same_face(0, i, Modified)
      }
    }),
    notes: [],
  }
}

///|
/// The faces `mine`, each joined to another by an edge, moved by `d` as one sheet.
fn Net::moved_turned(
  self : Net,
  mine : Array[Int32],
  d : Double,
) -> Net raise SurfacesError {
  let part = {
    ..Net::new(self.tolerance),
    vertices: self.vertices,
    edges: self.edges,
    faces: mine.map(i => at(self.faces, i)),
  }
  let (body, history) = part.finish()
  let (made, from) = @faces.offset_sheet(body, d) catch {
    // the original moves such faces apart instead, for reasons not all known here
    Refused(s) => raise NotCovered(s)
    e => raise sheet_error(e)
  }
  let out = Net::new(self.tolerance)
  out.add(made, i => from.get(i).bind(k => history.get(k))) |> ignore
  out
}
