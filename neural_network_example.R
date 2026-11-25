# =============================================================================
# Neural networks in R: (1) a 2-2-1 network trained by hand with
# backpropagation, (2) a multilayer perceptron fitted and tuned with nnet.
# Only base R plus the recommended packages nnet and MASS are needed.
# =============================================================================

# -----------------------------------------------------------------------------
# PART 1: a tiny network trained from scratch on XOR
# -----------------------------------------------------------------------------
# XOR cannot be separated by a straight line, so logistic regression (a network
# with no hidden layer) fails on it. One hidden layer with 2 neurons is enough.

X <- matrix(c(0, 0,
              0, 1,
              1, 0,
              1, 1), ncol = 2, byrow = TRUE)
y <- c(0, 1, 1, 0)

sigmoid  <- function(z) 1 / (1 + exp(-z))
dsigmoid <- function(a) a * (1 - a)      # derivative, written in terms of the output a

set.seed(2)   # NOTE: with set.seed(1) or set.seed(42) training gets stuck in a
              # local minimum (two of the four outputs stay near 0.5). The result
              # depends on the random starting weights; see Moro et al. (2014).
# Topology 2-2-1: weight matrices and bias vectors
W1 <- matrix(runif(4, -1, 1), nrow = 2)  # input  -> hidden (2 x 2)
b1 <- runif(2, -1, 1)
W2 <- matrix(runif(2, -1, 1), nrow = 2)  # hidden -> output (2 x 1)
b2 <- runif(1, -1, 1)

eta    <- 0.5     # learning rate
epochs <- 10000
loss   <- numeric(epochs)

for (e in 1:epochs) {
  # ---- forward pass ----
  Z1 <- sweep(X %*% W1, 2, b1, "+")      # weighted sums, hidden layer
  A1 <- sigmoid(Z1)                      # hidden activations
  Z2 <- A1 %*% W2 + b2                   # weighted sum, output
  A2 <- sigmoid(Z2)                      # network output y-hat

  loss[e] <- mean((A2 - y)^2) / 2        # squared-error loss

  # ---- backward pass (chain rule) ----
  delta2 <- (A2 - y) * dsigmoid(A2)              # error signal at output
  delta1 <- (delta2 %*% t(W2)) * dsigmoid(A1)    # error sent back to hidden layer

  # ---- gradient-descent update ----
  n  <- nrow(X)
  W2 <- W2 - eta * t(A1) %*% delta2 / n
  b2 <- b2 - eta * sum(delta2) / n
  W1 <- W1 - eta * t(X)  %*% delta1 / n
  b1 <- b1 - eta * colSums(delta1) / n
}

cat("PART 1 - XOR network trained with backpropagation\n")
cat(sprintf("  loss after 1 epoch:      %.4f\n", loss[1]))
cat(sprintf("  loss after %d epochs: %.4f\n", epochs, loss[epochs]))
print(data.frame(x1 = X[, 1], x2 = X[, 2], target = y, prediction = round(as.vector(A2), 3)))

# For comparison: logistic regression (no hidden layer) cannot fit XOR
lr <- suppressWarnings(glm(y ~ X[, 1] + X[, 2], family = binomial))
cat("  logistic regression predictions:", round(fitted(lr), 3), "\n\n")

plot(loss, type = "l", log = "x", xlab = "epoch", ylab = "loss",
     main = "Training loss of the 2-2-1 network on XOR")

# -----------------------------------------------------------------------------
# PART 2: a real classification task with nnet (single hidden layer MLP)
# -----------------------------------------------------------------------------
# Pima Indians diabetes data (MASS): 7 inputs, binary output (diabetes yes/no).
# This mirrors the bank-telemarketing setup of Moro et al. (2014):
# standardised inputs, one hidden layer with H neurons, logistic activation,
# BFGS training, H chosen by grid search on a validation set, and an
# ensemble of networks to reduce the effect of the random starting weights.

library(nnet)
library(MASS)

train <- Pima.tr                         # 200 cases
test  <- Pima.te                         # 332 cases
inputs <- setdiff(names(train), "type")

# Standardise inputs using training-set mean and sd
mu  <- sapply(train[inputs], mean)
sdv <- sapply(train[inputs], sd)
scale_df <- function(d) { d[inputs] <- scale(d[inputs], mu, sdv); d }
train <- scale_df(train)
test  <- scale_df(test)

# AUC via the Mann-Whitney / rank formula
auc <- function(prob, truth) {
  pos <- truth == "Yes"
  r <- rank(prob)
  (sum(r[pos]) - sum(pos) * (sum(pos) + 1) / 2) / (sum(pos) * sum(!pos))
}

# Hold-out split of the training data: 2/3 fit, 1/3 validation
set.seed(1)
idx <- sample(nrow(train), round(2 / 3 * nrow(train)))
fit_part <- train[idx, ]
val_part <- train[-idx, ]

# Grid search over the hyperparameters:
#   size  = H, number of hidden neurons (topology)
#   decay = weight decay lambda (L2 penalty, regularisation)
grid <- expand.grid(size = c(0, 1, 2, 4, 6, 8), decay = c(0, 0.01, 0.1, 1))
grid$val_auc <- NA

for (g in seq_len(nrow(grid))) {
  s <- grid$size[g]; d <- grid$decay[g]
  aucs <- replicate(5, {                 # 5 random starts per setting
    m <- nnet(type ~ ., data = fit_part, size = s, decay = d,
              skip = (s == 0),           # size 0 + skip layer = logistic regression
              maxit = 500, trace = FALSE)
    auc(predict(m, val_part, type = "raw"), val_part$type)
  })
  grid$val_auc[g] <- mean(aucs)
}

cat("PART 2 - grid search (validation AUC; rows = H, columns = decay)\n")
print(reshape(grid, idvar = "size", timevar = "decay", direction = "wide"), digits = 3)
best_all <- grid[which.max(grid$val_auc), ]
cat(sprintf("  best overall: H = %d, decay = %.2f\n", best_all$size, best_all$decay))
# H = 0 means logistic regression. To show an actual network, the final model
# uses the best setting that has at least one hidden neuron.
nn_grid <- grid[grid$size > 0, ]
best <- nn_grid[which.max(nn_grid$val_auc), ]
cat(sprintf("  best with a hidden layer: H = %d, decay = %.2f\n\n", best$size, best$decay))

# Final model: ensemble of 7 networks (as in Moro et al., N_r = 7) trained on
# all training data with the chosen hyperparameters; predictions are averaged.
set.seed(2)
ens <- lapply(1:7, function(i)
  nnet(type ~ ., data = train, size = best$size, decay = best$decay,
       skip = (best$size == 0), maxit = 500, trace = FALSE))
p_nn <- rowMeans(sapply(ens, predict, newdata = test, type = "raw"))

# Benchmark: logistic regression
lr2  <- glm(type ~ ., data = train, family = binomial)
p_lr <- predict(lr2, test, type = "response")

cat("PART 2 - test-set results\n")
cat(sprintf("  Neural network ensemble  AUC = %.3f\n", auc(p_nn, test$type)))
cat(sprintf("  Logistic regression      AUC = %.3f\n", auc(p_lr, test$type)))
cat("  Confusion matrix of the NN (threshold 0.5):\n")
print(table(predicted = ifelse(p_nn > 0.5, "Yes", "No"), actual = test$type))

# Inspect one fitted network: number of weights and the weights themselves
cat("\n  Architecture of one ensemble member:", ens[[1]]$n, "(inputs-hidden-outputs),",
    length(ens[[1]]$wts), "weights\n")
