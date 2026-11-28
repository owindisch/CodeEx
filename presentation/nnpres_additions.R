# ============================================================
# 11. ADDITIONAL ANALYSES FOR THE RESEARCH QUESTIONS
# ============================================================
# Paste this at the end of nnpres.R (or source() it after running nnpres.R).
# It reuses objects created there: train_cv, cv_control, cv_folds, train_data,
# test_data, X_train_scaled, X_test_scaled, y_train_binary, y_test,
# nn_tuned, nn_test_prob, nn_test_cm, predictor_names.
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
# 11.1 RQ2: Does the hidden layer pay off? Baselines on the same folds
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
# 11.2 RQ2: Is the difference real? Repeated CV (10 x 5-fold), paired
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
# 11.3 RQ1: How certain are the test results? Exact binomial CIs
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
# 11.4 RQ1 (clinical): Choosing the threshold to avoid missed cancers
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
# 11.5 RQ3: Which nuclear characteristics drive the diagnosis?
#       Grouped permutation importance (handles correlated predictors)
# ------------------------------------------------------------
# Permuting one feature at a time understates importance when features are
# correlated (radius, perimeter, area). Here all three versions of a
# characteristic (mean, se, worst) are shuffled together, with the same rows
# for each, so the correlated copies cannot stand in for each other.
characteristics <- unique(sub("_(mean|se|worst)$", "", predictor_names))
groups <- setNames(lapply(characteristics, function(g)
  which(sub("_(mean|se|worst)$", "", predictor_names) == g)), characteristics)

fold_auc <- function(model, X, truth)
  as.numeric(auc(roc(truth, as.vector(predict(model, X)),
                     levels = c("B", "M"), direction = "<", quiet = TRUE)))

set.seed(123)
group_importance <- do.call(rbind, lapply(seq_along(cv_folds), function(fold) {
  tr <- train_data[cv_folds[[fold]], ]
  va <- train_data[-cv_folds[[fold]], ]
  m  <- sapply(tr[, predictor_names], mean)
  s  <- sapply(tr[, predictor_names], sd)
  Xtr <- scale(tr[, predictor_names], m, s)
  Xva <- scale(va[, predictor_names], m, s)
  model <- nnet(Xtr, ifelse(tr$diagnosis == "M", 1, 0),
                size = nn_tuned$bestTune$size, decay = nn_tuned$bestTune$decay,
                entropy = TRUE, maxit = 1000, trace = FALSE)
  base <- fold_auc(model, Xva, va$diagnosis)
  data.frame(Fold = fold, Characteristic = characteristics,
             Importance = sapply(groups, function(cols) mean(replicate(10, {
               Xp <- Xva
               Xp[, cols] <- Xp[sample(nrow(Xp)), cols]
               base - fold_auc(model, Xp, va$diagnosis)
             }))))
}))

group_summary <- aggregate(Importance ~ Characteristic, group_importance, mean)
group_summary <- group_summary[order(-group_summary$Importance), ]
print(group_summary, digits = 3)

print(ggplot(group_summary,
             aes(x = reorder(gsub("[._]", " ", Characteristic), Importance), y = Importance)) +
        geom_col(fill = "steelblue", width = 0.7) + coord_flip() +
        labs(title = "Which nuclear characteristics matter?",
             subtitle = "Drop in validation AUC when mean, SE and worst are shuffled together",
             x = NULL, y = "Decrease in AUC") +
        theme_minimal())

# ------------------------------------------------------------
# 11.6 Limitation check: How stable is the network across random starts?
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
