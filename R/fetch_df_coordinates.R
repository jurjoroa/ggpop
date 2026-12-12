#' Fetches the `df_coordinates_final` Dataset
#'
#' Downloads and caches the `df_coordinates_final` dataset if it is not already cached locally.
#' This function ensures that the dataset is downloaded only once and loaded into memory
#' without cluttering the global environment. The dataset is stored in a package-specific
#' cache directory and retrieved efficiently for subsequent uses.
#'
#' @importFrom utils download.file
#'
#' @return A data frame containing the `df_coordinates_final` dataset.
#' @details
#' The dataset is downloaded from GitHub
#' The file is cached in a directory specific to the package, which is determined
#' using \code{\link[tools]{R_user_dir}}. If the dataset is already cached, it will
#' be loaded directly from the cache instead of downloading again.
#'
#' @section Running without internet access:
#' A Shiny server, a container or a locked-down machine may not be able to
#' reach GitHub. Set \code{options(ggpop.cache_dir = "<folder>")} to choose the
#' folder the file is read from and saved to. Download
#' \code{df_coordinates_final_10_1000.rda} once, ship it in that folder (for
#' example inside your Shiny app directory), and \code{geom_pop()} never needs
#' the network. If the download fails or does not return the data, the function
#' stops with an error of class \code{ggpop_download_error} that names the file
#' and this option, and caches nothing. A cached file that cannot be read is
#' removed and downloaded again.
#'
#' @examples
#' \donttest{
#' df <- fetch_df_coordinates()
#' head(df)
#' }
#'
#' @export

fetch_df_coordinates <- function() {
  cache_dir <- getOption("ggpop.cache_dir", NULL)

  if (!is.null(cache_dir)) {
    dir.create(cache_dir, showWarnings = FALSE, recursive = TRUE)
  } else if (identical(Sys.getenv("NOT_CRAN"), "true")) {
    cache_dir <- tools::R_user_dir("ggpop", which = "cache")
    dir.create(cache_dir, showWarnings = FALSE, recursive = TRUE)
  } else {
    cache_dir <- tempdir()
  }
  cache_file <- file.path(cache_dir, "df_coordinates_final_10_1000.rda")

  df_coordinates <- read_df_coordinates(cache_file)
  if (!is.null(df_coordinates)) {
    return(df_coordinates)
  }
  unlink(cache_file)

  githubURL <- "https://raw.githubusercontent.com/jurjoroa/ggpopdata/main/data/df_coordinates_final_10_1000.rda"
  message(
    "ggpop: downloading coordinate data from GitHub (~9 MB) and caching it locally.\n",
    "This happens once. Future calls will load from cache."
  )

  part_file <- tempfile("df_coordinates_", tmpdir = cache_dir, fileext = ".part")
  on.exit(unlink(part_file), add = TRUE)
  status <- tryCatch(
    suppressWarnings(download.file(githubURL, part_file, mode = "wb", quiet = TRUE)),
    error = function(e) 1L
  )

  df_coordinates <- if (identical(status, 0L)) read_df_coordinates(part_file)
  is_cached <- !is.null(df_coordinates) &&
    (file.rename(part_file, cache_file) || file.exists(cache_file))

  if (!is_cached) {
    cli::cli_abort(
      c(
        "Could not download the ggpop coordinate data.",
        "x" = "{.url {githubURL}} could not be reached, did not return the data, or could not be saved to {.path {cache_dir}}.",
        "i" = "Check the internet connection and try again.",
        "i" = "To run offline, download that file once, put it in a folder, and set {.code options(ggpop.cache_dir = \"<folder>\")}."
      ),
      class = "ggpop_download_error",
      call = NULL
    )
  }

  df_coordinates
}

# Internal helpers -------------------------------------------------------------

#' Read the coordinate table from an .rda file
#'
#' A missing file, a truncated download and a file that is not the data (a
#' proxy's HTML error page saved with a success status) all return
#' \code{NULL}, so the caller never caches or keeps an unusable file.
#'
#' @param path Path to the \code{.rda} file.
#'
#' @return The \code{df_coordinates_final} data frame, or \code{NULL} when the
#'   file is missing or does not hold it.
#' @keywords internal
#' @noRd
read_df_coordinates <- function(path) {
  if (!file.exists(path)) {
    return(NULL)
  }

  data_env <- new.env(parent = emptyenv())
  is_loaded <- tryCatch(
    {
      suppressWarnings(load(path, envir = data_env))
      TRUE
    },
    error = function(e) FALSE
  )

  if (!is_loaded || !is.data.frame(data_env$df_coordinates_final)) {
    return(NULL)
  }

  data_env$df_coordinates_final
}
