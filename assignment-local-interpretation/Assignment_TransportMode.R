knitr::opts_chunk$set(echo = FALSE, message = FALSE, warning = FALSE,
                      fig.align = "center", fig.pos = "H")

library(randomForest);library(iml);library(ggplot2);library(gridExtra)
load("TransportModeSweden.RData")
str(data)
data$mode <- factor(data$mode, levels = c(0,1), labels = c("pt", "car"))
n_raw <- nrow(data)
outlier <- data$time_pt > 300 # all pt times with more than 5h one-way
n_out <- sum(outlier); out_range <- range(data$time_pt[outlier])
data <- data[!outlier, ] # removed outliers
share_car <- mean(data$mode == "car")
med <- sapply(data[, c("time_pt", "time_car", "time_ratio")], median)
shares <- round(100*colMeans(data[, c("one_transfer", "mult_transfer", "walk_500", "wait_5",
                                      "high_freq", "dist_20", "high_inc", "high_ed", "woman")]))
car_by <- function(v)round(100*tapply(data$mode == "car", data[[v]], mean)) # % car per group
car_by("woman"); car_by("wait_5")
set.seed(123)
n_test <- 100 #  test set can be small for local interpretations
test_rows <- unlist(lapply(split(seq_len(nrow(data)), data$mode),
                           function(rows)sample(rows,round(n_test*length(rows) / nrow(data)))))
train <- data[-test_rows, ]
test <- data[test_rows, ]
X_train <- train[, names(train) != "mode"]
X_test <- test[, names(test) != "mode"]

B <- 500; m <- floor(sqrt(ncol(X_train)))            
set.seed(123)
rf <- randomForest(mode ~ ., data = train, ntree = B, mtry = m)
oob_share <- mean(rf$oob.times) / B # share of trees an obs. is OOB for
acc_oob   <- 1 - rf$err.rate[B, "OOB"]               
oob_share; acc_oob
p_test    <- predict(rf, test, type = "prob")[, "car"] # share of trees voting car
pred_test <- predict(rf, test, type = "class")
correct   <- pred_test == test$mode
acc_test  <- mean(correct)
acc_baseline <- max(mean(test$mode == "car"), mean(test$mode == "pt")) # the most common class
conf_matrix <- table(Predicted = pred_test, Actual = test$mode)
conf_matrix
precision <- conf_matrix["car", "car"] / sum(conf_matrix["car", ]) # share of predicted car users who drive
recall    <- conf_matrix["car", "car"] / sum(conf_matrix[, "car"]) # share of car users predicted as such
f1        <- 2 * precision * recall / (precision + recall)
precision; recall; f1

predictor <- Predictor$new(rf, data = X_train, y = train$mode,
                           predict.function = function(model, newdata) predict(model, newdata, type = "prob")[, "car"])
M <- 100 
set.seed(123)
phi_all <- do.call(rbind, lapply(seq_len(nrow(X_test)), function(i) {
  s <- Shapley$new(predictor, x.interest = X_test[i, ], sample.size = M)
  cbind(id = i, s$results[, c("feature", "phi")])
}))
imp_local <- aggregate(phi ~ feature, data = transform(phi_all, phi = abs(phi)), FUN = mean)
imp_local <- imp_local[order(-imp_local$phi), ]
direction <- sapply(imp_local$feature, function(v) cor(phi_all$phi[phi_all$feature == v], X_test[[v]]))
round(direction, 2) # corr between a predictor's value and its shap value

conf  <- abs(p_test - 0.5)
obs_c <- which(correct)[which.max(conf[correct])]
obs_w <- which(!correct)[which.max(conf[!correct])]
test[c(obs_c, obs_w), ]; p_test[c(obs_c, obs_w)]
avg_pred <- mean(predict(rf, train, type = "prob")[, "car"])   # E[f(X)] = v_x(empty set)
M_ab <- 200                                                    # more draws for A and B: smaller standard errors
set.seed(123)
shap_c <- Shapley$new(predictor, x.interest = X_test[obs_c, ], sample.size = M_ab)
shap_w <- Shapley$new(predictor, x.interest = X_test[obs_w, ], sample.size = M_ab)
shap_c$results; shap_w$results

eff_c <- c(sum(shap_c$results$phi), p_test[obs_c] - avg_pred) # efficiency
eff_w <- c(sum(shap_w$results$phi), p_test[obs_w] - avg_pred) 
se_max <- max(sqrt(c(shap_c$results$phi.var, shap_w$results$phi.var) / M_ab)) # largest monte carlo se
eff_c; eff_w; se_max
k <- 3 # LIME check: g uses at most k predictors
lime_c <- LocalModel$new(predictor, x.interest = X_test[obs_c, ], k = k)
lime_w <- LocalModel$new(predictor, x.interest = X_test[obs_w, ], k = k)
lime_c$results[, c("feature", "beta", "effect")]; lime_w$results[, c("feature", "beta", "effect")]

lab <- function(s) { # round numeric feature values in the plot labels
  r <- s$results
  v <- suppressWarnings(as.numeric(sub(".*=", "", r$feature.value)))
  s$results$feature.value <- paste0(r$feature, "=", ifelse(is.na(v), sub(".*=", "", r$feature.value), round(v, 2)))
  s }
shap_c <- lab(shap_c); shap_w <- lab(shap_w)
th <- theme(text = element_text(size = 9), plot.title = element_text(size = 9))
grid.arrange(
  ggplot(imp_local, aes(x = phi, y = reorder(feature, phi))) + geom_col(fill = "pink") +
    labs(x = "Mean |Shapley value|", y = NULL, title = "Test set") + theme_minimal() + th,
  plot(shap_c) + ggtitle(sprintf("A (correct): actual %s, P(car) = %.2f", test$mode[obs_c], p_test[obs_c])) + th,
  plot(shap_w) + ggtitle(sprintf("B (wrong): actual %s, P(car) = %.2f", test$mode[obs_w], p_test[obs_w])) + th,
  ncol = 3, widths = c(0.8, 1, 1))

## NA
