import os, numpy as np, pandas as pd
os.environ["TF_CPP_MIN_LOG_LEVEL"] = "3"
import tensorflow as tf
from tensorflow import keras
from sklearn.metrics import roc_auc_score

tr = pd.read_csv("train.csv"); folds = pd.read_csv("folds.csv")["fold"].values
X = tr.drop(columns="diagnosis").values.astype("float32"); y = (tr["diagnosis"] == "M").astype("float32").values

def build(units, dropout=0.2):
    m = keras.Sequential([keras.Input(shape=(30,))])
    for u in units:
        m.add(keras.layers.Dense(u, activation="relu"))
        m.add(keras.layers.Dropout(dropout))
    m.add(keras.layers.Dense(1, activation="sigmoid"))
    m.compile(optimizer=keras.optimizers.Adam(1e-3), loss="binary_crossentropy")
    return m

def cv_auc(units):
    aucs, epochs = [], []
    for k in range(1, 6):
        trn, val = folds != k, folds == k
        mu, sd = X[trn].mean(0), X[trn].std(0, ddof=1)
        xtr, xva = (X[trn] - mu) / sd, (X[val] - mu) / sd
        keras.utils.set_random_seed(123)
        m = build(units)
        es = keras.callbacks.EarlyStopping(monitor="val_loss", patience=20, restore_best_weights=True)
        h = m.fit(xtr, y[trn], epochs=300, batch_size=32, validation_split=0.2, callbacks=[es], verbose=0)
        p = m.predict(xva, verbose=0).ravel()
        aucs.append(roc_auc_score(y[val], p)); epochs.append(len(h.history["loss"]))
    return np.mean(aucs), np.std(aucs, ddof=1), int(np.mean(epochs))

for name, units in [("1 layer: 16", [16]), ("2 layers: 16-8", [16, 8]), ("3 layers: 16-8-4", [16, 8, 4])]:
    m, s, e = cv_auc(units)
    print(f"{name:18s} CV AUC {m:.4f}  SD {s:.4f}  mean epochs {e}")
