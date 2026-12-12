testthat::test_that("a geom reads the plot it is added to, not the last plot created", {
  df_target <- data.frame(x = c(1, 2, 3), y = c(3, 1, 2), kind = c("a", "b", "c"))
  df_unrelated <- data.frame(x = c(1, 2), y = c(1, 2), other = c("u", "v"))

  p_target <- ggplot2::ggplot(df_target, ggplot2::aes(x, y, colour = kind))
  p_unrelated <- ggplot2::ggplot(df_unrelated, ggplot2::aes(x, y, colour = other))

  p <- p_target + geom_icon_point(icon = "star")

  testthat::expect_identical(nrow(ggplot2::layer_data(p)), 3L)
})

testthat::test_that("ggiraph tooltips land on the icon of their own row", {
  testthat::skip_if_not_installed("ggiraph")

  df_points <- data.frame(
    x = c(3, 1, 2, 4),
    y = c(1, 1, 1, 1),
    icon = c("star", "heart", "star", "heart"),
    tip = c("third", "first", "second", "fourth")
  )
  p <- ggplot2::ggplot(
    df_points,
    ggplot2::aes(x, y, icon = icon, tooltip = tip)
  ) +
    geom_icon_point(size = 2)

  svg <- ggiraph::girafe(ggobj = p)$x$html
  v_image <- regmatches(svg, gregexpr("<image [^>]*title=[^>]*>", svg))[[1]]
  v_x <- as.numeric(sub(".* x=['\"]([0-9.]+)['\"].*", "\\1", v_image))
  v_title <- sub(".*title=['\"]([^'\"]*)['\"].*", "\\1", v_image)

  testthat::expect_identical(
    v_title[order(v_x)],
    c("first", "second", "third", "fourth")
  )
})

testthat::test_that("fetch_df_coordinates() reads from ggpop.cache_dir without downloading", {
  dir_cache <- tempfile("ggpop-cache")
  dir.create(dir_cache)
  old_options <- options(ggpop.cache_dir = dir_cache)
  on.exit(options(old_options), add = TRUE)
  on.exit(unlink(dir_cache, recursive = TRUE), add = TRUE)

  df_coordinates_final <- data.frame(size = 10L, pos = 1:10, x1 = 0, y1 = 0)
  save(
    df_coordinates_final,
    file = file.path(dir_cache, "df_coordinates_final_10_1000.rda")
  )

  testthat::expect_no_message(df_read <- fetch_df_coordinates())
  testthat::expect_identical(df_read, df_coordinates_final)
})

testthat::test_that("a failed or invalid coordinate download errors cleanly and caches nothing", {
  testthat::skip_if_not_installed("testthat", "3.1.7")

  dir_cache <- tempfile("ggpop-cache")
  dir.create(dir_cache)
  old_options <- options(ggpop.cache_dir = dir_cache)
  on.exit(options(old_options), add = TRUE)
  on.exit(unlink(dir_cache, recursive = TRUE), add = TRUE)

  l_downloads <- list(
    interrupted = function(url, destfile, ...) {
      writeLines("partial", destfile)
      stop("no network")
    },
    not_the_data = function(url, destfile, ...) {
      writeLines("<html>404</html>", destfile)
      0L
    }
  )

  for (download in l_downloads) {
    testthat::local_mocked_bindings(download.file = download)

    testthat::expect_error(
      suppressMessages(fetch_df_coordinates()),
      class = "ggpop_download_error"
    )
    testthat::expect_identical(list.files(dir_cache), character(0))
  }
})

testthat::test_that("an unreadable cached coordinate file is replaced by a fresh download", {
  testthat::skip_if_not_installed("testthat", "3.1.7")

  dir_cache <- tempfile("ggpop-cache")
  dir.create(dir_cache)
  old_options <- options(ggpop.cache_dir = dir_cache)
  on.exit(options(old_options), add = TRUE)
  on.exit(unlink(dir_cache, recursive = TRUE), add = TRUE)

  cache_file <- file.path(dir_cache, "df_coordinates_final_10_1000.rda")
  writeLines("truncated", cache_file)

  df_coordinates_final <- data.frame(size = 10L, pos = 1:10, x1 = 0, y1 = 0)
  testthat::local_mocked_bindings(
    download.file = function(url, destfile, ...) {
      save(df_coordinates_final, file = destfile)
      0L
    }
  )

  testthat::expect_identical(
    suppressMessages(fetch_df_coordinates()),
    df_coordinates_final
  )
  testthat::expect_identical(
    list.files(dir_cache),
    "df_coordinates_final_10_1000.rda"
  )
})

testthat::test_that("equal_area gives every icon the same area and leaves the default alone", {
  testthat::skip_if_not_installed("rsvg")
  testthat::skip_if_not_installed("magick")

  dir_icons <- tempfile("ggpop-icons")
  dir.create(dir_icons)
  on.exit(unlink(dir_icons, recursive = TRUE), add = TRUE)
  write_icon <- function(name, body) {
    writeLines(
      paste0('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">', body, "</svg>"),
      file.path(dir_icons, paste0(name, ".svg"))
    )
  }
  write_icon("block", '<rect x="10" y="10" width="80" height="80" fill="#000000"/>')
  write_icon("slab", '<rect x="10" y="30" width="80" height="40" fill="#000000"/>')
  write_icon("frame", '<path fill="#000000" fill-rule="evenodd" d="M10 10H90V90H10Z M34 34V66H66V34Z"/>')

  df_icons <- data.frame(
    x = c(1, 2, 3),
    y = c(1, 1, 1),
    icon = c("block", "slab", "frame")
  )
  draw_size <- function(...) {
    p <- ggplot2::ggplot(df_icons, ggplot2::aes(x, y, icon = icon)) +
      geom_icon_point(size = 2, icon_path = dir_icons, ...)
    stats::setNames(ggplot2::layer_data(p)$size, df_icons$icon)
  }

  v_default <- draw_size()
  v_equal <- draw_size(equal_area = TRUE)

  testthat::expect_equal(unname(v_default), rep(v_default[["block"]], 3))
  testthat::expect_equal(v_equal[["block"]] / v_equal[["slab"]], sqrt(0.5), tolerance = 0.02)
  testthat::expect_equal(v_equal[["frame"]], v_equal[["block"]], tolerance = 0.02)
})

testthat::test_that("both geoms draw one interactive icon per legend key under a ggiraph scale", {
  testthat::skip_if_not_installed("ggiraph")
  skip_if_no_coordinates()

  scale_kind <- ggiraph::scale_colour_manual_interactive(
    values = c(cat = "#D1495B", dog = "#00798C"),
    data_id = function(breaks) breaks,
    tooltip = function(breaks) paste("Kind:", breaks),
    guide = ggiraph::guide_legend_interactive()
  )
  legend_keys <- function(p) {
    svg <- ggiraph::girafe(ggobj = p)$x$html
    v_key <- regmatches(svg, gregexpr("<image [^>]*key-id=[^>]*>", svg))[[1]]
    paste(
      sub(".*key-id=['\"]([^'\"]*)['\"].*", "\\1", v_key),
      sub(".*title=['\"]([^'\"]*)['\"].*", "\\1", v_key)
    )
  }
  v_expected <- c("cat Kind: cat", "dog Kind: dog")

  df_points <- data.frame(
    x = c(1, 2),
    y = c(1, 1),
    kind = c("cat", "dog"),
    icon = c("cat", "dog")
  )
  p_points <- ggplot2::ggplot(df_points, ggplot2::aes(x, y, icon = icon, colour = kind)) +
    geom_icon_point(size = 2) +
    scale_kind

  df_people <- data.frame(
    kind = rep(c("cat", "dog"), c(6, 4)),
    icon = rep(c("cat", "dog"), c(6, 4))
  )
  p_people <- ggplot2::ggplot(df_people, ggplot2::aes(icon = icon, group = kind, colour = kind)) +
    geom_pop(size = 2, seed = 1) +
    scale_kind

  testthat::expect_identical(sort(legend_keys(p_points)), v_expected)
  testthat::expect_identical(sort(legend_keys(p_people)), v_expected)
})
