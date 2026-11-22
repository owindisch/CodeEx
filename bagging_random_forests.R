## =====================================================================
## Bagging & Random Forests: all R code behind the presentation
## Example: Pima Indian diabetes data (MASS::Pima.tr, MASS::Pima.te)
##   Pima.tr = 200 women (training), Pima.te = 332 women (test)
##   outcome type = diabetic Yes/No; 7 predictors:
##   npreg, glu, bp, skin, bmi, ped, age
## Sections follow the slide numbers of the final deck (21 slides).
## Every number and figure on the slides comes out of this script.
## =====================================================================

# install.packages(c("MASS", "rpart", "randomForest", "ggplot2"))   # once
library(MASS)          # data
library(rpart)         # single classification tree
library(randomForest)  # bagging and random forests
library(ggplot2)       # figures

tr <- Pima.tr
te <- Pima.te
test_error <- function(pred) mean(pred != te$type)

col_yes <- "#C8602A"; col_no <- "#9DB4CB"; col_bag <- "#6B8FB5"; col_rf <- "#2E6B4F"; col_tree <- "#A3A8AE"
theme_set(theme_minimal(base_size = 14))


## ---- Slide 3: running example -----------------------------------------
str(tr)
table(tr$type)                              # 132 No, 68 Yes (34% diabetic)
table(te$type)                              # 223 No, 109 Yes (33%)
mean(te$type == "Yes")                      # baseline "always No" is wrong for 32.8%
t(aggregate(. ~ type, data = tr, FUN = median))   # medians by group (table on the slide)

ggplot(transform(tr, Diabetic = ifelse(type == "Yes", "Diabetic", "Not diabetic")),
       aes(glu, age, colour = Diabetic)) +
  geom_vline(xintercept = 123.5, linetype = 2, colour = "grey50") +
  geom_point(size = 2.5) +
  scale_colour_manual(values = c(Diabetic = col_yes, `Not diabetic` = col_no)) +
  labs(x = "Plasma glucose (glu)", y = "Age (years)", colour = NULL)


## ---- Slide 4: a single tree and Gini impurity ------------------------
set.seed(1)
tree <- rpart(type ~ ., data = tr)
print(tree)
plot(tree, uniform = TRUE, margin = 0.05); text(tree, use.n = TRUE, cex = 0.8)
# (rpart.plot::rpart.plot(tree) draws a nicer version)

gini <- function(y) { p <- mean(y == "Yes"); 2 * p * (1 - p) }   # = sum_k p_k (1 - p_k) for 2 classes
gini(tr$type)                                     # root: 0.449
left <- tr$glu < 123.5
c(gini(tr$type[left]), gini(tr$type[!left]))      # the two children
mean(left) * gini(tr$type[left]) + mean(!left) * gini(tr$type[!left])  # weighted: 0.351
test_error(predict(tree, te, type = "class"))     # 26.8%


## ---- Slide 5: trees are unstable (four bootstrap trees) --------------
set.seed(2)
par(mfrow = c(2, 2), mar = c(1, 1, 2, 1))
for (b in 1:4) {
  i  <- sample(nrow(tr), replace = TRUE)          # bootstrap sample
  if (b == 1) idx1 <- i                           # keep sample 1 for slide 6
  tb <- rpart(type ~ ., data = tr[i, ])
  e  <- test_error(predict(tb, te, type = "class"))
  cat(sprintf("sample %d: test error %.1f%%\n", b, 100 * e))   # 24.7, 29.2, 23.8, 25.6
  plot(tb, uniform = TRUE, main = sprintf("Bootstrap sample %d, test error %.1f%%", b, 100 * e))
  text(tb, cex = 0.7)
}
par(mfrow = c(1, 1), mar = c(5, 4, 4, 2) + 0.1)


## ---- Slide 6: the bootstrap ------------------------------------------
times_drawn <- tabulate(idx1, nbins = 200)
table(times_drawn)                                # 69 never, 77 once, 39 twice, 15 three times
(1 - 1/200)^200                                   # P(never drawn) = 0.367 -> exp(-1) = 0.368
200 * (1 - 1/200)^200                             # expected number never drawn: 73

ggplot(as.data.frame(table(times = times_drawn)), aes(times, Freq, fill = times == "0")) +
  geom_col(width = 0.7) + geom_text(aes(label = Freq), vjust = -0.4) +
  scale_fill_manual(values = c(`TRUE` = col_yes, `FALSE` = col_bag), guide = "none") +
  labs(x = "Times a woman was drawn into bootstrap sample 1", y = "Number of women")


## ---- Slide 8: bagging works (50 single trees vs 50 bagged ensembles) -
set.seed(3)
P1 <- replicate(50, {                             # 50 single trees
  i  <- sample(nrow(tr), replace = TRUE)
  tb <- rpart(type ~ ., data = tr[i, ])
  predict(tb, te, type = "class") == "Yes"
})
P2 <- replicate(50, {                             # 50 bagged ensembles, 200 trees each
  b <- randomForest(type ~ ., data = tr, mtry = 7, ntree = 200)
  predict(b, te) == "Yes"
})
truth <- te$type == "Yes"
e1 <- colMeans(P1 != truth); e2 <- colMeans(P2 != truth)
round(100 * c(single_mean = mean(e1), single_sd = sd(e1),
              bagged_mean = mean(e2), bagged_sd = sd(e2)), 1)   # 27.8 (2.5) vs 24.7 (0.7)
# prediction variance: p_i = share of models voting Yes for test woman i
pvar <- function(P) mean(apply(P, 1, function(z) mean(z) * (1 - mean(z))))
round(c(single_trees = pvar(P1), bagged = pvar(P2)), 3)        # 0.121 vs 0.014

dd <- rbind(data.frame(err = 100 * e1, model = "50 single trees"),
            data.frame(err = 100 * e2, model = "50 bagged ensembles (200 trees each)"))
dd$model <- factor(dd$model, levels = unique(dd$model))
ggplot(dd, aes(err, fill = model)) +
  geom_dotplot(binwidth = 0.3, method = "histodot", stackratio = 1.1, colour = NA) +
  facet_wrap(~model, ncol = 1) +
  scale_fill_manual(values = c(col_tree, col_bag), guide = "none") +
  scale_y_continuous(NULL, breaks = NULL) + labs(x = "Test error on the 332 test women (%)")


## ---- Slides 7, 9, 11, 15, 16: the three models -----------------------
set.seed(1)
tree <- rpart(type ~ ., data = tr)                                     # single tree
bag  <- randomForest(type ~ ., data = tr, mtry = 7, ntree = 500)       # bagging: m = p = 7 (slide 7)
rf   <- randomForest(type ~ ., data = tr, ntree = 500,                 # forest: m = floor(sqrt(7)) = 2
                     importance = TRUE, keep.inbag = TRUE)
# slide 11: the same forest with the defaults spelled out would be
#   randomForest(type ~ ., data = tr, ntree = 500, mtry = 2, nodesize = 1, sampsize = 200)
bag
rf                                                # slide 16: OOB error 27.5% + confusion matrix

round(100 * c(tree = test_error(predict(tree, te, type = "class")),
              bag  = test_error(predict(bag, te)),
              rf   = test_error(predict(rf, te))), 1)              # 26.8, 23.5, 23.8


## ---- Slide 9: random forests decorrelate the trees --------------------
root_var <- function(m) sapply(1:m$ntree, function(k)
  as.character(getTree(m, k, labelVar = TRUE)[1, "split var"]))
roots <- rbind(data.frame(var = root_var(bag), model = "Bagging (m = 7)"),
               data.frame(var = root_var(rf),  model = "Random forest (m = 2)"))
table(roots$var, roots$model)                     # glu opens 381 vs 133 trees

ggplot(as.data.frame(table(var = roots$var, model = roots$model)),
       aes(Freq, reorder(var, Freq), fill = model)) +
  geom_col(position = position_dodge(0.75), width = 0.7) +
  scale_fill_manual(values = c(`Bagging (m = 7)` = col_bag, `Random forest (m = 2)` = col_rf)) +
  labs(x = "Trees (of 500) whose first split uses the variable", y = NULL, fill = NULL)

tree_cor <- function(m) {                         # mean pairwise correlation of tree votes on test women
  v  <- (predict(m, te, predict.all = TRUE)$individual == "Yes") * 1
  cm <- cor(v)
  mean(cm[upper.tri(cm)], na.rm = TRUE)
}
round(c(bagging = tree_cor(bag), forest = tree_cor(rf)), 2)   # 0.36 -> 0.31


## ---- Slide 10: margin and strength (from the OOB votes) --------------
true_share  <- rf$votes[cbind(1:nrow(tr), as.integer(tr$type))]   # share of trees voting the true class
wrong_share <- 1 - true_share                                     # two classes: the other class
margin <- true_share - wrong_share
margin[1]                                         # woman 1: 0.88 - 0.12 = 0.76
mean(margin)                                      # strength s (estimated on OOB votes)
mean(margin < 0)                                  # negative margin = misclassified = OOB error


## ---- Slide 12: out-of-bag error step by step -------------------------
rf$inbag[1:8, 1:12]                               # draws per woman (rows) and tree (cols); 0 = OOB
sum(rf$inbag[1, ] == 0)                           # trees that never saw woman 1: 200
rf$votes[1, ]                                     # their vote shares: No 0.88, Yes 0.12
tr$type[1]                                        # her true class: No

ib <- expand.grid(woman = 1:8, tree = 1:12); ib$n <- as.vector(rf$inbag[1:8, 1:12])
ggplot(ib, aes(tree, woman, fill = n == 0)) +
  geom_tile(colour = "white", linewidth = 1.5) +
  geom_text(aes(label = ifelse(n == 0, "OOB", paste0(n, "x")))) +
  scale_fill_manual(values = c(`TRUE` = "#F3D3C0", `FALSE` = "#DCE6F0"),
                    labels = c(`TRUE` = "out-of-bag", `FALSE` = "in bag"), name = NULL) +
  scale_x_continuous(breaks = 1:12, position = "top") +
  scale_y_reverse(breaks = 1:8, labels = paste("woman", 1:8)) +
  labs(x = "Tree number (first 12 of 500)", y = NULL) + theme(panel.grid = element_blank())


## ---- Slide 13: OOB error formula and number of trees -----------------
oob_pred <- levels(tr$type)[max.col(rf$votes, ties.method = "first")]   # C_OOB(x_i)
mean(oob_pred != tr$type)                         # Err_OOB by the formula: 0.275
rf$err.rate[500, "OOB"]                           # the same number from randomForest
mean(rf$oob.times)                                # trees per woman: 183.3 (~ 0.367 * 500)

oc <- rbind(data.frame(trees = 1:500, err = bag$err.rate[, "OOB"], model = "Bagging (m = 7)"),
            data.frame(trees = 1:500, err = rf$err.rate[, "OOB"],  model = "Random forest (m = 2)"))
ggplot(oc, aes(trees, 100 * err, colour = model)) + geom_line() +
  scale_colour_manual(values = c(`Bagging (m = 7)` = col_bag, `Random forest (m = 2)` = col_rf)) +
  labs(x = "Number of trees", y = "OOB error (%)", colour = NULL)
# plot(rf) draws the same curve (plus one line per class)


## ---- Slide 14: tuning m (mtry) with OOB error ------------------------
mt <- expand.grid(m = 1:7, seed = 1:5)
mt$err <- NA
for (r in seq_len(nrow(mt))) {
  set.seed(100 + mt$seed[r])                      # seeds 101-105
  mt$err[r] <- randomForest(type ~ ., data = tr, mtry = mt$m[r],
                            ntree = 500)$err.rate[500, "OOB"]
}
ms <- aggregate(err ~ m, mt, mean)
round(setNames(100 * ms$err, paste0("m=", ms$m)), 1)   # 26.7 28.8 28.6 28.6 28.6 28.3 27.9

ggplot(mt, aes(factor(m), 100 * err)) +
  geom_point(colour = col_bag, alpha = 0.7, position = position_jitter(width = 0.08, seed = 1)) +
  geom_line(data = ms, aes(group = 1), colour = col_rf) +
  geom_point(data = ms, colour = col_rf, size = 4, shape = 18) +
  labs(x = "m = predictors tried per split (7 = bagging)", y = "OOB error (%)")
# built-in alternative: tuneRF(tr[, -8], tr$type, ntreeTry = 500)


## ---- Slide 17: interpretation ----------------------------------------
imp <- importance(rf)
round(imp[, c("MeanDecreaseAccuracy", "MeanDecreaseGini")], 1)   # glu 21.6 ... bp -2.5; Gini bp 7.9
varImpPlot(rf)                                    # permutation vs Gini importance

id <- rbind(data.frame(var = rownames(imp), val = imp[, "MeanDecreaseAccuracy"], meas = "Permutation importance"),
            data.frame(var = rownames(imp), val = imp[, "MeanDecreaseGini"],     meas = "Gini importance"))
id$var  <- factor(id$var, levels = rownames(imp)[order(imp[, "MeanDecreaseAccuracy"])])
id$meas <- factor(id$meas, levels = unique(id$meas))
ggplot(id, aes(val, var)) + geom_vline(xintercept = 0, colour = "grey50") +
  geom_segment(aes(x = 0, xend = val, yend = var), colour = "grey75") +
  geom_point(aes(colour = val < 0), size = 3) + facet_wrap(~meas, scales = "free_x") +
  scale_colour_manual(values = c(`TRUE` = col_yes, `FALSE` = col_rf), guide = "none") +
  labs(x = NULL, y = NULL)

pr <- predict(rf, te[1:4, ], type = "prob")       # vote shares as risk scores
cbind(te[1:4, c("glu", "age", "type")], round(pr, 2))   # woman 1: 79% Yes; woman 4: confident miss
partialPlot(rf, tr, glu, which.class = "Yes")     # optional: effect of glucose


## ---- Slide 18: limitations, class imbalance --------------------------
table(predicted = predict(rf, te), actual = te$type)   # 64 of 109 diabetic women caught
set.seed(1)
rfb <- randomForest(type ~ ., data = tr, ntree = 500,
                    sampsize = c(68, 68))         # balanced: 68 No + 68 Yes per tree
table(predicted = predict(rfb, te), actual = te$type)  # 78 of 109 caught, 46 false alarms
round(100 * test_error(predict(rfb, te)), 1)           # 23.2% (vs 23.8%)


## ---- Slide 19: summary table ----------------------------------------
data.frame(
  row.names         = c("Single tree", "Bagging", "Random forest"),
  predictors_split  = c("All 7", "All 7", "Random 2 of 7"),
  trees_opening_glu = c("1 of 1", paste(sum(root_var(bag) == "glu"), "of 500"),
                        paste(sum(root_var(rf) == "glu"), "of 500")),
  sd_test_error     = c(round(100 * sd(e1), 1), round(100 * sd(e2), 1), NA),
  oob_error         = c(NA, round(100 * bag$err.rate[500, "OOB"], 1), round(100 * rf$err.rate[500, "OOB"], 1)),
  test_error        = round(100 * c(test_error(predict(tree, te, type = "class")),
                                    test_error(predict(bag, te)), test_error(predict(rf, te))), 1))
