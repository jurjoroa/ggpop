#' Create a circular representative population chart
#'
#' Draws a circular representative population chart based on group proportions,
#' where each point (person) represents a fixed number of individuals.
#' Each person is rendered as a Font Awesome icon.
#'
#' @section Aesthetics:
#' geom_pop understands the following aesthetics:
#' \itemize{
#'   \item \strong{icon}: Font Awesome icon name (mapped column)
#'   \item \strong{group}: grouping variable for raw data mode
#'   \item \strong{color/colour}: icon color
#'   \item \strong{alpha}: transparency (must be mapped)
#'   \item \strong{size}: icon size (mapped or fixed)
#' }
#'
#' @section Interactive charts:
#' Map \pkg{ggiraph} aesthetics such as \code{tooltip}, \code{data_id} and
#' \code{onclick} in \code{aes()}, then render the plot with
#' \code{ggiraph::girafe(ggobj = p)}. Each icon carries its own row's values,
#' and icons that share a \code{data_id} are highlighted and selected together.
#' Icons are drawn as images, so style hover and selection with CSS that applies
#' to images, such as \code{opacity} or \code{filter}; \code{fill} has no
#' effect. A \pkg{ggiraph} interactive scale, such as
#' \code{ggiraph::scale_colour_manual_interactive()}, makes the legend icons
#' interactive too: with \code{opts_hover(linked = TRUE)} in
#' \code{ggiraph::girafe()}, hovering a legend icon highlights the icons that
#' share its \code{data_id}. In Shiny, use \code{ggiraph::girafeOutput()} and
#' read the selection from \code{input$<id>_selected}. A plain
#' \code{shiny::plotOutput()} also
#' works: pass the plot's \code{$data} to \code{shiny::nearPoints()}. A runnable
#' app ships in
#' \code{system.file("shiny-examples", "interactive-population", package = "ggpop")}.
#'
#' @inheritParams ggplot2::layer
#' @inheritParams ggimage::geom_image
#' @inheritParams fontawesome::fa
#' @param size Icon size. If mapped in \code{aes(size = ...)} the parameter is ignored.
#' @param icon Default icon used when no \code{icon} column is mapped. Accepts a
#'   Font Awesome name, a bundled ggpop marker name (e.g. \code{"square-inset"},
#'   \code{"circle-plus"}, \code{"diamond-hollow"}), or a path to a local
#'   \code{.svg} file. The same sources are valid in \code{aes(icon = ...)};
#'   SVG markers are recoloured by the mapped colour aesthetic.
#' @param dpi Height (in \strong{pixels}) of the rendered PNG when using
#'   \code{fontawesome::fa_png()}. Higher values produce sharper icons.
#' @param group_var (Deprecated) Use \code{aes(group = ...)} instead.
#' @param sample_size The total number of individuals (points) to draw.
#' @param arrange Logical; if TRUE, output data is arranged by group.
#' @param seed Optional numeric seed used only when \code{arrange = FALSE}. It
#'   seeds the icon shuffle only and leaves the session's random-number stream
#'   as it was.
#' @param sum_var Optional variable to sum over instead of counting.
#' @param facet Optional faceting variable. If provided, final plot must be faceted
#'   with ggplot2 (use \code{validate_geom_pop_faceting(p)}).
#' @param legend_icons Logical; if TRUE, legend displays the selected icons.
#' @param stroke_width Numeric. Width of the icon outline in pixels (single value).
#' @param icon_path Optional path to a folder of your own SVG icons, referenced
#'   by file name (without \code{.svg}) through the \code{icon} aesthetic - just
#'   like a Font Awesome name. Defaults to \code{getOption("ggpop.icon_path")}.
#'   Monochrome SVGs (\code{fill="#000000"} or \code{currentColor}) are recoloured
#'   by the mapped colour. See \code{\link{ggpop_markers}}.
#' @param equal_area Logical; if \code{TRUE}, each icon is scaled so that every
#'   icon covers the same area. By default every icon is fitted into the same
#'   square box, so a wide icon covers more area than a narrow one and its
#'   group looks larger than its count. The area is the icon's silhouette: its
#'   ink plus any holes the ink encloses, so an outline icon and its solid
#'   version are sized alike. The icon with the smallest area keeps its size
#'   and the others shrink to match it, in the chart and in the legend.
#'
#' @return An object that adds a circular population chart layer when added to
#'   a ggplot with \code{+}. The layer is built at that moment, from the plot
#'   it is added to, so the same \code{geom_pop()} call can be stored and
#'   reused across plots.
#'
#' @seealso
#'   \code{\link{geom_icon_point}}, \code{\link{process_data}},
#'   \code{\link[ggimage]{geom_image}}
#'
#' @examples
#' \donttest{
#' library(ggplot2)
#'
#' df <- data.frame(
#'   sex  = rep(c("F", "M"), each = 10),
#'   icon = rep(c("female", "male"), each = 10)
#' )
#'
#' ggplot() +
#'   geom_pop(
#'     data = df,
#'     aes(icon = icon, group = sex, color = sex),
#'     size = 3,
#'     dpi = 80
#'   )
#' }
#'
#' @import dplyr
#' @importFrom ggplot2 aes ggplot_build draw_key_point
#' @importFrom rlang enexpr is_missing is_null is_symbol is_string as_name get_expr
#' @export
geom_pop <- function(mapping = NULL, data = NULL, stat = "identity",
                     position = "identity", na.rm = FALSE, show.legend = NA,
                     inherit.aes = TRUE, icon = "ggmale",
                     group_var = NULL, sample_size = NULL, arrange = FALSE,
                     seed = NULL,
                     sum_var = NULL,
                     facet = NULL,
                     size = 1,
                     dpi = 50,
                     legend_icons = TRUE,
                     stroke_width = NULL,
                     icon_path = NULL,
                     equal_area = FALSE,
                     ...) {
  structure(
    list(
      mapping = mapping,
      data = data,
      stat = stat,
      position = position,
      na.rm = na.rm,
      show.legend = show.legend,
      inherit.aes = inherit.aes,
      icon = icon,
      arrange = arrange,
      seed = seed,
      facet_expr = rlang::enexpr(facet),
      size = size,
      missing_size = missing(size),
      dpi = dpi,
      legend_icons = legend_icons,
      stroke_width = stroke_width,
      icon_path = icon_path,
      equal_area = equal_area,
      dots = list(...)
    ),
    class = c("ggpop_geom_pop", "ggpop_layer_spec")
  )
}

# Internal builders ----------------------------------------------------------

#' Build the geom_pop layer for the plot it is being added to
#'
#' `geom_pop()` only records its arguments. The layer is built here, from
#' `ggplot_add()`, so inherited data, mappings, facets and scales come from the
#' plot the layer joins and never from `ggplot2::last_plot()`, which may be an
#' unrelated plot (another Shiny output, or any plot created in between).
#'
#' @param spec A `ggpop_geom_pop` specification from `geom_pop()`.
#' @param plot The ggplot the layer is being added to.
#'
#' @return A list with `layer`, `facet_col`, `df_pop` and `has_alpha_mapping`.
#' @keywords internal
#' @noRd
build_geom_pop <- function(spec, plot) {
  mapping <- spec$mapping
  data <- spec$data
  icon <- spec$icon
  arrange <- spec$arrange
  seed <- spec$seed
  size <- spec$size
  dpi <- spec$dpi
  legend_icons <- spec$legend_icons
  stroke_width <- spec$stroke_width
  icon_path <- spec$icon_path
  equal_area <- spec$equal_area
  dots <- spec$dots

  # 01 Setup: plot context + inherited mappings ----

  context <- extract_plot_context(plot)
  plot_obj <- context$plot_obj
  inherited_mapping_list <- context$inherited_mappings

  .missing_size <- spec$missing_size

  if (is.null(data)) {
    data <- plot$data
  }

  # 02 Validation: layer + data ----

  validate_single_geom_pop(plot_obj)
  validate_data_is_dataframe(data)
  validate_data_not_empty(data)
  validate_no_reserved_columns(data)

  # 03 Validation: parameters ----

  if ("alpha" %in% names(dots)) {
    validate_alpha_parameter(dots$alpha)
  }

  validate_all_parameters(
    stroke_width = stroke_width,
    dpi = dpi,
    size = size,
    missing_size = .missing_size,
    arrange = arrange,
    legend_icons = legend_icons,
    seed = seed,
    dots = dots,
    equal_area = equal_area
  )

  # 04 Faceting: infer + validate ----

  facet_expr <- spec$facet_expr
  facet_info <- resolve_facet_info(plot_obj, facet_expr)
  has_facet <- facet_info$has_facet
  facet_col <- facet_info$facet_col
  .facet_explicit <- facet_info$facet_explicit
  inferred_plot_facet <- facet_info$inferred_plot_facet

  validate_facet_column(data, facet_col)
  validate_facet_consistency(facet_col, inferred_plot_facet, .facet_explicit)

  # 05 Validation: aesthetics (shared with geom_icon_point) ----

  mapping_list <- if (!is.null(mapping)) as.list(mapping) else list()
  combined_mapping <- c(inherited_mapping_list, mapping_list)

  validate_no_fill_aesthetic(combined_mapping)
  validate_no_image_aesthetic(mapping_list)
  validate_stroke_width_not_aesthetic(combined_mapping)
  validate_literal_alpha_in_aes(combined_mapping, data = data)

  icon_info <- resolve_icon_variable(
    mapping_list, inherited_mapping_list,
    combined_mapping, icon, data
  )
  icon_var <- icon_info$icon_var
  data <- icon_info$data
  has_icon_param <- icon_info$has_icon_param

  mapping_list <- add_icon_to_mapping(mapping_list, inherited_mapping_list, icon_var)
  data <- normalize_icon_column(data, icon_var)

  # 06 Data preparation: detect mode + assign type ----

  processed_mode <- "type" %in% names(data)

  if (!processed_mode) {
    validate_raw_data_grouping(data, mapping_list, inherited_mapping_list)

    .get_mapped_var <- function(aes_name) {
      if (aes_name %in% names(combined_mapping)) {
        tryCatch(rlang::as_name(combined_mapping[[aes_name]]), error = function(e) NULL)
      } else {
        NULL
      }
    }

    group_var_m <- .get_mapped_var("group")
    col_var_m <- .get_mapped_var("colour")
    if (is.null(col_var_m)) col_var_m <- .get_mapped_var("color")

    src_var <- group_var_m %||% col_var_m

    data$type <- as.character(data[[src_var]])
  }

  # 07 Warnings (shared) ----

  warn_icon_path_shadows_fa(icon_path %||% getOption("ggpop.icon_path", NULL))
  warn_all_geom_pop(
    combined_mapping = combined_mapping,
    missing_size = .missing_size,
    size = size,
    data = data,
    facet_explicit = .facet_explicit,
    facet_col = facet_col,
    dots = dots,
    processed_mode = processed_mode
  )

  # 08 Size handling ----

  size_result <- handle_size_aesthetic_pop(
    data, combined_mapping, mapping_list, inherited_mapping_list, size
  )
  data <- size_result$data
  mapping_list <- size_result$mapping_list

  # 09 Faceting finalization ----

  if (!has_facet && processed_mode && "group" %in% names(data) && dplyr::n_distinct(data$group) > 1) {
    has_facet <- TRUE
    facet_col <- "group"
  }

  # 10 Data arrangement + positioning ----

  data <- maybe_shuffle_pop_data(data, has_facet, facet_col, arrange, seed)
  data <- assign_pop_positions(data, has_facet, facet_col)

  # 11 Validation: max icons ----

  validate_max_icons(data, has_facet, facet_col, max_icons = 1000L)

  # 12 Coordinate system: fetch + merge (modular) ----

  coord_result <- merge_pop_coordinates(data, has_facet, facet_col, arrange)
  data <- coord_result$data
  df_merged <- coord_result$df_merged

  # 13 Final data preparation ----

  df_final <- df_merged %>% dplyr::filter(!is.na(.data$type))

  if (!"x1" %in% names(df_final) || !"y1" %in% names(df_final)) {
    cli::cli_abort(
      c(
        "x1 or y1 columns are missing after merging.",
        "i" = "Check that pos matches between data and df_coordinates_final."
      )
    )
  }

  # 14 Icon rendering: PNG generation + caching (shared) ----

  df_final <- add_icon_images(df_final, dpi, stroke_width, icon_path = icon_path)

  area_result <- equalize_icon_area(df_final, equal_area, stroke_width, icon_path)
  df_final <- area_result$data

  # 15 Legend setup (shared) ----

  legend_var <- detect_legend_variable(combined_mapping, df_final)
  icon_by_legend <- create_icon_by_legend(df_final, legend_var, icon, has_icon_param)

  warn_multiple_icons_per_group(df_final, legend_var, "icon")

  alpha_var_name <- tryCatch(
    rlang::as_name(combined_mapping[["alpha"]]),
    error = function(e) NULL
  )

  alpha_by_legend <- NULL
  if (!is.null(alpha_var_name) && alpha_var_name %in% names(df_final) &&
      !is.null(legend_var) && legend_var %in% names(df_final)) {
    validate_alpha_column(df_final[[alpha_var_name]], alpha_var_name)
    df_alpha_summary <- df_final %>%
      dplyr::group_by(.data[[legend_var]]) %>%
      dplyr::summarise(av = dplyr::first(.data[[alpha_var_name]]), .groups = "drop")
    alpha_by_legend <- setNames(
      as.numeric(df_alpha_summary$av),
      as.character(df_alpha_summary[[legend_var]])
    )
  } else if ("alpha" %in% names(combined_mapping) && !is.null(legend_var) &&
             legend_var %in% names(df_final)) {
    alpha_literal <- tryCatch(
      as.numeric(rlang::eval_tidy(combined_mapping[["alpha"]])),
      error = function(e) NULL
    )
    if (!is.null(alpha_literal) && length(alpha_literal) == 1 && is.finite(alpha_literal)) {
      legend_groups <- as.character(unique(df_final[[legend_var]]))
      alpha_by_legend <- setNames(rep(alpha_literal, length(legend_groups)), legend_groups)
    }
  }

  # 16 Legend key glyph: custom icon rendering ----

  key_glyph_pop <- make_pop_key_glyph(icon_by_legend, plot_obj, stroke_width, alpha_by_legend,
                                      icon_path = icon_path,
                                      icon_scale = area_result$icon_scale)

  # 17 Final mapping + layer construction ----

  mapping_list[["image"]] <- as.name("image")
  mapping_list[["x"]] <- as.name("x1")
  mapping_list[["y"]] <- as.name("y1")
  # Keep `icon` mapped (to the normalized icon column) so the draw-time geom can
  # re-bake each PNG with the resolved colour - see make_geom_pop_image().
  mapping_list[["icon"]] <- as.name("icon")

  final_mapping <- do.call(ggplot2::aes, mapping_list)

  size_internal <- df_final$icon_size

  key_fn <- function(data, params, size = 5) {
    data$size <- 5
    ggplot2::draw_key_point(data, params, size)
  }

  layer_out <- do.call(
    ggimage::geom_image,
    c(
      list(
        mapping      = final_mapping,
        data         = df_final,
        size         = size_internal,
        stat         = spec$stat,
        position     = spec$position,
        na.rm        = spec$na.rm,
        inherit.aes  = spec$inherit.aes,
        by           = "width",
        asp          = 1,
        key_glyph    = if (legend_icons) key_glyph_pop else key_fn
      ),
      dots
    )
  )

  # 18 Return layer + facet metadata ----

  # Recolor icons at draw time from the scale-trained colour instead of relying
  # on ggimage's tinting, which renders black on some magick builds (#380).
  layer_out$geom <- make_geom_pop_image(layer_out$geom, dpi, stroke_width, icon_path = icon_path)

  # ggimage::geom_image() does not honour show.legend, so we set it directly
  # on the layer object — ggplot2 reads this field during legend construction.
  layer_out$show.legend <- spec$show.legend

  layer_out$params$.ggpop_facet <- if (.facet_explicit) facet_col else NULL

  list(
    layer = layer_out,
    facet_col = if (.facet_explicit) facet_col else NULL,
    df_pop = df_final,
    has_alpha_mapping = !is.null(alpha_by_legend)
  )
}
