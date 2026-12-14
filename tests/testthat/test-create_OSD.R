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

test_that("exact title-case section headers split CIANCIO-style records", {
  tf <- tempfile(fileext = ".txt")
  on.exit(unlink(c(tf, "title_case_osd_test.log")), add = TRUE)
  writeLines(c(
    "CIANCIO",
    "Established Series",
    "Rev. 1/2010",
    "LOCATION: CO",
    "CIANCIO SERIES",
    "TAXONOMIC CLASS: Fine-loamy, mixed, active",
    "Typical Pedon:",
    "Ciancio loam in an urban park.",
    "A--0 to 12 cm; loam; clear boundary.",
    "The Type Location: this sentence is not a section header.",
    "Type Location:",
    "Denver County, CO",
    "Range in Characteristics:",
    "Hue--10YR",
    "Series Proposed:",
    "Denver County, CO 2025",
    "Remarks:",
    "Typical Pedon Taxonomic Features:",
    "Ochric epipedon--0 to 12 centimeters (^A horizon)",
    "U.S.A."
  ), tf)

  parsed <- validateOSD("title_case_osd_test.log", tf)
  typical <- parsed[["TYPICAL PEDON"]][["content"]]
  remarks <- parsed[["REMARKS"]][["content"]]
  horizons <- SoilKnowledgeBase:::.extractHzData(strsplit(typical, "\n")[[1]])

  expect_true(grepl("The Type Location: this sentence", typical, fixed = TRUE))
  expect_true(grepl("Denver County, CO", parsed[["TYPE LOCATION"]][["content"]],
                    fixed = TRUE))
  expect_true(grepl("Hue--10YR", parsed[["RANGE IN CHARACTERISTICS"]][["content"]],
                    fixed = TRUE))
  expect_true(grepl("Typical Pedon Taxonomic Features:", remarks, fixed = TRUE))
  expect_equal(nrow(horizons), 1)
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

test_that("validateOSD recognizes colonless typical pedon headings", {
  tf <- tempfile(fileext = ".txt")
  on.exit(unlink(c(tf, "colonless_pedon_test.log")), add = TRUE)
  writeLines(c(
    "ALIAS",
    "Established Series",
    "Rev. 1/2010",
    "LOCATION: TX",
    "ALIAS SERIES",
    "TAXONOMIC CLASS: Fine-loamy, mixed, active",
    "TYPICAL PEDON Alias loam, 1 percent slope.",
    "A--0 to 10 cm; loam; clear boundary.",
    "TYPE LOCATION: Somewhere",
    "SERIES ESTABLISHED: 1970",
    "U.S.A."
  ), tf)

  parsed <- validateOSD("colonless_pedon_test.log", tf)

  expect_false(grepl("TYPICAL PEDON", parsed[["TAXONOMIC CLASS"]][["content"]]))
  expect_true(grepl("TYPICAL PEDON Alias loam", parsed[["TYPICAL PEDON"]][["content"]]))
})

test_that("all-caps typical pedon headings without colons use the canonical section", {
  tf <- tempfile(fileext = ".txt")
  on.exit(unlink(c(tf, "all_caps_pedon_test.log")), add = TRUE)
  heading <- "TYPICAL PEDON Bagtown cobbly loam, on a west facing aspect."
  writeLines(c(
    "ALIAS",
    "Established Series",
    "Rev. 1/2010",
    "LOCATION: MD",
    "ALIAS SERIES",
    "TAXONOMIC CLASS: Coarse-loamy, siliceous, semiactive",
    heading,
    "Oi -- 0 to 3 inches; leaf and twig matter.",
    "TYPE LOCATION: Somewhere",
    "SERIES ESTABLISHED: 1970",
    "U.S.A."
  ), tf)

  parsed <- validateOSD("all_caps_pedon_test.log", tf)

  expect_equal(parsed[["TYPICAL PEDON"]][["section"]], "TYPICAL PEDON")
  expect_true(grepl(heading, parsed[["TYPICAL PEDON"]][["content"]], fixed = TRUE))
  expect_false(grepl(heading, parsed[["TAXONOMIC CLASS"]][["content"]], fixed = TRUE))
})

test_that("typical-pedon revision notes go to remarks, not horizon parsing", {
  tf <- tempfile(fileext = ".txt")
  on.exit(unlink(c(tf, "pedon_revision_test.log")), add = TRUE)
  revision <- "RRH in 3/2007: Typical pedon revision: A--10 to 20 cm; clay."
  writeLines(c(
    "ALIAS",
    "Established Series",
    "Rev. 1/2010",
    "LOCATION: TX",
    "ALIAS SERIES",
    "TAXONOMIC CLASS: Fine-loamy, mixed, active",
    "TYPICAL PEDON: Alias loam, 1 percent slope.",
    paste0("A--0 to 10 cm; loam; clear boundary. & ", revision),
    "REMARKS: Diagnostic horizons recognized.",
    "SERIES ESTABLISHED: 1970",
    "U.S.A."
  ), tf)

  parsed <- validateOSD("pedon_revision_test.log", tf)
  typical <- parsed[["TYPICAL PEDON"]][["content"]]
  remarks <- parsed[["REMARKS"]][["content"]]
  horizons <- SoilKnowledgeBase:::.extractHzData(strsplit(typical, "\n")[[1]])

  expect_false(grepl("RRH in 3/2007", typical, fixed = TRUE))
  expect_true(grepl(revision, remarks, fixed = TRUE))
  expect_equal(nrow(horizons), 1)
})

test_that("typical-pedon revision headings preserve the narrative", {
  tf <- tempfile(fileext = ".txt")
  on.exit(unlink(c(tf, "pedon_revision_heading_test.log")), add = TRUE)
  revision <- "10/12/2006 RRH: Typical pedon revision."
  writeLines(c(
    "ALIAS",
    "Established Series",
    "Rev. 1/2010",
    "LOCATION: TX",
    "ALIAS SERIES",
    "TAXONOMIC CLASS: Fine-loamy, mixed, active",
    paste0("TYPICAL PEDON & ", revision),
    "TYPICAL PEDON: Alias loam, 1 percent slope.",
    "A--0 to 10 cm; loam; clear boundary.",
    "REMARKS: Diagnostic horizons recognized.",
    "SERIES ESTABLISHED: 1970",
    "U.S.A."
  ), tf)

  parsed <- validateOSD("pedon_revision_heading_test.log", tf)
  typical <- parsed[["TYPICAL PEDON"]]
  remarks <- parsed[["REMARKS"]][["content"]]

  expect_equal(typical[["section"]], "TYPICAL PEDON")
  expect_true(grepl("Alias loam", typical[["content"]], fixed = TRUE))
  expect_false(grepl(revision, typical[["content"]], fixed = TRUE))
  expect_true(grepl(revision, remarks, fixed = TRUE))
})

test_that("NASIS data mapunit notes are assigned to remarks", {
  tf <- tempfile(fileext = ".txt")
  on.exit(unlink(c(tf, "nasis_pedon_note_test.log")), add = TRUE)
  note <- "NASIS Data Mapunit ID 123 represents the typical pedon."
  writeLines(c(
    "ALIAS",
    "Established Series",
    "Rev. 1/2010",
    "LOCATION: TX",
    "ALIAS SERIES",
    "TAXONOMIC CLASS: Fine-loamy, mixed, active",
    paste0("TYPICAL PEDON & ", note),
    "TYPICAL PEDON: Alias loam, 1 percent slope.",
    "A--0 to 10 cm; loam; clear boundary.",
    paste0("REMARKS: ", note),
    "SERIES ESTABLISHED: 1970",
    "U.S.A."
  ), tf)

  parsed <- validateOSD("nasis_pedon_note_test.log", tf)
  typical <- parsed[["TYPICAL PEDON"]]
  remarks <- parsed[["REMARKS"]][["content"]]

  expect_equal(typical[["section"]], "TYPICAL PEDON")
  expect_true(grepl("Alias loam", typical[["content"]], fixed = TRUE))
  expect_false(grepl(note, typical[["content"]], fixed = TRUE))
  expect_equal(lengths(regmatches(remarks, gregexpr(note, remarks, fixed = TRUE))), 1L)
})

test_that("diagnostic-horizon remarks are not parsed as typical-pedon horizons", {
  tf <- tempfile(fileext = ".txt")
  on.exit(unlink(c(tf, "diagnostic_remarks_test.log")), add = TRUE)
  diagnostic <- paste(
    "DIAGNOSTIC HORIZONS & FEATURES recognized in the typical pedon are:",
    "Paralithic contact - weathered bedrock at a depth of 10 inches.",
    sep = "\n"
  )
  writeLines(c(
    "ALIAS",
    "Established Series",
    "Rev. 1/2010",
    "LOCATION: NC",
    "ALIAS SERIES",
    "TAXONOMIC CLASS: Fine, mixed, active",
    "TYPICAL PEDON: Alias loam.",
    "Cr--0 to 10 inches; hard bedrock.",
    strsplit(diagnostic, "\n")[[1]],
    "TYPE LOCATION: Somewhere",
    "SERIES ESTABLISHED: 1970",
    "U.S.A."
  ), tf)

  parsed <- validateOSD("diagnostic_remarks_test.log", tf)
  typical <- parsed[["TYPICAL PEDON"]][["content"]]
  remarks <- parsed[["REMARKS"]][["content"]]
  horizons <- SoilKnowledgeBase:::.extractHzData(strsplit(typical, "\n")[[1]])

  expect_false(grepl("DIAGNOSTIC HORIZONS", typical, fixed = TRUE))
  expect_true(grepl(diagnostic, remarks, fixed = TRUE))
  expect_equal(nrow(horizons), 1)
})

test_that("remarks retain Typical Pedon Taxonomic Features content", {
  tf <- tempfile(fileext = ".txt")
  on.exit(unlink(c(tf, "remarks_taxonomic_features_test.log")), add = TRUE)
  remarks <- c(
    "REMARKS:",
    "Typical Pedon Taxonomic Features:",
    "Fluidity--Moderately fluid or more from 14 to 200 centimeters",
    "Taxonomic Version: Keys to Soil Taxonomy, Thirteenth Edition, 2022",
    "Other: Named after amphibious tractors."
  )
  writeLines(c(
    "ALIAS",
    "Established Series",
    "Rev. 1/2010",
    "LOCATION: TX",
    "ALIAS SERIES",
    "TAXONOMIC CLASS: Fine-loamy, mixed, active",
    remarks,
    "TYPE LOCATION: Somewhere",
    "SERIES ESTABLISHED: 1970",
    "U.S.A."
  ), tf)

  parsed <- validateOSD("remarks_taxonomic_features_test.log", tf)

  expect_true(all(vapply(remarks, grepl, logical(1),
                         x = parsed[["REMARKS"]][["content"]], fixed = TRUE)))
})

test_that("validateOSD recognizes reviewed heading aliases without rewriting labels", {
  cases <- data.frame(
    heading = c("COMPETING   SERIES", "CPMPETING SERIES", "CMPETING SERIES",
                "TYPE  LOCATION", "TYPE LCOATION", "TYPE LOATION",
                "RANGE IN CHARACTERISTIC",
                "RANGE CHARACTERISTIC", "SOIL SURVEY REGION (SSR) RESPONSIBLE",
                "GEOGRAPHICALLY ASSOCIATED", "SETTING", "Typifying Pedon",
                "SERIES ESTABLIHSED", "SERIES ESTABLISED"),
    section = c("COMPETING SERIES", "COMPETING SERIES", "COMPETING SERIES",
                "TYPE LOCATION", "TYPE LOCATION", "TYPE LOCATION",
                "RANGE IN CHARACTERISTICS",
                "RANGE IN CHARACTERISTICS", "REGIONAL OFFICE",
                "GEOGRAPHICALLY ASSOCIATED SOILS", "GEOGRAPHIC SETTING",
                "TYPICAL PEDON", "ORIGIN", "ORIGIN"),
    content = paste("alias content", seq_len(14)),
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

test_that("validateOSD recognizes reviewed series-establishment spelling", {
  tf <- tempfile(fileext = ".txt")
  on.exit(unlink(c(tf, "series_estatlished_test.log")), add = TRUE)
  writeLines(c(
    "ALIAS",
    "Established Series",
    "Rev. 1/2010",
    "LOCATION: OK",
    "ALIAS SERIES",
    "TAXONOMIC CLASS: Fine-loamy, mixed, active",
    "SERIES ESTATLISHED: Sequoyah County, Oklahoma; 1970.",
    "REMARKS: No additional data.",
    "U.S.A."
  ), tf)

  parsed <- validateOSD("series_estatlished_test.log", tf)

  expect_true(grepl("SERIES ESTATLISHED", parsed[["ORIGIN"]][["content"]],
                    fixed = TRUE))
  expect_false(grepl("SERIES ESTATLISHED", parsed[["REMARKS"]][["content"]],
                     fixed = TRUE))
})

test_that("ampersand-joined headings delimit canonical sections", {
  tf <- tempfile(fileext = ".txt")
  on.exit(unlink(c(tf, "combined_heading_test.log")), add = TRUE)
  writeLines(c(
    "ALIAS",
    "Established Series",
    "Rev. 1/2010",
    "LOCATION: TX",
    "ALIAS SERIES",
    "TAXONOMIC CLASS: Fine-loamy, mixed, active",
    "DRAINAGE CLASS & PERMEABILITY: Poorly drained. & PERMEABILITY: Slow.",
    "USE & VEGETATION: Used for hay. & VEGETATION: Native grasses.",
    "DISTRIBUTION & EXTENT: Coastal Plain. & EXTENT: Broad.",
    "SERIES ESTABLISHED: 1970",
    "ADDITIONAL DATA & TABULAR SERIES DATA: Lab data available.",
    "U.S.A."
  ), tf)

  parsed <- validateOSD("combined_heading_test.log", tf)

  expect_true(grepl("Poorly drained", parsed[["DRAINAGE AND PERMEABILITY"]][["content"]]))
  expect_false(grepl("Used for hay", parsed[["DRAINAGE AND PERMEABILITY"]][["content"]]))
  expect_true(grepl("Used for hay", parsed[["USE AND VEGETATION"]][["content"]]))
  expect_false(grepl("Coastal Plain", parsed[["USE AND VEGETATION"]][["content"]]))
  expect_true(grepl("Coastal Plain", parsed[["DISTRIBUTION AND EXTENT"]][["content"]]))
  expect_false(grepl("Lab data available", parsed[["DISTRIBUTION AND EXTENT"]][["content"]]))
  expect_true(grepl("Lab data available", parsed[["ADDITIONAL DATA"]][["content"]]))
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

