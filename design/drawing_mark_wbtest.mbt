///|
test "which program laid out a list of drawings" {
  let told = laid_out_by_solidcraft
  // SolidCraft: over lines, with a list of numbers on one.
  assert_true(told("[\n  {\n    \"at\": [210.0, 148.5]\n  }\n]"))
  assert_true(told("[\n  {\n    \"at\": [[1.0, 2.0], [3.0, -4.5]]\n  }\n]"))
  // This port: without spaces, or each number on its own line.
  assert_true(!told("[{\"at\":[210.0,148.5]}]"))
  assert_true(
    !told("[\n  {\n    \"at\": [\n      210.0,\n      148.5\n    ]\n  }\n]"),
  )
  // Both in one text, numbers in a text only, and none.
  assert_true(!told("[\n  {\n    \"at\": [210.0, 148.5], \"b\": [1,2]\n  }\n]"))
  assert_true(!told("[\n  {\n    \"name\": \"[1.0, 2.0]\"\n  }\n]"))
  assert_true(!told("[]"))
}

///|
test "a drawing is marked by its id before its format" {
  let drawing : Json = {
    "format": "solidcraft-drawing/32",
    "id": "6tcv7gdfj9xde",
  }
  guard! marked(drawing) is Object(fields)
  assert_eq(fields.keys().collect(), ["id", "format"])
}
