# =====================================================================
# Slide 18: does a deeper network help?  (keras3: ReLU hidden layers,
# sigmoid output, dropout, early stopping)
#
# Run this AFTER nnpres_full.R (or at least its sections up to the
# cross-validation folds), because it reuses:
#   X_train, y_train   - the 456 training samples (unscaled)
#   cv_folds           - the same 5 stratified folds as the nnet tuning
#
# Note: this file mirrors the Python/TensorFlow run that produced the
# numbers on slide 18 (same folds, same settings). Results in R can
# differ slightly in the 3rd-4th decimal because of random numbers.
# =====================================================================


# ---------------------------------------------------------------------
# 0. Install keras3 (only once per computer)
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
# 1. Build a network with any number of hidden layers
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
    x <- x |>
      layer_dense(units = u, activation = "relu") |>
      layer_dropout(rate = dropout)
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
# 2. 5-fold cross-validated AUC, using the SAME folds as nnet
# ---------------------------------------------------------------------
# For each fold: standardize with the fold's own training mean/SD,
# train with early stopping, predict the held-out fold, compute AUC.
cv_auc <- function(units) {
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
    model <- build_model(units)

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
# 3. Add hidden layers one at a time; stop when the CV AUC stops improving
# ---------------------------------------------------------------------
architectures <- list(
  "1 layer: 16"      = c(16),
  "2 layers: 16-8"   = c(16, 8),
  "3 layers: 16-8-4" = c(16, 8, 4)
)

results <- t(sapply(architectures, cv_auc))
print(round(results, 4))

# Stop rule: keep the deeper model only if it beats the shallower one
best <- 1
for (i in 2:nrow(results)) {
  if (results[i, "cv_auc"] > results[best, "cv_auc"]) {
    best <- i
  } else {
    cat("Adding layer", i, "did not improve the CV AUC -> stop.\n")
    break
  }
}
cat("Chosen:", rownames(results)[best], "\n")

# For comparison: our tuned nnet (size 5, decay 1) had CV AUC 0.9942.
#
# Expected (Python run, same folds):
#   1 layer: 16        0.9941  SD 0.0059
#   2 layers: 16-8     0.9903  SD 0.0087
#   3 layers: 16-8-4   0.9938  SD 0.0067
# -> the second layer does not help, so we stop at one hidden layer.
