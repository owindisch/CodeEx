# ============================================================
# Breast cancer diagnosis with a neural network
# R code for the presentation, annotated slide by slide
#
# RQ1: Can a neural network diagnose breast cancer reliably from
#      30 biopsy measurements, without missing cancers?
#
# Every block starts with ">>> SLIDE n" and a short explanation of
# what the code does and what ends up on that slide.
# Slide numbers refer to Breast_cancer_diagnosis_with_a_neural_network_v3_steps.pptx
# (33 slides: 24 main slides, appendix 25-32, references 33).
#
# Where each step of the model search is:
#   Step 1  first model (no decay) ............ section 6   -> slide 11
#   Step 2  weight decay ...................... section 8.5 -> slide 12
#   Step 3  tuning, 25 then 48 settings ....... sections 7 and 7b -> slides 14-16
#   Step 4  one vs two hidden layers (keras3) . section 12  -> slides 17-18
#   Step 5  final model on the test set ....... sections 10-11 -> slides 20-21
#
# Needs: wdbc.data (from the UCI zip) in the working directory.
# Packages: ggplot2, tidyr, caret, nnet, NeuralNetTools, pROC;
#           keras3 only for section 12 (install steps are in section 12).
# Runtime: sections 1-11 a few minutes (7b fits 240 networks);
#          section 12 about 30-60 minutes (105 Keras networks).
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
# install.packages(c("ggplot2", "tidyr", "caret", "nnet", "NeuralNetTools", "pROC"))
library(ggplot2)
library(tidyr)
library(caret)
library(nnet)
library(NeuralNetTools)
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

# >>> SLIDE 11 (Step 1: first model) ---------------------------------
# 6.1 Fit a 30-5-1 network with nnet: 5 hidden neurons, entropy = TRUE
#     (cross-entropy loss), decay = 0 (no regularisation), up to 1000 BFGS
#     iterations. trace = TRUE prints the loss per 10 iterations, which we
#     keep for Figure 10 (appendix slide 26). Result: loss 278.9 -> 0.00009, converged.
# 6.2-6.3 Predict the training set: 456 of 456 correct (100%), largest
#     weight 54 -> left table on slide 11.
# 6.4 Same model under 5-fold CV with caret::train: AUC 0.966,
#     sensitivity 0.941, specificity 0.969 -> right table on slide 11.
#     Perfect training fit + weaker CV = overfitting.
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

# >>> SLIDE 14 (Step 3: how the settings are chosen), first grid --------
# Grid: hidden neurons 1, 3, 5, 10, 15 x weight decay 0, 0.001, 0.01, 0.1, 1
# = 25 settings. caret fits each one on the 5 folds (125 networks), scores
# it by the mean validation AUC (metric = "ROC"), picks the best and refits
# it on all 456 training samples.
# Best: size 5, decay 1 (CV AUC 0.9942). Decay 1 is the edge of this grid,
# so section 7b extends it. nn_tuned (size 5, decay 1) stays our final
# model and is used in every later section.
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

# >>> SLIDES 15 and 16 (Step 3: extended grid) -----------------------
# 6 sizes x 8 decays = 48 settings on the same folds (240 networks).
# Heatmap -> Figure 6 (slide 15); top-ten table -> slide 16.
# Result: decay 1-5 is best for every size, decay 10 drops again, so the
# optimum lies inside the grid. The top ten (incl. size 5, decay 1) differ
# by at most 0.0007, a tenth of the fold SD: a tie, so we keep nn_tuned.
# ============================================================
# 7b. EXTENDED HYPERPARAMETER TUNING
# ============================================================

# Before: 5 sizes x 5 decays, and decay = 1 was the edge of the grid.
# Now:    6 sizes x 8 decays = 48 settings, with larger decays, so we
#         can see whether the best value lies inside the grid.
nn_grid_ext <- expand.grid(
  size  = c(1, 3, 5, 10, 15, 20),
  decay = c(0, 0.01, 0.1, 0.5, 1, 2, 5, 10)
)

set.seed(123)
nn_tuned_ext <- train(
  diagnosis ~ .,
  data = train_cv,
  method = "nnet",
  preProcess = c("center", "scale"),
  trControl = cv_control,          # same 5 folds as before
  tuneGrid = nn_grid_ext,
  metric = "ROC",
  maxit = 1000,
  trace = FALSE
)

# Top 10 settings by CV AUC
res <- nn_tuned_ext$results
top <- res[order(-res$ROC), c("size", "decay", "ROC", "ROCSD", "Sens", "Spec")]
print(head(top, 10), digits = 4)
print(nn_tuned_ext$bestTune)

# How big are the differences compared with the fold-to-fold SD?
cat("Range of top 10 CV AUCs:", diff(range(top$ROC[1:10])),
    " typical SD:", round(mean(top$ROCSD[1:10]), 4), "\n")

# Heatmap (slide 15, Figure 8)
res$mark <- ifelse(res$size == nn_tuned_ext$bestTune$size & res$decay == nn_tuned_ext$bestTune$decay, "best",
            ifelse(res$size == 5 & res$decay == 1, "ours", "none"))
ggplot(res, aes(factor(decay), factor(size), fill = ROC)) +
  geom_tile(color = "white", linewidth = 0.8) +
  geom_text(aes(label = sprintf("%.4f", ROC), color = ROC > 0.985), size = 3.1) +
  geom_tile(data = subset(res, mark != "none"), aes(color = mark), fill = NA, linewidth = 1.3) +
  scale_fill_gradient(low = "#eef3fa", high = "#2c5d93", limits = c(0.965, 0.995), name = "CV AUC") +
  scale_color_manual(values = c("FALSE" = "#1f2937", "TRUE" = "white", best = "#111827", ours = "#c0392b"),
                     guide = "none") +
  labs(x = "Weight decay", y = "Hidden neurons", title = "5-fold CV AUC of 48 nnet settings",
       caption = "Black frame: highest CV AUC   Red frame: our model (5 neurons, decay 1)") +
  theme_minimal(base_size = 12) + theme(panel.grid = element_blank())

# Our run (numbers can differ slightly on your computer):
#   best: size 3, decay 2, CV AUC 0.9949 (SD 0.0061)
#   ours: size 5, decay 1, CV AUC 0.9942 (rank 10)
#   top 10 within 0.0007, about a tenth of the fold SD (~0.006) -> a tie
#   no decay: 0.968-0.982; decay 10: AUC drops to ~0.993

# >>> SLIDES 8, 12, 19 and appendix 26-28 (inside the network) --------
# 8.1 plotnet(): draw the tuned 30-5-1 network -> Figure 3 (slide 8).
# 8.2 Forward pass by hand for the first training sample: weighted sums,
#     sigmoid, output; 0.9860 = predict() -> appendix slide 27.
# 8.3 Loss per BFGS iteration, without and with decay; nnet stops at
#     convergence or after maxit = 1000 (ours: about 90 iterations)
#     -> slide 9 and Figure 10 (appendix slide 26).
# 8.4 Split the decay-1 objective: 34.7 cross-entropy + 27.5 penalty = 62.2,
#     equal to what nnet reports -> table and Figure 11 (appendix slide 28).
# 8.5 Step 2: weight sizes: mean |w| 8.89 -> 0.27, max 54 -> 2.9 -> table
#     and Figure 5 (slide 12).
# 8.6 Same network (size 5, decay 1) with and without standardisation on the
#     same folds: sensitivity 0.906 -> 0.947 -> table and Figure 8 (slide 19).
# ============================================================
# 8. NETWORK MECHANICS AND DIAGNOSTICS
# ============================================================

# 8.1. Visualize neural network architecture ---------------

plotnet(
  nn_tuned$finalModel,
  alpha = 0.6,
  pos_col = "steelblue",
  neg_col = "indianred",
  circle_col = "grey90",
  cex_val = 0.6,
  bias = TRUE
)

# 8.2. Manual forward propagation --------------------------

# Extract final trained neural network
final_nn <- nn_tuned$finalModel

# Extract network dimensions
n_inputs <- final_nn$n[1]
n_hidden <- final_nn$n[2]

# Extract estimated weights
network_weights <- final_nn$wts

# Input-to-hidden weights and biases
W_hidden <- matrix(
  network_weights[1:((n_inputs + 1) * n_hidden)],
  nrow = n_inputs + 1,
  ncol = n_hidden
)

# Hidden-to-output weights and bias
W_output <- tail(network_weights, n_hidden + 1)

# Separate hidden-layer biases and weights
b_hidden <- W_hidden[1, ]
w_hidden <- W_hidden[-1, ]

# Separate output-layer bias and weights
b_output <- W_output[1]
w_output <- W_output[-1]

# Standardize one training observation
observation <- X_train[1, , drop = FALSE]

x <- as.numeric(as.matrix(
  predict(nn_tuned$preProcess, observation)
))

# Step 1: Hidden-layer weighted sums
z_hidden <- as.vector(
  x %*% w_hidden + b_hidden
)

# Step 2: Hidden-layer sigmoid activation
h_hidden <- plogis(z_hidden)

# Step 3: Output-layer weighted sum
z_output <- sum(h_hidden * w_output) + b_output

# Step 4: Output-layer sigmoid activation
manual_output <- plogis(z_output)

# Determine which class the underlying output represents
output_class <- nn_tuned$levels[2]

# Convert to probability of malignancy
manual_prob <- if (output_class == "M") {
  manual_output
} else {
  1 - manual_output
}

# Compare with the probability returned by predict()
model_prob <- predict(
  nn_tuned,
  newdata = train_data[1, , drop = FALSE],
  type = "prob"
)[, "M"]

# Display hidden-layer calculations
forward_results <- data.frame(
  Neuron = paste0("h", 1:n_hidden),
  Weighted_Sum = z_hidden,
  Activation = h_hidden
)

print(forward_results, digits = 6)

# Compare final predictions
print(data.frame(
  Actual_Diagnosis = y_train[1],
  Manual_Probability = manual_prob,
  Model_Probability = model_prob,
  Difference = abs(manual_prob - model_prob)
))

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

# 8.6. Effect of standardization ---------------------------

# Define identical architecture for both models
fixed_grid <- expand.grid(
  size = 5,
  decay = 1
)

# Neural network without standardization
set.seed(123)

nn_unscaled_cv <- train(
  diagnosis ~ .,
  data = train_cv,
  method = "nnet",
  trControl = cv_control,
  tuneGrid = fixed_grid,
  metric = "ROC",
  maxit = 1000,
  trace = FALSE
)

# Neural network with standardization
set.seed(123)

nn_scaled_cv <- train(
  diagnosis ~ .,
  data = train_cv,
  method = "nnet",
  preProcess = c("center", "scale"),
  trControl = cv_control,
  tuneGrid = fixed_grid,
  metric = "ROC",
  maxit = 1000,
  trace = FALSE
)

# Compare cross-validation performance
scaling_results <- data.frame(
  Model = c("Without Standardization",
            "With Standardization"),
  AUC = c(
    nn_unscaled_cv$results$ROC,
    nn_scaled_cv$results$ROC
  ),
  Sensitivity = c(
    nn_unscaled_cv$results$Sens,
    nn_scaled_cv$results$Sens
  ),
  Specificity = c(
    nn_unscaled_cv$results$Spec,
    nn_scaled_cv$results$Spec
  ),
  AUC_SD = c(
    nn_unscaled_cv$results$ROCSD,
    nn_scaled_cv$results$ROCSD
  ),
  Convergence = c(
    nn_unscaled_cv$finalModel$convergence,
    nn_scaled_cv$finalModel$convergence
  )
)

print(scaling_results, digits = 4)

# Convert performance metrics to long format
scaling_results_long <- pivot_longer(
  scaling_results[, c(
    "Model", "AUC", "Sensitivity", "Specificity"
  )],
  cols = -Model,
  names_to = "Metric",
  values_to = "Value"
)

# Visualize performance
print(ggplot(scaling_results_long,
             aes(x = Metric, y = Value, fill = Model)) +
        geom_col(position = position_dodge(width = 0.8),
                 width = 0.7) +
        geom_text(
          aes(label = round(Value, 3)),
          position = position_dodge(width = 0.8),
          vjust = -0.4,
          size = 3.5
        ) +
        scale_fill_manual(
          values = c(
            "Without Standardization" = "indianred",
            "With Standardization" = "steelblue"
          )
        ) +
        scale_y_continuous(limits = c(0, 1.08)) +
        labs(
          title = "Effect of Standardization on Neural Network Performance",
          x = NULL,
          y = "Cross-Validation Performance",
          fill = NULL
        ) +
        theme_minimal() +
        theme(legend.position = "bottom"))

# >>> APPENDIX SLIDE 29 (permutation importance) ---------------------
# For each fold: scale, refit the tuned network, compute validation AUC;
# then shuffle one feature at a time (10 times) and record the AUC drop.
# Average over folds -> top 10 bar chart (Figure 12). Top: texture_worst,
# radius_se, area_se; all drops are tiny (correlated predictors).
# ============================================================
# 9. MODEL INTERPRETABILITY
# ============================================================

# 9.1. Permutation importance ------------------------------

# Selected hyperparameters
best_size <- nn_tuned$bestTune$size
best_decay <- nn_tuned$bestTune$decay

# Predictor names
predictor_names <- colnames(X_train)

# Number of permutations per variable per fold
n_repeats <- 10

# Store permutation importance results
importance_results <- list()

set.seed(123)

# Loop through cross-validation folds
for (fold in seq_along(cv_folds)) {
  
  # Training and validation indices
  fold_train_index <- cv_folds[[fold]]
  
  fold_valid_index <- setdiff(
    seq_len(nrow(train_data)),
    fold_train_index
  )
  
  # Create fold-specific datasets
  fold_train <- train_data[fold_train_index, ]
  fold_valid <- train_data[fold_valid_index, ]
  
  # Separate predictors and target
  fold_X_train <- fold_train[, -1]
  fold_X_valid <- fold_valid[, -1]
  
  fold_y_train <- ifelse(
    fold_train$diagnosis == "M", 1, 0
  )
  
  # Estimate standardization parameters within fold
  fold_means <- sapply(fold_X_train, mean)
  fold_sds <- sapply(fold_X_train, sd)
  
  # Standardize predictors
  fold_X_train_scaled <- scale(
    fold_X_train,
    center = fold_means,
    scale = fold_sds
  )
  
  fold_X_valid_scaled <- scale(
    fold_X_valid,
    center = fold_means,
    scale = fold_sds
  )
  
  # Fit neural network within fold
  fold_model <- nnet(
    x = fold_X_train_scaled,
    y = fold_y_train,
    size = best_size,
    decay = best_decay,
    entropy = TRUE,
    linout = FALSE,
    maxit = 1000,
    trace = FALSE
  )
  
  # Original validation predictions
  original_prob <- as.vector(
    predict(fold_model, fold_X_valid_scaled)
  )
  
  # Original validation AUC
  original_auc <- as.numeric(
    auc(roc(
      fold_valid$diagnosis,
      original_prob,
      levels = c("B", "M"),
      direction = "<",
      quiet = TRUE
    ))
  )
  
  # Permute each predictor
  fold_importance <- sapply(
    seq_along(predictor_names),
    function(j) {
      
      auc_decrease <- replicate(n_repeats, {
        
        # Copy validation data
        permuted_data <- fold_X_valid_scaled
        
        # Randomly shuffle one predictor
        permuted_data[, j] <- sample(
          permuted_data[, j]
        )
        
        # Predict using permuted data
        permuted_prob <- as.vector(
          predict(fold_model, permuted_data)
        )
        
        # Calculate AUC after permutation
        permuted_auc <- as.numeric(
          auc(roc(
            fold_valid$diagnosis,
            permuted_prob,
            levels = c("B", "M"),
            direction = "<",
            quiet = TRUE
          ))
        )
        
        original_auc - permuted_auc
      })
      
      mean(auc_decrease)
    }
  )
  
  # Store fold results
  importance_results[[fold]] <- data.frame(
    Variable = predictor_names,
    Importance = fold_importance,
    Fold = fold
  )
}

# Combine results across folds
importance_all <- do.call(
  rbind, importance_results
)

# Calculate average importance across folds
importance_summary <- aggregate(
  Importance ~ Variable,
  data = importance_all,
  FUN = mean
)

# Rank predictors
importance_summary <- importance_summary[
  order(-importance_summary$Importance), ]

# Display results
print(importance_summary)

# Select top 10 predictors
importance_top10 <- head(importance_summary, 10)

# Plot permutation importance
print(ggplot(importance_top10,
             aes(x = reorder(Variable, Importance),
                 y = Importance)) +
        geom_col(fill = "steelblue", width = 0.7) +
        coord_flip() +
        labs(
          title = "Neural Network Permutation Importance",
          subtitle = "Average decrease in validation AUC across five folds",
          x = NULL,
          y = "Decrease in AUC"
        ) +
        theme_minimal())

# >>> SLIDE 20 and appendix 30 (Step 5, RQ1: test set) --------------
# First and only use of the 113 test samples.
# 10.1-10.2 P(malignant) for each test sample, malignant if >= 0.5,
#     confusion matrix: 70 benign correct, 42 malignant correct,
#     1 false alarm, 0 missed -> Figure 9 and the formulas on slide 20.
# 10.3-10.4 Test AUC 0.9997 (95% CI 0.9987-1), F1 0.988 -> slide 20.
# 10.5-10.6 Initial (no decay) vs tuned network on the test set:
#     accuracy 0.9558 vs 0.9912, AUC 0.9777 vs 0.9997, ROC curves
#     -> table and Figure 13 (appendix slide 30).
# ============================================================
# 10. FINAL MODEL EVALUATION
# ============================================================

# 10.1. Generate test predictions --------------------------

# Predicted probabilities
nn_test_prob <- predict(
  nn_tuned,
  newdata = test_data,
  type = "prob"
)[, "M"]

# Predicted classes
nn_test_pred <- factor(
  ifelse(nn_test_prob >= 0.5, "M", "B"),
  levels = c("B", "M")
)

# Preview predictions
print(head(nn_test_prob))
print(head(nn_test_pred))

# 10.2. Confusion matrix -----------------------------------

nn_test_cm <- confusionMatrix(
  nn_test_pred,
  y_test,
  positive = "M",
  mode = "everything"
)

print(nn_test_cm)

# Convert confusion matrix to data frame
cm_data <- as.data.frame(nn_test_cm$table)

# Visualize confusion matrix
print(ggplot(cm_data,
             aes(x = Reference,
                 y = Prediction,
                 fill = Freq)) +
        geom_tile(color = "white", linewidth = 1) +
        geom_text(aes(label = Freq), size = 8) +
        scale_fill_gradient(
          low = "white",
          high = "steelblue"
        ) +
        scale_x_discrete(
          labels = c("Benign", "Malignant")
        ) +
        scale_y_discrete(
          limits = c("M", "B"),
          labels = c("Malignant", "Benign")
        ) +
        labs(
          title = "Tuned Neural Network: Test Confusion Matrix",
          x = "Actual Diagnosis",
          y = "Predicted Diagnosis",
          fill = "Count"
        ) +
        theme_minimal())

# 10.3. Test AUC and confidence interval ----------------------------------

nn_test_roc <- roc(
  response = y_test,
  predictor = nn_test_prob,
  levels = c("B", "M"),
  direction = "<",
  quiet = TRUE
)

# Test AUC
print(auc(nn_test_roc))

# 95% confidence interval
print(ci.auc(nn_test_roc))

# 10.4. Test performance summary ---------------------------

nn_test_results <- data.frame(
  Accuracy = nn_test_cm$overall["Accuracy"],
  Sensitivity = nn_test_cm$byClass["Sensitivity"],
  Specificity = nn_test_cm$byClass["Specificity"],
  Precision = nn_test_cm$byClass["Precision"],
  F1 = nn_test_cm$byClass["F1"],
  Balanced_Accuracy = nn_test_cm$byClass["Balanced Accuracy"],
  AUC = as.numeric(auc(nn_test_roc))
)

rownames(nn_test_results) <- NULL

print(round(nn_test_results, 4))

# 10.5. Initial versus tuned neural network ----------------

# Initial model test probabilities
nn_initial_test_prob <- predict(
  nn_cv,
  newdata = test_data,
  type = "prob"
)[, "M"]

# Initial model predicted classes
nn_initial_test_pred <- factor(
  ifelse(nn_initial_test_prob >= 0.5, "M", "B"),
  levels = c("B", "M")
)

# Initial model confusion matrix
nn_initial_test_cm <- confusionMatrix(
  nn_initial_test_pred,
  y_test,
  positive = "M",
  mode = "everything"
)

# Initial model ROC
nn_initial_test_roc <- roc(
  y_test,
  nn_initial_test_prob,
  levels = c("B", "M"),
  direction = "<",
  quiet = TRUE
)

# Final comparison table
final_comparison <- data.frame(
  Model = c("Initial Neural Network",
            "Tuned Neural Network"),
  Accuracy = c(
    nn_initial_test_cm$overall["Accuracy"],
    nn_test_cm$overall["Accuracy"]
  ),
  Sensitivity = c(
    nn_initial_test_cm$byClass["Sensitivity"],
    nn_test_cm$byClass["Sensitivity"]
  ),
  Specificity = c(
    nn_initial_test_cm$byClass["Specificity"],
    nn_test_cm$byClass["Specificity"]
  ),
  Precision = c(
    nn_initial_test_cm$byClass["Precision"],
    nn_test_cm$byClass["Precision"]
  ),
  F1 = c(
    nn_initial_test_cm$byClass["F1"],
    nn_test_cm$byClass["F1"]
  ),
  AUC = c(
    as.numeric(auc(nn_initial_test_roc)),
    as.numeric(auc(nn_test_roc))
  )
)

print(final_comparison, digits = 4)

# 10.6. Comparative ROC curves ------------------------------

roc_models <- list(
  "Initial Neural Network" = nn_initial_test_roc,
  "Tuned Neural Network" = nn_test_roc
)

print(ggroc(roc_models,
            legacy.axes = TRUE,
            linewidth = 1.2) +
        geom_abline(
          intercept = 0,
          slope = 1,
          linetype = "dashed",
          color = "grey50"
        ) +
        scale_color_manual(
          values = c(
            "Initial Neural Network" = "indianred",
            "Tuned Neural Network" = "steelblue"
          )
        ) +
        labs(
          title = "ROC Comparison on the Test Set",
          x = "False Positive Rate",
          y = "True Positive Rate",
          color = NULL
        ) +
        theme_minimal() +
        theme(legend.position = "bottom") +
        coord_equal())

# >>> SLIDES 21, 22 and Q&A (answering RQ1 carefully) ----------------
# 11.1-11.2 are backup for the question "why not logistic regression?"
#     (speaker notes on the Questions slide); they are not on a slide.
# 11.3 -> slide 21: exact 95% CIs for test accuracy and sensitivity.
# 11.4 -> slide 21: cut-off table from out-of-fold CV predictions.
# 11.5 -> slide 22 (limitations): 20 random starts, with and without decay.
# ============================================================
# 11. ADDITIONAL ANALYSES FOR THE RESEARCH QUESTIONS
# ============================================================
# Runs after sections 1-10 above.
# Reuses objects created above: train_cv, cv_control, cv_folds, train_data,
# test_data, X_train_scaled, X_test_scaled, y_train_binary, y_test,
# nn_tuned, nn_test_prob, nn_test_cm.
# RQ1: Can the network diagnose reliably, without missing cancers?
# RQ2: Does the network's flexibility pay off compared with simpler models?
# Extra packages: none beyond those already loaded (caret, nnet, pROC, ggplot2, tidyr).

# Helper: test-set metrics from P(malignant) and a threshold
test_metrics <- function(prob, truth = y_test, threshold = 0.5) {
  pred <- factor(ifelse(prob >= threshold, "M", "B"), levels = c("B", "M"))
  cm <- table(Prediction = pred, Reference = truth)
  data.frame(
    Accuracy    = sum(diag(cm)) / sum(cm),
    Sensitivity = cm["M", "M"] / sum(cm[, "M"]),
    Specificity = cm["B", "B"] / sum(cm[, "B"]),
    Missed_cancers = cm["B", "M"],
    False_alarms   = cm["M", "B"],
    AUC = as.numeric(auc(roc(truth, prob, levels = c("B", "M"),
                             direction = "<", quiet = TRUE)))
  )
}

# ------------------------------------------------------------
# 11.1 Q&A backup: logistic regression on the same folds (not on a slide)
#      Logistic regression = network with 0 hidden neurons (size = 0, skip = TRUE).
#      Result: CV AUC 0.9935 vs 0.9942 for the network.
# ------------------------------------------------------------
# (a) Logistic regression with weight decay (= ridge-penalised logistic
#     regression): a network with 0 hidden neurons and direct input-output
#     connections (skip = TRUE).
set.seed(123)
lr_cv <- train(
  diagnosis ~ ., data = train_cv, method = "nnet",
  preProcess = c("center", "scale"), trControl = cv_control,
  tuneGrid = expand.grid(size = 0, decay = c(0, 0.001, 0.01, 0.1, 1)),
  skip = TRUE, metric = "ROC", maxit = 1000, trace = FALSE
)
print(lr_cv$results[, c("decay", "ROC", "Sens", "Spec", "ROCSD")])

# (b) The original study's idea: a linear rule on 3 features
#     (worst area, worst smoothness, mean texture; Street et al., 1993)
set.seed(123)
lr3_cv <- suppressWarnings(train(   # warnings: near-perfect separation in some folds
  diagnosis ~ area_worst + smoothness_worst + texture_mean,
  data = train_cv, method = "glm", family = binomial,
  preProcess = c("center", "scale"), trControl = cv_control, metric = "ROC"
))

# Cross-validation comparison (same 5 folds for every model)
best_row <- function(m) m$results[which.max(m$results$ROC), ]
cv_comparison <- data.frame(
  Model = c("Neural network (30-5-1, decay 1)",
            "Logistic regression, 30 features (decay tuned)",
            "Logistic regression, 3 features (Street et al.)"),
  rbind(best_row(nn_tuned)[, c("ROC", "Sens", "Spec", "ROCSD")],
        best_row(lr_cv)[, c("ROC", "Sens", "Spec", "ROCSD")],
        best_row(lr3_cv)[, c("ROC", "Sens", "Spec", "ROCSD")])
)
rownames(cv_comparison) <- NULL
print(cv_comparison, digits = 4)

# Test-set comparison (each model fitted on all 456 training samples)
lr_test_prob  <- predict(lr_cv,  newdata = test_data, type = "prob")[, "M"]
lr3_test_prob <- predict(lr3_cv, newdata = test_data, type = "prob")[, "M"]

test_comparison <- data.frame(
  Model = cv_comparison$Model,
  rbind(test_metrics(nn_test_prob),
        test_metrics(lr_test_prob),
        test_metrics(lr3_test_prob))
)
print(test_comparison, digits = 4)

# ------------------------------------------------------------
# 11.2 Q&A backup: network vs logistic regression on 50 paired resamples
#      (10 x 5-fold CV). Difference 0.0003, p = 0.18 (not on a slide).
# ------------------------------------------------------------
set.seed(123)
rep_folds <- createMultiFolds(train_cv$diagnosis, k = 5, times = 10)
rep_control <- trainControl(method = "repeatedcv", number = 5, repeats = 10,
                            index = rep_folds, classProbs = TRUE,
                            summaryFunction = twoClassSummary)

set.seed(123)
nn_rep <- train(diagnosis ~ ., data = train_cv, method = "nnet",
                preProcess = c("center", "scale"), trControl = rep_control,
                tuneGrid = nn_tuned$bestTune, metric = "ROC",
                maxit = 1000, trace = FALSE)
set.seed(123)
lr_rep <- train(diagnosis ~ ., data = train_cv, method = "nnet",
                preProcess = c("center", "scale"), trControl = rep_control,
                tuneGrid = lr_cv$bestTune, skip = TRUE, metric = "ROC",
                maxit = 1000, trace = FALSE)

rs <- resamples(list(NeuralNet = nn_rep, LogReg = lr_rep))
print(summary(rs))
print(summary(diff(rs)))   # paired differences across the 50 resamples

print(ggplot(data.frame(Model = rep(c("Neural network", "Logistic regression"), each = 50),
                        AUC = c(nn_rep$resample$ROC, lr_rep$resample$ROC)),
             aes(Model, AUC, fill = Model)) +
        geom_boxplot(width = 0.5, alpha = 0.8) +
        scale_fill_manual(values = c("Neural network" = "steelblue",
                                     "Logistic regression" = "grey60")) +
        labs(title = "AUC over 50 resamples (10 x 5-fold CV)", x = NULL) +
        theme_minimal() + theme(legend.position = "none"))

# ------------------------------------------------------------
# 11.3 SLIDE 21: how certain are the test results? Exact binomial CIs
#      112/113 -> 95.2-99.98%; 42/42 cancers -> 91.6-100%.
# ------------------------------------------------------------
cm <- nn_test_cm$table
ci_row <- function(label, x, n) {
  ci <- binom.test(x, n)$conf.int
  data.frame(Metric = label, Correct = x, Total = n,
             Estimate = x / n, Lower_95 = ci[1], Upper_95 = ci[2])
}
uncertainty <- rbind(
  ci_row("Accuracy",    sum(diag(cm)), sum(cm)),
  ci_row("Sensitivity", cm["M", "M"],  sum(cm[, "M"])),
  ci_row("Specificity", cm["B", "B"],  sum(cm[, "B"]))
)
print(uncertainty, digits = 4)

# ------------------------------------------------------------
# 11.4 SLIDE 21: cut-off table. Sensitivity/specificity from the out-of-fold
#      CV predictions of the chosen model (nn_tuned$pred), missed cancers and
#      false alarms from the test set. Cut-off 0.5: CV sensitivity 0.947;
#      cut-off 0.1: 0.982 with specificity 0.874.
# ------------------------------------------------------------
# Thresholds are judged on the out-of-fold CV predictions (training data only),
# then applied once to the test set.
oof <- merge(nn_tuned$pred, nn_tuned$bestTune)      # out-of-fold predictions of the chosen model
thresholds <- c(0.5, 0.4, 0.3, 0.2, 0.1, 0.05)

threshold_table <- do.call(rbind, lapply(thresholds, function(t) {
  cv_pred <- ifelse(oof$M >= t, "M", "B")
  data.frame(
    Threshold   = t,
    CV_Sensitivity = mean(cv_pred[oof$obs == "M"] == "M"),
    CV_Specificity = mean(cv_pred[oof$obs == "B"] == "B"),
    Test_Missed_cancers = test_metrics(nn_test_prob, threshold = t)$Missed_cancers,
    Test_False_alarms   = test_metrics(nn_test_prob, threshold = t)$False_alarms
  )
}))
print(threshold_table, digits = 3)

# ------------------------------------------------------------
# 11.5 SLIDE 22 (limitations): how stable is the network across random
#      starting weights? Decay 0: 93.8-98.2% test accuracy, up to 4 missed
#      cancers. Decay 1: 99.1% every time.
# ------------------------------------------------------------
# Refit the initial (decay 0) and tuned (decay 1) networks with 20 different
# random starting weights on the full training set and evaluate on the test set.
seed_runs <- do.call(rbind, lapply(1:20, function(seed) {
  do.call(rbind, lapply(c(0, nn_tuned$bestTune$decay), function(d) {
    set.seed(seed)
    m <- nnet(X_train_scaled, y_train_binary, size = nn_tuned$bestTune$size,
              decay = d, entropy = TRUE, maxit = 1000, trace = FALSE)
    data.frame(Seed = seed, Decay = d,
               test_metrics(as.vector(predict(m, X_test_scaled))))
  }))
}))

stability <- aggregate(cbind(AUC, Accuracy, Missed_cancers) ~ Decay, seed_runs,
                       function(v) c(min = min(v), mean = mean(v), max = max(v)))
print(stability, digits = 4)

print(ggplot(seed_runs, aes(factor(Decay), Accuracy, fill = factor(Decay))) +
        geom_boxplot(width = 0.5, alpha = 0.8) +
        geom_jitter(width = 0.08, height = 0, size = 1.5) +
        scale_fill_manual(values = c("indianred", "steelblue")) +
        labs(title = "Test accuracy over 20 random starting weights",
             x = "Weight decay", y = "Test accuracy") +
        theme_minimal() + theme(legend.position = "none"))

# >>> SLIDES 17 and 18 (Step 4: does a second hidden layer help?) -----
# nnet allows only one hidden layer, so for two layers we use keras3
# (R interface to TensorFlow): ReLU in the hidden layers, sigmoid output
# (P(malignant), binary classification), dropout and early stopping
# against overfitting, binary cross-entropy loss, the SAME 5 folds and
# scaling inside each fold, scored by CV AUC like nnet.
# 21 settings: 1 layer (8, 16, 32) and 2 layers (16-8, 16-16, 32-8, 32-16),
# each with dropout 0, 0.2, 0.4 -> Figure 7 (slide 18).
# Our run: best 1 layer 16 neurons, dropout 0.4: 0.9943;
#          best 2 layers 32-8, no dropout: 0.9949 (+0.0006, a tenth of
#          the fold SD; most 2-layer settings are lower) -> no real gain,
#          stop at one hidden layer and keep nn_tuned.
# Numbers can differ slightly in R (random starts).
# ============================================================
# 12. DEEPER NETWORKS WITH KERAS3
# ============================================================

# ---------------------------------------------------------------------
# 12.0 Install keras3 (only once per computer)
# ---------------------------------------------------------------------
# keras3 is an R interface to Python's Keras/TensorFlow. install_keras()
# downloads Python (if needed) and creates a virtual environment called
# "r-keras" with TensorFlow inside. This takes a few minutes.
#
#   install.packages("keras3")
#   keras3::install_keras()        # creates the "r-keras" Python env
#
# Then RESTART R (Session -> Restart R in RStudio) before continuing.
#
# Troubleshooting:
# - "Python not found": install_keras() can install Python itself;
#   otherwise install Python 3.10-3.12 from python.org and run again.
# - Apple Silicon Macs work with the same two lines.
# - Check that it works:  keras3::op_add(1, 2)   (should print 3)
# ---------------------------------------------------------------------

library(keras3)
library(pROC)

# outcome as 0/1: 1 = malignant (the class we want to catch)
y01 <- as.numeric(y_train == "M")
X   <- as.matrix(X_train)


# ---------------------------------------------------------------------
# 12.1 Build a network with any number of hidden layers
# ---------------------------------------------------------------------
# units = c(16)        -> one hidden layer with 16 neurons
# units = c(16, 8)     -> two hidden layers
# units = c(16, 8, 4)  -> three hidden layers
#
# Hidden layers use ReLU (fast to train, no vanishing gradient);
# each is followed by 20% dropout (randomly switches off neurons
# during training to prevent overfitting).
# The output layer uses sigmoid, so the output is a probability
# P(malignant) between 0 and 1 - needed for binary classification.
build_model <- function(units, dropout = 0.2) {
  inputs <- keras_input(shape = ncol(X))
  x <- inputs
  for (u in units) {
    x <- x |> layer_dense(units = u, activation = "relu")
    if (dropout > 0) x <- x |> layer_dropout(rate = dropout)
  }
  outputs <- x |> layer_dense(units = 1, activation = "sigmoid")
  model <- keras_model(inputs, outputs)
  model |> compile(
    optimizer = optimizer_adam(learning_rate = 1e-3),
    loss      = "binary_crossentropy"   # same loss as nnet (entropy = TRUE)
  )
  model
}


# ---------------------------------------------------------------------
# 12.2 5-fold cross-validated AUC, using the SAME folds as nnet
# ---------------------------------------------------------------------
# For each fold: standardize with the fold's own training mean/SD,
# train with early stopping, predict the held-out fold, compute AUC.
cv_auc <- function(units, dropout = 0.2) {
  aucs <- numeric(length(cv_folds))
  epochs <- numeric(length(cv_folds))
  for (k in seq_along(cv_folds)) {
    trn <- cv_folds[[k]]                 # row indices used for training
    val <- setdiff(seq_len(nrow(X)), trn)

    mu  <- colMeans(X[trn, ])
    sdv <- apply(X[trn, ], 2, sd)
    x_tr <- scale(X[trn, ], center = mu, scale = sdv)
    x_va <- scale(X[val, ], center = mu, scale = sdv)

    set_random_seed(123)                 # same starting weights each fold
    model <- build_model(units, dropout)

    # Early stopping: 20% of the fold's training data is held back to
    # watch the validation loss; training stops when it has not
    # improved for 20 epochs, and the best weights are restored.
    history <- model |> fit(
      x_tr, y01[trn],
      epochs = 300, batch_size = 32,
      validation_split = 0.2,
      callbacks = list(callback_early_stopping(
        monitor = "val_loss", patience = 20, restore_best_weights = TRUE
      )),
      verbose = 0
    )

    p <- as.numeric(predict(model, x_va, verbose = 0))
    aucs[k]   <- as.numeric(auc(roc(y01[val], p, quiet = TRUE)))
    epochs[k] <- length(history$metrics$loss)
  }
  c(cv_auc = mean(aucs), sd = sd(aucs), mean_epochs = round(mean(epochs)))
}


# ---------------------------------------------------------------------
# 12.3 Tune BOTH architectures, then compare the best of each
# ---------------------------------------------------------------------
# One hidden layer:  8, 16 or 32 neurons
# Two hidden layers: 16-8, 16-16, 32-8, 32-16
# Dropout rate:      0, 0.2, 0.4
grid <- rbind(
  expand.grid(units = c("8", "16", "32"),              dropout = c(0, 0.2, 0.4), stringsAsFactors = FALSE),
  expand.grid(units = c("16-8", "16-16", "32-8", "32-16"), dropout = c(0, 0.2, 0.4), stringsAsFactors = FALSE)
)
grid$layers <- ifelse(grepl("-", grid$units), 2, 1)

res <- t(mapply(function(u, d) {
  cv_auc(as.integer(strsplit(u, "-")[[1]]), d)[1:2]
}, grid$units, grid$dropout))
grid$cv_auc <- res[, 1]
grid$sd     <- res[, 2]
grid <- grid[order(-grid$cv_auc), ]
print(grid, digits = 4)

# Best setting per number of hidden layers
best_per_depth <- do.call(rbind, lapply(split(grid, grid$layers), function(g) g[1, ]))
print(best_per_depth, digits = 4)

# Stop rule: keep the second layer only if its best CV AUC beats
# the best one-layer network. Otherwise stop at one hidden layer.
if (best_per_depth$cv_auc[2] > best_per_depth$cv_auc[1]) {
  cat("Two hidden layers improve the CV AUC -> try a third layer next.\n")
} else {
  cat("The second layer does not improve the CV AUC -> stop, keep one hidden layer.\n")
}

# For comparison: our tuned nnet (size 5, decay 1) had CV AUC 0.9942.

# 12.4 Figure 7: CV AUC of every setting, by depth ------------------
grid$arch <- factor(grid$units, levels = rev(c("8", "16", "32", "16-8", "16-16", "32-8", "32-16")))
grid$depth <- ifelse(grid$layers == 1, "1 hidden layer", "2 hidden layers")
print(ggplot(grid, aes(cv_auc, arch)) +
        geom_vline(xintercept = max(nn_tuned$results$ROC), linetype = "dashed", color = "#c0392b") +
        geom_point(aes(color = factor(dropout)), size = 3.4) +
        geom_point(data = best_per_depth, aes(cv_auc, factor(units, levels = levels(grid$arch))),
                   shape = 21, size = 6, stroke = 1.2, color = "#111827") +
        facet_grid(depth ~ ., scales = "free_y", space = "free_y") +
        scale_color_manual(values = c("0" = "#9ab3d5", "0.2" = "#4a7ab5", "0.4" = "#1d3f6e"), name = "Dropout") +
        labs(x = "5-fold CV AUC", y = "Hidden neurons", title = "Keras: 21 tuned settings",
             caption = "Circled: best setting per depth. Red dashed line: nnet, 5 neurons, decay 1") +
        theme_minimal(base_size = 12) + theme(legend.position = "top"))
