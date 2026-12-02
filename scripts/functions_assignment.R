# Shared helpers for the held-out tone assignment scripts: methods_candidates.qmd,
# finalist_methods.qmd,
# methods_heldout.qmd and prereg_models_glmnet.qmd (and the archived scripts they were
# merged from). This file is the only place these functions are defined.
#
# Source after functions_llmpanel.R, which defines tone_levels and pref_cols.
# Requires tidyverse; prep_style() also needs lme4.
#
# Several functions read objects from the calling script:
#   panel_long: one row per message rating (from format_eda(long = TRUE))
#   ids:        respondent ids in a fixed order (from prep_preferences())
#   P:          respondent x tone matrix of stated preferences, rows in the order of `ids`
#
# Contents
#   1. Data:        prep_preferences(), prep_style()
#   2. Methods:     fixed(), pref_ordered_weights(), own_order(), own_order_plain(),
#                   own_top_three(), best_case_top_three(), own_order_rules(),
#                   prep_model_data(), model_order(), style_cols(), as_style(),
#                   model_order_style(), model_order_feedback(), feedback_only(),
#                   upsample_cells(), upsampler(), augment_cached(), glmnet_order()
#   3. Resampling:  make_folds(), make_respondent_folds()
#   4. Scoring:     evaluate_methods(), method_metrics(), group_test()
#   5. Labels:      rotation_label()

# ---------------------------------------------------------------------------
# 1. Data
# ---------------------------------------------------------------------------

# Stated preferences in the shapes the assignment scripts use. Returns a list:
#   pref_wide:    one row per respondent (subid plus the five preference scores), by subid
#   ids, n:       respondent ids in that order, and how many there are
#   P:            respondent x tone matrix of preference scores (columns = tone_levels)
#   pref_by_tone: long format (subid, tone, pref)
prep_preferences <- function(panel_long) {
  pref_wide <- panel_long |>
    dplyr::distinct(subid, dplyr::across(dplyr::all_of(pref_cols))) |>
    dplyr::arrange(subid)
  stopifnot(!anyDuplicated(pref_wide$subid), !anyNA(pref_wide))

  P <- as.matrix(pref_wide[, pref_cols])
  colnames(P) <- tone_levels

  list(
    pref_wide = pref_wide,
    ids = pref_wide$subid,
    n = nrow(pref_wide),
    P = P,
    pref_by_tone = pref_wide |>
      tidyr::pivot_longer(-subid, names_to = "tone", names_prefix = "pref_",
                          values_to = "pref"))
}

# Ratings for one style setting ("both" pools formal and informal; "informal" uses
# informal messages only). Fits a mixed model that separates stable person-by-tone
# differences from message-level noise. Returns a list:
#   styles:         the setting
#   M:              respondent x tone matrix of mean ratings, rows in the order of `ids`
#   n_per_tone:     messages behind each respondent's tone mean (3 informal, 6 pooled)
#   sd_person_tone: SD of stable person-by-tone differences
#   sd_resid:       residual (message-level) SD, used for the noise-corrected metrics
prep_style <- function(styles) {
  d <- if (styles == "informal") dplyr::filter(panel_long, style == "informal") else panel_long

  wide <- d |>
    dplyr::summarise(rating = mean(rating_num, na.rm = TRUE), .by = c(subid, tone)) |>
    tidyr::pivot_wider(names_from = tone, values_from = rating) |>
    dplyr::arrange(subid)
  stopifnot(identical(wide$subid, ids), !anyNA(wide[, tone_levels]))

  form <- if (styles == "informal") {
    rating_num ~ tone + context + (1 | subid) + (1 | subid:tone)
  } else {
    rating_num ~ tone + context + style + (1 | subid) + (1 | subid:tone)
  }
  m <- lme4::lmer(form, data = dplyr::mutate(d, subid = factor(subid)), REML = TRUE)

  list(
    styles = styles,
    M = as.matrix(wide[, tone_levels]),
    n_per_tone = nrow(d) / (dplyr::n_distinct(d$subid) * length(tone_levels)),
    sd_person_tone = attr(lme4::VarCorr(m)[["subid:tone"]], "stddev")[[1]],
    sd_resid = sigma(m))
}

# ---------------------------------------------------------------------------
# 2. Methods
# ---------------------------------------------------------------------------
# A method is a function(top, rows) that returns a rows x tone matrix of weights (each
# row sums to 1). `top` is the tones ranked by mean rating among training respondents;
# `rows` are row numbers of P and the rating matrices.

# Same weights for everyone: `weights` go to the top-ranked tones in order
fixed <- function(weights) {
  force(weights)
  function(top, rows) {
    w <- purrr::set_names(numeric(length(tone_levels)), tone_levels)
    w[top[seq_along(weights)]] <- weights
    matrix(w, nrow = length(rows), ncol = length(w), byrow = TRUE,
           dimnames = list(NULL, tone_levels))
  }
}

# Assign `w_sorted` (largest first) by preference order; tied tones share their weights
pref_ordered_weights <- function(p, w_sorted) {
  w <- numeric(length(p))
  w[order(-p)] <- w_sorted
  ave(w, p)
}

# Sample's top three tones, weighted by the person's own preference order.
#   norms: "none"   no norms rule
#          "tier"   norms replaces the third tone when norms is in the person's highest
#                   preference tier (ties for highest count), unless all five are tied
#          "strict" norms replaces the third tone only when norms is preferred strictly
#                   above every other tone
#   ties:  "share"              tied tones split their weights equally
#          "sample"             tied tones are ordered by the sample ranking
#          "sample_if_all_tied" sample ranking only when all three tones are tied;
#                               partial ties still share
own_order <- function(w_sorted, norms = c("none", "tier", "strict"),
                      ties = c("share", "sample", "sample_if_all_tied")) {
  norms <- match.arg(norms)
  ties <- match.arg(ties)
  force(w_sorted)
  function(top, rows) {
    t(vapply(rows, \(i) {
      tones <- top[1:3]
      p_all <- P[i, ]
      others <- p_all[names(p_all) != "norms"]
      swap <- switch(norms,
        none = FALSE,
        tier = p_all[["norms"]] == max(p_all) && min(p_all) < max(p_all),
        strict = p_all[["norms"]] > max(others))
      if (swap && !("norms" %in% tones)) tones[3] <- "norms"

      p <- p_all[tones]                       # `tones` is in sample-rank order
      by_sample <- function() {
        ws <- numeric(length(p))
        ws[order(-p, seq_along(p))] <- w_sorted
        ws
      }
      w_tones <- switch(ties,
        share = pref_ordered_weights(p, w_sorted),
        sample = by_sample(),
        sample_if_all_tied = if (length(unique(p)) == 1) by_sample() else
          pref_ordered_weights(p, w_sorted))

      w <- purrr::set_names(numeric(length(tone_levels)), tone_levels)
      w[tones] <- w_tones
      w
    }, numeric(length(tone_levels))))
  }
}

# Plain own order (2026-11-22): all five tones in the person's own preference order. The
# slots `w_sorted` (largest first) go down that order and every slot after them gets
# nothing; tied tones share the slots they cover. So no sample information is used:
#   2-1-x tiers (two tied first): 40/40/20; 1-4: 50 then 12.5% each; 3-2 or 4-1: the top
#   tier splits 100%; all five tied: 20% each.
own_order_plain <- function(w_sorted) {
  force(w_sorted)
  slot_w <- c(w_sorted, numeric(length(tone_levels) - length(w_sorted)))
  function(top, rows) {
    W <- t(vapply(rows, \(i) pref_ordered_weights(P[i, ], slot_w),
                  numeric(length(tone_levels))))
    colnames(W) <- tone_levels
    W
  }
}

# Each person's OWN top three tones by stated preference, weighted by their preference
# order (own order drop 2). Tones are dropped from the bottom of the person's preference
# order until three remain; within a tied tier the tone with the lowest training-fold
# mean rating goes first (`top` is ranked on the training respondents only). Unlike
# own_order(), the set of tones is personal too, so nothing but tie-breaking comes from
# the sample.
#   ties: "share"  kept tones that are tied on preference share the weights of the
#                  positions they cover (1-2 gives 50/25/25, three tied a third each)
#         "sample" kept ties are ordered by the training-fold ranking too, so everyone
#                  gets `w_sorted` exactly
own_top_three <- function(w_sorted, ties = c("share", "sample")) {
  ties <- match.arg(ties)
  force(w_sorted)
  function(top, rows) {
    t(vapply(rows, \(i) {
      p_ranked <- P[i, top]                       # in sample-rank order
      tones <- top[order(-p_ranked, seq_along(top))[1:3]]   # in kept order
      w <- purrr::set_names(numeric(length(tone_levels)), tone_levels)
      w[tones] <- if (ties == "share") pref_ordered_weights(P[i, tones], w_sorted) else w_sorted
      w
    }, numeric(length(tone_levels))))
  }
}

# Best case (2026-11-22): each person's OWN top three tones by their actual mean
# ratings get `w_sorted`, in that order (ties broken by the training-fold ranking `top`).
# Not a usable method: it reads the very ratings it is scored on, so it is a ceiling for
# any method that assigns `w_sorted` to three tones. Because it picks each person's
# highest observed means, it also benefits from rating noise, so it overstates what a
# perfect assignment of true preferences would achieve.
#   M: respondent x tone matrix of mean ratings for the style setting being scored
best_case_top_three <- function(M, w_sorted) {
  force(M)
  force(w_sorted)
  function(top, rows) {
    t(vapply(rows, \(i) {
      m <- M[i, top]                              # in sample-rank order
      w <- purrr::set_names(numeric(length(tone_levels)), tone_levels)
      w[top[order(-m, seq_along(top))[seq_along(w_sorted)]]] <- w_sorted
      w
    }, numeric(length(tone_levels))))
  }
}

# Revised norms rule (2026-11-21): own order over the four tones norms, legitimizing,
# self efficacy and value affirmation (acknowledging is never assigned). The person's own
# preference order sets the weights: `w_sorted` goes to their top three, and a tone alone
# in their bottom tier gets nothing. Ties in the bottom tier have fixed handling:
#   - norms and legitimizing tied at the bottom: four tones; the tied pair splits the
#     third weight (50/30/10/10 for w_sorted = 50/30/20)
#   - self efficacy and value affirmation tied at the bottom: the same four-tone split
#   - norms tied at the bottom with self efficacy and/or value affirmation: drop norms
#   - legitimizing tied at the bottom with self efficacy and/or value affirmation: drop
#     legitimizing
#   - norms, legitimizing and one of self efficacy / value affirmation tied at the bottom:
#     that self efficacy / value affirmation tone moves up a tier, and norms and
#     legitimizing split the third weight as above
# Other ties (above the bottom tier, or among the three tones left after a drop) follow
# `ties`:
#   "share"  tied tones split their weights; all four tied gives 25% each
#   "sample" tied tones are ordered by the sample ranking (`top`); all four tied gives
#            w_sorted to the sample's top three of the four
own_order_rules <- function(w_sorted, ties = c("share", "sample")) {
  ties <- match.arg(ties)
  force(w_sorted)
  four <- c("norms", "legitimizing", "self_efficacy", "value_affirmation")
  sv <- c("self_efficacy", "value_affirmation")
  function(top, rows) {
    rank_sample <- purrr::set_names(match(four, top), four)
    t(vapply(rows, \(i) {
      p <- P[i, four]
      w <- purrr::set_names(numeric(length(tone_levels)), tone_levels)

      if (length(unique(p)) == 1) {                       # all four tied
        if (ties == "share") {
          w[four] <- 1 / 4
        } else {
          w[four[order(rank_sample)][seq_along(w_sorted)]] <- w_sorted
        }
        return(w)
      }

      bottom <- four[p == min(p)]
      in_bottom <- \(x) x %in% bottom
      sv_bottom <- intersect(bottom, sv)
      q <- p
      if (in_bottom("norms") && length(sv_bottom) > 0 && !in_bottom("legitimizing")) {
        q <- q[names(q) != "norms"]
      } else if (in_bottom("legitimizing") && length(sv_bottom) > 0 && !in_bottom("norms")) {
        q <- q[names(q) != "legitimizing"]
      } else if (length(bottom) == 3 && in_bottom("norms") && in_bottom("legitimizing")) {
        q[sv_bottom] <- q[sv_bottom] + 0.5                # between its tier and the next
      }

      # Slot weights in preference order (sample ranking breaks ties); with four tones the
      # bottom slot gets nothing
      slot_w <- if (length(q) == 4) c(w_sorted, 0) else w_sorted
      wq <- purrr::set_names(numeric(length(q)), names(q))
      wq[order(-q, rank_sample[names(q)])] <- slot_w

      # "share": every tie splits its slots. "sample": ties keep the sample order, except
      # a tied pair at the bottom of four tones, which always splits the third weight.
      groups <- if (ties == "share") q else {
        g <- seq_along(q)
        bottom_pair <- q == min(q)
        if (length(q) == 4 && sum(bottom_pair) == 2) g[bottom_pair] <- 0
        g
      }
      w[names(wq)] <- ave(wq, groups)
      w
    }, numeric(length(tone_levels))))
  }
}

# Within-person preference measures, respondent x tone (rows as in `prefs`):
#   "deviation"    preference minus the respondent's mean preference
#   "standardized" that deviation divided by the respondent's SD across the five tones
#   "rank"         the tone's rank among the respondent's five (ties averaged), minus 3,
#                  so it runs from -2 (least preferred) to 2 (most preferred)
# Respondents who gave every tone the same score get 0 on all three.
pref_measures <- function(prefs, measure = c("deviation", "standardized", "rank")) {
  measure <- match.arg(measure)
  prefs <- as.matrix(prefs)
  dev <- sweep(prefs, 1, rowMeans(prefs))
  out <- switch(measure,
    deviation = dev,
    standardized = {
      s <- apply(prefs, 1, stats::sd)
      sweep(dev, 1, ifelse(s > 0, s, 1), "/")
    },
    rank = t(apply(prefs, 1, rank)) - 3)
  dimnames(out) <- dimnames(prefs)
  out
}

# Model order (2026-11-22). Message-level data for model_order(): one row per message
# rating, with each respondent's preference for the message's tone relative to their own
# mean preference (pref_dev), their mean preference (pref_mean), and the demographics used
# in prereg_models_glmnet.qmd. `styles` is "both" or "informal". Factor levels are fixed
# here so model matrices built for held-out respondents line up with the fitted model.
prep_model_data <- function(styles = c("both", "informal")) {
  styles <- match.arg(styles)
  edu_levels <- c("less_than_high_school_or_ged_degree", "high_school_or_ged",
                  "some_college", "2_year_degree", "4_year_degree", "advanced_degree")
  pref_mean <- rowMeans(P)
  dev <- sweep(P, 1, pref_mean)               # respondent x tone, rows in the order of `ids`
  # Alternative within-person preference measures (see pref_measures()): the deviation
  # divided by the respondent's SD across the five tones, and the tone's centred rank
  z_mat <- pref_measures(P, "standardized")
  rank_mat <- pref_measures(P, "rank")
  d <- if (styles == "informal") dplyr::filter(panel_long, style == "informal") else panel_long
  d |>
    dplyr::filter(subid %in% ids) |>
    dplyr::mutate(row = match(subid, ids)) |>
    dplyr::transmute(
      subid, rating_num,
      pref_dev = dev[cbind(row, match(tone, colnames(dev)))],
      pref_z = z_mat[cbind(row, match(tone, colnames(z_mat)))],
      pref_rank = rank_mat[cbind(row, match(tone, colnames(rank_mat)))],
      pref_mean = pref_mean[row],
      # 1 when the message's tone is in the respondent's top preference tier (ties count)
      pref_top = as.numeric(P[cbind(row, match(tone, colnames(P)))] == apply(P, 1, max)[row]),
      # Raw preference scores and formality preference (used by glmnet_order())
      dplyr::across(dplyr::all_of(c(paste0("pref_", tone_levels), "pref_formality"))),
      tone = factor(tone, levels = tone_levels),
      style = factor(style, levels = c("formal", "informal")),
      context = factor(context, levels = sort(unique(panel_long$context))),
      dem_age = (dem_age - 50) / 10,
      dem_sex = factor(dem_sex, levels = c("female", "male")),
      dem_orientation = factor(dem_orientation, levels = c("straight", "other")),
      dem_ethnicity = factor(dem_ethnicity, levels = c("white_only", "other")),
      dem_minority = factor(dem_minority, levels = c("no", "yes")),
      dem_edu = as.numeric(factor(dem_education, levels = edu_levels)),
      dem_income_10k = dem_income_num / 1e4) |>
    # Demographic cell (sex x ethnicity x orientation, 8 cells) and cell x tone, for the
    # shrunk-demographics version of model_order()
    dplyr::mutate(dem_cell = interaction(dem_sex, dem_ethnicity, dem_orientation, sep = "/"),
                  cell_tone = interaction(dem_cell, tone, sep = "|"))
}

# Model order: a mixed model fitted on the training respondents' message ratings
# predicts each held-out respondent's rating of every tone from their stated preferences
# (and, if `demographics`, their demographics). Tones are ordered by predicted rating and
# grouped into tiers: walking down the order, a tone joins the current tier unless its
# predicted rating is significantly below the tier's top tone (two-sided test at `alpha`,
# using the contrast's standard error from the model's covariance matrix). `slot_w` gives
# the weights by position, and its length sets how many tones are kept (50/30/20 keeps
# three, 50/30/10/10 keeps four). The tones kept are always the top ones by predicted
# rating, even when a dropped tone is not significantly below a kept one; kept tones in
# the same tier share the weights of the positions they cover.
#   data: from prep_model_data(), for the style setting being scored
# Model (fixed part): rating_num ~ tone * pref_dev + pref_mean + context (+ style when
# both styles are used) (+ tone x each demographic), with random intercepts for respondent
# and respondent x tone. `extra_terms` adds terms to the fixed part (e.g. "tone:pref_mean",
# or "tone * pref_top" for a separate effect of having the tone in the top preference
# tier). `tiers = FALSE` skips the significance tiers and uses the strict predicted order.
# `demographics = "shrunk"` replaces the fixed tone x demographic terms with a random
# deviation for each demographic cell (sex x ethnicity x orientation) and tone,
# (1 | cell_tone): each cell's tone pattern is pulled toward the overall one in proportion
# to how little data the cell has, and the pull is complete if cells do not differ. A
# held-out respondent gets their cell's shrunk deviations; the tier test adds those
# deviations' conditional variances (treated as independent of the fixed effects).
# `slopes` pools the five tones' preference slopes, using the training fold only
# (preference-only model):
#   "separate" one slope per tone (the default)
#   "grouped"  tones whose slopes are not significantly below the top slope of their
#              group (two-sided at `alpha`) share one slope; the model is refitted with a
#              slope per group
#   "shrunk"   each slope is pulled toward the precision-weighted mean slope by empirical
#              Bayes, in proportion to how little the fold's slopes truly differ relative
#              to their uncertainty. The tier test keeps the separate-slopes covariance.
# `exclude_tones` (e.g. "acknowledging") are never assigned; the model is still fitted on
# every rating, so the other tones' predictions are unchanged.
# `context_terms` lets the tone order depend on the risk context, for a separate rotation
# per context (call the returned function with `context`): "means" adds tone x context,
# "means_slopes" also lets the preference slopes differ by context.
# `order_slopes = TRUE` fits tone x pref_dev x survey order (data needs a pref_order factor
# with levels prefs_first, messages_first), so the tone means and preference slopes can
# differ by whether the preference survey came first; every held-out respondent is then
# predicted as prefs_first, the order a deployed system would have.
# `pref_measure` chooses the within-person preference measure that plays the role of
# pref_dev: "deviation" (the default), "standardized" or "rank" (see pref_measures()).
# `augment` (from upsampler()) adds synthetic respondents from the smaller demographic
# cells to each training fold before fitting (the held-out respondents are unchanged).
# `random_effects = FALSE` fits the same fixed part by ordinary least squares (lm()), with
# no random intercepts. Its tier tests use the OLS covariance, which treats every rating
# as independent; `cluster_se = TRUE` uses a covariance clustered by respondent instead
# (sandwich::vcovCL, HC1).
# Fits are cached by training set, so methods that share a model (e.g. drop 1 vs drop 2)
# fit it once per fold.
model_order <- function(slot_w, data, demographics = FALSE, alpha = 0.05, extra_terms = NULL,
                        tiers = TRUE, slopes = c("separate", "grouped", "shrunk"),
                        pref_measure = c("deviation", "standardized", "rank"),
                        order_slopes = FALSE,
                        context_terms = c("none", "means", "means_slopes"),
                        exclude_tones = NULL, augment = NULL, random_effects = TRUE,
                        cluster_se = FALSE) {
  force(slot_w); force(data); force(demographics); force(alpha); force(extra_terms); force(tiers)
  force(augment); force(random_effects); force(cluster_se)
  stopifnot("random_effects = FALSE is only set up for the separate-slopes model without shrunk demographics or augmenting" =
              random_effects || (slopes[1] == "separate" && !identical(demographics, "shrunk") &&
                                   is.null(augment)),
            "cluster_se applies only with random_effects = FALSE" = !cluster_se || !random_effects)
  stopifnot("augment is only set up for the separate-slopes model" =
              is.null(augment) || slopes[1] == "separate")
  context_terms <- match.arg(context_terms)
  slopes <- match.arg(slopes)
  pref_measure <- match.arg(pref_measure)
  stopifnot("order_slopes needs a pref_order column (levels prefs_first, messages_first)" =
              !order_slopes || "pref_order" %in% names(data),
            "order_slopes is only set up for the preference-only model with separate slopes" =
              !order_slopes || (isFALSE(demographics) && is.null(extra_terms) && slopes == "separate"))
  # The within-person preference measure used as `pref_dev` (see pref_measures())
  if (pref_measure == "standardized") data$pref_dev <- data$pref_z
  if (pref_measure == "rank") data$pref_dev <- data$pref_rank
  stopifnot("slope pooling is only set up for the preference-only model" =
              slopes == "separate" || (isFALSE(demographics) && is.null(extra_terms)))
  n_keep <- length(slot_w)
  slot_w <- c(slot_w, numeric(length(tone_levels) - length(slot_w)))
  dem_terms <- c("dem_age", "dem_sex", "dem_orientation", "dem_ethnicity",
                 "dem_minority", "dem_edu", "dem_income_10k")
  both_styles <- dplyr::n_distinct(data$style) > 1
  shrunk <- identical(demographics, "shrunk")
  fixed_dem <- isTRUE(demographics)
  rhs <- paste(if (order_slopes) "tone * pref_dev * pref_order" else "tone * pref_dev",
               "+ pref_mean + context",
               switch(context_terms, none = "", means = "+ tone:context",
                      means_slopes = "+ tone:context + tone:pref_dev:context + pref_dev:context"),
               if (both_styles) "+ style" else "",
               if (fixed_dem) paste0("+ tone * (", paste(dem_terms, collapse = " + "), ")") else "",
               if (!is.null(extra_terms)) paste("+", extra_terms) else "")
  fixed_rhs <- stats::as.formula(paste("~", rhs))
  full <- stats::as.formula(paste("rating_num ~", rhs, "+ (1 | subid) + (1 | subid:tone)",
                                  if (shrunk) "+ (1 | cell_tone)" else ""))
  # One row per respondent for building prediction rows
  person <- data |> dplyr::distinct(subid, pref_mean, dem_cell, dplyr::across(dplyr::all_of(dem_terms)))
  stopifnot(identical(person$subid[match(ids, person$subid)], ids))
  person <- person[match(ids, person$subid), ]
  crit <- stats::qnorm(1 - alpha / 2)
  model_key <- paste(demographics, both_styles, nrow(data), extra_terms, pref_measure,
                     if (order_slopes) "order" else "", context_terms, sep = "_")
  if (!is.null(augment)) model_key <- paste(model_key, attr(augment, "label"), sep = "_")
  if (!random_effects) model_key <- paste(model_key, if (cluster_se) "ols_cluster" else "ols", sep = "_")
  pref_pred <- pref_measures(P, pref_measure)   # the same measure for prediction rows
  cache <- model_order_cache

  # `context` (a level of data$context) gives the rotation for that risk context; it only
  # changes the rotation when the model has context terms
  # `ranks = TRUE` returns the predicted ratings and tiers (list(pred, tier)) instead of
  # weights, so many weight splits can be applied to one set of predictions
  function(top, rows, train, context = NULL, ranks = FALSE) {
    ctx <- if (is.null(context)) levels(data$context)[1] else context
    key <- paste(model_key, length(train), sum(as.numeric(train)), sum(as.numeric(train)^2))
    if (is.null(cache[[key]])) {
      dtrain <- dplyr::filter(data, subid %in% ids[train])
      if (!is.null(augment)) dtrain <- augment_cached(augment, dtrain, train)
      if (random_effects) {
        m <- lme4::lmer(full, data = dtrain, control = lme4::lmerControl(calc.derivs = FALSE))
        fit <- list(beta = lme4::fixef(m), V = as.matrix(stats::vcov(m)))
      } else {
        m <- stats::lm(stats::as.formula(paste("rating_num ~", rhs)), data = dtrain)
        keep_b <- !is.na(stats::coef(m))   # drop aliased columns, as lmer does
        V <- if (cluster_se) sandwich::vcovCL(m, cluster = dtrain$subid, type = "HC1") else stats::vcov(m)
        fit <- list(beta = stats::coef(m)[keep_b], V = as.matrix(V)[keep_b, keep_b])
      }
      if (shrunk) {
        # Shrunk cell x tone deviations (BLUPs) and their conditional variances
        re <- lme4::ranef(m, condVar = TRUE)$cell_tone
        fit$blup <- purrr::set_names(re[[1]], rownames(re))
        fit$blup_var <- purrr::set_names(as.numeric(attr(re, "postVar")), rownames(re))
      }
      cache[[key]] <- fit
    }
    fit <- cache[[key]]
    form_rhs <- fixed_rhs
    slope_adj <- purrr::set_names(numeric(length(tone_levels)), tone_levels)

    if (slopes != "separate") {
      # Each tone's preference slope from the separate-slopes fit, and their covariance
      L <- matrix(0, length(tone_levels), length(fit$beta),
                  dimnames = list(tone_levels, names(fit$beta)))
      L[, "pref_dev"] <- 1
      for (t in tone_levels[-1]) L[t, paste0("tone", t, ":pref_dev")] <- 1
      b_s <- drop(L %*% fit$beta)
      V_s <- L %*% fit$V %*% t(L)
      se2 <- diag(V_s)

      if (slopes == "shrunk") {
        # Empirical Bayes: pull each slope toward the precision-weighted mean slope, by
        # tau^2 / (tau^2 + se^2), where tau^2 is the fold's estimate of how much the true
        # slopes differ (method of moments, floored at zero)
        m_s <- sum(b_s / se2) / sum(1 / se2)
        tau2 <- max(0, stats::var(b_s) - mean(se2))
        b_star <- m_s + tau2 / (tau2 + se2) * (b_s - m_s)
        slope_adj <- b_star - b_s
      } else {
        gkey <- paste(key, "grouped")
        if (is.null(cache[[gkey]])) {
          # Group tones whose slopes are not significantly below the top slope of their
          # group, then refit with one shared slope per group
          ord_s <- order(-b_s)
          grp <- integer(length(b_s)); grp[ord_s[1]] <- 1L; g_top <- ord_s[1]
          for (k in ord_s[-1]) {
            z <- (b_s[g_top] - b_s[k]) / sqrt(V_s[g_top, g_top] + V_s[k, k] - 2 * V_s[g_top, k])
            if (z > crit) { grp[k] <- grp[g_top] + 1L; g_top <- k } else grp[k] <- grp[g_top]
          }
          grp <- purrr::set_names(grp, tone_levels)
          pd_names <- paste0("pd_g", seq_len(max(grp)))
          add_pd <- \(d) { for (g in seq_len(max(grp))) d[[pd_names[g]]] <- d$pref_dev * (grp[as.character(d$tone)] == g); d }
          rhs_g <- paste("tone +", paste(pd_names, collapse = " + "), "+ pref_mean + context",
                         if (both_styles) "+ style" else "")
          m_g <- lme4::lmer(stats::as.formula(paste("rating_num ~", rhs_g, "+ (1 | subid) + (1 | subid:tone)")),
                            data = add_pd(dplyr::filter(data, subid %in% ids[train])),
                            control = lme4::lmerControl(calc.derivs = FALSE))
          cache[[gkey]] <- list(beta = lme4::fixef(m_g), V = as.matrix(stats::vcov(m_g)),
                                rhs = stats::as.formula(paste("~", rhs_g)), groups = grp,
                                add_pd = add_pd)
        }
        fit <- cache[[gkey]]
        form_rhs <- fit$rhs
      }
    }

    out <- t(vapply(rows, \(i) {
      nd <- person[rep(i, length(tone_levels)), ] |>
        dplyr::mutate(tone = factor(tone_levels, levels = tone_levels),
                      pref_dev = pref_pred[i, tone_levels],
                      pref_top = as.numeric(P[i, tone_levels] == max(P[i, ])),
                      context = factor(ctx, levels = levels(data$context)),
                      style = factor("informal", levels = levels(data$style)))
      if (slopes == "grouped") nd <- fit$add_pd(nd)
      # Survey-order slopes: predict everyone as if the preference survey came first (the
      # only order a deployed system sees)
      if (order_slopes) nd$pref_order <- factor("prefs_first", levels = levels(data$pref_order))
      X <- stats::model.matrix(form_rhs, nd)[, names(fit$beta), drop = FALSE]
      # Shrunk slopes: move each tone's prediction by (shrunk slope - estimated slope) x
      # the respondent's preference deviation for that tone
      pred <- drop(X %*% fit$beta) + slope_adj * nd$pref_dev
      # Shrunk demographics: add the respondent's cell x tone deviations (0 for a cell not
      # seen in training), and their conditional variances to the contrast variances
      b <- b_var <- numeric(length(tone_levels))
      if (shrunk) {
        cell_keys <- paste(as.character(person$dem_cell[i]), tone_levels, sep = "|")
        b <- unname(fit$blup[cell_keys]); b[is.na(b)] <- 0
        b_var <- unname(fit$blup_var[cell_keys]); b_var[is.na(b_var)] <- 0
        pred <- pred + b
      }
      # Excluded tones are never assigned: they go to the bottom of the order
      if (length(exclude_tones)) pred[tone_levels %in% exclude_tones] <- -Inf
      ord <- order(-pred)
      # Tiers: compare each tone with the top tone of the current tier
      # With tiers = FALSE every tone is its own tier (a strict predicted order)
      tier <- integer(length(ord)); tier[ord] <- seq_along(ord)
      if (tiers) {
        tier[ord[1]] <- 1L; tier_top <- ord[1]
        for (k in ord[-1]) {
          cvec <- X[tier_top, ] - X[k, ]
          z <- (pred[tier_top] - pred[k]) /
            sqrt(drop(t(cvec) %*% fit$V %*% cvec) + b_var[tier_top] + b_var[k])
          if (z > crit) { tier[k] <- tier[tier_top] + 1L; tier_top <- k } else tier[k] <- tier[tier_top]
        }
      }
      c(pred, tier)
    }, numeric(2 * length(tone_levels))))
    k <- length(tone_levels)
    pred <- out[, seq_len(k), drop = FALSE]; tier <- out[, k + seq_len(k), drop = FALSE]
    dimnames(pred) <- dimnames(tier) <- list(NULL, tone_levels)
    if (ranks) return(list(pred = pred, tier = tier))
    apply_slot_weights(pred, tier, slot_w[seq_len(n_keep)])
  }
}

# ---- Personalized style (2026-11-22) ------------------------------------------------
# Methods that choose a style (formal or informal) as well as tones return weights over
# ten columns, one per style x tone: style_cols() gives their names ("formal_norms", ...,
# "informal_value_affirmation"). They are scored against a respondent x 10 matrix of mean
# ratings in the same column order.
style_cols <- function() {
  paste(rep(c("formal", "informal"), each = length(tone_levels)), tone_levels, sep = "_")
}

# Wrap a five-tone method so every message uses one style for everyone. `top` (ranked over
# the ten style x tone columns) is reduced to that style's tones, in the same order.
as_style <- function(f, style = c("informal", "formal")) {
  style <- match.arg(style)
  force(f)
  prefix <- paste0("^", style, "_")
  function(top, rows, train) {
    top5 <- sub(prefix, "", grep(prefix, top, value = TRUE))
    W5 <- if ("train" %in% names(formals(f))) f(top5, rows, train = train) else f(top5, rows)
    W <- matrix(0, length(rows), 2 * length(tone_levels), dimnames = list(NULL, style_cols()))
    W[, paste(style, tone_levels, sep = "_")] <- W5[, tone_levels]
    W
  }
}

# Model order with a personalized style. A mixed model fitted on the training respondents'
# formal and informal ratings predicts each person's rating of every tone in each style.
# For each style, the top length(slot_w) tones get `slot_w` as in model_order() (tiers by
# significance, kept tones in a tier share their positions' weights); the person gets the
# style whose rotation has the higher predicted mean rating, for every tone in it.
#   data:        prep_model_data("both") (both styles)
#   style_terms: "formality" style x tone and style x formality preference
#                "slopes"    as "formality", plus a separate preference slope for every
#                            style x tone
# Random effects: person, person x tone and person x style. Predictions use fixed effects.
model_order_style <- function(slot_w, data, style_terms = c("formality", "slopes"),
                              alpha = 0.05) {
  style_terms <- match.arg(style_terms)
  force(slot_w)
  force(data)
  stopifnot(dplyr::n_distinct(data$style) == 2)
  n_keep <- length(slot_w)
  rhs <- switch(style_terms,
    formality = "tone * pref_dev + style * tone + style * pref_formality + pref_mean + context",
    slopes = "style * tone * pref_dev + style * pref_formality + pref_mean + context")
  fixed_rhs <- stats::as.formula(paste("~", rhs))
  full <- stats::as.formula(paste("rating_num ~", rhs,
                                  "+ (1 | subid) + (1 | subid:tone) + (1 | subid:style)"))
  person <- dplyr::distinct(data, subid, pref_mean, pref_formality)
  person <- person[match(ids, person$subid), ]
  stopifnot(identical(person$subid, ids))
  dev <- pref_measures(P, "deviation")
  crit <- stats::qnorm(1 - alpha / 2)
  model_key <- paste("style", style_terms, nrow(data))
  cache <- model_order_cache
  ctx <- levels(data$context)[1]

  function(top, rows, train) {
    key <- paste(model_key, length(train), sum(as.numeric(train)), sum(as.numeric(train)^2))
    if (is.null(cache[[key]])) {
      m <- lme4::lmer(full, data = dplyr::filter(data, subid %in% ids[train]),
                      control = lme4::lmerControl(calc.derivs = FALSE))
      cache[[key]] <- list(beta = lme4::fixef(m), V = as.matrix(stats::vcov(m)))
    }
    fit <- cache[[key]]
    W <- t(vapply(rows, \(i) {
      by_style <- lapply(c("formal", "informal"), \(s) {
        nd <- person[rep(i, length(tone_levels)), ] |>
          dplyr::mutate(tone = factor(tone_levels, levels = tone_levels),
                        pref_dev = dev[i, tone_levels],
                        context = factor(ctx, levels = levels(data$context)),
                        style = factor(s, levels = levels(data$style)))
        X <- stats::model.matrix(fixed_rhs, nd)[, names(fit$beta), drop = FALSE]
        pred <- drop(X %*% fit$beta)
        # Tiers: compare each tone with the top tone of the current tier
        ord <- order(-pred)
        tier <- integer(length(ord)); tier[ord[1]] <- 1L; tier_top <- ord[1]
        for (k in ord[-1]) {
          cvec <- X[tier_top, ] - X[k, ]
          z <- (pred[tier_top] - pred[k]) / sqrt(drop(t(cvec) %*% fit$V %*% cvec))
          if (z > crit) { tier[k] <- tier[tier_top] + 1L; tier_top <- k } else tier[k] <- tier[tier_top]
        }
        w <- numeric(length(tone_levels))
        keep <- ord[seq_len(n_keep)]
        w[keep] <- stats::ave(slot_w, tier[keep])
        list(w = w, value = sum(w * pred))
      })
      zeros <- numeric(length(tone_levels))
      if (by_style[[1]]$value > by_style[[2]]$value) c(by_style[[1]]$w, zeros) else
        c(zeros, by_style[[2]]$w)
    }, numeric(2 * length(tone_levels))))
    colnames(W) <- style_cols()
    W
  }
}

# ---- Early feedback (2026-11-22) -----------------------------------------------------
# Model order with early feedback: the preference-only mixed model (as in model_order(),
# informal ratings) is fitted on the training respondents. For each held-out respondent it
# predicts their rating of every tone from their preferences, then updates the predictions
# with their feedback ratings (one per tone, in one context) by empirical Bayes: the
# person and person x tone effects are estimated from the feedback residuals using the
# fold's variance components, so the feedback is shrunk toward the preference-based
# prediction in proportion to how noisy it is. The top length(slot_w) tones by updated
# prediction get `slot_w` in strict order (no tiers).
#   data:             prep_model_data("informal")
#   feedback:         respondent x tone matrix of feedback ratings (rows in the order of
#                     `ids`, columns = tone_levels)
#   feedback_context: the context the feedback messages came from (a level of data$context)
#   use_feedback:     FALSE gives the same model with no update (preferences only), for a
#                     like-for-like comparison
model_order_feedback <- function(slot_w, data, feedback, feedback_context, use_feedback = TRUE) {
  force(slot_w); force(data); force(feedback); force(feedback_context); force(use_feedback)
  rhs <- "tone * pref_dev + pref_mean + context"
  fixed_rhs <- stats::as.formula(paste("~", rhs))
  full <- stats::as.formula(paste("rating_num ~", rhs, "+ (1 | subid) + (1 | subid:tone)"))
  person <- dplyr::distinct(data, subid, pref_mean)
  person <- person[match(ids, person$subid), ]
  stopifnot(identical(person$subid, ids), identical(colnames(feedback), tone_levels))
  dev <- pref_measures(P, "deviation")
  model_key <- paste("feedback", nrow(data))
  cache <- model_order_cache
  k <- length(tone_levels)

  function(top, rows, train) {
    key <- paste(model_key, length(train), sum(as.numeric(train)), sum(as.numeric(train)^2))
    if (is.null(cache[[key]])) {
      m <- lme4::lmer(full, data = dplyr::filter(data, subid %in% ids[train]),
                      control = lme4::lmerControl(calc.derivs = FALSE))
      vc <- as.data.frame(lme4::VarCorr(m))
      cache[[key]] <- list(beta = lme4::fixef(m),
                           s2_person = vc$vcov[vc$grp == "subid"],
                           s2_person_tone = vc$vcov[vc$grp == "subid:tone"],
                           s2_resid = vc$vcov[vc$grp == "Residual"])
    }
    fit <- cache[[key]]
    # Covariance of the feedback ratings, and of the persistent effects (person + person x
    # tone) with them, for one rating per tone
    Sigma <- fit$s2_person * matrix(1, k, k) + diag(fit$s2_person_tone + fit$s2_resid, k)
    C <- fit$s2_person * matrix(1, k, k) + diag(fit$s2_person_tone, k)
    W <- t(vapply(rows, \(i) {
      nd <- person[rep(i, k), ] |>
        dplyr::mutate(tone = factor(tone_levels, levels = tone_levels),
                      pref_dev = dev[i, tone_levels],
                      context = factor(feedback_context, levels = levels(data$context)))
      X <- stats::model.matrix(fixed_rhs, nd)[, names(fit$beta), drop = FALSE]
      pred <- drop(X %*% fit$beta)
      if (use_feedback) pred <- pred + drop(C %*% solve(Sigma, feedback[i, tone_levels] - pred))
      w <- purrr::set_names(numeric(k), tone_levels)
      w[order(-pred, match(tone_levels, top))[seq_along(slot_w)]] <- slot_w
      w
    }, numeric(k)))
    colnames(W) <- tone_levels
    W
  }
}

# Feedback only: the person's top length(slot_w) tones by their feedback ratings alone,
# ties broken by the training-fold ranking `top`
feedback_only <- function(slot_w, feedback) {
  force(slot_w); force(feedback)
  function(top, rows) {
    t(vapply(rows, \(i) {
      w <- purrr::set_names(numeric(length(tone_levels)), tone_levels)
      w[top[order(-feedback[i, top], seq_along(top))[seq_along(slot_w)]]] <- slot_w
      w
    }, numeric(length(tone_levels))))
  }
}

# Weights from predicted ratings and tiers (rows = respondents, columns = tones), as in
# model_order(): the top length(slot_w) tones by predicted rating are kept (the drop
# always happens), and kept tones in the same tier share the weights of the positions they
# cover. Used to apply many weight splits to one set of predictions.
apply_slot_weights <- function(pred, tier, slot_w) {
  n_keep <- length(slot_w)
  W <- t(vapply(seq_len(nrow(pred)), \(r) {
    ord <- order(-pred[r, ])
    keep <- ord[seq_len(n_keep)]
    w <- numeric(ncol(pred))
    w[keep] <- stats::ave(slot_w, tier[r, keep])
    w
  }, numeric(ncol(pred))))
  dimnames(W) <- list(NULL, colnames(pred))
  W
}

# Cache for model_order() and glmnet_order() fits, shared by all such methods in a session
model_order_cache <- new.env()

# ---- Upsampling underrepresented demographic cells (2026-11-23) ----------------------
# Rebalances a training fold's message-level data (from prep_model_data()) across the
# eight demographic cells (sex x ethnicity x orientation) by adding synthetic
# respondents to the smaller cells. Each cell is brought up to over_ratio x the largest
# cell's size (cells already there are left alone). Only training respondents are ever
# resampled; held-out respondents are untouched.
#   "duplicate": random oversampling. Whole respondents (all their ratings) are copied
#                under new ids, as evenly as possible across the cell's members.
#   "smote":     SMOTE (Chawla et al., 2002) at the respondent level. Each synthetic
#                respondent lies on the line between a cell member and one of its k
#                nearest neighbours in the same cell (distance on the standardized
#                preference scores, formality preference, age, education and income).
#                Every numeric column, ratings included, is interpolated with the same
#                random fraction, message by message (each respondent rated the same
#                style x context x tone design); other columns (e.g. minority status)
#                come from whichever of the two is nearer. A cell with one member
#                falls back to duplication.
# Synthetic respondents get new ids (negative when ids are numeric) and carry
# `orig_subid`, the respondent they were built from (originals
# have orig_subid = subid), so inner cross-validation can keep them with their source.
upsample_cells <- function(dtrain, method = c("duplicate", "smote"), over_ratio = 1, k = 5) {
  method <- match.arg(method)
  key_cols <- c("style", "context", "tone")
  dtrain <- dtrain |>
    dplyr::mutate(orig_subid = subid) |>
    dplyr::arrange(subid, style, context, tone)
  person <- dplyr::distinct(dtrain, subid, dem_cell)
  stopifnot(!anyDuplicated(person$subid))
  sizes <- table(person$dem_cell)
  target <- ceiling(over_ratio * max(sizes))
  dist_cols <- c(paste0("pref_", tone_levels), "pref_formality", "dem_age", "dem_edu",
                 "dem_income_10k")
  feat <- dtrain |>
    dplyr::distinct(subid, dplyr::across(dplyr::all_of(dist_cols)))
  feat <- feat[match(person$subid, feat$subid), ]
  Z <- scale(as.matrix(feat[, dist_cols])); Z[is.na(Z)] <- 0
  rows_of <- split(seq_len(nrow(dtrain)), as.character(dtrain$subid))
  num_cols <- setdiff(names(dtrain)[vapply(dtrain, is.numeric, logical(1))], "orig_subid")
  new <- list(); j <- 0L
  for (cell in names(sizes)) {
    members <- which(person$dem_cell == cell)
    n_new <- target - length(members)
    if (n_new <= 0 || !length(members)) next
    # Bases cycle through a shuffled order, so every member is used about equally
    bases <- members[sample.int(length(members))][(seq_len(n_new) - 1) %% length(members) + 1]
    k_eff <- min(k, length(members) - 1)
    for (b in bases) {
      j <- j + 1L
      base <- dtrain[rows_of[[as.character(person$subid[b])]], ]
      out <- base
      if (method == "smote" && k_eff >= 1) {
        others <- setdiff(members, b)
        dd <- colSums((t(Z[others, , drop = FALSE]) - Z[b, ])^2)
        nb <- others[order(dd)[seq_len(k_eff)]]
        nb <- nb[sample.int(length(nb), 1)]
        mate <- dtrain[rows_of[[as.character(person$subid[nb])]], ]
        stopifnot(identical(base[key_cols], mate[key_cols]))
        u <- stats::runif(1)
        for (cl in num_cols) {
          v <- base[[cl]] + u * (mate[[cl]] - base[[cl]])
          out[[cl]] <- ifelse(is.na(v), base[[cl]], v)
        }
        if (u > .5) {
          for (cl in setdiff(names(dtrain), c(num_cols, key_cols, "subid", "orig_subid"))) {
            out[[cl]] <- mate[[cl]]
          }
        }
      }
      out$subid <- if (is.numeric(dtrain$subid)) -j else paste0(person$subid[b], "_up", j)
      new[[j]] <- out
    }
  }
  dplyr::bind_rows(dtrain, !!!new)
}

# An upsampling scheme for model_order() and glmnet_order(): returns
# function(dtrain, seed) giving the augmented training data, labelled for the cache. The
# seed is derived from the training set, so every model fitted on a fold sees the same
# synthetic respondents.
upsampler <- function(method = c("duplicate", "smote"), over_ratio = 1, k = 5) {
  method <- match.arg(method)
  f <- function(dtrain, seed) {
    withr::with_seed(seed, upsample_cells(dtrain, method, over_ratio, k))
  }
  attr(f, "label") <- paste(method, over_ratio, k, sep = "_")
  f
}

# The augmented training data for a set of training rows, built once and cached, so the
# models fitted on a fold share it. The seed comes from the training rows.
augment_cached <- function(augment, dtrain, train) {
  key <- paste("aug", attr(augment, "label"), length(train), sum(as.numeric(train)),
               sum(as.numeric(train)^2))
  if (is.null(model_order_cache[[key]])) {
    model_order_cache[[key]] <- augment(dtrain, sum(as.numeric(train)^2) %% 1e7)
  }
  model_order_cache[[key]]
}

# GLMnet order: the winning configuration from prereg_models_glmnet.qmd (the Preferences
# model, lasso), refitted on each training fold, predicts each held-out respondent's rating
# of every tone. Tones are kept in strict order of predicted rating (penalized estimates
# have no standard errors, so there are no tiers): `slot_w` gives the weights by position,
# and its length sets how many tones are kept.
#   data: from prep_model_data(), for the style setting being scored (it carries the raw
#         preference scores and formality preference as well)
# Features: tone x style, the demographics with their tone and style interactions, all
# five preference scores with every preference x tone interaction, and formality
# preference with its style interaction (style terms are left out when only informal
# ratings are used). alpha = 1 (chosen in 22 of 30 outer folds in the preregistered
# analysis); lambda is re-tuned in each training fold by 5-fold inner cross-validation on
# mean absolute error, with inner folds grouped by respondent and assigned by respondent
# order (no random draws). Predictions use the informal style. `demographics = FALSE`
# drops the demographic block and its interactions.
# `augment` (from upsampler()) adds synthetic respondents from the smaller demographic
# cells before fitting. The inner cross-validation then augments each inner training set
# separately and scores lambda on the inner held-out (real) respondents only, so no
# synthetic respondent is ever scored, and none built from a scored respondent is fitted.
glmnet_order <- function(slot_w, data, demographics = TRUE, augment = NULL) {
  force(slot_w); force(data); force(demographics); force(augment)
  n_keep <- length(slot_w)
  slot_w <- c(slot_w, numeric(length(tone_levels) - length(slot_w)))
  pref_terms <- paste0("pref_", tone_levels)
  dem_terms <- c("dem_age", "dem_sex", "dem_orientation", "dem_ethnicity",
                 "dem_minority", "dem_edu", "dem_income_10k")
  both_styles <- dplyr::n_distinct(data$style) > 1
  dem_block <- paste0("(", paste(dem_terms, collapse = " + "), ")")
  pref_block <- paste0("(", paste(pref_terms, collapse = " + "), ")")
  dem_part <- if (!demographics) "" else if (both_styles) {
    paste0(" + ", dem_block, " + ", dem_block, ":tone + ", dem_block, ":style")
  } else {
    paste0(" + ", dem_block, " + ", dem_block, ":tone")
  }
  rhs <- if (both_styles) {
    paste0("tone * style", dem_part, " + ", pref_block, " + pref_formality + ",
           pref_block, ":tone + pref_formality:style")
  } else {
    paste0("tone", dem_part, " + ", pref_block, " + pref_formality + ", pref_block, ":tone")
  }
  form <- stats::as.formula(paste("~", rhs))
  lambda_grid <- exp(seq(0, -8, length.out = 60))
  person <- data |>
    dplyr::distinct(subid, dplyr::across(dplyr::all_of(c(dem_terms, pref_terms, "pref_formality"))))
  person <- person[match(ids, person$subid), ]
  stopifnot(identical(person$subid, ids))
  model_key <- paste("glmnet", both_styles, nrow(data), demographics, sep = "_")
  if (!is.null(augment)) model_key <- paste(model_key, attr(augment, "label"), sep = "_")
  cache <- model_order_cache

  function(top, rows, train) {
    key <- paste(model_key, length(train), sum(as.numeric(train)), sum(as.numeric(train)^2))
    if (is.null(cache[[key]])) {
      dtrain <- dplyr::filter(data, subid %in% ids[train])
      if (is.null(augment)) {
        x <- stats::model.matrix(form, dtrain)[, -1, drop = FALSE]
        foldid <- (match(dtrain$subid, ids[train]) - 1) %% 5 + 1
        cvfit <- glmnet::cv.glmnet(x, dtrain$rating_num, alpha = 1, lambda = lambda_grid,
                                   foldid = foldid, type.measure = "mae")
        cache[[key]] <- list(fit = cvfit, cols = colnames(x), lambda = cvfit$lambda.min)
      } else {
        # Inner folds by respondent order, as above; each inner training set is augmented
        inner <- (seq_along(train) - 1) %% 5 + 1
        mae <- vapply(1:5, \(v) {
          d_in <- augment_cached(augment, dplyr::filter(data, subid %in% ids[train[inner != v]]),
                                 train[inner != v])
          d_out <- dplyr::filter(data, subid %in% ids[train[inner == v]])
          x_in <- stats::model.matrix(form, d_in)[, -1, drop = FALSE]
          x_out <- stats::model.matrix(form, d_out)[, -1, drop = FALSE][, colnames(x_in), drop = FALSE]
          f <- glmnet::glmnet(x_in, d_in$rating_num, alpha = 1, lambda = lambda_grid)
          colMeans(abs(stats::predict(f, x_out) - d_out$rating_num))
        }, numeric(length(lambda_grid)))
        lam <- lambda_grid[which.min(rowMeans(mae))]
        dtrain <- augment_cached(augment, dtrain, train)
        x <- stats::model.matrix(form, dtrain)[, -1, drop = FALSE]
        f <- glmnet::glmnet(x, dtrain$rating_num, alpha = 1, lambda = lambda_grid)
        cache[[key]] <- list(fit = f, cols = colnames(x), lambda = lam)
      }
    }
    g <- cache[[key]]
    nd <- person[rep(rows, each = length(tone_levels)), ] |>
      dplyr::mutate(tone = factor(rep(tone_levels, length(rows)), levels = tone_levels),
                    style = factor("informal", levels = levels(data$style)))
    newx <- stats::model.matrix(form, nd)[, -1, drop = FALSE][, g$cols, drop = FALSE]
    pred <- matrix(as.numeric(stats::predict(g$fit, newx, s = g$lambda)),
                   ncol = length(tone_levels), byrow = TRUE)
    t(apply(pred, 1, \(p) {
      ord <- order(-p)
      w <- numeric(length(tone_levels))
      w[ord[seq_len(n_keep)]] <- slot_w[seq_len(n_keep)]
      purrr::set_names(w, tone_levels)
    }))
  }
}

# ---------------------------------------------------------------------------
# 3. Resampling
# ---------------------------------------------------------------------------

# Repeated k-fold over `items` (respondent ids or row numbers). Returns a list with one
# element per fold: list(rep, fold, test), where `test` holds the held-out items.
make_folds <- function(items, v, repeats) {
  purrr::map(seq_len(repeats), \(r) {
    fold_id <- sample(rep(seq_len(v), length.out = length(items)))
    purrr::map(seq_len(v), \(k) list(rep = r, fold = k, test = items[fold_id == k]))
  }) |>
    unlist(recursive = FALSE)
}

# Repeated k-fold over respondent rows 1..n: a list of test-row vectors
make_respondent_folds <- function(n, folds, repeats) {
  purrr::map(make_folds(seq_len(n), folds, repeats), "test")
}

# ---------------------------------------------------------------------------
# 4. Scoring
# ---------------------------------------------------------------------------

# Held-out weights and expected ratings for every respondent under every method.
#   methods: named list of functions(top, rows) returning a rows x tone weight matrix.
#            A method that also takes a `train` argument (e.g. model_order()) is given the
#            training rows, so it can fit a model on them.
#   M:       respondent x tone matrix of mean ratings (columns = tone_levels), or
#            respondent x style x tone (columns = style_cols()) for style-choosing methods
#   folds:   from make_respondent_folds(); repeats = number of repeats used there
# Tones are ranked on training respondents only. Returns a list:
#   values:  respondent x method matrix of expected ratings
#   weights: for each method, the respondent x tone weights, averaged over the repeats
#            in which the respondent was held out
#   uniform: each respondent's rating under an even rotation of all five tones
evaluate_methods <- function(methods, M, folds, repeats) {
  n <- nrow(M)
  # One weight column per column of M (the five tones, or style x tone; see style_cols())
  W_bar <- purrr::map(methods, \(f) matrix(0, n, ncol(M), dimnames = list(NULL, colnames(M))))
  for (test in folds) {
    train <- setdiff(seq_len(n), test)
    top <- names(sort(colMeans(M[train, , drop = FALSE]), decreasing = TRUE))
    for (nm in names(methods)) {
      f <- methods[[nm]]
      W <- if ("train" %in% names(formals(f))) f(top, test, train = train) else f(top, test)
      W_bar[[nm]][test, ] <- W_bar[[nm]][test, ] + W / repeats
    }
  }
  list(values = sapply(W_bar, \(W) rowSums(W * M)),
       weights = W_bar,
       uniform = rowMeans(M))
}

# Summary of one method on a set of respondents. "Gain" is the expected rating under
# the method minus the rating under an even rotation. Rating noise is removed from the
# spread of gains using the mixed model's residual SD, assuming true gains are normal.
#   e:          result of evaluate_methods()
#   sd_resid:   residual SD from prep_style(); n_per_tone: messages per tone mean
#   harm:       threshold for "clearly" worse or better off (points from an even rotation)
#   idx:        rows (respondents) to summarise
# Returns a named vector:
#   mean, gain:    mean expected rating and mean gain
#   sd_gain:       SD of true gains, after removing rating noise
#   pct_worse:     estimated share whose true expected rating is below an even rotation
#   pct_clearly:   the same, for at least `harm` points below
#   pct_better, pct_clearly_better: the mirror images, above an even rotation (at all,
#                  and by at least `harm` points)
#   pct_worse_raw: share with an observed gain below 0 (not noise-corrected)
method_metrics <- function(e, nm, sd_resid, n_per_tone, harm = 0.25,
                           idx = seq_len(nrow(e$values))) {
  gain <- e$values[idx, nm] - e$uniform[idx]
  W <- e$weights[[nm]][idx, , drop = FALSE]
  noise_var <- sd_resid^2 / n_per_tone * rowSums((W - 1 / ncol(W))^2)
  true_sd <- sqrt(max(var(gain) - mean(noise_var), 0))
  c(mean = mean(e$values[idx, nm]),
    gain = mean(gain),
    sd_gain = true_sd,
    pct_worse = if (true_sd == 0) NA_real_ else pnorm(0, mean(gain), true_sd),
    pct_clearly = if (true_sd == 0) NA_real_ else pnorm(-harm, mean(gain), true_sd),
    pct_better = if (true_sd == 0) NA_real_ else 1 - pnorm(0, mean(gain), true_sd),
    pct_clearly_better = if (true_sd == 0) NA_real_ else 1 - pnorm(harm, mean(gain), true_sd),
    pct_worse_raw = mean(gain < 0))
}

# Does a value differ between the levels of a grouping variable? Levels with fewer than
# 30 respondents are left out. Returns one row: the number of levels kept, the gap
# between the best- and worst-served level, their names, and a Welch one-way test p-value.
group_test <- function(y, g) {
  keep <- !is.na(g) & g %in% names(which(table(g) >= 30))
  y <- y[keep]; g <- factor(g[keep])
  means <- tapply(y, g, mean)
  tibble::tibble(levels = nlevels(g), gap = max(means) - min(means),
                 best = names(which.max(means)), worst = names(which.min(means)),
                 p = if (nlevels(g) < 2) NA_real_ else oneway.test(y ~ g)$p.value)
}

# ---------------------------------------------------------------------------
# 5. Labels
# ---------------------------------------------------------------------------

# A short label for a weight vector, e.g. "SE 50 / VA 30 / Leg 20"
rotation_label <- function(w) {
  short <- c(norms = "Norms", acknowledging = "Ack", legitimizing = "Leg",
             self_efficacy = "SE", value_affirmation = "VA")
  keep <- w[w > 0]
  keep <- keep[order(-keep, names(keep))]
  paste(sprintf("%s %s", short[names(keep)], round(100 * keep)), collapse = " / ")
}
