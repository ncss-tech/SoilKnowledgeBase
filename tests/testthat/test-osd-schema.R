test_that("the OSD v1 schema accepts its populated contract and AJV 2020-12 behavior", {
  schema <- system.file("schema", "osd-v1.schema.json", package = "SoilKnowledgeBase")
  fixture <- test_path("fixtures", "osd-v1.json")
  payload <- jsonlite::read_json(fixture, simplifyVector = FALSE)

  expect_true(jsonvalidate::json_validate(fixture, schema, engine = "ajv"))

  no_horizons <- payload
  no_horizons$HORIZONS <- list()
  expect_true(jsonvalidate::json_validate(
    jsonlite::toJSON(no_horizons, auto_unbox = TRUE, null = "null"),
    schema, engine = "ajv"
  ))

  no_extensions <- payload
  no_extensions$EXTENSIONS <- NULL
  expect_true(jsonvalidate::json_validate(
    jsonlite::toJSON(no_extensions, auto_unbox = TRUE, null = "null"),
    schema, engine = "ajv"
  ))

  sentinel <- payload
  sentinel$HORIZONS[[1]]$pH <- "NA"
  expect_true(jsonvalidate::json_validate(
    jsonlite::toJSON(sentinel, auto_unbox = TRUE, null = "null"),
    schema, engine = "ajv"
  ))
})

test_that("the OSD v1 schema rejects malformed core data and admits arbitrary extensions", {
  schema <- system.file("schema", "osd-v1.schema.json", package = "SoilKnowledgeBase")
  payload <- jsonlite::read_json(test_path("fixtures", "osd-v1.json"), simplifyVector = FALSE)
  valid <- function(x) jsonvalidate::json_validate(
    jsonlite::toJSON(x, auto_unbox = TRUE, null = "null"),
    schema, engine = "ajv"
  )

  missing <- payload
  missing$SERIES <- NULL
  expect_false(valid(missing))

  wrong_site <- payload
  wrong_site$SITE <- list(payload$SITE)
  expect_false(valid(wrong_site))

  wrong_horizons <- payload
  wrong_horizons$HORIZONS <- list(list(payload$HORIZONS[[1]]))
  expect_false(valid(wrong_horizons))

  numeric_null <- payload
  numeric_null <- jsonlite::toJSON(numeric_null, auto_unbox = TRUE, null = "null")
  numeric_null <- sub('"top":0', '"top":null', numeric_null, fixed = TRUE)
  expect_false(jsonvalidate::json_validate(numeric_null, schema, engine = "ajv"))

  invalid_numeric <- payload
  invalid_numeric$HORIZONS[[1]]$top <- "deep"
  expect_false(valid(invalid_numeric))

  unknown_core <- payload
  unknown_core$UNDECLARED <- "not allowed"
  expect_false(valid(unknown_core))

  payload$EXTENSIONS$anything <- list(TRUE, NULL, list(value = "ok"))
  expect_true(valid(payload))
})

test_that("the OSD v1 schema is shipped as an installed package resource", {
  schema <- system.file("schema", "osd-v1.schema.json", package = "SoilKnowledgeBase")
  expect_true(nzchar(schema))
  expect_true(file.exists(schema))
})
