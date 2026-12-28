// Ported from `RevisionRecord::issue` and `edit_tag` in crates/geom/src/revision.rs and from
// crates/engine/src/cmd/drawing_revision.rs: issuing revisions, and changing their tags.

///|
/// The drawing with a copy of revision `id`, as it reads now, in its issued history. The copy keeps
/// what it read whatever becomes of the revision; a revision is issued once.
pub fn Drawing::issue_revision(
  self : Drawing,
  id : UInt64,
) -> Drawing raise DrawingError {
  // A drawing without a record has no such row.
  let same = self.changed_revisions((rows, _) => {
    revision_rule(
      rows.iter().any(row => stored_id(row) == Some(id)),
      "no row has that id",
    )
  })
  guard given(same.record, "revisions") is Some(Object(record)) &&
    record.get("rows") is Some(Array(rows)) &&
    rows.iter().find_first(row => stored_id(row) == Some(id))
    is Some(Object(row)) else {
    raise Invalid("no revision row \{encode_id(id)}")
  }
  let issued = match record.get("issued") {
    Some(Array(issued)) => issued.copy()
    _ => []
  }
  revision_rule(
    issued.length() < MAX_ISSUED,
    "a record's issued history holds at most 10,000 entries",
  )
  revision_rule(
    !issued.iter().any(row => stored_id(row) == Some(id)),
    "a row is issued once: make a new revision",
  )
  // SolidCraft names no version of the design yet.
  let row = row.copy()
  row["model_version"] = Json::null()
  issued.push(Json::object(row))
  let record = record.copy()
  record["issued"] = Json::array(issued)
  let next = same.with_fields([("revisions", Json::object(record))])
  ignore(next.revisions())
  next
}

///|
/// The issued history, the oldest first: each as it read when it was issued, by its revision's id.
pub fn Drawing::issued_revisions(
  self : Drawing,
) -> Array[ShownRevision] raise DrawingError {
  ignore(self.revisions())
  guard given(self.record, "revisions")
    is Some(Object({ "issued": Array(issued), .. })) else {
    return []
  }
  issued.map(json => {
    let row = RevisionRow::read(json)
    { id: row.id, texts: row.fields.copy(), hidden: row.hidden, }
  })
}

///|
/// The drawing with revision tag `id` of this size, and with this text in place of its revision's;
/// an empty text shows the revision again.
pub fn Drawing::set_revision_tag(
  self : Drawing,
  id : UInt64,
  size? : Double,
  text? : String,
) -> Drawing raise DrawingError {
  self.changed_revisions((_, tags) => {
    guard tags.search_by(tag => stored_id(tag) == Some(id)) is Some(i) &&
      tags[i] is Object(tag) else {
      raise Invalid("no revision tag \{encode_id(id)}")
    }
    let tag = tag.copy()
    if size is Some(size) {
      tag["size_mm"] = number(size)
    }
    if text is Some(text) {
      tag["text"] = if text == "" { Json::null() } else { Json::string(text) }
    }
    tags[i] = Json::object(tag)
  })
}
