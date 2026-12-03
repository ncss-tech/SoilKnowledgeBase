test_that("osd_to_json works", {
  # setwd("~/workspace/SoilKnowledgeBase/tests/testthat")

  # set pseudorandom seed for consistently random results
  set.seed(123)

  # list OSD .txt files
  testfiles <- na.omit(list.files("OSD",
                             recursive = TRUE,
                             full.names = TRUE))

  # skip if files do not exist
  skip_if_not(length(testfiles) > 0)

  # testfiles <- sort(sample(testfiles, size = 1000))

  osd_result <- osd_to_json(logfile = "test.log",
                            osd_files = testfiles)

  # expect they all run without error (does not validate contents)
  expect_true(all(unlist(osd_result)))
})

test_that("validateOSD handles empty files safely", {
  tf <- tempfile(fileext = ".txt")
  on.exit(unlink(c(tf, "empty_test.log")), add = TRUE)

  # completely empty file
  file.create(tf)
  expect_false(validateOSD("empty_test.log", tf))

  # file with only whitespace and empty lines
  writeLines(c("   ", "", "\t", "  \n "), tf)
  expect_false(validateOSD("empty_test.log", tf))

  # osd_to_json handles empty file in file list gracefully
  res <- osd_to_json(logfile = "empty_test.log", osd_files = tf, output_dir = tempdir())
  expect_false(unname(res[1]))
})

test_that("validateOSD keeps following section content out of empty drainage", {
  tf <- tempfile(fileext = ".txt")
  on.exit(unlink(c(tf, "section_test.log")), add = TRUE)
  writeLines(c(
    "ADEN",
    "Established Series",
    "Rev. 1/2010",
    "LOCATION: TX",
    "ADEN SERIES",
    "TAXONOMIC CLASS: Fine-loamy, mixed, active",
    "GEOGRAPHICAL SETTING: The series occurs on uplands.",
    "GEOGRAPHICALLY ASSOCIATED SOILS:",
    "The well drained Bermudian soils occur nearby, are shallow to bedrock.  DRAINAGE AND PERMEABILITY:  Poorly drained.  Slow runoff and slow internal drainage.",
    "DRAINAGE AND PERMEABILITY:",
    "USE AND VEGETATION:",
    "SERIES ESTABLISHED: 1970",
    "U.S.A."
  ), tf)

  parsed <- validateOSD("section_test.log", tf)
  expect_type(parsed, "list")
  drainage <- parsed[["DRAINAGE AND PERMEABILITY"]][["content"]]
  associated <- parsed[["GEOGRAPHICALLY ASSOCIATED SOILS"]][["content"]]

  expect_false(grepl("well drained", drainage, ignore.case = TRUE))
  expect_false(grepl("Poorly drained", drainage, ignore.case = TRUE))
  expect_true(grepl("well drained", associated, ignore.case = TRUE))
})

test_that("validateOSD recognizes reviewed heading aliases without rewriting labels", {
  cases <- data.frame(
    heading = c("COMPETING   SERIES", "CPMPETING SERIES", "TYPE  LOCATION",
                "TYPE LCOATION", "RANGE IN CHARACTERISTIC",
                "RANGE CHARACTERISTIC", "SOIL SURVEY REGION (SSR) RESPONSIBLE",
                "GEOGRAPHICALLY ASSOCIATED", "Typifying Pedon"),
    section = c("COMPETING SERIES", "COMPETING SERIES", "TYPE LOCATION",
                "TYPE LOCATION", "RANGE IN CHARACTERISTICS",
                "RANGE IN CHARACTERISTICS", "REGIONAL OFFICE",
                "GEOGRAPHICALLY ASSOCIATED SOILS", "TYPICAL PEDON"),
    content = paste("alias content", seq_len(9)),
    stringsAsFactors = FALSE
  )

  for (i in seq_len(nrow(cases))) {
    tf <- tempfile(fileext = ".txt")
    writeLines(c(
      "ALIAS",
      "Established Series",
      "Rev. 1/2010",
      "LOCATION: TX",
      "ALIAS SERIES",
      "TAXONOMIC CLASS: Fine-loamy, mixed, active",
      paste0(cases$heading[i], ": ", cases$content[i]),
      "SERIES ESTABLISHED: 1970",
      "U.S.A."
    ), tf)
    parsed <- validateOSD("alias_test.log", tf)
    on.exit(unlink(c(tf, "alias_test.log")), add = TRUE)

    section <- parsed[[cases$section[i]]]
    expect_true(cases$section[i] %in% names(parsed))
    expect_true(grepl(cases$heading[i], section$content, fixed = TRUE),
                info = cases$heading[i])
    expect_true(grepl(cases$content[i], section$content, fixed = TRUE),
                info = cases$heading[i])
  }
})

test_that("SOURCE OF NAME supplements established origin content", {
  tf <- tempfile(fileext = ".txt")
  on.exit(unlink(c(tf, "origin_test.log")), add = TRUE)
  writeLines(c(
    "ALIAS",
    "Established Series",
    "Rev. 1/2010",
    "LOCATION: TX",
    "ALIAS SERIES",
    "TAXONOMIC CLASS: Fine-loamy, mixed, active",
    "SERIES ESTABLISHED: 1970",
    "SOURCE OF NAME: Named for the nearby creek.",
    "SERIES ESTABLISHED: 1970",
    "U.S.A."
  ), tf)

  parsed <- validateOSD("origin_test.log", tf)
  origin <- parsed[["ORIGIN"]][["content"]]
  expect_true(grepl("SOURCE OF NAME: Named for the nearby creek.", origin, fixed = TRUE))
  expect_true(grepl("SERIES ESTABLISHED: 1970", origin, fixed = TRUE))
})

