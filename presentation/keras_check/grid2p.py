import os, sys, itertools
import tensorflow as tf
tf.config.threading.set_intra_op_parallelism_threads(1); tf.config.threading.set_inter_op_parallelism_threads(1)
import numpy as np, pandas as pd
os.environ["TF_CPP_MIN_LOG_LEVEL"] = "3"
from tensorflow import keras
from sklearn.metrics import roc_auc_score
tr = pd.read_csv("train.csv"); folds = pd.read_csv("folds.csv")["fold"].values
X = tr.drop(columns="diagnosis").values.astype("float32"); y = (tr["diagnosis"] == "M").astype("float32").values
def build(units, d):
    m = keras.Sequential([keras.Input(shape=(30,))])
    for u in units:
        m.add(keras.layers.Dense(u, activation="relu"))
        if d > 0: m.add(keras.layers.Dropout(d))
    m.add(keras.layers.Dense(1, activation="sigmoid"))
    m.compile(optimizer=keras.optimizers.Adam(1e-3), loss="binary_crossentropy"); return m
def cv(units, d):
    a = []
    for k in range(1, 6):
        t, v = folds != k, folds == k
        mu, sd = X[t].mean(0), X[t].std(0, ddof=1)
        keras.utils.set_random_seed(123); m = build(units, d)
        es = keras.callbacks.EarlyStopping(monitor="val_loss", patience=20, restore_best_weights=True)
        m.fit((X[t]-mu)/sd, y[t], epochs=300, batch_size=32, validation_split=0.2, callbacks=[es], verbose=0)
        a.append(roc_auc_score(y[v], m.predict((X[v]-mu)/sd, verbose=0).ravel()))
    return np.mean(a), np.std(a, ddof=1)
rows = []
PART, NP = int(sys.argv[1]), int(sys.argv[2])
cfgs = [((u,), d) for u in (8, 16, 32) for d in (0, 0.2, 0.4)] + \
       [((u1, u2), d) for u1 in (16, 32) for u2 in (8, 16) for d in (0, 0.2, 0.4)]
cfgs = [c for c in cfgs if c not in [((8,),0),((8,),0.2)]]
for units, d in cfgs[PART::NP]:
    m, s = cv(list(units), d)
    rows.append(dict(layers=len(units), units="-".join(map(str, units)), dropout=d, auc=m, sd=s))
    print(rows[-1], flush=True)
pd.DataFrame(rows).to_csv(f"grid2_{PART}.csv", index=False)
