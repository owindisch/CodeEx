suppressMessages(library(ggplot2))
d <- read.csv("deep/keras_grid.csv")
d$arch <- factor(d$units, levels = rev(c("8", "16", "32", "16-8", "16-16", "32-8", "32-16")))
d$depth <- ifelse(d$layers == 1, "1 hidden layer", "2 hidden layers")
d$Dropout <- factor(d$dropout)
best <- do.call(rbind, lapply(split(d, d$layers), function(g) g[which.max(g$auc), ]))
p <- ggplot(d, aes(auc, arch)) +
  geom_vline(xintercept = 0.9942, linetype = "dashed", color = "#c0392b") +
  geom_point(aes(color = Dropout), size = 3.4, alpha = 0.9) +
  geom_point(data = best, shape = 21, size = 6, stroke = 1.2, color = "#111827") +
  facet_grid(depth ~ ., scales = "free_y", space = "free_y") +
  scale_color_manual(values = c("0" = "#9ab3d5", "0.2" = "#4a7ab5", "0.4" = "#1d3f6e")) +
  scale_x_continuous(limits = c(0.989, 0.9955), breaks = seq(0.990, 0.995, 0.001)) +
  labs(x = "5-fold CV AUC", y = "Hidden neurons", title = "Keras: 21 tuned settings",
       caption = "Circled: best setting per depth.  Red dashed line: nnet, 5 neurons, decay 1 (0.9942)") +
  theme_minimal(base_size = 12) +
  theme(panel.grid.minor = element_blank(), legend.position = "top", strip.text = element_text(face = "bold"))
ggsave("kgrid.png", p, width = 6.4, height = 5, dpi = 200, bg = "white")
