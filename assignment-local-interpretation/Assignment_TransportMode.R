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

## Random forest: B trees, m = floor(sqrt(p)) predictors per split (randomForest default)
B <- 500; m <- floor(sqrt(ncol(X_train)))            # p = 13 -> m = 3
set.seed(123)
rf <- randomForest(mode ~ ., data = train, ntree = B, mtry = m)
acc_oob   <- 1 - rf$err.rate[B, "OOB"]               # OOB accuracy = 1 - OOB error
acc_oob
p_test    <- predict(rf, test, type = "prob")[, "Car"]          # f(x) = share of trees voting car
pred_test <- predict(rf, test, type = "class")
correct   <- pred_test == test$mode
acc_test  <- mean(correct)
acc_baseline <- max(mean(test$mode == "Car"), mean(test$mode == "PT"))   # always predict the most common class
conf_matrix <- table(Predicted = pred_test, Actual = test$mode)
conf_matrix
# car = positive class
precision <- conf_matrix["Car", "Car"] / sum(conf_matrix["Car", ])   # share of predicted car users who drive
recall    <- conf_matrix["Car", "Car"] / sum(conf_matrix[, "Car"])   # share of car users predicted as such
f1        <- 2 * precision * recall / (precision + recall)
precision; recall; f1

# Shapley values: Monte Carlo estimate with M draws (Strumbelj & Kononenko, 2014), background data = training set
predictor <- Predictor$new(rf, data = X_train, y = train$mode,
                           predict.function = function(model, newdata) predict(model, newdata, type = "prob")[, "Car"])
M <- 100
set.seed(123)
phi_all <- do.call(rbind, lapply(seq_len(nrow(X_test)), function(i) {
  s <- Shapley$new(predictor, x.interest = X_test[i, ], sample.size = M)
  cbind(id = i, s$results[, c("feature", "phi")])
}))
# global importance: mean |phi_hat_j| over the test commuters (Lundberg & Lee, 2017)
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
avg_pred <- mean(predict(rf, train, type = "prob")[, "Car"])   # E[f(X)] = v_x(empty set)
M_ab <- 200                                                    # more draws for A and B: smaller standard errors
set.seed(123)
shap_c <- Shapley$new(predictor, x.interest = X_test[obs_c, ], sample.size = M_ab)
shap_w <- Shapley$new(predictor, x.interest = X_test[obs_w, ], sample.size = M_ab)
shap_c$results; shap_w$results

# diagnostics: efficiency (sum of phi_hat should equal f(x) - E[f(X)]) and largest Monte Carlo standard error
eff_c <- c(sum(shap_c$results$phi), p_test[obs_c] - avg_pred)
eff_w <- c(sum(shap_w$results$phi), p_test[obs_w] - avg_pred)
se_max <- max(sqrt(c(shap_c$results$phi.var, shap_w$results$phi.var) / M_ab))
eff_c; eff_w; se_max

# check with LIME: weighted sparse linear model g near x; weights pi_x = 1 - Gower distance (iml default),
# Omega(g) limits g to k = 3 predictors. Does it select the same predictors as the Shapley values?
k <- 3
lime_c <- LocalModel$new(predictor, x.interest = X_test[obs_c, ], k = k)
lime_w <- LocalModel$new(predictor, x.interest = X_test[obs_w, ], k = k)
lime_c$results[, c("feature", "beta", "effect")]; lime_w$results[, c("feature", "beta", "effect")]

# Figure 1
th <- theme(text = element_text(size = 9), plot.title = element_text(size = 9))
grid.arrange(
  ggplot(imp_local, aes(x = phi, y = reorder(feature, phi))) + geom_col(fill = "steelblue") +
    labs(x = "Mean |Shapley value|", y = NULL, title = "Test set") + theme_minimal() + th,
  plot(shap_c) + ggtitle(sprintf("A (correct): actual %s, P(car) = %.2f", test$mode[obs_c], p_test[obs_c])) + th,
  plot(shap_w) + ggtitle(sprintf("B (wrong): actual %s, P(car) = %.2f", test$mode[obs_w], p_test[obs_w])) + th,
  ncol = 3, widths = c(0.8, 1, 1))
