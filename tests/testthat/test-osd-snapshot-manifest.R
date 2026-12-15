make_osd_snapshot_archive <- function(directory, manifest = NULL) {
  build_dir <- file.path(directory, "build")
  dir.create(file.path(build_dir, "OSD", "A"), recursive = TRUE)
  writeLines("snapshot fixture", file.path(build_dir, "OSD", "A", "ALPHA.txt"))

  original_dir <- setwd(build_dir)
  on.exit(setwd(original_dir), add = TRUE)
  utils::zip("OSD_2026-12-15.zip", files = "OSD/A/ALPHA.txt")
  archive_files <- "OSD_2026-12-15.zip"
  if (!is.null(manifest)) {
    writeLines(manifest, "osd-snapshot-manifest.json")
    archive_files <- c(archive_files, "osd-snapshot-manifest.json")
  }

  archive <- file.path(directory, "OSD-data-snapshot.zip")
  utils::zip(archive, files = archive_files)
  archive
}

snapshot_file_url <- function(path) {
  paste0("file:///", normalizePath(path, winslash = "/", mustWork = TRUE))
}

with_snapshot_download <- function(directory, code) {
  original_dir <- setwd(directory)
  on.exit(setwd(original_dir), add = TRUE)

  old_github_env <- Sys.getenv("GITHUB_ENV", unset = NA_character_)
  env_file <- file.path(directory, "github-env")
  Sys.setenv(GITHUB_ENV = env_file)
  on.exit({
    if (is.na(old_github_env))
      Sys.unsetenv("GITHUB_ENV")
    else
      Sys.setenv(GITHUB_ENV = old_github_env)
  }, add = TRUE)

  force(code)
}

test_that("download_OSD reports and extracts a manifest-backed snapshot", {
  directory <- tempfile("osd-snapshot-valid-")
  dir.create(directory)
  on.exit(unlink(directory, recursive = TRUE), add = TRUE)
  commit_sha <- "0123456789abcdef0123456789abcdef01234567"
  archive <- make_osd_snapshot_archive(
    directory,
    sprintf('{"repository":"ncss-tech/OSDRegistry","commit_sha":"%s"}',
            commit_sha)
  )

  with_snapshot_download(directory, {
    expect_true(SoilKnowledgeBase:::download_OSD(snapshot_file_url(archive)))
    expect_true(file.exists(file.path("OSD", "A", "ALPHA.txt")))
    expect_equal(readLines(file.path("OSD", "A", "ALPHA.txt")), "snapshot fixture")
    expect_false(file.exists("osd-snapshot-manifest.json"))
    expect_match(readLines("github-env"), paste0("OSD_SNAPSHOT_SOURCE=source SHA: ", commit_sha))
  })
})

test_that("download_OSD preserves legacy snapshots and reports unavailable SHA", {
  directory <- tempfile("osd-snapshot-legacy-")
  dir.create(directory)
  on.exit(unlink(directory, recursive = TRUE), add = TRUE)
  archive <- make_osd_snapshot_archive(directory)

  with_snapshot_download(directory, {
    expect_true(SoilKnowledgeBase:::download_OSD(snapshot_file_url(archive)))
    expect_true(file.exists(file.path("OSD", "A", "ALPHA.txt")))
    expect_match(readLines("github-env"),
                 "OSD_SNAPSHOT_SOURCE=source SHA unavailable \\(legacy snapshot\\)")
  })
})

test_that("download_OSD rejects a present invalid snapshot manifest", {
  invalid_manifests <- list(
    list(
      '{"repository":"ncss-tech/OSDRegistry","commit_sha":"not-a-full-sha"}',
      "full 40-character commit_sha"
    ),
    list(
      '{"repository":"other/registry","commit_sha":"0123456789abcdef0123456789abcdef01234567"}',
      "invalid repository identity"
    ),
    list('{"repository":', "invalid JSON")
  )

  for (case in invalid_manifests) {
    directory <- tempfile("osd-snapshot-invalid-")
    dir.create(directory)
    on.exit(unlink(directory, recursive = TRUE), add = TRUE)
    archive <- make_osd_snapshot_archive(directory, case[[1]])

    with_snapshot_download(directory, {
      expect_error(
        SoilKnowledgeBase:::download_OSD(snapshot_file_url(archive)),
        case[[2]]
      )
    })
  }
})
