# Purpose: Shiny demo of an interactive ggpop population chart. One tab uses
#          ggiraph (hover a group, click to select it); the other uses a plain
#          plotOutput() with Shiny's own click handling. Hovering or clicking a
#          legend icon highlights or selects its group (needs ggiraph 0.9.5 or
#          later). Two sliders set the icon and legend sizes, and a checkbox
#          switches equal-area icon sizing on and off.
# Run:     shiny::runApp(system.file("shiny-examples", "interactive-population",
#                                    package = "ggpop"))
# Author:  Jorge Roa
# ISS:     #415
# Version: #414
# Date:    2026-12-10

library(shiny)
library(ggplot2)
library(ggiraph)
library(ggpop)

v_group_colours <- c(Women = "#D1495B", Men = "#00798C")

ui <- fluidPage(
  titlePanel("ggpop: interactive population chart"),
  sidebarLayout(
    sidebarPanel(
      sliderInput("n_people", "People shown", min = 20, max = 300, value = 100, step = 10),
      sliderInput("pct_women", "Women (%)", min = 0, max = 100, value = 55),
      selectInput(
        "icon_women", "Icon for women",
        c("person-dress", "user (solid)" = "fas fa-user", "child-dress")
      ),
      selectInput("icon_men", "Icon for men", c("person", "user-tie", "child")),
      sliderInput("icon_scale", "Icon size (relative)", min = 0.5, max = 1.5, value = 1, step = 0.1),
      sliderInput("legend_size", "Legend icon size", min = 4, max = 16, value = 8, step = 1),
      verbatimTextOutput("size_code"),
      checkboxInput("equal_area", "Equal-area icons", value = FALSE),
      helpText(
        "A wide icon covers more area than a narrow one, so its group looks",
        "larger than its count. Tick the box to give every icon the same area."
      )
    ),
    mainPanel(
      tabsetPanel(
        tabPanel(
          "ggiraph",
          girafeOutput("pop_interactive", height = "520px"),
          verbatimTextOutput("selected_group")
        ),
        tabPanel(
          "Plot click",
          plotOutput("pop_static", height = "520px", click = "pop_click"),
          verbatimTextOutput("clicked_person")
        )
      )
    )
  )
)

server <- function(input, output, session) {
  df_people <- reactive({
    n_women <- round(input$n_people * input$pct_women / 100)
    n_men <- input$n_people - n_women

    df_groups <- data.frame(
      sex = c("Women", "Men"),
      icon = c(input$icon_women, input$icon_men),
      n = c(n_women, n_men)
    )
    df_groups$tip <- sprintf(
      "%s: %d of %d (%.0f%%)",
      df_groups$sex, df_groups$n, input$n_people,
      100 * df_groups$n / input$n_people
    )

    df_groups[rep(seq_len(nrow(df_groups)), times = df_groups$n), ]
  })

  icon_size <- reactive(input$icon_scale * 20 / sqrt(input$n_people))

  output$size_code <- renderText(
    sprintf(
      "geom_pop(size = %.2f)\nscale_legend_icon(size = %g)",
      icon_size(), input$legend_size
    )
  )

  pop_plot <- reactive({
    ggplot(
      df_people(),
      aes(icon = icon, group = sex, colour = sex, tooltip = tip, data_id = sex)
    ) +
      geom_pop(size = icon_size(), seed = 1, equal_area = input$equal_area) +
      scale_colour_manual_interactive(
        values = v_group_colours,
        data_id = function(breaks) breaks
      ) +
      theme_pop() +
      scale_legend_icon(size = input$legend_size)
  })

  output$pop_interactive <- renderGirafe({
    girafe(
      ggobj = pop_plot(),
      width_svg = 7,
      height_svg = 5.5,
      options = list(
        opts_hover(css = "filter:brightness(60%);cursor:pointer;", linked = TRUE),
        opts_hover_inv(css = "opacity:0.25;"),
        opts_hover_key(css = "filter:brightness(60%);cursor:pointer;"),
        opts_selection(
          type = "single",
          css = "filter:drop-shadow(0 0 1.5px #000000);",
          linked = TRUE
        )
      )
    )
  })

  output$selected_group <- renderText({
    if (length(input$pop_interactive_selected) == 0) {
      "Click an icon or a legend icon to select its group."
    } else {
      paste("Selected group:", input$pop_interactive_selected)
    }
  })

  output$pop_static <- renderPlot(pop_plot())

  output$clicked_person <- renderText({
    df_near <- nearPoints(pop_plot()$data, input$pop_click, threshold = 15, maxpoints = 1)
    if (nrow(df_near) == 0) {
      "Click an icon."
    } else {
      df_near$tip
    }
  })
}

shinyApp(ui, server)
