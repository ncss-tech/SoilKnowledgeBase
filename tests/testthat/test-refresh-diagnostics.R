test_that("refresh component log records the result and elapsed time", {
  logfile <- tempfile()

  result <- SoilKnowledgeBase:::.run_refresh_component(
    "create_fixture",
    function() FALSE,
    logfile
  )

  expect_false(result)
  log <- paste(readLines(logfile), collapse = "\n")
  expect_match(log, "START: create_fixture")
  expect_match(log, "RESULT: create_fixture returned FALSE in [0-9.]+ seconds")
})

test_that("refresh component log records and rethrows errors", {
  logfile <- tempfile()

  expect_error(
    SoilKnowledgeBase:::.run_refresh_component(
      "create_fixture",
      function() stop("fixture failure"),
      logfile
    ),
    "fixture failure"
  )

  log <- paste(readLines(logfile), collapse = "\n")
  expect_match(log, "ERROR: create_fixture after [0-9.]+ seconds: fixture failure")
})
