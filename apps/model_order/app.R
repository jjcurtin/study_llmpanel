# Model order: fill in the tone preference survey and see the message rotation the model
# order finalist assigns (informal messages, 50/30/20 with significance tiers).
#
# Needs model_order_fit.rds in this folder (made by export_model.R). The app uses only
# the saved fixed effects and covariance, never the raw data.
#
# Run from the project root:  shiny::runApp("apps/model_order")

# Install the packages the app needs if they are missing or older than required
# (bslib 0.6.0 added breakpoints()), from CRAN
required <- c(shiny = "1.7.0", bslib = "0.6.0")
needed <- names(required)[vapply(names(required), \(pkg) {
  !requireNamespace(pkg, quietly = TRUE) ||
    utils::packageVersion(pkg) < package_version(required[[pkg]])
}, logical(1))]
if (length(needed)) {
  message("Installing or updating packages for the app: ", paste(needed, collapse = ", "))
  repos <- getOption("repos")
  if (is.null(repos) || any(repos == "@CRAN@")) repos <- "https://cloud.r-project.org"
  utils::install.packages(needed, repos = repos)
}

library(shiny)
library(bslib)

fit <- readRDS("model_order_fit.rds")
tone_levels <- fit$tone_levels

# Tone labels, colours and survey items, in the order the survey asked them (Q1-Q5).
# The item wording below is paraphrased from the tone definitions used to write the
# messages (qualtrics_panel/input/user_prompt/message_categories.csv); replace it with
# the survey's exact wording if it differs.
tones <- data.frame(
  tone = c("legitimizing", "self_efficacy", "acknowledging", "value_affirmation", "norms"),
  label = c("Legitimizing", "Self-efficacy", "Acknowledging", "Value affirmation", "Norms"),
  item = c(
    "I prefer messages that let me know my feelings and experiences are valid.",
    "I prefer messages that make me feel capable and remind me I have the skills to succeed.",
    "I prefer messages that acknowledge my feelings and let me know I have been heard.",
    "I prefer messages that help me connect with what matters most to me.",
    "I prefer messages that remind me others have had similar feelings and struggles."),
  colour = c("#D85A30", "#1D9E75", "#888780", "#7F77DD", "#BA7517"))
rownames(tones) <- tones$tone
scale_labels <- c("Strongly disagree", "Disagree", "Somewhat disagree", "Neutral",
                  "Somewhat agree", "Agree", "Strongly agree")

# ---- The method (mirrors model_order() in scripts/functions_assignment.R) -------------
assign_rotation <- function(pref) {
  pref <- pref[tone_levels]
  nd <- data.frame(
    tone = factor(tone_levels, levels = tone_levels),
    pref_dev = pref - mean(pref),
    pref_mean = mean(pref),
    context = factor(fit$context_levels[1], levels = fit$context_levels))
  X <- model.matrix(as.formula(paste("~", fit$rhs)), nd)[, names(fit$beta), drop = FALSE]
  rownames(X) <- tone_levels
  pred <- drop(X %*% fit$beta)
  se <- sqrt(diag(X %*% fit$V %*% t(X)))

  # Tier walk: down the predicted order, a tone joins the current tier unless it is
  # significantly below the tier's top tone
  ord <- order(-pred)
  crit <- qnorm(1 - fit$alpha / 2)
  tier <- integer(length(ord)); tier[ord[1]] <- 1L; tier_top <- ord[1]
  steps <- data.frame()
  for (k in ord[-1]) {
    cv <- X[tier_top, ] - X[k, ]
    gap <- pred[tier_top] - pred[k]
    z <- gap / sqrt(drop(t(cv) %*% fit$V %*% cv))
    separate <- z > crit
    steps <- rbind(steps, data.frame(tone = tone_levels[k], vs = tone_levels[tier_top],
                                     gap = gap, p = 2 * pnorm(-abs(z)), separate = separate))
    if (separate) { tier[k] <- tier[tier_top] + 1L; tier_top <- k } else tier[k] <- tier[tier_top]
  }

  # Keep the top three by prediction; kept tones in the same tier share their slots
  keep <- ord[seq_along(fit$slot_w)]
  w <- numeric(length(tone_levels))
  w[keep] <- ave(fit$slot_w, tier[keep])
  names(w) <- names(pred) <- names(se) <- names(tier) <- tone_levels
  list(pred = pred, se = se, tier = tier, weight = w, order = tone_levels[ord], steps = steps)
}

rotation_key <- function(w) {
  k <- which(w > 1e-9)
  paste(paste0(names(w)[k], "=", round(100 * w[k], 1)), collapse = ";")
}
rotation_rank <- sort(fit$rotation_counts, decreasing = TRUE)

fmt_p <- function(p) ifelse(p < .001, "p < .001", paste("p =", sub("^0", "", sprintf("%.3f", p))))
ordinal <- function(i) paste0(i, c("th", "st", "nd", "rd", rep("th", 6))[(i %% 10) + 1])

# ---- UI ----------------------------------------------------------------------------------
ui <- page_fillable(
  theme = bs_theme(version = 5, base_font = font_collection("system-ui", "sans-serif")),
  title = "Model order rotation",
  padding = 16,
  layout_columns(
    col_widths = breakpoints(sm = c(12, 12), lg = c(5, 7)),
    card(
      card_header("Tone preferences"),
      p(class = "text-muted small mb-1",
        "How much do you agree with each statement? 1 = strongly disagree, 4 = neutral,",
        "7 = strongly agree."),
      lapply(seq_len(nrow(tones)), \(i) div(
        class = "mb-2",
        radioButtons(paste0("pref_", tones$tone[i]),
                     label = span(class = "small", strong(tones$label[i]), br(), tones$item[i]),
                     choices = setNames(1:7, 1:7), selected = character(0), inline = TRUE))),
      div(class = "small text-muted mb-1", "Presets"),
      div(class = "d-flex gap-2 flex-wrap",
          actionButton("preset_equal", "Equal preferences", class = "btn-sm btn-outline-primary"),
          actionButton("preset_mean", "Mean preferences", class = "btn-sm btn-outline-primary"),
          actionButton("preset_random", "Random", class = "btn-sm btn-outline-primary"),
          actionButton("reset", "Clear answers", class = "btn-sm btn-outline-secondary")),
      uiOutput("progress")),
    layout_columns(
      col_widths = 12,
      card(
        card_header("Your rotation"),
        uiOutput("rotation_bar"),
        uiOutput("rotation_note")),
      card(
        card_header("How the model got there"),
        div(class = "small", style = "white-space: nowrap; overflow-x: auto;",
            tableOutput("prediction_table")),
        uiOutput("tier_steps"),
        p(class = "text-muted small mt-2 mb-0",
          sprintf(paste("Predicted informal message ratings (1-7) from the model order finalist,",
                        "fitted to all %d respondents. The top three tones by prediction are kept",
                        "and given 50/30/20; tones in the same tier share their slots. Tiers use",
                        "unadjusted tests at alpha = .05."), fit$n_respondents))))))

# ---- Server ------------------------------------------------------------------------------
server <- function(input, output, session) {
  # Answers start blank; the rotation appears once all five are answered
  answered <- reactive(vapply(tone_levels, \(t) !is.null(input[[paste0("pref_", t)]]), logical(1)))
  all_answered <- reactive(all(answered()))

  # Fill in every answer (a named vector over tone_levels), or clear them with character(0)
  set_answers <- function(vals) {
    for (t in tone_levels) {
      updateRadioButtons(session, paste0("pref_", t),
                         selected = if (length(vals)) as.character(vals[[t]]) else character(0))
    }
  }

  # Presets. Equal: the same answer for every tone (the level does not change the
  # rotation, only the predicted ratings). Mean: the sample mean preference for each tone,
  # rounded to the nearest scale point. Random: each answer drawn uniformly from 1-7.
  observeEvent(input$preset_equal, set_answers(setNames(rep(4, length(tone_levels)), tone_levels)))
  observeEvent(input$preset_mean, set_answers(round(fit$pref_means)))
  observeEvent(input$preset_random,
               set_answers(setNames(sample(1:7, length(tone_levels), replace = TRUE), tone_levels)))
  observeEvent(input$reset, set_answers(character(0)))

  output$progress <- renderUI({
    if (all_answered()) return(NULL)
    p(class = "text-muted small mt-2 mb-0",
      sprintf("%d of %d statements answered.", sum(answered()), length(tone_levels)))
  })

  res <- reactive({
    req(all_answered())
    pref <- vapply(tone_levels, \(t) as.numeric(input[[paste0("pref_", t)]]), numeric(1))
    c(assign_rotation(pref), list(pref = pref))
  })

  output$rotation_bar <- renderUI({
    if (!all_answered()) {
      return(p(class = "text-muted mb-0", "Answer all five statements to see your rotation."))
    }
    r <- res()
    kept <- r$order[r$weight[r$order] > 0]
    div(style = "display:flex; gap:4px; height:72px;",
        lapply(kept, \(t) div(
          style = sprintf(paste("flex:%f; background:%s; color:white; border-radius:6px;",
                                "display:flex; flex-direction:column; justify-content:center;",
                                "align-items:center; text-align:center; padding:4px;"),
                          r$weight[t], tones[t, "colour"]),
          div(class = "small", tones[t, "label"]),
          div(style = "font-size:1.25rem; font-weight:500;",
              paste0(round(100 * r$weight[t], 1), "%")))))
  })

  output$rotation_note <- renderUI({
    r <- res()
    key <- rotation_key(r$weight)
    count <- if (key %in% names(rotation_rank)) rotation_rank[[key]] else 0L
    txt <- if (count > 0) {
      rank <- match(key, names(rotation_rank))
      sprintf("%d of %d respondents (%.1f%%) were assigned this rotation, the %s most common of %d.",
              count, fit$n_respondents, 100 * count / fit$n_respondents, ordinal(rank),
              length(rotation_rank))
    } else {
      sprintf("No respondent in the sample of %d was assigned exactly this rotation.",
              fit$n_respondents)
    }
    p(class = "mt-3 mb-0", txt)
  })

  output$prediction_table <- renderTable({
    r <- res()
    o <- r$order
    data.frame(
      Tone = tones[o, "label"],
      Preference = as.integer(r$pref[o]),
      Predicted = sprintf("%.2f", r$pred[o]),
      `95% CI` = sprintf("%.2f–%.2f", r$pred[o] - 1.96 * r$se[o], r$pred[o] + 1.96 * r$se[o]),
      Tier = r$tier[o],
      Weight = paste0(round(100 * r$weight[o], 1), "%"),
      check.names = FALSE)
  }, striped = TRUE, spacing = "s", width = "100%", align = "lrrrcr")

  output$tier_steps <- renderUI({
    s <- res()$steps
    tags$ul(class = "small mb-0", lapply(seq_len(nrow(s)), \(i) tags$li(sprintf(
      "%s vs %s: %.2f lower, %s, %s.",
      tones[s$tone[i], "label"], tones[s$vs[i], "label"], s$gap[i], fmt_p(s$p[i]),
      if (s$separate[i]) "starts a new tier" else "same tier"))))
  })
}

shinyApp(ui, server)
