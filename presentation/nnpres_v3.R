# ============================================================
# Breast cancer diagnosis with a neural network
# RQ: Can a neural network diagnose breast cancer reliably from
#     30 biopsy measurements, without missing cancers?
#
# R code for Breast_cancer_diagnosis_with_a_neural_network_v3_steps.pptx.
# Only what the main slides show; each block names its slide.
# Needs wdbc.data in the working directory.
# Sections 1-7 run in about a minute; section 8 (keras3) takes longer.
# Run it line by line in RStudio, or with source("nnpres_v3.R", echo = TRUE)
# so that tables and plots are shown.
# ============================================================

# install.packages(c("ggplot2", "tidyr", "caret", "nnet", "NeuralNetTools", "pROC"))
library(ggplot2)
library(tidyr)
library(caret)
library(nnet)
library(NeuralNetTools)
library(pROC)


# ============================================================
# 1. DATA (slides 3-4)
# ============================================================

# wdbc.data has no header: id, diagnosis, then 10 characteristics
# as mean, standard error (se) and worst = 30 predictors
data <- read.csv("wdbc.data", header = FALSE)
characteristics <- c("radius", "texture", "perimeter", "area", "smoothness",
                     "compactness", "concavity", "concave.points",
                     "symmetry", "fractal_dimension")
names(data) <- c("id", "diagnosis",
                 paste0(characteristics, "_mean"),
                 paste0(characteristics, "_se"),
                 paste0(characteristics, "_worst"))

# Slide 4, cleaning: drop id, target as factor (binary: B / M)
data$id <- NULL
data$diagnosis <- factor(data$diagnosis, levels = c("B", "M"))
sum(is.na(data))                                   # 0 missing values
sum(duplicated(data))                              # 0 duplicate rows
sum(sapply(data[, -1], var) == 0)                  # 0 zero-variance predictors

# Slide 3, Figure 1: 357 benign, 212 malignant
table(data$diagnosis)
ggplot(data, aes(diagnosis, fill = diagnosis)) +
  geom_bar(width = 0.6) +
  geom_text(stat = "count", aes(label = after_stat(count)), vjust = -0.5) +
  scale_x_discrete(labels = c("Benign", "Malignant")) +
  scale_fill_manual(values = c("steelblue", "indianred")) +
  labs(title = "Distribution of Breast Cancer Diagnoses", x = "Diagnosis",
       y = "Number of Observations") +
  theme_minimal() + theme(legend.position = "none")


# ============================================================
# 2. SPLIT, STANDARDIZATION, CV FOLDS (slides 4-5)
# ============================================================

# Stratified 80/20 split: 456 training, 113 test samples
set.seed(123)
train_index <- createDataPartition(data$diagnosis, p = 0.8, list = FALSE)
train_data <- data[train_index, ]
test_data  <- data[-train_index, ]

X_train <- train_data[, -1]; y_train <- train_data$diagnosis
X_test  <- test_data[, -1];  y_test  <- test_data$diagnosis

# Standardize with the TRAINING mean and SD (no test information leaks)
train_means <- sapply(X_train, mean)
train_sds   <- sapply(X_train, sd)
X_train_scaled <- scale(X_train, center = train_means, scale = train_sds)
X_test_scaled  <- scale(X_test,  center = train_means, scale = train_sds)
y_train_binary <- ifelse(y_train == "M", 1, 0)     # nnet needs 0/1

# Slide 5, Figure 2: five predictors before and after standardization
vars <- c("area_mean", "radius_mean", "texture_mean", "smoothness_mean",
          "fractal_dimension_mean")
scaling_plot <- rbind(
  data.frame(pivot_longer(X_train[, vars], everything()), Stage = "Before"),
  data.frame(pivot_longer(as.data.frame(X_train_scaled[, vars]), everything()),
             Stage = "After"))
scaling_plot$Stage <- factor(scaling_plot$Stage, levels = c("Before", "After"))
ggplot(scaling_plot, aes(sub("_mean", "", name), value, fill = name)) +
  geom_boxplot() +
  facet_wrap(~ Stage, scales = "free_y") +
  labs(title = "Effect of Standardization on Predictor Scales", x = NULL, y = "Value") +
  theme_minimal() +
  theme(legend.position = "none", axis.text.x = element_text(angle = 45, hjust = 1))

# The same 5 stratified folds for every model we compare.
# caret re-estimates the scaling inside each fold (preProcess).
set.seed(123)
cv_folds <- createFolds(y_train, k = 5, returnTrain = TRUE)
cv_control <- trainControl(method = "cv", number = 5, index = cv_folds,
                           classProbs = TRUE, summaryFunction = twoClassSummary,
                           savePredictions = "final")
train_cv <- train_data
train_cv$diagnosis <- factor(train_cv$diagnosis, levels = c("M", "B"))  # M = positive class


# ============================================================
# 3. STEP 1: FIRST MODEL (slides 9 and 11)
# ============================================================

# 30-5-1 network, sigmoid activation, cross-entropy loss (entropy = TRUE),
# no weight decay, BFGS for at most maxit = 1000 iterations
set.seed(123)
trace_out <- capture.output(
  nn_model <- nnet(X_train_scaled, y_train_binary, size = 5, entropy = TRUE,
                   decay = 0, maxit = 1000, trace = TRUE))
tail(trace_out, 2)        # slide 9: last iteration (~90) and "converged"

# Slide 11, left table: perfect on the training data
train_pred <- ifelse(predict(nn_model, X_train_scaled) >= 0.5, 1, 0)
c(accuracy     = mean(train_pred == y_train_binary),
  misclassified = sum(train_pred != y_train_binary),
  final_loss   = nn_model$value,
  largest_weight = max(abs(nn_model$wts)))

# Slide 11, right table: the same network under 5-fold CV (AUC 0.966)
set.seed(123)
nn_cv <- train(diagnosis ~ ., data = train_cv, method = "nnet",
               preProcess = c("center", "scale"), trControl = cv_control,
               tuneGrid = data.frame(size = 5, decay = 0),
               metric = "ROC", maxit = 1000, trace = FALSE)
nn_cv$results[, c("ROC", "Sens", "Spec", "ROCSD")]


# ============================================================
# 4. STEP 2: WEIGHT DECAY (slide 12)
# ============================================================

# Same network, decay = 1: loss + 1 * sum of squared weights
set.seed(123)
nn_decay <- nnet(X_train_scaled, y_train_binary, size = 5, entropy = TRUE,
                 decay = 1, maxit = 1000, trace = FALSE)

# Table: weights about 33 times smaller
data.frame(Decay = c(0, 1),
           Mean_abs = c(mean(abs(nn_model$wts)), mean(abs(nn_decay$wts))),
           Max_abs  = c(max(abs(nn_model$wts)),  max(abs(nn_decay$wts))),
           L2_norm  = c(sqrt(sum(nn_model$wts^2)), sqrt(sum(nn_decay$wts^2))))

# Figure 5: absolute weights of the two networks
weights <- data.frame(Decay = rep(c("Decay 0", "Decay 1"), each = length(nn_model$wts)),
                      Abs_weight = abs(c(nn_model$wts, nn_decay$wts)))
ggplot(weights, aes(Decay, Abs_weight, fill = Decay)) +
  geom_boxplot(width = 0.5) +
  scale_fill_manual(values = c("indianred", "steelblue")) +
  labs(title = "Effect of Weight Decay on Neural Network Weights", x = NULL,
       y = "Absolute Weight") +
  theme_minimal() + theme(legend.position = "none")


# ============================================================
# 5. STEP 3: TUNING SIZE AND DECAY (slides 14-16)
# ============================================================

# First grid: 5 sizes x 5 decays. Best: size 5, decay 1 (CV AUC 0.9942).
# This is our final model, nn_tuned.
set.seed(123)
nn_tuned <- train(diagnosis ~ ., data = train_cv, method = "nnet",
                  preProcess = c("center", "scale"), trControl = cv_control,
                  tuneGrid = expand.grid(size = c(1, 3, 5, 10, 15),
                                         decay = c(0, 0.001, 0.01, 0.1, 1)),
                  metric = "ROC", maxit = 1000, trace = FALSE)
nn_tuned$bestTune

# Decay 1 was the edge of that grid, so we extend it:
# 6 sizes x 8 decays = 48 settings, 240 networks, same folds
set.seed(123)
nn_ext <- train(diagnosis ~ ., data = train_cv, method = "nnet",
                preProcess = c("center", "scale"), trControl = cv_control,
                tuneGrid = expand.grid(size = c(1, 3, 5, 10, 15, 20),
                                       decay = c(0, 0.01, 0.1, 0.5, 1, 2, 5, 10)),
                metric = "ROC", maxit = 1000, trace = FALSE)

# Slide 16: top ten. They differ by < 0.001, far less than the fold SD
# (~0.006), so size 5 / decay 1 is tied with the best -> we keep nn_tuned.
ext <- nn_ext$results
head(ext[order(-ext$ROC), c("size", "decay", "ROC", "ROCSD")], 10)

# Slide 15, Figure 6: heatmap of the 48 settings
ggplot(ext, aes(factor(decay), factor(size), fill = ROC)) +
  geom_tile(color = "white") +
  geom_text(aes(label = sprintf("%.4f", ROC)), size = 3) +
  geom_tile(data = subset(ext, size == 5 & decay == 1), fill = NA,
            color = "#c0392b", linewidth = 1.3) +
  scale_fill_gradient(low = "#eef3fa", high = "#2c5d93", name = "CV AUC") +
  labs(x = "Weight decay", y = "Hidden neurons",
       title = "5-fold CV AUC of 48 nnet settings",
       caption = "Red frame: our model (5 neurons, decay 1)") +
  theme_minimal()

# Slide 8, Figure 3: the final 30-5-1 network
plotnet(nn_tuned$finalModel, pos_col = "steelblue", neg_col = "indianred",
        circle_col = "grey90", cex_val = 0.6, bias = TRUE)


# ============================================================
# 6. STANDARDIZATION MATTERS (slide 19)
# ============================================================

# Same network (size 5, decay 1), same folds, with and without scaling
set.seed(123)
nn_raw <- train(diagnosis ~ ., data = train_cv, method = "nnet",
                trControl = cv_control, tuneGrid = data.frame(size = 5, decay = 1),
                metric = "ROC", maxit = 1000, trace = FALSE)
set.seed(123)
nn_scaled <- train(diagnosis ~ ., data = train_cv, method = "nnet",
                   preProcess = c("center", "scale"), trControl = cv_control,
                   tuneGrid = data.frame(size = 5, decay = 1),
                   metric = "ROC", maxit = 1000, trace = FALSE)
scaling <- rbind(Raw = nn_raw$results, Scaled = nn_scaled$results)[, c("ROC", "Sens", "Spec", "ROCSD")]
scaling

# Figure 8
scaling_long <- pivot_longer(data.frame(Input = rownames(scaling), scaling[, 1:3]), -Input)
ggplot(scaling_long, aes(name, value, fill = Input)) +
  geom_col(position = position_dodge(0.8), width = 0.7) +
  geom_text(aes(label = round(value, 3)), position = position_dodge(0.8), vjust = -0.4) +
  scale_fill_manual(values = c(Raw = "indianred", Scaled = "steelblue")) +
  labs(title = "Effect of Standardization on Neural Network Performance",
       x = NULL, y = "Cross-validation performance", fill = NULL) +
  theme_minimal()


# ============================================================
# 7. STEP 5: TEST SET AND THE RESEARCH QUESTION (slides 20-22)
# ============================================================

# First and only use of the 113 test samples
test_prob <- predict(nn_tuned, newdata = test_data, type = "prob")[, "M"]
test_pred <- factor(ifelse(test_prob >= 0.5, "M", "B"), levels = c("B", "M"))

# Slide 20: 112/113 correct, 42/42 cancers found, 1 false alarm
cm <- confusionMatrix(test_pred, y_test, positive = "M")
cm$table
cm$byClass[c("Sensitivity", "Specificity", "Precision")]
test_roc <- roc(y_test, test_prob, levels = c("B", "M"), direction = "<", quiet = TRUE)
auc(test_roc); ci.auc(test_roc)

# Figure 9: confusion matrix
ggplot(as.data.frame(cm$table), aes(Reference, Prediction, fill = Freq)) +
  geom_tile(color = "white") +
  geom_text(aes(label = Freq), size = 8) +
  scale_fill_gradient(low = "white", high = "steelblue") +
  labs(title = "Tuned Neural Network: Test Confusion Matrix",
       x = "Actual Diagnosis", y = "Predicted Diagnosis") +
  theme_minimal()

# Slide 21: exact 95% CIs (113 test samples -> wide intervals)
binom.test(sum(diag(cm$table)), sum(cm$table))$conf.int     # accuracy
binom.test(cm$table["M", "M"], sum(cm$table[, "M"]))$conf.int  # sensitivity

# Slide 21: cut-off table from the out-of-fold CV predictions of the
# final model (how many cancers are missed at each cut-off?)
oof <- merge(nn_tuned$pred, nn_tuned$bestTune)
do.call(rbind, lapply(c(0.5, 0.4, 0.3, 0.2, 0.1), function(t) {
  data.frame(Cutoff = t,
             CV_sens = mean(oof$M[oof$obs == "M"] >= t),
             CV_spec = mean(oof$M[oof$obs == "B"] <  t),
             CV_missed = sum(oof$M[oof$obs == "M"] < t),
             Test_missed = sum(test_prob[y_test == "M"] < t),
             Test_false_alarms = sum(test_prob[y_test == "B"] >= t))
}))

# Slide 22 (limitations): 20 random starting weights, without and with decay
y_test_binary <- ifelse(y_test == "M", 1, 0)
starts <- expand.grid(seed = 1:20, decay = c(0, 1))
starts$accuracy <- mapply(function(s, d) {
  set.seed(s)
  m <- nnet(X_train_scaled, y_train_binary, size = 5, decay = d,
            entropy = TRUE, maxit = 1000, trace = FALSE)
  mean((predict(m, X_test_scaled) >= 0.5) == y_test_binary)
}, starts$seed, starts$decay)
aggregate(accuracy ~ decay, starts, range)   # decay 0: 93.8-98.2%, decay 1: 99.1%


# ============================================================
# 8. STEP 4: A SECOND HIDDEN LAYER WITH KERAS3 (slides 17-18)
# ============================================================
# nnet allows only one hidden layer, so we use keras3 (TensorFlow from R).
# Install once, then restart R:
#   install.packages(c("reticulate", "keras3"))
# reticulate then downloads Python and TensorFlow by itself the first time
# keras3 is used (no install_keras() needed). TensorFlow needs Python 3.9-3.12.

library(reticulate)
library(keras3)
py_require(python_version = "3.11")       # TensorFlow has no Python 3.13 version
py_require("numpy<2", action = "remove")  # avoid a version conflict

X  <- as.matrix(X_train)
y01 <- y_train_binary

# ReLU hidden layers, optional dropout, sigmoid output = P(malignant)
build_model <- function(units, dropout) {
  inputs <- keras_input(shape = 30)
  x <- inputs
  for (u in units) {
    x <- layer_dense(x, u, activation = "relu")
    if (dropout > 0) x <- layer_dropout(x, dropout)
  }
  model <- keras_model(inputs, layer_dense(x, 1, activation = "sigmoid"))
  compile(model, optimizer = optimizer_adam(1e-3), loss = "binary_crossentropy")
  model
}

# CV AUC on the same 5 folds, scaled inside each fold, with early stopping
cv_auc <- function(units, dropout) {
  aucs <- sapply(cv_folds, function(trn) {
    val <- setdiff(seq_len(nrow(X)), trn)
    mu <- colMeans(X[trn, ]); s <- apply(X[trn, ], 2, sd)
    clear_session()                  # fresh TensorFlow state for each network
    set_random_seed(123)
    model <- build_model(units, dropout)
    fit(model, scale(X[trn, ], mu, s), y01[trn], epochs = 300, batch_size = 32,
        validation_split = 0.2, verbose = 0,
        callbacks = list(callback_early_stopping(patience = 20, restore_best_weights = TRUE)))
    p <- as.numeric(predict(model, scale(X[val, ], mu, s), verbose = 0))
    as.numeric(auc(roc(y01[val], p, levels = c(0, 1), direction = "<", quiet = TRUE)))
  })
  c(cv_auc = mean(aucs), sd = sd(aucs))
}

# 21 settings: 1 layer (8, 16, 32) and 2 layers (16-8 ... 32-16), dropout 0 / 0.2 / 0.4
grid <- expand.grid(units = c("8", "16", "32", "16-8", "16-16", "32-8", "32-16"),
                    dropout = c(0, 0.2, 0.4), stringsAsFactors = FALSE)
grid$layers <- ifelse(grepl("-", grid$units), 2, 1)

# Faster: run the 21 settings in parallel (one R + Python process per core),
# and save the result so it only has to run once.
if (file.exists("keras_grid.rds") && "cv_auc" %in% names(readRDS("keras_grid.rds"))) {
  grid <- readRDS("keras_grid.rds")
} else {
  library(parallel)
  cl <- makeCluster(max(1, min(4, detectCores() - 1)))
  clusterExport(cl, c("X", "y01", "cv_folds", "build_model", "cv_auc", "grid"))
  invisible(clusterEvalQ(cl, {
    # 1 thread per process, so they don't compete (must be set before Python starts)
    Sys.setenv(TF_NUM_INTRAOP_THREADS = "1", TF_NUM_INTEROP_THREADS = "1",
               OMP_NUM_THREADS = "1", TF_CPP_MIN_LOG_LEVEL = "2")
    library(reticulate); library(keras3); library(pROC)
    py_require(python_version = "3.11")
    py_require("numpy<2", action = "remove")
  }))
  res <- parLapply(cl, seq_len(nrow(grid)), function(i)
    cv_auc(as.integer(strsplit(grid$units[i], "-")[[1]]), grid$dropout[i]))
  stopCluster(cl)
  grid <- cbind(grid, do.call(rbind, res))
  saveRDS(grid, "keras_grid.rds")         # delete this file to run it again
}

# Slide 18: best per depth and the stop rule
best <- do.call(rbind, lapply(split(grid, grid$layers), function(g) g[which.max(g$cv_auc), ]))
best
aggregate(cv_auc ~ layers, grid, median)
# Our run: 1 layer 0.9943, 2 layers 0.9949 (+0.0006, a tenth of the fold SD,
# and most 2-layer settings are lower) -> no real gain: stop, keep nn_tuned.

# Figure 7
ggplot(grid, aes(cv_auc, factor(units, levels = rev(unique(grid$units))),
                 color = factor(dropout))) +
  geom_vline(xintercept = max(nn_tuned$results$ROC), linetype = "dashed", color = "#c0392b") +
  geom_point(size = 3.4) +
  facet_grid(layers ~ ., scales = "free_y", space = "free_y", labeller = label_both) +
  labs(x = "5-fold CV AUC", y = "Hidden neurons", color = "Dropout",
       title = "Keras: 21 tuned settings",
       caption = "Red dashed line: nnet, 5 neurons, decay 1") +
  theme_minimal() + theme(legend.position = "top")
