# =====================================================================
# Step 3 (slides 14-16): extended hyperparameter tuning of nnet
# Run AFTER nnpres_full.R sections 1-5 (needs train_cv and cv_control).
# =====================================================================

library(caret)
library(ggplot2)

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
