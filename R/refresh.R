# refresh.R
#' Refresh the entire SoilKnowledgeBase inst/extdata/ folder 
#' 
#' @description This method calls all functions defined in the SoilKnowledgeBase package with the prefix \code{create_} in the function name. 
#'
#' @param ... Arguments passed to \code{parse_nssh_index} or similar index-creating methods
#'
#' @return TRUE if all \code{create_} functions returned TRUE. 
#' @export
refresh <- function(...) {
  
  exportfn_sub <- get_create_functions()
  logfile <- file.path("inst", "extdata", "refresh.log")
  dir.create(dirname(logfile), recursive = TRUE, showWarnings = FALSE)
  writeLines(
    sprintf("Refresh started: %s", format(Sys.time(), tz = "UTC", usetz = TRUE)),
    logfile
  )

  res <- try(lapply(exportfn_sub, function(x) {
    .run_refresh_component(x, function() get(x)(...), logfile)
  }))
  
  if (!is.list(res))
     if (inherits(res, 'try-error'))
        return(FALSE)
  
  return(res)
}

.run_refresh_component <- function(name, refresh_fn, logfile) {
  started <- proc.time()[["elapsed"]]
  logmsg(logfile, "START: %s", name)

  result <- tryCatch(
    refresh_fn(),
    error = function(error) {
      elapsed <- proc.time()[["elapsed"]] - started
      logmsg(
        logfile,
        "ERROR: %s after %.3f seconds: %s",
        name,
        elapsed,
        conditionMessage(error)
      )
      stop(error)
    }
  )

  elapsed <- proc.time()[["elapsed"]] - started
  status <- if (isTRUE(result)) {
    "TRUE"
  } else if (identical(result, FALSE)) {
    "FALSE"
  } else {
    paste0("non-TRUE (", paste(class(result), collapse = "/"), ")")
  }
  logmsg(logfile, "RESULT: %s returned %s in %.3f seconds", name, status, elapsed)
  result
}

#' Get \code{create_} functions used to build SoilKnowledgeBase
#'
#' @return A vector of functions with \code{create_} prefix in name
#' @export
get_create_functions <- function() {
  
  require(SoilKnowledgeBase)
  
  exportfn <- ls('package:SoilKnowledgeBase')
  exportfn[grepl("^create_.*", exportfn)]
  
}
