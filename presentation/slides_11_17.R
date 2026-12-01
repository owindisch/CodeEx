# ============================================================
# Breast cancer diagnosis with a neural network
# R code for slides 11-17 (Speaker 2: how the network learns and is tuned)
#
# Slide 11 Training loop      -> nnet() with trace = TRUE: forward pass, loss,
#                                backpropagation and BFGS update, repeated
# Slide 12 How it learns      -> loss per BFGS iteration, with and without
#                                weight decay (Figure 5)
# Slide 13 First model        -> 30-5-1 network without decay: 100% on the
#                                training set, weaker in 5-fold CV (overfitting)
# Slide 14 Weight decay       -> objective = cross-entropy + decay * sum(w^2),
#                                split into its two parts (Figure 6)
# Slide 15 Smaller weights    -> weight sizes with and without decay (Figure 7)
# Slides 16-17 Tuning         -> 25 settings x 5 folds with caret, chosen by
#                                cross-validated AUC (Figure 8)
#
# Part A repeats the data preparation from slides 3-5, because every
# later step needs the scaled training data and the CV folds.
#
# Needs: wdbc.data in the working directory.
# Packages: ggplot2, tidyr, caret, nnet, pROC.
# Runtime: about 15 seconds.
# ============================================================

# ============================================================
# PART A. DATA PREPARATION (from slides 3-5, needed below)
# ============================================================
# >>> SLIDE 3 (data) ------------------------------------------------
# Load the packages and read wdbc.data. The file has no header row, so
# we add the 32 column names ourselves: id, diagnosis, and the 10 nucleus
# characteristics as _mean, _se (standard error) and _worst (largest).
# set.seed(123) makes the random steps (split, folds, starting weights)
# repeatable.
# ============================================================
# 1. SETUP
# ============================================================

rm(list = ls())
set.seed(123)

# Required packages (install once if needed)
# install.packages(c("ggplot2", "tidyr", "caret", "nnet", "pROC"))
library(ggplot2)
library(tidyr)
library(caret)
library(nnet)
library(pROC)

# Import dataset
# wdbc.data (UCI Breast Cancer Wisconsin Diagnostic) has no header row,
# so the 32 column names are added here: id, diagnosis, then the
# 10 nucleus characteristics as mean, standard error (se) and worst.
data <- read.csv("wdbc.data", header = FALSE, sep = ",")

characteristics <- c("radius", "texture", "perimeter", "area", "smoothness",
                     "compactness", "concavity", "concave.points",
                     "symmetry", "fractal_dimension")
names(data) <- c("id", "diagnosis",
                 paste0(characteristics, "_mean"),
                 paste0(characteristics, "_se"),
                 paste0(characteristics, "_worst"))
print(dim(data))   # should be 569 rows, 32 columns

# >>> SLIDE 3 (data) ------------------------------------------------
# First look: 569 rows, 32 columns, variable types, summary statistics,
# and a check that every id is unique (one row per patient sample).
# ============================================================
# 2. INITIAL DATA EXPLORATION
# ============================================================

# Preview and dimensions
print(head(data))
print(dim(data))

# Variable names and structure
print(colnames(data))
str(data)

# Summary statistics
print(summary(data))

# Check duplicate IDs
print(sum(duplicated(data$id)))


# >>> SLIDE 4 (cleaning) --------------------------------------------
# Drop the id (no information), make the diagnosis a factor with levels
# B (benign) and M (malignant), and check: no missing values, no
# duplicate rows, no predictor with zero variance.
# ============================================================
# 3. DATA CLEANING
# ============================================================

# Remove unnecessary columns
data$id <- NULL

# Convert target variable into a factor
data$diagnosis <- factor(data$diagnosis, levels = c("B", "M"))

# Check missing values
print(sum(is.na(data)))

# Check duplicate observations
print(sum(duplicated(data)))

# Check zero-variance predictors
numeric_vars <- sapply(data, is.numeric)
variances <- sapply(data[, numeric_vars], var)
print(variances[variances == 0])

# Verify final dataset dimensions and structure
print(dim(data))
str(data)

# >>> SLIDE 3 (Figure 1) and SLIDE 5 ---------------------------------
# Class counts: 357 benign (62.7%), 212 malignant (37.3%) -> Figure 1.
# Min/max/mean/SD of every predictor: area reaches 2,501 while fractal
# dimension stays near 0.05-0.10 -> the reason for standardisation (slide 5).
# ============================================================
# 4. EXPLORATORY DATA ANALYSIS
# ============================================================

# 4.1. Class distribution ----------------------------------

# Class frequencies and proportions
print(table(data$diagnosis))
print(round(prop.table(table(data$diagnosis)) * 100, 2))

# Visualize class distribution
print(ggplot(data, aes(x = diagnosis, fill = diagnosis)) +
        geom_bar(width = 0.6) +
        geom_text(stat = "count",
                  aes(label = after_stat(count)),
                  vjust = -0.5) +
        scale_x_discrete(labels = c("Benign", "Malignant")) +
        scale_fill_manual(values = c("steelblue", "indianred")) +
        labs(title = "Distribution of Breast Cancer Diagnoses",
             x = "Diagnosis",
             y = "Number of Observations") +
        theme_minimal() +
        theme(legend.position = "none"))

# 4.2. Predictor scales ------------------------------------

# Extract numerical predictors
predictors <- data[, names(data) != "diagnosis", drop = FALSE]

# Summary of predictor scales
scale_summary <- data.frame(
  Min = sapply(predictors, min),
  Max = sapply(predictors, max),
  Mean = sapply(predictors, mean),
  SD = sapply(predictors, sd)
)

print(round(scale_summary, 4))

# >>> SLIDES 4 and 5 (split, scaling, CV folds) ----------------------
# 5.1 Stratified 80/20 split (createDataPartition): 456 training samples
#     (286 B, 170 M) and 113 test samples (71 B, 42 M), 37% malignant in both.
#     The test set is not used again until section 10.
# 5.3 Standardise: z = (x - training mean) / training SD. The test set uses
#     the training means and SDs, so no test information leaks in.
# 5.4 Boxplots of five predictors before and after scaling -> Figure 2.
# 5.5 Code the target as 0/1 (B = 0, M = 1) for nnet.
# 5.6 Five stratified CV folds on the training set (createFolds). The same
#     folds are reused for every model, and caret re-estimates the scaling
#     inside each fold (preProcess), so validation data never leaks.
# ============================================================
# 5. DATA PREPROCESSING
# ============================================================

# 5.1. Stratified train-test split -------------------------

set.seed(123)

# Create stratified training indices
train_index <- createDataPartition(
  data$diagnosis,
  p = 0.8,
  list = FALSE
)

# Split the dataset
train_data <- data[train_index, ]
test_data <- data[-train_index, ]

# Check dimensions
print(dim(train_data))
print(dim(test_data))

# Check class frequencies
print(table(train_data$diagnosis))
print(table(test_data$diagnosis))

# Check class proportions
print(round(prop.table(table(train_data$diagnosis)) * 100, 2))
print(round(prop.table(table(test_data$diagnosis)) * 100, 2))

# 5.2. Separate predictors and target ----------------------

# Training set
X_train <- train_data[, names(train_data) != "diagnosis", drop = FALSE]
y_train <- train_data$diagnosis

# Test set
X_test <- test_data[, names(test_data) != "diagnosis", drop = FALSE]
y_test <- test_data$diagnosis

# Check dimensions
print(dim(X_train))
print(dim(X_test))

print(length(y_train))
print(length(y_test))

# 5.3. Standardization -------------------------------------

# Calculate means and standard deviations from training data
train_means <- sapply(X_train, mean)
train_sds <- sapply(X_train, sd)

# Standardize training predictors
X_train_scaled <- scale(
  X_train,
  center = train_means,
  scale = train_sds
)

# Standardize test predictors using training parameters
X_test_scaled <- scale(
  X_test,
  center = train_means,
  scale = train_sds
)

# Verify standardization
print(round(colMeans(X_train_scaled), 4))
print(round(apply(X_train_scaled, 2, sd), 4))

# 5.4. Visualize standardization ---------------------------

# Select predictors with different scales
selected_vars <- c(
  "area_mean",
  "radius_mean",
  "texture_mean",
  "smoothness_mean",
  "fractal_dimension_mean"
)

# Before standardization
before_scaling <- as.data.frame(
  X_train[, selected_vars]
)

before_scaling <- pivot_longer(
  before_scaling,
  cols = everything(),
  names_to = "Variable",
  values_to = "Value"
)

before_scaling$Stage <- "Before Standardization"

# After standardization
after_scaling <- as.data.frame(
  X_train_scaled[, selected_vars]
)

after_scaling <- pivot_longer(
  after_scaling,
  cols = everything(),
  names_to = "Variable",
  values_to = "Value"
)

after_scaling$Stage <- "After Standardization"

# Combine datasets
scaling_comparison <- rbind(before_scaling, after_scaling)

scaling_comparison$Stage <- factor(
  scaling_comparison$Stage,
  levels = c("Before Standardization",
             "After Standardization")
)

# Simplify variable names
scaling_comparison$Variable <- gsub(
  "_mean$", "", scaling_comparison$Variable
)

scaling_comparison$Variable <- gsub(
  "_", " ", scaling_comparison$Variable
)

# Visualize
print(ggplot(scaling_comparison,
             aes(x = Variable, y = Value, fill = Variable)) +
        geom_boxplot() +
        facet_wrap(~ Stage, scales = "free_y", ncol = 2) +
        labs(title = "Effect of Standardization on Predictor Scales",
             x = NULL,
             y = "Value") +
        theme_minimal() +
        theme(
          legend.position = "none",
          axis.text.x = element_text(angle = 45, hjust = 1)
        ))

# 5.5. Encode target variable ------------------------------

# B = 0, M = 1
y_train_binary <- ifelse(y_train == "M", 1, 0)
y_test_binary <- ifelse(y_test == "M", 1, 0)

# Verify encoding
print(table(y_train, y_train_binary))
print(table(y_test, y_test_binary))

# 5.6. Stratified cross-validation setup -------------------

set.seed(123)
cv_folds <- createFolds(y_train, k = 5, returnTrain = TRUE)
cv_control <- trainControl(
  method = "cv", number = 5, index = cv_folds,
  classProbs = TRUE, summaryFunction = twoClassSummary,
  savePredictions = "final"
)

# caret treats the first factor level as the positive class.
train_cv <- train_data
train_cv$diagnosis <- factor(train_cv$diagnosis, levels = c("M", "B"))

# ============================================================
# PART B. SLIDES 11 AND 13: THE FIRST NETWORK (no weight decay)
# ============================================================
# >>> SLIDE 11: what one call to nnet() does ------------------------
# nnet() runs the training loop of slide 11 until convergence:
#   1. forward pass: current weights -> P(malignant) for all 456 samples
#   2. loss: cross-entropy (entropy = TRUE), plus decay * sum(w^2)
#   3. backpropagation: gradient of the loss for all 161 weights
#   4. BFGS: update all weights, then repeat
# It starts from small random weights (fixed by set.seed) and stops when
# the loss no longer improves ("converged") or after maxit = 1000 iterations.
# trace = TRUE prints the loss every 10 iterations; we keep it for slide 12.
#
# >>> SLIDE 13: the first model --------------------------------------
# 6.1 size = 5, decay = 0  -> loss 278.9 -> 0.00009, converged
# 6.2-6.3 training set: 456 of 456 correct, largest weight 54
# 6.4 the same model in 5-fold CV (caret): AUC about 0.966
#     Perfect on training, weaker on new data -> overfitting.
# ============================================================
# 6. NEURAL NETWORK
# ============================================================

# 6.1. Train initial neural network ------------------------

set.seed(123)

trace_unregularized <- capture.output(
  nn_model <- nnet(
    x = X_train_scaled,
    y = y_train_binary,
    size = 5,
    entropy = TRUE,
    linout = FALSE,
    decay = 0,
    maxit = 1000,
    trace = TRUE
  )
)
cat(trace_unregularized, sep = "\n")

# Model summary
summary(nn_model)

# Check convergence (0 indicates successful convergence)
print(nn_model$convergence)

# Final loss value
print(nn_model$value)

# 6.2. Training predictions --------------------------------

# Predicted probabilities of malignancy
nn_train_prob <- as.vector(predict(
  nn_model,
  X_train_scaled,
  type = "raw"
))

# Convert probabilities into classes
nn_train_pred <- factor(
  ifelse(nn_train_prob >= 0.5, "M", "B"),
  levels = c("B", "M")
)

# Preview predictions
print(head(nn_train_prob))
print(head(nn_train_pred))

# 6.3. Training performance --------------------------------

nn_train_cm <- confusionMatrix(
  nn_train_pred,
  y_train,
  positive = "M"
)

print(nn_train_cm)

# 6.4. Cross-validation ------------------------------------

set.seed(123)

nn_cv <- train(
  diagnosis ~ .,
  data = train_cv,
  method = "nnet",
  preProcess = c("center", "scale"),
  trControl = cv_control,
  tuneGrid = expand.grid(
    size = 5,
    decay = 0
  ),
  metric = "ROC",
  maxit = 1000,
  trace = FALSE
)

# Cross-validation results
print(nn_cv)
print(nn_cv$results)

# Check convergence of final fitted model
print(nn_cv$finalModel$convergence)

# ============================================================
# PART C. SLIDES 12, 14 AND 15: WHAT WEIGHT DECAY DOES
# ============================================================
# >>> SLIDE 12 (Figure 5): 8.3 fits the same network with decay = 1 and
#     the same seed, then plots the loss per BFGS iteration for both.
#     Without decay the loss goes to about 0; with decay it levels off at
#     62.2, because the penalty is part of the objective.
# >>> SLIDE 14 (Figure 6): 8.4 splits the decay-1 objective into
#     cross-entropy (34.7) + penalty (27.5) = 62.2, equal to nnet's value.
# >>> SLIDE 15 (Figure 7): 8.5 compares the weight sizes:
#     mean |w| 8.89 -> 0.27, max |w| 54 -> 2.9.
# 8.3. Optimization and convergence ------------------------

# Reuse initial model; fit a matched regularized network with the same seed.
nn_unregularized <- nn_model
set.seed(123)
trace_regularized <- capture.output(
  nn_regularized <- nnet(
    x = X_train_scaled, y = y_train_binary,
    size = 5, entropy = TRUE, linout = FALSE,
    decay = 1, maxit = 1000, trace = TRUE
  )
)

# Extract recorded BFGS iterations (final iteration number is not printed).
extract_loss <- function(trace_output, model_name) {
  initial <- grep("^initial", trace_output, value = TRUE)
  steps <- grep("^iter", trace_output, value = TRUE)
  data.frame(
    Iteration = c(0, as.numeric(sub("^iter\\s+([0-9]+).*", "\\1", steps))),
    Loss = as.numeric(sub(".*value\\s+", "", c(initial, steps))),
    Model = model_name
  )
}
loss_history <- rbind(
  extract_loss(trace_unregularized, "Without Regularization"),
  extract_loss(trace_regularized, "With Regularization")
)

print(ggplot(loss_history, aes(Iteration, Loss, color = Model)) +
        geom_line(linewidth = 1) + geom_point(size = 2) +
        scale_y_log10() +
        scale_color_manual(values = c("Without Regularization" = "indianred",
                                      "With Regularization" = "steelblue")) +
        labs(title = "Neural Network Optimization History",
             x = "BFGS Optimization Iteration", y = "Objective (Log Scale)",
             color = NULL) + theme_minimal())

# Objectives differ because the regularized model includes a penalty.
print(data.frame(
  Model = c("Without Regularization", "With Regularization"),
  Convergence = c(nn_unregularized$convergence, nn_regularized$convergence),
  Final_Objective = c(nn_unregularized$value, nn_regularized$value)
))

# 8.4. Decompose the objective function --------------------

# Binary cross-entropy function
binary_cross_entropy <- function(actual, predicted) {
  
  epsilon <- 1e-15
  
  predicted <- pmin(
    pmax(predicted, epsilon),
    1 - epsilon
  )
  
  -sum(
    actual * log(predicted) +
      (1 - actual) * log(1 - predicted)
  )
}

# Training probabilities
prob_unregularized <- as.vector(
  predict(nn_unregularized, X_train_scaled, type = "raw")
)

prob_regularized <- as.vector(
  predict(nn_regularized, X_train_scaled, type = "raw")
)

# Classification losses
bce_unregularized <- binary_cross_entropy(
  y_train_binary,
  prob_unregularized
)

bce_regularized <- binary_cross_entropy(
  y_train_binary,
  prob_regularized
)

# Weight penalties
penalty_unregularized <- 0

penalty_regularized <- sum(
  nn_regularized$wts^2
)

# Compare objective function components
loss_comparison <- data.frame(
  Model = c("Without Regularization",
            "With Regularization"),
  Classification_Loss = c(
    bce_unregularized,
    bce_regularized
  ),
  Weight_Penalty = c(
    penalty_unregularized,
    penalty_regularized
  )
)

loss_comparison$Total_Objective <-
  loss_comparison$Classification_Loss +
  loss_comparison$Weight_Penalty

print(loss_comparison, digits = 5)

# Verify against reported objective values
print(data.frame(
  Calculated = loss_comparison$Total_Objective,
  Reported = c(
    nn_unregularized$value,
    nn_regularized$value
  )
))

# Convert to long format
loss_long <- pivot_longer(
  loss_comparison[, 1:3],
  cols = -Model,
  names_to = "Component",
  values_to = "Value"
)

# Visualize objective decomposition
print(ggplot(loss_long,
             aes(x = Model, y = Value, fill = Component)) +
        geom_col(width = 0.6) +
        scale_fill_manual(
          values = c(
            "Classification_Loss" = "steelblue",
            "Weight_Penalty" = "indianred"
          ),
          labels = c("Classification Loss", "Weight Penalty")
        ) +
        labs(
          title = "Decomposition of the Neural Network Objective",
          x = NULL,
          y = "Objective Value",
          fill = NULL
        ) +
        theme_minimal())

# 8.5. Effect of regularization on weights -----------------

# Extract weights from both models
weight_comparison <- data.frame(
  Weight = c(
    nn_unregularized$wts,
    nn_regularized$wts
  ),
  Model = rep(
    c("Without Regularization",
      "With Regularization"),
    each = length(nn_unregularized$wts)
  )
)

# Calculate absolute weights
weight_comparison$Absolute_Weight <- abs(
  weight_comparison$Weight
)

# Summary statistics
weight_summary <- data.frame(
  Model = c("Without Regularization",
            "With Regularization"),
  Mean_Absolute_Weight = c(
    mean(abs(nn_unregularized$wts)),
    mean(abs(nn_regularized$wts))
  ),
  Max_Absolute_Weight = c(
    max(abs(nn_unregularized$wts)),
    max(abs(nn_regularized$wts))
  ),
  L2_Norm = c(
    sqrt(sum(nn_unregularized$wts^2)),
    sqrt(sum(nn_regularized$wts^2))
  )
)

print(weight_summary, digits = 4)

# Boxplot of absolute weights
print(ggplot(weight_comparison,
             aes(x = Model,
                 y = Absolute_Weight,
                 fill = Model)) +
        geom_boxplot(alpha = 0.8, width = 0.5) +
        scale_fill_manual(
          values = c(
            "Without Regularization" = "indianred",
            "With Regularization" = "steelblue"
          )
        ) +
        labs(
          title = "Effect of Weight Decay on Neural Network Weights",
          x = NULL,
          y = "Absolute Weight"
        ) +
        theme_minimal() +
        theme(legend.position = "none"))

# ============================================================
# PART D. SLIDES 16 AND 17: CHOOSING SIZE AND DECAY
# ============================================================
# >>> SLIDE 16: how one setting is scored ------------------------------
# caret::train fits every (size, decay) pair on the same 5 folds: train on
# 4 folds (~365 samples, scaled with those folds' mean/SD via preProcess),
# compute the AUC on the 5th (~91 samples), repeat, and average the 5 AUCs.
# 25 settings x 5 folds = 125 networks; the best is refit on all 456.
# >>> SLIDE 17 (Figure 8): CV AUC by size, one line per decay.
#     No decay: 0.959 -> 0.985; any decay: >= 0.98; decay 1: about 0.994.
# ============================================================
# 7. NEURAL NETWORK HYPERPARAMETER TUNING
# ============================================================

# Define hyperparameter grid
nn_grid <- expand.grid(
  size = c(1, 3, 5, 10, 15),
  decay = c(0, 0.001, 0.01, 0.1, 1)
)

# Train neural networks using cross-validation
set.seed(123)

nn_tuned <- train(
  diagnosis ~ .,
  data = train_cv,
  method = "nnet",
  preProcess = c("center", "scale"),
  trControl = cv_control,
  tuneGrid = nn_grid,
  metric = "ROC",
  maxit = 1000,
  trace = FALSE
)

# Results
print(nn_tuned)

# Optimal hyperparameters
print(nn_tuned$bestTune)

# All cross-validation results
print(nn_tuned$results)

# Check final model convergence
print(nn_tuned$finalModel$convergence)

# Visualize the effect of hidden neurons and weight decay
print(ggplot(nn_tuned$results,
             aes(x = size,
                 y = ROC,
                 color = factor(decay),
                 group = factor(decay))) +
        geom_line(linewidth = 1) +
        geom_point(size = 3) +
        scale_x_continuous(breaks = c(1, 3, 5, 10, 15)) +
        labs(
          title = "Neural Network Hyperparameter Tuning",
          x = "Number of Hidden Neurons",
          y = "Cross-Validation AUC",
          color = "Weight Decay"
        ) +
        theme_minimal())

# Rank models by cross-validation AUC
nn_ranked <- nn_tuned$results[
  order(-nn_tuned$results$ROC), ]

# Display the five best configurations
print(head(nn_ranked, 5))


# ---- Summary for slides 13 and 15-17 ----
cat("\nFirst model (no decay), 5-fold CV AUC:", round(nn_cv$results$ROC, 3), "\n")
cat("Best setting:", nn_tuned$bestTune$size, "neurons, decay", nn_tuned$bestTune$decay,
    "-> CV AUC", round(max(nn_tuned$results$ROC), 4), "\n")
