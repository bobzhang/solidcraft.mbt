///|
fn utf8(bytes : BytesView) -> String {
  @utf8.decode_lossy(bytes)
}

///|
/// The events of a document, one a line, as `sample_events` has them: names with
/// their namespaces, no declarations, text and CDATA in one piece.
fn events_of(document : BytesView) -> String raise {
  let out = []
  let text = StringBuilder()
  let escaped = (s : String) => {
    s
    .replace_all(old="\\", new="\\\\")
    .replace_all(old="\n", new="\\n")
    .replace_all(old="\t", new="\\t")
  }
  let reader = Reader::new(document)
  let full = (name : BytesView, of_attribute : Bool) => {
    match reader.namespace_of(name, of_attribute~) {
      Some(uri) => "{\{uri}}\{utf8(local_name(name))}"
      None => utf8(name)
    }
  }
  while true {
    let event = reader.next()
    if !(event is (Text(_) | CData(_))) && !text.is_empty() {
      out.push("text " + escaped(text.to_string()))
      text.reset()
    }
    match event {
      Start(tag) | Empty(tag) => {
        let line = StringBuilder()
        line.write_string("start " + full(tag.name(), false))
        let attributes = tag.attributes()
        while attributes.next() is Some(a) {
          if !a.key.has_prefix(b"xmlns") {
            line.write_string(" \{full(a.key, true)}=[\{escaped(a.value())}]")
          }
        }
        out.push(line.to_string())
        if event is Empty(_) {
          out.push("end " + full(tag.name(), false))
        }
      }
      End(name) => out.push("end " + full(name, false))
      // Outside the root expat passes over white space.
      Text(raw) if reader.depth() == 0 =>
        assert_true(reader.text(raw).is_blank())
      Text(raw) => text.write_string(reader.text(raw))
      CData(raw) => text.write_string(utf8(raw))
      Comment(raw) => out.push("comment " + escaped(utf8(raw)))
      Instruction(raw) =>
        if !raw.has_prefix(b"xml ") {
          out.push("instruction " + utf8(raw))
        }
      Eof => break
    }
  }
  out.join("\n")
}

///|
/// The message a document ends with; empty when it is read to its end.
fn error_of(document : BytesView) -> String {
  try {
    let reader = Reader::new(document)
    while !(reader.next() is Eof) {

    }
    assert_true(reader.next() is Eof)
    ""
  } catch {
    XmlError(message, ..) => message
    e => "\{e}"
  }
}

///|
test "a document is read as expat reads it" {
  assert_eq(events_of(sample), sample_events)
  // A byte order mark is no text.
  assert_eq(events_of(b"\xef\xbb\xbf" + sample), sample_events)
}

///|
/// The attributes of a document's first tag: each as `key=value`, or its error.
fn attributes_of(document : BytesView) -> Array[String] raise {
  guard! Reader::new(document).next() is (Start(tag) | Empty(tag))
  let out = []
  let attributes = tag.attributes()
  while true {
    let line = try {
      match attributes.next() {
        Some(a) => "\{utf8(a.key)}=\{a.value()}"
        None => break
      }
    } catch {
      e => e.to_string()
    }
    out.push(line)
  }
  out
}

///|
test "broken attributes are errors, and the ones after them are read" {
  assert_eq(attributes_of(b"<a x=12 x=\"5\" y=\"0\"/>"), [
    "the value of attribute `x` is not quoted", "attribute `x` is there twice", "y=0",
  ])
  assert_eq(attributes_of(b"<a x y = '1' z>"), [
    "attribute `x` has no value", "y=1", "attribute `z` has no value",
  ])
  assert_eq(attributes_of(b"<a x='1' x = '2 y=3' z='4'w='5' v=>"), [
    "x=1", "attribute `x` is there twice", "z=4", "w=5", "attribute `v` has no value",
  ])
  // A prefix makes another name.
  assert_eq(attributes_of(b"<a p:x='1' q:x='2' x='3'>"), [
    "p:x=1", "q:x=2", "x=3",
  ])
  assert_eq(attributes_of(b"<a x='&no;' y='&' z='\xff' w='&amp;amp;'>"), [
    "unknown reference `&no;`", "`&` without a `;` after it", "text that is not UTF-8",
    "w=&amp;",
  ])
  // Many attributes, the first of them again at the end.
  let many = StringBuilder()
  many.write_string("<a")
  for i in 0..<20_000 {
    many.write_string(" k\{i}='\{i}'")
  }
  many.write_string(" k0='' k19999=''/>")
  let read = attributes_of(@utf8.encode(many.to_string()))
  assert_eq(read.length(), 20_002)
  assert_eq(read[19_999], "k19999=19999")
  assert_eq(read[20_000], "attribute `k0` is there twice")
  assert_eq(read[20_001], "attribute `k19999` is there twice")
}

///|
test "references" {
  let value = (raw : Bytes) => {
    resolved(raw, 0, false) catch {
      e => "! " + e.to_string()
    }
  }
  assert_eq(value(b"&lt;&gt;&amp;&apos;&quot;"), "<>&'\"")
  assert_eq(value(b"&#65;&#x41;&#X41;"), "! unknown reference `&#X41;`")
  assert_eq(value(b"&#x10FFFF;&#x1F600;&#0009;"), "\u{10FFFF}\u{1F600}\t")
  for
    bad in [
      b"&#0;", b"&#xD800;", b"&#x110000;", b"&#99999999999999999999;", b"&#;", b"&#x;",
      b"&#+5;", b"&#-5;", b"&#5a;", b"&;", b"&LT;", b"&nbsp;",
    ] {
    assert_true(value(bad).has_prefix("! unknown reference"))
  }
}

///|
test "documents that are not well formed" {
  for
    entry in [
      (b"<a", "tag not closed: `>` not found before end of input"),
      (b"<a b='>", "tag not closed: `>` not found before end of input"),
      (b"</a", "tag not closed: `>` not found before end of input"),
      (b"<", "tag not closed: `>` not found before end of input"),
      (b"<!--->", "comment not closed: `-->` not found before end of input"),
      (
        b"<![CDATA[x]>", "CDATA section not closed: `]]>` not found before end of input",
      ),
      (b"<?x>", "instruction not closed: `?>` not found before end of input"),
      (b"<a></b>", "expected `</a>`, but `</b>` was found"),
      (b"<p:a></a>", "expected `</p:a>`, but `</a>` was found"),
      (b"<a/></a>", "close tag `</a>` does not match any open tag"),
      (b"<>", "a tag without a name"),
      (b"< a>", "a tag without a name"),
      (b"</>", "close tag `</>` does not match any open tag"),
      (b"<!ELEMENT a>", "`<!` starts neither a comment nor a CDATA section"),
      (b"a & b", "`&` without a `;` after it"),
      (b"a &b <c/>;", "`&` without a `;` after it"),
      (
        b"\xff\xfe<\x00a\x00", "the document is in UTF-16, and only UTF-8 is read",
      ),
    ] {
    assert_eq(error_of(entry.0), entry.1)
  }
  // As lenient as the original's reader.
  for good in [b"", b"text", b"<a><b>", b"<a/><b/>", b"<a>]]></a>", b"<!---->"] {
    assert_eq(error_of(good), "")
  }
}

///|
test "no document type, so no entities" {
  for
    bomb in [
      b"<!DOCTYPE a [<!ENTITY b \"bbbb\"><!ENTITY c \"&b;&b;\">]><a>&c;</a>", b"<!doctype html><a/>",
      b"<?xml version='1.0'?><!DOCTYPE a SYSTEM \"file:///etc/passwd\"><a/>",
    ] {
    assert_eq(error_of(bomb), "a document type declaration is not read")
  }
}

///|
test "limits on depth, size and declarations" {
  let nested = (n : Int32) => b"<a>".repeat(n)
  assert_eq(error_of(nested(1024)), "")
  assert_eq(error_of(nested(1025)), "elements nested more than 1024 deep")
  assert_eq(
    error_of(nested(1024) + b"<a/>"),
    "elements nested more than 1024 deep",
  )
  let reader = Reader::new(b"<a><b/></a>", max_depth=1)
  assert_true(reader.next() is Start(_))
  assert_true(
    (try {
      reader.next() |> ignore
      ""
    } catch {
      e => e.to_string()
    }) ==
    "elements nested more than 1 deep",
  )
  assert_true(
    (try {
      Reader::new(b"<a/>", max_bytes=3) |> ignore
      ""
    } catch {
      e => e.to_string()
    }) ==
    "a document of more than 3 bytes",
  )
  let bindings = StringBuilder()
  for i in 0..<1025 {
    bindings.write_string(" xmlns:n\{i}='u'")
  }
  assert_eq(
    error_of(@utf8.encode("<a\{bindings.to_string()}/>")),
    "more than 1024 namespace declarations",
  )
  // Those of elements side by side do not add up.
  assert_eq(error_of(b"<a xmlns:x='u' xmlns='v'/>".repeat(2000)), "")
}

///|
test "errors say where" {
  let reader = Reader::new(b"<a>\n <b c='1' c='2'/>&x;</a>")
  reader.next() |> ignore
  reader.next() |> ignore
  guard! reader.next() is Empty(tag)
  assert_eq(tag.at, 5)
  let attributes = tag.attributes()
  guard! attributes.next() is Some(c)
  assert_eq(c.at, 11)
  let place = (f : () -> Unit raise XmlError) => {
    try {
      f()
      -1
    } catch {
      XmlError(_, at~) => at
    }
  }
  assert_eq(place(() => attributes.next() |> ignore), 14)
  guard! reader.next() is Text(raw)
  assert_eq(place(() => reader.text(raw) |> ignore), 21)
}

///|
test "cut and mutated documents give an error or their events" {
  let mut state = 9U
  let next = (n : Int32) => {
    state = state * 1103515245U + 12345U
    ((state >> 8) % n.reinterpret_as_uint()).reinterpret_as_int()
  }
  let mut read = 0
  let try_one = (document : BytesView) => {
    try {
      events_of(document) |> ignore
      read += 1
    } catch {
      _ => ()
    }
  }
  for n in 0..<sample.length() {
    try_one(sample[:n])
  }
  let marks = b"<>&;\"'=/!?-[] :x\x00\xff"
  for _ in 0..<5000 {
    let bad = sample.to_array()
    for _ in 0..<=next(3) {
      bad[next(bad.length())] = marks[next(marks.length())]
    }
    try_one(Bytes::from_array(bad))
  }
  assert_true(read > 100)
}

///|
test "a document type declaration is passed over where that is asked for" {
  let first = (text : Bytes) => {
    let reader = Reader::new(text, skip_doctype=true)
    match reader.next() {
      Start(tag) | Empty(tag) => @utf8.decode_lossy(tag.local_name())
      _ => "other"
    }
  }
  assert_eq(first(b"<!DOCTYPE a><a/>"), "a")
  assert_eq(
    first(
      b"<!DOCTYPE a PUBLIC \"-//x>//\" 'y]>' [<!ENTITY b \"<c>]>\"><!-- ]> \" --><?p ]>?>]><a/>",
    ),
    "a",
  )
  for
    text in [b"<!DOCTYPE a", b"<!DOCTYPE a [<!ENTITY b '", b"<!DOCTYPE a [<!--"] {
    let refused = try {
      first(text) |> ignore
      false
    } catch {
      _ => true
    }
    assert_true(refused)
  }
}

///|
test "a passed over declaration declares nothing and has a limit" {
  // What it declares stays unknown, in values and in text.
  let reader = Reader::new(
    b"<!DOCTYPE a [<!ENTITY b \"bbbb\"><!ENTITY c \"&b;&b;\"><!ENTITY f SYSTEM 'file:///etc/passwd'>]><a x='&c;'>&c;&f;</a>",
    skip_doctype=true,
  )
  guard! reader.next() is Start(tag)
  guard! tag.attributes().next() is Some(x)
  let read = x.value() catch { _ => "refused" }
  assert_eq(read, "refused")
  guard! reader.next() is Text(text)
  assert_eq(@utf8.decode_lossy(text), "&c;&f;")
  let refused = (text : String) => {
    try {
      let reader = Reader::new(@utf8.encode(text), skip_doctype=true)
      while !(reader.next() is End(_)) {

      }
      ""
    } catch {
      e => e.to_string()
    }
  }
  let of = (size : Int32) => "<!DOCTYPE a [\{" ".repeat(size - 15)}]><a></a>"
  assert_eq(refused(of(MAX_DOCTYPE_BYTES)), "")
  assert_true(refused(of(MAX_DOCTYPE_BYTES + 1)).contains("larger than 64 KiB"))
  assert_true(
    refused("<!DOCTYPE a [<!--\{" ".repeat(70000)}-->]><a/>").contains(
      "larger than 64 KiB",
    ),
  )
  // One is enough.
  assert_true(
    refused("<!DOCTYPE a>".repeat(100000) + "<a/>").contains("is not read"),
  )
}
