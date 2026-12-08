library(randomForest); library(iml); library(ggplot2); library(gridExtra)   # iml::LocalModel also needs glmnet and gower
setwd("C:/Users/Gebruiker/OneDrive - Erasmus University Rotterdam/Seminar DSMA/Local Interpretation")
load("TransportModeSweden.RData")

## 2. Data
data$mode <- factor(data$mode, levels = c(0, 1), labels = c("PT", "Car"))
n_raw   <- nrow(data)
outlier <- data$time_pt > 300                       # implausible PT times (more than 5 hours one way)
n_out   <- sum(outlier); out_range <- range(data$time_pt[outlier])
data    <- data[!outlier, ]
share_car <- mean(data$mode == "Car")
med    <- sapply(data[, c("time_pt", "time_car", "time_ratio")], median)
shares <- round(100 * colMeans(data[, c("one_transfer", "mult_transfer", "walk_500", "wait_5",
                                        "high_freq", "dist_20", "high_inc", "high_ed", "woman")]))
car_by <- function(v) round(100 * tapply(data$mode == "Car", data[[v]], mean))   # % car per group
car_by("woman"); car_by("wait_5")

# stratified test set of 100 commuters, rest is training set
set.seed(123)
n_test <- 100
test_rows <- unlist(lapply(split(seq_len(nrow(data)), data$mode),
                           function(rows) sample(rows, round(n_test * length(rows) / nrow(data)))))
train <- data[-test_rows, ]; test <- data[test_rows, ]
X_train <- train[, names(train) != "mode"]; X_test <- test[, names(test) != "mode"]

## 4. Results: random forest and accuracy
set.seed(123)
rf <- randomForest(mode ~ ., data = train, ntree = 500)
acc_oob   <- 1 - rf$err.rate[rf$ntree, "OOB"]
p_test    <- predict(rf, test, type = "prob")[, "Car"]          # f(x) = P(car)
pred_test <- predict(rf, test, type = "class")
correct   <- pred_test == test$mode
acc_test  <- mean(correct)
acc_baseline <- max(mean(test$mode == "Car"), mean(test$mode == "PT"))
table(Predicted = pred_test, Actual = test$mode)

# Shapley values for all test commuters and mean |phi| per predictor
predictor <- Predictor$new(rf, data = X_train, y = train$mode,
                           predict.function = function(model, newdata) predict(model, newdata, type = "prob")[, "Car"])
set.seed(123)
shap <- Shapley$new(predictor, x.interest = X_test[1, ], sample.size = 100)
phi_all <- do.call(rbind, lapply(seq_len(nrow(X_test)), function(i) {
  shap$explain(X_test[i, ])
  cbind(id = i, shap$results[, c("feature", "phi")])
}))
imp_local <- aggregate(phi ~ feature, data = transform(phi_all, phi = abs(phi)), FUN = mean)
imp_local <- imp_local[order(-imp_local$phi), ]
# direction: correlation between a predictor's value and its Shapley value (> 0: higher value -> car)
direction <- sapply(imp_local$feature, function(v) cor(phi_all$phi[phi_all$feature == v], X_test[[v]]))
round(direction, 2)

# commuter A = most confident correct prediction, commuter B = most confident wrong prediction
conf  <- abs(p_test - 0.5)
obs_c <- which(correct)[which.max(conf[correct])]
obs_w <- which(!correct)[which.max(conf[!correct])]
test[c(obs_c, obs_w), ]; p_test[c(obs_c, obs_w)]
avg_pred <- mean(predict(rf, train, type = "prob")[, "Car"])   # E[f(X)]
set.seed(123)
shap_c <- Shapley$new(predictor, x.interest = X_test[obs_c, ], sample.size = 200)
shap_w <- Shapley$new(predictor, x.interest = X_test[obs_w, ], sample.size = 200)
shap_c$results; shap_w$results

# diagnostics: efficiency (sum of phi vs f(x) - E[f(X)]) and largest standard error
eff_c <- c(sum(shap_c$results$phi), p_test[obs_c] - avg_pred)
eff_w <- c(sum(shap_w$results$phi), p_test[obs_w] - avg_pred)
se_max <- max(sqrt(c(shap_c$results$phi.var, shap_w$results$phi.var) / 200))
eff_c; eff_w; se_max

# check with LIME (k = 3): which predictors does it select for A and B?
lime_c <- LocalModel$new(predictor, x.interest = X_test[obs_c, ], k = 3)
lime_w <- LocalModel$new(predictor, x.interest = X_test[obs_w, ], k = 3)
lime_c$results[, c("feature", "beta", "effect")]; lime_w$results[, c("feature", "beta", "effect")]

# Figure 1
th <- theme(text = element_text(size = 9), plot.title = element_text(size = 9))
grid.arrange(
  ggplot(imp_local, aes(x = phi, y = reorder(feature, phi))) + geom_col(fill = "steelblue") +
    labs(x = "Mean |Shapley value|", y = NULL, title = "Test set") + theme_minimal() + th,
  plot(shap_c) + ggtitle(sprintf("A (correct): actual %s, P(car) = %.2f", test$mode[obs_c], p_test[obs_c])) + th,
  plot(shap_w) + ggtitle(sprintf("B (wrong): actual %s, P(car) = %.2f", test$mode[obs_w], p_test[obs_w])) + th,
  ncol = 3, widths = c(0.8, 1, 1))
