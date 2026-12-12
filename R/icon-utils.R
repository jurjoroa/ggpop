#' Normalize color to hex
#'
#' Converts a color to a normalized hex string. Returns \code{fallback_hex} when
#' the input is missing, empty, or invalid.
#'
#' @param color A color name or hex string.
#' @param fallback_hex Fallback hex color when input is invalid.
#'
#' @return A hex color string.
#' @keywords internal
#' @noRd
normalize_color <- function(color, fallback_hex = "#000000") {
  tryCatch(
    {
      if (is.na(color) || !nzchar(color)) {
        fallback_hex
      } else {
        rgb_vals <- grDevices::col2rgb(color) / 255
        grDevices::rgb(rgb_vals[1], rgb_vals[2], rgb_vals[3], maxColorValue = 1)
      }
    },
    error = function(e) fallback_hex
  )
}

#' Create RGBA color string
#'
#' Builds an RGBA string from a hex color and alpha value.
#'
#' @param hex_color Hex color string.
#' @param alpha Numeric transparency value in \code{[0, 1]}.
#'
#' @return An RGBA color string.
#' @keywords internal
#' @noRd
create_rgba_color <- function(hex_color, alpha) {
  rgb_vals <- grDevices::col2rgb(hex_color) / 255
  grDevices::rgb(rgb_vals[1], rgb_vals[2], rgb_vals[3], alpha = alpha)
}

#' Generate cache path for icon PNG
#'
#' Creates a deterministic file path for caching rendered icon PNGs based on
#' icon name, color, alpha, DPI, and optional stroke settings.
#'
#' @param icon Icon name.
#' @param color Hex color string.
#' @param alpha Numeric transparency value.
#' @param dpi Numeric DPI used for rendering.
#' @param stroke_width Numeric. Stroke width in pixels. If NULL or 0, no stroke.
#' @param cache_dir_name Cache directory name under \code{tempdir()}.
#' @param alpha_format Format string for alpha.
#' @param dpi_format Format string for dpi.
#' @param stroke_width_tag Tag used for stroke width in cache key.
#' @param stroke_color_tag Tag used for stroke color in cache key.
#'
#' @return A file path where the cached PNG should live.
#' @keywords internal
#' @noRd
generate_icon_cache_path <- function(icon,
                                     color,
                                     alpha,
                                     dpi,
                                     stroke_width = NULL,
                                     cache_dir_name = "ggpop-icons",
                                     alpha_format = "%.2f",
                                     dpi_format = "%.0f",
                                     stroke_width_tag = "sw",
                                     stroke_color_tag = "sc") {
  cache_dir <- file.path(tempdir(), cache_dir_name)
  if (!dir.exists(cache_dir)) dir.create(cache_dir, recursive = TRUE)

  color_hex <- gsub("#", "", color)
  alpha_str <- sprintf(alpha_format, alpha)
  dpi_str <- sprintf(dpi_format, dpi)

  cache_parts <- c(
    icon,
    paste0("c", color_hex),
    paste0("a", alpha_str),
    paste0("d", dpi_str)
  )

  if (!is.null(stroke_width) && stroke_width > 0) {
    cache_parts <- c(
      cache_parts,
      paste0(stroke_width_tag, sprintf(dpi_format, stroke_width)),
      paste0(stroke_color_tag, color_hex) # Stroke color same as fill
    )
  }

  file.path(cache_dir, paste0(paste(cache_parts, collapse = "_"), ".png"))
}

#' Trim an icon's transparent margin
#'
#' \code{magick::image_trim()} removes the edges that match the corner colour,
#' so an icon whose shape reaches the corners was cropped to an inner hole or
#' lost part of its shape (#420). A 1-pixel transparent border makes every
#' corner transparent, so only transparent margin is removed, and an icon that
#' fills its whole canvas keeps it (#416). A fully transparent icon has nothing
#' to trim: \code{image_trim()} stops, and the icon is returned unchanged.
#' Builds word that error differently: the CRAN macOS build gives the tag
#' \code{GeometryDoesNotContainImage}, while Ubuntu's ImageMagick 6 translates
#' it to "geometry does not contain image". Every wording names
#' \code{GetImageBoundingBox}, the function that raises it, so the error is
#' matched on that name or either wording. Any other error still stops.
#'
#' @param img A \code{magick-image}.
#'
#' @return The trimmed image, or \code{img} unchanged when it is fully
#'   transparent.
#' @keywords internal
#' @noRd
trim_icon_margin <- function(img) {
  tryCatch(
    magick::image_trim(magick::image_border(img, "none", "1x1")),
    error = function(e) {
      is_empty_trim <- grepl(
        "GetImageBoundingBox|geometry ?does ?not ?contain ?image",
        conditionMessage(e),
        ignore.case = TRUE
      )
      if (!is_empty_trim) {
        stop(e)
      }
      img
    }
  )
}

#' Normalize icon PNG to a square canvas (uniform visual height)
#'
#' Trims transparent padding, scales to fit within \code{dpi x dpi}, and pads
#' back to a square canvas with a transparent background.
#'
#' @param png_path File path of the PNG to normalize.
#' @param dpi Target size (pixels) for the square output.
#' @param gravity Gravity used for image placement when padding.
#' @param background Background color used for padding.
#' @param output_format Output format used when writing the image.
#'
#' @return Invisible TRUE on success, FALSE if the file does not exist.
#' @keywords internal
#' @noRd
normalize_icon_png <- function(png_path,
                               dpi,
                               gravity = "center",
                               background = "none",
                               output_format = "png") {
  if (!file.exists(png_path)) {
    return(invisible(FALSE))
  }

  img <- magick::image_read(png_path)

  img <- trim_icon_margin(img)
  img <- magick::image_scale(img, paste0(dpi, "x", dpi))
  img <- magick::image_extent(
    img,
    geometry = paste0(dpi, "x", dpi),
    gravity = gravity,
    color = background
  )

  magick::image_write(img, path = png_path, format = output_format)
  invisible(TRUE)
}

#' Resolve an icon string to a render source
#'
#' Classifies an icon value as a Font Awesome name, a bundled ggpop SVG marker
#' (shipped under \code{inst/icons}), or a user-supplied local \code{.svg} path.
#'
#' @param icon Icon value (Font Awesome name, bundled marker name, or SVG path).
#'
#' @return A list with \code{type} (\code{"fa"}, \code{"svg"}, or \code{"none"})
#'   and \code{path} (the SVG file path, or \code{NA_character_} for FA names).
#' @keywords internal
#' @noRd
# Cached Font Awesome icon-name set, built once per session.
.ggpop_cache <- new.env(parent = emptyenv())
fa_icon_names <- function() {
  if (is.null(.ggpop_cache$fa_names)) {
    .ggpop_cache$fa_names <- fontawesome::fa_metadata()$icon_names
  }
  .ggpop_cache$fa_names
}

warn_icon_path_shadows_fa <- function(icon_path) {
  if (is.null(icon_path) || !nzchar(icon_path) || !dir.exists(icon_path)) {
    return(invisible(NULL))
  }
  svgs <- tools::file_path_sans_ext(
    basename(list.files(icon_path, pattern = "\\.svg$", ignore.case = TRUE))
  )
  shadowed <- intersect(svgs, fa_icon_names())
  if (length(shadowed) == 0L) return(invisible(NULL))
  cli::cli_warn(c(
    "{length(shadowed)} icon name{?s} in {.arg icon_path} shadow Font Awesome name{?s}.",
    "x" = "Shadowed: {.val {shadowed}}.",
    "i" = "These will resolve to your SVG files, not Font Awesome icons.",
    "i" = "Rename the file{?s} (e.g. {.val my-{shadowed[[1]]}.svg}) to avoid the conflict."
  ))
}

resolve_icon_source <- function(icon, icon_path = NULL) {
  icon <- as.character(icon)

  if (is.na(icon) || !nzchar(icon)) {
    return(list(type = "none", path = NA_character_))
  }

  if (is.null(icon_path)) icon_path <- getOption("ggpop.icon_path", NULL)

  # 1. Explicit local .svg path
  if (grepl("\\.svg$", icon, ignore.case = TRUE)) {
    if (!file.exists(icon)) {
      cli::cli_abort(
        c(
          "SVG icon file not found.",
          "x" = "{.path {icon}} does not exist.",
          "i" = "Check the path, or use a bundled marker name (e.g. {.val square-inset}) or a Font Awesome name."
        ),
        call = NULL
      )
    }
    return(list(type = "svg", path = icon))
  }

  # 2. User icon directory (icon_path argument or ggpop.icon_path option)
  if (!is.null(icon_path) && nzchar(icon_path)) {
    user_svg <- file.path(icon_path, paste0(icon, ".svg"))
    if (file.exists(user_svg)) {
      return(list(type = "svg", path = user_svg))
    }
  }

  # 3. Bundled ggpop marker shipped under inst/icons
  bundled <- system.file("icons", paste0(icon, ".svg"), package = "ggpop")
  if (nzchar(bundled) && file.exists(bundled)) {
    return(list(type = "svg", path = bundled))
  }

  # 4. Valid Font Awesome name (validated, not assumed)
  if (icon %in% fa_icon_names() ||
    isTRUE(tryCatch({
      fontawesome::fa(icon)
      TRUE
    }, error = function(e) FALSE))) {
    return(list(type = "fa", path = NA_character_))
  }

  # 5. Nothing matched - clear error listing every source.
  cli::cli_abort(
    c(
      "Icon {.val {icon}} not found.",
      "x" = "It is not a bundled ggpop marker, a Font Awesome name, or a readable {.file .svg} path.",
      "i" = "List markers with {.code ggpop::ggpop_markers()}; Font Awesome names with {.fn fa_icons}.",
      "i" = "For your own SVGs, set {.arg icon_path} (or {.code options(ggpop.icon_path = \"<dir>\")}) to the folder."
    ),
    call = NULL
  )
}

#' List the icon markers ggpop can render by name
#'
#' Returns the bundled ggpop marker names and, if an icon directory is given,
#' the names of the user SVGs found there. These names (plus any Font Awesome
#' name) are valid values for the \code{icon} aesthetic of \code{geom_pop()} and
#' \code{geom_icon_point()}.
#'
#' @param icon_path Optional path to a folder of user SVG icons. Defaults to
#'   \code{getOption("ggpop.icon_path")}.
#'
#' @return A list with element \code{bundled} (character vector of marker names)
#'   and, when \code{icon_path} resolves to a directory, \code{user}.
#'
#' @examples
#' ggpop_markers()
#'
#' @export
ggpop_markers <- function(icon_path = getOption("ggpop.icon_path")) {
  bundled <- sort(sub(
    "\\.svg$", "",
    list.files(system.file("icons", package = "ggpop"), pattern = "\\.svg$")
  ))
  out <- list(bundled = bundled)

  if (!is.null(icon_path) && nzchar(icon_path) && dir.exists(icon_path)) {
    out$user <- sort(sub(
      "\\.svg$", "",
      list.files(icon_path, pattern = "\\.svg$", ignore.case = TRUE)
    ))
  }

  out
}

#' Render an SVG icon to a single-colour PNG
#'
#' Reads an SVG, recolours its single fill colour to \code{hex_color} (monochrome
#' markers only; multi-colour SVGs render unchanged), and rasterizes to PNG. Alpha
#' is applied with \code{magick::image_fx} - never baked into the SVG fill, which
#' mirrors the legend's safe transparency path.
#'
#' @param svg_path Path to the source SVG.
#' @param png_path Destination PNG path.
#' @param hex_color Target hex colour for monochrome recolouring.
#' @param alpha Numeric transparency value in \code{[0, 1]}.
#' @param dpi Height (pixels) of the rendered PNG.
#'
#' @return The destination PNG path, invisibly.
#' @importFrom rsvg rsvg_png
#' @keywords internal
#' @noRd
render_svg_icon_png <- function(svg_path, png_path, hex_color, alpha, dpi) {
  svg_txt <- paste(readLines(svg_path, warn = FALSE), collapse = "\n")

  # Recolour the single fill colour used by monochrome markers: hex black,
  # currentColor, or the word "black" in a fill/stroke value. Multi-colour
  # user SVGs have no match and render unchanged.
  svg_txt <- gsub("#000000", hex_color, svg_txt, ignore.case = TRUE)
  svg_txt <- gsub("#000\\b", hex_color, svg_txt, ignore.case = TRUE)
  svg_txt <- gsub("currentColor", hex_color, svg_txt, ignore.case = TRUE)
  svg_txt <- gsub(
    "(fill|stroke)(\\s*[:=]\\s*[\"']?)black\\b",
    paste0("\\1\\2", hex_color),
    svg_txt,
    ignore.case = TRUE
  )

  tmp_svg <- tempfile(fileext = ".svg")
  writeLines(svg_txt, tmp_svg)

  # Supersample: an SVG's artwork may not fill its viewBox (markers have
  # margins), so rendering at exactly `dpi` and then trimming + scaling to
  # `dpi` would upscale the smaller content and blur the edges. Render well
  # above the target so the downstream trim/scale always downsamples - giving
  # dpi-faithful sharpness like fontawesome, for bundled and user SVGs alike.
  render_h <- min(max(as.integer(dpi) * 3L, 300L), 4000L)
  rsvg::rsvg_png(tmp_svg, file = png_path, height = render_h)

  if (is.finite(alpha) && alpha < 1) {
    img <- magick::image_fx(
      magick::image_read(png_path),
      expression = paste0("a*", alpha),
      channel = "Alpha"
    )
    magick::image_write(img, png_path)
  }

  invisible(png_path)
}

#' Generate and cache icon PNG
#'
#' Renders a Font Awesome icon to a PNG, caches it by appearance settings,
#' and normalizes the output size for consistent rendering.
#'
#' @param icon Font Awesome icon name.
#' @param color Color (name or hex) used for the icon fill.
#' @param alpha Numeric transparency value.
#' @param dpi Numeric DPI used for rendering.
#' @param stroke_width Numeric. Stroke width in pixels. If NULL or 0, no stroke.
#' @param fallback_hex Fallback hex color when input is invalid.
#' @param cache_dir_name Cache directory name under \code{tempdir()}.
#' @param alpha_format Format string for alpha.
#' @param dpi_format Format string for dpi.
#' @param stroke_width_tag Tag used for stroke width in cache key.
#' @param stroke_color_tag Tag used for stroke color in cache key.
#' @param gravity Gravity used for image placement when padding.
#' @param background Background color used for padding.
#' @param output_format Output format used when writing the image.
#'
#' @return A file path to the cached PNG, or \code{NA_character_} if icon is missing.
#' @importFrom rsvg rsvg
#' @keywords internal
#' @noRd
generate_icon_png <- function(icon,
                              color,
                              alpha,
                              dpi,
                              stroke_width = NULL,
                              icon_path = NULL,
                              fallback_hex = "#000000",
                              cache_dir_name = "ggpop-icons",
                              alpha_format = "%.2f",
                              dpi_format = "%.0f",
                              stroke_width_tag = "sw",
                              stroke_color_tag = "sc",
                              gravity = "center",
                              background = "none",
                              output_format = "png") {
  if (is.na(icon) || !nzchar(icon)) {
    return(NA_character_)
  }

  hex_color <- normalize_color(color, fallback_hex = fallback_hex)
  rgba_color <- create_rgba_color(hex_color, alpha)

  # Resolve to a Font Awesome name or an SVG source (user icon_path, bundled
  # marker, or .svg path). SVG sources use a content hash in the cache key so
  # different files sharing a basename do not collide.
  source <- resolve_icon_source(icon, icon_path)
  cache_icon <- icon
  if (source$type == "svg") {
    cache_icon <- paste0(
      gsub("[^A-Za-z0-9]+", "-", tools::file_path_sans_ext(basename(source$path))),
      "-", substr(unname(tools::md5sum(source$path)), 1, 8)
    )
  }

  png_path <- generate_icon_cache_path(
    cache_icon,
    hex_color,
    alpha,
    dpi,
    stroke_width = stroke_width,
    cache_dir_name = cache_dir_name,
    alpha_format = alpha_format,
    dpi_format = dpi_format,
    stroke_width_tag = stroke_width_tag,
    stroke_color_tag = stroke_color_tag
  )

  if (!file.exists(png_path)) {
    if (source$type == "svg") {
      # Bundled marker or user SVG: recolour + rasterize (no ggimage tint).
      render_svg_icon_png(source$path, png_path, hex_color, alpha, dpi)
    } else if (!is.null(stroke_width) && stroke_width > 0) {
      # Font Awesome with stroke (stroke color same as fill)
      fontawesome::fa_png(
        icon,
        file = png_path,
        height = dpi,
        fill = rgba_color,
        stroke = rgba_color,
        stroke_width = stroke_width
      )
    } else {
      # Font Awesome, no stroke (solid fill only)
      fontawesome::fa_png(
        icon,
        file = png_path,
        height = dpi,
        fill = rgba_color
      )
    }

    # Normalize size to uniform visual height
    normalize_icon_png(
      png_path,
      dpi,
      gravity = gravity,
      background = background,
      output_format = output_format
    )
  }

  png_path
}

#' Add image paths to data for icon rendering
#'
#' Adds an \code{image} column holding a cached placeholder PNG path for each
#' row's icon. The placeholder is rendered in \code{default_color}: the geom
#' re-bakes every icon with its scale-trained colour and alpha at draw time
#' (see \code{make_geom_pop_image()}), so only the icon matters here. Each
#' distinct icon is rendered once and matched back to its rows; resolving it
#' per row cost about 80 percent of \code{geom_pop()}'s build time at 1000
#' icons. An unknown icon still aborts here, when the layer is built.
#'
#' @param data Data frame of plotting data.
#' @param dpi Numeric DPI used for rendering.
#' @param stroke_width Numeric. Stroke width in pixels. If NULL or 0, no stroke.
#' @param icon_path Optional folder of user SVG icons.
#' @param default_color Colour of the placeholder PNG.
#' @param default_alpha Alpha of the placeholder PNG.
#' @param ... Passed on to \code{generate_icon_png()}.
#'
#' @return A tibble with an \code{image} column added.
#' @keywords internal
#' @noRd
add_icon_images <- function(data,
                            dpi,
                            stroke_width = NULL,
                            icon_path = NULL,
                            default_color = "black",
                            default_alpha = 1.0,
                            ...) {
  v_icon <- as.character(data$icon)
  v_icon_unique <- unique(v_icon)

  v_image_unique <- vapply(
    v_icon_unique,
    generate_icon_png,
    character(1),
    color = default_color,
    alpha = default_alpha,
    dpi = dpi,
    stroke_width = stroke_width,
    icon_path = icon_path,
    ...
  )

  data <- dplyr::as_tibble(data)
  data$image <- unname(v_image_unique[match(v_icon, v_icon_unique)])
  data
}

# Equal-area icon sizing -------------------------------------------------------

#' Mark the empty pixels connected to the edge of an icon canvas
#'
#' Flood-fills the empty pixels from the canvas edge, moving up, down, left and
#' right only, so the fill cannot slip diagonally through a thin outline. Empty
#' pixels it does not reach are holes enclosed by the icon's ink. Each pass
#' carries the fill along whole rows and columns, so it settles in a few passes
#' whatever the canvas size.
#'
#' @param is_ink Logical matrix, \code{TRUE} where the icon has ink.
#'
#' @return A logical matrix of the same size, \code{TRUE} for every empty pixel
#'   outside the icon.
#' @keywords internal
#' @noRd
icon_outside_mask <- function(is_ink) {
  n_row <- nrow(is_ink)
  n_col <- ncol(is_ink)
  is_empty <- !is_ink

  is_outside <- matrix(FALSE, n_row, n_col)
  is_outside[c(1L, n_row), ] <- TRUE
  is_outside[, c(1L, n_col)] <- TRUE
  is_outside <- is_outside & is_empty

  repeat {
    n_outside <- sum(is_outside)

    for (j in seq_len(n_col)[-1L]) {
      is_outside[, j] <- is_outside[, j] | (is_outside[, j - 1L] & is_empty[, j])
    }
    for (j in rev(seq_len(n_col))[-1L]) {
      is_outside[, j] <- is_outside[, j] | (is_outside[, j + 1L] & is_empty[, j])
    }
    for (i in seq_len(n_row)[-1L]) {
      is_outside[i, ] <- is_outside[i, ] | (is_outside[i - 1L, ] & is_empty[i, ])
    }
    for (i in rev(seq_len(n_row))[-1L]) {
      is_outside[i, ] <- is_outside[i, ] | (is_outside[i + 1L, ] & is_empty[i, ])
    }

    if (sum(is_outside) == n_outside) {
      break
    }
  }

  is_outside
}

#' Share of its square box covered by an icon's silhouette
#'
#' Renders the icon on the square canvas the geoms draw it on and returns the
#' share of that canvas inside the icon's silhouette: its ink plus any holes the
#' ink encloses, so an outline icon measures the same as its solid version.
#' Measured values are cached for the session. At \code{n_pixels = 200} the size
#' multiplier derived from the area stayed within 0.6 percent of a 600-pixel
#' reference for the 17 icons checked; a 120-pixel canvas drifted by up to 2
#' percent on thin icons.
#'
#' @param icon Icon value (Font Awesome name, bundled marker name, or SVG path).
#' @param stroke_width Numeric. Stroke width in pixels. If NULL or 0, no stroke.
#' @param icon_path Optional folder of user SVG icons.
#' @param n_pixels Side of the square canvas used for measuring, in pixels.
#'
#' @return A number between 0 and 1, or \code{NA_real_} if the icon is missing.
#' @keywords internal
#' @noRd
measure_icon_area <- function(icon, stroke_width = NULL, icon_path = NULL,
                              n_pixels = 200L) {
  png_path <- generate_icon_png(
    icon,
    color = "black",
    alpha = 1,
    dpi = n_pixels,
    stroke_width = stroke_width,
    icon_path = icon_path
  )

  if (is.na(png_path)) {
    return(NA_real_)
  }

  cache_key <- basename(png_path)
  area <- get0(cache_key, envir = .ggpop_env$icon_area, inherits = FALSE)
  if (!is.null(area)) {
    return(area)
  }

  bitmap <- magick::image_data(magick::image_read(png_path), channels = "rgba")
  m_alpha <- matrix(as.integer(bitmap[4, , ]) / 255, nrow = dim(bitmap)[2])
  is_ink <- m_alpha >= 0.5
  is_hole <- !is_ink & !icon_outside_mask(is_ink)

  area <- mean(pmax(m_alpha, is_hole))
  assign(cache_key, area, envir = .ggpop_env$icon_area)
  area
}

#' Scale icon sizes so every icon covers the same area
#'
#' Every icon is drawn fitted into the same square box, so a wide icon covers
#' more area than a narrow one. This rescales the \code{icon_size} column so
#' that all icons cover the area of the smallest one: that icon keeps its size
#' and the others shrink, which cannot make icons overlap.
#'
#' @param data Data frame with \code{icon} and \code{icon_size} columns.
#' @param equal_area Logical; if FALSE the data is returned unchanged.
#' @param stroke_width Numeric. Stroke width in pixels. If NULL or 0, no stroke.
#' @param icon_path Optional folder of user SVG icons.
#'
#' @return A list with \code{data} and \code{icon_scale}: the size multiplier
#'   of each distinct icon as a named numeric vector, or \code{NULL} when no
#'   icon was rescaled.
#' @keywords internal
#' @noRd
equalize_icon_area <- function(data, equal_area, stroke_width = NULL,
                               icon_path = NULL) {
  v_icon <- as.character(data$icon)
  v_icon_unique <- unique(v_icon[!is.na(v_icon) & nzchar(v_icon)])

  if (!equal_area || length(v_icon_unique) < 2L) {
    return(list(data = data, icon_scale = NULL))
  }

  v_area <- vapply(
    v_icon_unique,
    measure_icon_area,
    numeric(1),
    stroke_width = stroke_width,
    icon_path = icon_path
  )
  v_area <- v_area[is.finite(v_area) & v_area > 0]

  if (length(v_area) < 2L) {
    return(list(data = data, icon_scale = NULL))
  }

  v_icon_scale <- sqrt(min(v_area) / v_area)
  v_row_scale <- unname(v_icon_scale[v_icon])
  v_row_scale[is.na(v_row_scale)] <- 1
  data$icon_size <- data$icon_size * v_row_scale

  list(data = data, icon_scale = v_icon_scale)
}
