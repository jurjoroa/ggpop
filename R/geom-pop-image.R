#' Recolor a cached icon PNG at draw time
#'
#' Bakes the resolved (scale-trained) colour into an icon PNG so it can be drawn
#' without relying on \pkg{ggimage}'s draw-time tinting. The solid fill is baked
#' via \code{generate_icon_png()} with \code{alpha = 1} (a fully opaque fill is
#' the only form \code{fontawesome::fa_png()} renders reliably). Transparency is
#' then applied separately with \code{magick::image_fx()} - the same route the
#' legend key uses - because an RGBA fill with \code{alpha < 1} produces SVG that
#' \pkg{rsvg} cannot parse.
#'
#' @param icon Font Awesome icon name.
#' @param color Resolved colour (name or hex) for the icon fill.
#' @param alpha Numeric transparency value in \code{[0, 1]}.
#' @param dpi Numeric DPI used for rendering.
#' @param stroke_width Numeric. Stroke width in pixels. If NULL or 0, no stroke.
#'
#' @return A file path to the cached PNG, or \code{NA_character_} if icon is
#'   missing.
#' @keywords internal
#' @noRd
recolor_icon_for_draw <- function(icon, color, alpha, dpi, stroke_width = NULL,
                                  icon_path = NULL) {
  base_path <- generate_icon_png(
    icon,
    color,
    alpha = 1,
    dpi,
    stroke_width = stroke_width,
    icon_path = icon_path
  )

  if (is.na(base_path)) {
    return(NA_character_)
  }

  if (is.na(alpha) || !is.finite(alpha) || alpha >= 1) {
    return(base_path)
  }

  hex_color <- gsub("#", "", normalize_color(color))
  cache_dir <- file.path(tempdir(), "ggpop-icons")
  if (!dir.exists(cache_dir)) dir.create(cache_dir, recursive = TRUE)

  stroke_tag <- if (!is.null(stroke_width) && stroke_width > 0) {
    paste0("_sw", sprintf("%.0f", stroke_width))
  } else {
    ""
  }

  alpha_path <- file.path(
    cache_dir,
    paste0(
      gsub("[^A-Za-z0-9]+", "-", icon), "_c", hex_color,
      "_a", sprintf("%.2f", alpha),
      "_d", sprintf("%.0f", dpi),
      stroke_tag, "_draw.png"
    )
  )

  if (!file.exists(alpha_path)) {
    img <- magick::image_read(base_path)
    img <- magick::image_fx(
      img,
      expression = paste0("a*", alpha),
      channel = "Alpha"
    )
    magick::image_write(img, alpha_path)
  }

  alpha_path
}

#' Build a draw-time-recoloring image geom for icon layers
#'
#' Returns a per-layer \pkg{ggproto} object that subclasses the layer's own
#' \pkg{ggimage} \code{GeomImage} instance. At draw time it re-bakes each row's
#' PNG with the scale-trained \code{colour} (and \code{alpha}) and then drops the
#' \code{colour} aesthetic before delegating to the parent's \code{draw_panel}.
#' Dropping \code{colour} stops \pkg{ggimage} from tinting the PNG itself, whose
#' tint depends on the \pkg{magick}/ImageMagick build and silently renders icons
#' black when RGBA conversion fails (#380). Each re-baked row also gets
#' \code{alpha = 1}: its transparency is already in the PNG, and \pkg{ggimage}
#' 0.3.8 applies \code{alpha} again, so an icon mapped to 0.6 drew at 0.36.
#' \code{dpi} and \code{stroke_width}
#' are captured in this factory's environment so they do not need to travel
#' through the layer's geom parameters.
#'
#' When the layer maps any \pkg{ggiraph} interactive aesthetic (see
#' \code{ggiraph_aes_names()}), each icon's raster is rebuilt as a
#' \code{ggiraph::interactive_raster_grob()} carrying its own row's attributes.
#' \pkg{ggimage} has drawn one grob per data row, in row order, since 0.3.3
#' (checked against the CRAN sources of 0.3.0 to 0.3.8), so there the grobs of
#' one vectorised parent call are matched to rows by position. Versions before
#' 0.3.3 group icons by image, so for them each row is drawn with its own parent
#' call. The single call matters: at 1000 icons \code{ggiraph::girafe()} took
#' 2.10 s with one call per row, 1.36 s with one call, and 0.95 s for the same
#' plot without interactive aesthetics. Layers without interactive aesthetics
#' take the single parent call, exactly as before, and so does any layer when
#' \pkg{ggiraph} is not installed: the plot cannot be interactive then, so it
#' is drawn as a static one.
#'
#' Icons are re-baked once per distinct icon, colour and alpha, not once per
#' row: resolving an icon's source costs a \code{system.file()} lookup, which
#' was about 0.2 s of a 0.67 s redraw at 1000 icons.
#'
#' @param parent_geom The \code{GeomImage} instance from the built layer.
#' @param dpi Numeric DPI used for rendering.
#' @param stroke_width Numeric. Stroke width in pixels. If NULL or 0, no stroke.
#'
#' @return A \code{ggproto} \code{Geom} object inheriting from \code{parent_geom}.
#' @keywords internal
#' @noRd
make_geom_pop_image <- function(parent_geom, dpi, stroke_width = NULL,
                                icon_path = NULL) {
  # Declare `icon` as a known aesthetic so ggplot2 carries the icon-name column
  # through to draw_panel instead of dropping it as "unknown".
  icon_aware_aes <- parent_geom$default_aes
  icon_aware_aes["icon"] <- list(NULL)
  icon_aware_aes[ggiraph_aes_names()] <- list(NULL)

  ggplot2::ggproto(
    "GeomPopImage",
    parent_geom,
    default_aes = icon_aware_aes,
    draw_panel = function(self, data, panel_params, coord, by = "width",
                          na.rm = FALSE, .fun = NULL, image_fun = NULL,
                          hjust = 0.5, nudge_x = 0, nudge_y = 0, asp = 1, ...) {
      if ("icon" %in% names(data)) {
        v_icon <- as.character(data$icon)
        has_icon <- !is.na(v_icon) & nzchar(v_icon)

        v_colour <- if ("colour" %in% names(data)) {
          as.character(data$colour)
        } else {
          rep(NA_character_, nrow(data))
        }
        v_colour[is.na(v_colour) | !nzchar(v_colour)] <- "black"

        v_alpha <- if ("alpha" %in% names(data)) data$alpha else rep(1, nrow(data))
        v_alpha[is.na(v_alpha) | !is.finite(v_alpha)] <- 1

        v_look <- paste(v_icon, v_colour, v_alpha, sep = "|")
        for (this_look in unique(v_look[has_icon])) {
          i <- match(this_look, v_look)
          recolored <- recolor_icon_for_draw(
            v_icon[i], v_colour[i], v_alpha[i], dpi, stroke_width,
            icon_path = icon_path
          )
          if (!is.na(recolored)) {
            is_look <- has_icon & v_look == this_look
            data$image[is_look] <- recolored
            if ("alpha" %in% names(data)) {
              data$alpha[is_look] <- 1
            }
          }
        }
      }

      # Icons are baked with the resolved colour, so drop the colour aesthetic
      # to stop ggimage from tinting the PNG at draw time (its tint silently
      # renders black on some magick/ImageMagick builds - see #380).
      data$colour <- NULL

      draw_icons <- function(df_icons) {
        ggplot2::ggproto_parent(parent_geom, self)$draw_panel(
          df_icons, panel_params, coord,
          by = by, na.rm = na.rm, .fun = .fun, image_fun = image_fun,
          hjust = hjust, nudge_x = nudge_x, nudge_y = nudge_y, asp = asp, ...
        )
      }

      v_interactive_aes <- intersect(ggiraph_aes_names(), names(data))
      if (length(v_interactive_aes) == 0L ||
        !requireNamespace("ggiraph", quietly = TRUE)) {
        return(draw_icons(data))
      }

      icon_attrs <- function(i) {
        l_attrs <- as.list(data[i, v_interactive_aes, drop = FALSE])
        l_attrs[!vapply(l_attrs, is.na, logical(1))]
      }

      grob_icons <- draw_icons(data)
      is_row_aligned <- utils::packageVersion("ggimage") >= "0.3.3" &&
        inherits(grob_icons, "gTree") &&
        length(grob_icons$children) == nrow(data)

      if (is_row_aligned) {
        grob_icons$children[] <- lapply(seq_len(nrow(data)), function(i) {
          interactive_icon_grob(grob_icons$children[[i]], icon_attrs(i))
        })
        return(grob_icons)
      }

      l_grobs <- lapply(seq_len(nrow(data)), function(i) {
        interactive_icon_grob(draw_icons(data[i, , drop = FALSE]), icon_attrs(i))
      })

      grid::gTree(children = do.call(grid::gList, l_grobs))
    }
  )
}

# Interactive icons (ggiraph) -------------------------------------------------

#' Names of the ggiraph interactive aesthetics the icon geoms pass through
#'
#' @return A character vector of aesthetic names.
#' @keywords internal
#' @noRd
ggiraph_aes_names <- function() {
  c(
    "data_id", "tooltip", "onclick", "hover_css", "selected_css",
    "tooltip_fill", "hover_nearest"
  )
}

#' Attach ggiraph attributes to every raster in a grob tree
#'
#' Rebuilds each \code{rastergrob} found in \code{grob} as a
#' \code{ggiraph::interactive_raster_grob()} with the same image, position and
#' size, plus the interactive attributes in \code{l_attrs}. Other grobs are
#' returned unchanged.
#'
#' @param grob A grid grob, usually the \code{gTree} one icon is drawn as.
#' @param l_attrs Named list of interactive attributes for that icon.
#' @param data_attr Optional SVG attribute that carries \code{data_id}.
#'   \code{NULL} keeps ggiraph's default, \code{"data-id"}, used for plot
#'   elements; legend keys use \code{"key-id"}.
#'
#' @return The grob, with its rasters made interactive.
#' @keywords internal
#' @noRd
interactive_icon_grob <- function(grob, l_attrs, data_attr = NULL) {
  if (length(l_attrs) == 0L) {
    return(grob)
  }

  if (inherits(grob, "rastergrob")) {
    l_raster_args <- list(
      image = grob$raster,
      x = grob$x,
      y = grob$y,
      width = grob$width,
      height = grob$height,
      just = grob$just,
      hjust = grob$hjust,
      vjust = grob$vjust,
      interpolate = grob$interpolate,
      name = grob$name,
      gp = grob$gp,
      vp = grob$vp
    )
    l_data_attr <- if (is.null(data_attr)) list() else list(data_attr = data_attr)
    return(do.call(
      ggiraph::interactive_raster_grob,
      c(l_raster_args, l_attrs, l_data_attr)
    ))
  }

  if (inherits(grob, "gTree")) {
    grob$children[] <- lapply(
      grob$children,
      interactive_icon_grob,
      l_attrs = l_attrs,
      data_attr = data_attr
    )
  }

  grob
}

#' Make an icon legend key interactive
#'
#' A ggiraph interactive scale, such as
#' \code{ggiraph::scale_colour_manual_interactive()}, adds its attributes
#' (\code{data_id}, \code{tooltip} and the others) to each legend key's data
#' and expects the key drawing function to attach them, as ggiraph's own geoms
#' do. This attaches them to the icon key's rasters under ggiraph's
#' \code{key-id} attribute, so hovering or clicking the key works, and with
#' \code{opts_hover(linked = TRUE)} highlights the icons that share its id.
#' Keys without those attributes are returned unchanged.
#'
#' @param grob The key grob drawn by \code{draw_key_pop_image()}.
#' @param key_data One-row data frame of the key's aesthetics.
#'
#' @return The grob, with its rasters made interactive when the key has
#'   interactive attributes.
#' @keywords internal
#' @noRd
interactive_key_grob <- function(grob, key_data) {
  v_interactive_aes <- intersect(ggiraph_aes_names(), names(key_data))
  if (length(v_interactive_aes) == 0L ||
    !requireNamespace("ggiraph", quietly = TRUE)) {
    return(grob)
  }

  l_attrs <- as.list(key_data[1, v_interactive_aes, drop = FALSE])
  l_attrs <- l_attrs[!vapply(l_attrs, is.na, logical(1))]
  interactive_icon_grob(grob, l_attrs, data_attr = "key-id")
}
