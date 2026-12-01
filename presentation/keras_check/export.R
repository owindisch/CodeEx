suppressMessages(library(caret))
set.seed(123)
data <- read.csv("wdbc.data", header = FALSE)
characteristics <- c("radius","texture","perimeter","area","smoothness","compactness","concavity","concave.points","symmetry","fractal_dimension")
names(data) <- c("id","diagnosis", paste0(characteristics,"_mean"), paste0(characteristics,"_se"), paste0(characteristics,"_worst"))
data$id <- NULL
data$diagnosis <- factor(data$diagnosis, levels = c("B","M"))
set.seed(123)
train_index <- createDataPartition(data$diagnosis, p = 0.8, list = FALSE)
train_data <- data[train_index, ]; test_data <- data[-train_index, ]
y_train <- train_data$diagnosis
set.seed(123)
cv_folds <- createFolds(y_train, k = 5, returnTrain = TRUE)
write.csv(train_data, "train.csv", row.names = FALSE)
write.csv(test_data, "test.csv", row.names = FALSE)
fold <- integer(nrow(train_data))
for (k in seq_along(cv_folds)) fold[setdiff(seq_len(nrow(train_data)), cv_folds[[k]])] <- k
write.csv(data.frame(fold = fold), "folds.csv", row.names = FALSE)
cat(nrow(train_data), nrow(test_data), table(fold), "\n")
