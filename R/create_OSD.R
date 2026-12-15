# Create OSD data structures in inst/extdata

#' Create OSD Dataset
#'
#' @param ... not used
#' @param download _logical_. Download OSD Snapshot from OSDRegistry? Default: `TRUE`
#'
#' @return TRUE if successful
#' @export
create_OSD <- function(..., download = TRUE) {

  output_dir <- "inst/extdata/OSD"
  logfile <- file.path(output_dir, "OSD.log")

  logmsg(logfile, "Processing OSD data snapshot from OSDRegistry...")

  attempt <- try({

        if (download) {
          logmsg(logfile, "Downloading snapshot...")
          # Download OSDRegistry snapshot
          download_OSD(url = 'https://github.com/ncss-tech/OSDRegistry/releases/download/main/OSD-data-snapshot.zip')
        }

        # Do JSON parsing of sections
        res <- osd_to_json(logfile = logfile,
                           output_dir = output_dir)

        if (!all(res))
          logmsg(logfile, "ERROR: One or more OSDs failed to parse to JSON!")

        unlink("OSD", recursive = TRUE)

        # Optional: special scripts can be called from inst/scripts/OSD
        #  rpath <- list.files("inst/scripts/OSD/", ".*.R", full.names = TRUE)
        #
        # # Find each .R file (one or more for each part) and source them
        # lapply(rpath, function(filepath) {
        #   if (file.exists(filepath))
        #     source(filepath)
        # })

      })

  if (inherits(attempt, 'try-error')) {
    logmsg(logfile, "ERROR: %s", conditionMessage(attr(attempt, "condition")))
    return(FALSE)
  }

  logmsg(logfile, "Done!")
  return(TRUE)
}

#' Internal method for downloading OSDRegistry snapshot
#'
#' @description This is an internal method for downloading the latest snapshot (or sample ZIP) containing Official Series Description (OSD) text files in an alphabetical folder structure. These files are un-zipped and processed into JSON which is stored in \code{"inst/extdata/OSD"}
#'
#' @details Default path to OSD data snapshot is an "artifact" created by the \code{refresh-osd} workflow on the \href{https://github.com/ncss-tech/OSDRegistry}{OSDRegistry} GitHub Repository.
#'
#' The latest version of the snapshot can be downloaded as a ZIP file from this URL: \url{https://github.com/ncss-tech/OSDRegistry/releases/download/main/OSD-data-snapshot.zip}.
#'
#' Note: This is a ZIP file within a ZIP file where the internal ZIP file has a unique (weekly) date stamp.
#'
#' @param url Path to OSD Data Snapshot
#' @param ... Additional arguments to `curl::curl_download()`
#' @return TRUE if successful, try-error if download or parsing fails
#' @importFrom utils unzip
#' @importFrom utils tail
#' @importFrom curl curl_download
download_OSD <- function(url = NULL, ...) {
  if (is.null(url))
    url <- 'https://github.com/ncss-tech/OSDRegistry/releases/download/main/OSD-data-snapshot.zip'
  curl::curl_download(url, "OSD.zip", handle = .SKB_curl_handle(), ...)

  snapshot_source <- .read_OSD_snapshot_source("OSD.zip")
  github_env <- Sys.getenv("GITHUB_ENV", unset = "")
  if (nzchar(github_env)) {
    env_file <- file(github_env, open = "a")
    on.exit(close(env_file), add = TRUE)
    writeLines(paste0("OSD_SNAPSHOT_SOURCE=", snapshot_source),
               env_file, useBytes = TRUE)
  }

  outer_entries <- utils::unzip("OSD.zip", list = TRUE)$Name
  outer_entries <- outer_entries[outer_entries != "osd-snapshot-manifest.json"]
  utils::unzip("OSD.zip", files = outer_entries)
  file.remove('OSD.zip')
  wkzip <- list.files(pattern = "OSD_.*zip")
  unzip(wkzip)
  file.remove(wkzip)
  return(TRUE)
}

.read_OSD_snapshot_source <- function(archive_file) {
  entries <- utils::unzip(archive_file, list = TRUE)$Name
  manifest_entries <- entries[basename(entries) == "osd-snapshot-manifest.json"]

  if (!length(manifest_entries))
    return("source SHA unavailable (legacy snapshot)")
  if (length(manifest_entries) != 1L ||
      !identical(manifest_entries, "osd-snapshot-manifest.json")) {
    stop("OSD snapshot manifest must occur once at the outer archive root",
         call. = FALSE)
  }

  manifest_dir <- tempfile("osd-snapshot-manifest-")
  dir.create(manifest_dir)
  on.exit(unlink(manifest_dir, recursive = TRUE), add = TRUE)
  utils::unzip(archive_file, files = manifest_entries, exdir = manifest_dir)
  manifest_file <- file.path(manifest_dir, manifest_entries)

  manifest <- tryCatch(
    jsonlite::fromJSON(manifest_file, simplifyVector = FALSE),
    error = function(error) {
      stop("OSD snapshot manifest is invalid JSON: ",
           conditionMessage(error), call. = FALSE)
    }
  )

  if (!is.list(manifest) ||
      !identical(manifest$repository, "ncss-tech/OSDRegistry")) {
    stop("OSD snapshot manifest has an invalid repository identity",
         call. = FALSE)
  }

  commit_sha <- manifest$commit_sha
  if (!is.character(commit_sha) || length(commit_sha) != 1L ||
      is.na(commit_sha) || !grepl("^[[:xdigit:]]{40}$", commit_sha)) {
    stop("OSD snapshot manifest must contain a full 40-character commit_sha",
         call. = FALSE)
  }

  paste("source SHA:", commit_sha)
}

#' Validate OSD using NSSH standards
#'
#' @param logfile Path to log file
#' @param filepath Path to a single plain text file containing OSD narrative
#'
#' @return A nested list containing OSD structure for specified file path
#' @export
#' @importFrom stringi stri_trans_general
validateOSD <- function(logfile, filepath) {

  if (!file.exists(filepath))
    return(FALSE)

  raw <- scan(file = filepath,
              what = character(),
              sep = "\n", quiet = TRUE)

  raw <- stringi::stri_trans_general(raw, "Latin-ASCII")

  raw <- trimws(raw[trimws(raw) != ""])

  if (length(raw) == 0) {
    logmsg(logfile, "EMPTY OSD FILE: %s", filepath)
    return(FALSE)
  }

  ser.raw.idx <- grep("SERIES$", raw)[1]
  tax.raw.idx <- grep("TAXONOMIC CLASS[:]", raw)[1]
  brief.desc.idx <- which(1:length(raw) > ser.raw.idx &
                            1:length(raw) < tax.raw.idx)

  # capture any info between ALPHA SERIES and TAXONOMIC CLASS:
  if (length(brief.desc.idx) > 0) {
    brief.desc <- raw[brief.desc.idx]
    raw <- raw[-brief.desc.idx]
  } else {
    brief.desc <- NA
  }

  # this should be the last line in OSD
  raw.max.idx <- grep("^U\\. ?S\\. ?A\\.$", raw)

  if (length(raw.max.idx) == 0) {
    # if not present, take last line
    raw.max.idx <- length(raw)
  } else if (length(raw.max.idx) > 1) {
    # this shouldnt happen (but it does) -- duplicated OSD contents e.g. HEDVILLE
    logmsg(logfile, "DUPLICATE 'U.S.A.' END OF FILE MARKER: %s", filepath)
  }

  # handle only first instance where OSD is duplicated, remove NCSS/U.S.A lines
  raw <- raw[1:(raw.max.idx[1] - 1)]
  if (raw[length(raw)] == "National Cooperative Soil Survey") {
    raw <- raw[1:(length(raw) - 1)]
  }

  # CIANCIO uses these standalone title-case labels; avoid case-insensitive matching.
  title_case_section_headers <- c(
    "Type Location",
    "Range in Characteristics",
    "Competing Series",
    "Geographic Settings",
    "Geographically Associated Soils",
    "Drainage and Saturated Hydraulic Conductivity",
    "Use and Vegetation",
    "Distribution and Extent",
    "Soil Survey Region (SSR) Responsible",
    "Series Proposed",
    "Remarks"
  )
  is_title_case_section_header <- function(line) {
    line <- trimws(line)
    grepl("[:;]$", line) &&
      sub("[:;]$", "", line) %in% title_case_section_headers
  }

  # TODO: abstract and generalize these into rules
  legacy_header <- grepl(
    "^[A-Z '`][A-Z \\.'`]{2}[A-Z `']+.*|Ty[pic]+(al|fying)? ?[Pp]edon ?[:;\\-] ?.*|[A-Z]{3,}[:].*|\\(Colors are for",
    raw
  )
  x <- trimws(raw[legacy_header |
                    vapply(raw, is_title_case_section_header, logical(1))])

  if (length(x) != length(unique(x))) {
    # x is all sorts of "headers" based on what the above pattern is allowed to match
    # filter to just things that look like headers that would confuse the OSD parser
    # sometimes this includes stuff in the RIC/REMARKS/ADDITIONAL DATA and may be "ok"
    # though even OSDCheck/formatting is confused by such things (see HTML)
    x.sub <- x[grepl("^[A-Z][A-Z \\(\\)]+:", x)]
    if (length(x.sub) > 0 && length(x.sub) != length(unique(x.sub))) {
      dh <- table(x.sub)
      logmsg(logfile, "CHECK DUPLICATION OF HEADERS: %s [%s]", filepath,
             paste0(names(dh)[which(dh > 1)], collapse = ","))
    }
  }

  loc.idx <- grep("^LOCATION", x)[1]
  ser.idx <- grep("SERIES$", x)[1]
  lst.idx <- grep("SERIES ESTABLISHED[:]|SERIES ESTATLISHED[:]|SERIES PROPOSED[:]|ESTABLISHED SERIES[:]|PROPOSED SERIES[:]", x)
  lst.idx <- lst.idx[length(lst.idx)]

  # allow the last section to be remarks, additional data or diagnostic horizons and other features recognized
  rem.idx <- grep("REMARKS[:]|ADDITIONAL DATA[:]|DIAGNOSTIC HORIZONS AND OTHER FEATURES RECOGNIZED[:]|TABULAR SERIES DATA[:]", x)
  rem.idx <- sort(unique(c(rem.idx, which(trimws(x) %in% c("Remarks:", "Remarks;")))))
  rem.idx <- rem.idx[length(rem.idx)]

  if (length(rem.idx) == 0) {
    rem.idx <- lst.idx
  }

  # unable to locate location and series
  if (is.na(loc.idx) | is.na(ser.idx) | length(x) == 0) {
    logmsg(logfile, "CHECK LOCATION AND/OR SERIES: %s", filepath)
    return(FALSE)
  }

  if (length(rem.idx) == 0) {
    # these have some sort of malformed series status
    logmsg(logfile, "CHECK SECTION HEADINGS %s", filepath)
    rem.idx <- length(x)
  }

  # TODO: abstract and generalize these into rules
  markers <- trimws(sub("[:;].*$", "", x[(ser.idx + 1):rem.idx]))
  typical.idx <- grepl("ty[pic]+(al|fying) pedon", markers, ignore.case = TRUE)
  markers[typical.idx] <- trimws(sub("-.*$", "", markers[typical.idx]))
  marker_self1 <- trimws(unlist(strsplit(gsub("LOCATION +([A-Z .`']+) {2,}\\d?([A-Z\\+]+)", "\\1;\\2",
                                              x[loc.idx]), ";")))
  marker_self2 <- trimws(gsub("([A-Z .`']) SERIES", "\\1", x[ser.idx]))

  if (marker_self1[1] != marker_self2) {
    logmsg(logfile, "CHECK LINE 1 LOCATION: %s", filepath)

    # TODO: abstract and generalize these into rules
    # three series in California have established dates before the state
    marker_self1[1] <- trimws(gsub("[0-9]|/", "", marker_self1[1]))
    marker_self1 <- trimws(unlist(strsplit(gsub("LOCATION +([A-Z .`']+) {2,}\\d?([A-Z\\+]+)", "\\1;\\2", marker_self1[1]), ";")))

    # inconsistent location and series
    if (marker_self1[1] != marker_self2)
      marker_self1[1] <- marker_self2
  }

  # TODO: abstract and generalize these into rules
  # for now, just check that at least one valid state code is used (dput(datasets::state.abb)); check these against metadata
  all_states <- c("AS","PB","PR","VI","HT","PW","FM", c("AL", "AK", "AZ", "AR", "CA", "CO", "CT", "DE", "FL", "GA",
                                                        "HI", "ID", "IL", "IN", "IA", "KS", "KY", "LA", "ME", "MD", "MA",
                                                        "MI", "MN", "MS", "MO", "MT", "NE", "NV", "NH", "NJ", "NM", "NY",
                                                        "NC", "ND", "OH", "OK", "OR", "PA", "RI", "SC", "SD", "TN", "TX",
                                                        "UT", "VT", "VA", "WA", "WV", "WI", "WY"))
  n_states <- sum(unlist(lapply(all_states, function(x) sum(grepl(x, marker_self1[2])))))
  what_states <- paste0(unlist(sapply(all_states, function(x) x[grep(x, marker_self1[2])])), collapse = ",")

  if (n_states < 1) {
    # This is not invoked, given list of state and territory codes
    logmsg(logfile, "CHECK UNKNOWN STATE: %s", marker_self1[2])
  }

  # remove whole series name if used in header
  markheaders <- trimws(gsub(paste0("\\b", marker_self2, "\\b"), "", markers))
  matchheaders <- gsub("[[:space:]]+", " ", markheaders)

  # all section headers begin with capitals, and contain capitals up to the colon
  bad.idx <- grep("[a-z1-9]", matchheaders)
  title_case_idx <- which(matchheaders %in% title_case_section_headers)
  bad.idx <- setdiff(bad.idx, title_case_idx)

  # has typical pedon
  typ.idx <- grep("ty[pic]+(al|fying) pedon", matchheaders, ignore.case = TRUE)
  if (length(typ.idx) > 0) {
    if (any(typ.idx %in% bad.idx))
      bad.idx <- bad.idx[!(bad.idx %in% typ.idx)]
  }

  # TODO: abstract and generalize these into rules

  # these are non-canonical headers (with colons) that should be collapsed within RIC, REMARKS, etc
  bad.idx <- unique(c(bad.idx, grep("SAR|SLOPE|NAD83|MLRA[s(:]|NSTH 17|NOTES|NOTE", matchheaders)))

  if (length(bad.idx) > 0) {
    markheaders <- markheaders[-bad.idx]
    nu <- matchheaders[-bad.idx]
    keep <- !duplicated(nu)
    tst <- nu[keep]

    if (length(tst) != length(nu)) {
      logmsg(logfile, "CHECK DUPLICATE STANDARD SECTIONS: %s [%s]", filepath,
             paste0(names(table(nu))[table(nu) > 1], collapse = ","))
    }

    markheaders <- markheaders[keep]
    matchheaders <- tst
  }

  # dput(markheaders[markheaders != ""])

  # TODO: abstract and generalize these into rules

  normalize_header <- function(x) {
    x <- toupper(gsub("[^[:alnum:]]+", " ", x))
    trimws(gsub("[[:space:]]+", " ", x))
  }

  headerpatterns <- c("TAXONOMIC CLASS",
                      "TY[PIC]+(AL|FYING)? PEDON|SOIL PROFILE|REFERENCE PEDON",
                      "TYPE L[OC]{1,2}A?TION",
                      "RANGE.*CHARACTERISTIC|RANGE.*INDIVIDUAL HORIZONS",
                      "C[OP]?M[P]?E?TING SERIES",
                      "SETTING",
                      "ASSOCIATED",
                      "DRAINAGE|PERMEABILITY|HYDRAULIC",
                      "USE|VEGETATION",
                      "DISTRIBUTION|EXTENT",
                      "REGIONAL.*OFFICE|REGION.*RESPONSIBLE",
                      "ESTABLISHED|PROPOSED|SOURCE.*NAME|SERIES ESTABLI[SH]{1,2}E?D|SERIES ESTATLISHED",
                      "REMARKS|DIAGNOSTIC.*HORIZONS",
                      "ADDITIONAL.*DATA|TABULAR.*DATA")

  names(headerpatterns) <- c("TAXONOMIC CLASS",
                             "TYPICAL PEDON",
                             "TYPE LOCATION",
                             "RANGE IN CHARACTERISTICS",
                             "COMPETING SERIES",
                             "GEOGRAPHIC SETTING",
                             "GEOGRAPHICALLY ASSOCIATED SOILS",
                             "DRAINAGE AND PERMEABILITY",
                             "USE AND VEGETATION",
                             "DISTRIBUTION AND EXTENT",
                             "REGIONAL OFFICE",
                             "ORIGIN",
                             "REMARKS",
                             "ADDITIONAL DATA")

  section_headers <- which((grepl("^[A-Z][A-Z0-9 ().'`&/-]*[:;]", raw) |
                              grepl("^TY[PIC]+(AL|FYING)? PEDON\\b", raw, ignore.case = TRUE) |
                              vapply(raw, is_title_case_section_header, logical(1))) &
                             vapply(raw, function(line) {
                               line <- normalize_header(sub("[:;].*$", "", line))
                               any(vapply(headerpatterns, grepl, logical(1), x = line))
                             }, logical(1)))
  section_headers <- section_headers[!grepl(
    "^TYPICAL PEDON TAXONOMIC FEATURES\\b", raw[section_headers], ignore.case = TRUE
  )]

  headerorders <- lapply(seq_along(headerpatterns), function(i) {
    grep(headerpatterns[i], vapply(matchheaders, normalize_header, character(1)))
  })

  rez <- do.call('list', lapply(seq_along(headerorders), function(i) {

    parts <- headerorders[[i]]

    if (length(parts) == 0) {
      return(list(section = names(headerpatterns)[i],
                  content = NA))
    }

    if (length(parts) > 0) {
      lpart <- lapply(seq_along(parts), function(pii) {
        p <- parts[pii]
        idx_start <- grep(pattern = markheaders[p], x = raw, fixed = TRUE)

        if (length(idx_start) > 1) {
          idx_start <- idx_start[pii]
        }

        heading_start <- which(startsWith(trimws(raw), paste0(markheaders[p], ":")) |
                                 startsWith(trimws(raw), paste0(markheaders[p], ";")))
        if (length(heading_start) > 0) {
          idx_start <- if (length(heading_start) > 1) heading_start[pii] else heading_start
        }

        if (length(idx_start) == 0 || is.na(idx_start)) {
          idx_start <- grep(pattern = markheaders[p - 1], x = raw, fixed = TRUE)
        }

        idx_following <- section_headers[section_headers > idx_start]
        idx_new <- if (length(idx_following) > 0) {
          idx_following[1] - 1
        } else {
          length(raw)
        }

        idx_stop <- ifelse(test = (i == length(headerpatterns)),
                           yes = length(raw),
                           no =  idx_new)

        # # : when and why do these get invoked?
        if (length(idx_start) == 0 | length(idx_stop) == 0) {
          logmsg(logfile, "DEBUG: idx_start/idx_stop have length 0")
          return(list(section = markheaders[p],
                      content = NA))
        }

        if (is.na(idx_start) | is.na(idx_stop)) {
          logmsg(logfile, "DEBUG: idx_start/idx_stop are NA")
          return(list(section = markheaders[p],
                      content = NA))
        }

        if (names(headerpatterns)[i] == "TAXONOMIC CLASS" &&
            idx_stop < idx_start) {
          idx_stop <- idx_start
        }

        section_label <- markheaders[p]
        if (names(headerpatterns)[i] == "TYPICAL PEDON" &&
            grepl("^TYPICAL PEDON\\b", section_label, ignore.case = TRUE)) {
          section_label <- "TYPICAL PEDON"
        }

        return(list(section = section_label,
                    content = paste0(raw[unique(idx_start:idx_stop)], collapse = "\n")))
      })

      # TODO: resolve duplication with unique() to hide exact duplicates (common c/p error)
      lpartc <- Map('c', lpart)

      if (length(lpartc) > 0)
        return(as.list(apply(do.call(rbind, lpartc), 2, paste, collapse = " & ")))
    }
  }))

  names(rez) <- names(headerpatterns)
  rez2 <- c(list(SERIES = marker_self2,
                 STATUS = raw[loc.idx + 1],
                 BYREV = raw[loc.idx + 2],
                 REVDATE = raw[loc.idx + 3],
                 STATES = what_states,
                 OVERVIEW = paste0(brief.desc, collapse = "\n")),
            rez)

  rez2[is.na(names(rez2))] <- NULL

  typical <- rez2[["TYPICAL PEDON"]]
  auxiliary_patterns <- c(
    "(?:&[[:space:]]*|\\n[[:space:]]*)(?:[0-9]{1,2}/[0-9]{1,2}/[0-9]{2,4}[[:space:]]+[A-Z]{2,4}|[0-9]{1,2}/[0-9]{4}[[:space:]]+[A-Z]{2,4}|[A-Z]{2,4}[[:space:]]+in[[:space:]]+[0-9]{1,2}/[0-9]{4})[[:space:]]*:",
    "(?s)(?:&[[:space:]]*|\\n[[:space:]]*)NASIS[[:space:]]+DATA[[:space:]]+MAPUNIT[[:space:]]+ID[[:space:]]+[0-9]+\\b.*$",
    "(?s)(?:&[[:space:]]*|\\n[[:space:]]*)DIAGNOSTIC HORIZONS\\b.*$"
  )
  revision_notes <- character()

  extract_auxiliary_note <- function(value, pattern) {
    note_start <- regexpr(pattern, value, ignore.case = TRUE, perl = TRUE)
    if (note_start[1] < 1)
      return(NULL)

    remainder <- substr(value, note_start[1], nchar(value))
    next_heading <- regexpr("(?:&[[:space:]]*|\\n[[:space:]]*)TYPICAL PEDON\\b",
                            remainder, perl = TRUE)
    if (next_heading[1] > 0) {
      note <- substr(remainder, 1, next_heading[1] - 1)
      heading_start <- regexpr("TYPICAL PEDON\\b", remainder, perl = TRUE)
      clean_content <- substr(remainder, heading_start[1], nchar(remainder))
    } else {
      note <- remainder
      clean_content <- substr(value, 1, note_start[1] - 1)
    }

    note <- trimws(sub("^&[[:space:]]*", "", note))
    list(note = note, content = trimws(clean_content))
  }

  for (field in c("section", "content")) {
    value <- typical[[field]]
    if (is.character(value) && length(value) == 1 && !is.na(value)) {
      for (pattern in auxiliary_patterns) {
        note <- extract_auxiliary_note(value, pattern)
        if (!is.null(note)) {
          if (nzchar(note$note))
            revision_notes <- c(revision_notes, note$note)
          if (field == "content")
            value <- note$content
        }
      }
      if (field == "content")
        typical[[field]] <- value
    }
  }

  if (length(revision_notes) > 0) {
    typical[["section"]] <- "TYPICAL PEDON"
    remarks <- rez2[["REMARKS"]]
    remarks_content <- remarks[["content"]]
    for (note in unique(revision_notes)) {
      if (is.na(remarks_content)) {
        remarks_content <- note
      } else if (!grepl(note, remarks_content, fixed = TRUE)) {
        remarks_content <- paste(remarks_content, note, sep = "\n")
      }
    }
    remarks[["content"]] <- remarks_content
    rez2[["REMARKS"]] <- remarks
    rez2[["TYPICAL PEDON"]] <- typical
  }

  return(rez2)
}

#' Convert OSD plaintext to JSON using NSSH structural elements
#'
#' @param logfile Path to log file; default: \code{file.path(output_dir, "OSD/OSD.log")}
#' @param input_dir Default: \code{'OSD'}; files matching pattern are listed recursively
#' @param pattern Argument passed to \code{list.files} when \code{osd_files} is not specified
#' @param output_dir Default: \code{'inst/extdata/OSD'}; folder to create alphabetical folder structure with JSON files
#' @param osd_files Default \code{NULL}; Optional over-ride vector of file names for testing
#'
#' @return A logical vector equal in length to the number of input files.
#' @export
#' @importFrom jsonlite toJSON
osd_to_json <- function(logfile = file.path(output_dir, "OSD.log"),
                        input_dir = 'OSD',
                        pattern = "txt",
                        output_dir = "inst/extdata/OSD",
                        osd_files = NULL) {

  if (!is.null(osd_files)) {
    all_osds <- osd_files
  } else {
    all_osds <- list.files(input_dir, pattern = pattern,
                           full.names = TRUE, recursive = TRUE)
  }

  res <- sapply(1:length(all_osds), function(i) {
    filepath <- all_osds[[i]]
    logmsg(logfile, " - %s", filepath)

    x <- validateOSD(logfile, filepath)

    if (is.logical(x)) {
      if (!x) return(FALSE)
    }

    parsed.OSD <- .doParseOSD(x, logfile, filepath)

    # SPC-style components from parseOSD returned as nested data.frames in JSON
    x$SITE <- I(list(parsed.OSD$`site-data`))
    x$HORIZONS <- I(list(parsed.OSD$`hz-data`))

    fld <- file.path(output_dir, substr(x$SERIES, 1, 1))

    if (!dir.exists(fld))
      dir.create(fld, showWarnings = FALSE, recursive = TRUE)

    fn <- gsub("\\.txt", "\\.json", basename(all_osds[[i]]))

    write(jsonlite::toJSON(x, pretty = TRUE, auto_unbox = TRUE, na = 'string'), file = file.path(fld, fn))
    return(TRUE)
  })
  names(res) <- all_osds
  return(res)
}
