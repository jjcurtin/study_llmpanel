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

fit <- list(beta = c("(Intercept)" = 2.0711618056670362, toneacknowledging = -0.078538370225084114, 
tonelegitimizing = 0.066880034250906772, toneself_efficacy = 0.28023348368977319, 
tonevalue_affirmation = 0.24406479356883354, pref_dev = 0.35431715625827426, 
pref_mean = 0.55636249585136066, contexthigh_increasing = -0.045754716980972228, 
contextlow_increasing = -0.0066037735847457365, "toneacknowledging:pref_dev" = -0.20797240042632748, 
"tonelegitimizing:pref_dev" = -0.29356211251380693, "toneself_efficacy:pref_dev" = -0.29007549528987903, 
"tonevalue_affirmation:pref_dev" = -0.070281293966577466), V = structure(c(0.043508136681474713, 
-0.0012718282348255392, -0.0012693108871118461, -0.0012542874009394054, 
-0.0012383623943108667, 0.00054281026975774535, -0.0073087054540623107, 
-0.00045159808751603239, -0.00045159808751603239, -0.00057792903760292363, 
-0.0005469232226353438, -0.00065556462702729269, -0.00071120372991806445, 
-0.0012718282348255392, 0.0023184751928379266, 0.0012248082788870931, 
0.0012218867285004003, 0.0012234512734520249, -0.00041857358413722572, 
8.0311064537262897e-06, -2.3365783398499237e-17, -2.3362324515538993e-17, 
0.00056687995599919306, 0.00044239889594041283, 0.00045476188044370523, 
0.00043669942762736736, -0.0012693108871118461, 0.0012248082788870931, 
0.0023163630646081891, 0.001216751541158556, 0.0012165528416885813, 
-0.00040726548852050017, 8.2776716201948654e-06, -2.3430775798890598e-17, 
-2.3427441873979643e-17, 0.00043781119144457962, 0.00027756358481811818, 
0.00045252084112065613, 0.00044152954887019449, -0.0012542874009394054, 
0.0012218867285004003, 0.001216751541158556, 0.0023362155260103824, 
0.0012149907254757032, -0.00039719924981532982, 6.2162819903561564e-06, 
-2.3048201898923363e-17, -2.3044974233961819e-17, 0.00043663604948505089, 
0.00042915665991568762, 0.00014577267739724156, 0.00042119241137779953, 
-0.0012383623943108667, 0.0012234512734520249, 0.0012165528416885813, 
0.0012149907254757032, 0.0023591035149999233, -0.00040088749742802, 
3.1477588814125859e-06, -2.2924388572179132e-17, -2.2921320911070409e-17, 
0.00044506266574338254, 0.00045026028116643515, 0.00044292699452314337, 
0.00010015473833714475, 0.00054281026975774535, -0.00041857358413722572, 
-0.00040726548852050017, -0.00039719924981532982, -0.00040088749742802, 
0.0011991908280291582, -2.3074596128027465e-05, 9.6073300702566614e-18, 
9.597456900454369e-18, -0.0012813855080412954, -0.0012729654628105176, 
-0.001318727456682547, -0.0012670258552929168, -0.0073087054540623107, 
8.0311064537262897e-06, 8.2776716201948654e-06, 6.2162819903561564e-06, 
3.1477588814125859e-06, -2.3074596128027465e-05, 0.0013027176191265516, 
-1.3384381770431197e-16, -1.3384360880412593e-16, 2.4283877900849992e-05, 
1.9269377886745785e-05, 3.5839343360231408e-05, 4.894840562302507e-05, 
-0.00045159808751603239, -2.3365783398499237e-17, -2.3430775798890598e-17, 
-2.3048201898923363e-17, -2.2924388572179132e-17, 9.6073300702566614e-18, 
-1.3384381770431197e-16, 0.00090319617503363786, 0.00045159808751681334, 
-1.0468171795872671e-17, -9.4966746921997278e-18, -1.1307255538700236e-17, 
-1.2311063446061029e-17, -0.00045159808751603239, -2.3362324515538993e-17, 
-2.3427441873979643e-17, -2.3044974233961819e-17, -2.2921320911070409e-17, 
9.597456900454369e-18, -1.3384360880412593e-16, 0.00045159808751681334, 
0.00090319617503363796, -1.0457416605076143e-17, -9.4859670737145058e-18, 
-1.129608604569034e-17, -1.2299378485459277e-17, -0.00057792903760292363, 
0.00056687995599919306, 0.00043781119144457962, 0.00043663604948505089, 
0.00044506266574338254, -0.0012813855080412954, 2.4283877900849992e-05, 
-1.0468171795872671e-17, -1.0457416605076143e-17, 0.0033049939075839407, 
0.0013290563489110631, 0.001319532156726051, 0.0012640249877423756, 
-0.0005469232226353438, 0.00044239889594041283, 0.00027756358481811818, 
0.00042915665991568762, 0.00045026028116643515, -0.0012729654628105176, 
1.9269377886745785e-05, -9.4966746921997278e-18, -9.4859670737145058e-18, 
0.0013290563489110631, 0.0031841551471685531, 0.0013446804603650022, 
0.0012120161157081208, -0.00065556462702729269, 0.00045476188044370523, 
0.00045252084112065613, 0.00014577267739724156, 0.00044292699452314337, 
-0.001318727456682547, 3.5839343360231408e-05, -1.1307255538700236e-17, 
-1.129608604569034e-17, 0.001319532156726051, 0.0013446804603650022, 
0.0035849962966576429, 0.0013821400009614449, -0.00071120372991806445, 
0.00043669942762736736, 0.00044152954887019449, 0.00042119241137779953, 
0.00010015473833714475, -0.0012670258552929168, 4.894840562302507e-05, 
-1.2311063446061029e-17, -1.2299378485459277e-17, 0.0012640249877423756, 
0.0012120161157081208, 0.0013821400009614449, 0.0030788732028675012
), dim = c(13L, 13L), dimnames = list(c("(Intercept)", "toneacknowledging", 
"tonelegitimizing", "toneself_efficacy", "tonevalue_affirmation", 
"pref_dev", "pref_mean", "contexthigh_increasing", "contextlow_increasing", 
"toneacknowledging:pref_dev", "tonelegitimizing:pref_dev", "toneself_efficacy:pref_dev", 
"tonevalue_affirmation:pref_dev"), c("(Intercept)", "toneacknowledging", 
"tonelegitimizing", "toneself_efficacy", "tonevalue_affirmation", 
"pref_dev", "pref_mean", "contexthigh_increasing", "contextlow_increasing", 
"toneacknowledging:pref_dev", "tonelegitimizing:pref_dev", "toneself_efficacy:pref_dev", 
"tonevalue_affirmation:pref_dev"))), rhs = "tone * pref_dev + pref_mean + context", 
    tone_levels = c("norms", "acknowledging", "legitimizing", 
    "self_efficacy", "value_affirmation"), context_levels = c("high_decreasing", 
    "high_increasing", "low_increasing"), alpha = 0.050000000000000003, 
    slot_w = c(0.5, 0.29999999999999999, 0.20000000000000001), 
    n_respondents = 424L, pref_means = c(norms = 5.2594339622641506, 
    acknowledging = 5.5424528301886795, legitimizing = 5.6886792452830193, 
    self_efficacy = 5.7405660377358494, value_affirmation = 5.7900943396226419
    ), rotation_counts = c("acknowledging=20;legitimizing=30;self_efficacy=50" = 2L, 
    "acknowledging=20;legitimizing=40;self_efficacy=40" = 1L, 
    "acknowledging=20;self_efficacy=30;value_affirmation=50" = 8L, 
    "acknowledging=20;self_efficacy=40;value_affirmation=40" = 4L, 
    "acknowledging=20;self_efficacy=50;value_affirmation=30" = 1L, 
    "acknowledging=25;legitimizing=25;self_efficacy=50" = 8L, 
    "acknowledging=25;self_efficacy=25;value_affirmation=50" = 4L, 
    "acknowledging=33.3;legitimizing=33.3;self_efficacy=33.3" = 4L, 
    "acknowledging=33.3;self_efficacy=33.3;value_affirmation=33.3" = 2L, 
    "acknowledging=40;legitimizing=20;self_efficacy=40" = 3L, 
    "legitimizing=20;self_efficacy=30;value_affirmation=50" = 68L, 
    "legitimizing=20;self_efficacy=40;value_affirmation=40" = 144L, 
    "legitimizing=20;self_efficacy=50;value_affirmation=30" = 9L, 
    "legitimizing=25;self_efficacy=25;value_affirmation=50" = 9L, 
    "legitimizing=25;self_efficacy=50;value_affirmation=25" = 19L, 
    "legitimizing=33.3;self_efficacy=33.3;value_affirmation=33.3" = 2L, 
    "legitimizing=40;self_efficacy=40;value_affirmation=20" = 4L, 
    "norms=20;legitimizing=30;self_efficacy=50" = 2L, "norms=20;legitimizing=40;self_efficacy=40" = 1L, 
    "norms=20;self_efficacy=30;value_affirmation=50" = 5L, "norms=20;self_efficacy=40;value_affirmation=40" = 23L, 
    "norms=25;legitimizing=25;self_efficacy=50" = 13L, "norms=25;self_efficacy=25;value_affirmation=50" = 22L, 
    "norms=25;self_efficacy=50;value_affirmation=25" = 4L, "norms=30;legitimizing=20;value_affirmation=50" = 1L, 
    "norms=33.3;acknowledging=33.3;legitimizing=33.3" = 1L, "norms=33.3;legitimizing=33.3;self_efficacy=33.3" = 2L, 
    "norms=33.3;self_efficacy=33.3;value_affirmation=33.3" = 17L, 
    "norms=40;acknowledging=20;self_efficacy=40" = 1L, "norms=40;legitimizing=20;self_efficacy=40" = 11L, 
    "norms=40;self_efficacy=20;value_affirmation=40" = 7L, "norms=40;self_efficacy=40;value_affirmation=20" = 14L, 
    "norms=50;acknowledging=25;self_efficacy=25" = 3L, "norms=50;legitimizing=20;self_efficacy=30" = 1L, 
    "norms=50;legitimizing=25;self_efficacy=25" = 1L, "norms=50;self_efficacy=30;value_affirmation=20" = 3L
    ), created = structure(20780, class = "Date"))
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
