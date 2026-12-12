# *****************************************************************************
#
# Script: helper-coordinates.R
#
# Purpose: Skip tests that build geom_pop() when its coordinate data cannot be
#          downloaded, so an offline R CMD check skips them instead of failing.
#
# Author: Jorge Roa
#
# ISS: #419
#
# Version: #414
#
# Date Created: 11-Dec-2026
#
# *****************************************************************************

coordinate_check <- new.env(parent = emptyenv())

# Tries the download once per session, so an unreachable host costs one timeout.
skip_if_no_coordinates <- function() {
  if (is.null(coordinate_check$has_data)) {
    coordinate_check$has_data <- tryCatch(
      {
        suppressMessages(fetch_df_coordinates())
        TRUE
      },
      ggpop_download_error = function(e) FALSE
    )
  }
  testthat::skip_if_not(
    coordinate_check$has_data,
    "the ggpop coordinate data could not be downloaded"
  )
}
