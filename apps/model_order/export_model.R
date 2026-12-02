# Fit the model order finalist on the full sample and save what the Shiny app needs
# (apps/model_order/app.R). Only aggregate results are saved: the fixed effects and
# their covariance, the factor levels used to build prediction rows, the sample mean
# preference for each tone, and how many respondents get each rotation. No
# respondent-level data leaves this script.
#
# Run from the project root:  Rscript apps/model_order/export_model.R
# Rerun whenever the cleaned panel or the finalist model changes.

options(conflicts.policy = "depends.ok")
suppressMessages(library(tidyverse))

source("https://raw.githubusercontent.com/jjcurtin/lab_support/main/format_path.R")
source(here::here("scripts", "functions_llmpanel.R"))
source(here::here("scripts", "functions_assignment.R"))

path_processed <- format_path("llmpanel/data_processed")
raw_panel <- read_csv(here::here(path_processed, "panel.csv"), show_col_types = FALSE)
panel_long <- format_eda(raw_panel, long = TRUE)

prefs <- prep_preferences(panel_long)
ids <- prefs$ids
n <- prefs$n
P <- prefs$P
style_inf <- prep_style("informal")
md <- prep_model_data("informal")

# The finalist: informal ratings, preferences only, 50/30/20 with tiers at alpha = .05
rhs <- "tone * pref_dev + pref_mean + context"
m <- lme4::lmer(as.formula(paste("rating_num ~", rhs, "+ (1 | subid) + (1 | subid:tone)")),
                data = md, control = lme4::lmerControl(calc.derivs = FALSE))

# Every respondent's rotation under the same full-sample fit, for "how common is this
# rotation" (counts only). Keys list each kept tone with its weight, in tone_levels order.
top_inf <- names(sort(colMeans(style_inf$M), decreasing = TRUE))
W <- model_order(c(.50, .30, .20), md)(top_inf, seq_len(n), train = seq_len(n))
rotation_key <- function(w) {
  k <- which(w > 1e-9)
  paste(paste0(names(w)[k], "=", round(100 * w[k], 1)), collapse = ";")
}
rotation_counts <- table(apply(W, 1, rotation_key))

fit <- list(
  beta = lme4::fixef(m),
  V = as.matrix(vcov(m)),
  rhs = rhs,
  tone_levels = tone_levels,
  context_levels = levels(md$context),
  alpha = .05,
  slot_w = c(.50, .30, .20),
  n_respondents = n,
  pref_means = colMeans(P)[tone_levels],   # sample mean preference per tone (presets)
  rotation_counts = setNames(as.integer(rotation_counts), names(rotation_counts)),
  created = Sys.Date())

saveRDS(fit, here::here("apps", "model_order", "model_order_fit.rds"))
cat("Saved model_order_fit.rds:", length(fit$beta), "fixed effects,",
    length(fit$rotation_counts), "distinct rotations among", n, "respondents\n")

# Single-file version to send to collaborators: app.R with the saved results written in
# as R code instead of read from model_order_fit.rds. Edit app.R, not this file, and
# rerun this script to regenerate it.
app <- readLines(here::here("apps", "model_order", "app.R"), encoding = "UTF-8")
load_line <- grep('^fit <- readRDS\\("model_order_fit.rds"\\)$', app)
stopifnot(length(load_line) == 1)
fit_code <- deparse(fit, control = c("keepNA", "keepInteger", "niceNames", "showAttributes",
                                     "digits17"))
# No header: app.R's opening comment block (which describes the two-file setup) is
# dropped, so the file starts with the package check
body_start <- which(app == "")[1] + 1
standalone <- c(
  app[body_start:(load_line - 1)],
  paste("fit <-", fit_code[1]), fit_code[-1],
  app[-seq_len(load_line)])
writeLines(standalone, here::here("apps", "model_order", "model_order_app.R"), useBytes = TRUE)
cat("Saved model_order_app.R (single file,", length(standalone), "lines)\n")
