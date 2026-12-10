# Training controls for LLMPanel study for RANDOM FOREST

# NOTES-------------------------------------------------------------------------
# version 1: first version
# version 2: corrected problem with feature selection for the three configurations
# version 3: change hyperparameters to better tune models
# version 4: more hyperparameter tuning
# version 7: switched to one hot encoding for non-binary categorical variables
# version 8: scaled numeric predictors
# version 9: limited scaling to numeric predictors
# version 10: dropped zero variance on message ratings
# version 11: re-start with baseline glmnet 
# version 12: glmnet with final reduced sample (Andrew)
# version 13: glmnet with normalization applied (Andrew - abandoned)
# version 14: xgboost with final reduced sample; same features as v12 glmnet
#             (both education codings, same interactions); no normalization
#             because trees are unaffected by predictor scaling
# version 15: xgboost2 (no early stopping; tunes the number of trees directly
#             at learn_rate 0.03). In v14 early stopping never fired: the lab
#             fit code's validation = 0.2 split is by row, not by subid, so
#             the validation rows share participants with the training rows and
#             the error kept falling. Every v14 model ran to the 5,000-tree cap,
#             the cap did the regularizing, and the lowest learn_rate won.
#             Grid set from a local test on 4 folds (best: depth 2-4, mtry 5,
#             150-800 trees; R2 peaks inside the tree range)
# version 16: random forest (ranger) with the same features and CV as v12,
#             v14 and v15. Grid set from a local test on the same 4 folds as
#             v15: best at mtry 3-5 and min_n 80-200; larger mtry needs larger
#             min_n; R2 is flat from 100 to 1,000 trees, so trees is fixed


# SET GLOBAL PARAMETERS---------------------------------------------------------
version <- "v16"
algorithm <- "random_forest"  # glmnet, random_forest, xgboost, xgboost2

# CONFIGURATIONS ---------------------------------------------------------------
# Two recipes: education as ordinal or collapsed categorical.
# All other feature options (age, income) are constant across configs.
feature_set <- c("edu_ordinal", "edu_collapsed")

# ML PARAMETERS ----------------------------------------------------------------
ml_mode <- "regression"   # regression or classification
resample <- "none" # no resampling; regression problem
y_col_name <- "message_rating" 

# CHTC SPECIFIC CONTROLS----------------------------
configs_per_job <- 200 # a 500-tree fit took about 2-17 s locally (slowest at
                       # mtry 10, min_n 20), so a job is roughly 20-40 min
username <- "a/aksanford" # for setting staging directory (until we have group staging folder)
stage_data <- FALSE # If FALSE .sif will still be staged, just not data_trn
max_idle <- 1000
request_cpus <- 1 
request_memory <- "2000MB" # ranger keeps the whole forest in memory
request_disk <- "1000MB" # <- tune the memory and disk
want_campus_pools <- TRUE 
want_ospool <- TRUE 

# CV SETTINGS-------------------------------------------------------------------
seed_splits <- 102030
cv_resample_type <- "nested" # can be boot, kfold, or nested
cv_resample = NULL # can be repeats_x_folds (e.g., 1_x_10, 10_x_10) or number of bootstraps (e.g., 100)
cv_inner_resample <- "2_x_5" # can also be a single number for bootstrapping (i.e., 100)
cv_outer_resample <- "6_x_5" # outer resample will always be kfold
cv_group <- "subid" # set to NULL if not grouping
cv_strat <- FALSE 

cv_name <- if_else(cv_resample_type == "nested",
                   str_c(cv_resample_type, "_", cv_inner_resample, "_",
                         cv_outer_resample),
                   str_c(cv_resample_type, "_", cv_resample))

# BATCH INFO--------------------------------------------------------------------
source("https://raw.githubusercontent.com/jjcurtin/lab_support/main/format_path.R")

# the name of the batch of jobs to set folder name
name_batch <- str_c("train_", version) 

# the path to the batch of jobs to put the folder name
path_batch <- format_path(str_c("llmpanel/chtc/", name_batch)) 

# location of data set for the batch
path_data <- format_path("llmpanel/data_processed/")
data_trn <- "panel.csv"

# ALGORITHM-SPECIFIC HYPERPARAMETERS--------------------------------------------
# random_forest in the lab's fun_chtc.R: rand_forest(mtry = hp1, min_n = hp2,
# trees = hp3) with the ranger engine (respect.unordered.factors = "order",
# oob.error = FALSE, seed = 102030).
# Every combination is one config: 6 x 6 x 1 = 36 per feature set.
hp1_rf <- c(2, 3, 4, 5, 7, 10)         # mtry, a COUNT of predictors (83 for
                                       # edu_collapsed after step_nzv)
hp2_rf <- c(20, 50, 80, 120, 200, 350) # min_n, the smallest node that is split
hp3_rf <- 500                          # trees
# Local test (4 folds, 1,000 trees, R2): mtry 1 was clearly worse (0.100) and
# mtry 20 never caught up (best 0.114), so the grid is 2 to 10. min_n 5 and
# 500 were each worse than 80 at every mtry from 3 up. R2 at 100, 250, 500 and
# 1,000 trees agreed to 3 decimals, so 500 trees is plenty.

# FORMAT DATA-------------------------------------------------------------------
format_data <- function (d){
  
  likert_cols <- c(
    "pref_legitimizing",
    "pref_self_efficacy",
    "pref_acknowledging",
    "pref_value_affirmation",
    "pref_norms")
  
  d <- d |>
    # Rename vars
    rename( 
           pref_legitimizing = q1_legitimizing_1,
           pref_self_efficacy = q2_self_efficacy_1,
           pref_acknowledging = q3_acknowledging_1,
           pref_value_affirmation = q4_value_affirmation_1,
           pref_norms = q5_norms_1,
           pref_formality = q6_formality_1) |>
    
    # Numericize likert scales
    mutate(across(all_of(likert_cols),
                  ~ case_when(
                    .x == "strongly_disagree" ~ 1,
                    .x == "disagree"          ~ 2,
                    .x == "somewhat_disagree" ~ 3,
                    .x == "neutral"           ~ 4,
                    .x == "somewhat_agree"    ~ 5,
                    .x == "agree"             ~ 6,
                    .x == "strongly_agree"    ~ 7))) |>
    
    # Numericize formality scale
    mutate(
      pref_formality = case_when(
        pref_formality == "strongly_prefer_informal"   ~ 1,
        pref_formality == "moderately_prefer_informal" ~ 2,
        pref_formality == "slightly_prefer_informal"   ~ 3,
        pref_formality == "neutral"                    ~ 4,
        pref_formality == "slightly_prefer_formal"     ~ 5,
        pref_formality == "moderately_prefer_formal"   ~ 6,
        pref_formality == "strongly_prefer_formal"     ~ 7),
      
      # Numericize income scale
      dem_income = case_when(
        dem_income == "Less than $25,000"   ~ 12500,   # Midpoint estimates for each bracket
        dem_income == "$25,000 - $37,499"   ~ 31250,
        dem_income == "$37,500 - $49,999"   ~ 43750,
        dem_income == "$50,000 - $74,999"   ~ 62500,
        dem_income == "$75,000 - $99,999"   ~ 87500,
        dem_income == "$100,000 - $149,999" ~ 125000,
        dem_income == "$150,000 - $199,999" ~ 175000,
        dem_income == "$200,000 or more"    ~ 250000), # The cap for this one is debatable
      
      # Household-adjust income
      dem_income = dem_income / sqrt(dem_n_household),
      
      # Collapse categories for orientation
      dem_orientation = if_else(
        dem_orientation == "straight", "straight", "other"),
      
      # Collapse categories for race
      race_white = !is.na(dem_race_white),
      race_other =
        !is.na(dem_race_native_alaskan) |
        !is.na(dem_race_asian) |
        !is.na(dem_race_hispanic) |
        !is.na(dem_race_black),
      dem_ethnicity = if_else(race_white & !race_other, "white_only", "other")) |> 
    
    # Drop columns not used for modelling
    select(subid, contains("pref_"), contains("dem_"),
           -contains("race"), -dem_marital_status, -dem_minority,
           -dem_identity, -dem_n_household, -dem_student, contains("_hi_"),
           contains("_hd_"), contains("_li_"), -contains("timing")) |>
    
    # Pivot long format
    pivot_longer(
      cols= `x1_hi_1_fl_1`:`x4_li_10_in_1`,
      values_to = "y",
      names_to = "message_type") |>
    
    separate(message_type,
             sep = "_", into = c(
               "survey_version", "context", "q_num", "tone_style"),
             extra = "drop") |> 
    
    mutate(
      style = if_else(substr(tone_style, 1, 1) == "f", "formal", "informal"),
      
      tone = case_when(
        substr(tone_style, 2, 2) == "l" ~ "legitimizing",
        substr(tone_style, 2, 2) == "n" ~ "norms",
        substr(tone_style, 2, 2) == "s" ~ "self_efficacy",
        substr(tone_style, 2, 2) == "a" ~ "acknowledging",
        substr(tone_style, 2, 2) == "v" ~ "value_affirmation")) |>
    
    select(-q_num, -tone_style, -context, -survey_version) |>
    
    # Numericize outcome variable (y)
    
    mutate(
      y = case_when(
        y == "strongly_disagree" ~ 1,
        y == "disagree"          ~ 2,
        y == "somewhat_disagree" ~ 3,
        y == "neutral"           ~ 4,
        y == "somewhat_agree"    ~ 5,
        y == "agree"             ~ 6,
        y == "strongly_agree"    ~ 7)) |> 
    
    # Remove empty rows
    filter(!is.na(y),
           str_trim(y) != "")
}

# BUILD RECIPE------------------------------------------------------------------
# Script should have a single build_recipe function to be compatible with fit script. 
build_recipe <- function(d, config) {
  # d: (training) dataset from which to build recipe
  # config: single-row job-specific tibble

  #----------------------------------------------------------------------------- 
  # setup of constants ---------------------------------------------------------
  algorithm <- config$algorithm
  feature_set <- config$feature_set
 
  #----------------------------------------------------------------------------- 
  # Set recipe steps for all model configurations for RANDOM FOREST-------------
  # Same dummy coding as v12, v14 and v15 so only the algorithm differs.
  rec <- recipe(y ~ ., data = d) |>
    step_rm(subid) |> 
    step_zv(all_predictors()) |> 
    step_impute_median(all_numeric_predictors()) |>  
    step_impute_mode(all_nominal_predictors())
    
  # dummy for binary categorical across all configs to avoid 2 features,
  # one-hot for multi-category tone
  rec <- rec |> 
    step_dummy(dem_sex, dem_orientation, dem_ethnicity, style, 
               one_hot = FALSE) |> 
    step_dummy(tone, one_hot = TRUE)
   
  #----------------------------------------------------------------------------- 
  # Configs for education ---------------------------------------------
  
  # Education as ordered factor
  if (str_detect(feature_set, "edu_ordinal")) {
    rec <- rec |>
      step_mutate(
        dem_education = case_when(
          dem_education == "less_than_high_school_or_ged_degree" ~ 1,
          dem_education == "high_school_or_ged"                  ~ 2,
          dem_education == "some_college"                        ~ 3,
          dem_education == "2_year_degree"                       ~ 4,
          dem_education == "4_year_degree"                       ~ 5,
          dem_education == "advanced_degree"                     ~ 6))
  }
   
  # Education as collapsed categorical 
  if (str_detect(feature_set, "edu_collapsed")) {
    rec <- rec |> 
      step_mutate(
        dem_education = factor(case_when(
          dem_education %in% c("high_school_or_ged", "less_than_high_school_or_ged_degree") ~ "hs_or_less",
          dem_education == "some_college" ~ "some_college",
          dem_education %in% c("2_year_degree", "4_year_degree", "advanced_degree") ~ "2_year_degree_or_higher"
        ))) |> 
      step_dummy(dem_education, one_hot = TRUE)
  }
  
  # No step_normalize(): tree splits do not depend on predictor scale.
  # The interactions below are kept so the inputs match v12 glmnet; trees
  # could learn them on their own, but keeping them makes the algorithm the
  # only difference between the two batches.

  # ----------------------------------------------------------------------------
  # add interactions -----------------------------------------------------------

  rec <- rec |>
    # dem_ x tone_ and dem_ x style (exclude existing interaction cols via _x_)
    step_interact(terms = ~ matches("^dem_(?!.*_x_)", perl = TRUE):starts_with("tone_")) |>
    step_interact(terms = ~ matches("^dem_(?!.*_x_)", perl = TRUE):all_of("style_informal")) |>
    # pref_ (except pref_formality) x tone_
    step_interact(terms = ~ matches("^pref_(legitimizing|self_efficacy|acknowledging|value_affirmation|norms)$"):starts_with("tone_")) |>
    # pref_formality x style
    step_interact(terms = ~ all_of("pref_formality"):all_of("style_informal"))
  
  
  
  # ----------------------------------------------------------------------------
 
  # final steps 
  rec <- rec |> 
    # drop columns with NA values after imputation (100% NA)
    step_rm(where(~ any(is.na(.)))) |> 
    step_nzv(all_predictors())
  
  return(rec)
}
