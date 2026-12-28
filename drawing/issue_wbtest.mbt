// Issued revisions: the cases of crates/engine/src/cmd/drawing_revision_tests.rs.

///|
test "an issued copy keeps what it read, and its revision isn't given out again" {
  let ids = IdSource::seeded(8UL)
  let d = Drawing::new("D", a_sheet("a4"), None, Third, [], ids)
  assert_true(d.issued_revisions().is_empty())
  assert_true(fails(() => d.issue_revision(1UL)))
  let (d, row) = d.add_revision(
    Map([("revision", "6"), ("description", "Tender")]),
    ids,
  )
  let d = d.issue_revision(row)
  let read = (d : Drawing) => {
    d
    .issued_revisions()
    .map(one => {
      (one.id == row, one.texts.get("revision"), one.texts.get("description"))
    })
  }
  let tender = [(true, Some("6"), Some("Tender"))]
  assert_eq(read(d), tender)
  // Nothing is filled in.
  assert_eq(d.issued_revisions()[0].texts.get("date"), Some(""))
  assert_eq(d.next_revision(), "7")
  assert_true(
    refused_as("a row is issued once: make a new revision", () => {
      ignore(d.issue_revision(row))
    }),
  )
  let d = d.set_revision(row, Map([("description", "Other")]))
  assert_eq(read(d), tender)
  let d = d.remove_revision(row)
  assert_eq(read(d), tender)
  assert_true(d.revision_rows().is_empty())
  assert_eq(d.next_revision(), "7")
}

///|
test "a revision tag takes another size and text" {
  let ids = IdSource::seeded(9UL)
  let d = Drawing::new("D", a_sheet("a4"), None, Third, [], ids)
  let (d, row) = d.add_revision(Map([]), ids)
  let (d, tag) = d.add_revision_tag(row, d.sheets[0].id, vec2(50.0, 60.0), ids)
  let d = d.set_revision_tag(tag, size=12.0, text="B")
  let read = (d : Drawing) => {
    guard d.changed_revisions((_, _) => ()).record.get("revisions")
      is Some(Object({ "tags": Array([Object(tag)]), .. })) else {
      fail("one tag")
    }
    (tag.get("size_mm"), tag.get("text"))
  }
  assert_true(read(d) == (Some(12), Some("B")))
  let d = d.set_revision_tag(tag, text="")
  assert_true(read(d) == (Some(12), Some(null)))
  assert_true(fails(() => d.set_revision_tag(tag, size=-1.0)))
  assert_true(fails(() => d.set_revision_tag(row, size=5.0)))
}
